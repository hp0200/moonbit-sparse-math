# 核心算法形式化验证合约

完整、可维护的合约状态表、证明模型边界、可建模 CSR 子集评估与已知不一致记录位于
仓库根目录的 [`docsCONTRACTS.md`](../docsCONTRACTS.md)。

## 状态摘要

| 项目 | 状态 | 模型边界 / 实际实现 |
| --- | --- | --- |
| C1 `csr_to_coo` | `unknown / runtime-only` | 返回 `Result[CooMatrix[Double], SparseError]`；畸形 CSR/后置条件失败返回 `DimensionMismatch`，不再 panic；已对齐 `@core.to_coo` 显式逻辑列数口径（直接复制 `csr.cols`，尾随空列/零列/空矩阵与 `cols = 0` 均保留）；证明后端不支持 `Array<T>` |
| C2 `transpose` | `unknown / runtime-only` | 返回 `Result[SparseMatrix[Double], SparseError]`；畸形 CSR/后置条件失败返回 `DimensionMismatch`，不再 panic；已对齐 `@core.transpose` 显式维度口径（返回 `cols` 行、`rows` 逻辑列；尾随空行与尾随空列保留）；证明后端不支持 `Array<T>` |
| C3 `permute` | `unknown / runtime-only` | 返回 `Result[SparseMatrix[Double], SparseError]`；畸形/非方阵/非法置换（长度不符、重复、越界、负值）或后置条件失败返回 `DimensionMismatch`；已对齐 `@core.apply_ordering` 归一化语义（归一化后 nnz <= 输入 nnz） |
| C4 `rcm` | `unknown / runtime-only` | 返回 `Result[Array[Int32], SparseError]`；畸形/矩形/非对称输入或后置条件失败返回 `DimensionMismatch`，不再 panic；内部调用 `permute`，继承 C3 归一化 nnz 语义；仍为 `runtime-only` |
| C5 `is_symmetric` | `unknown / runtime-only` | 返回 `Result[Bool, SparseError]`；畸形 CSR 返回 `DimensionMismatch`，合法非对称返回 `Ok(false)`；返回 `true` 后按与 `@algebra.is_symmetric` 相同的全局容差口径逐存储项复核，内部复核不一致返回 `Err(NumericalBreakdown)`；未对生产存储或浮点容差自动证明 |
| C6 `pcg` | `unknown / runtime-only` | 返回 `Result[PcgOutcome, SparseError]`；畸形/非方阵/向量长度不符 -> `DimensionMismatch`，非有限/非 SPD/非正对角/数值 breakdown -> `NumericalBreakdown`，达到 `MAX_ITERATIONS` -> `NotConverged`；独立 `pcg` 仍为 Jacobi-only（A-02，未接入自定义预条件器）；浮点迭代语义超出证明后端模型 |
| P1–P4 | `proven` | 仅 `FixedArray<Int32>` / `Int32` 独立模型证书，每条 1 个目标、共 4 goals；不等于生产 CSR 已证明 |

证明目标数：**4**（`FixedArray<Int32>` / `Int32` 独立模型）；CI `prove` 门槛保持
`>= 4 goals proved`。`moon prove` 生成的 Why3/SMT 目标不代表生产 `SparseMatrix` /
CSR 实现已被机器证明。当前 MoonBit rc3 `moonc-prove` 前端不支持生产代码使用的
`Array`、`Double`、`String`、`Result`、SIMD、FFI，无法在不公理化/不降级前提下建立生产
CSR/算法实现与模型精化；因此 **P-01 全量生产代码形式化证明已确认阻塞、未完成**（#169
假全覆盖分支已清理并关闭，不合并）。Windows `moon prove` 的 `\\?\` 路径问题与
`tools/prove_windows.ps1` workaround 说明保留。A-03 已把 `src/contracts.mbt` 的 C1–C6 统一迁移为
`Result[..., @core.SparseError]` 返回，生产合约路径不再通过 `contract_assert` /
`panic()` 做常规错误返回，`contract_assert` 已从生产合约实现中移除；完整错误映射与
公开签名迁移说明见 [`docsCONTRACTS.md`](../docsCONTRACTS.md) 与
[`docs/API_CONVENTIONS.md`](API_CONVENTIONS.md)。

## 0.11.0 发布基线

- 当前发布版本 `0.11.0`；最终验证基线：native/wasm（含 release）441/441、`moon test test --target native` 437/437、wasm-gc/js 427/427、Harness small/medium 各 130/130、确定性变异测试 70/70（100%）、`moon prove src/contracts_proof` 4 valid（仅 `FixedArray<Int32>` / `Int32` 独立模型证书）、`moon fmt --check`、`moon check --target all --deny-warn` 与 `python tools/render_performance_report.py --check` 通过。
- 本轮仅同步版本与文档（README / CHANGELOG / VERIFICATION / API 文档 / 性能报告），未修改生产 `.mbt` 算法、公开 API、`SparseError`、benchmark 输入或证明目标；P-01 全量生产代码证明仍阻塞于 MoonBit rc3 `moonc-prove` 前端能力缺口，Windows `moon prove` `\\?\` 路径异常与 `tools/prove_windows.ps1` workaround 说明保留。

## 公开签名迁移说明（A-03）

`src/contracts.mbt` 属于 `hp0200/moonbit-sparse-math/src` 包（不是 `lib.mbt`
根门面重导出符号）；以下 6 个公开签名按 A-03 统一迁移，调用方需要显式处理
`Result` 并匹配 `@core.SparseError`：

- `csr_to_coo`: `-> CooMatrix[Double]` ⇒ `-> Result[CooMatrix[Double], SparseError]`
- `transpose`: `-> SparseMatrix[Double]` ⇒ `-> Result[SparseMatrix[Double], SparseError]`
- `permute`: `-> SparseMatrix[Double]` ⇒ `-> Result[SparseMatrix[Double], SparseError]`
- `rcm`: `-> Array[Int32]` ⇒ `-> Result[Array[Int32], SparseError]`
- `is_symmetric`: `-> Bool` ⇒ `-> Result[Bool, SparseError]`
- `pcg`: `-> Result[PcgOutcome, String]` ⇒ `-> Result[PcgOutcome, SparseError]`

不变项：`MAX_ITERATIONS`、`PcgOutcome`、`is_permutation`、`is_positive_definite`、
`bandwidth` 的签名未变；合法输入的计算结果、`SparseError` 既有变体语义、无关算法
与 benchmark 输入均未改变。`bandwidth` 对畸形 CSR 防御性返回 `0`（不 panic）。

## Backlog 边界说明（A-02 / S-02 / L-04）

- **A-02（contracts 独立 `pcg`）**：`src/contracts.mbt::pcg` 仍为独立的 Jacobi-only
  PCG 实现，固定使用对角逆预条件，未接收或接入自定义 `Preconditioner`；它不是
  `src/solvers/solver.mbt` 中显式预条件入口的转发路径。
- **S-02（默认 PCG 路径）**：`PCGSolver::new` / `PCGSolver::default`、legacy
  `pcg_solve`、`pcg_solve_typed` 仍固定使用 Jacobi 预条件；自定义预条件器仅通过
  显式入口 `PCGSolver::with_preconditioner`、`pcg_solve_typed_with_preconditioner`
  或 `pcg_solve_preconditioned_with_iterations` 生效。
- **L-04（非对称 Arnoldi Ritz）**：非对称 Arnoldi Ritz 值为 Galerkin 近似；
  `ArnoldiRitzValue.residual_norm` / `converged` 仅提供显式 Ritz 残差诊断，
  不提供额外误差保证 API，精度边界详见 [`docsCONTRACTS.md`](../docsCONTRACTS.md)
  与 `arnoldi_eigen` / `arnoldi_eigen_with_residuals` 的 API 注释。

> A-03 已在本轮完成生产合约的 panic → `Result` 迁移；C1–C6 仍为 `runtime-only`，
> 4 条 `proven` 仅基于 `FixedArray<Int32>` / `Int32` 独立模型证书，不代表生产 CSR
> 已证明。P-01 全量生产代码形式化证明已确认阻塞、未完成，不宣称完成；待 MoonBit
> 官方证明前端补齐 `Array` / `Double` / `String` / `Result` / SIMD / FFI 能力或引入
> 外部精化框架后再评估。Windows `moon prove` `\\?\` 路径问题保留
> `tools/prove_windows.ps1` workaround 说明。
