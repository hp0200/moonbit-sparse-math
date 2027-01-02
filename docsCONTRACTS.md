# 核心算法形式化验证合约

本文件记录核心算法的运行时合约、独立形式化证明证书、证明模型边界与已知不一致。
状态严格区分：

- **生产运行时合约**（`src/contracts.mbt`）：A-03 已落地，C1–C6 全部返回
  `Result[..., @core.SparseError]`，不再使用 panic / `contract_assert` 做常规错误返回；
  畸形输入、前置条件失败、数值失败、迭代未收敛以及内部后置条件失败均按 `SparseError`
  返回。C1–C6 仍是运行时合约，不是机器证明。
- **A-03 统一错误语义（已实现）**：复用 `@core.SparseError`，不修改其枚举定义与语义；
  C1–C5 从直接返回值迁移为 `Result[..., SparseError]`，C6 从 `Result[..., String]`
  迁移为 `Result[..., SparseError]`。公开签名变更与逐项迁移说明见
  [`docs/CONTRACTS.md`](docs/CONTRACTS.md) 与 [`docs/API_CONVENTIONS.md`](docs/API_CONVENTIONS.md)；
  `contract_assert` 已从生产合约实现中移除。
- **Backlog 边界（A-02 / S-02 / L-04，仅文档说明）**：`src/contracts.mbt::pcg`
  仍为 Jacobi-only 独立实现；默认 PCG 入口仍固定走 Jacobi；非对称 Arnoldi
  Ritz 值仅提供显式残差诊断，不提供额外误差保证 API。详见下文
  “Backlog 边界说明（A-02 / S-02 / L-04）”。
- **独立模型证书**（`src/contracts_proof/`）：由 `moon prove` 验证的 4 条 proof
  goals；仅建模 `FixedArray<Int32>` / `Int32`，不能等同于生产 `SparseMatrix` /
  CSR 实现已被机器证明。

## 工具链与证明模型边界

- 当前记录工具链：`moon 0.1.20261218 (6ec65ea 2026-12-18)`、
  `moonc v1.0.0-rc3+59b6157b9 (2026-12-22)`、`moonrun 0.1.20261218 (6ec65ea 2026-12-18)`；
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
- 证明后端当前不能可靠建模的对象/前端缺口：
  - 生产 `SparseMatrix[T]` 的 `Array<T>` 动态数组（`row_ptr` / `col_indices` /
    `values`）及其长度、分配与可变性语义；
  - `Double` 浮点运算（IEEE-754 舍入、NaN/Inf、相对容差、误差界）及迭代法收敛/数值行为；
  - `String`、`Result`、SIMD（`V128` / `f64x2`）、FFI / Wasm 导出以及
    `Array` / 结构体 / 枚举 / 可变数组语义；
  - CSR 归一化（排序、重复列坐标合并、精确零剔除）、RCM 图遍历以及
    `panic()` / `Result` 错误路径；
  - `@core` / `@algebra` 具体算法实现与生产数据结构之间的精化（refinement）关系。
  - 因此当前 MoonBit rc3 `moonc-prove` 前端无法在不公理化、不降级前提下完成 P-01
    全量生产代码形式化证明；只保留 4 条独立模型证书，不新增假证明或公理化文件。
- 因此 P1–P4 是 `FixedArray<Int32>` / `Int32` 独立模型上的机器证明证书，只覆盖
  排列、带宽非负与恒等重排的基础论证；C1–C6 均保持 `unknown / runtime-only`。

## 合约清单

| 合约 | 函数 / 证书 | 前置条件 | 后置条件 | 验证状态 | 实际实现与模型边界 |
| --- | --- | --- | --- | --- | --- |
| C1 格式转换保真 | `src/contracts.mbt::csr_to_coo` | 输入为合法 CSR | 返回 `Ok(res)` 时 `res.rows == contract_rows(m)`、`res.cols == contract_cols(m)`（显式 `cols`，含尾随空列/0 列）、`nnz` 与坐标数组长度一致 | `unknown / runtime-only` | 返回 `Result[CooMatrix[Double], SparseError]`；畸形 CSR/后置条件失败返回 `Err(DimensionMismatch)`，不再 panic；已对齐显式 `cols` 口径（零 nnz、尾随空列保留）；证明后端不支持 `Array<T>` |
| C2 转置维度对偶 | `src/contracts.mbt::transpose` | 输入为合法 CSR | 返回 `Ok(res)` 时 `contract_rows(res) == contract_cols(m)`、`contract_cols(res) == contract_rows(m)`（显式维度对偶）、`contract_nnz(res) == nnz` | `unknown / runtime-only` | 返回 `Result[SparseMatrix[Double], SparseError]`；畸形 CSR/后置条件失败返回 `Err(DimensionMismatch)`，不再 panic；已对齐显式 `rows`/`cols` 维度（尾随空行/空列保留）；证明后端不支持 `Array<T>` |
| C3 重排序置换正确性 | `src/contracts.mbt::permute` | 结构合法方阵、`perm.length() == rows` 且 `is_permutation(perm)` | 行数、列数保持；归一化后 `contract_nnz(result) <= nnz`（去重/合并/去零可使 nnz 减少） | `unknown / runtime-only` | 返回 `Result[SparseMatrix[Double], SparseError]`；畸形/矩形/非法置换/后置失败返回 `Err(DimensionMismatch)`，不再 panic；已对齐 `@core.apply_ordering` 归一化 nnz 语义；图排列不变量未自动证明 |
| C4 RCM 带宽不增 | `src/contracts.mbt::rcm` | 结构合法方阵且 `@algebra.is_symmetric` 为真 | 返回 `Ok(perm)` 时 `is_permutation(perm)` 且 `bandwidth(permute(m, perm)) <= bandwidth(m)` | `unknown / runtime-only` | 返回 `Result[Array[Int32], SparseError]`；畸形/矩形/非对称/后置失败返回 `Err(DimensionMismatch)`，不再 panic；内部调用 `permute`，继承 C3 归一化 nnz 语义；需 `Array` 级图不变量证明 |
| C5 对称诊断无假阳性 | `src/contracts.mbt::is_symmetric` | 结构合法 CSR | 返回 `Ok(true)` 时按 `@algebra.is_symmetric` 相同的全局容差口径（全矩阵最大存储幅值 `* 1e-12`）对存储项逐项复核镜像值 | `unknown / runtime-only` | 返回 `Result[Bool, SparseError]`；畸形返回 `Err(DimensionMismatch)`，合法非对称返回 `Ok(false)`；诊断返回 `true` 后复核发现镜像不一致返回 `Err(NumericalBreakdown)`；诊断数值策略未改变；尚未对生产存储或浮点容差语义自动证明 |
| C6 PCG 前置/后置条件 | `src/contracts.mbt::pcg` | 结构合法方阵、SPD、`b.length() == rows`、`x0.length() == rows`、对角正有限、矩阵/向量有限、`spmv` 可用 | 返回 `Ok(outcome)` 时 `iterations <= MAX_ITERATIONS` 且 `residual_norm >= 0.0`；失败返回 `Err(SparseError)` | `unknown / runtime-only` | 返回 `Result[PcgOutcome, SparseError]`；畸形/非方阵/长度不符 -> `DimensionMismatch`，非有限/非对称/非 SPD/非正对角/数值 breakdown/后置失败 -> `NumericalBreakdown`，达到迭代上限 -> `NotConverged`；独立 PCG 实现（A-02：Jacobi-only）；浮点迭代语义超出证明后端模型 |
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
（Why3 + Z3 5.1.0）实测 proof report：

```json
{"result":"success","summary":{"valid":4,"invalid":0,"timeout":0,"oom":0,"step_limit":0,"unknown":0,"failure":0},"failures":[],"slow_goals":[]}
```

> 本地 Windows 环境说明：当前工具链（`moon 0.1.20261218`）的 `moon prove`
> 客户端会把生成的 Why3 配置中的 `datadir`/`libdir` 写成 `//?/C:/...` 扩展路径，
> Why3 harness 在创建目录时报 `anomaly: Unix.Unix_error(Unix.EINVAL, "mkdir", ...)`
> 而失败。仓库保留 `tools/prove_windows.ps1` 作为 workaround：通过等价底层命令
> `moonc-prove -prove-whyml` 对同一 `.mlw` 使用常规路径 Why3 配置与 Z3 5.1.0 完成本地复算；
> 该路径问题属于工具链 Windows 行为，本次不升级工具链，CI Linux `moon prove` 流程与
> 4 goals 门槛保持不变。该 workaround 仅验证模型证书，不代表生产代码证明。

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
2. **固定维度 / 固定 nnz 不能覆盖实际布局**：`SparseMatrix` 显式保存 `cols`，
   `to_coo` / `transpose` 使用显式维度；C1 / C2 运行时合约已按显式列数口径对齐并记录
   （不再因零 nnz / 尾部空行 panic，尾随空列保留），但证明模型仍无法表达依赖
   `Array` 存储与动态显式维度的过程。
3. **规范化语义已对齐但超出证明模型**：`apply_ordering` 会排序、合并重复列坐标并丢弃
   精确零；C3 / C4 运行时合约已按归一化后 `nnz <= 输入 nnz` 语义对齐并记录（不再断言
   `nnz` 不变），但证明模型侧仍无法表达动态数组与归一化过程，不能把运行时 Result
   合约校验当作模型证明。
4. **浮点与图算法超出模型**：C5 的相对容差、C6 的 PCG 浮点迭代与收敛、C4 的 RCM
   图遍历均无法用 `Int32` / `FixedArray<Int32>` 模型表达。
5. **只增加 `FixedArray` 辅助引理不能提升生产合约**：在独立模型上追加
   `is_permutation` / 恒等重排 / 带宽非负的更多变体，不会证明任何 C1–C6 生产函数，
   只会虚增 `proved` 目标数。

后续若证明后端支持 `Array<T>` / 结构体 / 浮点模型，或提供生产 CSR 表示与形式模型
之间经过验证的精化关系，再评估提升 P1–P4 与 C1–C6；在此之前保持 `runtime-only`
记录，不夸大证明强度。

### P-01 全量生产代码形式化证明阻塞记录（最终状态）

- 状态：未完成 / 阻塞；`#169` 的假全覆盖分支已清理并关闭，不合并；main 不含
  `proof/`、`tools/formal_proof/` 等伪流水线文件。
- 当前 `moon prove src/contracts_proof` 的 4 条 `proved` 仅为 `FixedArray<Int32>` /
  `Int32` 独立模型证书，不代表生产 CSR/算法/浮点/SIMD/FFI/Wasm 实现已证明；
  C1–C6 保持 `unknown / runtime-only`。
- 当前工具链记录：`moon 0.1.20261218 (6ec65ea)`、`moonc v1.0.0-rc3+59b6157b9`、
  `moonrun 0.1.20261218`；`moonc-prove` 前端不支持 `Array`、`Double`、`String`、
  `Result`、SIMD、FFI，缺少 IEEE-754/误差界、结构体/枚举/可变数组语义及生产实现↔
  模型精化关系。
- Windows `moon prove` 的 `\\?\` verbatim 路径异常保留 `tools/prove_windows.ps1`
  workaround（当前 `moonc-prove` 复算 `valid: 4 / invalid: 0`）；该脚本仅验证模型证书，
  不代表生产代码证明。
- 后续触发条件：MoonBit 官方补齐验证前端能力、引入外部精化框架或单独立项长期验证专项。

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
     `perm.length()` / `is_permutation` 的前置校验保留并已改为返回 `Err(DimensionMismatch)`。
   - 该对齐仅为运行时断言与文档/测试同步，C3/C4 仍为 `unknown / runtime-only`，不代表
     生产 CSR 已被机器证明。

2. **C1 `csr_to_coo` 的显式逻辑列数语义（已对齐）**
   - `@core.to_coo`（`src/core/coo.mbt`）直接复制 `SparseMatrix.cols` 作为 `CooMatrix.cols`；
     尾随空列、全零列、0 列与空矩阵的列宽均保留。
   - 早期 C1 使用 `contract_cols` 在无列时返回 `rows` 的口径，导致 `n × n`
     （`n > 0`）零非零元矩阵上与存储推断的 `cols = 0` 冲突并 panic。现已按
     `@core.to_coo` 的显式列数口径对齐：无存储列时合约期望列数为 `csr.cols`；
     `n × n` 零非零元矩阵、空矩阵与尾部空列矩阵均不再 panic。
   - `test/contracts_test.mbt` 已补充零 nnz 方阵、空矩阵、尾部空列矩阵回归测试；
     `@core.to_coo` 的公开签名不变，形状语义改为显式 `csr.cols`。

3. **C2 `transpose` 的显式维度语义（已对齐）**
   - `@core.transpose`（`src/core/csr.mbt`）使用显式 `csr.cols` 作为转置结果行数，
     显式返回列数为原矩阵行数；尾随空行与尾部空列均按显式维度保留。
   - 早期 C2 按存储坐标推断语义对齐，零非零元方阵与尾部空行矩阵会触发
     行/列数断言 panic。现已按显式维度对齐：转置结果行数等于输入 `csr.cols`，
     结果列数等于输入行数；零 nnz 方阵与尾部空行矩阵均不再 panic。
   - `test/contracts_test.mbt` 已补充零 nnz 方阵与尾部空行矩阵回归测试；
     `@core.transpose` 的公开签名不变，显式列数模型已落地（D-01）。

4. **A-03 统一契约错误模型（已实现：panic → Result）**
   - 迁移前：`contract_assert`（`src/contracts.mbt`）失败时打印
     `contract violation: <message>` 后调用 `panic()`；C1–C5 是 panic 型运行时断言，
     C6 `pcg` 对可预期失败返回 `Err(String)`、仅成功路径使用 `contract_assert`，调用方
     无法统一按 `Result` 处理。
   - 迁移后：C1–C6 全部返回 `Result[..., @core.SparseError]`，`contract_assert` 已从
     生产合约实现中移除；内部前置/后置契约校验失败也返回 `Err`，生产合约路径不再用
     panic 做常规错误返回。复用既有 `SparseError` 变体，不改变其枚举语义。
   - 错误映射：C1/C2 畸形 CSR 或后置条件失败 -> `DimensionMismatch`；C3 畸形/矩形/
     非法置换（长度、重复、越界、负值）/后置条件失败 -> `DimensionMismatch`；C4 畸形/
     矩形/非对称/后置条件失败 -> `DimensionMismatch`；C5 畸形 -> `DimensionMismatch`、
     合法非对称 -> `Ok(false)`、诊断 `true` 后复核不一致 -> `NumericalBreakdown`；
     C6 畸形/非方阵/向量长度不符 -> `DimensionMismatch`，非有限/非对称/非 SPD/非正对角/
     `spmv` 失败/数值 breakdown/后置条件失败 -> `NumericalBreakdown`，达到
     `MAX_ITERATIONS` -> `NotConverged`。
   - 公开签名变更（`hp0200/moonbit-sparse-math/src` 包，非 `lib.mbt` 根门面）：
     `csr_to_coo` / `transpose` / `permute` / `rcm` / `is_symmetric` 从直接返回值迁移为
     `Result[..., SparseError]`；`pcg` 从 `Result[PcgOutcome, String]` 迁移为
     `Result[PcgOutcome, SparseError]`。迁移方式：调用方显式 `match` / `unwrap()` 处理
     `Result`，并将 `pcg` 的字符串错误匹配改为 `SparseError`。
   - 不变项：合法输入的计算结果、`SparseError` 既有变体语义、无关算法、benchmark
     输入、证明目标数与 CI 门槛均未改变；`bandwidth` 对畸形 CSR 返回 `0` 而不 panic。
   - 回归测试：`test/contracts_test.mbt` 更新所有调用方并新增畸形 CSR、非法置换、
     非对称/矩形/空矩阵、C6 维度/非有限/非 SPD 失败场景测试，全部断言不 panic 且返回
     预期 `SparseError`。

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
公开签名或测试期望；A-03 已在后续变更中完成统一迁移，D-01~D-04、L-01~L-03、
M-01 等其他 Backlog 项不在该历史对齐范围。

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

本次 A-03 变更将 `src/contracts.mbt` 的 C1–C6 从 panic/`Err(String)` 统一迁移为
`Result[..., @core.SparseError]`，同步 `src/contracts_proof` 说明、`docs/CONTRACTS.md`、
`docsCONTRACTS.md`、`VERIFICATION.md`、`docs/API_CONVENTIONS.md` 与受影响测试；
合法输入结果、`SparseError` 既有语义、无关算法、benchmark 输入、4 条证明目标与 CI
门槛均未改变。P-01 全量生产代码形式化证明已确认阻塞、未完成，不宣称完成；#169 假
全覆盖分支已清理并关闭，最终文档/Roadmap 收尾见 Issue #170。0.11.0 发版文档同步
（Issue #178）仅更新版本号与当前验证基线（native/wasm 441/441、test 437/437、
wasm-gc/js 427/427、Harness 130/130、mutation 70/70、prove 4 valid 模型证书），
未修改任何生产算法、公开 API、`SparseError`、benchmark 输入或 P-01 证明边界与证明目标。
