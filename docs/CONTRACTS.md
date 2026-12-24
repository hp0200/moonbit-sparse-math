# 核心算法形式化验证合约

完整、可维护的合约状态表、证明模型边界、可建模 CSR 子集评估与已知不一致记录位于
仓库根目录的 [`docsCONTRACTS.md`](../docsCONTRACTS.md)。

## 状态摘要

| 项目 | 状态 | 模型边界 / 实际实现 |
| --- | --- | --- |
| C1 `csr_to_coo` | `unknown / runtime-only` | `contract_assert` 运行时断言；证明后端不支持 `Array<T>`；零非零元矩阵存在列数推断冲突 |
| C2 `transpose` | `unknown / runtime-only` | `contract_assert` 运行时断言；证明后端不支持 `Array<T>`；零非零元或尾部空行矩阵存在形状推断冲突 |
| C3 `permute` | `unknown / runtime-only` | `contract_assert` 运行时断言；`@core.apply_ordering` 的去重/去零与 nnz 断言冲突 |
| C4 `rcm` | `unknown / runtime-only` | 运行时断言覆盖完整后置条件；内部调用 `permute`，继承 C3 冲突 |
| C5 `is_symmetric` | `unknown / runtime-only` | 返回 `true` 后逐项运行时复核；全局/局部容差口径差异；未对生产存储或浮点容差自动证明 |
| C6 `pcg` | `unknown / runtime-only` | 失败返回 `Err(String)`，成功返回路径执行运行时断言；浮点迭代语义超出证明后端模型 |
| P1–P4 | `proven` | 仅 `FixedArray<Int32>` / `Int32` 独立模型证书，每条 1 个目标、共 4 goals；不等于生产 CSR 已证明 |

证明目标数：**4**（`FixedArray<Int32>` 独立模型）；CI `prove` 门槛保持
`>= 4 goals proved`。`moon prove` 生成的 Why3/SMT 目标不代表生产 `SparseMatrix` /
CSR 实现已被机器证明；`src/contracts.mbt` 中 C1–C6 的 `contract_assert` 失败会打印
`contract violation: ...` 并 `panic()`。

> 本次审计仅同步文档与状态记录；已知的 C1 / C2 / C3 断言与生产实现不一致处已在
> [`docsCONTRACTS.md`](../docsCONTRACTS.md) 中记录，不在本次修改生产代码或公开语义。
