# 公开 API 命名、根门面与错误语义约定

本文记录 I-15 对 `lib.mbt` 根门面、各子包公开接口、checked / unchecked 边界与 `SparseError` 语义的核对结果。本文只记录现状与约定，不改变任何公开签名、默认行为或错误语义；如后续需要新增公开导出或调整 API，应作为独立 API 变更讨论并补充兼容性说明。

## 根门面 `lib.mbt` 的重导出范围

根门面按职责重导出以下主要公开符号：

| 范围 | 代表符号（非穷举） |
| :--- | :--- |
| 核心存储与转换 | `SparseMatrix`、`CooMatrix`、`CscMatrix`、`BSRMatrix`、`SellMatrix`、`LILMatrix`、`DIAMatrix`、`SparseError`、`from_dense` / `from_dense_checked`、`from_coo` / `from_coo_checked`、`from_csr_checked`、`to_coo` / `to_coo_checked`、`to_dense` / `to_dense_checked`、`transpose` / `transpose_checked`、`csr_to_sell` / `csr_to_sell_checked`、`sell_to_csr` / `sell_to_csr_checked`、`csr_to_csc` / `csr_to_csc_checked`、`csc_to_csr` / `csc_to_csr_checked`、`csc_to_coo` / `csc_to_coo_checked`、`coo_to_csc` / `coo_to_csc_checked`、`csr_to_bsr` / `csr_to_bsr_checked`、`bsr_to_csr` / `bsr_to_csr_checked`、`csr_to_lil` / `csr_to_lil_checked` / `lil_to_csr` / `lil_to_csr_checked` / `spmv_lil`、`csr_to_dia` / `csr_to_dia_checked` / `dia_to_csr` / `dia_to_csr_checked` / `spmv_dia`、`cols`、`read_mtx`、`write_mtx`、`read_csv_matrix`、`write_csv_matrix` |
| F1 构造、范数与基础工具 | `identity_matrix` / `identity_matrix_checked`、`diagonal_matrix` / `diagonal_matrix_checked`、`banded_matrix` / `banded_matrix_checked`、`from_index_fn` / `from_index_fn_checked`、`random_sparse_matrix`、`random_sparse_matrix_with_density`、`matrix_frobenius_norm`、`matrix_infinity_norm`、`matrix_max_abs_element`、`vector_l1_norm`、`vector_l2_norm`、`vector_infinity_norm`、`remove_below_threshold`、`drop_exact_zeros`、`merge_duplicate_coordinates`、`normalize_column_order`、`normalize_sparse_matrix`、`is_columns_sorted`、`pattern_union`、`pattern_intersection`、`pattern_difference`、`matrix_dimensions`、`matrix_nnz`、`matrix_density`、`matrix_sparsity`、`row_nnz`、`max_row_nnz`、`empty_rows`、`empty_columns`、`matrix_summary`、`MatrixSummary` |
| F2 稀疏算子 | `transpose_mul`、`transpose_ata_mul`、`kronecker_product`、`block_diagonal`、`BlockDiagonalEntry`、`elementwise_div`、`sparse_lower_triangular_solve`、`sparse_upper_triangular_solve`、`slice_matrix`、`slice_matrix_with_map`、`submatrix_by_indices`、`submatrix_by_indices_with_map`、`SparseSubmatrix` |
| F3 迭代求解、预条件器与 Cholesky 选项 | `bicgstab_solve` / `bicgstab_solve_with_iterations` / `bicgstab_solve_with_callback` / `bicgstab_solve_with_report`、`SSORPreconditioner`、`IC0Preconditioner`、`PreconditionerInfo` / `preconditioner_name`、`IterativeSolverReport`、`pcg_solve_typed_with_report` / `pcg_solve_with_report`、`cholesky_ordering` / `CholeskyOrderingInfo`，以及 `symbolic_cholesky` / `numeric_cholesky` 的 `ordered` / `permutation` 选项 |
| F4 特征值策略、图/填充度/健康诊断与重排序 | `EigenvalueTarget`、`lanczos_eigen_selected` / `lanczos_eigen_selected_with_options`、`arnoldi_eigen_selected` / `arnoldi_eigen_selected_with_residuals`、`select_lanczos_eigenpairs`、`select_arnoldi_ritz_values`、`eigenpair_residual_norm`、`EigenResidualSummary`、`summarize_lanczos_residuals` / `summarize_arnoldi_residuals`、`graph_structure_stats` / `GraphStructureStats`、`fill_in_analysis` / `FillInAnalysis`、`numerical_health_report` / `NumericalHealthReport`、`minimum_degree_ordering` / `approximate_minimum_degree_ordering` / `MinimumDegreeOrdering`、`experimental_reordering_comparison` / `ReorderingComparisonReport` / `ReorderingCandidateReport` |
| F5 稀疏 JSON I/O、结果导出、示例矩阵与文档 | `csr_to_json` / `csr_from_json` / `read_csr_json` / `write_csr_json`、`ExportFormat`、`export_vector`、`export_lanczos_eigenpairs` / `export_arnoldi_ritz_values`、`export_solver_report` / `export_iterative_solver_report`、`export_health_report` / `export_graph_structure_stats` / `export_fill_analysis`、对应 `write_*_file` 文件入口、`ExampleMatrix` / `example_*_matrix` / `example_matrix_catalog` |
| 稀疏算子与 SpMV | `matmul`、`bool_spgemm` / `bool_spgemm_checked`、`minplus_spgemm` / `minplus_spgemm_checked`、`spmv`、`spmv_simd`、`spmv_sell_scalar`、`spmv_sell_simd`、`spmv_lil`、`spmv_dia`、`pagerank` / `pagerank_with_initial` / `pagerank_checked` / `pagerank_with_report` / `PageRankOptions` / `PageRankReport` |
| 求解器 | `cg_solve`、`pcg_solve`、`pcg_solve_typed`、`pcg_solve_typed_with_callback`、`pcg_solve_typed_with_preconditioner`、`pcg_solve_preconditioned_with_iterations`、`gmres_solve`、`gmres_solve_with_callback`、`fgmres_solve*`、`minres_solve*`、`lsqr_solve*`、`tfqmr_solve*`、`bicgstab_solve*`、`quick_solve`、`solve`、`SolverConfig`、`SolverReport`、`SolverIteration`、`LinearSolver`、`Preconditioner`、`PreconditionerInfo`、`SSORPreconditioner`、`ILUTPreconditioner`、`BlockJacobiPreconditioner`、`PolynomialPreconditioner`、`sparse_lu_factor` / `sparse_lu_solve*` / `sparse_lu_refine`、稀疏直接法与特征值接口、结构秩接口 |
| 诊断与排序 | `apply_ordering`、`rcm_ordering`、`estimate_condition_number`、`estimate_conditioning`、`is_diagonally_dominant`、`is_positive_definite` / `is_positive_definite_checked`、`PositiveDefiniteStatus`、`is_symmetric`、`to_csc` / `to_csc_checked` |
| Wasm（仅在 wasm / wasm-gc 目标） | `run_sir_web_zero_copy`、`sir_result_ptr`、`sir_result_count` |

核对边界：

- 低层结构校验辅助函数 `csr_structure_valid` 未在根门面重导出，仍由 `src/core` 使用/公开；需要直接验证存储结构的调用方应从 `src/core` 导入。
- 本地算术 trait（`Zero`、`One`、`Inverse`、`SparseSemiring`、`SparseRing`、`SparseField`、`SparseMagnitude`，定义于 `src/core/arithmetic.mbt`）及 `Complex` 类型（定义于 `src/algebra/complex.mbt`）未列入根门面当前重导出列表；需要使用这些底层类型或为自定义标量实现 trait 的代码应从对应子包导入。这是当前导出边界，本次未擅自改动 `lib.mbt` 的 trait 导出；若需要根门面统一暴露，建议另开 API 兼容性 Issue 评估。
- `src/wasm` 的零拷贝导出仅在 `wasm` / `wasm-gc` 目标通过 `#cfg` 暴露；Native/JS 目标不承诺这些符号。

## checked / unchecked 命名与边界

命名约定以 `*_checked` 表示“先校验输入/存储，再返回 `Result[T, SparseError]`”：

- `*_checked` 入口：`from_dense_checked`、`from_coo_checked`、`from_csr_checked`、`to_coo_checked`、`to_dense_checked`、`transpose_checked`、各格式转换 `*_to_*_checked`、`csr_to_sell_checked`、`structural_rank_checked`、`is_structurally_singular_checked`、`is_positive_definite_checked`、`to_csc_checked` 等。校验失败返回 `Err(DimensionMismatch)` 等结构化错误，不 panic。
- `is_positive_definite_checked` 校验 CSR 存储结构与非有限值后，返回 `Result[PositiveDefiniteStatus, SparseError]`；`PositiveDefiniteStatus` 区分确定 SPD（`PositiveDefinite`）、确定非 SPD（`NotPositiveDefinite`）与不可判定（`Undecidable`）。原 `is_positive_definite -> Bool` 保持兼容，仅在 `Ok(PositiveDefinite)` 时返回 `true`，其余情况（含不可判定与校验错误）保守返回 `false`。
- 同名非 checked 入口保留既有返回类型与调用方式；例如 `from_dense` / `to_coo` / `transpose` 不返回 `Result`，调用方若需要结构校验应使用对应 `_checked` 入口（或共享校验函数）。
- 泛型 `spmv(csr, x)` 返回 `Result[Array[T], SparseError]`，因为维度、列索引和输入向量长度必须校验；它没有 `spmv_checked` 别名。`spmv_simd` 与 SELL 的 `spmv_sell_scalar` / `spmv_sell_simd` 为保持既有性能/兼容契约，在非法布局或长度时返回空数组 `[]`；调用方若需要结构化错误，应使用 CSR 的 `spmv`（SELL 的构造校验使用 `csr_to_sell_checked`）。
- `pcg_solve` 是保留的兼容入口，错误类型为 `Result[Array[Double], String]`；`pcg_solve_typed`、`pcg_solve_typed_with_callback` 等 typed 入口使用 `SparseError`。新代码应优先使用 checked / typed 入口并显式匹配 `SparseError`。

## `SparseError` 语义

`SparseError` 是 `pub(all) enum`，包含四个变体（并由 `@core` 提供 `Eq` 与 `Debug`）：

| 变体 | 语义边界 | 典型触发场景 |
| :--- | :--- | :--- |
| `DimensionMismatch` | 维度、形状、存储结构或参数与接口要求不兼容 | `from_dense_checked` 行长度不一致；checked 转换遇到非法 CSR/COO/CSC/BSR 存储或 `sigma <= 0`；`spmv` 的 `x` 长度/列索引越界；求解器 `b` 长度或方阵要求不匹配 |
| `NumericalBreakdown` | 数值参数非法或计算过程中出现非有限值/数值失效 | `tol <= 0`、非有限输入、零/负主元或曲率、Arnoldi/Givens/旋转 breakdown、非有限中间值 |
| `NotConverged` | 在给定迭代预算内未达到收敛阈值 | PCG/GMRES 达到 `max_iter` 仍未满足容差 |
| `StructuralSingular` | 稀疏模式不能支持满秩求解/分解的结构门禁拒绝 | Hopcroft-Karp 结构秩不足；CG/PCG/GMRES/Cholesky 等入口的 `is_structurally_singular` 前置门禁 |

补充约定：

- 显式逻辑列数（D-01）：`SparseMatrix`、`BSRMatrix`、`SellMatrix` 均保存显式 `cols` 字段，`cols(csr)` 直接返回该显式逻辑列数，不再由最大列索引推断；尾随空列、全零列、0 列、矩形与空矩阵的逻辑宽度会被保留。`spmv`（以及 SELL SpMV）要求输入向量长度等于显式 `cols`，列索引越界或 `cols < 0` 按 `DimensionMismatch`/畸形输入拒绝。`from_dense_checked`、`from_coo_checked`、`from_csr_checked` 等 checked 入口校验显式列数与存储边界；`from_csr_checked(values, col_indices, row_ptr, cols)` 可直接从原始数组构造并返回 `Result[SparseMatrix[T], SparseError]`。既有构造器函数签名保持不变；直接写 `SparseMatrix::{ ... }` 记录字面量的调用方需要显式补上 `cols` 字段（空矩阵/0 列为 `0`，旧推断行为需要迁移为显式逻辑列数）。`SellMatrix` 的矩形 SpMV 列数契约详见 [`docs/SELL_RECTANGULAR.md`](SELL_RECTANGULAR.md)。
- FFI 示例的整数返回码是 ABI 层约定，不是新的 `SparseError` 变体：`0` 成功；`1` 表示 `DimensionMismatch` 或前置参数校验失败；`2` 表示 `NumericalBreakdown`、`NotConverged` 或 `StructuralSingular`。`tools/numpy_ffi/ffi.mbt` 使用 typed PCG 入口并通过 `ffi_error_status` 映射到该返回码；详细 ABI 见 [`tools/numpy_ffi/README.md`](../tools/numpy_ffi/README.md)。

## 本次 I-15 核对结论

- 未发现需要在本 PR 修改公开签名或 `SparseError` 语义的缺陷；`pcg_solve` 与 typed PCG 的错误类型差异为既有兼容边界，已在文档与 FFI 示例中说明。
- FFI 示例已对齐当前 API：Native/Wasm 导出使用当前 rc3 `#export_name`；PCG 示例改用 `pcg_solve_typed` 并映射 `SparseError`；Wasm 路径已在当前工具链复测，Native 路径的构建与 DLL 链接前提已明确记录。
- 根门面未重导出 `csr_structure_valid`、算术 trait 与 `Complex` 的现状已记录为导出边界，不在本次擅自扩展公开 API。
- README 中已移除对已删除外部泛型生态的当前能力描述，改为本地算术层与当前 rc3 工具链说明；最小示例只依赖根门面 `lib.mbt`。

## F1 构造函数、格式闭环与基础数值工具约定

本次 F1 新增能力均基于显式 `cols` 模型，并已从根门面 `lib.mbt` 重导出：

- **构造器（F1-1/F1-2）**：`identity_matrix`、`diagonal_matrix`、`banded_matrix`、`from_index_fn` 提供 unchecked 版本（非法输入返回空矩阵，不 panic）及对应 `*_checked` 版本（返回 `Result[SparseMatrix[T], SparseError]`）。维度非法返回 `DimensionMismatch`；阈值/非有限生成值返回 `NumericalBreakdown`。`banded_matrix` 按偏移 `-lower_bandwidth..=upper_bandwidth` 接收对角数组并保留矩形、0 列与尾随空列。`random_sparse_matrix(rows, cols, nnz, seed)` 按种子确定性生成恰好 `nnz` 个互异坐标及非零整数值（转换为 `Double`），`random_sparse_matrix_with_density` 按 `round(density * rows * cols)`（half up）计算目标 `nnz`；非法密度返回 `NumericalBreakdown`，非法尺寸/容量返回 `DimensionMismatch`。
- **格式转换闭环（F1-3）**：既有 CSR/CSC/COO/BSR/SELL 双向转换均已保留显式 `cols`，并补齐 `sell_to_csr` / `sell_to_csr_checked`，使 CSR→SELL→CSR 往返成立；CSR/CSC/COO/BSR 通过 CSR 中心节点构成闭环。`sell_to_csr_checked` 校验 `sigma > 0`、行/块元数据、置换一致性、切片偏移、行长度与列边界，畸形输入返回 `DimensionMismatch`，unchecked 入口返回空 CSR 而不 panic。
- **范数与阈值（F1-4/F1-5）**：新增 `SparseMagnitude` 本地标量 trait（`magnitude(Self) -> Double`，覆盖本地整数/无符号整数/浮点/`BigInt` 及 `Complex`），范数、阈值过滤及 `from_index_fn` 以它作为泛型约束。矩阵/向量范数返回 `Result[Double, SparseError]`：畸形 CSR 返回 `DimensionMismatch`，`NaN`/`Inf` 或中间溢出返回 `NumericalBreakdown`；空矩阵、0 列矩阵范数为 `0.0`。`remove_below_threshold` 删除 `|value| < threshold` 的存储项（阈值须有限且非负），保留未涉及项顺序；`drop_exact_zeros`、`merge_duplicate_coordinates`、`normalize_column_order`、`normalize_sparse_matrix`、`is_columns_sorted` 全部保留显式 `cols` 与行数，畸形 CSR 返回 `DimensionMismatch`。
- **模式集合与摘要（F1-6/F1-7）**：`pattern_union` / `pattern_intersection` / `pattern_difference(a, b, keep_values)` 先对输入做规范化（排序、合并重复坐标、剔除精确零），再按非零位置做集合运算；`keep_values = true` 时保留左操作数值（union 的右侧独有位置保留右值），`false` 时写入 `One::one()`。维度不匹配（含显式 `cols`）或畸形 CSR 返回 `DimensionMismatch`。`matrix_dimensions`、`matrix_nnz`、`matrix_density`、`matrix_sparsity`、`row_nnz`、`max_row_nnz`、`empty_rows`、`empty_columns`、`matrix_summary`/`MatrixSummary` 的非零计数排除存储中的精确零但不去重；`empty_columns` 基于显式 `cols` 枚举 `0..<cols`（含尾随空列）；行列数为 0 时密度为 `0.0`、稀疏度为 `1.0`。

## F2 稀疏算子约定

F2 新增入口均基于显式 `cols` 模型并已从根门面 `lib.mbt` 重导出：

- **转置乘法（F2-1）**：`transpose_mul(a, x)` 计算 `Aᵀx`。对于 `rows × cols` 的 `A`，`x.length` 必须等于 `rows`（即 `Aᵀ` 的列数），结果长度等于 `A.cols`；`transpose_ata_mul(a, x)` 计算 `AᵀAx`，`x.length` 与结果长度均等于 `A.cols`，实现复用 `spmv` 与 `transpose_mul`。畸形 CSR 或长度不符返回 `Err(DimensionMismatch)`；空矩阵、矩形、0 列与尾随空列均保留对应逻辑维度。
- **Kronecker 积（F2-2）**：`kronecker_product(a, b)` 输出显式维度 `(mA*mB) × (nA*nB)`，坐标为 `(iA*mB+iB, jA*nB+jB)`、值为 `A[iA,jA] * B[iB,jB]`。输入先规范化（合并重复坐标、剔除精确零），输出按行主序且列有序、省略精确零乘积；空矩阵按维度乘积保留显式行列数（如 2×0 ⊗ 3×4 为 6×0）。畸形存储或维度乘积超过 `Int32` 返回 `Err(DimensionMismatch)`。
- **块对角组装（F2-3）**：`block_diagonal(blocks)` 返回 `(SparseMatrix, Array[BlockDiagonalEntry])`，其中 `BlockDiagonalEntry { row_offset, col_offset, rows, cols }` 给出每个输入块在组合矩阵中的偏移与维度。输入顺序决定块顺序；矩形块、0 行/0 列块和尾随空列均计入累计偏移与显式总 `cols`；空块列表返回 `0×0` 矩阵和空元数据。畸形块或累计维度溢出返回 `Err(DimensionMismatch)`。
- **逐元素除法保护（F2-4）**：`elementwise_div(numerator, denominator)` 先规范化两个输入（合并重复坐标、剔除精确零），仅在两者规范化非零支持的交集上计算除法。分子独有/分母独有位置以及分母显式零或重复坐标抵消为零的位置按**过滤**策略跳过（不执行除法）；行数或显式 `cols` 不一致、畸形 CSR 返回 `Err(DimensionMismatch)`。结果保留左侧显式 `cols` 与行数，并省略精确零结果。泛型约束为 `SparseField + Eq`，支持 `Double` / `Float` / `Complex`。
- **稀疏三角求解（F2-5）**：`sparse_lower_triangular_solve` / `sparse_upper_triangular_solve` 分别执行前代/回代，独立于 `numeric_cholesky` / `ldlt_factor` 等因子分解入口。求解前规范化重复坐标与显式零，要求方阵（`rows == explicit cols`）、右端向量长度等于 `rows`、规范化后存储项位于对角线下方/上方；非方阵、右端长度不符、非三角结构或畸形 CSR 返回 `Err(DimensionMismatch)`；非有限矩阵/右端、缺失或零主元、非有限中间值返回 `Err(NumericalBreakdown)`。允许任意非零正负主元，不要求对称或正定；`0×0` 系统返回空解。
- **切片与子块（F2-6）**：`slice_matrix(csr, row_start, row_end, col_start, col_end)` 使用半开行列范围，`submatrix_by_indices(csr, row_indices, col_indices)` 使用显式索引集合；两者越界/负索引/非法范围或畸形 CSR 返回 `Err(DimensionMismatch)`。范围切片显式 `cols = col_end - col_start`；索引切片显式 `cols = col_indices.length`，允许重复索引并按请求顺序生成重复行/列，保留选中坐标的原始存储值（含重复与显式零）。`slice_matrix_with_map` / `submatrix_by_indices_with_map` 返回 `SparseSubmatrix { matrix, row_indices, col_indices }`，映射数组给出每个输出行列对应的原矩阵索引。

## F3 迭代求解器、预条件器与 Cholesky 排序选项约定

- **F3-1 BiCGSTAB**：`bicgstab_solve` / `bicgstab_solve_with_iterations` 返回 `Result[..., SparseError]`，`bicgstab_solve_with_callback` 通过 `SolverIteration` 回调报告初始残差（迭代 0，`||b||_2`）及每步实际残差 `||b - A x_k||_2`。输入校验沿用 typed PCG/`SparseError` 约定：非法容差/迭代预算/非有限值返回 `NumericalBreakdown`，维度或显式 `cols` 不匹配返回 `DimensionMismatch`，结构奇异模式返回 `StructuralSingular`；breakdown 返回 `NumericalBreakdown`，迭代耗尽返回 `NotConverged`，返回解始终以真实残差校验，不静默输出 `NaN`/`Inf`。
- **F3-2 SSOR 预条件器**：`SSORPreconditioner::from_matrix(a, omega)` 要求方阵、有限值、非零有限对角元，且 `0 < omega < 2`；非法 `omega` 或数值问题返回 `NumericalBreakdown`，非方阵/列越界返回 `DimensionMismatch`。`Preconditioner::apply` 按 `(D + omega L)y = r`、`D y`、`(D + omega U)x = Dy` 并乘以 `omega(2 - omega)` 实现；提供 `omega()` / `size()` 访问器并实现 `PreconditionerInfo`（名称 `"SSOR"`）。
- **F3-3 IC(0) 预条件器**：`IC0Preconditioner::from_matrix(a)` 对规范化后的 CSR 校验方阵/显式 `cols`、对称性（相对尺度容差）、有限值与存在对角元，按输入下三角稀疏模式（含对角）执行零填充不完全 Cholesky 分解，不构造稠密分解；非方阵返回 `DimensionMismatch`，非对称/非正定/零主元/缺失对角/非有限返回 `NumericalBreakdown`。`apply` 执行稀疏前代/回代，`factor_nnz()` 报告稀疏因子项数；名称 `"IC(0)"`。
- **F3-4 预条件器接口**：保留既有 `Preconditioner::apply` 签名，新增 `PreconditionerInfo { fn name(Self) -> String }` 及公开 `preconditioner_name` 辅助函数，统一 Identity / Jacobi / ILU(0) / SSOR / IC(0) 的名称与访问风格；新预条件器可直接替换 `PCGSolver::with_preconditioner` / `pcg_solve_*_with_preconditioner` 中的预条件器，维度不匹配仍按 `DimensionMismatch` 传播。
- **F3-5 求解报告**：`IterativeSolverReport` 字段固定为 `solution`、`method_used`、`converged`、`failure_reason`（`"converged"` / `"dimension_mismatch"` / `"numerical_breakdown"` / `"not_converged"` / `"structural_singular"`）、`error : SparseError?`、`iterations`、`matrix_nnz`、`preconditioner_name`、`initial_residual_norm`、`final_residual_norm`、`residual_history`、`preconditioned_residual_history`、`elapsed_ms`；全部为数值/字符串/数组/枚举选项类型，不暴露裸内存指针。`pcg_solve_typed_with_report` 对应默认 Jacobi PCG 路径，`pcg_solve_with_report` 接受同时实现 `Preconditioner` 与 `PreconditionerInfo` 的具体预条件器并同时记录预条件前（残差范数）与预条件后（预条件残差范数）历史；`bicgstab_solve_with_report` 报告无预条件 BiCGSTAB（名称 `"None"`，两个历史字段一致）。
- **L-03 Cholesky 排序选项**：`symbolic_cholesky` 与 `numeric_cholesky` 增加向后兼容的可选参数 `ordered? : Bool = false` 与 `permutation? : Array[Int32] = []`。默认调用保持 natural-order 行为不变；`ordered = true` 使用 `cholesky_ordering(a)` 给出的确定性最小度排序；显式非空 `permutation`（约定 `permutation[new_index] = old_index`，与 `apply_ordering` 一致）优先于 `ordered`。非法置换长度/重复/越界值、非方阵或显式 `cols` 不符返回 `DimensionMismatch`；非正定或非有限值返回 `NumericalBreakdown`。`CholeskyOrderingInfo` 同时提供 `permutation` 与 `inverse_permutation`；ordered/numeric 因子满足 `P A Pᵀ = L Lᵀ`。

## F4 特征值策略、图/填充度/健康诊断与重排序约定

- **F4-1 特征值选择策略**：新增 `EigenvalueTarget`（`LargestAlgebraic` / `SmallestAlgebraic` / `LargestMagnitude` / `SmallestMagnitude`）。`lanczos_eigen_selected` / `lanczos_eigen_selected_with_options` 面向实对称矩阵（非对称输入返回 `NumericalBreakdown`），`arnoldi_eigen_selected` / `arnoldi_eigen_selected_with_residuals` 面向非对称 Arnoldi Ritz 值（代数目标按 Ritz 值实部比较）；同时提供对已有报告的纯选择入口 `select_lanczos_eigenpairs` / `select_arnoldi_ritz_values`。`k <= 0` 或非法 `tol`/`max_iter` 返回 `NumericalBreakdown`，`k > n`、空矩阵或畸形形状返回 `DimensionMismatch`；直接求解入口先获取完整投影谱再按目标选择，因此 Krylov 基不足时按底层入口返回 `NotConverged`/`NumericalBreakdown`，不虚构未收敛结果。
- **F4-2 特征对残差指标**：`eigenpair_residual_norm(a, lambda, x)` 显式计算 `||A x - lambda x||_2`（方阵、有限值、向量长度校验；畸形/矩形/长度不符返回 `DimensionMismatch`，非有限返回 `NumericalBreakdown`）。`summarize_lanczos_residuals` / `summarize_arnoldi_residuals` 返回 `EigenResidualSummary`，在无样本或非有限样本时将 `available` 置为 `false`、`status = "unavailable"` 且数值字段为 `None`；可用时汇总最小/最大/平均残差与收敛计数。`boundary_note` 明确说明残差是诊断量，不是对特征值/特征向量误差的保证上界。
- **F4-3 图结构统计**：`graph_structure_stats` 要求有限、方阵且结构合法的 CSR（畸形或矩形返回 `DimensionMismatch`，非有限返回 `NumericalBreakdown`）。统计基于 `to_adjacency_list_checked` 的归一化有向邻接表（重复边先合并、精确零剔除、目标排序去重）：`degrees` 为出度，`in_degrees` 为入度，`degree_distribution` 为出度直方图，`isolated_nodes` 为无任何入/出边的节点，`self_loops` / `self_loop_count` 统计自环，连通分量按归一化边视为无向并按最小节点顺序给出 `component_count` / `component_sizes`。空 `0x0` 矩阵返回全零/空结果。
- **F4-4 填充度分析**：`fill_in_analysis` 仅做符号 Cholesky 结构分析，不做数值分解；支持与 `symbolic_cholesky` 相同的 `ordered?` / `permutation?` 选项（显式置换优先于 `ordered`）。输出 `original_nnz`（输入存储非零数）、`original_lower_nnz`（置换后输入下三角含对角唯一结构项）、`factor_nnz`（符号因子项数）、`fill_nnz`、`fill_ratio = fill_nnz / original_lower_nnz` 与 `factor_to_matrix_ratio = factor_nnz / original_nnz`（分母为 0 时比例取 `0.0`），并返回实际应用的 `permutation`。错误语义与 `symbolic_cholesky` 一致。
- **F4-5 数值健康报告**：`numerical_health_report` 汇总 `square`、`symmetric`、三值 `positive_definite_status` 及显式标签 `positive_definite_label`（`"positive_definite"` / `"not_positive_definite"` / `"undecidable"`）、`diagonally_dominant`、可选 `condition_number_estimate` 与 `conditioning`、`structural_rank`、`structurally_singular` 与保守 `singularity_risk`（`"structural_singular"` / `"unknown"` / `"numerical_singularity"` / `"ill_conditioned"` / `"low"`）。`Undecidable` 保持为独立状态并写入 `notes`，绝不报告为确定 SPD；条件数不可用时为 `None` 且风险为 `"unknown"`。畸形 CSR 返回 `DimensionMismatch`，非有限值返回 `NumericalBreakdown`。
- **L-01 / L-02 最小度与近似最小度排序**：新增公开 `minimum_degree_ordering`（确定性贪心最小度，平局取最小节点号）与 `approximate_minimum_degree_ordering`（不依赖外部库的商图/元素吸收 AMD 风格近似最小度，平局取最小节点号），均返回 `MinimumDegreeOrdering { permutation, inverse_permutation }`，约定 `permutation[new_index] = old_index` 与 `apply_ordering` 一致。畸形、非方阵或显式 `cols` 不符返回 `DimensionMismatch`，非有限值返回 `NumericalBreakdown`，空 `0x0` 矩阵返回空置换。
- **F4-6 重排序候选对比（实验接口）**：`experimental_reordering_comparison` 明确标注为实验接口（函数名、报告与候选记录均含 `experimental = true`，并带 `disclaimer`），对比 `natural`、`rcm`、`minimum_degree`、`approximate_minimum_degree` 候选的带宽、归一化 `nnz` 与符号 Cholesky 预解结构（`symbolic_factor_nnz` / `fill_nnz` / `fill_ratio`），并给出 `best_bandwidth` / `best_fill`。仅作结构指标对比，不保证求解收敛或数值精度；错误语义与方阵有限校验一致。

## F5 稀疏 JSON I/O、结果导出、示例矩阵与文档约定

- **F5-1 CSR JSON I/O**：`csr_to_json(csr)` / `csr_from_json(text)` 使用固定对象字段 `rows`、`cols`、`row_ptr`、`col_indices`、`values`；`cols` 为显式逻辑列数，允许 0 列、矩形、尾随空列、空矩阵、重复坐标与显式零，从而与稠密 CSV / Matrix Market 区分并支持无损往返。畸形 JSON、缺失/错类型字段、非整数/负数索引、`rows` 与 `row_ptr.length()-1` 不符、非单调 `row_ptr`、越界列索引或值/列长度不符返回 `DimensionMismatch`；非有限值（含数值溢出）返回 `NumericalBreakdown`。`read_csr_json` / `write_csr_json` 为文件 checked 入口，写入前完成校验与序列化，I/O 失败映射 `NumericalBreakdown`；文件 I/O 仅 `native`/`wasm` 可用，其他目标文本级入口可用。
- **F5-2 结果导出**：新增 `ExportFormat { Text, Csv, Json }`；`export_vector`、`export_lanczos_eigenpairs`、`export_arnoldi_ritz_values`、`export_solver_report`、`export_iterative_solver_report`、`export_health_report`、`export_graph_structure_stats`、`export_fill_analysis` 均返回 `Result[String, SparseError]`，字段名与现有报告类型一致；每个类型另有 `write_*_file(path, data, format)` 文件入口。遇到非有限数值、负残差/计数、非法数组/报告字段返回 `NumericalBreakdown`，且文件写入在序列化校验之后执行，失败时不创建或覆盖目标文件。可选条件数 `None` 导出为文本 `none` / CSV 空单元格 / JSON `null`。
- **F5-3 新算子基准**：`test/f5_new_operators_benchmark_test.mbt` 通过现有 `moon bench` 入口为 F1 范数、模式并/交/差、Kronecker 积及 F2 转置/逐元素除法/切片提供小规模基准；每个 benchmark 先执行手算/稠密对拍正确性断言。复杂度与复现方式记录在 [`NEW_OPERATOR_BENCHMARKS.md`](NEW_OPERATOR_BENCHMARKS.md)，不写入未实测的通用性能数字；真实矩阵性能实证仍见 [`PERFORMANCE_REPORT.md`](PERFORMANCE_REPORT.md)。
- **F5-4 示例矩阵**：`src/algebra/example_matrices.mbt` 提供 SPD、对称不定、非对称、奇异、矩形（含尾随空列）与图（自环/孤立节点）六个小型 `SparseMatrix[Double]` 示例，根门面重导出 `example_*_matrix`、`example_matrix_catalog` 与 `ExampleMatrix { name, purpose, matrix }`；清单与用途见 [`EXAMPLE_MATRICES.md`](EXAMPLE_MATRICES.md)。
- **F5-5 API 与数学说明文档**：新增 [`API_REFERENCE.md`](API_REFERENCE.md)，集中整理公开函数用途、参数、前提假设、返回错误与参考公式，明确 PCG/Cholesky 的 SPD 前提、LDLT 对称不定范围、GMRES 非对称/对称不定边界、Lanczos 仅对称、Arnoldi Ritz 残差非误差保证以及三值 SPD/条件数估计的保守边界；文档章节与 README 相互链接并关联 `API_CONVENTIONS.md`、`PERFORMANCE_REPORT.md`、`NEW_OPERATOR_BENCHMARKS.md` 与 `EXAMPLE_MATRICES.md`。

## 0.11.0 功能补齐 API 约定

- **LIL / DIA 存储**：`LILMatrix` 使用真实行列表 `row_col_indices` / `row_values`，`DIAMatrix` 使用真实对角偏移 `offsets`（`offset = col - row`）与紧凑 `diagonals`；均提供 `empty` / `new` / `from_csr(_checked)` / `to_csr(_checked)` / `spmv` 类型方法与自由函数。LIL 保留行内顺序、重复坐标、显式零与显式 `cols`；DIA 的 CSR→DIA 转换对重复坐标求和、省略精确零并仅保存含非零的对角，偏移必须落在 `-(rows-1)..<=cols-1` 且唯一、对角长度必须匹配。畸形/越界返回 `DimensionMismatch`，非有限值/溢出返回 `NumericalBreakdown`。
- **PageRank**：`pagerank(graph, damping, tol, max_iter)` / `pagerank_with_initial(graph, initial, damping, tol, max_iter)` / `pagerank_checked(graph, initial, options)` / `pagerank_with_report(graph, initial, options)`；CSR 约定 `graph[i,j]` 为节点 `j -> i` 的非负转移权重并按列和归一化；悬挂列均匀分配；严格校验 `0<damping<1`、有限正 `tol`、正 `max_iterations`、初始向量长度/非负/有限/正和；残差历史为每轮 `||r_{k+1}-r_k||_1`；未收敛报告 `not_converged` / `Some(NotConverged)`，验证错误按 `SparseError` 返回。
- **Bool / MinPlus 半环稀疏乘积**：`bool_spgemm(_checked)` 使用 `AND` 乘、`OR` 加，输出只存 `true`、列索引升序且重复输入按 OR 合并；`minplus_spgemm(_checked)` 使用 `+` 乘、`min` 加，加法单位 `+∞` 由“无存储项”隐式表示，有限 `0.0` 保留不剔除，输入 `NaN`/`±∞` 返回 `NumericalBreakdown`，有限和溢出到非有限值的候选省略，输出不含 `NaN`/无穷；支持显式 `cols`、矩形、空、0 列与尾随空列，维度/畸形错误 `DimensionMismatch`。
- **新迭代法 / 预条件器 / 稀疏 LU**：`fgmres_*`（灵活 GMRES(m)）、`minres_*`（对称不定 Lanczos + Givens/QR）、`lsqr_*`（Golub-Kahan 双对角化，不构造 `A^T A`）、`tfqmr_*`；`ILUTPreconditioner`（ILUT(p, τ)）、`BlockJacobiPreconditioner`、`PolynomialPreconditioner`（Neumann 多项式）；`sparse_lu_factor` / `sparse_lu_solve` / `sparse_lu_solve_transpose` / `sparse_lu_solve_many` / `sparse_lu_refine`（Gilbert-Peierls 左看稀疏 LU、部分主元、无 dense n×n）。
- **排序与特征值扩展**：`colamd_ordering(_checked)` 基于列交图/商图 + 强吸收 + 质量消除，矩形按 `cols` 排序；`shift_invert_lanczos_eigen*` 支持 `ShiftInvertSolver::{SparseLU, Cholesky, LDLT}` 与显式 solve 回调；`generalized_lanczos_eigen*` 以 Cholesky 白化求解 `A x = λ M x` 并复用三值 SPD 校验；`restarted_arnoldi_eigen*` 提供显式重启与残差更新；`real_schur_decomposition` / `real_schur_reorder` 提供实 Schur 分解、实/复特征值与块重排。全部 `*Report` 类型包含收敛状态、失败原因、`SparseError?` 与残差摘要；非收敛/缺陷矩阵边界如实标注，不虚构误差保证。
- **0.11.0 基线**：native/wasm（含 release）441/441、test 437/437、wasm-gc/js 427/427、Harness 130/130、mutation 70/70、prove 4 valid（仅模型证书，P-01 阻塞说明不变）。

## A-03 合约运行时错误统一（panic → Result）

- 生产合约 `src/contracts.mbt` 的 C1–C6 已统一返回 `Result[..., SparseError]`；原 `contract_assert`（打印 `contract violation: ...` 后 `panic()`）已从生产合约实现移除。畸形输入、非法参数与后置条件检查失败均以 `SparseError` 表达，不再 panic。
- 错误映射口径：畸形 CSR、非方阵/维度或向量长度不匹配、非法置换、非对称输入（`rcm`）返回 `DimensionMismatch`；非有限数值、非对称/非 SPD、非正或非有限对角/曲率、预条件残差异常与后置条件数值检查失败返回 `NumericalBreakdown`；达到 `MAX_ITERATIONS` 未收敛返回 `NotConverged`。`SparseError` 枚举定义与语义未作任何修改。
- 合法输入的结果语义保持不变：转换/转置/置换结果、RCM 置换、对称性诊断与 PCG 迭代次数/残差范数均与迁移前一致。`bandwidth` 保持 `-> Int32`，对畸形 CSR 返回 `0` 而不 panic；`MAX_ITERATIONS`、`PcgOutcome`、`is_permutation`、`is_positive_definite` 签名未变。
- 公开签名变更仅涉及 `hp0200/moonbit-sparse-math/src` 包的合约入口（不是 `lib.mbt` 根门面重导出符号），调用方需显式处理 `Result` 或 `.unwrap()`：

| 函数 | 迁移前 | 迁移后 |
| --- | --- | --- |
| `csr_to_coo` | `-> @core.CooMatrix[Double]` | `-> Result[@core.CooMatrix[Double], @core.SparseError]` |
| `transpose` | `-> @core.SparseMatrix[Double]` | `-> Result[@core.SparseMatrix[Double], @core.SparseError]` |
| `permute` | `-> @core.SparseMatrix[Double]` | `-> Result[@core.SparseMatrix[Double], @core.SparseError]` |
| `rcm` | `-> Array[Int32]` | `-> Result[Array[Int32], @core.SparseError]` |
| `is_symmetric` | `-> Bool` | `-> Result[Bool, @core.SparseError]` |
| `pcg` | `-> Result[PcgOutcome, String]` | `-> Result[PcgOutcome, @core.SparseError]` |

- `test/contracts_test.mbt` 已覆盖 C1–C5 畸形 CSR / 非法置换 / 矩形 / 非对称输入与 C6 各类 `SparseError` 失败路径（均返回 `Err` 且无 panic）。

## 形式化验证边界与 P-01 阻塞记录

- `src/contracts.mbt` 的 C1–C6 是 A-03 落地后的 `Result[..., SparseError]` **运行时合约**，状态保持 `unknown / runtime-only`，不是机器证明；畸形输入、前置条件失败、数值失败与后置条件失败按 `SparseError` 返回。
- `moon prove src/contracts_proof` 当前的 4 条 `proven`（P1–P4）仅为 `FixedArray<Int32>` / `Int32` 独立模型证书，只覆盖排列、带宽非负与恒等重排等模型属性；不代表生产 CSR、求解器、浮点容差、SIMD、FFI 或 Wasm 导出实现已被证明。
- P-01 全量生产代码形式化证明已确认被当前 MoonBit rc3 `moonc-prove` 前端阻塞：前端不支持生产代码使用的 `Array`、`Double`、`String`、`Result`、SIMD、FFI，且缺少 IEEE-754/误差界、结构体/枚举/可变数组语义与生产实现↔模型精化关系；无法在不公理化、不降级前提下完成全量证明。`#169` 假全覆盖分支已清理并关闭，不合并；main 不含 `proof/` 或 `tools/formal_proof/` 伪流水线。
- Windows `moon prove` 的 `\\?\` verbatim 路径异常保留 `tools/prove_windows.ps1` workaround；该脚本通过 `moonc-prove -prove-whyml` 等价复算当前输出 `valid: 4 / invalid: 0`，仅验证上述模型证书，不代表生产代码证明。
- 后续在 MoonBit 官方补齐验证前端能力、引入外部精化验证框架或单独立项长期验证专项后，再重新评估 P-01；详细边界见 [`docs/CONTRACTS.md`](CONTRACTS.md)、[`../docsCONTRACTS.md`](../docsCONTRACTS.md) 与 [`../VERIFICATION.md`](../VERIFICATION.md)。
