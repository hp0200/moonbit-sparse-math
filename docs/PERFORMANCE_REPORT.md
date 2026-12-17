# SuiteSparse 真实矩阵性能实证报告

> Issue: [#76](https://github.com/hp0200/moonbit-sparse-math/issues/76) · 分支：`perf/real-matrix-benchmark`
> 本报告由 `tools/render_performance_report.py` 从 `test_data/scipy_baseline.json` 与 `test_data/moonbit_baseline.json` 自动合并生成。

## 结论摘要

- 真实矩阵：**4 个 SuiteSparse 矩阵**，覆盖 对称正定（SPD）（`thermomech_dM`）、对称不定（`turon_m`）、非对称（`twotone`）、高行/列方差矩形（`image_interp`），规模 120,750–240,000 行、711,683–1,690,876 展开非零元。
- 数值一致性：**全部通过**。SpMV 的和、范数与采样值在 `1e-09` 相对容差内一致；`thermomech_dM` 的 Jacobi-PCG 终残差为 `8.094e-09`（MoonBit `8.094e-09`，解范数相对差约 `1.331e-14`）；SELL SIMD 与 CSR SpMV 对拍通过。
- 性能：MoonBit Wasm 相对同机原生 SciPy，SpMV 耗时约 **10.0x–13.5x**，PCG 约 **5.7x**，RCM 约 **3.0x–4.0x**。
- SIMD：可运行矩阵上 `spmv_sell_simd` 比 CSR 标量慢 **1.56x–1.60x**，本组真实矩阵上没有观察到 SELL SIMD 收益。

## 实测环境

- SciPy 基线：SciPy 1.18.1 / NumPy 2.5.4 / Python 3.12.0
- 平台：`Windows-11-10.0.26200-SP0`，CPU 逻辑核数：`24`
- SciPy 基线生成时间（UTC）：`2026-12-17T13:27:49+00:00`
- MoonBit 基线目标：`wasm`，计时器：`env.now (ms)`，生成时间（UTC）：`2026-12-17T13:28:09+00:00`
- MoonBit 与 SciPy 使用同一确定性向量 `x[i] = (i % 5) - 2`；两份基线均排除矩阵文件读取/解析时间，只测计算内核。

## 真实矩阵套件

矩阵均来自 SuiteSparse Matrix Collection，原始归档与解压后的 `.mtx` SHA256 固定在 `test_data/manifest_real.json`；大文件缓存于 `test_data/real/` 且不提交入库。

| 矩阵 | 类别 | 规模 (rows × cols) | 存储 NNZ | 展开 NNZ | 行 nnz CV / max | 对称 | SPD | `.mtx` SHA256 |
| --- | --- | ---: | ---: | ---: | ---: | :---: | :---: | --- |
| `thermomech_dM` | 对称正定（SPD） | 204,316 × 204,316 | 813,716 | 1,423,116 | `0.10 / 10` | 是 | 是 | `dc16ccbdafd4…` |
| `turon_m` | 对称不定 | 189,924 × 189,924 | 912,345 | 1,690,876 | `0.31 / 11` | 是 | 否 | `4901bd2e656a…` |
| `twotone` | 非对称 | 120,750 × 120,750 | 1,224,224 | 1,224,224 | `1.48 / 185` | 否 | 否 | `9d5ffb1f79a8…` |
| `image_interp` | 高行/列方差矩形 | 240,000 × 120,000 | 711,683 | 711,683 | `0.69 / 5` | 否 | 否 | `802277a69d2c…` |

## 数值正确性与对拍

判定阈值：SpMV 的 sum / `||y||₂` / 采样值均在相对容差 `1e-09` 内一致；PCG 需要两侧均为 `ok`，终残差均不超过 `1e-06`，且解向量的和与范数相对差不超过 `1e-06`；SELL SIMD 必须与 CSR SpMV 在相同容差下对拍通过。

| 矩阵 | SpMV 范数相对差 | 采样最大相对差 | PCG 状态 | PCG 终残差 SciPy / MoonBit | PCG 解范数相对差 | RCM 带宽 SciPy / MoonBit | SELL 对拍 |
| --- | ---: | ---: | :---: | :---: | ---: | :---: | :---: |
| `thermomech_dM` | 1.388e-17 | 0.000e+00 | 通过 | 8.094e-09 / 8.094e-09 | 1.331e-14 | 427 / 253 | 通过 |
| `turon_m` | 4.047e-15 | 0.000e+00 | 不适用 | 不适用 | 不适用 | 4353 / 4353 | 通过 |
| `twotone` | 7.100e-15 | 0.000e+00 | 不适用 | 不适用 | 不适用 | 90714 / 48924 | 通过 |
| `image_interp` | 6.609e-15 | 0.000e+00 | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 |

## SpMV 性能对比

| 矩阵 | 展开 NNZ | MoonBit Wasm (ms) | SciPy (ms) | 耗时比 (MoonBit Wasm / SciPy) |
| --- | ---: | ---: | ---: | ---: |
| `thermomech_dM` | 1,423,116 | 12.94 | 1.300 | 9.96x |
| `turon_m` | 1,690,876 | 13.24 | 1.305 | 10.15x |
| `twotone` | 1,224,224 | 9.225 | 0.762 | 12.11x |
| `image_interp` | 711,683 | 9.086 | 0.673 | 13.50x |

耗时比大于 `1x` 表示 MoonBit 比同机原生 SciPy 更慢。SpMV 是典型的访存带宽受限内核，SciPy/NumPy 使用编译型 C 循环与连续内存访问；MoonBit Wasm 当前测量使用 `wasm` 目标，计时方式：`env.now (ms)`。

## PCG 收敛与性能对比

PCG 只对对称正定（SPD）矩阵适用。对称不定、非对称与矩形矩阵在两份基线中均标记为 `not_applicable`，避免把数学上无效的 CG 迭代当作性能数据。两侧均使用 Jacobi 对角预条件、相对残差目标 `1e-8`、最大迭代 `3000`。

| 矩阵 | SciPy 迭代 | SciPy 耗时 (ms) | MoonBit Wasm 耗时 (ms) | 耗时比 | SciPy 终残差 | MoonBit 终残差 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `thermomech_dM` | 17 | 65.56 | 375.00 | 5.72x | 8.094e-09 | 8.094e-09 |

MoonBit 侧复用公开 API `@solvers.pcg_solve`，该 API 不暴露逐迭代回调，因此基线记录耗时、独立复算的最终相对残差与解向量指纹；SciPy 侧通过 `callback` 记录完整收敛轨迹。

### `thermomech_dM` SciPy Jacobi-PCG 收敛轨迹

共 17 次迭代；表中展示归一化残差 `||r_k|| / ||b||`。

| 迭代 | 相对残差 |
| ---: | ---: |
| 0 | 1.000e+00 |
| 1 | 4.161e-01 |
| 2 | 1.344e-01 |
| 3 | 4.423e-02 |
| 4 | 1.452e-02 |
| 5 | 4.765e-03 |
| 6 | 1.556e-03 |
| 7 | 5.078e-04 |
| 8 | 1.668e-04 |
| 9 | 5.507e-05 |
| 10 | 1.819e-05 |
| 11 | 6.001e-06 |
| 12 | 1.984e-06 |
| 13 | 6.562e-07 |
| 14 | 2.190e-07 |
| 15 | 7.289e-08 |
| 16 | 2.424e-08 |
| 17 | 8.094e-09 |

## RCM 带宽与性能对比

| 矩阵 | 原始带宽 | SciPy 后带宽 | MoonBit 后带宽 | SciPy 降幅 | MoonBit 降幅 | SciPy (ms) | MoonBit (ms) | 耗时比 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `thermomech_dM` | 204276 | 427 | 253 | +99.8% | +99.9% | 38.76 | 121.00 | 3.12x |
| `turon_m` | 185352 | 4353 | 4353 | +97.7% | +97.7% | 32.55 | 98.00 | 3.01x |
| `twotone` | 21749 | 90714 | 48924 | -317.1% | -124.9% | 29.07 | 116.00 | 3.99x |
| `image_interp` | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 |

说明：RCM 面向对称稀疏结构。`twotone` 的带宽从原始值上升，原因是其结构为有向/非对称图，两侧实现会先做结构对称化；这属于正常现象，不应解读为 RCM 实现错误。`image_interp` 不适用 RCM（例如矩形矩阵）。SciPy 与 MoonBit 的 RCM 在平局打破与实现细节上不同，后带宽不要求逐位相等。

## SELL SIMD vs CSR 标量 SpMV

| 矩阵 | 行 nnz min/mean/max | 行 nnz CV | CSR (ms) | SELL SIMD (ms) | SELL / CSR | padding 比率 | 最大绝对差 | 对拍 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| `thermomech_dM` | 4/6.97/10 | 0.10 | 12.94 | 20.43 | 1.58x | 0.0000% | 2.711e-20 | 通过 |
| `turon_m` | 1/8.90/11 | 0.31 | 13.24 | 20.69 | 1.56x | 0.0002% | 7.105e-15 | 通过 |
| `twotone` | 1/10.14/185 | 1.48 | 9.225 | 14.78 | 1.60x | 0.0025% | 7.276e-12 | 通过 |
| `image_interp` | 0/2.97/5 | 0.69 | 9.086 | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 |

**SIMD 收益衰减的矩阵与原因**：

- 可运行的矩阵（`thermomech_dM`、`turon_m`、`twotone`）上，`spmv_sell_simd` 均慢于 CSR 标量 `spmv`（耗时比 1.56x–1.60x）；跳过的矩阵：`image_interp`（不适用，原因：SellMatrix stores only row count in the current API; rectangular SELL SpMV is not exposed）。
- SpMV 是低算术强度、访存受限的内核；本组矩阵平均每行仅 6.97–10.14 个非零元，2-lane `f64x2` 循环迭代次数很少，向量化收益容易被块控制流、行重排/逆置换以及 `sorted_y` 与 `y` 两次输出写回抵消。
- `thermomech_dM` 的 padding 比率为 0.0000%、行 nnz CV 仅 0.10，但 SELL SIMD / CSR 为 1.58x，说明主要开销来自 SELL 布局与额外写回，而非 padding 本身；`twotone` 的行 nnz CV 为 1.48、最长行 185、padding 比率 0.0025%，SELL SIMD / CSR 为 1.60x，高行方差会进一步放大块内不均衡与离散访存开销。
- 若未来要继续挖掘 SIMD，更值得尝试的是 CSR 原生向量化（无需行重排）、复用输出缓冲区、减少临时数组、在 Wasm SIMD128 上使用更宽的向量，以及对高方差行做负载均衡；单纯把 CSR 转成当前 SELL-C-2 布局无法在这类真实矩阵上带来收益。

## 内存占用对比

| 矩阵 | CSR 理论存储 | SciPy SpMV 峰值 | MoonBit SpMV 工作集估算 | SciPy PCG 峰值 | MoonBit PCG 估算 | SciPy RCM 峰值 | MoonBit RCM 估算 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `thermomech_dM` | 17.07 MiB | 1.56 MiB | 20.18 MiB | 9.36 MiB | 26.42 MiB | 50.42 MiB | 30.26 MiB |
| `turon_m` | 20.08 MiB | 1.45 MiB | 22.97 MiB | 不适用 | 不适用 | 59.50 MiB | 35.15 MiB |
| `twotone` | 14.47 MiB | 943.7 KiB | 16.31 MiB | 不适用 | 不适用 | 42.95 MiB | 25.19 MiB |
| `image_interp` | 9.06 MiB | 1.83 MiB | 11.81 MiB | 不适用 | 不适用 | 不适用 | 不适用 |

口径说明：SciPy 的 `memory_peak_bytes` 是 `tracemalloc` 在单次操作期间观测到的 Python/NumPy 可见峰值分配（矩阵已加载，不含矩阵本身常驻内存）；MoonBit 的 `memory_estimate_bytes` 是 CSR 常驻存储加活跃向量的解析估算（非进程峰值）。二者不是同一口径，不能直接用比值判断运行时总内存高低；CSR 理论存储列给出了两者共同的数据结构基线。

## Native 与 Wasm 测量口径差异

当前 `test_data/moonbit_baseline.json` 的实测数据来自 MoonBit Wasm 后端；Native 后端使用系统 C 工具链（`clang` / `gcc` / `cl`）直接编译为宿主 CPU 原生代码，两者的启动开销、内存模型、SIMD 代码生成与运行时环境不同，耗时不能脱离口径直接横比。

| 对比项 | Wasm 基线 | Native 对照 |
| --- | --- | --- |
| 目标与运行方式 | `wasm` 目标（`moon run` 执行） | `native` 目标（`moon check/test --target native`） |
| 编译工具链 | MoonBit Wasm 后端 | Linux runner 上的 `clang` / `gcc`（或 Windows `cl`） |
| 计时口径 | `@env.now (ms)` 批平均，排除矩阵读取 | 建议复用相同 `harness/real_bench` 与输入向量，单独记录 Native 耗时 |
| 当前 Native 实测数据 | — | **待 CI 补齐** |

- **口径差异**：Wasm 的耗时包含 Wasm 运行时/线性内存访问特征，Native 耗时反映宿主 CPU 与 C 编译器的优化结果；只有在同一台机器、同一矩阵、同一 `x[i] = (i % 5) - 2` 输入与相同重复次数下分别测量，两组数字才具备可比性。
- **CI 策略**：`.github/workflows/ci.yml` 的 `native` job 仅在使用具备 `clang` 或 `gcc` 的 Linux runner 上执行 `moon check --target native` 与 `moon test --target native`；若 runner 缺少 C 编译器则记录 notice 并优雅跳过，不阻塞流水线。
- **本地状态**：当前本地开发环境未检测到 `clang` / `gcc` / `cl`，因此报告不编造 Native 耗时；待 CI 或具备工具链的机器运行相同真实矩阵 harness 后，再补充 Native 对照列并注明编译器版本与 CPU 信息。
- **优势边界**：Native 后端能直接使用宿主 CPU 与 C 工具链，但核心算法仍是纯 MoonBit 单线程实现；在大规模原生 HPC 场景中，不应预期其全面超过 SuiteSparse/BLAS/Fortran 等长期调优的 C/Fortran 库。

## 优势边界与工程结论

### Wasm 端侧的优势

- **零网络开销与数据本地性**：矩阵数据与计算都留在浏览器或端侧运行时内，避免上传到 Python/SciPy 服务再回传结果的网络往返；适合离线、隐私敏感和低延迟交互场景。
- **可嵌入性**：纯 MoonBit 产物可直接部署到 Wasm 端侧，不依赖 Python 解释器、NumPy 或 SuiteSparse 动态库；对 120,750–240,000 行、711,683–1,690,876 非零元的单次 SpMV，本次实测耗时约 9–13 ms，交互式端侧分析仍可使用。
- **工程一致性**：同一套 MoonBit 代码可跨 Wasm/JS/Native 目标复用，便于把稀疏算子嵌入现有 Web/端侧应用。

### 必须如实说明的边界

- **原始算力差距**：在本次真实矩阵上，MoonBit Wasm 的 SpMV 耗时是同机原生 SciPy 的约 10.0x–13.5x，Jacobi-PCG 约 5.7x，RCM 约 3.0x–4.0x。SciPy/SuiteSparse 长期针对 C/Fortran 内核、内存访问和编译器向量化调优；纯 MoonBit 单线程实现（尤其 Wasm）不应被宣传为在原生 CPU 大规模 HPC 场景优于 C/Fortran。
- **本次测量口径**：MoonBit 数据在 `wasm` 目标上测得，计时使用 `env.now (ms)`；本次基线未包含原生 MoonBit 对照。即便使用原生后端，在缺少多线程、手工 SIMD 和厂商数学库的情况下，也不应预期其超过 SuiteSparse/BLAS/Fortran。
- **场景建议**：端侧/浏览器/离线单次或少量迭代优先 MoonBit Wasm；大规模原生 CPU 的重复迭代、分解与高性能求解仍建议使用 SuiteSparse/SciPy，或通过原生扩展调用 C/Fortran 内核。

### 局限与后续方向

- 基线只测计算内核，不包含 Matrix Market 文本解析、矩阵下载和 JSON 序列化；端到端 Web 场景还需要把加载与内存峰值纳入单独测量。
- MoonBit `pcg_solve` 目前不暴露迭代回调，无法与 SciPy 的逐步收敛轨迹逐一比较；本报告用 `1e-06` 终残差容差和解向量指纹完成对拍。若后续公开带回调的 PCG，应补齐轨迹对拍。
- 非对称矩阵上的 RCM 带宽可能上升（本次为 `twotone`）；RCM 数学上面向结构对称图，非对称场景应改用 `A + Aᵀ` 的图结构或专门的带宽/填充减少策略。
- SELL-C-2 SIMD：本组可运行矩阵上 `spmv_sell_simd` 均慢于 CSR 标量（1.56x–1.60x），没有观察到 SELL SIMD 收益；在优化前，默认 SpMV 路径应保持 CSR 标量实现。

## 复现方式与 CI 策略

```bash
python tools/fetch_real_matrices.py
python tools/bench_vs_scipy.py
moon run harness/real_bench_runner -- --output=test_data/moonbit_baseline.json
python tools/render_performance_report.py
```

- `test_data/real/` 已加入 `.gitignore`，真实矩阵不入仓；清单固定在 `test_data/manifest_real.json`，下载脚本校验归档与 `.mtx` 的 SHA256。
- 默认 `moon test` 不会下载大矩阵：缺少 `test_data/real/*.mtx` 时集成测试打印 skip 并通过；仓库内 `test_data/bcsstk01.mtx` 的小矩阵冒烟测试始终运行。
- CI 除轻量校验（Python 脚本语法、清单结构、报告与基线一致性检查）外，还包含 `native` job：在具备 `clang` / `gcc` 的 Linux runner 上运行 `moon check --target native` 与 `moon test --target native`，缺少 C 编译器时优雅跳过；真实大矩阵基准由开发者显式触发后更新基线 JSON 与本报告。

## 验收状态

- [x] 4 个真实 SuiteSparse 矩阵覆盖 SPD、对称不定、非对称与高行/列方差场景，SHA256 固定。
- [x] SciPy 与 MoonBit 双基线脚本输出 JSON，并在容差内完成 SpMV / PCG 对拍。
- [x] SpMV、PCG、RCM、SELL SIMD 对比表与内存口径说明已产出。
- [x] 报告链接已加入 `README.md` 顶部。
- [x] Native 与 Wasm 的测量口径差异已记录，并给出 CI 补齐路径。
- [ ] Native 实测耗时对照（待 CI 补齐）。
