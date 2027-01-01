# moonbit-sparse-math
[![CI](https://github.com/hp0200/moonbit-sparse-math/actions/workflows/ci.yml/badge.svg)](https://github.com/hp0200/moonbit-sparse-math/actions/workflows/ci.yml)
[![mooncakes](https://img.shields.io/badge/mooncakes-v0.10.0-green)](https://mooncakes.io/docs/#/hp0200/moonbit-sparse-math)

📊 [SuiteSparse 真实矩阵性能实证报告](docs/PERFORMANCE_REPORT.md) — 同机对比 SciPy，并给出 Wasm release 与 Native release 实测

📐 [Sell-C-σ 矩形矩阵存储与用法](docs/SELL_RECTANGULAR.md) — 逻辑列推断、CSR 转换与标量 / SIMD SpMV 契约

📘 [公开 API 命名与错误语义约定](docs/API_CONVENTIONS.md) — 根门面重导出、checked / unchecked 边界与 `SparseError` 语义

📚 [公开 API 参考与数学说明](docs/API_REFERENCE.md) — 用途、参数、前提、错误、参考公式与复杂求解器适用边界

🧭 [新算子小规模基准与复杂度](docs/NEW_OPERATOR_BENCHMARKS.md) — F1/F2 新算子基准入口、正确性前置与复杂度记录

🧩 [可复用示例矩阵](docs/EXAMPLE_MATRICES.md) — SPD、对称不定、非对称、奇异、矩形与图矩阵教学用例

📘 [无外部泛型依赖的最小可用示例](examples/minimal/) — checked 构造、CSR ↔ COO 转换、SpMV、求解与 `Result` 错误处理

🌐 [在线体验：5000 节点星云交互演示](https://hp0200.github.io/moonbit-sparse-math/examples/showcase.html)

🩻 [端侧医疗图像卷积示例](examples/medical_convolution/) — 上传灰度影像，在 Wasm 端通过 CSR SpMV 执行 Sobel 边缘检测

🐍 [Python / NumPy FFI 互操作示例](tools/numpy_ffi/README.md) — Wasm `wasmtime` 复测路径与 Native `ctypes` 工具链说明

> 面向 WebAssembly 的稀疏线性代数库，基于 MoonBit rc3 本地算术层提供稀疏存储、算子与求解能力

## 🚀 快速开始

### 便捷版：一行完成求解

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

`quick_solve` 自动完成稠密矩阵转 CSR 与算法路由，并返回 `Result[Array[Double], SparseError]`；若矩阵奇异、维度不匹配或数值分解失败，会直接返回 `Err`，由调用方显式处理。

### 专家版：配置、结果报告与显式错误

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

`solve` 返回 `Result[SolverReport, SparseError]`。报告包含解向量、实际算法名、迭代次数、残差和路由诊断信息；小规模 SPD 走 Cholesky，大规模 SPD 走 PCG，非 SPD 走 GMRES。

### 最小可用示例（不依赖外部泛型生态）

独立示例位于 [`examples/minimal/`](examples/minimal/)，只使用根门面 `lib.mbt` 与当前本地算术层，覆盖 checked 构造、CSR ↔ COO 转换、SpMV、`quick_solve` 以及 `Result` / `SparseError` 错误处理：

```bash
moon run examples/minimal --target native
```

实际运行输出：

```text
csr nnz = 7, coo nnz = 7
spmv = [3, 0, 3]
direct COO spmv = [3, 0, 3]
quick_solve = [0.2222222222222222, 0.1111111111111111, 1.4444444444444444]
expected error: DimensionMismatch
expected error: DimensionMismatch (spmv)
```

也可执行 `moon check examples/minimal --target all --deny-warn` 做全目标类型检查。

### CSV 矩阵读写

```mbt
// 读取稠密 CSV：自动识别逗号、分号或空白分隔
let matrix = read_csv_matrix("input.csv")

// 写出稠密逗号分隔 CSV
match matrix {
  Ok(csr) => write_csv_matrix(csr, "output.csv")
  Err(error) => Err(error)
}
```

`read_csv_matrix` 会忽略空白行与以 `#` / `%` 开头的注释行，去除单元格首尾空白，空单元格按 `0.0` 处理；列数不一致返回 `DimensionMismatch`，非数字及 `NaN` / `Inf` 返回 `NumericalBreakdown`。`write_csv_matrix` 选择**稠密逗号分隔 CSV**，便于 NumPy / pandas / MATLAB 直接导入；大稀疏矩阵建议继续使用 Matrix Market `.mtx`，避免写出时稠密化。由于稀疏结构无法推断全零矩阵的列数，全零矩阵写出会返回 `DimensionMismatch`。

### 稀疏 JSON I/O 与结果导出

```mbt
// CSR JSON：rows / cols / row_ptr / col_indices / values
let a = from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
let json_text = csr_to_json(a).unwrap()
let restored = csr_from_json(json_text).unwrap()

// 结果导出：Text / Csv / Json
let csv_text = export_vector([1.0, 2.0], ExportFormat::Csv).unwrap()
let health_text = export_health_report(
  numerical_health_report(a).unwrap(),
  ExportFormat::Json,
).unwrap()
```

CSR JSON 固定字段为 `rows`、`cols`（显式逻辑列数）、`row_ptr`、`col_indices`、`values`，保留空矩阵、0 列、矩形、尾随空列、重复坐标与显式零，与稠密 CSV / Matrix Market 区分；`read_csr_json` / `write_csr_json` 提供 `Result[..., SparseError]` 文件入口，畸形结构与非法列数返回 `DimensionMismatch`，非有限数值返回 `NumericalBreakdown`。`export_vector`、`export_lanczos_eigenpairs`、`export_arnoldi_ritz_values`、`export_solver_report`、`export_iterative_solver_report`、`export_health_report`、`export_graph_structure_stats`、`export_fill_analysis` 与对应 `write_*_file` 拒绝非有限/非法数值且不会覆盖目标文件；字段与现有报告类型一致。详见 [`docs/API_REFERENCE.md`](docs/API_REFERENCE.md)。

## ✨ 项目简介
`moonbit-sparse-math` 是基于 MoonBit 开发的高性能稀疏矩阵库，主打 Wasm 原生场景，聚焦有限元、偏微分方程、图计算、稀疏 AI 算子等工程场景。
本库基于 MoonBit rc3 本地算术层（`src/core/arithmetic.mbt` 中的 `Zero` / `One` / `Inverse` 与 `SparseSemiring` / `SparseRing` / `SparseField`）提供稀疏存储、格式转换、SpMV 与求解能力，不依赖外部泛型生态。

当前版本为 **v0.10.0**，已覆盖 CSR / CSC / COO / Sell-C-σ 多格式存储、SpMV / SpGEMM、Cholesky 与 LDL^T 直接法、PCG / GMRES / BiCGSTAB 迭代法、Lanczos / Arnoldi 稀疏特征值求解、CSV / Matrix Market / CSR JSON I/O、结果导出、示例矩阵与教学用例、双轨制求解 API、Hopcroft-Karp 结构秩判定、RCM/最小度/近似最小度重排序、图格式互转、复数、Native 后端编译、Python/NumPy FFI 与 Wasm 零拷贝等能力。

## 📁 项目结构
| 路径 | 职责 |
| :--- | :--- |
| `lib.mbt` | 根包公开门面，统一重导出核心类型与格式转换（含 checked 构造、`cols`、RCM 排序、Matrix Market / CSV / CSR JSON I/O、结果导出、示例矩阵、Sell 矩阵与 SpMV）、SpGEMM、Cholesky / LDL^T / PCG / GMRES / 稀疏特征值 / 结构秩求解器、对称性 / 正定性 / 对角占优 / 条件数诊断接口与 Wasm 入口 |
| `src/core/csr.mbt` | CSR `SparseMatrix`、稠密矩阵互转、泛型 SpMV、`Double` V128 SIMD SpMV、CSR 转置与 `SparseError` |
| `src/core/csc.mbt` | CSC 存储，以及 CSR / CSC / COO 之间的确定性转换与重复坐标合并 |
| `src/core/coo.mbt` | COO 存储，CSR 与 COO 双向转换，坐标排序、重复项累加与精确零剔除 |
| `src/core/sell_matrix.mbt` | Sell-C-σ 布局：支持方阵与矩形矩阵，按行非零数排序、分块、slice-major 填充，以及标量 / `f64x2` SIMD SpMV |
| `src/core/io.mbt` | Matrix Market real coordinate `general` / `symmetric` 读取、`general` 写出、对称展开、格式校验与错误定位 |
| `src/core/csv.mbt` | CSV 矩阵读写：自动识别逗号 / 分号 / 空白分隔，支持注释与空单元格，校验维度与非有限值 |
| `src/core/io_json.mbt` | CSR JSON I/O：`rows/cols/row_ptr/col_indices/values` 导出/导入、显式 `cols` 与畸形/非有限校验、JSON 文件读写 |
| `src/core/ordering.mbt` | RCM（Reverse Cuthill-McKee）排序，以及按 `perm[new_index] = old_index` 应用置换 |
| `src/core/graph_conversion.mbt` | CSR 与有向图邻接表双向互转，处理重复边、自环、孤立节点与非法列索引 |
| `src/ops/basic_ops.mbt` | 稀疏加法、标量缩放、Hadamard 积、列对角缩放与行切片 |
| `src/ops/spgemm.mbt` | 基于 SPA（Sparse Accumulator）的泛型 SpGEMM，按行复用定长累加器 |
| `src/solvers/solver.mbt` | 无预条件 CG 与 Jacobi 预条件 PCG，包含输入校验、收敛判定和数值异常保护 |
| `src/solvers/gmres.mbt` | 重启 GMRES：Arnoldi 正交化、二次 Gram-Schmidt、Givens 旋转与相对残差收敛 |
| `src/solvers/structural_rank.mbt` | Hopcroft-Karp 结构秩判定、结构奇异检测与迭代法前置门禁 |
| `src/solvers/elimination_tree.mbt` | 稀疏 Cholesky 消去树构造，以及符号因子所需的非零结构分析 |
| `src/solvers/symbolic_cholesky.mbt` | 符号 Cholesky：预测下三角因子模式与 fill-in 填充结构 |
| `src/solvers/numeric_cholesky.mbt` | 数值 Cholesky、前代 / 回代三角求解与 `cholesky_solve` 直接法 |
| `src/solvers/ldlt.mbt` | 对称不定矩阵 LDL^T 分解（1x1 / 2x2 主元）、求解与 `LDLTSolver` 封装 |
| `src/solvers/eigen.mbt` | Lanczos 对称稀疏特征值求解与 Arnoldi 非对称 Ritz 值近似 |
| `src/solvers/facade.mbt` | 双轨制 API：`SolverConfig` / `SolverReport`、专家模式智能路由与便捷模式错误兜底 |
| `src/solvers/export.mbt` | 结果导出：`ExportFormat` 文本/CSV/JSON 序列化与 `write_*_file`，覆盖向量、特征值报告、求解报告及诊断/健康/图/填充指标 |
| `src/algebra/diagnostic.mbt` | 严格对角占优诊断 |
| `src/algebra/diagnostics.mbt` | 对称性、正定性、连通分量诊断 |
| `src/algebra/diagnostic_ext.mbt` | 基于 `A^T A` 幂迭代的 2-范数条件数估算与条件性分类 |
| `src/algebra/complex.mbt` | `Complex` 复数类型及本地 `SparseField` / `SparseRing` 与核心算术 trait 实例 |
| `src/algebra/format.mbt` | 兼容接口的 CSR → CSC 存储视图转换 |
| `src/algebra/example_matrices.mbt` | 六个可复用示例矩阵（SPD、对称不定、非对称、奇异、矩形、图）及 `example_matrix_catalog()` 用途清单 |
| `src/wasm/wasm_api.mbt` | SIR 模拟结果写入 Wasm 线性内存，返回指针 / 元素数供 JS 零拷贝读取 |
| `src/wasm/demo_wasm.mbt` | 5000 节点星云演示、动态图 CSR 导出与多组 Wasm 线性内存地址接口 |
| `src/contracts.mbt` | C1-C6 运行时合约：格式保真、转置、置换、RCM、对称性与 PCG 前置/后置条件；失败统一返回 `Result[..., SparseError]`（A-03） |
| `src/contracts_proof/proof_contracts.mbt` / `.mbtp` | 独立 `FixedArray<Int32>` 模型上的 4 条形式化证明证书，与生产 CSR 运行时合约分开记录；不代表生产 CSR 已自动证明。当前 MoonBit rc3 `moonc-prove` 前端不支持 `Array` / `Double` / `String` / `Result` / SIMD / FFI，P-01 全量生产代码证明被阻塞。 |
| `harness/` | 13 类确定性语料 × 10 条代数性质测试，以及 `bcsstk01` 的 SciPy 外部基线对拍 |
| `test/` | 核心、格式、算子、求解器、CSV/JSON 读写、结果导出、示例矩阵、Wasm、医疗卷积与回归测试，共 378 个普通测试（另有 7 个 `@bench` benchmark） |
| `tools/` | SciPy Oracle / 真实矩阵基准脚本、性能报告生成器、确定性变异测试与 Python/NumPy FFI 示例 |
| `tools/numpy_ffi/` | 已实测的 Python/NumPy 互操作包：MoonBit 导出、C shim、Native `ctypes` 与 Wasm `wasmtime` 演示及 Pyodide 桥接说明 |
| `examples/` | 浏览器端交互演示、可视化资源、无外部泛型依赖的最小示例与医疗图像卷积 Wasm 示例 |
| `test_data/` | `bcsstk01.mtx`、SciPy 参考结果与真实矩阵下载脚本 |

## 📦 当前已实现功能
- **多格式存储与转换**：CSR / CSC / COO / Sell-C-σ；稠密二维数组与 CSR 互转；CSR↔CSC、CSR↔COO、CSC↔COO、CSR→Sell-C-σ；重复坐标合并、精确零剔除与格式合法性校验。
- **Matrix Market I/O**：读取 real coordinate `general` / `symmetric` 矩阵并自动展开对称存储，以 `general` coordinate 格式写出；对行号、列号、NNZ 和越界条目等结构边界进行校验。
- **CSV I/O**：`read_csv_matrix` 支持逗号 / 分号 / 空白分隔、`#` / `%` 注释行与空单元格；`write_csv_matrix` 输出稠密逗号分隔 CSV，便于与 NumPy / pandas / MATLAB 交换数据。
- **CSR JSON I/O**：`csr_to_json` / `csr_from_json` 与 `read_csr_json` / `write_csr_json` 使用 `rows/cols/row_ptr/col_indices/values` 固定字段，保留显式列数/空/矩形/0 列/重复坐标，并提供 checked/`Result` 畸形校验。
- **结果导出**：`ExportFormat { Text, Csv, Json }` 与 `export_*` / `write_*_file` 覆盖求解向量、Lanczos/Arnoldi 特征值报告、专家/迭代求解报告、数值健康报告、图结构统计与填充度分析；拒绝非有限/非法数值且失败时不写文件。
- **示例矩阵与新算子基准**：`example_matrix_catalog()` 提供 SPD/对称不定/非对称/奇异/矩形/图六个可复用教学矩阵；`moon bench` 通过 `test/f5_new_operators_benchmark_test.mbt` 提供范数、模式并/交/差、Kronecker 积与 F2 算子小规模基准及正确性前置检查（见 [`docs/NEW_OPERATOR_BENCHMARKS.md`](docs/NEW_OPERATOR_BENCHMARKS.md)）。
- **SpMV 与 V128 SIMD**：泛型 CSR SpMV 使用本地 `SparseRing` trait；`Double` CSR 使用双 `f64x2` 累加器；Sell-C-σ 同时支持方形与矩形矩阵，提供标量与 slice-major V128 SpMV，`sigma=2` 走 SIMD，其他 σ 安全回退到标量路径。
- **SpGEMM 与基础算子**：SPA SpGEMM 复用定长累加器与 `touched` 标记，避免逐行动态分配；基础算子包含加法、标量缩放、Hadamard 积、`A * diag(d)` 列缩放与行切片。
- **直接法求解引擎**：消去树、符号 Cholesky（含 fill-in 预测）、数值 Cholesky、前代 / 回代与 `cholesky_solve`；非正主元、非有限中间值和结构奇异均返回错误而非产生 NaN。
- **对称不定 LDL^T**：`ldlt_factor` / `ldlt_solve` 采用完全对称主元与 1x1 / 2x2 块主元处理对称不定矩阵，零主元、非有限、非对称与维度错误均安全返回 `Err`；`LDLTSolver` 复用 `LinearSolver` 抽象。
- **迭代法求解引擎**：CG、Jacobi 预条件 PCG 与重启 GMRES；支持相对残差容差、重启维度与最大迭代数；结构奇异矩阵在求解开始前被 Hopcroft-Karp 门禁拒绝。默认 PCG 路径（`PCGSolver::new/default`、legacy `pcg_solve`、`pcg_solve_typed`）固定使用 Jacobi 预条件；自定义预条件器仅通过显式入口（如 `PCGSolver::with_preconditioner`、`pcg_solve_typed_with_preconditioner`）生效（S-02）。
- **稀疏特征值求解**：`lanczos_eigen` 在对称稀疏矩阵上求前 `k` 个极端特征对，`arnoldi_eigen` 通过 Arnoldi 投影与 Hessenberg QR 给出非对称矩阵的 Ritz 值近似；非对称 Arnoldi Ritz 值仅提供显式残差与收敛诊断，不提供额外误差保证 API（L-04）。
- **双轨制求解 API**：专家模式通过 `SolverConfig` 与 `solve` 返回包含算法名、迭代次数、残差和诊断信息的 `SolverReport`，按矩阵性质自动路由 Cholesky / PCG / GMRES；便捷模式通过 `quick_solve` 自动转换格式并返回 `Result`，显式传播求解错误。
- **结构秩与前置门禁**：`structural_rank` 以行—列二分图最大匹配计算结构秩，`is_structurally_singular` 用于 CG / GMRES / Cholesky 的安全前置检查。
- **排序与图计算**：RCM 按连通分量、节点度和索引确定性排序，`apply_ordering` 应用置换并规范化 CSR；CSR 与有向图邻接表双向互转，支持自环、孤立节点与重复边合并。
- **数值诊断**：严格对角占优、结构对称性、正定性、连通分量；条件数通过 `A^T A` 上的幂迭代 / 移位幂迭代估算，对角矩阵使用精确对角比值，并提供 `Good` / `Moderate` / `Ill-conditioned` 分类。`n > 128` 的 SPD 判定采用 O(nnz + n) 的对称性、正对角与严格行对角占优充分条件，未通过时保守返回 `false`（不区分非 SPD 与未判定，不构造 n×n 稠密矩阵）。
- **数值类型与生态**：泛型 `Int` / `Double` / `Float` SpMV 与 SpGEMM；`Complex` 实现完整字段运算和本地 `SparseField` / `SparseRing` 及核心算术 trait 实例，可直接用于复 SpMV；不依赖外部泛型生态。
- **WebAssembly 零拷贝**：SIR 模拟结果、5000 节点 × 60 帧星云演示与动态图 CSR 均直接写入 Wasm 线性内存；导出结果指针 / 元素数与 `row_ptr` / `col_indices` 地址，浏览器侧可构造 TypedArray 零拷贝读取。
- **工程验证**：本地 `moon test` 382/382（`moon test test` 378/378，wasm-gc/js 368/368）、性质 Harness 13 类语料 × 10 性质在 small / medium 各 130/130、4 条形式化证明目标（仅 `FixedArray<Int32>` 独立模型证书；C1-C6 生产 CSR 合约为 `Result[..., SparseError]` 运行时合约，未自动证明）、70/70 确定性变异体、SciPy 真实矩阵外部对拍、Native/Wasm FFI 实测，以及默认 / `wasm-gc` / `js` / `native` 多 Target CI。P-01 全量生产代码形式化证明未完成：MoonBit rc3 `moonc-prove` 前端不支持 `Array` / `Double` / `String` / `Result` / SIMD / FFI，无法在不降级/不公理化前提下证明生产实现。

## 🏗️ 架构规划 (Roadmap)
- [x] CSR / CSC / COO 数据结构与双向转换
- [x] Matrix Market (`.mtx`) 稀疏矩阵读写与对称矩阵展开
- [x] Sell-C-σ 稀疏格式与 slice-major V128 SIMD SpMV
- [x] SpMV、矩阵转置、SPA SpGEMM 稀疏矩阵乘法
- [x] CSR 标量 SpMV、CSR V128 SIMD SpMV 与真实 Benchmark 跑分
- [x] 基础稀疏算子：加法、缩放、Hadamard 积、对角缩放、行切片
- [x] 稀疏矩阵与图邻接表双向互转
- [x] RCM (Reverse Cuthill-McKee) 矩阵重排序与置换应用
- [x] 数值诊断：对角占优、对称性、正定性、连通分量与幂迭代条件数
- [x] 泛型 `Int` / `Double` / `Float` 与 `Complex` 复数支持
- [x] CG / Jacobi PCG 预条件共轭梯度稀疏求解器
- [x] GMRES 广义最小残差法求解器（用于非对称矩阵）
- [x] 双轨制 API：专家模式 `solve` / `SolverReport` 与便捷模式 `quick_solve`
- [x] Hopcroft-Karp 结构秩判定与求解器前置门禁
- [x] 稀疏直接法：消去树、符号 / 数值 Cholesky 分解与 `cholesky_solve`
- [x] 对称不定直接法：LDL^T 分解、`ldlt_solve` 与 `LDLTSolver`
- [x] 稀疏特征值求解：Lanczos 极端特征对与 Arnoldi Ritz 值近似
- [x] CSV 矩阵读写与跨生态数据交换
- [x] Python / NumPy FFI 互操作：Native `ctypes` 与 Wasm `wasmtime` 已本地实测，附 Pyodide 桥接说明
- [x] WebAssembly 动态内存零拷贝互通
- [x] 本地算术层（`SparseSemiring` / `SparseRing` / `SparseField`）与 `Complex` 类型支持
- [x] C1-C6 运行时合约与 4 条独立形式化证明证书（`FixedArray<Int32>` 独立模型，非生产 CSR 自动证明；C1-C6 统一返回 `Result[..., SparseError]`（A-03，无 panic））
- [x] 多 Target CI（默认 / wasm-gc / js）、第三方 warning 精准过滤与棘轮式测试门禁
- [x] Native 后端编译与测试（本地 `moon test --target native` 实测 382/382，并纳入具备 `clang` / `gcc` 的 Linux CI runner）
- [x] SciPy 真实矩阵 (`bcsstk01`) SpMV 外部基线对拍
- [x] SpGEMM SPA 优化与 BSR 分块格式双向转换（CSR ↔ BSR；GPU 深度优化留待后续）
- [x] [端侧医疗图像卷积与处理示例](examples/medical_convolution/)
- [x] [无外部泛型依赖的最小可用示例](examples/minimal/)
- [ ] P-01 全量生产代码形式化证明（当前 MoonBit rc3 证明前端能力阻塞，未完成；见下方“范围变化与未完成事项”）

### 范围变化与未完成事项（最终状态）

**已完成并合并**：F1~F5；A-03（C1-C6 统一 `Result[..., SparseError]` 运行时合约）；D-01~D-04；L-01~L-03；PR-14 / PR-15 / PR-16；阶段 8。

**未完成 / 阻塞**：
- P-01 全量生产代码形式化证明：未完成，阻塞于当前 MoonBit rc3 `moonc-prove` 前端能力缺口；`#169` 的假全覆盖分支已清理并关闭，不合并，main 不含假 `proof/` 流水线。
- 当前 `moon prove src/contracts_proof` 的 4 条 `proved` 仅为 `FixedArray<Int32>` / `Int32` 独立模型证书，只覆盖排列、带宽非负与恒等重排等模型属性，不代表生产 CSR、数值算法、浮点/容差、SIMD、FFI 或 Wasm 导出实现已被证明；C1-C6 仍为 `unknown / runtime-only`。
- MoonBit rc3 `moonc-prove` 前端不支持 `Array`、`Double`、`String`、`Result`、SIMD、FFI，且缺少生产实现与证明模型之间的精化关系（含 IEEE-754/误差界、结构体/枚举/可变数组语义）。
- Windows `moon prove` 存在 `\\?\` verbatim 路径 bug（Why3 `mkdir` 异常）；仓库保留 `tools/prove_windows.ps1` 作为等价复算 workaround（当前输出 `valid: 4 / invalid: 0`，仅验证上述模型证书），不将其表述为生产代码证明。

**后续触发条件**：MoonBit 官方补齐验证前端能力，或引入外部精化验证框架，或单独立项长期验证专项，再重新评估 P-01 范围与验收标准。

## 🚀 性能基准测试 (Benchmark)

测试环境：MoonBit (wasm-gc), 1000x1000 矩阵, 1% 稀疏度。

| 算法实现 | 平均耗时 (Mean) | 性能对比 |
| :--- | :--- | :--- |
| `matmul_map` (泛型哈希表累加) | 5.47 ms | 基准线 |
| `matmul_spa` (泛型稀疏累加器) | **3.06 ms** | **快 1.78 倍** |
| `spmv_scalar` (标量循环遍历) | 27.20 µs | 基准线 |
| `spmv_simd` (V128 向量化指令) | **22.60 µs** | **快 17%** |
| `spmv_csr_scalar_for_sell` (CSR 标量基线) | 40.11 µs | Sell 组基准线 |
| `spmv_sell_simd` (Sell-C-σ V128) | **35.99 µs** | **快 10.3%** |

> **结论**：
> 1. SPA 算法通过定长数组和 `touched` 标记，彻底避免了动态内存分配（Zero-allocation），在矩阵乘法中实现了显著的性能提升。
> 2. 针对 CSR 格式的连续内存访问特点，我们引入了 V128 SIMD 指令，通过双 `f64x2` 累加器并行计算，在保持零分配的同时进一步压榨了硬件性能。
> 3. Sell-C-σ 的 slice-major 布局让不同行的数据连续对齐，V128 SIMD 可直接跨行并行；上述 Sell 专项数字来自同一次基准采样，较 CSR 标量基线提升 **10.3%**。

## 📊 与工业标准 (SciPy) 的差分对拍

我们以 UF Sparse Matrix Collection 的真实刚度矩阵 `bcsstk01`（48×48，对称存储展开后 400 个非零元）作为外部基线。`tools/gen_oracle.py` 使用 `scipy.io.mmread` 读取同一 `.mtx` 文件，并通过 `scipy.sparse` CSR 的 `csr @ x` 生成参考结果；`harness/external_baseline_test.mbt` 则在 MoonBit 中读取同一矩阵、执行 SpMV，并逐元素对拍 `test_data/oracle.json`。`test_data/download.ps1` 可继续拉取更多真实矩阵，当前 CI 固定使用 `bcsstk01` 以保证确定性。

| 检查项 | 结果 |
| :--- | :--- |
| 真实矩阵 | `bcsstk01`（48×48，对称展开后 400 nnz） |
| 参考实现 | `scipy.sparse` CSR SpMV |
| 本库实现 | MoonBit CSR SpMV |
| 本次最大绝对误差 | **0.0**（优于 1e-8） |
| 自动断言容差 | `1e-12 + 1e-12 × max(|expected|, |actual|)` |
| 执行位置 | wasm 端侧，无跨网络数据传输 |

> **跨实现性能实证**：同机真实矩阵（10 万–24 万节点、71 万–169 万非零元）上，本库已对 SpMV / PCG / RCM 与 SciPy 做正面对拍，并同时记录 MoonBit Wasm release 与 Native release 耗时。详细对比表、内存口径与优势边界见 [docs/PERFORMANCE_REPORT.md](docs/PERFORMANCE_REPORT.md)。本库 SpMV 在 wasm 端侧本地执行，生产路径无需将矩阵和向量发送到远程数值服务，可避免跨网络往返开销。

## 🐍 Python / NumPy 互操作示例

`tools/numpy_ffi/` 提供不改变主库依赖的独立 `foreign_library` 包与演示胶水，展示如何把 NumPy 中的 0-based CSR 矩阵与稠密向量传给 MoonBit 求解入口。Wasm `wasmtime` 路径已在当前 rc3 工具链复测；Native `ctypes` 路径的 MoonBit 静态库可构建，动态库链接需本机具备完整 C 工具链（见 [`tools/numpy_ffi/README.md`](tools/numpy_ffi/README.md)）：

```bash
# 仅验证 CSR 打包、NumPy 参考 SpMV / PCG 与解析解对拍
python tools/numpy_ffi/interop_demo.py

# Wasm：构建模块并通过 wasmtime 内存传参调用
python -m pip install numpy wasmtime
moon build tools/numpy_ffi --target wasm --release
python tools/numpy_ffi/interop_demo.py --wasm _build/wasm/release/build/tools/numpy_ffi/numpy_ffi.wasm

# Native：构建静态库并链接动态库，再通过 ctypes 调用
moon build tools/numpy_ffi --target native --release --output-json
# Windows + Zig 自带 Clang/LLD（本机实测）：python -m pip install ziglang
# 完整链接命令见 tools/numpy_ffi/README.md
python tools/numpy_ffi/interop_demo.py --library _build/native/moonbit_sparse_ffi.dll
```

完整的 ABI 约定、`ctypes` 指针传递方式、`wasmtime` 内存读写流程及 Pyodide 调用示例见 [tools/numpy_ffi/README.md](tools/numpy_ffi/README.md)。

## 🧪 测试 & CI

当前验证基线：`moon test` **382/382**（native/wasm）、`moon test test` **378/378**、wasm-gc/js **368/368**、Harness small/medium 各 **130/130**（13 类语料 × 10 性质）、**4 goals proved（仅 `FixedArray<Int32>` 独立模型证书；C1-C6 为 `Result[..., SparseError]` 运行时合约，非生产 CSR 自动证明）**、变异测试 **70/70 killed（100%）**。P-01 全量生产代码形式化证明：**未完成 / 阻塞**（MoonBit rc3 `moonc-prove` 前端不支持 `Array` / `Double` / `String` / `Result` / SIMD / FFI）。

### 测试口径说明

- `moon test test`：**378/378**，仅运行 `test` 包的普通测试；`test/` 中 7 个 `@bench` benchmark 不计入普通测试数。
- `moon test`（本库）：**382/382**，在 `test` 包基础上额外运行 `harness/external_baseline_test.mbt`。
- CI 的 `moon test`：`.github/actions/setup-moonbit-project/action.yml` 不再准备额外 workspace 成员，CI 与本地使用同一 `moon.mod` / `moon.pkg` 依赖集合。

> 本地 `moon test` 与 CI 的 `build-and-test`、`native` job 使用相同依赖解析，不再运行额外 workspace 依赖测试。

### CI 流水线

| Job | 职责 | 阻塞条件 |
| :--- | :--- | :--- |
| `build-and-test` | 执行默认 / `wasm-gc` / `js` 三目标 `moon check` 与完整 `moon test`（含 bcsstk01 外部对拍） | 任一目标检查失败或测试失败 |
| `native` | 在具备 `clang` / `gcc` 的 Linux runner 上执行 `moon check --target native` 与 `moon test --target native` | 编译器可用时任一检查或测试失败 |
| `lint` | 执行全仓 `moon fmt --check` 与 `moon check --deny-warn`，精准过滤第三方依赖警告 | 全仓格式漂移、本库源码出现 warning 或 error |
| `unit-test` | 运行 `moon test test`，以 91 条为棘轮下限 | 测试非全绿或总数低于 91 |
| `harness` | 运行 small / medium 性质测试并校验 JSON 报告 | 退出码非 0、字段缺失或存在失败用例 |
| `prove` | 安装 Z3 后运行 `moon prove src/contracts_proof`（4 goals 仅 `FixedArray<Int32>` 独立模型证书） | 少于 4 goals proved（门槛不降低） |
| `mutation` | 真实执行 70 个源码变异体并校验报告 | killed 低于 70（当前 CI 棘轮下限；实际 70/70）或 score 低于 0.8 |

CI 使用 `actions/cache@v4` 缓存 MoonBit registry 与 `_build`，cache key 包含 OS、MoonBit 版本和 `hashFiles`。变异报告与性质测试报告会作为带 commit SHA 的 artifact 上传，便于直接下载核对。

> 本库源码严格保持 0 warning，CI 通过自定义脚本实现了对第三方依赖警告的精准过滤与放行。

### 本地复现

- 类型检查：`moon check --deny-warn`、`moon check --target all`
- 单元测试：`moon test`（382/382）、`moon test test`（378/378）、wasm-gc/js（368/368）
- 新算子小规模基准：`moon bench --target native --release test/f5_new_operators_benchmark_test.mbt`（见 [`docs/NEW_OPERATOR_BENCHMARKS.md`](docs/NEW_OPERATOR_BENCHMARKS.md)）
- 性质测试：`moon run harness/runner -- --scale=small --output=property-report-small.json`
- 性质测试：`moon run harness/runner -- --scale=medium --output=property-report-medium.json`
- 形式化证明：`Z3PATH=<path-to-z3> moon prove src/contracts_proof`（4 goals 为 `FixedArray<Int32>` 独立模型证书，不代表生产 CSR 或算法已证明；P-01 全量生产代码证明因 rc3 `moonc-prove` 不支持 `Array` / `Double` / `String` / `Result` / SIMD / FFI 而阻塞；CI 在 Ubuntu 上通过 Z3 校验 `>= 4 goals proved`）。Windows 上当前 rc3 工具链若触发 Why3 `\\?\` `mkdir` 路径异常，可使用 `powershell -NoProfile -ExecutionPolicy Bypass -File tools/prove_windows.ps1` 等价复算（需同一 MoonBit 工具链与 Z3，输出 `valid: 4 / invalid: 0`，仅验证模型证书）
- 变异测试：`python3 tools/mutate.py --label ci --output tools/mutation-report.json`（当前 70 个变异体）
- Native 检查与测试：`moon check --target native`、`moon test --target native`（Native 目标由 CI `native` job 覆盖；Windows 上使用 Zig 0.17.1 内置 Clang 22.1.8 / LLD）
- Python 互操作：`python tools/numpy_ffi/interop_demo.py` 及 `--library` / `--wasm` 路径（需安装 NumPy；Wasm 路径需 `wasmtime`）

## 🎯 定位与价值
- 场景明确：面向科学计算、有限元仿真、图神经网络等重度稀疏计算场景
- Wasm 原生优化：已实现 Wasm 零拷贝互通与端侧 SpMV，避免跨网络数值调用与不必要的数据拷贝
- 独立可控：基于 MoonBit rc3 本地算术层与核心 trait，不依赖外部泛型生态
- 可控工程体量：单点深耕稀疏线性代数，以算法深度取胜，而非堆砌大量无关组件

## 📄 License
Apache License 2.0
