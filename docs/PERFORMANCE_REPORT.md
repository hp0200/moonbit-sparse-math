# SuiteSparse 真实矩阵性能实证报告

> Issue: [#76](https://github.com/hp0200/moonbit-sparse-math/issues/76) · 分支：`perf/real-matrix-benchmark`
> 本报告由 `tools/render_performance_report.py` 从 `test_data/scipy_baseline.json`、`test_data/moonbit_baseline.json`（Wasm release）与 `test_data/native_baseline.json`（Native release）自动合并生成。

## 结论摘要

- 真实矩阵：**4 个 SuiteSparse 矩阵**，覆盖 对称正定（SPD）（`thermomech_dM`）、对称不定（`turon_m`）、非对称（`twotone`）、高行/列方差矩形（`image_interp`），规模 120,750–240,000 行、711,683–1,690,876 展开非零元。
- 数值一致性：**全部通过**。SpMV 的和、范数与采样值在 `1e-09` 相对容差内一致；`thermomech_dM` 的 Jacobi-PCG 终残差为 `8.094e-09`（MoonBit `8.094e-09`，解范数相对差约 `1.331e-14`）；SELL SIMD 与 CSR SpMV 对拍通过。
- 性能：MoonBit Wasm 相对同机原生 SciPy，SpMV 耗时约 **4.4x–5.9x**，PCG 约 **2.8x**，RCM 约 **2.2x–3.7x**。 MoonBit Native 相对同机原生 SciPy：SpMV 耗时约 **2.5x–2.9x**，PCG 约 **1.1x**，RCM 约 **2.0x–2.4x**。
- SIMD：Wasm release 上 `spmv_sell_simd` 耗时为 CSR 标量的 **0.79x–0.85x**；Native release 上为 **0.66x–0.74x**，真实矩阵上观察到 SELL SIMD 收益。

## 实测环境

- SciPy 基线：SciPy 1.18.1 / NumPy 2.5.4 / Python 3.12.0
- 平台：`Windows-11-10.0.26200-SP0`，CPU 逻辑核数：`24`
- SciPy 基线生成时间（UTC）：`2026-12-17T13:27:49+00:00`
- MoonBit Wasm 基线目标：`wasm`（release 构建），计时器：`env.now (ms)`，生成时间（UTC）：`2026-12-17T15:33:02+00:00`
- MoonBit Native 基线目标：`native`（release 构建），编译工具链：`Zig 0.17.1 bundled Clang 22.1.8 / LLD (x86_64-windows-gnu, MSVC-compatible wrapper)`，计时器：`env.now (ms)`，生成时间（UTC）：`2026-12-17T15:32:06+00:00`
- SciPy、MoonBit Wasm 与 MoonBit Native 使用同一确定性向量 `x[i] = (i % 5) - 2` 与相同真实矩阵；基线均排除矩阵文件读取/解析时间，只测计算内核。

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
| `thermomech_dM` | 1,423,116 | 5.771 | 1.300 | 4.44x |
| `turon_m` | 1,690,876 | 6.414 | 1.305 | 4.91x |
| `twotone` | 1,224,224 | 4.475 | 0.762 | 5.87x |
| `image_interp` | 711,683 | 3.029 | 0.673 | 4.50x |

耗时比大于 `1x` 表示 MoonBit 比同机原生 SciPy 更慢。SpMV 是典型的访存带宽受限内核，SciPy/NumPy 使用编译型 C 循环与连续内存访问；MoonBit Wasm 当前测量使用 `wasm` 目标（release 构建），计时方式：`env.now (ms)`。

## PCG 收敛与性能对比

PCG 只对对称正定（SPD）矩阵适用。对称不定、非对称与矩形矩阵在两份基线中均标记为 `not_applicable`，避免把数学上无效的 CG 迭代当作性能数据。两侧均使用 Jacobi 对角预条件、相对残差目标 `1e-8`、最大迭代 `3000`。

| 矩阵 | SciPy 迭代 | SciPy 耗时 (ms) | MoonBit Wasm 耗时 (ms) | 耗时比 | SciPy 终残差 | MoonBit 终残差 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `thermomech_dM` | 17 | 65.56 | 185.00 | 2.82x | 8.094e-09 | 8.094e-09 |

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
| `thermomech_dM` | 204276 | 427 | 253 | +99.8% | +99.9% | 38.76 | 142.00 | 3.66x |
| `turon_m` | 185352 | 4353 | 4353 | +97.7% | +97.7% | 32.55 | 72.00 | 2.21x |
| `twotone` | 21749 | 90714 | 48924 | -317.1% | -124.9% | 29.07 | 93.00 | 3.20x |
| `image_interp` | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 |

说明：RCM 面向对称稀疏结构。`twotone` 的带宽从原始值上升，原因是其结构为有向/非对称图，两侧实现会先做结构对称化；这属于正常现象，不应解读为 RCM 实现错误。`image_interp` 不适用 RCM（例如矩形矩阵）。SciPy 与 MoonBit 的 RCM 在平局打破与实现细节上不同，后带宽不要求逐位相等。

## SELL SIMD vs CSR 标量 SpMV

| 矩阵 | 行 nnz min/mean/max | 行 nnz CV | CSR (ms) | SELL SIMD (ms) | SELL / CSR | padding 比率 | 最大绝对差 | 对拍 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| `thermomech_dM` | 4/6.97/10 | 0.10 | 5.771 | 4.886 | 0.85x | 0.0000% | 2.711e-20 | 通过 |
| `turon_m` | 1/8.90/11 | 0.31 | 6.414 | 5.172 | 0.81x | 0.0002% | 7.105e-15 | 通过 |
| `twotone` | 1/10.14/185 | 1.48 | 4.475 | 3.550 | 0.79x | 0.0025% | 7.276e-12 | 通过 |
| `image_interp` | 0/2.97/5 | 0.69 | 3.029 | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 |

**SIMD 收益与衰减原因**：

- 可运行的矩阵（`thermomech_dM`、`turon_m`、`twotone`）上，`spmv_sell_simd` 均快于 CSR 标量 `spmv`（耗时比 0.79x–0.85x）；跳过的矩阵：`image_interp`（不适用，原因：SellMatrix stores only row count in the current API; rectangular SELL SpMV is not exposed）。
- SpMV 是低算术强度、访存受限的内核；本组矩阵平均每行 6.97–10.14 个非零元，padding 比率仅 0.0000%–0.0025%。release 构建下 2-lane `f64x2` 的连续 slice-major 读取降低了循环与索引开销，因此快于 CSR 标量；剩余成本主要来自块控制流、行重排/逆置换以及 `sorted_y` 与 `y` 两次输出写回。
- 各矩阵均实现净收益，但幅度不同：Wasm release 上收益最小的是 `thermomech_dM`（SELL / CSR = 0.85x，行 nnz CV 0.10、平均 6.97 nnz/行），原因是每行较短、块内可并行迭代轮次少，固定块切换与两次写回占比更高；行方差最高的 `twotone`（CV 1.48、最长行 185）在 Wasm release 上仍有 20.7% 加速，但其 padding 为 0.0025%，高行方差会放大块内不均衡与离散访存开销。
- Native release 上全部适用矩阵同样获益，收益最小的是 `twotone`（SELL / CSR = 0.74x，行 nnz CV 1.48、最长行 185、padding 0.0025%）。其 padding 本身极低，收益衰减主要来自高行方差导致的块长不均衡与尾部向量利用率下降，而不是填充零元；`image_interp` 因当前 SELL API 仅支持方阵而标为不适用。
- 后续优化方向：继续尝试 CSR 原生向量化（免行重排）、复用输出缓冲区、减少临时写回，以及对高行方差矩阵做负载均衡；当前 SELL-C-2 在 release 真实矩阵上已有正收益，但高行方差矩阵的边际收益仍需重点跟踪。

## 内存占用对比

| 矩阵 | CSR 理论存储 | SciPy SpMV 峰值 | MoonBit SpMV 工作集估算 | SciPy PCG 峰值 | MoonBit PCG 估算 | SciPy RCM 峰值 | MoonBit RCM 估算 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `thermomech_dM` | 17.07 MiB | 1.56 MiB | 20.18 MiB | 9.36 MiB | 26.42 MiB | 50.42 MiB | 30.26 MiB |
| `turon_m` | 20.08 MiB | 1.45 MiB | 22.97 MiB | 不适用 | 不适用 | 59.50 MiB | 35.15 MiB |
| `twotone` | 14.47 MiB | 943.7 KiB | 16.31 MiB | 不适用 | 不适用 | 42.95 MiB | 25.19 MiB |
| `image_interp` | 9.06 MiB | 1.83 MiB | 11.81 MiB | 不适用 | 不适用 | 不适用 | 不适用 |

口径说明：SciPy 的 `memory_peak_bytes` 是 `tracemalloc` 在单次操作期间观测到的 Python/NumPy 可见峰值分配（矩阵已加载，不含矩阵本身常驻内存）；MoonBit 的 `memory_estimate_bytes` 是 CSR 常驻存储加活跃向量的解析估算（非进程峰值）。二者不是同一口径，不能直接用比值判断运行时总内存高低；CSR 理论存储列给出了两者共同的数据结构基线。

## Native 与 Wasm 实测对照

Native 后端使用宿主 CPU 与 C 工具链直接编译为原生代码，Wasm 后端运行在 Wasm 运行时中；两者共享同一套 MoonBit 源码、真实矩阵、确定性输入向量 `x[i] = (i % 5) - 2` 与 `@env.now (ms)` 批平均计时口径（目标 50,000,000 次操作、排除矩阵读取）。下表所有数字均来自本机实际运行，不是 CI 待补占位。

- **Native 编译与运行**：`Zig 0.17.1 bundled Clang 22.1.8 / LLD (x86_64-windows-gnu, MSVC-compatible wrapper)`；运行命令 `moon run harness/real_bench_runner --target native --release -- --output=test_data/native_baseline.json`（release 构建）。
- **Wasm 对照**：`moon run harness/real_bench_runner --target wasm --release -- --output=test_data/moonbit_baseline.json`（release 构建）。
- **本地验证状态**：`moon check --target native`、`moon test --target native`（166/166）与上述真实矩阵 Native 基准均已在本机实际执行；CI 的 Linux `native` job 继续用于回归覆盖。

### SpMV：SciPy / Wasm / Native

| 矩阵 | 展开 NNZ | SciPy (ms) | Wasm release (ms) | Native release (ms) | Wasm / SciPy | Native / SciPy | Native / Wasm |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `thermomech_dM` | 1,423,116 | 1.300 | 5.771 | 3.543 | 4.44x | 2.73x | 0.61x |
| `turon_m` | 1,690,876 | 1.305 | 6.414 | 3.276 | 4.91x | 2.51x | 0.51x |
| `twotone` | 1,224,224 | 0.762 | 4.475 | 2.025 | 5.87x | 2.66x | 0.45x |
| `image_interp` | 711,683 | 0.673 | 3.029 | 1.943 | 4.50x | 2.89x | 0.64x |

### PCG 与 RCM：SciPy / Wasm / Native

| 矩阵 | SciPy PCG (ms) | Wasm PCG (ms) | Native PCG (ms) | Native / SciPy | SciPy RCM (ms) | Wasm RCM (ms) | Native RCM (ms) | Native / SciPy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `thermomech_dM` | 65.56 | 185.00 | 75.00 | 1.14x | 38.76 | 142.00 | 91.00 | 2.35x |
| `turon_m` | 不适用 | 不适用 | 不适用 | 不适用 | 32.55 | 72.00 | 64.00 | 1.97x |
| `twotone` | 不适用 | 不适用 | 不适用 | 不适用 | 29.07 | 93.00 | 71.00 | 2.44x |
| `image_interp` | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 |

### SELL SIMD：Wasm release vs Native release

| 矩阵 | CSR Wasm (ms) | SELL Wasm (ms) | SELL / CSR Wasm | CSR Native (ms) | SELL Native (ms) | SELL / CSR Native |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `thermomech_dM` | 5.771 | 4.886 | 0.85x | 3.543 | 2.343 | 0.66x |
| `turon_m` | 6.414 | 5.172 | 0.81x | 3.276 | 2.207 | 0.67x |
| `twotone` | 4.475 | 3.550 | 0.79x | 2.025 | 1.500 | 0.74x |
| `image_interp` | 3.029 | 不适用 | 不适用 | 1.943 | 不适用 | 不适用 |

- **与 SciPy 的正面差距**：同机同矩阵同输入下，Native 后端 SpMV 为同机 SciPy 的 2.51x–2.89x（Wasm 为 4.44x–5.87x），PCG 为 1.14x，RCM 为 1.97x–2.44x。
- **Native 相对 Wasm 的加速**：同口径下 Native SpMV 耗时约为 Wasm 的 0.45x–0.64x（即约 1.56x–2.21x 倍速）。
- **SELL SIMD 收益**：Wasm release 上 SELL / CSR 为 0.79x–0.85x，Native release 上为 0.66x–0.74x；两种构建均观察到 SIMD 收益，但收益大小受每行 nnz 方差、平均行长与后端代码生成影响。
- **优势边界**：Native 消除了 Wasm 运行时与线性内存层开销，但仍为纯 MoonBit 单线程算法，没有 SuiteSparse/BLAS 的多线程、手工 SIMD 与厂商数学库调优；因此不能把它宣传为原生 CPU 大规模 HPC 场景全面优于 C/Fortran。

## 优势边界与工程结论

### Wasm 端侧的优势

- **零网络开销与数据本地性**：矩阵数据与计算都留在浏览器或端侧运行时内，避免上传到 Python/SciPy 服务再回传结果的网络往返；适合离线、隐私敏感和低延迟交互场景。
- **可嵌入性**：纯 MoonBit 产物可直接部署到 Wasm 端侧，不依赖 Python 解释器、NumPy 或 SuiteSparse 动态库；对 120,750–240,000 行、711,683–1,690,876 非零元的单次 SpMV，本次实测耗时约 3–6 ms，交互式端侧分析仍可使用。
- **工程一致性**：同一套 MoonBit 代码可跨 Wasm/JS/Native 目标复用，便于把稀疏算子嵌入现有 Web/端侧应用。
- **Native 宿主加速**：同一算法在 Native 后端直接编译为宿主 CPU 代码，实测 SpMV 比 Wasm release 快约 1.6x–2.2x，适合桌面工具、服务端离线预处理与 Python/NumPy FFI 嵌入。

### 必须如实说明的边界

- **原始算力差距**：在本次真实矩阵上，MoonBit Wasm 相对同机原生 SciPy：SpMV 约 4.4x–5.9x，Jacobi-PCG 约 2.8x，RCM 约 2.2x–3.7x；MoonBit Native 相对同机原生 SciPy：SpMV 约 2.5x–2.9x，Jacobi-PCG 约 1.1x，RCM 约 2.0x–2.4x。SciPy/SuiteSparse 长期针对 C/Fortran 内核、内存访问和编译器向量化调优；纯 MoonBit 单线程实现（Wasm 或 Native）都不应被宣传为在原生 CPU 大规模 HPC 场景全面优于 C/Fortran。
- **本次测量口径**：Wasm 数据在 `wasm` 目标（release 构建）测得。Native 数据在 `native` 目标（release 构建）测得。三者均使用同一真实矩阵、同一确定性输入与 `env.now (ms)` 批平均口径，并排除矩阵读取。即便启用 Native 后端，在缺少多线程、手工 SIMD 和厂商数学库的情况下，也不应预期其超过 SuiteSparse/BLAS/Fortran。
- **场景建议**：端侧/浏览器/离线单次或少量迭代优先 MoonBit Wasm；需要宿主 CPU 性能但希望保持纯 MoonBit 部署时可选 Native；对峰值性能要求最高的大规模原生 CPU 重复迭代、分解与求解仍建议使用 SuiteSparse/SciPy，或通过原生扩展调用 C/Fortran 内核。

### 局限与后续方向

- 基线只测计算内核，不包含 Matrix Market 文本解析、矩阵下载和 JSON 序列化；端到端 Web 场景还需要把加载与内存峰值纳入单独测量。
- MoonBit `pcg_solve` 目前不暴露迭代回调，无法与 SciPy 的逐步收敛轨迹逐一比较；本报告用 `1e-06` 终残差容差和解向量指纹完成对拍。若后续公开带回调的 PCG，应补齐轨迹对拍。
- 非对称矩阵上的 RCM 带宽可能上升（本次为 `twotone`）；RCM 数学上面向结构对称图，非对称场景应改用 `A + Aᵀ` 的图结构或专门的带宽/填充减少策略。
- SELL-C-2 SIMD：本组可运行矩阵上 `spmv_sell_simd` 在 Wasm release 上耗时为 CSR 标量的 0.79x–0.85x（约 15%–21% 加速）；Native release 上为 0.66x–0.74x，观察到收益。

## 复现方式与 CI 策略

```bash
python tools/fetch_real_matrices.py
python tools/bench_vs_scipy.py
moon run harness/real_bench_runner --target wasm --release -- --output=test_data/moonbit_baseline.json
moon run harness/real_bench_runner --target native --release -- --output=test_data/native_baseline.json
python tools/render_performance_report.py
```

- `test_data/real/` 已加入 `.gitignore`，真实矩阵不入仓；清单固定在 `test_data/manifest_real.json`，下载脚本校验归档与 `.mtx` 的 SHA256。
- 默认 `moon test` 不会下载大矩阵：缺少 `test_data/real/*.mtx` 时集成测试打印 skip 并通过；仓库内 `test_data/bcsstk01.mtx` 的小矩阵冒烟测试始终运行。
- Native 复现需要本机具备可用的 C 编译器（`clang` / `gcc` / `cl`）；本次报告中的 Native 数据来自 Windows 11 本地实测，MoonBit 通过 `MOON_CC` 使用 Zig 0.17.1 内置 Clang 22.1.8 / LLD 的 MSVC 兼容 wrapper 编译，`moon check --target native`、`moon test --target native`（166/166）与真实矩阵基准均已通过。
- CI 除轻量校验（Python 脚本语法、清单结构、报告与基线一致性检查）外，还包含 `native` job：在具备 `clang` / `gcc` 的 Linux runner 上运行 `moon check --target native` 与 `moon test --target native`；真实大矩阵基准由开发者显式触发后更新基线 JSON 与本报告。

## 验收状态

- [x] 4 个真实 SuiteSparse 矩阵覆盖 SPD、对称不定、非对称与高行/列方差场景，SHA256 固定。
- [x] SciPy 与 MoonBit 双基线脚本输出 JSON，并在容差内完成 SpMV / PCG 对拍。
- [x] SpMV、PCG、RCM、SELL SIMD 对比表与内存口径说明已产出。
- [x] 报告链接已加入 `README.md` 顶部。
- [x] Native 与 Wasm 的测量口径差异已记录，并给出可复现命令。
- [x] Native 实测耗时对照（本机 Native release 与同机 SciPy / Wasm release 对照）。
