# 核心算法形式化验证合约

完整、可维护的合约状态表、证明模型边界、可建模 CSR 子集评估与已知不一致记录位于
仓库根目录的 [`docsCONTRACTS.md`](../docsCONTRACTS.md)。

## 状态摘要

| 项目 | 状态 | 模型边界 / 实际实现 |
| --- | --- | --- |
| C1 `csr_to_coo` | `unknown / runtime-only` | `contract_assert` 运行时断言；已对齐 `@core.to_coo` 显式逻辑列数口径（直接复制 `csr.cols`，尾随空列/零列/空矩阵与 `cols = 0` 均保留；零 nnz 不再 panic）；证明后端不支持 `Array<T>` |
| C2 `transpose` | `unknown / runtime-only` | `contract_assert` 运行时断言；已对齐 `@core.transpose` 显式维度口径（返回 `cols` 行、`rows` 逻辑列；零 nnz/尾部空行不再 panic，尾随空列保留）；证明后端不支持 `Array<T>` |
| C3 `permute` | `unknown / runtime-only` | `contract_assert` 运行时断言；已对齐 `@core.apply_ordering` 归一化语义（归一化后 nnz <= 输入 nnz；去重/去零/合并抵消不再触发 panic） |
| C4 `rcm` | `unknown / runtime-only` | 运行时断言覆盖完整后置条件；内部调用 `permute`，继承 C3 归一化 nnz 语义；仍为 `runtime-only` |
| C5 `is_symmetric` | `unknown / runtime-only` | 返回 `true` 后按与 `@algebra.is_symmetric` 相同的全局容差口径逐存储项运行时复核；已对齐容差口径（诊断返回 `true` 时不再 panic）；未对生产存储或浮点容差自动证明 |
| C6 `pcg` | `unknown / runtime-only` | 独立 `pcg` 为 Jacobi-only（A-02，未接入自定义预条件器）；失败返回 `Err(String)`，成功返回路径执行运行时断言；浮点迭代语义超出证明后端模型 |
| P1–P4 | `proven` | 仅 `FixedArray<Int32>` / `Int32` 独立模型证书，每条 1 个目标、共 4 goals；不等于生产 CSR 已证明 |

证明目标数：**4**（`FixedArray<Int32>` 独立模型）；CI `prove` 门槛保持
`>= 4 goals proved`。`moon prove` 生成的 Why3/SMT 目标不代表生产 `SparseMatrix` /
CSR 实现已被机器证明；`src/contracts.mbt` 中 C1–C5 的 `contract_assert` 失败会打印
`contract violation: ...` 并 `panic()`，C6 `pcg` 的参数/数值/迭代失败返回
`Err(String)`，仅成功返回路径使用 `contract_assert`，调用方无法统一按 `Result`
处理。将 panic 统一改为 `Result` 属于公开语义/breaking 设计，记录为 Backlog，
本次仅做文档/状态表对齐，不改变现有 panic/Err 语义。

## Backlog 边界说明（仅文档）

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

> C1/C2 的显式逻辑列数/显式维度语义对齐、C3/C4 的归一化 nnz 语义对齐与 C5 的全局容差口径对齐
> 已记录在 [`docsCONTRACTS.md`](../docsCONTRACTS.md)；C1–C6 仍为 `runtime-only`，4 条
> `proven` 仅基于 `FixedArray<Int32>` 独立模型证书，不代表生产 CSR 已证明；本次未修改
> `to_coo` / `transpose` 的显式列数契约、`apply_ordering` / `rcm_ordering` 归一化行为、
> `@algebra.is_symmetric` 数值策略与公开签名。
