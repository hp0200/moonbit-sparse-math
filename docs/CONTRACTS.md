# 核心算法形式化验证合约

完整、可维护的合约状态表、证明模型边界、可建模 CSR 子集评估与已知不一致记录位于
仓库根目录的 [`docsCONTRACTS.md`](../docsCONTRACTS.md)。

## 状态摘要

| 项目 | 状态 | 模型边界 / 实际实现 |
| --- | --- | --- |
| C1 `csr_to_coo` | `unknown / runtime-only` | `contract_assert` 运行时断言；已对齐 `@core.to_coo` 存储推断口径（无存储列时 `cols = 0`；零 nnz 不再 panic；尾部空列不保留）；证明后端不支持 `Array<T>` |
| C2 `transpose` | `unknown / runtime-only` | `contract_assert` 运行时断言；已对齐 `@core.transpose` 存储推断口径（零 nnz/尾部空行不再 panic；尾部空行与逻辑空列不保留）；证明后端不支持 `Array<T>` |
| C3 `permute` | `unknown / runtime-only` | `contract_assert` 运行时断言；已对齐 `@core.apply_ordering` 归一化语义（归一化后 nnz <= 输入 nnz；去重/去零/合并抵消不再触发 panic） |
| C4 `rcm` | `unknown / runtime-only` | 运行时断言覆盖完整后置条件；内部调用 `permute`，继承 C3 归一化 nnz 语义；仍为 `runtime-only` |
| C5 `is_symmetric` | `unknown / runtime-only` | 返回 `true` 后逐项运行时复核；全局/局部容差口径差异；未对生产存储或浮点容差自动证明 |
| C6 `pcg` | `unknown / runtime-only` | 失败返回 `Err(String)`，成功返回路径执行运行时断言；浮点迭代语义超出证明后端模型 |
| P1–P4 | `proven` | 仅 `FixedArray<Int32>` / `Int32` 独立模型证书，每条 1 个目标、共 4 goals；不等于生产 CSR 已证明 |

证明目标数：**4**（`FixedArray<Int32>` 独立模型）；CI `prove` 门槛保持
`>= 4 goals proved`。`moon prove` 生成的 Why3/SMT 目标不代表生产 `SparseMatrix` /
CSR 实现已被机器证明；`src/contracts.mbt` 中 C1–C6 的 `contract_assert` 失败会打印
`contract violation: ...` 并 `panic()`。

> C1/C2 的存储推断形状语义对齐与 C3/C4 的归一化 nnz 语义对齐已记录在
> [`docsCONTRACTS.md`](../docsCONTRACTS.md)；C5 容差口径等其余合约边界仍按既有
> 记录，C1–C6 仍为 `runtime-only`，4 条 `proven` 仅基于 `FixedArray<Int32>`
> 独立模型证书，不代表生产 CSR 已证明；本次未修改 `to_coo` / `transpose` 形状
> 推断、`apply_ordering` / `rcm_ordering` 归一化行为与公开签名。
