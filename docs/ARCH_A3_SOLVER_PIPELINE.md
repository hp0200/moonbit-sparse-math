# 架构优化 A3：求解管线性能化、自动预条件路由与零 GC 迭代

> 本文件记录 Issue #186（A3）的真实实现落点、公开 API、自动预条件路由规则、零 GC 设计、直接法符号/数值分离与复用、测试覆盖与本地实测结果。A3 只做求解管线与直接法复用；不实现 A4（WebGPU）、A5（最终叙事），不改动既有公开 API 默认语义、`SparseError` 与 P-01 阻塞说明，不引入 BLAS/LAPACK/METIS/MKL。

## 1. 环境与工具链

- 分支：`perf/arch-a3-solver-pipeline`（基于 A2 提交 `9451ea8`；A2 已在远端以 PR #185 合并，merge commit `dd9c90b`，其 tree 与本地 `9451ea8` 一致）。
- 工具链：`moon 0.1.20261218 (6ec65ea)`、`moonc v1.0.0-rc3+59b6157b9`、`moonrun 0.1.20261218`。
- 主机：Windows 11，Intel64 Family 6 Model 183 Stepping 1，逻辑线程 `24`。
- 核心算法全部位于 MoonBit `.mbt`；A3 未新增 C/JS FFI，不引入新的外部依赖。`src/runtime/` 为使用 `@algebra` 诊断新增了 `"hp0200/moonbit-sparse-math/src/algebra"` 包内导入。

## 2. 模块落点

| 文件 | 内容 |
| --- | --- |
| `src/core/csr.mbt` | 新增 `spmv_into(csr, x, y)`、`spmv_into_validated(csr, x, y)`：V128 `f64x2` 双累加器、写入调用方输出数组、逐项有限性检查与维度校验，循环内不分配临时数组 |
| `src/solvers/interfaces.mbt` | `IdentityPreconditioner::apply_into`、`JacobiPreconditioner::apply_into` |
| `src/solvers/ilu0.mbt` | `ILU0Preconditioner::apply_into` |
| `src/solvers/preconditioners_new.mbt` | `ILUTPreconditioner::apply_into`、`BlockJacobiPreconditioner::apply_into`、`PolynomialPreconditioner::apply_into` |
| `src/solvers/preconditioners_ext.mbt` | `SSORPreconditioner::apply_into`、`IC0Preconditioner::apply_into` |
| `src/solvers/structural_rank.mbt` | 新增 `structural_row_permutation(csr) -> Result[Array[Int32], SparseError]`：复用 Hopcroft-Karp 最大匹配，返回使置换后对角线均为非零存储的行置换；非方/畸形返回 `DimensionMismatch`，无完美匹配返回 `StructuralSingular` |
| `src/solvers/numeric_cholesky.mbt` | 新增 `numeric_cholesky_with_pattern(a, pattern)`；新增公开 `cholesky_solve_with_factor(factor, b)` 与 `cholesky_solve_many_with_factor(factor, rhs)`；内部带显式尺寸的旧助手改名为 `cholesky_solve_with_factor_sized`，并同步 `cholesky_ordering.mbt`、`eigen_shift_invert.mbt` 调用点 |
| `src/solvers/sparse_lu.mbt` | 新增 `SparseLUSymbolicPlan`、`sparse_lu_symbolic(a)`（CSC 结构 + 结构指纹，不依赖数值）与 `sparse_lu_numeric(a, plan)`（校验维度/nnz/结构指纹，按当前数值分解）；`sparse_lu_factor` 改为 symbolic + numeric 的封装，保留原有入口 |
| `src/solvers/ldlt.mbt` | 新增 `LDLTSymbolicPlan`、`ldlt_symbolic(a)`、`ldlt_numeric_with_symbolic(a, plan)`（校验维度/指纹）；保留 `ldlt_factor` 入口 |
| `src/runtime/solver_router.mbt` | 自动预条件路由：`PreconditionerKind` 名称/解析/符号类型/tag、`PreconditionerDiagnostics`、`AutoPreconditionerConfig` 及阈值覆盖、`PreconditionerRouteDecision`、`route_preconditioner`、`route_preconditioner_default` |
| `src/runtime/solver_preconditioner.mbt` | `SolverPreconditioner` 统一枚举与零分配 `apply_into`、`build_solver_preconditioner`、确定性回退链、`SolverPreconditionerCache` 与 `PreconditionerCacheStats`（内容指纹键 + `SymbolicPlan::preconditioner_pattern`） |
| `src/runtime/solver_vector_ops.mbt` | `SolverVectorScratch`、`solver_vector_scratch_prepare`、`SolverBackendUsage` 与零分配向量运算 `solver_vector_dot/norm2/axpy`、copy/zero、`solver_spmv_into`、`solver_residual_norm`；复用 A2 `hero_vector_*_callback_*`、native 线程池与 `@core.kernel_*` |
| `src/runtime/solver_pipeline_types.mbt` | `SolverMethod`、`SolverFailureCode`、`SolverPipelineConfig`、`SolverAttemptReport`、`SolverPipelineReport`、`SolverPipelineEngineStats` |
| `src/runtime/solver_pipeline_loops.mbt` | 零 GC PCG、GMRES/FGMRES（flexible Arnoldi、右侧预条件、真残差历史）、BiCGSTAB（右预条件）、TFQMR 循环；所有工作向量来自 `Workspace` 槽位 |
| `src/runtime/solver_pipeline_engine.mbt` | `SolverPipelineEngine`：校验、行置换、路由、方法链/回退、预条件器缓存、迭代循环报告、直接稀疏 LU 兜底、多 RHS、共享 `Workspace`/`SymbolicPlan`/`SolverPreconditionerCache`/`DirectSolverEngine` |
| `src/runtime/direct_reuse.mbt` | `DirectSolverEngine`：Cholesky/LU/LDLT 符号与数值分离缓存、多 RHS、shift-invert 分解复用与 `ShiftInvertReuseReport` |
| `src/runtime/workspace.mbt` | A3 槽位准备：`prepare_solver_pcg`、`prepare_solver_gmres`、`prepare_solver_bicgstab`、`prepare_solver_tfqmr`、`prepare_solver_history` |
| `src/runtime/moon.pkg` | 增加 `@algebra` 导入（仅用于 SPD 三值诊断） |
| `lib.mbt` | 根门面重导出 A3 新增的 core/solvers/runtime 类型与函数 |
| `test/arch_a3_solver_pipeline_test.mbt` | A3 单元测试（11 个） |
| `tools/arch_a3_runner/` | Native/Wasm 可执行测量入口，输出 `MATRIX`/`ROUTE`/`LEGACY_PCG`/`DIRECT_LU`/`PIPELINE`/`ATTEMPT`/`PRECOND_CACHE`/`SYMBOLIC_PLAN` |

`.mbti` 由 `moon check` 自动生成并提交。

## 3. 公开 API 摘要

### 3.1 求解管线入口、配置与报告

- `SolverMethod::{Auto,Pcg,Gmres,Fgmres,Bicgstab,Tfqmr}`，`SolverMethod::name()`，`solver_method_from_name(name)`（接受 `Auto/PCG/Pcg/pcg/GMRES/Gmres/FGMRES/Fgmres/BiCGSTAB/Bicgstab/TFQMR/Tfqmr` 等别名）。
- `SolverFailureCode::{Converged,DimensionMismatch,NumericalBreakdown,NotConverged,StructuralSingular}`，`value()`（0–4）、`name()`、`from_sparse_error(error)`。
- `SolverPipelineConfig` 字段：`method_kind`、`tol`、`max_iter`、`restart`、`deterministic`、`allow_simd`、`allow_parallel`、`threads`、`min_parallel_work`（默认 `1_000_000`）、`min_simd_work`（默认 `64`）、`auto_preconditioner`、`enable_fallback`。构造：`default()`、`new(method_kind, tol, max_iter, restart)`、`portable(...)`（强制标量/串行/确定性）。覆盖方法：`with_method`、`with_tolerance`、`with_max_iter`、`with_restart`、`with_deterministic`、`with_allow_simd`、`with_allow_parallel`、`with_threads`、`with_min_parallel_work`、`with_min_simd_work`、`with_auto_preconditioner`、`with_fallback`。
- 统一定义容差判据：`||b - A x||_2 <= tol * max(||b||_2, 1.0)`。
- `SolverPipelineEngine::{new,default,workspace,symbolic_plan,preconditioner_cache_stats,clear_preconditioner_cache,clear_caches,stats,solve_with_report,solve,solve_many_with_reports,solve_many}`；顶层便捷入口 `solver_pipeline_solve_with_report(a, b, config)`、`solver_pipeline_solve(a, b, config)`。
- `SolverPipelineEngineStats`：`solves`、`converged_solves`、`failed_solves`、`fallback_attempts`、`total_iterations`、`iteration_allocations`。
- `SolverAttemptReport`：`method_used`、`preconditioner_name`、`backend`、`converged`、`failure_code`、`failure_code_value`、`failure_reason`、`iterations`、`initial_residual_norm`、`final_residual_norm`、`residual_history`、`relative_residual_history`。
- `SolverPipelineReport`：`solution`、`converged`、`method_used`、`requested_method`、`backend`、`preconditioner_name`、`preconditioner_kind`、`preconditioner_rule`、`preconditioner_reason`、`preconditioner_override_used`、`preconditioner_fallback_used`、`preconditioner_fallback_reason`、`failure_code`、`failure_code_value`、`failure_reason`、`error`、`iterations`、`matrix_nnz`、`initial_residual_norm`、`final_residual_norm`、`residual_history`、`residual_history_relative`、`iteration_history`、`elapsed_ms`、`attempts`、`fallback_chain_used`、`workspace_stats`、`iteration_allocations`、`iteration_buffer_pool_allocations`、`workspace_pool_allocations_delta`、`workspace_pool_bytes_delta`、`workspace_grow_delta`、`workspace_reuse_hits_delta`、`preconditioner_cache_hit`、`symbolic_plan_hits_delta`、`symbolic_plan_misses_delta`、`deterministic`、`allow_simd`、`allow_parallel`、`row_permutation_used`、`row_permutation_note`。

### 3.2 自动预条件路由

- `PreconditionerKind::{Jacobi,IC0,ILU0,SSOR,ILUT,BlockJacobi,Polynomial}`；`name()`（`"Jacobi"`、`"IC(0)"`、`"ILU(0)"` 等）、`symbolic_kind()`、`tag()`；`preconditioner_kind_from_name(name)`（支持大小写、括号与 `block` 等别名）。
- `AutoPreconditionerConfig` 默认值：`override_kind=None`、`jacobi_rows_threshold=16`、`jacobi_nnz_threshold=256`、`large_rows_threshold=12000`、`ilut_max_rows=5000`、`ilut_max_nnz=200000`、`ilut_fill_limit=5`、`ilut_drop_tolerance=0.01`、`block_jacobi_block_size=32`、`ssor_omega=1.0`、`polynomial_degree=2`、`ill_conditioned_threshold=1.0e8`、`moderate_condition_threshold=1.0e4`、`condition_estimate_max_rows=4096`。覆盖方法：`with_override_kind`、`with_ilut`、`with_block_size`、`with_ssor_omega`、`with_polynomial_degree`、`with_large_rows_threshold`、`with_jacobi_thresholds`、`with_condition_thresholds`。
- `PreconditionerDiagnostics` 字段：`rows`、`cols`、`nnz`、`density`、`symmetric`、`spd_status`（D-02 `@algebra.PositiveDefiniteStatus`）、`positive_definite_label`、`diagonally_dominant`、`diagonally_dominant_row_ratio`、`all_diagonal_present`、`condition_estimate`、`condition_estimate_method`。`preconditioner_diagnostics(a, config)` 计算上述诊断；条件数估计有行数上限，失败/跳过原因写入 `condition_estimate_method`。
- `PreconditionerRouteDecision`：`kind`、`preconditioner_name`、`rule`、`reason`、`override_used`、`diagnostics`；`route_preconditioner(a, config)` 与 `route_preconditioner_default(a)`。

### 3.3 预条件器统一封装与缓存

- `SolverPreconditioner::{PrecondIdentity,PrecondJacobi,PrecondIC0,PrecondILU0,PrecondSSOR,PrecondILUT,PrecondBlockJacobi,PrecondPolynomial}`；`name()`、`apply_into(r, out, work_current, work_next, n)`（零分配，失败返回 `SparseError`）。
- `build_solver_preconditioner(a, kind, config)`。
- `PreconditionerCacheStats`：`entries`、`hits`、`misses`、`builds`、`fallbacks`、`symbolic_plan_hits`、`symbolic_plan_misses`；`SolverPreconditionerCache::{new,stats,clear}`。缓存键由 CSR 内容指纹、矩阵形状/nnz、预条件器种类及参数组成。

### 3.4 零分配向量/SpMV 运算与 Workspace 槽位

- `spmv_into(csr, x, y)`、`spmv_into_validated(csr, x, y)`。
- 各预条件器 `apply_into`：`IdentityPreconditioner`、`JacobiPreconditioner`、`IC0Preconditioner`、`ILU0Preconditioner`、`SSORPreconditioner`、`ILUTPreconditioner`、`BlockJacobiPreconditioner`、`PolynomialPreconditioner`。
- `SolverVectorScratch { chunk_starts, partials, status }` 与 `solver_vector_scratch_prepare(workspace)`；`SolverBackendUsage { used_simd, used_parallel, max_threads_used }` 与 `backend_name()`（`native_simd_parallel`、`native_simd_serial`、`wasm_simd_serial`、`native_scalar_parallel`、`portable_scalar`）。
- `Workspace` 新增：`prepare_solver_pcg`（`SolverPcgWorkspace`）、`prepare_solver_gmres`（`SolverGmresWorkspace`，含逐列 `basis`/`z_basis`、`x`、`trial`、Hessenberg/旋转/`g`/`y`）、`prepare_solver_bicgstab`（`PipelineBicgstabWorkspace`）、`prepare_solver_tfqmr`（`PipelineTfqmrWorkspace`）、`prepare_solver_history(max_iter)`（`SolverHistoryWorkspace`，容量 `max_iter + 1`）。

### 3.5 直接法符号/数值分离与复用引擎

- 符号/数值分离 API：`sparse_lu_symbolic` / `sparse_lu_numeric`、`SparseLUSymbolicPlan`、`ldlt_symbolic` / `ldlt_numeric_with_symbolic`、`LDLTSymbolicPlan`、`numeric_cholesky_with_pattern`、`cholesky_solve_with_factor(factor, b)`、`cholesky_solve_many_with_factor(factor, rhs)`、`structural_row_permutation`。
- `DirectSolverEngine`：`with_shared(workspace, symbolic_plan)`、`new()`、`default()`、`workspace()`、`symbolic_plan()`、`clear_factor_caches()`、`clear_caches()`、`stats()`；`cholesky_symbolic` / `cholesky_numeric` / `cholesky_solve` / `cholesky_solve_many`；`lu_symbolic` / `lu_factor` / `lu_solve` / `lu_solve_many`；`ldlt_symbolic` / `ldlt_factor` / `ldlt_solve` / `ldlt_solve_many`；`shift_invert_lanczos_with_reuse`。
- `DirectFactorInfo { symbolic_cache_hit, factor_cache_hit, factor_nnz }`；`DirectShiftFactor::{ShiftLU,ShiftCholesky,ShiftLDLT}`；`DirectSolverCacheStats`（Cholesky/LU/LDLT 符号与因子条目/命中/未命中、shift 因子条目/命中/未命中、`rhs_solves`）；`ShiftInvertReuseReport { report, factor_cache_hit, symbolic_cache_hit, solve_calls, solver_kind }`。

## 4. 自动预条件路由规则（可解释、无矩阵 ID 硬编码）

路由只读取矩阵诊断（规模、密度、对称性、D-02 三值正定性、对角占优、缺失对角线、条件数估计），从不读取文件名、矩阵 ID 或测试名。`config.override_kind` 总是优先并保留诊断供审计。默认规则顺序：

| 规则名 | 条件 | 选择 |
| --- | --- | --- |
| `config_override` | `override_kind != None` | 指定预条件器 |
| `empty_matrix` | `rows == 0` | Jacobi（无操作） |
| `small_scale_fallback` | `rows <= 16` 或 `nnz <= 256` | Jacobi |
| `missing_diagonal_polynomial` | 存在缺失对角线 | Polynomial |
| `spd_diagonally_dominant` | `PositiveDefinite` 且行对角占优 | SSOR |
| `spd_medium_ic0` | `PositiveDefinite`、`rows <= 12000`、`nnz <= 300000` | IC(0) |
| `spd_large_block_jacobi` | 其余 `PositiveDefinite` | BlockJacobi |
| `symmetric_undecidable_ic0` | 对称且 `Undecidable`、`rows <= 8192`、`nnz <= 200000` | IC(0) |
| `symmetric_undecidable_diag_dominant_ssor` | 对称 `Undecidable` 且对角占优 | SSOR |
| `symmetric_undecidable_large_block_jacobi` | 其余对称 `Undecidable` | BlockJacobi |
| `nonsymmetric_conditioned_ilut` | 非对称 `Undecidable`、在 ILUT 规模上限内且条件数估计超阈值 | ILUT |
| `nonsymmetric_medium_ilu0` | 非对称 `Undecidable`、`rows <= 12000`、`nnz <= 1e6` | ILU(0) |
| `nonsymmetric_large_diag_dominant_polynomial` | 非对称 `Undecidable`、大规模且对角占优 | Polynomial |
| `nonsymmetric_large_block_jacobi` | 其余非对称 `Undecidable` | BlockJacobi |
| `symmetric_indefinite_ilu0` | 对称 `NotPositiveDefinite`、`rows <= 12000`、`nnz <= 1e6` | ILU(0) |
| `symmetric_indefinite_diag_dominant_ssor` | 对称 `NotPositiveDefinite` 且对角占优 | SSOR |
| `symmetric_indefinite_large_block_jacobi` | 其余对称 `NotPositiveDefinite` | BlockJacobi |
| `nonsymmetric_dense_or_ill_conditioned_ilut` | 非对称 `NotPositiveDefinite`、在 ILUT 上限内且条件数超阈值或密度 > 0.05 | ILUT |
| `nonsymmetric_medium_ilu0` | 非对称 `NotPositiveDefinite`、`rows <= 12000`、`nnz <= 1e6` | ILU(0) |
| `nonsymmetric_large_diag_dominant_polynomial` | 非对称 `NotPositiveDefinite`、大规模且对角占优 | Polynomial |
| `nonsymmetric_large_block_jacobi` | 其余非对称 `NotPositiveDefinite` | BlockJacobi |

说明：

- 引擎在路由前检查对角线是否可用；若缺失则用 `structural_row_permutation` 的最大匹配行置换作用于矩阵与右端项，使置换后对角线非零。此时报告中的 `preconditioner_rule` 带 `row_permuted:` 前缀，`row_permutation_used=true`，`row_permutation_note` 记录处理结果；路由在置换后的矩阵上重新计算。测量工具启动时打印的 `ROUTE` 是原始矩阵上的预路由，而 `PIPELINE` 报告中的 `route_kind/rule` 是引擎在行置换后的实际决策（例如 `adder_dcop_03` 原始缺对角被预路由为 Polynomial，引擎置换后实际走 `row_permuted:nonsymmetric_medium_ilu0`）。
- `PreconditionerRouteDecision.reason` 拼接诊断摘要（对称性、SPD 标签、对角占优比例、条件数估计或不可用原因、规模）与规则解释，`condition_estimate_method` 明确记录条件估计是否被跳过或失败。
- 默认 BlockJacobi 块大小从早期试验的 8 调为 32：`bcsstk19` 上块大小 8/16/32/64 的迭代次数分别为 2283/1440/852/466，32 在设置成本与收敛速度间更均衡；用户可通过 `with_block_size` 覆盖。

## 5. 零 GC 迭代、回退链与直接法兜底

### 5.1 零 GC 设计

- 迭代开始前，引擎在共享 `Workspace` 上准备所有槽位：`SolverVectorScratch`（`chunk_starts`/`partials`/`status`）、`SolverHistoryWorkspace`（`max_iter + 1` 残差历史），各求解器循环通过 `prepare_solver_pcg/gmres/bicgstab/tfqmr` 获取槽位数组。
- 循环内所有更新均使用调用方提供的数组与标量/原地运算：`solver_vector_dot/norm2/axpy`、`solver_spmv_into`（内部调用 `@core.spmv_into_validated`）、`solver_residual_norm`、预条件器 `apply_into`；不创建临时向量，不动态扩容数组。
- 向量归约复用 A2 向量内核：`deterministic=true` 使用有序分块归约，`false` 使用成对树归约；Native 且工作量达到阈值时走持久线程池，否则串行；SIMD 与标量路径按 `allow_simd`/`min_simd_work` 选择，Wasm 使用同一 V128 intrinsic 路径并标记 `wasm_simd_serial`。
- 实测口径（如实说明）：`SolverPipelineReport.iteration_allocations` 是循环前后 `Workspace.stats().acquire_calls` 的差值；`iteration_buffer_pool_allocations` 是 `pool.allocations` 的差值。在已准备槽位的重复求解中二者均为 0（见第 7 节实测）。这不是 GC 堆 `malloc` 计数器；解向量复制、`SolverAttemptReport`/历史数组切片与报告对象在循环外构造，`workspace_pool_allocations_delta`/`workspace_grow_delta`/`workspace_reuse_hits_delta` 记录整个求解调用期间的 Workspace 池行为（首次求解会增长槽位，后续求解复用）。

### 5.2 方法链与失败码

- `Auto`：D-02 `PositiveDefinite` 或对称 `Undecidable` 选 PCG；其余（`NotPositiveDefinite` 或非对称 `Undecidable`）选 FGMRES。
- 显式指定方法时以该方法为首；当 `enable_fallback=true` 时按 `FGMRES(m) -> BiCGSTAB -> TFQMR` 顺序追加未在链中的候选（去重）。TFQMR 不使用预条件器。
- 维度不匹配返回 `DimensionMismatch` 且不再尝试；结构奇异返回 `StructuralSingular` 且不再尝试；数值崩溃/未收敛继续后续候选。
- 失败码：`Converged=0`、`DimensionMismatch=1`、`NumericalBreakdown=2`、`NotConverged=3`、`StructuralSingular=4`；`failure_reason` 为 `converged` 或失败码名称，`error` 保存对应 `SparseError?`。

### 5.3 预条件器构造回退链

`SolverPreconditionerCache` miss 时先查询 `SymbolicPlan::preconditioner_pattern`（计入符号计划命中/未命中），再按以下顺序构造，失败原因逐项记录到 `preconditioner_fallback_reason`：

- `Jacobi -> [Jacobi]`
- `IC0 -> [IC0, BlockJacobi, SSOR, ILU0, Jacobi]`
- `ILU0 -> [ILU0, BlockJacobi, Jacobi]`
- `SSOR -> [SSOR, BlockJacobi, Jacobi]`
- `ILUT -> [ILUT, ILU0, BlockJacobi, Jacobi]`
- `BlockJacobi -> [BlockJacobi, SSOR, ILU0, Jacobi]`
- `Polynomial -> [Polynomial, SSOR, BlockJacobi, Jacobi]`

若全部失败则使用 `Identity` 并把完整原因写入报告，不静默伪装分解成功。缓存命中复用已构建的预条件器（内容指纹+参数键），`preconditioner_cache_hit` 记录本次求解是否命中缓存。

### 5.4 直接稀疏 LU 兜底

当迭代链全部未收敛、请求方法为 `Auto`、`enable_fallback=true`、`n <= 4096` 且 `nnz <= 200000` 时，引擎调用共享 `DirectSolverEngine.lu_solve`（复用符号计划与因子缓存）求解，随后用 `solver_pipeline_true_residual_norm` 重新计算真实残差；成功则追加一条 `method_used="SparseLU"`、`preconditioner_name="ExactLU"`、`backend="direct_sparse_lu"`、`iterations=0` 的成功 attempt，更新 `method_used/backend/failure_code/error` 并在 `preconditioner_fallback_reason` 追加 `iterative chain did not converge; direct sparse LU fallback succeeded`。直接法失败不伪造成功，保留迭代链的最终失败报告。

## 6. 符号/数值分离与直接法复用

- **LU**：`sparse_lu_symbolic(a)` 只依赖 CSC 结构与结构指纹（不读数值）；`sparse_lu_numeric(a, plan)` 校验维度、nnz 与结构指纹后执行数值分解。结构未变而数值变化时可复用 symbolic 计划，但 `DirectSolverEngine` 的数值因子缓存以内容指纹为键，不会错误命中旧数值因子。`sparse_lu_factor` 保持为 symbolic+numeric 的便捷封装。
- **LDLT**：`ldlt_symbolic` / `ldlt_numeric_with_symbolic` 同样分离；`DirectSolverEngine` 缓存 symbolic plan 与数值因子。
- **Cholesky**：`numeric_cholesky_with_pattern` 直接按已有符号模式数值分解；`DirectSolverEngine.cholesky_numeric` 复用 `SymbolicPlan.cholesky_pattern` 并缓存数值因子；`cholesky_solve_with_factor` / `cholesky_solve_many_with_factor` 支持不重建分解的多右端项求解。
- **DirectSolverEngine 统计**：`stats()` 给出 Cholesky/LU/LDLT 的 symbolic/factor 条目、命中、未命中及 `rhs_solves`；`clear_factor_caches()` 清因子缓存但保留 `SymbolicPlan` 统计，`clear_caches()` 同时清空符号计划。
- **Shift-invert 复用**：`shift_invert_lanczos_with_reuse` 以矩阵内容指纹 + sigma + solver kind 为键缓存 `A - sigma I` 的 LU/Cholesky/LDLT 分解（`DirectShiftFactor`），仅在需要时分解一次，后续调用复用因子并逐次三角求解；`ShiftInvertReuseReport` 记录 `factor_cache_hit`、`symbolic_cache_hit`、`solve_calls` 与 `solver_kind`。

## 7. 测试覆盖与验证基线

新增 `test/arch_a3_solver_pipeline_test.mbt`（11 个测试）：

1. `A3 routing diagnostics selects every preconditioner kind explainably`：覆盖全部 7 种路由选择、配置覆盖、缺失对角线、诊断字段与错误输入。
2. `A3 pipeline solves with every Krylov method and portable consistency`：PCG/GMRES/FGMRES/BiCGSTAB/TFQMR/Auto 与 portable 配置一致性。
3. `A3 pipeline zero-GC iteration accounting and repeated solve reuse`：检查 `iteration_allocations=0`、`iteration_buffer_pool_allocations=0`、重复求解 Workspace 池复用与预条件器缓存命中。
4. `A3 pipeline fallback chain and explicit failure codes`：方法回退链、失败码、奇异/空/0 RHS。
5. `A3 direct solver reuse for Cholesky LU LDLT and multiple RHS`：符号/数值命中、多 RHS、缓存统计与清理。
6. `A3 shift-invert reuses cached factor and symbolic plan`：shift-invert 因子/符号复用与求解计数。
7. `A3 tolerance deterministic parallel and fixed-seed random consistency`：容差、确定性、并行开关与固定种子随机矩阵一致性。
8. `A3 root facade reexports pipeline and direct reuse APIs`：根门面重导出。
9. `A3 preconditioner apply_into matches allocating apply for every kind`：8 种预条件器 `apply_into` 与 `Preconditioner::apply` 对拍。
10. `A3 row permutation and direct fallback rescue zero-diagonal systems`：行置换、直接 LU 兜底与失败路径。
11. `A3 symbolic numeric split APIs validate reuse and stale plans`：symbolic/numeric 分离、陈旧计划校验与 `structural_row_permutation`。

验证基线（最终复测后填写，见 `README.md` 同步数字）：

- `moon test test --target native -j 1`：**474/474**
- `moon test --target native -j 1`：**478/478**
- `moon test --target native --release -j 1`：**478/478**
- `moon test --target wasm -j 1`：**478/478**
- `moon test --target wasm-gc -j 1` / `moon test --target js -j 1`：**464/464**（wasm-gc）、**464/464**（js）
- `moon test --target all -j 1`：native **478/478**、wasm **478/478**、wasm-gc **464/464**、js **464/464**
- `moon fmt --check`、`moon check --target all --deny-warn`：通过
- `moon run harness/runner --target native -- --scale=small/medium`：**130/130**（small）、**130/130**（medium）
- `python tools/mutate.py --label final --output tools/mutation-report.json`：**70/70 killed（100%，survived 0，baseline passed=true）**，见 `tools/mutation-report.json`；`--dry-run` 锚点校验通过
- `powershell -NoProfile -ExecutionPolicy Bypass -File tools/prove_windows.ps1`：**4 valid / 0 invalid**（仅 4 条独立模型证书；Windows `\\?\` 路径异常走已知等价 workaround，见 `README.md` P-01 边界）
- `python tools/render_performance_report.py --check`、`python tools/render_arch_a0_report.py --check`：均通过（report up to date）

## 8. 本地真实矩阵实测（Native release，真实执行，不虚构）

测量工具：`tools/arch_a3_runner`，逐矩阵独立进程，Native release，默认 `tol=1e-8`，右端项固定为 `b[i]=(i%5)-2`，`--repeat=2`。`LEGACY_PCG` 为既有 `pcg_solve_with_report + JacobiPreconditioner`；A3 报告为共享 `SolverPipelineEngine` 的首次和重复求解。

命令示例：

```bash
moon run tools/arch_a3_runner --target native --release -- test_data/real/bcsstk19.mtx --tol=1e-8 --max-iter=3000 --restart=30 --repeat=2 --legacy-pcg
moon run tools/arch_a3_runner --target native --release -- test_data/real/gre_1107.mtx --tol=1e-8 --max-iter=300 --restart=30
moon run tools/arch_a3_runner --target native --release -- test_data/real/adder_dcop_03.mtx --tol=1e-8 --max-iter=300 --restart=30
moon run tools/arch_a3_runner --target native --release -- test_data/real/ASIC_100k.mtx --tol=1e-8 --max-iter=300 --restart=30
```

### 8.1 SPD / 对称难例

| 矩阵（规模，nnz） | A0/legacy Jacobi PCG | A3 路由与实际预条件器 | A3 结果（iter，final residual，solution residual） | 耗时 | 零 GC 与缓存 |
| --- | --- | --- | --- | --- | --- |
| `bcsstk19`（817，6853） | 3000/3000 未收敛，final 40.7145，47 ms | `symmetric_undecidable_ic0`；IC(0) 构建 `NumericalBreakdown` → 回退 BlockJacobi(32) | PCG **852 次收敛**，final `3.0738145e-7`，解残差 `3.3440805e-7` | 36 ms（repeat2 35 ms） | `iter_allocations=0`、`iter_pool_allocations=0`；首次 pool delta 9/92160B/grow 11；repeat2 delta 0、reuse 11、`precond_cache_hit=true` |
| `synth_spd_tridiag_scaled`（2048，6142） | 2048/3000 收敛，final `1.7484e-12`，54 ms | `symmetric_undecidable_ic0`；IC(0) 构建成功 | PCG **1 次收敛**，final `2.5272369e-13`，解残差 `2.5436086e-13` | 28 ms（repeat2 26 ms） | `iter_allocations=0`、`iter_pool_allocations=0`；首次 pool delta 9/149504B/grow 11；repeat2 delta 0、reuse 11、`precond_cache_hit=true` |

### 8.2 非对称 / 缺对角难例与诚实边界

| 矩阵（规模，nnz） | A0/legacy 迭代法 | A3 路由与处理 | A3 结果 | 耗时与零 GC |
| --- | --- | --- | --- | --- |
| `adder_dcop_03`（1813，11148） | GMRES/FGMRES/BiCGSTAB 均 300 未收敛 | 缺对角 → 最大匹配行置换；引擎置换后规则 `row_permuted:nonsymmetric_medium_ilu0`，预条件器 ILU(0) | FGMRES **23 次收敛**，final `3.0315389e-7`，解残差 `3.0315390e-7`；attempts=1 | 59 ms（wall 227 ms）；`iter_allocations=0`/`iter_pool_allocations=0`；首次 pool delta 75/1129472B/grow 77 |
| `gre_1107`（1107，5664） | GMRES/FGMRES 300/300 未收敛（rel 0.877），BiCGSTAB 300 未收敛（rel 10.7） | `nonsymmetric_medium_ilu0`，ILU(0) | 迭代链 FGMRES(300,final 117.94) → BiCGSTAB(300,final `8.4495e30`) → TFQMR(300,final 44.625) 均未收敛；**直接稀疏 LU 兜底成功**，`SparseLU`/`direct_sparse_lu`/`ExactLU`，0 次迭代，final `5.8126301e-10`，解残差同值；attempts=4，chain `FGMRES(m)->BiCGSTAB->TFQMR->SparseLU` | 168 ms（wall 298 ms）；零 GC；首次 pool delta 97/1489920B/grow 99/reuse 2 |
| `ASIC_100k`（99340，954163） | GMRES/FGMRES/BiCGSTAB 均 300 未收敛（rel 0.575/0.575/3.74） | 缺对角 → 行置换；`row_permuted:nonsymmetric_large_block_jacobi`；BlockJacobi 构建成功 | FGMRES **176 次收敛**，final `2.3949825e-6`，解残差同值；attempts=1 | 15525 ms（wall 16763 ms）；零 GC；首次 pool delta 75/71318528B/grow 77 |
| `twotone`（120750，1224224） | GMRES/FGMRES 300 未收敛（rel 0.996），BiCGSTAB 300 未收敛（rel 64.1） | 行置换；`row_permuted:nonsymmetric_large_block_jacobi`；BlockJacobi 构建失败 → 回退 SSOR | FGMRES+SSOR（0 次，`numerical_breakdown`）、BiCGSTAB+SSOR（0 次，`numerical_breakdown`）、TFQMR（300 次，final 489.745）均未收敛；**仍未收敛（诚实边界）** | 2462 ms（wall 3875 ms）；零 GC；首次 pool delta 97/94387200B/grow 99/reuse 2 |
| `turon_m`（189924，1690876） | GMRES/FGMRES/BiCGSTAB 均 300 未收敛 | 行置换；`row_permuted:nonsymmetric_large_block_jacobi`；BlockJacobi 构建失败 → 回退 SSOR | FGMRES+SSOR（300 次，final 616.248）、BiCGSTAB+SSOR（300 次，final `314901.13`）、TFQMR（300 次，final 586.452）均未收敛；**仍未收敛（诚实边界）** | 57641 ms（wall 58866 ms）；零 GC；首次 pool delta 97/188759040B/grow 99/reuse 2 |

说明：

- `bcsstk19` 与 `synth_spd_tridiag_scaled` 上 D-02 状态为 `Undecidable`，条件数估计因 power iteration/最小奇异值估计未收敛而记为 unavailable；路由仍按对称 `Undecidable` 规则选择 IC(0)，并在 IC(0) 失败时按确定性回退链降级，行为可由 `rule/reason/fallback_reason` 完整追溯。
- `gre_1107` 的迭代链失败后由直接稀疏 LU 兜底救援：直接法单测中 LU 因子 nnz 为 139679，残差 `5.81e-10`；`adder_dcop_03`、`bcsstk19` 的 `DirectSolverEngine.lu_solve` 单测残差分别约 `2.05e-11`、`1.1168e-8`。
- `twotone` 与 `turon_m` 超过直接法兜底规模阈值（且直接法不在其超大规模上盲目尝试），A3 如实返回 `converged=false` 与完整 attempts/失败码，不虚构收敛，也不把它们标记为已解决。
- A3 未对 A0 基线中其余所有难例逐一重测；上表为本次真实本地测量覆盖的矩阵，未实测项不虚构数字。

## 9. 兼容性、限制与未完成项

- 既有公开 API 与默认行为保持兼容：`sparse_lu_factor`、`ldlt_factor`、`solve`/`quick_solve` 等既有入口不变；A3 新能力以新增类型/函数和带 `with_*` 的配置显式启用。既有预条件器/迭代器实现保留，新增 `apply_into` 为零分配路径服务。
- `numeric_cholesky`/Cholesky 求解入口的内部尺寸助手改名为 `cholesky_solve_with_factor_sized`，公开的 `cholesky_solve_with_factor(factor, b)` 与 `cholesky_solve_many_with_factor(factor, rhs)` 提供无歧义的两参/多 RHS 调用；库内调用点已同步并通过全套测试。
- 本次只执行 Native 实测；Wasm 目标通过编译与单元测试验证同一 V128/标量路径，但未在本次运行真实矩阵性能对比。A2 的 Wasm Worker 协议/单线程回退边界保持不变，本机无 `SharedArrayBuffer + Worker + Atomics` 组合时仍回退单线程。
- A4（WebGPU）与 A5（最终叙事）不在 A3 范围；P-01 形式化证明边界与 Windows `\\?\` workaround 保持原样（详见 `README.md`）。
- 测量中的 `iteration_allocations`/`iteration_buffer_pool_allocations` 为 Workspace/池分配计数（见 5.1 口径说明），不是 GC 堆分配采样；未声称测量了 MoonBit 运行时 GC 堆内部计数。
