# 核心算法形式化验证合约

本文件记录核心算法的运行时合约、独立形式化证明证书、证明模型边界与已知不一致。
状态严格区分：

- **生产运行时合约**（`src/contracts.mbt`）：C1–C5 以 panic 型 `contract_assert` 做运行时
  断言，失败时打印 `contract violation: <message>` 并 `panic()`，不是机器证明；C6 部分
  失败返回 `Err(String)`，仅成功返回路径使用 `contract_assert`。
- **A-03 混合错误语义（仅文档/状态表对齐）**：C1–C5 的 panic 与 C6 的 `Err(String)`
  混合存在，调用方无法统一按 `Result` 处理；将 panic 统一改为 `Result` 属于公开语义/
  breaking 设计，记录为 Backlog，本次不改变 panic 机制或 C6 返回行为。
- **Backlog 边界（A-02 / S-02 / L-04，仅文档说明）**：`src/contracts.mbt::pcg`
  仍为 Jacobi-only 独立实现；默认 PCG 入口仍固定走 Jacobi；非对称 Arnoldi
  Ritz 值仅提供显式残差诊断，不提供额外误差保证 API。详见下文
  “Backlog 边界说明（A-02 / S-02 / L-04）”。
- **独立模型证书**（`src/contracts_proof/`）：由 `moon prove` 验证的 4 条 proof
  goals；仅建模 `FixedArray<Int32>` / `Int32`，不能等同于生产 `SparseMatrix` /
  CSR 实现已被机器证明。

## 工具链与证明模型边界

- 本次审计工具链：`moon 0.1.20261207 (454d7df 2026-12-07)`、
  `moonc v1.0.0-rc2+ca74ebe6d (2026-12-04)`、`moonrun 0.1.20261207`；
  本次不涉及工具链升级。
- 合约语法：`where { proof_require: ...; proof_ensure: result => ... }`；
  循环不变式见 `proof_contracts.mbt` 内的
  `where { proof_invariant: ...; proof_reasoning: ... }`。
- 证明后端可建模的对象：
  - `FixedArray<Int32>` 定长整数数组与 `Int32` 算术/比较；
  - 一阶全称量词谓词（`src/contracts_proof/proof_contracts.mbtp` 中的
    `proof_is_permutation`、`proof_identity_permutation_post`、`proof_same_values`）；
  - 循环不变量与前置/后置条件：`moon prove` 调用 `moonc-prove` 生成 Why3
    `.mlw` 目标，再由 SMT solver 求解（CI 通过 `Z3PATH=/usr/bin/z3` 使用 Z3）。
- 证明后端当前不能可靠建模的对象：
  - 生产 `SparseMatrix[T]` 的 `Array<T>` 动态数组（`row_ptr` / `col_indices` /
    `values`）及其长度、分配与可变性语义；
  - `Double` 浮点运算（舍入、NaN/Inf、相对容差）及迭代法收敛/数值行为；
  - CSR 归一化（排序、重复列坐标合并、精确零剔除）、RCM 图遍历以及
    `panic()` / `Result` 错误路径；
  - `@core` / `@algebra` 具体算法实现与生产数据结构之间的精化（refinement）关系。
- 因此 P1–P4 是 `FixedArray<Int32>` / `Int32` 独立模型上的机器证明证书，只覆盖
  排列、带宽非负与恒等重排的基础论证；C1–C6 均保持 `unknown / runtime-only`。

## 合约清单

| 合约 | 函数 / 证书 | 前置条件 | 后置条件 | 验证状态 | 实际实现与模型边界 |
| --- | --- | --- | --- | --- | --- |
| C1 格式转换保真 | `src/contracts.mbt::csr_to_coo` | 输入为合法 CSR | `result.rows == contract_rows(m)`、`result.cols == 存储推断列跨度（max(col_indices)+1，无存储列时为 0）`、`nnz` 与坐标数组长度一致 | `unknown / runtime-only` | 调用 `@core.to_coo` 后用 4 条 `contract_assert` 检查；已对齐 `@core.to_coo` 存储推断口径（零 nnz 不再 panic，尾部空列不保留）；证明后端不支持 `Array<T>` |
| C2 转置维度对偶 | `src/contracts.mbt::transpose` | 输入为合法 CSR | `contract_rows(result) == 存储推断列跨度(m)`、`contract_cols(result) == 存储推断行跨度(m)`、`contract_nnz(result) == nnz` | `unknown / runtime-only` | 调用 `@core.transpose` 后用 3 条 `contract_assert` 检查；已对齐存储坐标形状推断（零 nnz / 尾部空行不再 panic，尾部空行与逻辑空列不保留）；证明后端不支持 `Array<T>` |
| C3 重排序置换正确性 | `src/contracts.mbt::permute` | `perm.length() == rows` 且 `is_permutation(perm)` | 行数、列数保持；归一化后 `contract_nnz(result) <= nnz`（去重/合并/去零可使 nnz 减少） | `unknown / runtime-only` | 前置条件与后置条件均为 `contract_assert`；已对齐 `@core.apply_ordering` 归一化 nnz 语义（见下）；图排列不变量未自动证明 |
| C4 RCM 带宽不增 | `src/contracts.mbt::rcm` | 输入矩阵对称（`@algebra.is_symmetric`，失败时 panic） | 返回值为排列，且 `bandwidth(permute(m, result)) <= bandwidth(m)` | `unknown / runtime-only` | 运行时断言覆盖完整后置条件；内部调用 `permute`，继承 C3 归一化 nnz 语义（`<= 输入 nnz`）；需 `Array` 级图不变量证明 |
| C5 对称诊断无假阳性 | `src/contracts.mbt::is_symmetric` | 无 | 返回 `true` 时按 `@algebra.is_symmetric` 相同的全局容差口径（全矩阵最大存储幅值 `* 1e-12`）对存储项逐项复核镜像值 | `unknown / runtime-only` | 返回 `true` 后使用全局容差逐存储项运行时复核；已对齐 `@algebra.is_symmetric` 容差口径，诊断返回 `true` 时不再 panic；诊断数值策略未改变；尚未对生产存储或浮点容差语义自动证明 |
| C6 PCG 前置/后置条件 | `src/contracts.mbt::pcg` | SPD、`b.length() == a.rows`、`x0.length() == a.rows`、对角正性、`spmv` 可用 | 成功返回 `Ok` 时 `iterations <= MAX_ITERATIONS` 且 `residual_norm >= 0.0`；失败返回 `Err(String)` | `unknown / runtime-only` | 独立 PCG 实现（A-02：固定对角逆预条件、Jacobi-only，未接入自定义预条件器）；维度/SPD/对角/`spmv`/方向/迭代上限失败返回 `Err`，成功返回路径执行 2 条 `contract_assert`；浮点迭代语义超出证明后端模型 |
| P1 恒等排列证书 | `src/contracts_proof::proof_identity_permutation` | `0 <= n` | 返回长度 `n` 且包含 `0..n-1` 的排列（`proof_identity_permutation_post`） | `proven` | `FixedArray<Int32>` 独立模型；由 1 个 Why3/SMT 目标证明；不等于生产 `Array` CSR 已证明 |
| P2 带宽非负证书 | `src/contracts_proof::proof_bandwidth_nonnegative` | 无 | `0 <= result` | `proven` | `FixedArray<Int32>` 独立模型；由 1 个 Why3/SMT 目标证明；非生产 `bandwidth` 函数证明 |
| P3 恒等重排保值证书 | `src/contracts_proof::proof_apply_identity` | 无 | 返回数组长度和逐元素值与原数组一致（`proof_same_values`） | `proven` | `FixedArray<Int32>` 独立模型；由 1 个 Why3/SMT 目标证明；非生产 `permute` 证明 |
| P4 对角零带宽证书 | `src/contracts_proof::proof_zero_bandwidth` | 无 | `result == 0 && 0 <= result` | `proven` | `Int32` 标量模型；由 1 个 Why3/SMT 目标证明；非生产 `bandwidth` 证明 |

## 验证结果

当前证明包包含 4 条 proof goals，均属于上述 `FixedArray<Int32>` / `Int32` 独立模型。
CI 的 `prove` job（`.github/workflows/ci.yml`）在 Ubuntu 上安装 Z3，执行：

```bash
Z3PATH=/usr/bin/z3 moon prove src/contracts_proof
```

并解析输出中的 `N goals proved`，要求 `N >= 4`（门槛未降低）。本次对
`src/contracts_proof` 生成的 WhyML 目标直接运行 `moonc-prove -prove-whyml`
（Why3 + Z3 5.3.3）实测 proof report：

```json
{"result":"success","summary":{"valid":4,"invalid":0,"timeout":0,"oom":0,"step_limit":0,"unknown":0,"failure":0},"failures":[],"slow_goals":[]}
```

> 本地 Windows 环境说明：当前工具链（`moon 0.1.20261207`）的 `moon prove`
> 客户端会把生成的 Why3 配置中的 `datadir`/`libdir` 写成 `//?/C:/...` 扩展路径，
> Why3 harness 在创建目录时报 `anomaly: Unix.Unix_error(Unix.EINVAL, "mkdir", ...)`
> 而失败。本次通过等价底层命令 `moonc-prove -prove-whyml` 对同一 `.mlw` 使用
> 常规路径 Why3 配置与缓存 Z3 5.3.3 完成本地复算；该路径问题属于工具链 Windows
> 行为，本次不升级工具链，CI Linux `moon prove` 流程与 4 goals 门槛保持不变。

## 可建模 CSR 子集评估

已按以下候选维度评估最小可建模 CSR 子集：固定长度索引、固定矩阵维度 / 固定非零元数、
显式 CSR 合法性前置条件（`row_ptr` 单调、列索引范围、数组长度一致）、规范化后不变量
（去重、去零）与证明模型的对齐方式。

结论：**当前证明后端下不存在能够可靠建模且不引入不真实假设的生产 CSR 子集，本次
不新增 proof goals，维持 4 条 `proven` 模型证书与 CI `>= 4` 门槛。** 原因：

1. **存储表示不可忠实映射**：生产 `SparseMatrix[T]` 以 `Array<T>` 动态数组存储；
   证明后端只支持 `FixedArray<Int32>`。把 `Array` 当作定长 `FixedArray` 需要额外
   假设动态数组长度、可变性与别名语义一致，当前没有数组长度或可变性模型，属于
   不真实假设。
2. **固定维度 / 固定 nnz 不能覆盖实际布局**：`SparseMatrix` 不显式保存列数，
   `to_coo` / `transpose` 从 `col_indices` 最大值与存储行跨度推断形状；C1 / C2
   运行时合约已按存储推断口径对齐并记录（不再因零 nnz / 尾部空行 panic），但
   证明模型仍无法表达依赖存储坐标的动态形状推断过程。
3. **规范化语义已对齐但超出证明模型**：`apply_ordering` 会排序、合并重复列坐标并丢弃
   精确零；C3 / C4 运行时合约已按归一化后 `nnz <= 输入 nnz` 语义对齐并记录（不再断言
   `nnz` 不变），但证明模型侧仍无法表达动态数组与归一化过程，不能把运行时断言当作
   模型证明。
4. **浮点与图算法超出模型**：C5 的相对容差、C6 的 PCG 浮点迭代与收敛、C4 的 RCM
   图遍历均无法用 `Int32` / `FixedArray<Int32>` 模型表达。
5. **只增加 `FixedArray` 辅助引理不能提升生产合约**：在独立模型上追加
   `is_permutation` / 恒等重排 / 带宽非负的更多变体，不会证明任何 C1–C6 生产函数，
   只会虚增 `proved` 目标数。

后续若证明后端支持 `Array<T>` / 结构体 / 浮点模型，或提供生产 CSR 表示与形式模型
之间经过验证的精化关系，再评估提升 P1–P4 与 C1–C6；在此之前保持 `runtime-only`
记录，不夸大证明强度。

## 已知断言与生产实现不一致（含已对齐记录）

1. **C3 / C4 `permute` / `rcm` 的 nnz 断言与 `@core.apply_ordering` 归一化语义（已对齐）**
   - `apply_ordering`（`src/core/ordering.mbt`）会按新列排序、合并重复输出列（值相加），
     并丢弃精确零（`if value != 0.0`）；对非法 perm 或 rectangular/invalid CSR 返回
     `ordering_empty_matrix()`（`values = []`、`col_indices = []`、`row_ptr = [0]`）。
   - 早期 `permute`（`src/contracts.mbt`）断言 `contract_nnz(result) == nnz`，输入若含
     重复列坐标、显式零存储值或重复项相加为零时会触发 `panic()`。现已对齐为归一化后
     nnz 语义：`contract_nnz(result) <= nnz`（失败消息
     `"C3: normalized nonzero count increased"`），与去重/去零/合并抵消后的结果一致。
   - `rcm` 为了计算后置带宽会调用 `permute(matrix, result)`，继承 C3 的归一化 nnz 语义；
     重复坐标/显式零/抵消为零的合法输入不再因 nnz 断言崩溃。
   - `test/contracts_test.mbt` 已补充重复列坐标、显式零、合并抵消为零、`rcm` 继承语义与
     非法 perm 触发 `@core.apply_ordering` 空矩阵兼容路径的回归测试；`apply_ordering` /
     `rcm_ordering` 的归一化行为、空矩阵兼容策略和签名未改变，`permute` 对
     `perm.length()` / `is_permutation` 的前置 `contract_assert` 也未放宽。
   - 该对齐仅为运行时断言与文档/测试同步，C3/C4 仍为 `unknown / runtime-only`，不代表
     生产 CSR 已被机器证明。

2. **C1 `csr_to_coo` 对零非零元矩阵的列数推断语义（已对齐）**
   - `@core.to_coo`（`src/core/coo.mbt`）以 `max(col_indices) + 1` 推断列数；
     `col_indices` 为空时 `cols = 0`。
   - 早期 C1 使用 `contract_cols` 在无列时返回 `rows` 的口径，导致 `n × n`
     （`n > 0`）零非零元矩阵上 `contract_cols = n` 与 `@core.to_coo` 的 `cols = 0`
     冲突并 panic。现已按 `@core.to_coo` 的存储推断口径对齐：无存储列时合约
     期望列数为 `0`；尾部逻辑空列不保留；`n × n` 零非零元矩阵、空矩阵与尾部
     空列矩阵均不再 panic。
   - `test/contracts_test.mbt` 已补充零 nnz 方阵、空矩阵、尾部空列矩阵回归测试；
     `@core.to_coo` 的公开签名与形状推断行为未改变。

3. **C2 `transpose` 的形状推断语义（已对齐）**
   - `@core.transpose`（`src/core/csr.mbt`）以 `max(col_indices) + 1` 计算新
     行数（无列时为 0），只按存储坐标构造 `t_row_ptr` / `t_col_indices`，不保留
     尾部空行或逻辑列数；转置结果列跨度由原矩阵最后一个非空行号 + 1 决定
     （无存储项时为 0）。
   - 早期 C2 按逻辑 `rows`/`cols` 断言，零非零元方阵与尾部空行矩阵会触发
     行/列数断言 panic。现已按存储坐标推断语义对齐：转置结果行数等于输入存储
     列跨度，结果列数等于输入存储行跨度；零 nnz 方阵与尾部空行矩阵均不再 panic。
   - `test/contracts_test.mbt` 已补充零 nnz 方阵与尾部空行矩阵回归测试；未引入
     显式列数字段，`@core.transpose` 的公开签名与形状推断行为未改变。后续若需
     保留逻辑维度，仍属于显式列数模型的独立设计项。

4. **`contract_assert` 的 panic 语义与混合错误路径（仅文档/状态表对齐）**
   - `contract_assert`（`src/contracts.mbt`）失败时打印 `contract violation: <message>`
     后调用 `panic()`，不是可恢复的 `Result::Err`。C1–C5 断言及 C4 的对称性前置条件
     失败都会 panic。
   - C6 `pcg` 对维度不匹配、非 SPD、非正对角、`spmv` 失败、预条件残差或搜索方向非正、
     迭代上限达到等情况返回 `Err(String)`；仅成功返回路径使用 2 条 `contract_assert`。
     因此调用方无法把所有合约失败统一按 `Result` 处理。
   - C4 内部调用 `permute`、C6 内部调用 `is_symmetric` / `is_positive_definite`，
     这些嵌套调用也可能触发上述断言或 panic；本次仅记录，不改生产语义。
   - A-03 Backlog：将 panic 统一改为 `Result` 会改变公开错误语义（breaking），需要
     独立设计评估；本 Issue 不实现，仅明确文档与状态表口径。

5. **C5 对称诊断的全局容差口径（已对齐）**
   - `@algebra.is_symmetric`（`src/algebra/diagnostics.mbt`）使用以全矩阵最大存储幅值为
     基准的全局容差 `scale * 1e-12`，并把绝对值不超过该容差的存储项视作缺失
     （`continue`）；该诊断数值策略未修改。
   - 早期 `contract_close`（`src/contracts.mbt`）使用逐对比较的局部容差
     `1e-12 * max(1, |left|, |right|)`；C5 在 `is_symmetric` 返回 `true` 后逐元素用局部
     容差复核，大尺度矩阵上可能因全局/局部口径差异 panic。
   - 现 C5 复核改为与 `@algebra.is_symmetric` 相同的全局容差（最大存储幅值
     `* 1e-12`），按存储项逐项校验镜像值，并保留对显式零/容差内小项的跳过与重复坐标
     求和口径；诊断返回 `true` 时 C5 不再因容差口径差异 panic，诊断返回 `false` 时 C5
     仍返回 `false`。
   - `test/contracts_test.mbt` 已补充 130×130 大尺度矩阵（全局容差通过）与正常/边界
     非对称矩阵（诊断返回 `false`）回归测试；`@algebra.is_symmetric` 的数值策略与公开
     行为未改变，C5 仍为 `unknown / runtime-only`。

## Backlog 边界说明（A-02 / S-02 / L-04）

本节只同步当前代码实际行为与文档/状态边界，不改变算法、公开签名、默认行为或 API。

- **A-02（contracts 独立 `pcg`）**：`src/contracts.mbt::pcg` 仍为独立 PCG
  实现，固定使用对角逆预条件（`diagonal_inverse`），是 Jacobi-only 路径；
  该函数不接收 `Preconditioner`，尚未接入自定义预条件器，与
  `src/solvers/solver.mbt` 的显式预条件器入口不是同一条路径。
- **S-02（默认 PCG 路径）**：`PCGSolver::new` / `PCGSolver::default`、legacy
  `pcg_solve` 与 `pcg_solve_typed` 仍固定走 Jacobi 对角预条件；
  `PCGSolver::new/default` 创建的对象仅在调用方显式使用
  `PCGSolver::with_preconditioner` 时携带自定义预条件器。自定义预条件器仅通过
  显式入口 `PCGSolver::with_preconditioner`、`pcg_solve_typed_with_preconditioner`
  或 `pcg_solve_preconditioned_with_iterations` 生效。
- **L-04（非对称 Arnoldi Ritz 值）**：`arnoldi_eigen` / `arnoldi_eigen_with_residuals`
  返回的非对称 Ritz 值是 Galerkin 近似；`ArnoldiRitzValue` 的 `residual_norm`
  是显式计算的 `||A u - theta u||_2`，`converged` 仅表示是否满足给定残差阈值。
  该残差诊断不构成特征值/特征向量误差的额外保证，缺陷或高度非正规矩阵上
  精度可能低于残差暗示；本次不新增任何误差保证 API，仅明确该近似精度边界。

上述三项仅做文档与公开 API doc comment 对齐，不修改生产算法逻辑、默认路径、
公开签名或测试期望；A-03、D-01~D-04、L-01~L-03、M-01 等其他 Backlog 项不在本次范围。

## 复现命令

```powershell
# 类型与单元测试
moon check --deny-warn
moon check --target all
moon test
moon test test

# 形式化证明（Linux/CI：需要 Z3；门槛 >= 4 goals proved）
$env:Z3PATH = '<path-to-z3.exe>'
moon prove src/contracts_proof
```

CI 的 `prove` job 会安装 Z3，并通过 `Z3PATH=/usr/bin/z3 moon prove src/contracts_proof`
执行证明，同时校验至少 `4 goals proved`。上述 4 条 `proven` 结果由 CI 的独立 `prove`
job 在 Linux/Z3 环境持续校验；本次文档与状态同步不减少证明目标、不降低门槛。

## 范围声明

本次变更对齐 C5 合约复核的全局容差口径、同步 A-03 panic/Err 混合语义文档与回归测试；
不修改 `@algebra.is_symmetric` 数值策略与公开行为、`@core.to_coo` / `@core.transpose`
形状推断、`@core.apply_ordering` / `@core.rcm_ordering` 归一化行为、证明目标、CI 门槛、
性能报告或工具链。
