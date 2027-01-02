# 验证体系总览（VERIFICATION）

本文件汇总 0.11.0 发布基线的四层验证成果：单元测试、性质测试 Harness、形式化合约与变异测试。所有数字均来自本仓库实际执行结果，未将运行时 Result 合约或模型证书虚报为机器证明。当前基线：`moon test --target native` / `--release` 与 wasm 均为 441/441，`moon test test --target native` 为 437/437，wasm-gc/js 均为 427/427，Harness small/medium 各 130/130，变异测试 70/70，`moon prove src/contracts_proof` 4 valid（仅 `FixedArray<Int32>` / `Int32` 独立模型证书），`moon fmt --check`、`moon check --target all --deny-warn` 与 `python tools/render_performance_report.py --check` 均通过。

## 1. 验证体系总览

| 层级 | 机制 | 当前规模 | 主要作用 |
| --- | --- | --- | --- |
| 单元测试 | `moon test test` / `moon test` / CI workspace `moon test`，覆盖核心、格式转换（含 LIL/DIA）、算子（含半环乘积/PageRank）、诊断、排序（含 COLAMD）、求解器/预条件器/稀疏 LU、特征值、WASM 演示 | **test 包 437/437；本库 `moon test` 441/441（native/wasm）；wasm-gc/js 427/427；CI workspace 口径由 CI 执行** | 固定已知边界、回归行为与错误路径 |
| 性质测试 Harness | 13 个语料生成器 × 10 条数学性质，确定性 seed | **small 130/130，medium 130/130** | 检查线性性、转置对合、格式往返、SpGEMM 等价等代数性质 |
| 形式化合约 | `src/contracts.mbt` 运行时合约 + `src/contracts_proof` Why3/SMT 独立模型证书 | **4 条 `proven`（仅 `FixedArray<Int32>` 独立模型）；C1-C6 `unknown / runtime-only`** | 表达关键前置/后置条件，并对可建模的 FixedArray 模型做机器证明；生产 CSR 仍为运行时 Result 合约检查 |
| 变异测试 | `tools/mutate.sh` 注入源码，逐个运行完整 `moon test` | **70 个变异体，70 killed，0 survived** | 量化测试套件发现真实实现缺陷的能力 |

```text
                  ┌────────────────────────────────────┐
                  │ 变异测试：70/70 killed             │
                  ├────────────────────────────────────┤
                  │ 形式化：4 模型证书 + 6 runtime-only│
                  ├────────────────────────────────────┤
                  │ 性质 Harness：130 + 130 cases      │
                  ├────────────────────────────────────┤
                  │ 单元测试：437 (test) / 441 (moon)  │
                  └────────────────────────────────────┘
```

## 2. 测试覆盖统计

| 验证入口 | 命令 | 实际结果 |
| --- | --- | --- |
| 单元测试（test 包） | `moon test test --target native` | `Total tests: 437, passed: 437, failed: 0.` |
| 单元测试（本库 native / wasm；release 同） | `moon test --target native` / `moon test --target wasm` / `--release` | `Total tests: 441, passed: 441, failed: 0.`（含 `harness/external_baseline_test.mbt` 等仓库级测试） |
| 单元测试（wasm-gc / js） | `moon test --target all` | wasm-gc / js 均为 `427/427` |
| 单元测试（CI `moon test`） | CI `build-and-test` / `native` 的 `moon test` | 与本地项目依赖一致；计数以 CI 日志为准，本地不固化旧计数 |
| Harness small | `moon run harness/runner -- --seed=42 --scale=small` | `total: 130, passed: 130, failed: 0` |
| Harness medium | `moon run harness/runner -- --seed=42 --scale=medium` | `total: 130, passed: 130, failed: 0` |
| 类型检查 | `moon check --deny-warn` / `moon check --target all` | 均通过 |

Harness 的 130 个组合来自 13 个确定性语料（`random_sparse`、`diagonal_dominant`、`symmetric_positive_definite`、`block_diagonal`、`banded`、`ill_conditioned`、`rectangular`、`symmetric_indefinite`、`near_singular`、`duplicate_coordinates`、`empty_matrix`、`empty_rows`、`zero_nonzeros`）与 10 条性质（`spmv_linearity`、`spmv_zero_vector`、`spgemm_dense_equivalence`、`spgemm_identity`、`transpose_involution`、`format_roundtrip_coo`、`format_roundtrip_csc`、`symmetry_consistency`、`diagonal_dominance_check`、`spadd_subtract`）的笛卡尔积。

三种测试口径的差异来源：

- `moon test test` 只构建并运行 `test` 包的普通测试（437 个）；`test/` 中 7 个 `@bench` benchmark 不计入普通测试数。
- 本库 `moon test` 还会运行 `harness/external_baseline_test.mbt` 等仓库级测试，因此 native/wasm 为 441/441；wasm-gc/js 平台条件跳过部分用例后为 427/427。
- CI 的 setup action 不再生成 `moon.work` 或拉取外部 workspace 成员，CI 与本地使用同一 `moon.mod` / `moon.pkg` 依赖集合。

## 3. 形式化验证结果

完整记录见 [`docsCONTRACTS.md`](docsCONTRACTS.md) 与 [`docs/CONTRACTS.md`](docs/CONTRACTS.md)。

| 合约 | 函数 / 证书 | 验证状态 | 模型边界 / 说明 |
| --- | --- | --- | --- |
| C1 格式转换保真 | `csr_to_coo` | `unknown / runtime-only` | `Result[CooMatrix, SparseError]` 运行时合约（畸形 CSR 或后置失败返回 `DimensionMismatch`，不再 panic）；已对齐 `to_coo` 存储推断口径（无存储列时 cols=0；零 nnz 不再 panic） |
| C2 转置维度对偶 | `transpose` | `unknown / runtime-only` | `Result[SparseMatrix, SparseError]` 运行时合约（畸形 CSR 或后置失败返回 `DimensionMismatch`）；已对齐 `transpose` 存储推断口径（零 nnz/尾部空行不再 panic） |
| C3 重排序置换正确性 | `permute` | `unknown / runtime-only` | `Result[SparseMatrix, SparseError]` 运行时合约（畸形/非方阵/非法置换/后置失败返回 `DimensionMismatch`）；已对齐 `apply_ordering` 归一化 nnz 语义（<= 输入 nnz） |
| C4 RCM 带宽不增 | `rcm` | `unknown / runtime-only` | `Result[Array[Int32], SparseError]` 运行时合约（畸形/非方阵/非对称/后置失败返回 `DimensionMismatch`）；内部调用 `permute`，继承 C3 归一化 nnz 语义 |
| C5 对称诊断无假阳性 | `is_symmetric` | `unknown / runtime-only` | `Result[Bool, SparseError]` 运行时合约（畸形 CSR 返回 `DimensionMismatch`，诊断 `true` 后复核不一致返回 `NumericalBreakdown`）；返回 `true` 后按与 `@algebra.is_symmetric` 相同的全局容差口径逐存储项运行时复核；已对齐容差口径（诊断 true 时不再 panic）；未对生产存储自动证明 |
| C6 PCG 前置/后置条件 | `pcg` | `unknown / runtime-only` | `Result[PcgOutcome, SparseError]` 运行时合约：畸形/非方阵/长度不符返回 `DimensionMismatch`，非有限/非对称/非 SPD/非正对角/非正曲率等返回 `NumericalBreakdown`，达到 `MAX_ITERATIONS` 返回 `NotConverged`，成功路径显式校验后置条件（失败返回 `NumericalBreakdown`）；独立 `pcg` 为 Jacobi-only（A-02，未接入自定义预条件器）；浮点模型超出证明后端 |
| P1 恒等排列证书 | `proof_identity_permutation` | `proven` | `FixedArray<Int32>` 独立模型，1 个目标；非生产 CSR 证明 |
| P2 带宽非负证书 | `proof_bandwidth_nonnegative` | `proven` | `FixedArray<Int32>` 独立模型，1 个目标；非生产 CSR 证明 |
| P3 恒等重排保值证书 | `proof_apply_identity` | `proven` | `FixedArray<Int32>` 独立模型，1 个目标；非生产 CSR 证明 |
| P4 对角零带宽证书 | `proof_zero_bandwidth` | `proven` | `Int32` 标量模型，1 个目标；非生产 CSR 证明 |

本次对 `src/contracts_proof` 生成的 WhyML 目标通过 `moon prove` 的底层
`moonc-prove -prove-whyml`（Why3 + Z3 5.1.0）实测的 proof report：

```json
{"result":"success","summary":{"valid":4,"invalid":0,"timeout":0,"oom":0,"step_limit":0,"unknown":0,"failure":0},"failures":[],"slow_goals":[]}
```

CI 的 `prove` job 在 Ubuntu 上安装 Z3 后运行 `Z3PATH=/usr/bin/z3 moon prove src/contracts_proof`，解析 `N goals proved` 并要求 `N >= 4`（门槛未降低）。本机 Windows 上当前 rc3 工具链的 `moon prove` 调用链中使用 `\\?\`（verbatim）路径（生成配置带 `//?/` 前缀，且直接以 verbatim `-prove-whyml` 路径调用 `moonc-prove` 可复现同一异常），触发 `Unix.Unix_error(Unix.EINVAL, "mkdir", "\\\\?")`；测试 `--why3-config`、`MOON_HOME`、`MOON_PROVE_PRELUDE_OVERRIDE` 等配置/环境变量规避仍会复现，属于工具链 Windows 路径封装限制。仓库提供等价复算脚本 `tools/prove_windows.ps1`：使用普通相对路径重新调用 `moonc-prove -prove-whyml`，输出 `_build/verif/src/contracts_proof/contracts_proof.proof.json`，并要求 `result=success`、`valid >= 4`、`invalid=0`；当前实测 `4 valid / 0 invalid`。Linux CI 仍直接运行 `moon prove`，未改变门槛；详见 [`docsCONTRACTS.md`](docsCONTRACTS.md)。

A-03 已把 C1–C6 生产实现统一迁移为 `Result[..., @core.SparseError]` 运行时合约：`contract_assert` 已从生产合约实现移除，畸形/非法输入与后置条件失败不再 `panic()`，而是按 `SparseError` 语义返回 `DimensionMismatch` / `NumericalBreakdown` / `NotConverged`；合法输入的计算结果与既有迭代次数/残差语义保持不变，`SparseError` 枚举未修改。当前证明后端不能直接建模生产 CSR 的 `Array<T>`，因此 C1-C6 均不标记为 `proven`；C5 已对齐 `@algebra.is_symmetric` 的全局容差口径（诊断返回 `true` 时 C5 复核不再 panic，诊断数值策略未改变），C1/C2 已对齐存储推断形状语义，C3/C4 已对齐 `apply_ordering` 归一化 nnz 语义（均仍为 runtime-only，不修改生产形状推断或归一化行为）。

> **诚实性边界（N6）**：当前的形式化证明（4 goals proved）是基于 `FixedArray<Int32>` 独立模型的证书，仅覆盖排列、带宽非负与恒等重排，不能等同于生产环境的 `SparseMatrix` / CSR 实现已被自动证明。C1-C6 均保持 `unknown / runtime-only`（A-03 已统一为 `Result[..., SparseError]` 运行时合约）。

### 3.1 P-01 全量生产代码形式化证明阻塞记录

- **状态**：未完成 / 阻塞；`#169` 的假全覆盖分支已清理并关闭，不合并，main 不含 `proof/` 或 `tools/formal_proof/`。
- **当前 proved 的真实范围**：`moon prove src/contracts_proof` 的 4 条 `proven`（P1–P4）仅为 `FixedArray<Int32>` / `Int32` 独立模型证书，只覆盖排列、带宽非负与恒等重排等模型属性；不代表生产 `SparseMatrix` / CSR 实现、数值算法或公开 API 已被机器证明。C1–C6 仍为 `unknown / runtime-only`。
- **工具链阻塞**：当前 MoonBit rc3 工具链（`moon 0.1.20261218 (6ec65ea)`、`moonc v1.0.0-rc3+59b6157b9`、`moonrun 0.1.20261218`）的 `moonc-prove` 前端不支持生产代码使用的 `Array`、`Double`、`String`、`Result`、SIMD、FFI；同时缺少 IEEE-754 舍入/NaN/Inf/误差界、结构体/枚举/可变数组语义以及生产实现与证明模型之间的精化关系。当前条件下无法在不公理化、不降级的前提下完成全量生产代码形式化证明。
- **Windows 路径问题**：`moon prove` 的 `\\?\` verbatim 路径异常仍存在；`tools/prove_windows.ps1` 保留为 `moonc-prove -prove-whyml` 等价复算 workaround，当前输出 `result=success, valid=4, invalid=0`，仅验证上述模型证书，不是生产证明。
- **后续触发条件**：MoonBit 官方补齐验证前端能力，或引入外部精化验证框架，或单独立项长期验证专项后，再重新评估 P-01。

## 4. 变异测试结果

变异测试报告：

- 补强前：[`tools/mutation-report.initial.json`](tools/mutation-report.initial.json)
- 补强后：[`tools/mutation-report.json`](tools/mutation-report.json)

| 指标 | 当前结果 |
| --- | ---: |
| 变异体总数 | 70 |
| Killed | 70 |
| Survived | 0 |
| Mutation score | **100.00%** |

> 初始基线报告（36 个变异体）保留在 [`tools/mutation-report.initial.json`](tools/mutation-report.initial.json)；当前 70 个变异体由 CI `mutation` job 每次重新执行并校验下限（CI/本地默认棘轮下限 `minimum_killed=70`、`minimum_score=0.8`；当前实际 70/70 killed）。

### 4.1 按算子分类

| 算子 | Killed / Total | 分数 |
| --- | ---: | ---: |
| 算术 `+ ↔ -`、`* ↔ /` | 7 / 7 | 100% |
| 关系 `== ↔ !=`、`< ↔ <=`、`> ↔ >=` | 29 / 29 | 100% |
| 边界循环 off-by-one | 9 / 9 | 100% |
| 累加 `acc += x ↔ acc = x` | 6 / 6 | 100% |
| 逻辑 `&& ↔ ||`、`!` 取反 | 11 / 11 | 100% |
| 数据 CSR/COO 行 ↔ 列 | 8 / 8 | 100% |

### 4.2 按目标文件分类

| 文件 | Killed / Total | Survived |
| --- | ---: | ---: |
| `src/ops/spgemm.mbt` | 5 / 5 | 0 |
| `src/core/csr.mbt` | 7 / 7 | 0 |
| `src/core/ordering.mbt` | 9 / 9 | 0 |
| `src/ops/basic_ops.mbt` | 5 / 5 | 0 |
| `src/algebra/diagnostics.mbt` | 4 / 4 | 0 |
| `src/core/coo.mbt` | 6 / 6 | 0 |
| `src/solvers/solver.mbt` | 13 / 13 | 0 |
| `src/solvers/gmres.mbt` | 6 / 6 | 0 |
| `src/core/io.mbt` | 8 / 8 | 0 |
| `src/solvers/ilu0.mbt` | 2 / 2 | 0 |
| `src/solvers/interfaces.mbt` | 2 / 2 | 0 |
| `src/solvers/numeric_cholesky.mbt` | 1 / 1 | 0 |
| `src/solvers/ldlt.mbt` | 1 / 1 | 0 |
| `src/solvers/structural_rank.mbt` | 1 / 1 | 0 |

### 4.3 补强前 7 个 survived 的逐条结论

| ID | 位置 | 结论 | 补强动作 | 最终结果 |
| --- | --- | --- | --- | --- |
| `arith-05` | `ordering.mbt:157` | 测试盲区：缺少重复 CSR 列坐标合并时的减法检测 | 新增 `apply_ordering merges duplicate CSR coordinates` | killed |
| `rel-03` | `ordering.mbt:79` | 测试盲区：只检查带宽不增，未固定邻居度数优先的精确顺序 | 新增 `rcm_ordering orders neighbors by degree then index` | killed |
| `rel-05` | `diagnostics.mbt:77` | 测试盲区：未覆盖相对容差恰好相等的边界 | 新增 `is_symmetric accepts a difference exactly at relative tolerance` | killed |
| `rel-06` | `ordering.mbt:53` | 测试盲区：未覆盖等最小度节点的确定性起点选择 | 新增 `rcm_ordering starts tied components at the lowest index` | killed |
| `accum-03` | `ordering.mbt:157` | 测试盲区：与 `arith-05` 同一重复坐标合并路径 | 由重复 CSR 坐标合并测试覆盖 | killed |
| `accum-06` | `diagnostics.mbt:28` | 测试盲区：镜像项存在重复坐标时，未验证求和而非覆盖 | 新增 `is_symmetric merges duplicate coordinates when checking mirrors` | killed |
| `logic-03` | `ordering.mbt:19` | 非对称输入盲区：对称矩阵下邻接集不变，但 RCM 文档承诺将有向存储按无向图解释 | 新增 `rcm_ordering symmetrizes directed edges` | killed |

上述 7 条为初始基线（36 个变异体）中的 survived 项，补强后没有 survived 变异体；变异目录后续扩充至 70 个变异体（覆盖 14 个文件）时仍保持 0 survived，因此不存在最终仍被判定为“等价变异”的条目。

## 5. 验证边界与已知限制

1. **`moon prove` 的存储模型限制与 P-01 阻塞**：证明后端当前不能直接建模生产 CSR 的 `Array<T>`、结构体字段、`Double` 浮点/容差、归一化与图算法，且 MoonBit rc3 `moonc-prove` 前端不支持生产代码使用的 `Array`、`Double`、`String`、`Result`、SIMD、FFI，同时缺少 IEEE-754/误差界、结构体/枚举/可变数组语义及生产实现↔模型精化关系；因此 C1-C6 仍是运行时 Result 合约（A-03），4 条 `proven` 来自 `FixedArray<Int32>` / `Int32` 独立模型证书（各 1 个目标），不能等同于生产实现已被自动证明，P-01 全量生产代码证明已确认阻塞、未完成。C5 已对齐 `@algebra.is_symmetric` 的全局容差口径并记录于 [`docsCONTRACTS.md`](docsCONTRACTS.md)；C1/C2 已对齐存储推断形状语义，C3/C4 已对齐归一化 nnz 语义（均仍为 runtime-only）。此外当前 rc3 工具链在 Windows 上运行 `moon prove` 存在 `\\?\` Why3 verbatim 路径异常；本地使用仓库脚本 `tools/prove_windows.ps1` 通过 `moonc-prove -prove-whyml` 等价复算（proof report `valid: 4` / `invalid: 0`），脚本仅在已知 Windows 路径异常时回退，其它失败仍返回非零；CI Linux `moon prove` 门槛保持 `>= 4 goals proved`。
2. **变异测试为脚本降级方案**：MoonBit 没有原生 mutation testing 框架，`moon test --help` 也没有相应选项；本项目使用确定性的 70 条变异目录，不是任意随机变异生成器。
3. **构建失败/超时计分口径**：`arith-02` 将泛型 `*` 改成 `/` 后因 `T` 未实现 `Div` 而构建失败；`data-04`（`src/core/coo.mbt:42`）触发超时；两者按“非零退出/超时即 killed”计分，其余 68 个变异体由测试失败捕获。报告保留了 `failure_kind` 字段，便于区分。
4. **变异范围有限**：当前覆盖 14 个文件，包括 `src/ops/spgemm.mbt`、`src/core/csr.mbt`、`src/core/coo.mbt`、`src/core/ordering.mbt`、`src/ops/basic_ops.mbt`、`src/algebra/diagnostics.mbt`、`src/solvers/solver.mbt`、`src/solvers/gmres.mbt`、`src/core/io.mbt`、`src/solvers/ilu0.mbt`、`src/solvers/interfaces.mbt`、`src/solvers/numeric_cholesky.mbt`、`src/solvers/ldlt.mbt`、`src/solvers/structural_rank.mbt`；未覆盖 CSC/BSR/SELL/CSV、eigen/facade/plugins、符号 Cholesky/消去树/诊断扩展、`src/wasm` 和测试代码本身，也未做跨包变异。
5. **性能与规模未覆盖**：未验证超大稀疏矩阵的缓存局部性、内存峰值、超长运行时间或大规模 RCM 的性能退化。
6. **并发与平台未覆盖**：当前 Harness 和变异执行是单进程确定性流程；未覆盖并发调用、线程安全、WASM 浏览器运行时差异或文件系统异常。
7. **Harness 语料有限**：small/medium 各 13 类生成矩阵、固定 seed 42；不能替代真实工业矩阵集或随机长时间性质测试。
8. **CI 已覆盖证明、Harness 与变异测试，但仍是单平台、单进程流程**：GitHub Actions 现会执行 `moon prove src/contracts_proof`、small/medium Harness 与 70 个变异体，并上传带 commit SHA 的报告 artifact；尚未覆盖其他平台矩阵、并发执行或浏览器运行时差异。
9. **全仓格式检查已清理历史漂移**：全仓 `moon fmt --check` 已通过（0 漂移）；此前由 #44 跟踪的历史格式漂移已在 T-03/#145 中清账，CI lint 统一执行全仓严格格式检查。
10. **Backlog 边界（仅文档说明，A-02 / S-02 / L-04）**：`src/contracts.mbt::pcg`
    仍为独立的 Jacobi-only 实现（固定对角逆预条件，未接入自定义预条件器，A-02）；
    默认 `PCGSolver::new/default`、legacy `pcg_solve`、`pcg_solve_typed` 固定走
    Jacobi，自定义预条件器仅通过显式入口生效（S-02）；非对称 Arnoldi Ritz 值
    仅提供显式 Ritz 残差 `||A u - theta u||_2` 与收敛诊断，不提供额外误差保证
    API（L-04）。本次只同步文档与 API 注释，不改算法、公开签名、默认行为或
    测试门槛。

## 6. 复现命令

```powershell
# 1. 类型检查与单元测试
moon check --deny-warn
moon check --target all
moon test
moon test test

# 2. 形式化证明（需要可用的 Z3）
$env:Z3PATH = '<path-to-z3.exe>'
moon prove src/contracts_proof
# Windows 上如遇到 Why3 \\?\ 路径异常，使用等价复算脚本
powershell -NoProfile -ExecutionPolicy Bypass -File tools/prove_windows.ps1

# 3. 性质测试 Harness
moon run harness/runner -- --scale=small --output=property-report-small.json
moon run harness/runner -- --scale=medium --output=property-report-medium.json

# 4. 变异测试（Linux/macOS/Git Bash）
bash tools/mutate.sh --label final --output tools/mutation-report.json

# Windows 也可直接调用 Python 入口
python tools/mutate.py --label final --output tools/mutation-report.json

# 只校验 70 个源码锚点，不执行变异
bash tools/mutate.sh --dry-run
```

CI 入口为 `.github/workflows/ci.yml`，包含 `build-and-test`、`native`、`lint`、`unit-test`、`harness`、`prove`、`mutation` 七个 job。`mutation-report.json` 与两份 `property-report-*.json` 会以包含 commit SHA 的 artifact 名称上传；lint job 对全仓执行 `moon fmt --check` 严格检查，历史格式漂移已清理并完成 #44 清账（T-03/#145）。

变异脚本会先运行一次基线 `moon test`，逐个注入变异体并运行完整测试，无论成功或失败都在 `finally` 路径恢复源码，然后写入包含 `{file, operator, line, original, mutated, status}` 的 JSON 报告。

## 结论

当前测试套件对 70 个核心算法变异体达到 **100% mutation score**，性质 Harness 在 small/medium 两档各 130/130 通过，本地单元测试口径分别为 test 包 437/437、本库 `moon test` 441/441（native/wasm；release 441/441）、wasm-gc/js 427/427（CI workspace 口径由 CI 执行）；形式化层有 4 条 `FixedArray<Int32>` 独立模型证书机器证明，C1-C6 生产合约已统一为 `Result[..., SparseError]` 运行时合约（A-03），仍如实保持 `unknown / runtime-only`，且已知合约边界与生产实现口径已记录在 [`docsCONTRACTS.md`](docsCONTRACTS.md)。P-01 全量生产代码形式化证明未完成，当前受 MoonBit rc3 `moonc-prove` 前端能力缺口阻塞，不以模型证明或脚本分数替代真实工程边界。
