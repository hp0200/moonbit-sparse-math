# moonbit-sparse-math

[![CI](https://github.com/hp0200/moonbit-sparse-math/actions/workflows/ci.yml/badge.svg)](https://github.com/hp0200/moonbit-sparse-math/actions/workflows/ci.yml)
[![mooncakes](https://img.shields.io/badge/mooncakes-v0.11.0-green)](https://mooncakes.io/docs/#/hp0200/moonbit-sparse-math)

> 面向 WebAssembly 与 Native 的纯 MoonBit 稀疏线性代数库：基于 MoonBit **rc3** 工具链（`moon 0.1.20261218`、`moonc v1.0.0-rc3+59b6157b9`）与本地算术层，**零 Luna 依赖、无外部泛型生态依赖、无 METIS/BLAS/LAPACK/MKL 依赖**；核心算法全部位于 MoonBit `.mbt`。

📊 [SuiteSparse 真实矩阵性能实证报告](docs/PERFORMANCE_REPORT.md) · 📈 [架构 A0 Profiling 基线报告](docs/ARCH_A0_BASELINE.md) · 🧱 [架构 A1 内存层与后端抽象](docs/ARCH_A1_MEMORY_BACKEND.md) · 🔥 [架构 A2 英雄内核](docs/ARCH_A2_HERO_KERNELS.md) · 🧮 [架构 A3 求解管线与零 GC 迭代](docs/ARCH_A3_SOLVER_PIPELINE.md) · ⚡ [架构 A4 WebGPU 与零拷贝管线](docs/ARCH_A4_WEBGPU_ZERO_COPY.md) · 📐 [SELL 矩形矩阵契约](docs/SELL_RECTANGULAR.md) · 📘 [API 命名与错误语义约定](docs/API_CONVENTIONS.md) · 📚 [公开 API 参考与数学说明](docs/API_REFERENCE.md) · 🧪 [验证体系总览](VERIFICATION.md) · 🧭 [新算子基准与复杂度](docs/NEW_OPERATOR_BENCHMARKS.md) · 🧩 [示例矩阵](docs/EXAMPLE_MATRICES.md) · 🛡️ [合约与 P-01 阻塞记录](docs/CONTRACTS.md)

## 能力矩阵

| 维度 | 已实现能力 |
| :--- | :--- |
| 存储格式 | CSR、CSC、COO、BSR、SELL-C-σ、LIL、DIA；统一保留显式 `cols`（支持空矩阵、0 列、尾随空列与矩形），提供 checked 往返转换与 SpMV |
| 稀疏算子 | 标量 / V128 SIMD SpMV、泛型 SpGEMM、Bool 与 MinPlus 半环稀疏乘积、F2 算子（`transpose_mul` / `transpose_ata_mul` / Kronecker 积 / 块对角 / 逐元素除法 / 切片 / 子块 / 三角求解）、PageRank 幂迭代 |
| 英雄内核与并行运行时 | Native 持久线程池（原子动态取块、静态均衡分块、统计）、64B 对齐 SELL-C-σ/BSR SpMV 主路径与自动调优/负优化回退、两阶段 SpGEMM（`SymbolicPlan` 符号缓存 + `Workspace` 复用）、SIMD 向量内核 `dot`/`norm2`/`axpy` 与求解器复用；Wasm 同路径 V128、Worker/SharedArrayBuffer 协议探测与显式单线程回退 |
| 求解管线（A3） | 自动预条件路由（诊断驱动、规则可解释、可配置覆盖）、零 GC Workspace 迭代循环（PCG/GMRES/FGMRES/BiCGSTAB/TFQMR）、方法回退链与显式失败码、直接稀疏 LU 兜底、增强报告（残差/迭代历史、后端、尝试链、缓存/零分配统计）、直接法符号/数值分离与多 RHS/shift-invert 复用 |
| WebGPU 与零拷贝（A4） | 可选 WebGPU 卸载（js 目标真实 WGSL kernel 计划/能力探测/回读容差对拍/显式回退 Portable；SpMV、dot、norm2、axpy、Jacobi/Polynomial 预条件）、流式分块 MTX/CSV 解析直写 Workspace、零拷贝/单次拷贝端到端视图管线（Managed / JS TypedArray / SharedArrayBuffer / Native raw pointer + 64B 对齐 Workspace staging）、拷贝次数与峰值内存报告 |
| 迭代与预条件求解器 | CG、PCG、GMRES、FGMRES(m) 灵活预条件、MINRES、LSQR、TFQMR、BiCGSTAB；预条件器 Identity / Jacobi / SSOR / ILU(0) / ILUT(p, τ) / IC(0) / Block-Jacobi / Polynomial；统一回调、迭代次数与诊断报告；全部预条件器提供零分配 `apply_into` |
| 直接法 | 稀疏 Cholesky（消去树、符号/数值分解、排序选项）、对称不定 LDL^T（1×1/2×2 块主元）、非对称稀疏 LU（部分主元、转置求解、多 RHS、残差校正迭代精化）；LU/LDLT/Cholesky 符号/数值分离 API 与 `DirectSolverEngine` 缓存复用 |
| 特征值 | 对称 Lanczos（deflation/选择目标）、Arnoldi Ritz 值、shift-and-invert Lanczos（复用稀疏 LU / Cholesky / LDLT 或显式 solve 回调）、广义对称特征值 `A x = λ M x`（Cholesky 白化 + D-02 三值 SPD 校验）、重启 Arnoldi、实 Schur 分解与块重排 |
| 诊断 / 图 / 填充 / 健康 | 对称性、三值正定性（`PositiveDefinite` / `NotPositiveDefinite` / `Undecidable`）、对角占优、条件数估计、结构秩/结构奇异门禁、图结构统计、符号 Cholesky 填充度分析、数值健康报告 |
| 排序 | RCM、确定性最小度、AMD 风格近似最小度、COLAMD 风格列近似最小度（列交图/商图 + 质量消除，支持矩形按列排序） |
| I/O / FFI / Wasm | Matrix Market `.mtx`、CSV、CSR JSON、Text/CSV/JSON 结果导出与文件写出、流式分块 MTX/CSV 解析、Python/NumPy FFI（Native `ctypes` / Wasm `wasmtime`）、Wasm 线性内存零拷贝演示 |

## 快速开始

### 便捷求解

```mbt check
test "README quick_solve" {
  let dense : Array[Array[Double]] = [
    [4.0, 1.0, 0.0],
    [1.0, 3.0, 1.0],
    [0.0, 1.0, 2.0],
  ]
  let b : Array[Double] = [1.0, 2.0, 3.0]
  let x = quick_solve(dense, b).unwrap()
  assert_true((x[0] - 0.2222222222222222).abs() < 1.0e-8)
  assert_true((x[1] - 0.1111111111111111).abs() < 1.0e-8)
  assert_true((x[2] - 1.4444444444444444).abs() < 1.0e-8)
}
```

`quick_solve` 自动完成稠密矩阵转 CSR 与算法路由，并返回 `Result[Array[Double], SparseError]`；奇异、维度不匹配或数值分解失败均返回 `Err`。

### 专家求解与报告

```mbt check
test "README expert solve" {
  let a = from_dense(
    [
      [4.0, 1.0, 0.0],
      [1.0, 3.0, 1.0],
      [0.0, 1.0, 2.0],
    ],
    0.0,
  )
  let config = SolverConfig::new(1.0e-10, 200, false)
  let report = solve(a, [1.0, 2.0, 3.0], config).unwrap()
  assert_eq(report.method_used, "Cholesky")
  assert_true(report.iterations >= 0)
  assert_true(report.residual < 1.0e-9)
}
```

`solve` 返回 `Result[SolverReport, SparseError]`：小规模 SPD 走 Cholesky，大规模 SPD 走 PCG，非 SPD 走 GMRES，并记录算法名、迭代次数与残差。

### 新能力示例（PageRank / 半环 / LIL / DIA）

```mbt
// PageRank：CSR 约定 graph[i, j] 为节点 j -> i 的非负转移权重
let graph = from_dense([[0.0, 0.0], [1.0, 0.0]], 0.0)
let options = PageRankOptions::new(0.85, 1.0e-10, 200)
let report = pagerank_with_report(graph, [], options)
let ranks = report.ranks

// Bool 半环 SpGEMM（AND 乘、OR 加）与 MinPlus 半环 SpGEMM（+ 乘、min 加）
let bool_product = bool_spgemm(bool_a, bool_b)
let shortest_paths = minplus_spgemm(weight_a, weight_b)

// LIL / DIA 存储变体：真实行列表 / 对角偏移布局，保留显式 cols
let lil = LILMatrix::from_csr_checked(csr)
let lil_spmv = spmv_lil(lil, x)
let dia = DIAMatrix::from_csr_checked(csr)
let dia_spmv = spmv_dia(dia, x)
```

## 功能说明与边界

### 存储格式（`src/core/`）

- **CSR / CSC / COO / BSR / SELL-C-σ**：双向往返转换；`SparseMatrix`、`CSC`、`COO`、`BSR`、`SELL` 等均保留显式逻辑列数，支持矩形、空矩阵、0 列与尾随空列。SELL 提供标量与 slice-major V128 SIMD SpMV。
- **LIL（List of Lists）**：`LILMatrix { rows, cols, row_col_indices, row_values }` 真实按行列表存储；`LILMatrix::from_csr(_checked)` / `to_csr(_checked)` / `spmv` 与自由函数 `csr_to_lil(_checked)`、`lil_to_csr(_checked)`、`spmv_lil` 保留行内顺序、重复坐标、显式零与显式 `cols`；结构错误 `DimensionMismatch`，非有限值/溢出 `NumericalBreakdown`。
- **DIA（Diagonal）**：`DIAMatrix { rows, cols, offsets, diagonals }` 按 `offset = col - row` 紧凑存储对角；`DIAMatrix::from_csr(_checked)` / `to_csr(_checked)` / `spmv` 与 `csr_to_dia(_checked)`、`dia_to_csr(_checked)`、`spmv_dia` 校验偏移范围、偏移唯一性与对角长度；CSR→DIA 重复坐标求和、精确零省略、仅保存含非零的对角。

### 算子与 PageRank

- **SpMV / SIMD**：泛型 CSR SpMV 基于本地 `SparseRing`；`Double` CSR 使用双 `f64x2` 累加器；SELL 标量与 SIMD 路径均保留显式列数契约。
- **A2 英雄内核（`src/runtime/`、`src/core/vector_kernels.mbt`）**：`HeroSellMatrix`/`HeroBsrMatrix` 对齐布局与 `HeroKernelEngine` 显式计划路径；`spmv_auto` 按平均行非零数选择 σ=2/4 并在填充比过高时回退 CSR 分块；`HeroAutoTuner` 以内容指纹缓存真实计时决策，对负优化路径（如 `turon_m` SELL σ2 短行区间）显式标量回退并写入原因；两阶段 SpGEMM 符号阶段走 `SymbolicPlan` 缓存、数值阶段复用 `Workspace` scratch/acc/touched 并一次性分配精确输出；向量内核与求解器点积/范数/axpy 复用同一 V128/SIMD 实现。Native 线程池仅在规模达到阈值且目标为 native 时启用真实 OS 线程，否则显式串行；Wasm Worker 能力由真实探针判定，不可用时 `plan_wasm_worker_job` 返回带原因的 `SingleThreadFallback`。
- **SpGEMM 与半环乘积**：常规泛型 SpGEMM 基于 SPA/bitset；Bool 半环输出仅 `true` 位置（`AND` 乘、`OR` 加）；MinPlus 半环（`+` 乘、`min` 加）以无存储项隐式表示 `+∞`，有限 `0.0` 保留不剔除，输入 `NaN`/`±∞` 返回 `NumericalBreakdown`，溢出到非有限值的候选省略且输出不含 `NaN`/无穷；提供 `*_checked` 入口。
- **F2 算子**：转置乘、`AᵀA` 乘、Kronecker 积、块对角、逐元素除法、上下三角求解、切片/子矩阵及映射版本。
- **PageRank**（`src/algebra/pagerank.mbt`）：标准幂迭代主路径；输入 CSR 按列归一化（`graph[i,j]` 为 `j -> i` 权重），悬挂列（列和 0）将质量均匀分配给全部节点；支持阻尼 `0<d<1`、初始向量、容差、最大迭代；返回 `PageRankReport`（排名、迭代次数、残差历史、最终残差、`converged`、`failure_reason`、`error`）。提供 `pagerank`、`pagerank_with_initial`、`pagerank_checked`、`pagerank_with_report`。

### 求解器、预条件器与直接法

- **迭代法**：CG / PCG / GMRES / FGMRES(m)（支持逐步变化预条件器）/ MINRES（对称不定）/ LSQR（矩形最小二乘，不构造正规方程）/ TFQMR / BiCGSTAB；统一校验维度、非有限值、结构奇异与收敛预算，支持回调、迭代次数与诊断报告。
- **预条件器**：Identity / Jacobi / SSOR / ILU(0) / ILUT(p, τ) / IC(0) / Block-Jacobi（块内 partial-pivot LU）/ Polynomial（Neumann 多项式）；统一实现 `Preconditioner` 与 `PreconditionerInfo`。
- **直接法**：`symbolic_cholesky` / `numeric_cholesky` / `cholesky_solve`（含 `ordered` / `permutation` 选项）；`ldlt_factor` / `ldlt_solve`（1×1/2×2 块主元）；非对称稀疏 LU `sparse_lu_factor` / `sparse_lu_solve` / `sparse_lu_solve_transpose` / `sparse_lu_solve_many` / `sparse_lu_refine`（Gilbert-Peierls 左看稀疏 LU、部分主元、无 dense n×n 存储）；新增 `sparse_lu_symbolic`/`sparse_lu_numeric`、`ldlt_symbolic`/`ldlt_numeric_with_symbolic`、`numeric_cholesky_with_pattern`、`cholesky_solve_with_factor`/`cholesky_solve_many_with_factor` 与 `structural_row_permutation`。
- **A3 求解管线（`src/runtime/solver_*.mbt`、`direct_reuse.mbt`）**：`SolverPipelineEngine` 提供诊断驱动的可解释自动预条件路由（`route_preconditioner`、`PreconditionerDiagnostics`、`AutoPreconditionerConfig`）、Workspace 零分配 PCG/GMRES/FGMRES/BiCGSTAB/TFQMR 循环、方法/预条件器确定性回退链、显式失败码与直接稀疏 LU 兜底；`SolverPipelineReport` 记录后端、路由/回退原因、完整残差/迭代历史、尝试链、Workspace/预条件器/符号计划命中与零分配增量。`DirectSolverEngine` 缓存 LU/LDLT/Cholesky 符号计划与数值因子、支持多 RHS 与 shift-invert 分解复用。
- **A4 WebGPU 与零拷贝管线（`src/runtime/webgpu_plan.mbt`、`webgpu_backend.mbt`、`zero_copy_core.mbt`、`zero_copy_stream.mbt`、`src/core/streaming_io.mbt`）**：`WebGpuBackend` 在 js 目标探测真实适配器/设备并生成 WGSL 计划（SpMV、dot、norm2、axpy、Jacobi/Polynomial 预条件），每次调用先算 Portable 参考，满足阈值后卸载 GPU 并按容差回读对拍；默认关闭/不支持/阈值不足/不一致/执行错误均显式回退 Portable 并写入 `WebGpuExecutionInfo` 原因与 `WebGpuBackendStats`。`ZeroCopyPipelineEngine` 提供流式分块解析直写 Workspace CSR，以及 Managed / JS TypedArray / SharedArrayBuffer / Native raw pointer 的零拷贝视图、非对齐单次拷贝对齐回退、直接 SpMV/dot/norm2/axpy/PCG 与显式导出；报告记录拷贝次数、复制字节数、Workspace/aligned 分配与峰值。

### 特征值与排序

- **对称 Lanczos / Arnoldi**：Lanczos 极端特征对（deflation、`LanczosOptions`、`EigenvalueTarget` 选择）；Arnoldi Ritz 值及显式残差诊断（非对称/缺陷矩阵精度边界明确，不提供虚构误差保证）。
- **Shift-and-invert Lanczos**：给定 shift σ，内部复用稀疏 LU / Cholesky / LDLT 一次分解并重复求解，或接受显式 solve 回调；返回靠近 σ 的内部特征对、显式残差、报告与失败码。
- **广义对称特征值**：求解 `A x = λ M x`（`M` 对称正定，复用三值 SPD 校验）；以 Cholesky 白化 + Lanczos 求解并验证广义残差，不假设 `M=I`。
- **Restarted Arnoldi 与实 Schur**：显式重启 Arnoldi（锁定收敛 Ritz 向量、残差更新、重启计数）；实 Schur 分解（Householder Hessenberg + Francis 双移位 QR，输出实/复特征值、正交 Q、残差摘要）及 1×1/2×2 块 Sylvester/QR 重排。
- **排序**：RCM；确定性最小度；AMD 风格近似最小度；COLAMD 风格列近似最小度（列交图/商图、强吸收与质量消除，矩形按列数排序，checked/Result 入口）。

### 诊断、I/O 与 FFI / Wasm

- **诊断与报告**：对称性、三值正定性、对角占优、条件数估计、结构秩/结构奇异、图结构统计、符号 Cholesky 填充度分析、数值健康报告；畸形/非有限输入返回明确 `SparseError`。
- **I/O 与导出**：Matrix Market `.mtx`、CSV（分隔符/注释/空单元格自动识别）、CSR JSON（保留显式列/重复/零）；流式分块解析 `parse_mtx_chunks`/`parse_csv_chunks`/`read_text_file_chunks`/`mtx_visit_chunks`/`csv_visit_chunks` 与 `zero_copy_parse_*`（不拼接全文，直写 Workspace）；Text/CSV/JSON 结果导出与 `write_*_file`；失败不覆盖目标文件。
- **Python/NumPy FFI 与 Wasm**：`tools/numpy_ffi/` 提供独立 `foreign_library` 包与 Native `ctypes` / Wasm `wasmtime` 演示；Wasm 线性内存零拷贝用于 SIR、星云演示与动态图 CSR。

## 测试与验证基线（0.11.0）

当前发布基线（本地与 CI 同类命令实测）：

| 验证项 | 命令 | 基线结果 |
| :--- | :--- | :--- |
| Test 包单元测试 | `moon test test --target native` | **482/482** |
| 本库单元测试（native / wasm） | `moon test --target native` / `moon test --target wasm` | **486/486**（native）、**485/485**（wasm） |
| Release 构建测试 | `moon test --target native --release` | **486/486** |
| wasm-gc / js 目标 | `moon test --target all` | **470 total / 469 passed / 0 failed / 1 unsupported**（wasm-gc）、**471/471**（js） |
| 性质 Harness | `moon run harness/runner -- --scale=small/medium` | **130/130**（small）、**130/130**（medium） |
| 确定性变异测试 | `python tools/mutate.py` | **70/70 killed（100%）**，`--dry-run` 锚点校验通过 |
| 形式化模型证书 | `moon prove src/contracts_proof`（Windows workaround） | **4 valid / 0 invalid**（仅模型证书，见下方 P-01 边界） |
| 类型/格式检查 | `moon fmt --check`、`moon check --target all --deny-warn` | 通过 |
| 性能报告一致性 | `python tools/render_performance_report.py --check` | 通过 |
| A0 Profiling 报告一致性 | `python tools/render_arch_a0_report.py --check` | 通过 |

测试口径说明：`moon test test` 运行 `test` 包普通测试（native 口径 482 个，含 A4 新增 9 个按 target 条件生效的测试、A3 新增 11 个、A2 新增 10 个与 A1 新增 16 个测试；`test/` 中 7 个 `@bench` benchmark 不计入普通测试数）；本库 `moon test` 额外运行 `harness/external_baseline_test.mbt` 等仓库级测试，因此 native 为 486/486、wasm 为 485/485；wasm-gc 因平台条件跳过/不支持部分用例为 470 total / 469 passed / 0 failed / 1 unsupported，js 为 471/471。A4 的 WebGPU 真实 GPU 路径由 `node tools/run_arch_a4_webgpu_edge.mjs --require-webgpu` 在 headless Edge 中单独验证（见 `docs/ARCH_A4_WEBGPU_ZERO_COPY.md`）。CI 与本地使用同一 `moon.mod` / `moon.pkg` 依赖集合。

### P-01 形式化证明边界与 Windows workaround

- 当前 `moon prove src/contracts_proof` 的 **4 条 `proven`** 仅为 `FixedArray<Int32>` / `Int32` 独立模型证书（排列、带宽非负、恒等重排），**不代表生产 CSR、浮点容差或数值算法已被机器证明**。
- `src/contracts.mbt` 的 C1–C6 是 `Result[..., SparseError]` 运行时合约（`unknown / runtime-only`），畸形/非法输入不 panic。
- **P-01 全量生产代码形式化证明未完成、已确认阻塞**：当前 MoonBit rc3 `moonc-prove` 前端不支持生产代码使用的 `Array`、`Double`、`String`、`Result`、SIMD、FFI，且缺少 IEEE-754/误差界、结构体/枚举/可变数组语义与生产实现↔模型精化关系；`#169` 假全覆盖分支已清理并关闭，不合并，不虚构证明。
- Windows 上 `moon prove` 存在已知 `\\?\` verbatim 路径异常；保留等价 workaround：`powershell -NoProfile -ExecutionPolicy Bypass -File tools/prove_windows.ps1`（实测 `valid: 4 / invalid: 0`，仅验证上述模型证书）。Linux CI 仍直接运行 `moon prove`，门槛保持 `>= 4 goals proved`。

## 性能实证与基准

- [SuiteSparse 真实矩阵性能报告](docs/PERFORMANCE_REPORT.md)：8 个真实矩阵（SPD / 对称不定 / 非对称 / 矩形）同机对比 SciPy、Wasm release 与 Native release；报告由基线 JSON 自动生成，`python tools/render_performance_report.py --check` 校验一致性，未实测项保留“待本地运行”，不虚构数字。
- [架构 A0 Profiling 基线报告](docs/ARCH_A0_BASELINE.md)：15 个固定 SuiteSparse 真实矩阵 + 2 个确定性合成补充矩阵的 Native release 全模块 profiling（SpMV 多格式/SIMD、SpGEMM、迭代求解器与预条件器、直接法、特征值、排序、E2E import→solve→export、堆分配/峰值内存）、同机 SciPy 对比与 Wasm release 子集；由 `python tools/arch_a0_bench.py` 采集、`python tools/render_arch_a0_report.py --check` 校验。A0 harness/runner 新增的 benchmark 辅助入口（`a0_run_main`、`a0_run_manifest`、`A0Metrics` 等）仅位于 `harness/` 包，不改变库公开 API。
- [架构 A1 内存层与后端抽象](docs/ARCH_A1_MEMORY_BACKEND.md)：记录 `src/runtime/` 统一内存层（`BufferPool` / `Workspace` / 64B 对齐分块 / `SymbolicPlan`）、七格式零拷贝 `SparseMatrixView`、`ComputeBackend` 能力探测与 `PortableScalarBackend` 适配、兼容策略与测试覆盖。
- [架构 A2 英雄内核](docs/ARCH_A2_HERO_KERNELS.md)：记录 Native 持久线程池、对齐 SELL-C-σ/BSR SpMV 主路径与自动调优/负优化回退、两阶段 SpGEMM、SIMD 向量内核与求解器复用、Wasm V128/Worker 协议与单线程回退边界，以及同机实测（含 `turon_m` SELLσ2 负优化回退、`fv1`/`adder_dcop_03` 两阶段 SpGEMM、Wasm release 与 Worker 能力环境边界）；由 `tools/arch_a2_runner` 采集，不虚构未实测数字。
- [架构 A3 求解管线与零 GC 迭代](docs/ARCH_A3_SOLVER_PIPELINE.md)：记录自动预条件路由规则/覆盖/可解释决定、Workspace 零 GC 迭代与零分配口径、回退链/失败码/直接 LU 兜底、直接法符号与数值分离复用、`DirectSolverEngine` 多 RHS/shift-invert、测试覆盖与 `bcsstk19`/`synth_spd_tridiag_scaled`/`adder_dcop_03`/`gre_1107`/`ASIC_100k`/`twotone`/`turon_m` 本地真实测量（含仍未收敛的诚实边界）；由 `tools/arch_a3_runner` 采集。
- [架构 A4 WebGPU 与零拷贝管线](docs/ARCH_A4_WEBGPU_ZERO_COPY.md)：记录 WebGPU 计划/WGSL 生成/真实能力探测/回读容差对拍与显式回退策略、流式 MTX/CSV 解析、零拷贝/单次拷贝判定与拷贝/峰值计数口径、Demo 与 COOP/COEP/HTTPS 部署前提、headless Edge（Intel gen-12lp）真实 GPU 对拍与 Node 回退实测、测试覆盖与限制；由 `tools/arch_a4_webgpu_runner` 与 `tools/run_arch_a4_webgpu_edge.mjs` 采集。
- [新算子小规模基准与复杂度](docs/NEW_OPERATOR_BENCHMARKS.md)：范数、模式集合、Kronecker 积与 F2 算子基准；[阶段 8 优化记录](docs/STAGE8_FOLLOWUP_PERF.md)记录 SpGEMM 位图 touched 等实测收益与回退结论。
- 本地基准入口：`moon bench --target native --release`（需在具备 C 工具链的环境运行）；A2 英雄内核实测入口：`moon run tools/arch_a2_runner --target native --release -- --threads=8 --iters=3 test_data/real/turon_m.mtx`（Wasm release 将 `--target native` 换为 `--target wasm` 并可加 `--spgemm`）；A3 求解管线和直接法复测入口：`moon run tools/arch_a3_runner --target native --release -- test_data/real/bcsstk19.mtx --tol=1e-8 --max-iter=3000 --restart=30 --repeat=2 --legacy-pcg`（支持 `--method=`、`--override=`、`--no-fallback`、`--direct-lu`、`--no-parallel`、`--threads=` 等参数）；A4 WebGPU/零拷贝复测入口：`moon build tools/arch_a4_webgpu_runner --target js --release` 后运行 `node tools/run_arch_a4_webgpu_edge.mjs --require-webgpu`（无头 Edge/Chromium + CDP；也可用 `examples/arch_a4_webgpu_demo.html` 在安全上下文查看报告）。

## 本地复现

```bash
# 格式与全目标类型检查
moon fmt --check
moon check --target all --deny-warn

# 单元测试与多目标测试
moon test test --target native
moon test --target native
moon test --target native --release
moon test --target all

# 性质 Harness
moon run harness/runner --target native -- --scale=small
moon run harness/runner --target native -- --scale=medium

# 确定性变异测试（锚点校验 / 完整执行）
python tools/mutate.py --dry-run
python tools/mutate.py --label final --output tools/mutation-report.json

# A4 WebGPU / 零拷贝 runner（需 Edge/Chromium；无 GPU 时显式报告不可用/回退）
moon build tools/arch_a4_webgpu_runner --target js --release
node tools/run_arch_a4_webgpu_edge.mjs --require-webgpu

# 性能报告一致性
python tools/render_performance_report.py --check
python tools/render_arch_a0_report.py --check

# 形式化模型证书（Linux/CI 需 Z3；Windows 路径异常时使用 workaround）
moon prove src/contracts_proof
powershell -NoProfile -ExecutionPolicy Bypass -File tools/prove_windows.ps1
```

CI（`.github/workflows/ci.yml`）包含 `build-and-test`、`native`、`lint`、`unit-test`、`harness`、`prove`、`mutation` 等 job；真实数据与离线对拍脚本位于 `tools/`、`test_data/`（大矩阵不入仓），Python/SciPy 仅用于开发对拍与 FFI 示例，不是库运行时依赖。

## 项目结构（摘要）

| 路径 | 职责 |
| :--- | :--- |
| `lib.mbt` | 根门面，统一重导出 core / ops / solvers / algebra 公开类型与 API |
| `src/core/` | CSR、CSC、COO、BSR、SELL、LIL、DIA 存储与转换、SpMV、共享 SIMD 向量内核（`vector_kernels.mbt`）、MTX/CSV/JSON I/O 与流式分块解析（`streaming_io.mbt`）、RCM/最小度/AMD/COLAMD 排序、基础构造与诊断 |
| `src/runtime/` | A1 统一内存层/视图/后端抽象；A2 英雄内核（对齐 SELL/BSR/CSR 内核、SpMV 引擎、两阶段 SpGEMM、向量内核）、Native 线程池 C ABI 胶水与 Wasm Worker 协议/回退；A3 求解管线（自动预条件路由、预条件器缓存/回退、零 GC Krylov 循环、增强报告、直接法复用引擎）；A4 WebGPU 计划/后端与零拷贝管线（`webgpu_*.mbt`、`zero_copy_*.mbt`、Workspace 对齐槽位） |
| `src/ops/` | 稀疏基础算子、SPA SpGEMM、Bool/MinPlus 半环 SpGEMM |
| `src/solvers/` | 迭代求解器、预条件器、稀疏 LU、Cholesky/LDLT、符号分析、结构秩、特征值与实 Schur、导出与回调报告 |
| `src/algebra/` | PageRank、图结构统计、对称性/三值正定性/对角占优/条件数诊断、示例矩阵、`Complex` |
| `src/wasm/` | Wasm 线性内存零拷贝演示与动态图导出 |
| `src/contracts.mbt` / `src/contracts_proof/` | C1–C6 运行时合约与 4 条独立模型证书（P-01 阻塞记录见上） |
| `test/` / `harness/` | 单元测试、随机/边界/手算/稠密对拍、性质 Harness 与外部基线对拍 |
| `tools/` / `examples/` | 变异测试、性能报告生成、NumPy FFI、A2/A3/A4 runner（含 `tools/arch_a4_webgpu_runner` 与 `tools/run_arch_a4_webgpu_edge.mjs`）、最小示例、医疗卷积示例与 `examples/arch_a4_webgpu_demo.html` |

## License

Apache License 2.0
