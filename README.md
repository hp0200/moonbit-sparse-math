# moonbit-sparse-math
[![CI](https://github.com/hp0200/moonbit-sparse-math/actions/workflows/ci.yml/badge.svg)](https://github.com/hp0200/moonbit-sparse-math/actions/workflows/ci.yml)
[![mooncakes](https://img.shields.io/badge/mooncakes-v0.7.0-green)](https://mooncakes.io/docs/#/hp0200/moonbit-sparse-math)

🌐 [在线体验：5000 节点星云交互演示](https://hp0200.github.io/moonbit-sparse-math/examples/showcase.html)

> 面向 WebAssembly 的稀疏线性代数库，为 Luna-Flow 数值生态补齐稀疏计算能力

## ✨ 项目简介
`moonbit-sparse-math` 是基于 MoonBit 开发的高性能稀疏矩阵库，主打 Wasm 原生场景，聚焦有限元、偏微分方程、图计算、稀疏AI算子等工程场景。
本库不重复造通用代数抽象，**作为 Luna-Flow（floating）生态的配套稀疏后端**，和现有稠密数值能力形成互补，补齐生态中缺失的稀疏矩阵运算与稀疏求解能力。

## 📁 项目结构
- `src/core/`：CSR、CSC、COO、Sell-C-σ 稀疏矩阵结构与基础运算
- `src/ops/`：稀疏矩阵乘法等代数运算
- `src/solvers/`：CG、PCG、GMRES 迭代求解器、Cholesky 直接求解器与结构秩前置门禁
- `src/algebra/`：格式转换与数值诊断工具
- `src/wasm/`：WebAssembly 零拷贝接口
- `test/`：跨包集成与回归测试

## 📦 当前已实现功能
- **数据格式**：CSR / CSC / COO / Sell-C-σ 与稠密二维数组双向转换；Matrix Market (`.mtx`) 读写及对称矩阵展开。
- **核心运算**：CSR / Sell-C-σ SpMV（标量与 V128 SIMD）、矩阵转置、SPA SpGEMM、基础稀疏算子（加减、缩放、Hadamard 积、对角缩放、行切片）。
- **求解与诊断**：支持直接法（Cholesky）与迭代法（PCG/GMRES）双引擎求解；Hopcroft-Karp 结构秩判定与求解器前置门禁；对角占优、对称性、正定性、连通分量诊断；幂迭代条件数估算。
- **结构分析**：RCM (Reverse Cuthill-McKee) 重排序；稀疏矩阵与有向图邻接表双向互转。
- **数值类型**：泛型 `Int` / `Double` / `Float`；`Complex` 复数类型与复 SpMV。
- **WebAssembly 与生态**：Wasm 零拷贝内存互通；Luna-Flow 泛型代数接入；CSR 与 Sell-C-σ SpMV 的 V128 SIMD 优化与真实 Benchmark 跑分。
- **工程验证**：多 Target CI（wasm / wasm-gc / js）、CI 第三方依赖 warning 精准过滤、SciPy 真实矩阵对拍、单元 / Harness / 形式化 / 变异测试门禁。

## 🏗️ 架构规划 (Roadmap)
- [x] CSR / CSC / COO 数据结构与双向转换
- [x] Matrix Market (`.mtx`) 稀疏矩阵读写与对称矩阵展开
- [x] SpMV、矩阵转置、SPA SpGEMM 稀疏矩阵乘法
- [x] PCG 预条件共轭梯度稀疏求解器（支持泛型）
- [x] 数值诊断：对角占优、对称性、正定性、连通分量与幂迭代条件数
- [x] RCM (Reverse Cuthill-McKee) 矩阵重排序
- [x] 基础稀疏算子：加减、缩放、Hadamard 积、对角缩放、行切片
- [x] 稀疏矩阵与图邻接表双向互转
- [x] 泛型 `Int` / `Double` / `Float` 与 `Complex` 复数支持
- [x] SpMV V128 SIMD 优化 + 真实 Benchmark 跑分
- [x] Sell-C-σ 稀疏格式与 slice-major V128 SIMD SpMV
- [x] Hopcroft-Karp 结构秩判定与求解器前置门禁
- [x] WebAssembly 动态内存零拷贝互通
- [x] 接入 Luna-Flow 泛型代数生态
- [x] 多 Target CI（wasm / wasm-gc / js）、第三方 warning 精准过滤与棘轮式测试门禁
- [x] SciPy 真实矩阵 (`bcsstk01`) SpMV 外部基线对拍
- [x] GMRES 广义最小残差法求解器（用于非对称矩阵）
- [x] 稀疏直接法：消去树、符号/数值 Cholesky 分解与 `cholesky_solve`
- [ ] SpGEMM SIMD / 基于 BSR 分块格式的 GPU 深度优化
- [ ] 端侧医疗图像卷积与处理示例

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

> **关于耗时**：当前 Benchmark 数字比较的是本库内部的标量 / V128 路径；我们没有在同一硬件与运行时上采集 SciPy 与本库的直接耗时，因此不宣称未经测量的加速比。本库 SpMV 在 wasm 端侧本地执行，生产路径无需将矩阵和向量发送到远程数值服务，可避免跨网络往返开销。

## 🧪 测试 & CI

当前验证基线：`moon test` **125/125**、Harness small/medium 各 **60/60**、**4 goals proved**、变异测试 **52/52 killed（100%）**。

### CI 流水线

| Job | 职责 | 阻塞条件 |
| :--- | :--- | :--- |
| `build-and-test` | 执行默认 / `wasm-gc` / `js` 三目标 `moon check` 与完整 `moon test`（含 bcsstk01 外部对拍） | 任一目标检查失败或测试失败 |
| `lint` | 执行格式检查与 `moon check --deny-warn`，精准过滤第三方依赖警告 | 变更文件格式错误、本库源码出现 warning 或 error |
| `unit-test` | 运行 `moon test test`，以 91 条为棘轮下限 | 测试非全绿或总数低于 91 |
| `harness` | 运行 small/medium 性质测试并校验 JSON 报告 | 退出码非 0、字段缺失或存在失败用例 |
| `prove` | 安装 Z3 后运行 `moon prove src/contracts_proof` | 少于 4 goals proved |
| `mutation` | 真实执行 52 个源码变异体并校验报告 | killed 低于 52 或 score 低于 0.8 |

CI 使用 `actions/cache@v4` 缓存 MoonBit registry 与 `_build`，cache key 包含 OS、MoonBit 版本和 `hashFiles`。变异报告与性质测试报告会作为带 commit SHA 的 artifact 上传，便于直接下载核对。

> 本库源码严格保持 0 warning，CI 通过自定义脚本实现了对第三方依赖警告的精准过滤与放行。

### 本地复现

```bash
moon check --no-mbti
moon test
moon run harness/runner -- --scale=small --output=property-report-small.json
moon run harness/runner -- --scale=medium --output=property-report-medium.json
moon prove src/contracts_proof
python3 tools/mutate.py --label ci --output tools/mutation-report.json
```

## 🚀 快速使用
```moonbit
// 示例：构造CSR稀疏矩阵，执行SpMV
let csr = CSR::from_dense(...)
let vec = [1.0, 2.0, 3.0]
let res = csr.spmv(vec)

``` 
## 🎯 定位与价值
- 场景明确：面向科学计算、有限元仿真、图神经网络等重度稀疏计算场景
- Wasm原生优化：已实现 Wasm 零拷贝互通与端侧 SpMV，避免跨网络数值调用与不必要的数据拷贝。
- 生态互补：对接 Luna-Flow 泛型代数体系，复用它的抽象，避免重新设计一套代数trait
- 可控工程体量：单点深耕稀疏线性代数，以算法深度取胜，而非堆砌大量无关组件

## 📄 License
Apache License 2.0


