# 架构重构与性能优化 A0：Profiling 与优化前基线固化

> 本报告由 `tools/render_arch_a0_report.py` 从 `test_data/arch_a0_manifest.json`、`test_data/arch_a0_native_baseline.json`、`test_data/arch_a0_scipy_baseline.json`、可选的 `test_data/arch_a0_wasm_baseline.json` 与 `test_data/arch_a0_environment.json` 自动生成；`python tools/render_arch_a0_report.py --check` 可校验一致性。本报告只包含真实执行得到的数值，任何跳过项均保留 `skipped_size_guard` / `not_available` / `not_applicable` 状态及原因，不虚构测量。

## 1. 固定环境、工具链与矩阵口径

### 1.1 本机与工具链

| 项目 | 值 |
| --- | --- |
| 分支 / HEAD | `perf/arch-a0-profiling-baseline` @ `a4d53ad433e62c6afe7ef6c6fa6c38014450f9a2` |
| OS | Windows-11-10.0.26200-SP0 |
| CPU | Intel64 Family 6 Model 183 Stepping 1, GenuineIntel（逻辑线程 `24`） |
| 物理内存 | 15.64 GiB |
| 线程相关环境变量 | {"NUMBER_OF_PROCESSORS": "24", "PROCESSOR_IDENTIFIER": "Intel64 Family 6 Model 183 Stepping 1, GenuineIntel"} |
| MoonBit 版本 | `moon 0.1.20261218 (6ec65ea 2026-12-18) ~\.moon\bin\moon.exe moonc v1.0.0-rc3+59b6157b9 (2026-12-22) ~\.moon\bin\moonc.exe moonrun 0.1.20261218 (6ec65ea 2026-12-18) ~\.moon\bin\moonrun.exe` |
| Native 编译器 | `Zig 0.17.1 bundled Clang 22.1.8 / LLD (x86_64-windows-gnu, MSVC-compatible wrapper)` |
| Python / NumPy / SciPy | `3.12.0` / `2.5.4` / `1.18.1` |
| SuiteSparse 外部库 | {"status": "not_installed", "detail": "sksparse/scikit-sparse not importable; SciPy uses bundled SuperLU; no SuiteSparse CHOLMOD/UMFPACK bindings"} |
| 采集时间 (UTC) | `2027-01-02T04:37:05+00:00` |

### 1.2 固定真实 SuiteSparse 矩阵与合成补充

真实矩阵全部来自 SuiteSparse Matrix Collection，归档与 `.mtx` 缓存于 `test_data/real/`（不提交），清单与校验信息固定在 `test_data/arch_a0_manifest.json`。合成矩阵由 `tools/arch_a0_bench.py` 按确定性公式生成，仅作为极端/块结构补充并在下表标注 `synthetic`。

| 矩阵 | 来源 | 类别 | 标签 | 规模 (rows × cols) | 展开 NNZ | 对称 | SPD | 本地文件 |
| --- | --- | --- | --- | ---: | ---: | :---: | :---: | --- |
| `thermomech_dM` | Botonakis/thermomech_dM | spd | spd, thermal, mechanics, medium | 204,316 × 204,316 | 1,423,116 | 是 | 是 | `test_data/real/thermomech_dM.mtx` |
| `turon_m` | GHS_indef/turon_m | symmetric_indefinite | symmetric_indefinite, structural, medium | 189,924 × 189,924 | 1,690,876 | 是 | 否 | `test_data/real/turon_m.mtx` |
| `twotone` | ATandT/twotone | nonsymmetric | nonsymmetric, circuit, graph, medium | 120,750 × 120,750 | 1,224,224 | 否 | 否 | `test_data/real/twotone.mtx` |
| `image_interp` | Yoshiyasu/image_interp | rectangular | rectangular, computer_vision, medium | 240,000 × 120,000 | 711,683 | 否 | 否 | `test_data/real/image_interp.mtx` |
| `bcsstk03` | HB/bcsstk03 | spd | spd, structural, small | 112 × 112 | 640 | 是 | 是 | `test_data/real/bcsstk03.mtx` |
| `laser` | GHS_indef/laser | symmetric_indefinite | symmetric_indefinite, materials, small | 3,002 × 3,002 | 9,000 | 是 | 否 | `test_data/real/laser.mtx` |
| `gre_1107` | HB/gre_1107 | nonsymmetric | nonsymmetric, graph, small | 1,107 × 1,107 | 5,664 | 否 | 否 | `test_data/real/gre_1107.mtx` |
| `well1033` | HB/well1033 | rectangular | rectangular, least_squares, ill_conditioned, small | 1,033 × 320 | 4,732 | 否 | 否 | `test_data/real/well1033.mtx` |
| `cfd2` | Rothberg/cfd2 | spd | spd, cfd, medium | 123,440 × 123,440 | 3,087,898 | 是 | 是 | `test_data/real/cfd2.mtx` |
| `G3_circuit` | AMD/G3_circuit | spd | spd, circuit, graph, large | 1,585,478 × 1,585,478 | 7,660,826 | 是 | 是 | `test_data/real/G3_circuit.mtx` |
| `ASIC_100k` | Sandia/ASIC_100k | nonsymmetric | nonsymmetric, circuit, medium | 99,340 × 99,340 | 954,163 | 否 | 否 | `test_data/real/ASIC_100k.mtx` |
| `adder_dcop_03` | Sandia/adder_dcop_03 | nonsymmetric | nonsymmetric, circuit, small | 1,813 × 1,813 | 11,148 | 否 | 否 | `test_data/real/adder_dcop_03.mtx` |
| `fv1` | Norris/fv1 | spd | spd, 2d3d, small | 9,604 × 9,604 | 85,264 | 是 | 是 | `test_data/real/fv1.mtx` |
| `ct20stif` | Boeing/ct20stif | spd | spd, structural, block_structure, medium | 52,329 × 52,329 | 2,698,463 | 是 | 是 | `test_data/real/ct20stif.mtx` |
| `bcsstk19` | HB/bcsstk19 | spd | spd, structural, small | 817 × 817 | 6,853 | 是 | 是 | `test_data/real/bcsstk19.mtx` |
| `synth_spd_tridiag_scaled` | A0_synthetic/synth_spd_tridiag_scaled | spd | synthetic, spd, ill_conditioned, extreme | 2,048 × 2,048 | 6,142 | 是 | 是 | `test_data/real/synth_spd_tridiag_scaled.mtx` |
| `synth_block4_spd` | A0_synthetic/synth_block4_spd | spd | synthetic, spd, block_structure | 1,024 × 1,024 | 4,096 | 是 | 是 | `test_data/real/synth_block4_spd.mtx` |

**类别/标签覆盖**：`2d3d`（1: fv1）；`block_structure`（2: ct20stif, synth_block4_spd）；`cfd`（1: cfd2）；`circuit`（4: twotone, G3_circuit, ASIC_100k, adder_dcop_03）；`computer_vision`（1: image_interp）；`extreme`（1: synth_spd_tridiag_scaled）；`graph`（3: twotone, gre_1107, G3_circuit）；`ill_conditioned`（2: well1033, synth_spd_tridiag_scaled）；`large`（1: G3_circuit）；`least_squares`（1: well1033）；`materials`（1: laser）；`mechanics`（1: thermomech_dM）；`medium`（7: thermomech_dM, turon_m, twotone, image_interp, cfd2, ASIC_100k, ct20stif）；`nonsymmetric`（4: twotone, gre_1107, ASIC_100k, adder_dcop_03）；`rectangular`（2: image_interp, well1033）；`small`（7: bcsstk03, laser, gre_1107, well1033, adder_dcop_03, fv1, bcsstk19）；`spd`（9: thermomech_dM, bcsstk03, cfd2, G3_circuit, fv1, ct20stif, bcsstk19, synth_spd_tridiag_scaled, synth_block4_spd）；`structural`（4: turon_m, bcsstk03, ct20stif, bcsstk19）；`symmetric_indefinite`（2: turon_m, laser）；`synthetic`（2: synth_spd_tridiag_scaled, synth_block4_spd）；`thermal`（1: thermomech_dM）

### 1.3 复现命令与脚本链

```bash
python tools/fetch_real_matrices.py --manifest test_data/arch_a0_manifest.json
python tools/arch_a0_bench.py --fetch --wasm
python tools/render_arch_a0_report.py --check
python tools/render_performance_report.py --check
```

- `tools/arch_a0_bench.py`：逐矩阵以独立 Native release 进程调用 `harness/arch_a0_runner`（`moon run harness/arch_a0_runner --target native --release -- --manifest=test_data/real/_a0_runtime_manifest.json --only=<id>`），随后逐矩阵调用 `tools/arch_a0_scipy.py`；两侧结果合并到 `test_data/arch_a0_native_baseline.json` 与 `test_data/arch_a0_scipy_baseline.json`，并自动生成 `docs/ARCH_A0_BASELINE.md`。
- `tools/bench_vs_scipy.py` 的加载/计时/峰值内存/指纹辅助函数被 `tools/arch_a0_scipy.py` 复用；`harness/real_bench.mbt` 的矩阵清单解析、向量生成、指纹、带宽、相对残差等辅助函数被 `harness/a0_*.mbt` 复用。
- Native 计数与峰值内存通过 `harness/arch_a0_runner/native_stub.c` 的 malloc/free hook 与 Windows `GetProcessMemoryInfo` 实测；Wasm target 不链接 native-stub，分配/进程内存字段以 `null` + `allocator_available=false` 表示。
- 现有 `docs/PERFORMANCE_REPORT.md` 与 `python tools/render_performance_report.py --check` 保持不变并通过；A0 报告与旧基线报告并行存在。

### 1.4 计时/内存/分配口径（重要）

- 固定输入向量：`x[i] = (i % 5) - 2`（与既有 `real_bench`/`bench_vs_scipy` 一致）。
- MoonBit 计时：`moonbitlang/core/bench` 单调时钟（微秒分辨率）；每个微基准先 warmup/校准 batch，再取 5 个样本（部分重操作取 3 个样本），记录 median/min/max/mean/CV%/samples；`samples_ms` 原样保存在基线 JSON。
- SpMV 有效带宽：`(矩阵存储字节 + (rows + cols) * 8) / median_ms / 1e9`；矩阵存储字节按格式字段长度计算（CSR: `12*nnz + 4*(rows+1)`；SELL 按 padded nnz + 元数据；BSR 按块值+索引+row_ptr；LIL/DIA 按存储数组长度，不含对象头），详见 JSON 中 `storage_bytes` 与 `effective_bytes`。
- 峰值内存与分配次数：Native 每 case 通过 malloc/free hook 记录 `alloc_calls`、`alloc_bytes`、`heap_peak_delta_bytes`（case 内峰值活跃堆增量）、`heap_end_delta_bytes`，并通过 `GetProcessMemoryInfo` 记录进程级 `process_peak_working_set_bytes` / `process_peak_pagefile_bytes`（每进程只跑一个矩阵，故该峰值可按矩阵归因）；硬件/OS 其他进程噪声不属于测量模型，所有数字为同机实测。
- GC/堆分配：MoonBit rc3 Native 运行时使用引用计数 + 循环回收；C stub 统计的是运行时实际 `malloc/free` 堆分配次数与字节数（等价于本报告所说的 GC/堆分配计数）。运行时内部循环回收触发次数未在 rc3 中暴露，因此不虚构 GC 次数；`allocator_available=false` 的 Wasm 项标记为 null。
- 求解器拆解：`measured_wall_ms`、`measured_preconditioner_apply_ms`（包装预条件器的真实时钟累计）、分配计数和独立微基准均为实测；`source_derived_spmv_calls` 与 vector 操作数由当前库源码循环计数推导（公式写在 JSON 字段 `source_spmv_formula`/`source_vector_formula`），再乘以独立实测的 SpMV/向量核 median，得到分量归因；`attributed_other_control_ms = wall - spmv - vector - precond - conversion` 用于吸收未归因控制开销与计时噪声。所有推导字段均带 `source_derived`/`attributed` 命名，不冒充独立实测。
- 求解器直接使用 CSR 输入，因此 solver 内格式转换时间为 0；独立格式转换开销在 `spmv` 转换字段中实测。
- 规模保护 `skipped_size_guard` 阈值在各 JSON `reason` 中逐项写明（如 DIA 估算 cells > 20,000,000、LIL rows>300k/nnz>4M、LDLT dense rows>1500（n=2048 实测 factor 95.8s，O(n^3) 稠密工作区）、实 Schur dense rows>300、最小度/AMD/COLAMD rows>4000、排序 fill_in_analysis 符号 Cholesky rows>50000 或 nnz>2M（turon_m n=189924 在 RCM 置换下符号填充耗尽内存；thermomech_dM n=204316 实测 983 MiB 堆峰值 / 35.9M factor nnz）、GMRES/FGMRES rows>250k、SpGEMM 预估乘加 >150M 或 touched-bitmap 清理扫描 rows*ceil(cols/64) > 1.5e9（生产 matmul 每行扫描全部 bitmap words，G3_circuit 将需 ~3.9e13 次）），不是跳过模块，而是避免 A0 环境 OOM/超时的实际执行边界；每个模块都在其它真实矩阵上完整实测。

## 2. SpMV 多格式与 SIMD profiling（Native release 实测）

| 矩阵 | CSR 标量 ms / GB/s | CSR SIMD ms | SELL σ2 标量 / SIMD ms | SELL σ4 / σ8 标量 ms | BSR b2 / b4 参考 ms | LIL ms | DIA ms | 格式一致性（最大 rel L2） |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `thermomech_dM` | 2.992 / 7.1 | 2.764 | 2.919 / 2.583 | 2.950 / 3.055 | 9.442 / 18.88 | 11.76 | skipped_size_guard（DIA bandwidth span=408553 x min_dim=204316 estimates 83473914748 cells > 20000000 guard; bandwidth=204276, offsets=[-...） | 1.110e-16 |
| `turon_m` | 3.490 / 6.9 | 2.612 | 2.653 / 2.594 | 2.733 / 3.283 | 13.07 / 17.76 | 12.26 | skipped_size_guard（DIA bandwidth span=370705 x min_dim=189924 estimates 70405776420 cells > 20000000 guard; bandwidth=185352, offsets=[-...） | 6.886e-17 |
| `twotone` | 2.358 / 7.3 | 2.038 | 2.201 / 2.152 | 2.121 / 2.097 | 11.10 / 16.95 | 7.907 | skipped_size_guard（DIA bandwidth span=43325 x min_dim=120750 estimates 5231493750 cells > 20000000 guard; bandwidth=21749, offsets=[-217...） | 9.061e-17 |
| `image_interp` | 1.753 / 7.1 | 1.658 | 1.991 / 1.872 | 2.070 / 2.178 | 4.853 / 5.481 | 10.59 | skipped_size_guard（DIA bandwidth span=120401 x min_dim=120000 estimates 14448120000 cells > 20000000 guard; bandwidth=120000, offsets=[-...） | 0 |
| `bcsstk03` | 0.0012 / 8.5 | 0.0009 | 0.0009 / 0.0009 | 0.0009 / 0.0009 | 0.0021 / 0.0015 | 0.0024 | 0.0038 | 1.830e-16 |
| `laser` | 0.017 / 9.8 | 0.015 | 0.015 / 0.014 | 0.015 / 0.015 | 0.024 / 0.031 | 0.040 | 0.041 | 5.347e-17 |
| `gre_1107` | 0.011 / 8.5 | 0.0081 | 0.0077 / 0.0072 | 0.0077 / 0.0079 | 0.025 / 0.040 | 0.023 | 1.211 | 9.772e-17 |
| `well1033` | 0.0094 / 7.6 | 0.0070 | 0.0063 / 0.0061 | 0.0064 / 0.0065 | 0.019 / 0.029 | 0.018 | 1.208 | 7.753e-17 |
| `cfd2` | 5.462 / 7.2 | 4.684 | 4.418 / 3.767 | 3.767 / 3.987 | 121.13 / 134.51 | 121.55 | skipped_size_guard（DIA bandwidth span=9003 x min_dim=123440 estimates 1111330320 cells > 20000000 guard; bandwidth=4501, offsets=[-4501,...） | 1.955e-16 |
| `G3_circuit` | 106.38 / 1.2 | 110.35 | 114.56 / 111.78 | — / — | 538.36 / — | skipped_size_guard（LIL per-row nested arrays exceed A0 guard (rows<=300000 and nnz<=4000000); rows=1585478, nnz=7660826） | skipped_size_guard（DIA bandwidth span=1894257 x min_dim=1585478 estimates 3003302799846 cells > 20000000 guard; bandwidth=947128, offset...） | 9.746e-17 |
| `ASIC_100k` | 1.776 / 7.6 | 1.692 | 1.678 / 1.424 | 1.803 / 2.071 | 51.18 / 71.45 | 54.80 | skipped_size_guard（DIA bandwidth span=198213 x min_dim=99340 estimates 19690479420 cells > 20000000 guard; bandwidth=99106, offsets=[-99...） | 2.867e-17 |
| `adder_dcop_03` | 0.021 / 8.3 | 0.015 | 0.016 / 0.015 | 0.015 / 0.015 | 0.058 / 0.109 | 0.054 | 11.84 | 7.379e-17 |
| `fv1` | 0.177 / 6.9 | 0.134 | 0.114 / 0.096 | 0.104 / 0.099 | 0.354 / 0.355 | 0.323 | 0.261 | 8.693e-18 |
| `ct20stif` | 4.796 / 7 | 3.601 | 3.065 / 2.799 | 3.327 / 3.631 | 9.076 / 59.15 | 86.13 | skipped_size_guard（DIA bandwidth span=98647 x min_dim=52329 estimates 5162098863 cells > 20000000 guard; bandwidth=49323, offsets=[-4932...） | 1.097e-16 |
| `bcsstk19` | 0.011 / 8.6 | 0.0083 | 0.0076 / 0.0074 | 0.0078 / 0.0078 | 0.019 / 0.022 | 0.025 | 0.813 | 5.215e-17 |
| `synth_spd_tridiag_scaled` | 0.011 / 10 | 0.0098 | 0.010 / 0.0095 | 0.011 / 0.010 | 0.021 / 0.027 | 0.026 | 0.019 | 8.288e-17 |
| `synth_block4_spd` | 0.0075 / 9.3 | 0.0063 | 0.0061 / 0.0058 | 0.0060 / 0.0062 | 0.0068 / 0.0046 | 0.016 | 0.022 | 7.396e-18 |

**格式转换开销（Native release 实测）**

| 矩阵 | 格式 | 转换 time ms | padding ratio | 转换 alloc calls | 状态 |
| --- | --- | ---: | ---: | ---: | --- |
| `thermomech_dM` | `sell_scalar_sigma2` | 36.90 | 0.0% | 229,796 | ok |
| `thermomech_dM` | `sell_scalar_sigma4` | 37.37 | 0.0% | 229,794 | ok |
| `thermomech_dM` | `sell_scalar_sigma8` | 37.38 | 0.0% | 229,792 | ok |
| `thermomech_dM` | `bsr_ref_b2` | 80.95 | 100.0% | 1,628,532 | ok |
| `thermomech_dM` | `bsr_ref_b4` | 105.76 | 636.2% | 1,461,967 | ok |
| `thermomech_dM` | `lil` | 34.64 | 0.0% | 821,464 | ok |
| `thermomech_dM` | `dia` | 0.0000 | 0.0% | — | skipped_size_guard |
| `turon_m` | `sell_scalar_sigma2` | 32.18 | 0.0% | 201,665 | ok |
| `turon_m` | `sell_scalar_sigma4` | 33.55 | 0.0% | 201,663 | ok |
| `turon_m` | `sell_scalar_sigma8` | 34.61 | 0.0% | 201,661 | ok |
| `turon_m` | `bsr_ref_b2` | 138.83 | 162.5% | 2,510,843 | ok |
| `turon_m` | `bsr_ref_b4` | 123.63 | 493.1% | 1,419,267 | ok |
| `turon_m` | `lil` | 46.49 | 0.0% | 1,024,046 | ok |
| `turon_m` | `dia` | 0.0000 | 0.0% | — | skipped_size_guard |
| `twotone` | `sell_scalar_sigma2` | 31.81 | 0.0% | 145,465 | ok |
| `twotone` | `sell_scalar_sigma4` | 31.46 | 0.0% | 145,463 | ok |
| `twotone` | `sell_scalar_sigma8` | 30.28 | 0.0% | 145,461 | ok |
| `twotone` | `bsr_ref_b2` | 162.28 | 219.0% | 2,203,832 | ok |
| `twotone` | `bsr_ref_b4` | 156.63 | 678.7% | 1,347,926 | ok |
| `twotone` | `lil` | 28.09 | 0.0% | 572,764 | ok |
| `twotone` | `dia` | 0.0000 | 0.0% | — | skipped_size_guard |
| `image_interp` | `sell_scalar_sigma2` | 23.59 | 0.0% | 242,731 | ok |
| `image_interp` | `sell_scalar_sigma4` | 23.07 | 0.0% | 242,729 | ok |
| `image_interp` | `sell_scalar_sigma8` | 26.23 | 0.0% | 242,727 | ok |
| `image_interp` | `bsr_ref_b2` | 46.37 | 101.2% | 954,150 | ok |
| `image_interp` | `bsr_ref_b4` | 28.10 | 303.1% | 478,135 | ok |
| `image_interp` | `lil` | 37.19 | 0.0% | 945,006 | ok |
| `image_interp` | `dia` | 0.0000 | 0.0% | — | skipped_size_guard |
| `bcsstk03` | `sell_scalar_sigma2` | 0.030 | 0.0% | 184 | ok |
| `bcsstk03` | `sell_scalar_sigma4` | 0.016 | 0.0% | 182 | ok |
| `bcsstk03` | `sell_scalar_sigma8` | 0.018 | 0.0% | 180 | ok |
| `bcsstk03` | `bsr_ref_b2` | 0.059 | 100.0% | 778 | ok |
| `bcsstk03` | `bsr_ref_b4` | 0.016 | 105.0% | 241 | ok |
| `bcsstk03` | `lil` | 0.021 | 0.0% | 462 | ok |
| `bcsstk03` | `dia` | 0.076 | 86.2% | 857 | ok |
| `laser` | `sell_scalar_sigma2` | 0.367 | 0.0% | 3,528 | ok |
| `laser` | `sell_scalar_sigma4` | 0.338 | 0.0% | 3,526 | ok |
| `laser` | `sell_scalar_sigma8` | 0.389 | 0.1% | 3,524 | ok |
| `laser` | `bsr_ref_b2` | 0.422 | 55.6% | 10,039 | ok |
| `laser` | `bsr_ref_b4` | 0.290 | 212.0% | 5,046 | ok |
| `laser` | `lil` | 0.453 | 0.0% | 12,032 | ok |
| `laser` | `dia` | 0.957 | 44.6% | 10,917 | ok |
| `gre_1107` | `sell_scalar_sigma2` | 0.184 | 0.1% | 1,409 | ok |
| `gre_1107` | `sell_scalar_sigma4` | 0.178 | 0.1% | 1,407 | ok |
| `gre_1107` | `sell_scalar_sigma8` | 0.176 | 0.4% | 1,405 | ok |
| `gre_1107` | `bsr_ref_b2` | 0.501 | 172.3% | 8,991 | ok |
| `gre_1107` | `bsr_ref_b4` | 0.439 | 538.7% | 5,228 | ok |
| `gre_1107` | `lil` | 0.162 | 0.0% | 4,450 | ok |
| `gre_1107` | `dia` | 1.686 | 7313.9% | 8,276 | ok |
| `well1033` | `sell_scalar_sigma2` | 0.147 | 0.1% | 1,279 | ok |
| `well1033` | `sell_scalar_sigma4` | 0.132 | 0.3% | 1,277 | ok |
| `well1033` | `sell_scalar_sigma8` | 0.132 | 0.6% | 1,275 | ok |
| `well1033` | `bsr_ref_b2` | 0.321 | 140.3% | 6,758 | ok |
| `well1033` | `bsr_ref_b4` | 0.281 | 468.7% | 3,937 | ok |
| `well1033` | `lil` | 0.150 | 0.0% | 4,154 | ok |
| `well1033` | `dia` | 1.364 | 6622.1% | 8,507 | ok |
| `cfd2` | `sell_scalar_sigma2` | 45.87 | 0.0% | 138,180 | ok |
| `cfd2` | `sell_scalar_sigma4` | 40.13 | 0.0% | 138,178 | ok |
| `cfd2` | `sell_scalar_sigma8` | 40.74 | 0.0% | 138,176 | ok |
| `cfd2` | `bsr_ref_b2` | 1389.60 | 81.2% | 3,221,999 | ok |
| `cfd2` | `bsr_ref_b4` | 1328.74 | 225.8% | 1,445,315 | ok |
| `cfd2` | `lil` | 329.40 | 0.0% | 984,804 | ok |
| `cfd2` | `dia` | 0.0000 | 0.0% | — | skipped_size_guard |
| `G3_circuit` | `sell_scalar_sigma2` | 1800.54 | 0.0% | 1,660,968 | ok |
| `G3_circuit` | `bsr_ref_b2` | 4363.24 | 173.1% | 12,090,640 | ok |
| `G3_circuit` | `lil` | 0.0000 | 0.0% | — | skipped_size_guard |
| `G3_circuit` | `dia` | 0.0000 | 0.0% | — | skipped_size_guard |
| `ASIC_100k` | `sell_scalar_sigma2` | 23.97 | 1.1% | 120,162 | ok |
| `ASIC_100k` | `sell_scalar_sigma4` | 26.38 | 21.9% | 120,162 | ok |
| `ASIC_100k` | `sell_scalar_sigma8` | 28.45 | 63.4% | 120,160 | ok |
| `ASIC_100k` | `bsr_ref_b2` | 88081.26 | 133.8% | 1,246,124 | ok |
| `ASIC_100k` | `bsr_ref_b4` | 47471.38 | 452.4% | 737,369 | ok |
| `ASIC_100k` | `lil` | 113.71 | 0.0% | 443,718 | ok |
| `ASIC_100k` | `dia` | 0.0000 | 0.0% | — | skipped_size_guard |
| `adder_dcop_03` | `sell_scalar_sigma2` | 0.330 | 11.1% | 2,366 | ok |
| `adder_dcop_03` | `sell_scalar_sigma4` | 0.333 | 34.2% | 2,364 | ok |
| `adder_dcop_03` | `sell_scalar_sigma8` | 0.365 | 80.9% | 2,364 | ok |
| `adder_dcop_03` | `bsr_ref_b2` | 2.286 | 183.0% | 17,992 | ok |
| `adder_dcop_03` | `bsr_ref_b4` | 1.818 | 781.8% | 13,924 | ok |
| `adder_dcop_03` | `lil` | 0.295 | 0.0% | 7,396 | ok |
| `adder_dcop_03` | `dia` | 9.099 | 28485.7% | 20,473 | ok |
| `fv1` | `sell_scalar_sigma2` | 1.432 | 0.0% | 9,881 | ok |
| `fv1` | `sell_scalar_sigma4` | 1.440 | 0.0% | 9,879 | ok |
| `fv1` | `sell_scalar_sigma8` | 1.552 | 0.0% | 9,877 | ok |
| `fv1` | `bsr_ref_b2` | 4.840 | 98.6% | 98,843 | ok |
| `fv1` | `bsr_ref_b4` | 2.785 | 211.7% | 38,068 | ok |
| `fv1` | `lil` | 2.577 | 0.0% | 56,876 | ok |
| `fv1` | `dia` | 11.01 | 0.7% | 102,216 | ok |
| `ct20stif` | `sell_scalar_sigma2` | 32.67 | 0.0% | 65,346 | ok |
| `ct20stif` | `sell_scalar_sigma4` | 32.29 | 0.0% | 65,344 | ok |
| `ct20stif` | `sell_scalar_sigma8` | 32.82 | 0.0% | 65,342 | ok |
| `ct20stif` | `bsr_ref_b2` | 237.89 | 21.2% | 1,816,932 | ok |
| `ct20stif` | `bsr_ref_b4` | 703.99 | 73.1% | 662,673 | ok |
| `ct20stif` | `lil` | 238.04 | 0.0% | 529,056 | ok |
| `ct20stif` | `dia` | 0.0000 | 0.0% | — | skipped_size_guard |
| `bcsstk19` | `sell_scalar_sigma2` | 0.130 | 0.1% | 1,061 | ok |
| `bcsstk19` | `sell_scalar_sigma4` | 0.150 | 0.3% | 1,059 | ok |
| `bcsstk19` | `sell_scalar_sigma8` | 0.151 | 0.5% | 1,057 | ok |
| `bcsstk19` | `bsr_ref_b2` | 0.409 | 69.1% | 6,723 | ok |
| `bcsstk19` | `bsr_ref_b4` | 0.235 | 172.9% | 2,782 | ok |
| `bcsstk19` | `lil` | 0.188 | 0.0% | 4,276 | ok |
| `bcsstk19` | `dia` | 1.567 | 3636.8% | 9,644 | ok |
| `synth_spd_tridiag_scaled` | `sell_scalar_sigma2` | 0.160 | 0.0% | 2,161 | ok |
| `synth_spd_tridiag_scaled` | `sell_scalar_sigma4` | 0.187 | 0.0% | 2,159 | ok |
| `synth_spd_tridiag_scaled` | `sell_scalar_sigma8` | 0.175 | 0.0% | 2,157 | ok |
| `synth_spd_tridiag_scaled` | `bsr_ref_b2` | 0.321 | 99.9% | 8,225 | ok |
| `synth_spd_tridiag_scaled` | `bsr_ref_b4` | 0.214 | 299.6% | 4,126 | ok |
| `synth_spd_tridiag_scaled` | `lil` | 0.293 | 0.0% | 8,214 | ok |
| `synth_spd_tridiag_scaled` | `dia` | 0.587 | 0.0% | 7,196 | ok |
| `synth_block4_spd` | `sell_scalar_sigma2` | 0.086 | 0.0% | 1,099 | ok |
| `synth_block4_spd` | `sell_scalar_sigma4` | 0.096 | 0.0% | 1,097 | ok |
| `synth_block4_spd` | `sell_scalar_sigma8` | 0.085 | 0.0% | 1,095 | ok |
| `synth_block4_spd` | `bsr_ref_b2` | 0.136 | 0.0% | 3,104 | ok |
| `synth_block4_spd` | `bsr_ref_b4` | 0.060 | 0.0% | 1,051 | ok |
| `synth_block4_spd` | `lil` | 0.155 | 0.0% | 4,116 | ok |
| `synth_block4_spd` | `dia` | 0.448 | 74.7% | 5,066 | ok |

格式一致性：共 190 个带输出的格式 case，其中一致性不匹配 0 个；`max rel L2` 每矩阵最大值均已列在表内。`matches_csr` 判定为 `max_abs_diff <= 1e-9 * max(1, |csr_i|)` 且结果有限。

**SIMD 对比与负优化/波动定位（实测 pair）**

- 负优化案例（SIMD 中位耗时 > 标量中位耗时）：`turon_m` sell_sigma2_scalar_vs_simd 标量 3.379 ms vs SIMD 19.02 ms（5.63x，SIMD CV 6.70%）；`twotone` sell_sigma2_scalar_vs_simd 标量 12.55 ms vs SIMD 12.58 ms（1.00x，SIMD CV 6.49%）；`G3_circuit` csr_scalar_vs_simd 标量 106.38 ms vs SIMD 110.35 ms（1.04x，SIMD CV 2.16%）；`adder_dcop_03` sell_sigma2_scalar_vs_simd 标量 0.016 ms vs SIMD 0.016 ms（1.01x，SIMD CV 2.63%）。
- 波动最大（CV 最高）的 SIMD 实测样本：`image_interp` csr_scalar_vs_simd：SIMD 1.658 ms（CV 9.0%，scalar/SIMD=0.95x）；`ct20stif` csr_scalar_vs_simd：SIMD 3.601 ms（CV 8.3%，scalar/SIMD=0.75x）；`turon_m` sell_sigma2_scalar_vs_simd：SIMD 19.02 ms（CV 6.7%，scalar/SIMD=5.63x）；`twotone` sell_sigma2_scalar_vs_simd：SIMD 12.58 ms（CV 6.5%，scalar/SIMD=1.00x）；`laser` sell_sigma2_scalar_vs_simd：SIMD 0.015 ms（CV 6.4%，scalar/SIMD=0.93x）；`cfd2` sell_sigma2_scalar_vs_simd：SIMD 25.97 ms（CV 6.3%，scalar/SIMD=0.96x）；`cfd2` csr_scalar_vs_simd：SIMD 4.684 ms（CV 6.2%，scalar/SIMD=0.86x）；`ASIC_100k` sell_sigma2_scalar_vs_simd：SIMD 10.04 ms（CV 6.1%，scalar/SIMD=0.96x）；`ct20stif` sell_sigma2_scalar_vs_simd：SIMD 21.56 ms（CV 5.8%，scalar/SIMD=1.00x）；`G3_circuit` sell_sigma2_scalar_vs_simd：SIMD 109.08 ms（CV 4.1%，scalar/SIMD=0.90x）。

- 启动/分配开销（2×2 微型矩阵实测 median，单位 µs）：`csr_scalar`=0.691 µs；`csr_simd`=0.505 µs；`sell2_scalar`=0.967 µs；`sell2_simd`=0.994 µs；`bsr2_reference`=0.484 µs；`lil`=1 µs；`dia`=1.04 µs。SELL 对齐通过每个真实矩阵的 `padded_nnz`/`padding_ratio` 与转换开销记录。

## 3. SpGEMM：符号/数值/分配/格式转换拆解

生产 `@ops.matmul` 在源码中以 touched bitmap（定长 word 数组）+ 稠密 `acc` 融合完成符号标记、数值累加与输出压缩；没有哈希表或显式排序。下表 `total` 为生产 `matmul` 真实计时；`symbolic_probe` 为 harness 中镜像同一 touched-bitmap 遍历但只统计结构的实测（含独立位图分配），`preallocation` 为 `acc`+bitmap 数组分配实测；两者与生产 total 不直接相加，`numeric_excess_over_symbolic` 仅作为阶段量级说明。

| 矩阵 | 操作 | 状态 | 输入 nnz A/B | 输出 nnz | nnz 增长 | 输出 fill | total ms | symbolic ms | prealloc ms | 峰值堆增量 | 峰值进程 WS | alloc calls / bytes | 输出格式转换 |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `thermomech_dM` | `A * A` | ok | 1,423,116/1,423,116 | 3,937,076 | 2.77 | 9.431e-05 | 3587.09 | 2639.74 | 1.922 | 58.08 MiB | 186.47 MiB | 68 / 99.58 MiB | — |
| `turon_m` | `A * A` | ok | 1,690,876/1,690,876 | 7,688,032 | 4.55 | 2.131e-04 | 2730.53 | 2235.29 | 1.088 | 113.97 MiB | 185.80 MiB | 70 / 195.47 MiB | — |
| `twotone` | `A * A` | ok | 1,224,224/1,224,224 | 18,452,421 | 15.1 | 0.00127 | 1951.02 | 1147.51 | 1.127 | 449.44 MiB | 345.54 MiB | 73 / 769.94 MiB | — |
| `image_interp` | `A * A^T` | ok | 711,683/711,683 | 2,791,751 | 3.92 | 4.847e-05 | 3577.73 | 3201.10 | 1.488 | 58.36 MiB | 96.09 MiB | 68 / 99.86 MiB | — |
| `bcsstk03` | `A * A` | ok | 640/640 | 1,056 | 1.65 | 0.0842 | 0.011 | 0.0058 | 0.0006 | 29.6 KiB | 8.31 MiB | 35 / 50.2 KiB | — |
| `laser` | `A * A` | ok | 9,000/9,000 | 18,998 | 2.11 | 0.00211 | 0.337 | 0.133 | 0.011 | 488.0 KiB | 9.56 MiB | 48 / 824.2 KiB | — |
| `gre_1107` | `A * A` | ok | 5,664/5,664 | 17,480 | 3.09 | 0.0143 | 0.310 | 0.097 | 0.0010 | 465.0 KiB | 12.13 MiB | 47 / 793.2 KiB | — |
| `well1033` | `A * A^T` | ok | 4,732/4,732 | 182,679 | 38.6 | 0.171 | 2.178 | 0.672 | 0.0010 | 3.51 MiB | 11.85 MiB | 53 / 6.02 MiB | — |
| `cfd2` | `A * A` | ok | 3,087,898/3,087,898 | 13,401,754 | 4.34 | 8.795e-04 | 2317.22 | 1603.17 | 0.204 | 225.46 MiB | 350.87 MiB | 71 / 385.96 MiB | — |
| `G3_circuit` | `A * A` | skipped_size_guard（SpGEMM A0 guard: predicted multiply-add cost 37669362 (limit 150000000) or dense touched-bitmap cleanup scan rows*cei...） | 7,660,826/7,660,826 | — | — | — | — | — | — | — | — | — | — |
| `ASIC_100k` | `A * A` | skipped_size_guard（SpGEMM A0 guard: predicted multiply-add cost 17609126851 (limit 150000000) or dense touched-bitmap cleanup scan rows*...） | 954,163/954,163 | — | — | — | — | — | — | — | — | — | — |
| `adder_dcop_03` | `A * A` | ok | 11,148/11,148 | 1,790,596 | 161 | 0.545 | 14.96 | 2.905 | 0.0014 | 28.02 MiB | 34.16 MiB | 59 / 48.03 MiB | — |
| `fv1` | `A * A` | ok | 85,264/85,264 | 234,256 | 2.75 | 0.00254 | 3.540 | 1.712 | 0.019 | 3.61 MiB | 19.04 MiB | 56 / 6.20 MiB | — |
| `ct20stif` | `A * A` | skipped_size_guard（SpGEMM A0 guard: predicted multiply-add cost 154237335 (limit 150000000) or dense touched-bitmap cleanup scan rows*ce...） | 2,698,463/2,698,463 | — | — | — | — | — | — | — | — | — | — |
| `bcsstk19` | `A * A` | ok | 6,853/6,853 | 18,293 | 2.67 | 0.0274 | 0.311 | 0.091 | 0.0007 | 458.6 KiB | 10.93 MiB | 46 / 782.9 KiB | — |
| `synth_spd_tridiag_scaled` | `A * A` | ok | 6,142/6,142 | 10,234 | 1.67 | 0.00244 | 0.165 | 0.070 | 0.0081 | 248.4 KiB | 9.04 MiB | 46 / 432.6 KiB | — |
| `synth_block4_spd` | `A * A` | ok | 4,096/4,096 | 4,096 | 1 | 0.00391 | 0.065 | 0.032 | 0.0009 | 68.3 KiB | 8.71 MiB | 41 / 120.5 KiB | — |

**SpGEMM 同机 SciPy 对比（实测）**

| 矩阵 | MoonBit total ms | SciPy total ms | M/S 比 | SciPy 输出 nnz | SciPy bool pattern 代理 ms | 备注 |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| `thermomech_dM` | 3587.09 | 506.31 | 7.08x | 3,937,076 | 534.41 | ok / ok |
| `turon_m` | 2730.53 | 276.22 | 9.89x | 7,688,032 | 263.58 | ok / ok |
| `twotone` | 1951.02 | 614.19 | 3.18x | 18,452,421 | 466.40 | ok / ok |
| `image_interp` | 3577.73 | 83.82 | 42.68x | 2,791,751 | 74.54 | ok / ok |
| `bcsstk03` | 0.011 | 0.028 | 0.39x | 1,056 | 0.027 | ok / ok |
| `laser` | 0.337 | 0.077 | 4.40x | 18,998 | 0.081 | ok / ok |
| `gre_1107` | 0.310 | 0.080 | 3.86x | 17,480 | 0.092 | ok / ok |
| `well1033` | 2.178 | 0.911 | 2.39x | 182,679 | 0.817 | ok / ok |
| `cfd2` | 2317.22 | 904.48 | 2.56x | 13,401,754 | 893.62 | ok / ok |
| `G3_circuit` | — | 120.72 | — | 21,267,134 | 104.43 | skipped_size_guard / ok |
| `ASIC_100k` | — | — | — | skipped_size_guard（predicted multiply-add cost 17609126851 exceeds 150000000 guard） | — | skipped_size_guard / skipped_size_guard |
| `adder_dcop_03` | 14.96 | 6.991 | 2.14x | 1,790,596 | 5.640 | ok / ok |
| `fv1` | 3.540 | 1.410 | 2.51x | 234,256 | 1.295 | ok / ok |
| `ct20stif` | — | — | — | skipped_size_guard（predicted multiply-add cost 154237335 exceeds 150000000 guard） | — | skipped_size_guard / skipped_size_guard |
| `bcsstk19` | 0.311 | 0.121 | 2.56x | 18,293 | 0.134 | ok / ok |
| `synth_spd_tridiag_scaled` | 0.165 | 0.057 | 2.91x | 10,234 | 0.065 | ok / ok |
| `synth_block4_spd` | 0.065 | 0.050 | 1.31x | 4,096 | 0.054 | ok / ok |

## 4. 迭代求解器与预条件器 profiling（Native release 实测）

覆盖 PCG（Jacobi）、GMRES(m)、FGMRES(m)、BiCGSTAB；每个矩阵按适用性/规模保护给出实际状态。PCG 最大迭代按规模分档（rows≤50k: 3000；≤500k: 1000；否则 200），GMRES/FGMRES 仅非 SPD 方阵且 rows≤250k（restart=min(rows,30)，总内迭代预算 300），BiCGSTAB 预算 300/200/50。

### 4.1 收敛率与失败率汇总

| 求解器 | 适用矩阵数 | ok | not_converged | failed | 其它(not_applicable/skipped) | 收敛率(ok/适用) | 失败率(non-ok/适用) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| PCG(Jacobi) | 9 | 5 | 4 | 0 | 8 | 55.6% | 44.4% |
| GMRES(m) | 6 | 0 | 5 | 1 | 11 | 0.0% | 100.0% |
| FGMRES(m) | 6 | 0 | 5 | 1 | 11 | 0.0% | 100.0% |
| BiCGSTAB | 13 | 3 | 10 | 0 | 4 | 23.1% | 76.9% |

### 4.2 每个矩阵迭代求解耗时/迭代数/残差/内存

| 矩阵 | 求解器 | 状态 | iterations / max_iter | elapsed ms | relative residual | 峰值堆增量 | 进程峰值 WS | alloc calls / bytes |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `thermomech_dM` | PCG(Jacobi) | ok | 17 / 1,000 | 646.80 | 8.094e-09 | 6.24 MiB | 186.47 MiB | 151 / 63.14 MiB |
| `thermomech_dM` | GMRES(m) | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `thermomech_dM` | FGMRES(m) | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `thermomech_dM` | BiCGSTAB | ok | 49 / 200 | 3824.47 | 5.665e-09 | 10.91 MiB | 186.47 MiB | 667 / 315.67 MiB |
| `turon_m` | PCG(Jacobi) | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | — | — | — | — | — | — |
| `turon_m` | GMRES(m) | not_converged（not_converged） | 300 / 300 | 25042.56 | 0.464 | 49.28 MiB | 185.80 MiB | 1,420 / 501.39 MiB |
| `turon_m` | FGMRES(m) | not_converged（not_converged） | 300 / 300 | 41047.88 | 0.464 | 98.55 MiB | 185.80 MiB | 6,325 / 2.62 GiB |
| `turon_m` | BiCGSTAB | not_converged（not_converged） | 200 / 200 | 9668.36 | 0.851 | 10.15 MiB | 185.80 MiB | 2,637 / 1.14 GiB |
| `twotone` | PCG(Jacobi) | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | — | — | — | — | — | — |
| `twotone` | GMRES(m) | not_converged（not_converged） | 300 / 300 | 15793.16 | 0.996 | 31.33 MiB | 345.54 MiB | 1,422 / 319.25 MiB |
| `twotone` | FGMRES(m) | not_converged（not_converged） | 300 / 300 | 23914.75 | 0.996 | 62.66 MiB | 345.54 MiB | 6,327 / 1.66 GiB |
| `twotone` | BiCGSTAB | not_converged（not_converged） | 200 / 200 | 10534.41 | 64.1 | 6.45 MiB | 345.54 MiB | 2,639 / 744.88 MiB |
| `image_interp` | PCG(Jacobi) | not_applicable（PCG requires a square matrix） | — | — | — | — | — | — |
| `image_interp` | GMRES(m) | not_applicable（GMRES requires a square matrix） | — | — | — | — | — | — |
| `image_interp` | FGMRES(m) | not_applicable（FGMRES requires a square matrix） | — | — | — | — | — | — |
| `image_interp` | BiCGSTAB | not_applicable（BiCGSTAB requires a square matrix） | — | — | — | — | — | — |
| `bcsstk03` | PCG(Jacobi) | ok | 181 / 3,000 | 0.395 | 6.130e-09 | 8.7 KiB | 8.37 MiB | 1,305 / 352.1 KiB |
| `bcsstk03` | GMRES(m) | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `bcsstk03` | FGMRES(m) | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `bcsstk03` | BiCGSTAB | numerical_breakdown | 292 / 300 | 1.343 | 0.338 | 10.6 KiB | 8.40 MiB | 3,832 / 1.08 MiB |
| `laser` | PCG(Jacobi) | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | — | — | — | — | — | — |
| `laser` | GMRES(m) | failed（StructuralSingular） | 0 / 300 | 0.095 | 1 | 47.1 KiB | 9.57 MiB | 15 / 58.9 KiB |
| `laser` | FGMRES(m) | failed（StructuralSingular） | 0 / 300 | 0.097 | 0 | 94.1 KiB | 9.57 MiB | 22 / 106.0 KiB |
| `laser` | BiCGSTAB | structural_singular | 0 / 300 | 0.092 | 0 | 70.5 KiB | 9.57 MiB | 19 / 82.5 KiB |
| `gre_1107` | PCG(Jacobi) | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | — | — | — | — | — | — |
| `gre_1107` | GMRES(m) | not_converged（not_converged） | 300 / 300 | 16.33 | 0.877 | 304.8 KiB | 12.13 MiB | 1,418 / 2.96 MiB |
| `gre_1107` | FGMRES(m) | not_converged（not_converged） | 300 / 300 | 28.13 | 0.877 | 608.5 KiB | 12.13 MiB | 6,323 / 15.85 MiB |
| `gre_1107` | BiCGSTAB | not_converged（not_converged） | 300 / 300 | 13.75 | 10.7 | 64.8 KiB | 12.13 MiB | 3,936 / 10.27 MiB |
| `well1033` | PCG(Jacobi) | not_applicable（PCG requires a square matrix） | — | — | — | — | — | — |
| `well1033` | GMRES(m) | not_applicable（GMRES requires a square matrix） | — | — | — | — | — | — |
| `well1033` | FGMRES(m) | not_applicable（FGMRES requires a square matrix） | — | — | — | — | — | — |
| `well1033` | BiCGSTAB | not_applicable（BiCGSTAB requires a square matrix） | — | — | — | — | — | — |
| `cfd2` | PCG(Jacobi) | not_converged（not_converged） | 1,000 / 1,000 | 39373.21 | 0.0212 | 3.79 MiB | 350.87 MiB | 7,042 / 1.85 GiB |
| `cfd2` | GMRES(m) | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `cfd2` | FGMRES(m) | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `cfd2` | BiCGSTAB | not_converged（not_converged） | 200 / 200 | 21355.54 | 0.0109 | 6.59 MiB | 350.87 MiB | 2,635 / 760.53 MiB |
| `G3_circuit` | PCG(Jacobi) | not_converged（not_converged） | 200 / 200 | 41095.30 | 0.0904 | 48.39 MiB | 838.75 MiB | 1,438 / 4.80 GiB |
| `G3_circuit` | GMRES(m) | skipped_size_guard（GMRES Arnoldi basis/orthogonalization size guard rows<=250000 (A0 large-matrix budget); rows=1585478） | — | — | — | — | — | — |
| `G3_circuit` | FGMRES(m) | skipped_size_guard（FGMRES dual-basis (V_m and Z_m) size guard rows<=250000 (A0 large-matrix budget); rows=1585478） | — | — | — | — | — | — |
| `G3_circuit` | BiCGSTAB | not_converged（not_converged） | 50 / 50 | 23400.67 | 0.16 | 84.67 MiB | 838.75 MiB | 683 / 2.45 GiB |
| `ASIC_100k` | PCG(Jacobi) | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | — | — | — | — | — | — |
| `ASIC_100k` | GMRES(m) | not_converged（not_converged） | 300 / 300 | 13184.71 | 0.575 | 25.78 MiB | 148.04 MiB | 1,418 / 261.89 MiB |
| `ASIC_100k` | FGMRES(m) | not_converged（not_converged） | 300 / 300 | 22014.98 | 0.575 | 51.56 MiB | 148.04 MiB | 6,323 / 1.37 GiB |
| `ASIC_100k` | BiCGSTAB | not_converged（not_converged） | 200 / 200 | 9061.83 | 3.74 | 5.31 MiB | 148.04 MiB | 2,635 / 612.06 MiB |
| `adder_dcop_03` | PCG(Jacobi) | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | — | — | — | — | — | — |
| `adder_dcop_03` | GMRES(m) | not_converged（not_converged） | 300 / 300 | 270.24 | 0.439 | 492.3 KiB | 86.50 MiB | 1,420 / 4.82 MiB |
| `adder_dcop_03` | FGMRES(m) | not_converged（not_converged） | 300 / 300 | 391.94 | 0.439 | 983.5 KiB | 86.50 MiB | 6,325 / 25.81 MiB |
| `adder_dcop_03` | BiCGSTAB | not_converged（not_converged） | 300 / 300 | 215.90 | 12.6 | 103.4 KiB | 86.50 MiB | 3,938 / 16.78 MiB |
| `fv1` | PCG(Jacobi) | ok | 18 / 3,000 | 4.551 | 5.276e-09 | 301.0 KiB | 21.54 MiB | 158 / 3.12 MiB |
| `fv1` | GMRES(m) | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `fv1` | FGMRES(m) | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `fv1` | BiCGSTAB | ok | 12 / 300 | 6.866 | 8.487e-09 | 525.6 KiB | 21.54 MiB | 184 / 4.00 MiB |
| `ct20stif` | PCG(Jacobi) | not_converged（not_converged） | 1,000 / 1,000 | 30572.21 | 23.5 | 1.62 MiB | 313.84 MiB | 7,042 / 801.22 MiB |
| `ct20stif` | GMRES(m) | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `ct20stif` | FGMRES(m) | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `ct20stif` | BiCGSTAB | not_converged（not_converged） | 200 / 200 | 17787.87 | 0.838 | 2.80 MiB | 313.84 MiB | 2,635 / 322.43 MiB |
| `bcsstk19` | PCG(Jacobi) | not_converged（not_converged） | 3,000 / 3,000 | 52.20 | 0.578 | 105.8 KiB | 10.93 MiB | 21,046 / 37.91 MiB |
| `bcsstk19` | GMRES(m) | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `bcsstk19` | FGMRES(m) | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `bcsstk19` | BiCGSTAB | not_converged（not_converged） | 300 / 300 | 13.32 | 0.704 | 49.0 KiB | 10.93 MiB | 3,936 / 7.60 MiB |
| `synth_spd_tridiag_scaled` | PCG(Jacobi) | ok | 2,048 / 3,000 | 54.56 | 8.096e-14 | 144.2 KiB | 9.04 MiB | 14,382 / 64.46 MiB |
| `synth_spd_tridiag_scaled` | GMRES(m) | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `synth_spd_tridiag_scaled` | FGMRES(m) | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `synth_spd_tridiag_scaled` | BiCGSTAB | not_converged（not_converged） | 300 / 300 | 17.65 | 0.391 | 116.3 KiB | 9.04 MiB | 3,936 / 18.94 MiB |
| `synth_block4_spd` | PCG(Jacobi) | ok | 8 / 3,000 | 0.173 | 1.767e-09 | 32.5 KiB | 8.71 MiB | 86 / 181.9 KiB |
| `synth_block4_spd` | GMRES(m) | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `synth_block4_spd` | FGMRES(m) | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | — | — | — | — | — | — |
| `synth_block4_spd` | BiCGSTAB | ok | 12 / 300 | 0.434 | 6.683e-09 | 56.4 KiB | 8.71 MiB | 184 / 439.5 KiB |

### 4.3 求解器分量拆解（实测 wall + 实测预条件 apply + 微核归因）

下表每行数值均来自对应求解器运行：`wall`、`precond_apply`（包装器真实累计）、`alloc` 为实测；`SpMV归因` 与 `向量核归因` 为源码操作计数 × 独立实测 kernel median（字段 `source_derived`），`其它/控制` 为实测 wall 减去前三项的残差（含未归因开销/计时噪声）。

| 矩阵 | 求解器 | wall ms | SpMV归因 ms | 向量核归因 ms | precond apply ms (calls) | 格式转换 ms | 其它/控制 ms | alloc calls / bytes |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `thermomech_dM` | PCG | 646.80 | 356.01 | 105.74 | 37.90 (18) | 0.0000 | 147.16 | 151 / 63.14 MiB |
| `thermomech_dM` | BICGSTAB | 3824.47 | 2073.22 | 393.34 | 0.0000 (0) | 0.0000 | 1357.91 | 667 / 315.67 MiB |
| `turon_m` | GMRES | 25042.56 | 6533.92 | 21838.42 | 0.0000 (0) | 0.0000 | -3329.7789 | 1,420 / 501.39 MiB |
| `turon_m` | FGMRES | 41047.88 | 12836.74 | 21838.42 | 534.17 (300) | 0.0000 | 5838.55 | 6,325 / 2.62 GiB |
| `turon_m` | BICGSTAB | 9668.36 | 8424.77 | 1490.29 | 0.0000 (0) | 0.0000 | -246.6982 | 2,637 / 1.14 GiB |
| `twotone` | GMRES | 15793.16 | 4299.20 | 13129.28 | 0.0000 (0) | 0.0000 | -1635.3209 | 1,422 / 319.25 MiB |
| `twotone` | FGMRES | 23914.75 | 8446.34 | 13129.28 | 185.15 (300) | 0.0000 | 2153.98 | 6,327 / 1.66 GiB |
| `twotone` | BICGSTAB | 10534.41 | 5543.34 | 908.86 | 0.0000 (0) | 0.0000 | 4082.20 | 2,639 / 744.88 MiB |
| `bcsstk03` | PCG | 0.395 | 0.209 | 0.071 | 0.028 (182) | 0.0000 | 0.088 | 1,305 / 352.1 KiB |
| `bcsstk03` | BICGSTAB | 1.343 | 0.674 | 0.147 | 0.0000 (0) | 0.0000 | 0.522 | 3,832 / 1.08 MiB |
| `laser` | GMRES | 0.095 | 0.017 | 0.0000 | 0.0000 (0) | 0.0000 | 0.077 | 15 / 58.9 KiB |
| `laser` | FGMRES | 0.097 | 0.017 | 0.0000 | 0.0000 (0) | 0.0000 | 0.079 | 22 / 106.0 KiB |
| `laser` | BICGSTAB | 0.092 | 0.017 | 0.0013 | 0.0000 (0) | 0.0000 | 0.074 | 19 / 82.5 KiB |
| `gre_1107` | GMRES | 16.33 | 3.265 | 13.14 | 0.0000 (0) | 0.0000 | -0.0740 | 1,418 / 2.96 MiB |
| `gre_1107` | FGMRES | 28.13 | 6.414 | 13.14 | 0.188 (300) | 0.0000 | 8.390 | 6,323 / 15.85 MiB |
| `gre_1107` | BICGSTAB | 13.75 | 6.309 | 1.351 | 0.0000 (0) | 0.0000 | 6.089 | 3,936 / 10.27 MiB |
| `cfd2` | PCG | 39373.21 | 29534.40 | 3549.89 | 992.17 (1,001) | 0.0000 | 5296.75 | 7,042 / 1.85 GiB |
| `cfd2` | BICGSTAB | 21355.54 | 11843.29 | 914.92 | 0.0000 (0) | 0.0000 | 8597.33 | 2,635 / 760.53 MiB |
| `G3_circuit` | PCG | 41095.30 | 22099.48 | 10063.42 | 3248.38 (201) | 0.0000 | 5684.02 | 1,438 / 4.80 GiB |
| `G3_circuit` | BICGSTAB | 23400.67 | 11160.24 | 3245.64 | 0.0000 (0) | 0.0000 | 8994.80 | 683 / 2.45 GiB |
| `ASIC_100k` | GMRES | 13184.71 | 3431.08 | 10880.99 | 0.0000 (0) | 0.0000 | -1127.3566 | 1,418 / 261.89 MiB |
| `ASIC_100k` | FGMRES | 22014.98 | 6740.80 | 10880.99 | 163.15 (300) | 0.0000 | 4230.04 | 6,323 / 1.37 GiB |
| `ASIC_100k` | BICGSTAB | 9061.83 | 4423.99 | 752.61 | 0.0000 (0) | 0.0000 | 3885.23 | 2,635 / 612.06 MiB |
| `adder_dcop_03` | GMRES | 270.24 | 6.871 | 21.57 | 0.0000 (0) | 0.0000 | 241.80 | 1,420 / 4.82 MiB |
| `adder_dcop_03` | FGMRES | 391.94 | 13.50 | 21.57 | 4.094 (300) | 0.0000 | 352.77 | 6,325 / 25.81 MiB |
| `adder_dcop_03` | BICGSTAB | 215.90 | 13.28 | 2.225 | 0.0000 (0) | 0.0000 | 200.40 | 3,938 / 16.78 MiB |
| `fv1` | PCG | 4.551 | 2.624 | 0.534 | 0.160 (19) | 0.0000 | 1.233 | 158 / 3.12 MiB |
| `fv1` | BICGSTAB | 6.866 | 3.644 | 0.463 | 0.0000 (0) | 0.0000 | 2.759 | 184 / 4.00 MiB |
| `ct20stif` | PCG | 30572.21 | 27782.10 | 1545.13 | 447.72 (1,001) | 0.0000 | 797.27 | 7,042 / 801.22 MiB |
| `ct20stif` | BICGSTAB | 17787.87 | 11140.62 | 397.50 | 0.0000 (0) | 0.0000 | 6249.74 | 2,635 / 322.43 MiB |
| `bcsstk19` | PCG | 52.20 | 34.32 | 8.281 | 1.836 (3,001) | 0.0000 | 7.764 | 21,046 / 37.91 MiB |
| `bcsstk19` | BICGSTAB | 13.32 | 6.875 | 1.070 | 0.0000 (0) | 0.0000 | 5.376 | 3,936 / 7.60 MiB |
| `synth_spd_tridiag_scaled` | PCG | 54.56 | 21.83 | 12.76 | 2.960 (2,049) | 0.0000 | 17.01 | 14,382 / 64.46 MiB |
| `synth_spd_tridiag_scaled` | BICGSTAB | 17.65 | 6.405 | 2.411 | 0.0000 (0) | 0.0000 | 8.833 | 3,936 / 18.94 MiB |
| `synth_block4_spd` | PCG | 0.173 | 0.055 | 0.026 | 0.0089 (9) | 0.0000 | 0.082 | 86 / 181.9 KiB |
| `synth_block4_spd` | BICGSTAB | 0.434 | 0.173 | 0.051 | 0.0000 (0) | 0.0000 | 0.210 | 184 / 439.5 KiB |

### 4.4 预条件器独立 build/apply profiling

| 矩阵 | 预条件器 | 状态 | build ms | apply median ms | apply peak 堆增量 | factor_nnz | 备注 |
| --- | --- | --- | ---: | ---: | ---: | ---: | --- |
| `thermomech_dM` | `Identity` | ok | 0.0000 | 2.378 | 1.56 MiB | 0 |  |
| `thermomech_dM` | `Jacobi` | ok | 16.57 | 3.281 | 1.56 MiB | 204,316 |  |
| `thermomech_dM` | `SSOR(1.0)` | ok | 464.18 | 31.11 | 3.12 MiB | 204,316 |  |
| `thermomech_dM` | `Polynomial(2)` | ok | 904.88 | 47.77 | 6.24 MiB | 2 |  |
| `thermomech_dM` | `ILU(0)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=204316; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `thermomech_dM` | `ILUT(5,0.01)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=204316; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `thermomech_dM` | `IC(0)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=204316; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `thermomech_dM` | `BlockJacobi(8)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=204316; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `turon_m` | `Identity` | ok | 0.0000 | 0.858 | 1.45 MiB | 0 |  |
| `turon_m` | `Jacobi` | failed（NumericalBreakdown） | — | — | — | — | — |
| `turon_m` | `SSOR(1.0)` | failed（NumericalBreakdown） | — | — | — | — | — |
| `turon_m` | `Polynomial(2)` | ok | 677.33 | 50.36 | 5.80 MiB | 2 |  |
| `turon_m` | `ILU(0)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=189924; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `turon_m` | `ILUT(5,0.01)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=189924; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `turon_m` | `IC(0)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=189924; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `turon_m` | `BlockJacobi(8)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=189924; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `twotone` | `Identity` | ok | 0.0000 | 0.848 | 943.4 KiB | 0 |  |
| `twotone` | `Jacobi` | failed（NumericalBreakdown） | — | — | — | — | — |
| `twotone` | `SSOR(1.0)` | failed（NumericalBreakdown） | — | — | — | — | — |
| `twotone` | `Polynomial(2)` | ok | 856.40 | 28.98 | 3.69 MiB | 2 |  |
| `twotone` | `ILU(0)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=120750; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `twotone` | `ILUT(5,0.01)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=120750; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `twotone` | `IC(0)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=120750; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `twotone` | `BlockJacobi(8)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=120750; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `bcsstk03` | `Identity` | ok | 0.0000 | 0.0002 | 928 B | 0 |  |
| `bcsstk03` | `Jacobi` | ok | 0.0059 | 0.0002 | 928 B | 112 |  |
| `bcsstk03` | `SSOR(1.0)` | ok | 0.055 | 0.0014 | 1.8 KiB | 112 |  |
| `bcsstk03` | `Polynomial(2)` | ok | 0.067 | 0.0030 | 3.6 KiB | 2 |  |
| `bcsstk03` | `ILU(0)` | ok | 0.052 | 0.0009 | 1.8 KiB | 112 |  |
| `bcsstk03` | `ILUT(5,0.01)` | ok | 0.116 | 0.0009 | 1.8 KiB | 324 |  |
| `bcsstk03` | `IC(0)` | failed（NumericalBreakdown） | — | — | — | — | — |
| `bcsstk03` | `BlockJacobi(8)` | ok | 0.050 | 0.0028 | 1.1 KiB | 112 |  |
| `laser` | `Identity` | ok | 0.0000 | 0.0032 | 23.5 KiB | 0 |  |
| `laser` | `Jacobi` | failed（NumericalBreakdown） | — | — | — | — | — |
| `laser` | `SSOR(1.0)` | failed（NumericalBreakdown） | — | — | — | — | — |
| `laser` | `Polynomial(2)` | ok | 1.277 | 0.056 | 93.9 KiB | 2 |  |
| `laser` | `ILU(0)` | failed（NumericalBreakdown） | — | — | — | — | — |
| `laser` | `ILUT(5,0.01)` | failed（NumericalBreakdown） | — | — | — | — | — |
| `laser` | `IC(0)` | not_applicable（IC(0) requires SPD input） | — | — | — | — | — |
| `laser` | `BlockJacobi(8)` | failed（NumericalBreakdown） | — | — | — | — | — |
| `gre_1107` | `Identity` | ok | 0.0000 | 0.0012 | 8.7 KiB | 0 |  |
| `gre_1107` | `Jacobi` | ok | 0.017 | 0.0018 | 8.7 KiB | 1,107 |  |
| `gre_1107` | `SSOR(1.0)` | ok | 0.328 | 0.011 | 17.4 KiB | 1,107 |  |
| `gre_1107` | `Polynomial(2)` | ok | 0.560 | 0.026 | 34.7 KiB | 2 |  |
| `gre_1107` | `ILU(0)` | ok | 0.335 | 0.0075 | 17.4 KiB | 1,107 |  |
| `gre_1107` | `ILUT(5,0.01)` | failed（NumericalBreakdown） | — | — | — | — | — |
| `gre_1107` | `IC(0)` | not_applicable（IC(0) requires SPD input） | — | — | — | — | — |
| `gre_1107` | `BlockJacobi(8)` | ok | 0.457 | 0.027 | 8.9 KiB | 1,107 |  |
| `cfd2` | `Identity` | ok | 0.0000 | 0.965 | 964.4 KiB | 0 |  |
| `cfd2` | `Jacobi` | ok | 29.08 | 1.771 | 964.4 KiB | 123,440 |  |
| `cfd2` | `SSOR(1.0)` | ok | 1083.84 | 40.15 | 1.88 MiB | 123,440 |  |
| `cfd2` | `Polynomial(2)` | ok | 2183.97 | 59.86 | 3.77 MiB | 2 |  |
| `cfd2` | `ILU(0)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=123440; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `cfd2` | `ILUT(5,0.01)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=123440; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `cfd2` | `IC(0)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=123440; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `cfd2` | `BlockJacobi(8)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=123440; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `G3_circuit` | `Identity` | ok | 0.0000 | 18.33 | 12.10 MiB | 0 |  |
| `G3_circuit` | `Jacobi` | ok | 86.95 | 30.14 | 12.10 MiB | 1,585,478 |  |
| `G3_circuit` | `SSOR(1.0)` | ok | 3094.84 | 168.35 | 24.19 MiB | 1,585,478 |  |
| `G3_circuit` | `Polynomial(2)` | ok | 6188.83 | 311.34 | 48.39 MiB | 2 |  |
| `G3_circuit` | `ILU(0)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=1585478; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `G3_circuit` | `ILUT(5,0.01)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=1585478; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `G3_circuit` | `IC(0)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=1585478; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `G3_circuit` | `BlockJacobi(8)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=1585478; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `ASIC_100k` | `Identity` | ok | 0.0000 | 0.820 | 776.1 KiB | 0 |  |
| `ASIC_100k` | `Jacobi` | failed（NumericalBreakdown） | — | — | — | — | — |
| `ASIC_100k` | `SSOR(1.0)` | failed（NumericalBreakdown） | — | — | — | — | — |
| `ASIC_100k` | `Polynomial(2)` | ok | 734.48 | 30.53 | 3.03 MiB | 2 |  |
| `ASIC_100k` | `ILU(0)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=99340; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `ASIC_100k` | `ILUT(5,0.01)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=99340; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `ASIC_100k` | `IC(0)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=99340; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `ASIC_100k` | `BlockJacobi(8)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=99340; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `adder_dcop_03` | `Identity` | ok | 0.0000 | 0.013 | 14.2 KiB | 0 |  |
| `adder_dcop_03` | `Jacobi` | failed（NumericalBreakdown） | — | — | — | — | — |
| `adder_dcop_03` | `SSOR(1.0)` | failed（NumericalBreakdown） | — | — | — | — | — |
| `adder_dcop_03` | `Polynomial(2)` | ok | 20.66 | 0.446 | 56.8 KiB | 2 |  |
| `adder_dcop_03` | `ILU(0)` | failed（NumericalBreakdown） | — | — | — | — | — |
| `adder_dcop_03` | `ILUT(5,0.01)` | failed（NumericalBreakdown） | — | — | — | — | — |
| `adder_dcop_03` | `IC(0)` | not_applicable（IC(0) requires SPD input） | — | — | — | — | — |
| `adder_dcop_03` | `BlockJacobi(8)` | failed（NumericalBreakdown） | — | — | — | — | — |
| `fv1` | `Identity` | ok | 0.0000 | 0.010 | 75.1 KiB | 0 |  |
| `fv1` | `Jacobi` | ok | 0.142 | 0.016 | 75.1 KiB | 9,604 |  |
| `fv1` | `SSOR(1.0)` | ok | 4.221 | 0.143 | 150.1 KiB | 9,604 |  |
| `fv1` | `Polynomial(2)` | ok | 8.380 | 0.272 | 300.2 KiB | 2 |  |
| `fv1` | `ILU(0)` | ok | 5.623 | 0.113 | 150.1 KiB | 9,604 |  |
| `fv1` | `ILUT(5,0.01)` | skipped_size_guard（ILUT row-elimination source cost O(n^2) guarded at rows<=5000; rows=9604） | — | — | — | — | — |
| `fv1` | `IC(0)` | ok | 6.038 | 0.549 | 150.1 KiB | 47,434 |  |
| `fv1` | `BlockJacobi(8)` | ok | 40.48 | 2.165 | 75.2 KiB | 9,604 |  |
| `ct20stif` | `Identity` | ok | 0.0000 | 0.412 | 408.9 KiB | 0 |  |
| `ct20stif` | `Jacobi` | ok | 27.71 | 0.768 | 408.9 KiB | 52,329 |  |
| `ct20stif` | `SSOR(1.0)` | ok | 929.14 | 35.52 | 817.7 KiB | 52,329 |  |
| `ct20stif` | `Polynomial(2)` | ok | 1876.99 | 48.00 | 1.60 MiB | 2 |  |
| `ct20stif` | `ILU(0)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=52329; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `ct20stif` | `ILUT(5,0.01)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=52329; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `ct20stif` | `IC(0)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=52329; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `ct20stif` | `BlockJacobi(8)` | skipped_size_guard（preconditioner build size guard rows<=12000 for this type; rows=52329; Identity/Jacobi/SSOR/Polynomial still profiled） | — | — | — | — | — |
| `bcsstk19` | `Identity` | ok | 0.0000 | 0.0009 | 6.4 KiB | 0 |  |
| `bcsstk19` | `Jacobi` | ok | 0.016 | 0.0013 | 6.4 KiB | 817 |  |
| `bcsstk19` | `SSOR(1.0)` | ok | 0.392 | 0.012 | 12.8 KiB | 817 |  |
| `bcsstk19` | `Polynomial(2)` | ok | 0.880 | 0.024 | 25.7 KiB | 2 |  |
| `bcsstk19` | `ILU(0)` | ok | 0.487 | 0.0088 | 12.8 KiB | 817 |  |
| `bcsstk19` | `ILUT(5,0.01)` | ok | 1.709 | 0.0062 | 12.8 KiB | 2,516 |  |
| `bcsstk19` | `IC(0)` | failed（NumericalBreakdown） | — | — | — | — | — |
| `bcsstk19` | `BlockJacobi(8)` | ok | 0.455 | 0.022 | 6.6 KiB | 817 |  |
| `synth_spd_tridiag_scaled` | `Identity` | ok | 0.0000 | 0.0021 | 16.0 KiB | 0 |  |
| `synth_spd_tridiag_scaled` | `Jacobi` | ok | 0.013 | 0.0033 | 16.0 KiB | 2,048 |  |
| `synth_spd_tridiag_scaled` | `SSOR(1.0)` | ok | 0.384 | 0.027 | 32.1 KiB | 2,048 |  |
| `synth_spd_tridiag_scaled` | `Polynomial(2)` | ok | 0.705 | 0.035 | 64.1 KiB | 2 |  |
| `synth_spd_tridiag_scaled` | `ILU(0)` | ok | 0.389 | 0.018 | 32.1 KiB | 2,048 |  |
| `synth_spd_tridiag_scaled` | `ILUT(5,0.01)` | ok | 1.967 | 0.017 | 32.1 KiB | 4,644 |  |
| `synth_spd_tridiag_scaled` | `IC(0)` | ok | 4.389 | 0.145 | 32.1 KiB | 4,095 |  |
| `synth_spd_tridiag_scaled` | `BlockJacobi(8)` | ok | 5.938 | 0.479 | 16.2 KiB | 2,048 |  |
| `synth_block4_spd` | `Identity` | ok | 0.0000 | 0.0010 | 8.0 KiB | 0 |  |
| `synth_block4_spd` | `Jacobi` | ok | 0.0085 | 0.0017 | 8.0 KiB | 1,024 |  |
| `synth_block4_spd` | `SSOR(1.0)` | ok | 0.253 | 0.0095 | 16.1 KiB | 1,024 |  |
| `synth_block4_spd` | `Polynomial(2)` | ok | 0.454 | 0.020 | 32.1 KiB | 2 |  |
| `synth_block4_spd` | `ILU(0)` | ok | 0.262 | 0.0066 | 16.1 KiB | 1,024 |  |
| `synth_block4_spd` | `ILUT(5,0.01)` | ok | 0.933 | 0.0073 | 16.1 KiB | 2,232 |  |
| `synth_block4_spd` | `IC(0)` | ok | 1.998 | 0.058 | 16.1 KiB | 2,560 |  |
| `synth_block4_spd` | `BlockJacobi(8)` | ok | 2.925 | 0.224 | 8.2 KiB | 1,024 |  |

### 4.5 PCG 预条件器对比（同一 SPD 矩阵、tol=1e-8、max_iter=3000）

| 矩阵 | 预条件器 | 状态 | iterations | elapsed ms | relative residual | 峰值堆增量 |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| `bcsstk03` | `Identity` | ok | 647 | 1.226 | 8.417e-09 | 23.7 KiB |
| `bcsstk03` | `Jacobi` | ok | 181 | 0.374 | 6.130e-09 | 8.7 KiB |
| `bcsstk03` | `SSOR(1.0)` | ok | 91 | 0.292 | 7.610e-09 | 6.6 KiB |
| `bcsstk03` | `ILU(0)` | numerical_breakdown | 2 | 0.017 | 9.88 | 4.7 KiB |
| `bcsstk03` | `ILUT(5,0.01)` | not_converged | 3,000 | 8.158 | 25.7 | 83.7 KiB |
| `bcsstk03` | `IC(0)` | failed（NumericalBreakdown） | — | — | — | — |
| `bcsstk03` | `BlockJacobi(8)` | ok | 86 | 0.406 | 5.924e-09 | 6.2 KiB |
| `bcsstk03` | `Polynomial(2)` | ok | 608 | 2.766 | 7.591e-09 | 23.7 KiB |
| `fv1` | `Identity` | ok | 18 | 28.74 | 5.276e-09 | 301.0 KiB |
| `fv1` | `Jacobi` | ok | 18 | 30.51 | 5.276e-09 | 301.0 KiB |
| `fv1` | `SSOR(1.0)` | ok | 8 | 26.56 | 4.247e-09 | 375.6 KiB |
| `fv1` | `ILU(0)` | ok | 6 | 19.52 | 1.944e-09 | 375.5 KiB |
| `fv1` | `IC(0)` | ok | 6 | 17.04 | 1.944e-09 | 375.5 KiB |
| `fv1` | `BlockJacobi(8)` | ok | 20 | 78.12 | 4.760e-09 | 301.0 KiB |
| `fv1` | `Polynomial(2)` | ok | 12 | 54.63 | 5.644e-09 | 525.8 KiB |
| `bcsstk19` | `Identity` | not_converged | 3,000 | 301.53 | 4.66 | 105.8 KiB |
| `bcsstk19` | `Jacobi` | not_converged | 3,000 | 433.05 | 0.578 | 105.8 KiB |
| `bcsstk19` | `SSOR(1.0)` | ok | 2,164 | 501.96 | 7.868e-09 | 105.8 KiB |
| `bcsstk19` | `ILU(0)` | numerical_breakdown | 4 | 0.977 | 27.7 | 32.3 KiB |
| `bcsstk19` | `ILUT(5,0.01)` | not_converged | 3,000 | 548.58 | 31 | 105.8 KiB |
| `bcsstk19` | `IC(0)` | failed（NumericalBreakdown） | — | — | — | — |
| `bcsstk19` | `BlockJacobi(8)` | ok | 2,284 | 768.55 | 6.522e-09 | 105.8 KiB |
| `bcsstk19` | `Polynomial(2)` | not_converged | 3,000 | 972.59 | 8.62 | 109.0 KiB |
| `synth_spd_tridiag_scaled` | `Identity` | not_converged | 3,000 | 655.24 | 0.222 | 144.2 KiB |
| `synth_spd_tridiag_scaled` | `Jacobi` | ok | 2,048 | 448.91 | 8.096e-14 | 144.2 KiB |
| `synth_spd_tridiag_scaled` | `SSOR(1.0)` | ok | 716 | 277.13 | 9.446e-09 | 96.2 KiB |
| `synth_spd_tridiag_scaled` | `ILU(0)` | ok | 1 | 0.743 | 3.293e-15 | 80.4 KiB |
| `synth_spd_tridiag_scaled` | `ILUT(5,0.01)` | not_converged | 3,000 | 1028.49 | 0.497 | 144.2 KiB |
| `synth_spd_tridiag_scaled` | `IC(0)` | ok | 1 | 1.586 | 3.947e-15 | 80.4 KiB |
| `synth_spd_tridiag_scaled` | `BlockJacobi(8)` | ok | 491 | 325.40 | 3.658e-09 | 74.2 KiB |
| `synth_spd_tridiag_scaled` | `Polynomial(2)` | not_converged | 3,000 | 1553.91 | 0.0921 | 176.3 KiB |
| `synth_block4_spd` | `Identity` | ok | 18 | 2.655 | 6.405e-09 | 32.8 KiB |
| `synth_block4_spd` | `Jacobi` | ok | 8 | 1.146 | 1.767e-09 | 32.5 KiB |
| `synth_block4_spd` | `SSOR(1.0)` | ok | 4 | 12.34 | 1.197e-10 | 40.4 KiB |
| `synth_block4_spd` | `ILU(0)` | ok | 1 | 0.394 | 2.648e-16 | 40.4 KiB |
| `synth_block4_spd` | `ILUT(5,0.01)` | ok | 14 | 5.077 | 5.713e-09 | 40.5 KiB |
| `synth_block4_spd` | `IC(0)` | ok | 1 | 0.367 | 1.922e-16 | 40.4 KiB |
| `synth_block4_spd` | `BlockJacobi(8)` | ok | 1 | 0.657 | 2.648e-16 | 32.5 KiB |
| `synth_block4_spd` | `Polynomial(2)` | ok | 10 | 3.591 | 6.332e-09 | 56.6 KiB |

**迭代法关键定位（由上面实测数据直接筛选）**

- 默认 Jacobi PCG 迭代最多案例：`bcsstk19` iterations=3,000/3,000，elapsed=52.20 ms，relative residual=0.578，状态=not_converged。
- 默认 Jacobi PCG 未收敛/失败案例：`cfd2` not_converged iterations=1,000/1,000 residual=0.0212；`G3_circuit` not_converged iterations=200/200 residual=0.0904；`ct20stif` not_converged iterations=1,000/1,000 residual=23.5；`bcsstk19` not_converged iterations=3,000/3,000 residual=0.578。
- 合成极端矩阵 `synth_spd_tridiag_scaled` 的 PCG 预条件器对比（Jacobi 迭代爆炸证据）：Identity=3,000（not_converged）；Jacobi=2,048（ok）；SSOR(1.0)=716（ok）；ILU(0)=1（ok）；ILUT(5,0.01)=3,000（not_converged）；IC(0)=1（ok）；BlockJacobi(8)=491（ok）；Polynomial(2)=3,000（not_converged）。
- GMRES/FGMRES not_converged 案例：`turon_m` GMRES iterations=300/300 residual=0.464 elapsed=25042.56 ms；`turon_m` FGMRES iterations=300/300 residual=0.464 elapsed=41047.88 ms；`twotone` GMRES iterations=300/300 residual=0.996 elapsed=15793.16 ms；`twotone` FGMRES iterations=300/300 residual=0.996 elapsed=23914.75 ms；`gre_1107` GMRES iterations=300/300 residual=0.877 elapsed=16.33 ms；`gre_1107` FGMRES iterations=300/300 residual=0.877 elapsed=28.13 ms；`ASIC_100k` GMRES iterations=300/300 residual=0.575 elapsed=13184.71 ms；`ASIC_100k` FGMRES iterations=300/300 residual=0.575 elapsed=22014.98 ms；`adder_dcop_03` GMRES iterations=300/300 residual=0.439 elapsed=270.24 ms；`adder_dcop_03` FGMRES iterations=300/300 residual=0.439 elapsed=391.94 ms。

## 5. 直接法、特征值、排序 profiling（Native release 实测）

### 5.1 直接法：Cholesky / LDLT / 稀疏 LU

| 矩阵 | 方法 | 状态 | factor/solve ms | factor nnz / fill ratio | dense workspace 分析值 | 后验相对残差 | 峰值堆增量 / 进程 WS |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| `thermomech_dM` | Cholesky | skipped_size_guard（Cholesky symbolic+numeric fill guard rows<=12000 (A0 environment); rows=204316, nnz=1423116） | — | — | — | — | — |
| `thermomech_dM` | LDLT | skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=333960222848 for n=204316); guar...） | — | — | — | — | — |
| `thermomech_dM` | SparseLU | skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=204316, nnz=1423116） | — | — | — | — | — |
| `turon_m` | Cholesky | not_applicable（Cholesky requires SPD input） | — | — | — | — | — |
| `turon_m` | LDLT | skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=288569006208 for n=189924); guar...） | — | — | — | — | — |
| `turon_m` | SparseLU | skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=189924, nnz=1690876） | — | — | — | — | — |
| `twotone` | Cholesky | not_applicable（Cholesky requires SPD input） | — | — | — | — | — |
| `twotone` | LDLT | not_applicable（LDLT requires a symmetric matrix） | — | — | — | — | — |
| `twotone` | SparseLU | skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=120750, nnz=1224224） | — | — | — | — | — |
| `image_interp` | Cholesky | not_applicable（Cholesky requires a square matrix） | — | — | — | — | — |
| `image_interp` | LDLT | not_applicable（LDLT requires a square matrix） | — | — | — | — | — |
| `image_interp` | SparseLU | not_applicable（sparse LU requires a square matrix） | — | — | — | — | — |
| `bcsstk03` | Cholesky | ok | 0.056 / 0.057 | 384 / 0.6 | — | 4.360e-13 | 16.5 KiB / 8.65 MiB |
| `bcsstk03` | Cholesky(ordered min-degree) | ok | 0.135 | 384 | — | — | 29.1 KiB |
| `bcsstk03` | LDLT | ok | 0.808 / 0.013 | — | 98.0 KiB | 3.384e-13 | 207.8 KiB / 8.88 MiB |
| `bcsstk03` | SparseLU | ok | 0.175 / 0.0029 | 848 / 1.32 | — | 5.160e-13 | 96.8 KiB / 8.88 MiB |
| `laser` | Cholesky | not_applicable（Cholesky requires SPD input） | — | — | — | — | — |
| `laser` | LDLT | skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=72096032 for n=3002); guarded at...） | — | — | — | — | — |
| `laser` | SparseLU | failed（NumericalBreakdown） | — | — | — | — | — |
| `gre_1107` | Cholesky | not_applicable（Cholesky requires SPD input） | — | — | — | — | — |
| `gre_1107` | LDLT | not_applicable（LDLT requires a symmetric matrix） | — | — | — | — | — |
| `gre_1107` | SparseLU | ok | 47.38 / 0.193 | 139,679 / 24.7 | — | 1.235e-11 | 12.39 MiB / 34.14 MiB |
| `well1033` | Cholesky | not_applicable（Cholesky requires a square matrix） | — | — | — | — | — |
| `well1033` | LDLT | not_applicable（LDLT requires a square matrix） | — | — | — | — | — |
| `well1033` | SparseLU | not_applicable（sparse LU requires a square matrix） | — | — | — | — | — |
| `cfd2` | Cholesky | skipped_size_guard（Cholesky symbolic+numeric fill guard rows<=12000 (A0 environment); rows=123440, nnz=3087898） | — | — | — | — | — |
| `cfd2` | LDLT | skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=121899468800 for n=123440); guar...） | — | — | — | — | — |
| `cfd2` | SparseLU | skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=123440, nnz=3087898） | — | — | — | — | — |
| `G3_circuit` | Cholesky | skipped_size_guard（Cholesky symbolic+numeric fill guard rows<=12000 (A0 environment); rows=1585478, nnz=7660826） | — | — | — | — | — |
| `G3_circuit` | LDLT | skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=20109923907872 for n=1585478); g...） | — | — | — | — | — |
| `G3_circuit` | SparseLU | skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=1585478, nnz=7660826） | — | — | — | — | — |
| `ASIC_100k` | Cholesky | not_applicable（Cholesky requires SPD input） | — | — | — | — | — |
| `ASIC_100k` | LDLT | not_applicable（LDLT requires a symmetric matrix） | — | — | — | — | — |
| `ASIC_100k` | SparseLU | skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=99340, nnz=954163） | — | — | — | — | — |
| `adder_dcop_03` | Cholesky | not_applicable（Cholesky requires SPD input） | — | — | — | — | — |
| `adder_dcop_03` | LDLT | not_applicable（LDLT requires a symmetric matrix） | — | — | — | — | — |
| `adder_dcop_03` | SparseLU | ok | 189.15 / 1.194 | 74,178 / 6.65 | — | 3.410e-13 | 6.38 MiB / 86.50 MiB |
| `fv1` | Cholesky | ok | 991.40 / 741.97 | 950,698 / 11.2 | — | 4.310e-16 | 19.47 MiB / 29.00 MiB |
| `fv1` | Cholesky(ordered min-degree) | skipped_size_guard（ordered minimum-degree Cholesky variant guarded at rows<=4000; rows=9604） | — | — | — | — | — |
| `fv1` | LDLT | skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=737894528 for n=9604); guarded a...） | — | — | — | — | — |
| `fv1` | SparseLU | skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=9604, nnz=85264） | — | — | — | — | — |
| `ct20stif` | Cholesky | skipped_size_guard（Cholesky symbolic+numeric fill guard rows<=12000 (A0 environment); rows=52329, nnz=2698463） | — | — | — | — | — |
| `ct20stif` | LDLT | skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=21906593928 for n=52329); guarde...） | — | — | — | — | — |
| `ct20stif` | SparseLU | skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=52329, nnz=2698463） | — | — | — | — | — |
| `bcsstk19` | Cholesky | ok | 59.01 / 33.67 | 39,433 / 5.75 | — | 1.315e-09 | 1.07 MiB / 10.93 MiB |
| `bcsstk19` | Cholesky(ordered min-degree) | ok | 35.67 | 8,394 | — | — | 399.2 KiB |
| `bcsstk19` | LDLT | ok | 3040.18 / 5.461 | — | 5.09 MiB | 3.134e-10 | 10.27 MiB / 19.38 MiB |
| `bcsstk19` | SparseLU | ok | 160.36 / 0.573 | 73,719 / 10.8 | — | 2.762e-10 | 6.51 MiB / 22.07 MiB |
| `synth_spd_tridiag_scaled` | Cholesky | ok | 4.556 / 4.340 | 4,095 / 0.667 | — | 3.947e-15 | 224.2 KiB / 9.34 MiB |
| `synth_spd_tridiag_scaled` | Cholesky(ordered min-degree) | ok | 44.20 | 4,095 | — | — | 328.4 KiB |
| `synth_spd_tridiag_scaled` | LDLT | skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=33554432 for n=2048); guarded at...） | — | — | — | — | — |
| `synth_spd_tridiag_scaled` | SparseLU | ok | 12.33 / 0.177 | 7,893 / 1.29 | — | 1.081e-15 | 1.26 MiB / 10.93 MiB |
| `synth_block4_spd` | Cholesky | ok | 2.760 / 2.804 | 2,560 / 0.625 | — | 1.922e-16 | 130.3 KiB / 9.00 MiB |
| `synth_block4_spd` | Cholesky(ordered min-degree) | ok | 13.85 | 2,560 | — | — | 182.4 KiB |
| `synth_block4_spd` | LDLT | ok | 5609.72 / 7.574 | — | 8.00 MiB | 1.483e-16 | 16.10 MiB / 25.99 MiB |
| `synth_block4_spd` | SparseLU | ok | 6.796 / 0.066 | 4,096 / 1 | — | 1.447e-16 | 626.3 KiB / 25.99 MiB |

### 5.2 特征值：Lanczos / Arnoldi / shift-invert / 广义 / restarted Arnoldi / 实 Schur

| 矩阵 | 方法 | 状态 | 时间 ms | iterations / restarts / cycles | 收敛数/返回数 | 最大残差范数 | 峰值堆增量 | 备注 |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| `thermomech_dM` | Lanczos | skipped_size_guard（Lanczos full-reorthogonalization basis guard rows<=12000 (A0 environment); rows=204316） | — | — | — | — | — | — |
| `thermomech_dM` | Arnoldi | skipped_size_guard（Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=204316） | — | — | — | — | — | — |
| `thermomech_dM` | ShiftInvert | skipped_size_guard（shift-invert sparse LU factorization guard rows<=4000 (A0 environment); rows=204316） | — | — | — | — | — | — |
| `thermomech_dM` | Generalized | skipped_size_guard（generalized Lanczos deflated basis guard rows<=12000; rows=204316） | — | — | — | — | — | — |
| `thermomech_dM` | RestartedArnoldi | skipped_size_guard（restarted Arnoldi basis guard rows<=12000; rows=204316） | — | — | — | — | — | — |
| `thermomech_dM` | RealSchur | skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=667920445696 bytes); guarded at r...） | — | — | — | — | — | — |
| `turon_m` | Lanczos | skipped_size_guard（Lanczos full-reorthogonalization basis guard rows<=12000 (A0 environment); rows=189924） | — | — | — | — | — | — |
| `turon_m` | Arnoldi | skipped_size_guard（Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=189924） | — | — | — | — | — | — |
| `turon_m` | ShiftInvert | skipped_size_guard（shift-invert sparse LU factorization guard rows<=4000 (A0 environment); rows=189924） | — | — | — | — | — | — |
| `turon_m` | Generalized | not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A） | — | — | — | — | — | — |
| `turon_m` | RestartedArnoldi | skipped_size_guard（restarted Arnoldi basis guard rows<=12000; rows=189924） | — | — | — | — | — | — |
| `turon_m` | RealSchur | skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=577138012416 bytes); guarded at r...） | — | — | — | — | — | — |
| `twotone` | Lanczos | not_applicable（Lanczos requires a square real symmetric matrix） | — | — | — | — | — | — |
| `twotone` | Arnoldi | skipped_size_guard（Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=120750） | — | — | — | — | — | — |
| `twotone` | ShiftInvert | not_applicable（shift-invert Lanczos requires a square real symmetric matrix） | — | — | — | — | — | — |
| `twotone` | Generalized | not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A） | — | — | — | — | — | — |
| `twotone` | RestartedArnoldi | skipped_size_guard（restarted Arnoldi basis guard rows<=12000; rows=120750） | — | — | — | — | — | — |
| `twotone` | RealSchur | skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=233289000000 bytes); guarded at r...） | — | — | — | — | — | — |
| `image_interp` | Lanczos | not_applicable（Lanczos requires a square real symmetric matrix） | — | — | — | — | — | — |
| `image_interp` | Arnoldi | not_applicable（Arnoldi requires a square matrix） | — | — | — | — | — | — |
| `image_interp` | ShiftInvert | not_applicable（shift-invert Lanczos requires a square real symmetric matrix） | — | — | — | — | — | — |
| `image_interp` | Generalized | not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A） | — | — | — | — | — | — |
| `image_interp` | RestartedArnoldi | not_applicable（restarted Arnoldi requires a square matrix） | — | — | — | — | — | — |
| `image_interp` | RealSchur | not_applicable（real Schur requires a square matrix） | — | — | — | — | — | — |
| `bcsstk03` | Lanczos | ok | 20.12 | — | 3/3 | 0.00416 | 340.3 KiB |  |
| `bcsstk03` | Arnoldi | ok | 188.96 | — | 3/3 | 2.681e-04 | 753.8 KiB |  |
| `bcsstk03` | ShiftInvert | ok | 4.096 | 1 | 2/2 | 1.893e-05 | 175.3 KiB | sigma=0 |
| `bcsstk03` | Generalized | ok | 21.13 | 1 | 2/2 | 2.439e-05 | 343.4 KiB | diagonal SPD M = diag(\|A_ii\|) derived from A (supplemental M; A is real SuiteSparse) |
| `bcsstk03` | RestartedArnoldi | ok | 0.728 | 12 / 0 / 1 | 2/2 | 1.332e-04 | 24.4 KiB |  |
| `bcsstk03` | RealSchur | not_converged | 43.96 | — | 否 | 3.291e-04 | 308.5 KiB |  |
| `bcsstk03` | RealSchur reorder | skipped | — | — | — | — | — | — |
| `laser` | Lanczos | not_converged | 247.01 | — | 0/3 | 0.00253 | 2.58 MiB |  |
| `laser` | Arnoldi | not_converged | 2055.39 | — | 0/3 | 0.00253 | 2.94 MiB |  |
| `laser` | ShiftInvert | failed（NotConverged） | — | — | — | — | — | — |
| `laser` | Generalized | not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A） | — | — | — | — | — | — |
| `laser` | RestartedArnoldi | failed（NotConverged） | — | — | — | — | — | — |
| `laser` | RealSchur | skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=144192064 bytes); guarded at rows...） | — | — | — | — | — | — |
| `gre_1107` | Lanczos | not_applicable（Lanczos requires a square real symmetric matrix） | — | — | — | — | — | — |
| `gre_1107` | Arnoldi | not_converged | 3392.82 | — | 0/3 | 0.00107 | 1.50 MiB |  |
| `gre_1107` | ShiftInvert | not_applicable（shift-invert Lanczos requires a square real symmetric matrix） | — | — | — | — | — | — |
| `gre_1107` | Generalized | not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A） | — | — | — | — | — | — |
| `gre_1107` | RestartedArnoldi | failed（NotConverged） | — | — | — | — | — | — |
| `gre_1107` | RealSchur | skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=19607184 bytes); guarded at rows<...） | — | — | — | — | — | — |
| `well1033` | Lanczos | not_applicable（Lanczos requires a square real symmetric matrix） | — | — | — | — | — | — |
| `well1033` | Arnoldi | not_applicable（Arnoldi requires a square matrix） | — | — | — | — | — | — |
| `well1033` | ShiftInvert | not_applicable（shift-invert Lanczos requires a square real symmetric matrix） | — | — | — | — | — | — |
| `well1033` | Generalized | not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A） | — | — | — | — | — | — |
| `well1033` | RestartedArnoldi | not_applicable（restarted Arnoldi requires a square matrix） | — | — | — | — | — | — |
| `well1033` | RealSchur | not_applicable（real Schur requires a square matrix） | — | — | — | — | — | — |
| `cfd2` | Lanczos | skipped_size_guard（Lanczos full-reorthogonalization basis guard rows<=12000 (A0 environment); rows=123440） | — | — | — | — | — | — |
| `cfd2` | Arnoldi | skipped_size_guard（Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=123440） | — | — | — | — | — | — |
| `cfd2` | ShiftInvert | skipped_size_guard（shift-invert sparse LU factorization guard rows<=4000 (A0 environment); rows=123440） | — | — | — | — | — | — |
| `cfd2` | Generalized | skipped_size_guard（generalized Lanczos deflated basis guard rows<=12000; rows=123440） | — | — | — | — | — | — |
| `cfd2` | RestartedArnoldi | skipped_size_guard（restarted Arnoldi basis guard rows<=12000; rows=123440） | — | — | — | — | — | — |
| `cfd2` | RealSchur | skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=243798937600 bytes); guarded at r...） | — | — | — | — | — | — |
| `G3_circuit` | Lanczos | skipped_size_guard（Lanczos full-reorthogonalization basis guard rows<=12000 (A0 environment); rows=1585478） | — | — | — | — | — | — |
| `G3_circuit` | Arnoldi | skipped_size_guard（Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=1585478） | — | — | — | — | — | — |
| `G3_circuit` | ShiftInvert | skipped_size_guard（shift-invert sparse LU factorization guard rows<=4000 (A0 environment); rows=1585478） | — | — | — | — | — | — |
| `G3_circuit` | Generalized | skipped_size_guard（generalized Lanczos deflated basis guard rows<=12000; rows=1585478） | — | — | — | — | — | — |
| `G3_circuit` | RestartedArnoldi | skipped_size_guard（restarted Arnoldi basis guard rows<=12000; rows=1585478） | — | — | — | — | — | — |
| `G3_circuit` | RealSchur | skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=40219847815744 bytes); guarded at...） | — | — | — | — | — | — |
| `ASIC_100k` | Lanczos | not_applicable（Lanczos requires a square real symmetric matrix） | — | — | — | — | — | — |
| `ASIC_100k` | Arnoldi | skipped_size_guard（Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=99340） | — | — | — | — | — | — |
| `ASIC_100k` | ShiftInvert | not_applicable（shift-invert Lanczos requires a square real symmetric matrix） | — | — | — | — | — | — |
| `ASIC_100k` | Generalized | not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A） | — | — | — | — | — | — |
| `ASIC_100k` | RestartedArnoldi | skipped_size_guard（restarted Arnoldi basis guard rows<=12000; rows=99340） | — | — | — | — | — | — |
| `ASIC_100k` | RealSchur | skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=157894969600 bytes); guarded at r...） | — | — | — | — | — | — |
| `adder_dcop_03` | Lanczos | not_applicable（Lanczos requires a square real symmetric matrix） | — | — | — | — | — | — |
| `adder_dcop_03` | Arnoldi | ok | 2096.07 | — | 3/3 | 1.561e-15 | 2.03 MiB |  |
| `adder_dcop_03` | ShiftInvert | not_applicable（shift-invert Lanczos requires a square real symmetric matrix） | — | — | — | — | — | — |
| `adder_dcop_03` | Generalized | not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A） | — | — | — | — | — | — |
| `adder_dcop_03` | RestartedArnoldi | ok | 24.52 | 12 / 0 / 1 | 2/2 | 4.380e-08 | 244.1 KiB |  |
| `adder_dcop_03` | RealSchur | skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=52591504 bytes); guarded at rows<...） | — | — | — | — | — | — |
| `fv1` | Lanczos | not_converged | 3368.03 | — | 0/3 | 0.0123 | 7.71 MiB |  |
| `fv1` | Arnoldi | not_converged | 3744.92 | — | 0/3 | 0.0123 | 7.98 MiB |  |
| `fv1` | ShiftInvert | skipped_size_guard（shift-invert sparse LU factorization guard rows<=4000 (A0 environment); rows=9604） | — | — | — | — | — | — |
| `fv1` | Generalized | failed（NotConverged） | — | — | — | — | — | — |
| `fv1` | RestartedArnoldi | failed（NotConverged） | — | — | — | — | — | — |
| `fv1` | RealSchur | skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=1475789056 bytes); guarded at row...） | — | — | — | — | — | — |
| `ct20stif` | Lanczos | skipped_size_guard（Lanczos full-reorthogonalization basis guard rows<=12000 (A0 environment); rows=52329） | — | — | — | — | — | — |
| `ct20stif` | Arnoldi | skipped_size_guard（Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=52329） | — | — | — | — | — | — |
| `ct20stif` | ShiftInvert | skipped_size_guard（shift-invert sparse LU factorization guard rows<=4000 (A0 environment); rows=52329） | — | — | — | — | — | — |
| `ct20stif` | Generalized | skipped_size_guard（generalized Lanczos deflated basis guard rows<=12000; rows=52329） | — | — | — | — | — | — |
| `ct20stif` | RestartedArnoldi | skipped_size_guard（restarted Arnoldi basis guard rows<=12000; rows=52329） | — | — | — | — | — | — |
| `ct20stif` | RealSchur | skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=43813187856 bytes); guarded at ro...） | — | — | — | — | — | — |
| `bcsstk19` | Lanczos | ok | 354.98 | — | 3/3 | 5.64 | 1022.6 KiB |  |
| `bcsstk19` | Arnoldi | ok | 2793.09 | — | 3/3 | 0.8 | 1.27 MiB |  |
| `bcsstk19` | ShiftInvert | ok | 238.93 | 1 | 2/2 | 105 | 6.61 MiB | sigma=0 |
| `bcsstk19` | Generalized | ok | 276.01 | 1 | 2/2 | 0.19 | 916.9 KiB | diagonal SPD M = diag(\|A_ii\|) derived from A (supplemental M; A is real SuiteSparse) |
| `bcsstk19` | RestartedArnoldi | failed（NotConverged） | — | — | — | — | — | — |
| `bcsstk19` | RealSchur | skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=10679824 bytes); guarded at rows<...） | — | — | — | — | — | — |
| `synth_spd_tridiag_scaled` | Lanczos | ok | 570.63 | — | 3/3 | 9.486e-08 | 2.02 MiB |  |
| `synth_spd_tridiag_scaled` | Arnoldi | ok | 2926.39 | — | 3/3 | 1.357e-08 | 2.21 MiB |  |
| `synth_spd_tridiag_scaled` | ShiftInvert | ok | 128.89 | 1 | 2/2 | 4.504e-08 | 1.37 MiB | sigma=0 |
| `synth_spd_tridiag_scaled` | Generalized | failed（NotConverged） | — | — | — | — | — | — |
| `synth_spd_tridiag_scaled` | RestartedArnoldi | ok | 131.94 | 72 / 5 / 6 | 2/2 | 1.65 | 307.8 KiB |  |
| `synth_spd_tridiag_scaled` | RealSchur | skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=67108864 bytes); guarded at rows<...） | — | — | — | — | — | — |
| `synth_block4_spd` | Lanczos | ok | 645.41 | — | 3/3 | 2.149e-07 | 1.05 MiB |  |
| `synth_block4_spd` | Arnoldi | not_converged | 2492.71 | — | 1/3 | 1.578e-05 | 1.43 MiB |  |
| `synth_block4_spd` | ShiftInvert | ok | 89.14 | 1 | 2/2 | 1.163e-08 | 703.3 KiB | sigma=0 |
| `synth_block4_spd` | Generalized | ok | 354.92 | 1 | 2/2 | 1.356e-10 | 1.06 MiB | diagonal SPD M = diag(\|A_ii\|) derived from A (supplemental M; A is real SuiteSparse) |
| `synth_block4_spd` | RestartedArnoldi | failed（NotConverged） | — | — | — | — | — | — |
| `synth_block4_spd` | RealSchur | skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=16777216 bytes); guarded at rows<...） | — | — | — | — | — | — |

### 5.3 排序：RCM / 最小度 / AMD / COLAMD

排序是结构置换，不改数值解；下表报告耗时、带宽变化与符号 Cholesky 填充（`fill_in_analysis` 实测），结构排序不定义后验数值残差。

| 矩阵 | 方法 | 状态 | 耗时 ms | 带宽 before → after（降幅） | 符号 factor_nnz / fill_nnz / fill_ratio | 峰值堆增量 |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| `thermomech_dM` | RCM | ok | 595.44 | 204,276 → 253（99.9%） | skipped_size_guard（fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=204316, nnz=1423116); large symbolic...） | 16.42 MiB |
| `thermomech_dM` | MinimumDegree | skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=204316） | — | — | — | — |
| `thermomech_dM` | AMD | skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=204316） | — | — | — | — |
| `thermomech_dM` | COLAMD | skipped_size_guard（COLAMD ordering guard rows<=4000; rows=204316） | — | — | — | — |
| `turon_m` | RCM | ok | 555.54 | 185,352 → 4,353（97.7%） | skipped_size_guard（fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=189924, nnz=1690876); large symbolic...） | 19.83 MiB |
| `turon_m` | MinimumDegree | skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=189924） | — | — | — | — |
| `turon_m` | AMD | skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=189924） | — | — | — | — |
| `turon_m` | COLAMD | skipped_size_guard（COLAMD ordering guard rows<=4000; rows=189924） | — | — | — | — |
| `twotone` | RCM | ok | 532.99 | 21,749 → 48,924（-124.9%） | skipped_size_guard（fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=120750, nnz=1224224); large symbolic...） | 16.37 MiB |
| `twotone` | MinimumDegree | skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=120750） | — | — | — | — |
| `twotone` | AMD | skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=120750） | — | — | — | — |
| `twotone` | COLAMD | skipped_size_guard（COLAMD ordering guard rows<=4000; rows=120750） | — | — | — | — |
| `image_interp` | — | not_applicable（ordering requires a square matrix） | — | — | — | — |
| `bcsstk03` | RCM | ok | 0.026 | 7 → 3（57.1%） | 384 / 8 / 0.0213 | 9.2 KiB |
| `bcsstk03` | MinimumDegree | ok | 0.059 | 7 → 7（0.0%） | 384 / 8 / 0.0213 | 9.3 KiB |
| `bcsstk03` | AMD | ok | 0.112 | 7 → 7（0.0%） | 384 / 8 / 0.0213 | 15.7 KiB |
| `bcsstk03` | COLAMD | ok | 0.194 | 7 → 9（-28.6%） | 384 / 8 / 0.0213 | 26.6 KiB |
| `laser` | RCM | ok | 4.458 | 2,002 → 4（99.8%） | 8,001 / 3,001 / 0.6 | 262.8 KiB |
| `laser` | MinimumDegree | ok | 58.88 | 2,002 → 3,000（-49.9%） | 8,001 / 3,001 / 0.6 | 246.3 KiB |
| `laser` | AMD | ok | 141.00 | 2,002 → 3,000（-49.9%） | 8,001 / 3,001 / 0.6 | 484.1 KiB |
| `laser` | COLAMD | ok | 442.68 | 2,002 → 1,999（0.1%） | 8,002 / 3,002 / 0.6 | 612.8 KiB |
| `gre_1107` | RCM | ok | 2.119 | 613 → 114（81.4%） | 85,764 / 80,100 / 14.1 | 119.8 KiB |
| `gre_1107` | MinimumDegree | ok | 547.94 | 613 → 1,051（-71.5%） | 67,220 / 61,556 / 10.9 | 441.2 KiB |
| `gre_1107` | AMD | ok | 126.61 | 613 → 1,066（-73.9%） | 89,792 / 84,128 / 14.9 | 210.4 KiB |
| `gre_1107` | COLAMD | ok | 84.92 | 613 → 1,083（-76.7%） | 176,583 / 170,919 / 30.2 | 402.9 KiB |
| `well1033` | — | not_applicable（ordering requires a square matrix） | — | — | — | — |
| `cfd2` | RCM | ok | 641.10 | 4,501 → 3,886（13.7%） | skipped_size_guard（fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=123440, nnz=3087898); large symbolic...） | 21.12 MiB |
| `cfd2` | MinimumDegree | skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=123440） | — | — | — | — |
| `cfd2` | AMD | skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=123440） | — | — | — | — |
| `cfd2` | COLAMD | skipped_size_guard（COLAMD ordering guard rows<=4000; rows=123440） | — | — | — | — |
| `G3_circuit` | RCM | ok | 3682.99 | 947,128 → 5,093（99.5%） | skipped_size_guard（fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=1585478, nnz=7660826); large symboli...） | 134.28 MiB |
| `G3_circuit` | MinimumDegree | skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=1585478） | — | — | — | — |
| `G3_circuit` | AMD | skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=1585478） | — | — | — | — |
| `G3_circuit` | COLAMD | skipped_size_guard（COLAMD ordering guard rows<=4000; rows=1585478） | — | — | — | — |
| `ASIC_100k` | RCM | ok | 26424.95 | 99,106 → 99,183（-0.1%） | skipped_size_guard（fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=99340, nnz=954163); large symbolic f...） | 10.57 MiB |
| `ASIC_100k` | MinimumDegree | skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=99340） | — | — | — | — |
| `ASIC_100k` | AMD | skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=99340） | — | — | — | — |
| `ASIC_100k` | COLAMD | skipped_size_guard（COLAMD ordering guard rows<=4000; rows=99340） | — | — | — | — |
| `adder_dcop_03` | RCM | ok | 7.744 | 1,801 → 1,083（39.9%） | 439,428 / 431,285 / 53 | 174.9 KiB |
| `adder_dcop_03` | MinimumDegree | ok | 83.25 | 1,801 → 1,805（-0.2%） | 11,743 / 3,600 / 0.442 | 176.3 KiB |
| `adder_dcop_03` | AMD | ok | 364.00 | 1,801 → 1,802（-0.1%） | 12,240 / 4,097 / 0.503 | 299.7 KiB |
| `adder_dcop_03` | COLAMD | ok | 10824.86 | 1,801 → 1,804（-0.2%） | 73,083 / 64,940 / 7.97 | 17.15 MiB |
| `fv1` | RCM | ok | 19.27 | 99 → 195（-97.0%） | 1,240,922 / 1,193,488 / 25.2 | 897.8 KiB |
| `fv1` | MinimumDegree | skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=9604） | — | — | — | — |
| `fv1` | AMD | skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=9604） | — | — | — | — |
| `fv1` | COLAMD | skipped_size_guard（COLAMD ordering guard rows<=4000; rows=9604） | — | — | — | — |
| `ct20stif` | RCM | ok | 709.29 | 49,323 → 6,717（86.4%） | skipped_size_guard（fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=52329, nnz=2698463); large symbolic ...） | 16.52 MiB |
| `ct20stif` | MinimumDegree | skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=52329） | — | — | — | — |
| `ct20stif` | AMD | skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=52329） | — | — | — | — |
| `ct20stif` | COLAMD | skipped_size_guard（COLAMD ordering guard rows<=4000; rows=52329） | — | — | — | — |
| `bcsstk19` | RCM | ok | 1.473 | 567 → 22（96.1%） | 9,738 / 5,903 / 1.54 | 78.3 KiB |
| `bcsstk19` | MinimumDegree | ok | 18.57 | 567 → 735（-29.6%） | 8,394 / 4,559 / 1.19 | 75.4 KiB |
| `bcsstk19` | AMD | ok | 25.18 | 567 → 743（-31.0%） | 12,129 / 8,294 / 2.16 | 130.3 KiB |
| `bcsstk19` | COLAMD | ok | 52.91 | 567 → 655（-15.5%） | 17,428 / 13,593 / 3.54 | 340.0 KiB |
| `synth_spd_tridiag_scaled` | RCM | ok | 2.846 | 1 → 1（0.0%） | 4,095 / 0 / 0 | 166.2 KiB |
| `synth_spd_tridiag_scaled` | MinimumDegree | ok | 29.90 | 1 → 1（0.0%） | 4,095 / 0 / 0 | 162.3 KiB |
| `synth_spd_tridiag_scaled` | AMD | ok | 61.07 | 1 → 1（0.0%） | 4,095 / 0 / 0 | 244.6 KiB |
| `synth_spd_tridiag_scaled` | COLAMD | ok | 150.99 | 1 → 1（0.0%） | 4,095 / 0 / 0 | 384.1 KiB |
| `synth_block4_spd` | RCM | ok | 2.540 | 3 → 3（0.0%） | 2,560 / 0 / 0 | 79.1 KiB |
| `synth_block4_spd` | MinimumDegree | ok | 7.720 | 3 → 3（0.0%） | 2,560 / 0 / 0 | 81.3 KiB |
| `synth_block4_spd` | AMD | ok | 13.08 | 3 → 3（0.0%） | 2,560 / 0 / 0 | 126.6 KiB |
| `synth_block4_spd` | COLAMD | ok | 10.99 | 3 → 3（0.0%） | 2,560 / 0 / 0 | 188.1 KiB |

## 6. 同机 SciPy / SuiteSparse 对比（实测）

SciPy 侧使用同一 `.mtx`、同一向量公式、同一容差/预算（如可行）；SciPy 不提供 SELL、flexible GMRES、稀疏 Cholesky/LDLT（本机未安装 scikit-sparse），这些项明确标注 `not_available`，不写入虚假数字。SuiteSparse 外部库未安装（SciPy 自带 SuperLU）。

### 6.1 SpMV 与 SpGEMM

| 矩阵 | MoonBit CSR ms | SciPy CSR ms | M/S CSR | MoonBit SELLσ2 标量/SIMD ms | SciPy BSR2 ms | SciPy LIL ms | SciPy DIA ms | MoonBit SpGEMM ms | SciPy SpGEMM ms | M/S SpGEMM |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `thermomech_dM` | 2.992 | 1.272 | 2.35x | 2.919 / 2.583 | 3.025 | 79.33 | skipped_size_guard（DIA span=408553 x min_dim=204316 estimates 83473914748 cells > 20000000 guard; offsets=[-204276,204276]） | 3587.09 | 506.31 | 7.08x |
| `turon_m` | 3.490 | 1.586 | 2.20x | 2.653 / 2.594 | 4.637 | 105.80 | skipped_size_guard（DIA span=370705 x min_dim=189924 estimates 70405776420 cells > 20000000 guard; offsets=[-185352,185352]） | 2730.53 | 276.22 | 9.89x |
| `twotone` | 2.358 | 0.673 | 3.50x | 2.201 / 2.152 | 3.750 | 14.46 | skipped_size_guard（DIA span=43325 x min_dim=120750 estimates 5231493750 cells > 20000000 guard; offsets=[-21749,21575]） | 1951.02 | 614.19 | 3.18x |
| `image_interp` | 1.753 | 0.739 | 2.37x | 1.991 / 1.872 | 1.512 | 56.46 | skipped_size_guard（DIA span=120401 x min_dim=120000 estimates 14448120000 cells > 20000000 guard; offsets=[-120000,400]） | 3577.73 | 83.82 | 42.68x |
| `bcsstk03` | 0.0012 | 0.0029 | 0.41x | 0.0009 / 0.0009 | 0.0035 | 0.018 | 0.0030 | 0.011 | 0.028 | 0.39x |
| `laser` | 0.017 | 0.0063 | 2.71x | 0.015 / 0.014 | 0.014 | 0.057 | 0.0071 | 0.337 | 0.077 | 4.40x |
| `gre_1107` | 0.011 | 0.0047 | 2.24x | 0.0077 / 0.0072 | — | 0.038 | 0.136 | 0.310 | 0.080 | 3.86x |
| `well1033` | 0.0094 | 0.0047 | 2.00x | 0.0063 / 0.0061 | — | 0.036 | 0.107 | 2.178 | 0.911 | 2.39x |
| `cfd2` | 5.462 | 1.786 | 3.06x | 4.418 / 3.767 | 4.628 | 129.72 | skipped_size_guard（DIA span=9003 x min_dim=123440 estimates 1111330320 cells > 20000000 guard; offsets=[-4501,4501]） | 2317.22 | 904.48 | 2.56x |
| `G3_circuit` | 106.38 | 8.970 | 11.86x | 114.56 / 111.78 | 21.00 | skipped_size_guard（LIL guard rows<=300000 and nnz<=4000000; rows=1585478, nnz=7660826） | skipped_size_guard（DIA span=1894257 x min_dim=1585478 estimates 3003302799846 cells > 20000000 guard; offsets=[-947128,947128]） | — | 120.72 | — |
| `ASIC_100k` | 1.776 | 0.607 | 2.93x | 1.678 / 1.424 | 2.021 | 10.61 | skipped_size_guard（DIA span=198213 x min_dim=99340 estimates 19690479420 cells > 20000000 guard; offsets=[-99106,99106]） | — | — | — |
| `adder_dcop_03` | 0.021 | 0.0088 | 2.33x | 0.016 / 0.015 | — | 0.064 | 1.677 | 14.96 | 6.991 | 2.14x |
| `fv1` | 0.177 | 0.032 | 5.51x | 0.114 / 0.096 | 0.138 | 0.395 | 0.033 | 3.540 | 1.410 | 2.51x |
| `ct20stif` | 4.796 | 1.631 | 2.94x | 3.065 / 2.799 | — | 110.37 | skipped_size_guard（DIA span=98647 x min_dim=52329 estimates 5162098863 cells > 20000000 guard; offsets=[-49323,49323]） | — | — | — |
| `bcsstk19` | 0.011 | 0.0055 | 2.10x | 0.0076 / 0.0074 | — | 0.039 | 0.093 | 0.311 | 0.121 | 2.56x |
| `synth_spd_tridiag_scaled` | 0.011 | 0.0053 | 2.13x | 0.010 / 0.0095 | 0.012 | 0.045 | 0.0052 | 0.165 | 0.057 | 2.91x |
| `synth_block4_spd` | 0.0075 | 0.0044 | 1.69x | 0.0061 / 0.0058 | 0.0060 | 0.033 | 0.0051 | 0.065 | 0.050 | 1.31x |

### 6.2 迭代求解器对比（PCG / GMRES / BiCGSTAB；SciPy 无公开 FGMRES）

| 矩阵 | 求解器 | MoonBit 状态 / iters / ms / rel | SciPy 状态 / iters / ms / rel | M/S 时间比 |
| --- | --- | --- | --- | ---: |
| `thermomech_dM` | PCG | ok / 17 / 646.80 / 8.094e-09 | ok / 17 / 300.53 / 8.094e-09 | 2.15x |
| `thermomech_dM` | GMRES | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD uses PCG） | — |
| `thermomech_dM` | BiCGSTAB | ok / 49 / 3824.47 / 5.665e-09 | ok / 54 / 1745.85 / 5.560e-09 | 2.19x |
| `thermomech_dM` | FGMRES | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |
| `turon_m` | PCG | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | not_applicable（PCG scoped to manifest SPD matrices; non-SPD uses GMRES/BiCGSTAB） | — |
| `turon_m` | GMRES | not_converged / 300 / 25042.56 / 0.46 | not_converged / 300 / 14941.47 / 0.46 | 1.68x |
| `turon_m` | BiCGSTAB | not_converged / 200 / 9668.36 / 0.85 | not_converged / 200 / 5981.69 / 0.58 | 1.62x |
| `turon_m` | FGMRES | not_converged / 300 / 41047.88 / 0.46 | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |
| `twotone` | PCG | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | not_applicable（PCG scoped to manifest SPD matrices; non-SPD uses GMRES/BiCGSTAB） | — |
| `twotone` | GMRES | not_converged / 300 / 15793.16 / 1 | not_converged / 300 / 7719.73 / 1 | 2.05x |
| `twotone` | BiCGSTAB | not_converged / 200 / 10534.41 / 64 | not_converged / 200 / 3249.26 / 33 | 3.24x |
| `twotone` | FGMRES | not_converged / 300 / 23914.75 / 1 | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |
| `image_interp` | PCG | not_applicable（PCG requires a square matrix） | not_applicable（rectangular matrix） | — |
| `image_interp` | GMRES | not_applicable（GMRES requires a square matrix） | not_applicable（rectangular matrix） | — |
| `image_interp` | BiCGSTAB | not_applicable（BiCGSTAB requires a square matrix） | not_applicable（rectangular matrix） | — |
| `image_interp` | FGMRES | not_applicable（FGMRES requires a square matrix） | not_applicable（rectangular matrix） | — |
| `bcsstk03` | PCG | ok / 181 / 0.395 / 6.130e-09 | ok / 180 / 2.250 / 5.167e-09 | 0.18x |
| `bcsstk03` | GMRES | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD uses PCG） | — |
| `bcsstk03` | BiCGSTAB | numerical_breakdown / 292 / 1.343 / 0.34 | not_converged / 300 / 6.995 / 0.27 | 0.19x |
| `bcsstk03` | FGMRES | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |
| `laser` | PCG | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | not_applicable（PCG scoped to manifest SPD matrices; non-SPD uses GMRES/BiCGSTAB） | — |
| `laser` | GMRES | failed / 0 / 0.095 / 1 | not_converged / 300 / 34.24 / 0.022 | 0.00x |
| `laser` | BiCGSTAB | structural_singular / 0 / 0.092 / 0 | not_converged / 300 / 12.12 / 1.1e+03 | 0.01x |
| `laser` | FGMRES | failed / 0 / 0.097 / 0 | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |
| `gre_1107` | PCG | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | not_applicable（PCG scoped to manifest SPD matrices; non-SPD uses GMRES/BiCGSTAB） | — |
| `gre_1107` | GMRES | not_converged / 300 / 16.33 / 0.88 | not_converged / 300 / 29.90 / 0.88 | 0.55x |
| `gre_1107` | BiCGSTAB | not_converged / 300 / 13.75 / 11 | not_converged / 62 / 1.909 / 5.2 | 7.20x |
| `gre_1107` | FGMRES | not_converged / 300 / 28.13 / 0.88 | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |
| `well1033` | PCG | not_applicable（PCG requires a square matrix） | not_applicable（rectangular matrix） | — |
| `well1033` | GMRES | not_applicable（GMRES requires a square matrix） | not_applicable（rectangular matrix） | — |
| `well1033` | BiCGSTAB | not_applicable（BiCGSTAB requires a square matrix） | not_applicable（rectangular matrix） | — |
| `well1033` | FGMRES | not_applicable（FGMRES requires a square matrix） | not_applicable（rectangular matrix） | — |
| `cfd2` | PCG | not_converged / 1,000 / 39373.21 / 0.021 | not_converged / 1,000 / 14574.43 / 0.021 | 2.70x |
| `cfd2` | GMRES | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD uses PCG） | — |
| `cfd2` | BiCGSTAB | not_converged / 200 / 21355.54 / 0.011 | not_converged / 200 / 5904.75 / 0.014 | 3.62x |
| `cfd2` | FGMRES | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |
| `G3_circuit` | PCG | not_converged / 200 / 41095.30 / 0.09 | not_converged / 200 / 19808.00 / 0.09 | 2.07x |
| `G3_circuit` | GMRES | skipped_size_guard（GMRES Arnoldi basis/orthogonalization size guard rows<=250000 (A0 large-matrix budget); rows=1585478） | skipped_size_guard（GMRES size guard rows<=250000; rows=1585478） | — |
| `G3_circuit` | BiCGSTAB | not_converged / 50 / 23400.67 / 0.16 | not_converged / 50 / 9156.17 / 0.15 | 2.56x |
| `G3_circuit` | FGMRES | skipped_size_guard（FGMRES dual-basis (V_m and Z_m) size guard rows<=250000 (A0 large-matrix budget); rows=1585478） | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |
| `ASIC_100k` | PCG | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | not_applicable（PCG scoped to manifest SPD matrices; non-SPD uses GMRES/BiCGSTAB） | — |
| `ASIC_100k` | GMRES | not_converged / 300 / 13184.71 / 0.57 | not_converged / 300 / 6994.17 / 0.57 | 1.89x |
| `ASIC_100k` | BiCGSTAB | not_converged / 200 / 9061.83 / 3.7 | not_converged / 200 / 3193.31 / 10 | 2.84x |
| `ASIC_100k` | FGMRES | not_converged / 300 / 22014.98 / 0.57 | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |
| `adder_dcop_03` | PCG | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | not_applicable（PCG scoped to manifest SPD matrices; non-SPD uses GMRES/BiCGSTAB） | — |
| `adder_dcop_03` | GMRES | not_converged / 300 / 270.24 / 0.44 | not_converged / 300 / 32.76 / 0.42 | 8.25x |
| `adder_dcop_03` | BiCGSTAB | not_converged / 300 / 215.90 / 13 | not_converged / 300 / 167.80 / 25 | 1.29x |
| `adder_dcop_03` | FGMRES | not_converged / 300 / 391.94 / 0.44 | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |
| `fv1` | PCG | ok / 18 / 4.551 / 5.276e-09 | ok / 18 / 1.098 / 5.276e-09 | 4.14x |
| `fv1` | GMRES | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD uses PCG） | — |
| `fv1` | BiCGSTAB | ok / 12 / 6.866 / 8.487e-09 | ok / 11 / 1.364 / 8.487e-09 | 5.03x |
| `fv1` | FGMRES | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |
| `ct20stif` | PCG | not_converged / 1,000 / 30572.21 / 24 | not_converged / 1,000 / 13098.68 / 28 | 2.33x |
| `ct20stif` | GMRES | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD uses PCG） | — |
| `ct20stif` | BiCGSTAB | not_converged / 200 / 17787.87 / 0.84 | not_converged / 200 / 1012.41 / 0.9 | 17.57x |
| `ct20stif` | FGMRES | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |
| `bcsstk19` | PCG | not_converged / 3,000 / 52.20 / 0.58 | not_converged / 3,000 / 49.56 / 1 | 1.05x |
| `bcsstk19` | GMRES | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD uses PCG） | — |
| `bcsstk19` | BiCGSTAB | not_converged / 300 / 13.32 / 0.7 | not_converged / 300 / 9.927 / 0.65 | 1.34x |
| `bcsstk19` | FGMRES | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |
| `synth_spd_tridiag_scaled` | PCG | ok / 2,048 / 54.56 / 8.096e-14 | ok / 2,048 / 35.64 / 3.387e-14 | 1.53x |
| `synth_spd_tridiag_scaled` | GMRES | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD uses PCG） | — |
| `synth_spd_tridiag_scaled` | BiCGSTAB | not_converged / 300 / 17.65 / 0.39 | not_converged / 300 / 10.45 / 0.45 | 1.69x |
| `synth_spd_tridiag_scaled` | FGMRES | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |
| `synth_block4_spd` | PCG | ok / 8 / 0.173 / 1.767e-09 | ok / 8 / 0.146 / 1.767e-09 | 1.19x |
| `synth_block4_spd` | GMRES | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD uses PCG） | — |
| `synth_block4_spd` | BiCGSTAB | ok / 12 / 0.434 / 6.683e-09 | ok / 11 / 0.394 / 6.683e-09 | 1.10x |
| `synth_block4_spd` | FGMRES | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_available（scipy.sparse.linalg exposes no public flexible GMRES with per-step preconditioner; SciPy GMRES(m) entry is reported s...） | — |

### 6.3 直接法、特征值与排序对比

| 矩阵 | MoonBit 直接法 | SciPy splu | MoonBit Lanczos/Arnoldi/ShiftInv/Gen/RestArt/Schur ms | SciPy eigsh/eigs/eigsh-sigma/eigsh-M/schur ms | MoonBit RCM/最小度/AMD/COLAMD ms | SciPy RCM/COLAMD proxy ms |
| --- | --- | --- | --- | --- | --- | --- |
| `thermomech_dM` | Cholesky=skipped_size_guard/—; LDLT=skipped_size_guard/—; LU=skipped_size_guard/— | splu=skipped_size_guard/— | — | — | 595.44 | — |
| `turon_m` | Cholesky=not_applicable/—; LDLT=skipped_size_guard/—; LU=skipped_size_guard/— | splu=skipped_size_guard/— | — | — | 555.54 | — |
| `twotone` | Cholesky=not_applicable/—; LDLT=not_applicable/—; LU=skipped_size_guard/— | splu=skipped_size_guard/— | — | — | 532.99 | — |
| `image_interp` | Cholesky=not_applicable/—; LDLT=not_applicable/—; LU=not_applicable/— | splu=not_applicable/— | — | — | — | — |
| `bcsstk03` | Cholesky=ok/0.056; LDLT=ok/0.808; LU=ok/0.175 | splu=ok/2.431 | 20.12/188.96/4.096/21.13/0.728 | 2.665/1.728/0.840/3.191/1.728/3.591 | 0.026/0.059/0.112/0.194 | —/0.345/0.336 |
| `laser` | Cholesky=not_applicable/—; LDLT=skipped_size_guard/—; LU=failed/0.954 | splu=failed/— | — | — | 4.458/58.88/141.00/442.68 | — |
| `gre_1107` | Cholesky=not_applicable/—; LDLT=not_applicable/—; LU=ok/47.38 | splu=ok/4.322 | — | 8.012/8.012 | 2.119/547.94/126.61/84.92 | —/4.129/16.66 |
| `well1033` | Cholesky=not_applicable/—; LDLT=not_applicable/—; LU=not_applicable/— | splu=not_applicable/— | — | — | — | — |
| `cfd2` | Cholesky=skipped_size_guard/—; LDLT=skipped_size_guard/—; LU=skipped_size_guard/— | splu=skipped_size_guard/— | — | — | 641.10 | — |
| `G3_circuit` | Cholesky=skipped_size_guard/—; LDLT=skipped_size_guard/—; LU=skipped_size_guard/— | splu=skipped_size_guard/— | — | — | 3682.99 | — |
| `ASIC_100k` | Cholesky=not_applicable/—; LDLT=not_applicable/—; LU=skipped_size_guard/— | splu=skipped_size_guard/— | — | — | 26424.95 | — |
| `adder_dcop_03` | Cholesky=not_applicable/—; LDLT=not_applicable/—; LU=ok/189.15 | splu=ok/16.62 | 2096.07/24.52 | 8.603/8.603 | 7.744/83.25/364.00/10824.86 | —/13.74/15.56 |
| `fv1` | Cholesky=ok/991.40; LDLT=skipped_size_guard/—; LU=skipped_size_guard/— | splu=skipped_size_guard/— | — | — | 19.27 | — |
| `ct20stif` | Cholesky=skipped_size_guard/—; LDLT=skipped_size_guard/—; LU=skipped_size_guard/— | splu=skipped_size_guard/— | — | — | 709.29 | — |
| `bcsstk19` | Cholesky=ok/59.01; LDLT=ok/3040.18; LU=ok/160.36 | splu=ok/1.505 | 354.98/2793.09/238.93/276.01 | 1.204/1.315/2.670/3.524/1.315 | 1.473/18.57/25.18/52.91 | —/1.354/2.626 |
| `synth_spd_tridiag_scaled` | Cholesky=ok/4.556; LDLT=skipped_size_guard/—; LU=ok/12.33 | splu=ok/0.972 | 570.63/2926.39/128.89/131.94 | 2.414/3.252/2.017/3.252 | 2.846/29.90/61.07/150.99 | —/0.872/0.679 |
| `synth_block4_spd` | Cholesky=ok/2.760; LDLT=ok/5609.72; LU=ok/6.796 | splu=ok/0.658 | 645.41/89.14/354.92 | 4.431/5.438/4.382/7.565/5.438 | 2.540/7.720/13.08/10.99 | —/0.484/0.415 |

## 7. 端到端导入→求解→导出延迟、堆分配与进程峰值内存

### 7.1 端到端延迟（阶跃实测：import + solve + export）

| 矩阵 | MoonBit import / solve / export / 合计 ms | MoonBit 方法/状态 | SciPy import / solve / export / 合计 ms | SciPy 方法/状态 | M/S 合计比 |
| --- | ---: | --- | ---: | --- | ---: |
| `thermomech_dM` | import 1017.04 / solve 5694.13 / export 4728.55 / 11439.72 | GMRES / ok | 61.58 / 307.85 / 508.87 / 878.30 | CG + Jacobi (tol=1e-8, maxiter=200) / ok | 13.02x |
| `turon_m` | import 1080.03 / solve 4095.18 / export 758.24 / 5933.45 | solve / failed | 58.63 / 14931.20 / 433.99 / 15423.82 | GMRES(32) (tol=1e-8, maxiter=200 inner iterations) / ok | 0.38x |
| `twotone` | import 1293.86 / solve 10512.82 / export 8542.11 / 20348.79 | solve / failed | 41.81 / 9351.86 / 277.92 / 9671.60 | GMRES(32) (tol=1e-8, maxiter=200 inner iterations) / ok | 2.10x |
| `image_interp` | not_applicable（end-to-end solver pipeline scoped to square linear systems; rectangular matrix has no square solve facade path） | — | not_applicable（end-to-end solver pipeline scoped to square linear systems） | — | — |
| `bcsstk03` | import 2.588 / solve 0.327 / export 4.202 / 7.118 | Cholesky / ok | 14.05 / 10.91 / 3.467 / 28.42 | CG + Jacobi (tol=1e-8, maxiter=200) / ok | 0.25x |
| `laser` | import 7.332 / solve 0.462 / export 38.94 / 46.74 | solve / failed | 19.56 / 360.17 / 16.98 / 396.71 | GMRES(32) (tol=1e-8, maxiter=200 inner iterations) / ok | 0.12x |
| `gre_1107` | import 7.604 / solve 90.88 / export 24.31 / 122.79 | solve / failed | 4.160 / 351.74 / 4.571 / 360.47 | GMRES(32) (tol=1e-8, maxiter=200 inner iterations) / ok | 0.34x |
| `well1033` | not_applicable（end-to-end solver pipeline scoped to square linear systems; rectangular matrix has no square solve facade path） | — | not_applicable（end-to-end solver pipeline scoped to square linear systems） | — | — |
| `cfd2` | import 1915.46 / solve 15185.82 / export 10979.76 / 28081.04 | solve / failed | 82.05 / 3036.14 / 726.21 / 3844.40 | CG + Jacobi (tol=1e-8, maxiter=200) / ok | 7.30x |
| `G3_circuit` | import 19211.17 / solve 129812.65 / export 26527.51 / 175551.34 | solve / failed | 221.27 / 19260.56 / 1819.77 / 21301.59 | CG + Jacobi (tol=1e-8, maxiter=200) / ok | 8.24x |
| `ASIC_100k` | import 1079.39 / solve 9173.80 / export 3651.26 / 13904.44 | solve / failed | 43.44 / 8638.10 / 290.52 / 8972.06 | GMRES(32) (tol=1e-8, maxiter=200 inner iterations) / ok | 1.55x |
| `adder_dcop_03` | import 15.38 / solve 186.73 / export 50.84 / 252.95 | solve / failed | 4.947 / 3640.93 / 23.89 / 3669.77 | GMRES(32) (tol=1e-8, maxiter=200 inner iterations) / ok | 0.07x |
| `fv1` | import 51.49 / solve 41.49 / export 297.88 / 390.87 | PCG / ok | 8.507 / 2.510 / 19.72 / 30.74 | CG + Jacobi (tol=1e-8, maxiter=200) / ok | 12.72x |
| `ct20stif` | import 1642.16 / solve 9439.73 / export 9591.93 / 20673.82 | solve / failed | 74.50 / 545.21 / 74.05 / 693.76 | CG + Jacobi (tol=1e-8, maxiter=200) / ok | 29.80x |
| `bcsstk19` | import 6.466 / solve 71.36 / export 37.01 / 114.84 | solve / failed | 3.624 / 14.09 / 4.781 / 22.49 | CG + Jacobi (tol=1e-8, maxiter=200) / ok | 5.11x |
| `synth_spd_tridiag_scaled` | import 7.851 / solve 152.44 / export 36.87 / 197.16 | solve / failed | 3.744 / 14.40 / 3.579 / 21.72 | CG + Jacobi (tol=1e-8, maxiter=200) / ok | 9.08x |
| `synth_block4_spd` | import 6.370 / solve 1.333 / export 30.92 / 38.62 | PCG / ok | 4.651 / 0.828 / 4.488 / 9.967 | CG + Jacobi (tol=1e-8, maxiter=200) / ok | 3.88x |

### 7.2 堆分配次数/字节数与峰值内存（Native，按分配压力排序前 20 项）

| 矩阵/操作 | alloc calls | alloc bytes | 峰值堆增量 | 进程峰值 WS | 进程峰值 pagefile |
| --- | ---: | ---: | ---: | ---: | ---: |
| `G3_circuit` load | 111,180,518 | 4.32 GiB | 687.74 MiB | 838.75 MiB | 891.42 MiB |
| `cfd2` load | 39,135,872 | 1.62 GiB | 303.17 MiB | 350.87 MiB | 386.96 MiB |
| `ct20stif` load | 33,648,094 | 1.43 GiB | 281.10 MiB | 313.84 MiB | 354.74 MiB |
| `twotone` load | 28,489,656 | 1.10 GiB | 151.56 MiB | 167.65 MiB | 186.52 MiB |
| `ASIC_100k` load | 22,743,812 | 1.01 GiB | 121.36 MiB | 148.04 MiB | 149.29 MiB |
| `turon_m` load | 22,209,223 | 898.90 MiB | 151.80 MiB | 185.80 MiB | 198.92 MiB |
| `thermomech_dM` load | 20,827,966 | 916.90 MiB | 162.75 MiB | 186.47 MiB | 202.90 MiB |
| `image_interp` load | 16,017,202 | 616.91 MiB | 79.65 MiB | 96.09 MiB | 101.25 MiB |
| `fv1` load | 1,152,610 | 46.97 MiB | 8.11 MiB | 17.32 MiB | 12.23 MiB |
| `adder_dcop_03` load | 267,851 | 10.89 MiB | 1.46 MiB | 9.68 MiB | 3.37 MiB |
| `synth_spd_tridiag_scaled` load | 136,073 | 5.64 MiB | 798.0 KiB | 8.85 MiB | 2.56 MiB |
| `gre_1107` load | 133,137 | 5.00 MiB | 603.0 KiB | 8.57 MiB | 2.29 MiB |
| `laser` load | 118,673 | 5.10 MiB | 997.6 KiB | 9.05 MiB | 2.82 MiB |
| `well1033` load | 110,586 | 4.37 MiB | 606.9 KiB | 8.57 MiB | 2.29 MiB |
| `bcsstk19` load | 93,898 | 3.80 MiB | 642.9 KiB | 8.66 MiB | 2.35 MiB |
| `synth_block4_spd` load | 92,182 | 3.37 MiB | 366.0 KiB | 8.36 MiB | 2.03 MiB |
| `bcsstk19` PCG(Jacobi) | 21,046 | 37.91 MiB | 105.8 KiB | 10.93 MiB | 4.55 MiB |
| `synth_spd_tridiag_scaled` PCG(Jacobi) | 14,382 | 64.46 MiB | 144.2 KiB | 9.04 MiB | 2.66 MiB |
| `bcsstk03` load | 9,461 | 401.2 KiB | 70.0 KiB | 7.95 MiB | 1.64 MiB |
| `cfd2` PCG(Jacobi) | 7,042 | 1.85 GiB | 3.79 MiB | 350.87 MiB | 386.96 MiB |

**每矩阵进程峰值内存（Native，单进程单矩阵实测）**

| 矩阵 | 进程峰值 working set | 峰值 pagefile |
| --- | ---: | ---: |
| `thermomech_dM` | 186.47 MiB | 202.90 MiB |
| `turon_m` | 185.80 MiB | 198.92 MiB |
| `twotone` | 345.54 MiB | 478.32 MiB |
| `image_interp` | 219.41 MiB | 243.48 MiB |
| `bcsstk03` | 10.03 MiB | 3.44 MiB |
| `laser` | 12.41 MiB | 5.84 MiB |
| `gre_1107` | 34.14 MiB | 30.02 MiB |
| `well1033` | 17.17 MiB | 11.97 MiB |
| `cfd2` | 350.87 MiB | 386.96 MiB |
| `G3_circuit` | 838.75 MiB | 891.42 MiB |
| `ASIC_100k` | 148.04 MiB | 149.29 MiB |
| `adder_dcop_03` | 86.50 MiB | 86.16 MiB |
| `fv1` | 44.61 MiB | 42.06 MiB |
| `ct20stif` | 313.84 MiB | 354.74 MiB |
| `bcsstk19` | 22.55 MiB | 16.95 MiB |
| `synth_spd_tridiag_scaled` | 11.61 MiB | 4.96 MiB |
| `synth_block4_spd` | 25.99 MiB | 20.17 MiB |

## 8. Wasm release 实测与阻塞说明

Wasm release 使用同一 `harness/arch_a0_runner`（`--target wasm --release`）实测 7 个矩阵；Wasm target 不链接 native malloc hook，因此 `allocator_available=false`，分配计数/进程内存字段为 `null`，其余墙钟、GB/s、转换、求解、残差、收敛状态均来自真实 Wasm 运行。

- 复现命令：`python tools/arch_a0_bench.py --wasm --no-report`（默认子集 `bcsstk03,gre_1107,laser,well1033,adder_dcop_03,fv1,bcsstk19`，可加 `--wasm-only=<ids>` 指定任意矩阵），或 `moon run harness/arch_a0_runner --target wasm --release -- --manifest=test_data/real/_a0_runtime_manifest.json --only=<id>`；Native/SciPy 全量 17 矩阵基线已缓存时该命令只重跑 Wasm 子集。

| 矩阵 | CSR 标量 ms | SELLσ2 标量/SIMD ms | SpGEMM total ms | PCG 状态/iters/ms | GMRES 状态/iters/ms | FGMRES 状态/iters/ms | BiCGSTAB 状态/iters/ms |
| --- | ---: | ---: | ---: | --- | --- | --- | --- |
| `bcsstk03` | 0.0029 | 0.0032/0.0022 | 0.245 | ok/181/14.21 | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | numerical_breakdown |
| `laser` | 0.343 | 0.400/0.285 | 3.097 | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | failed（StructuralSingular） | failed（StructuralSingular） | structural_singular |
| `gre_1107` | 0.186 | 0.217/0.146 | 2.315 | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | not_converged（NotConverged） | not_converged（NotConverged） | not_converged（NotConverged） |
| `well1033` | 0.162 | 0.200/0.137 | 23.49 | not_applicable（PCG requires a square matrix） | not_applicable（GMRES requires a square matrix） | not_applicable（FGMRES requires a square matrix） | not_applicable（BiCGSTAB requires a square matrix） |
| `adder_dcop_03` | 0.383 | 0.422/0.355 | 123.10 | not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB） | not_converged（NotConverged） | not_converged（NotConverged） | not_converged（NotConverged） |
| `fv1` | 2.499 | 2.876/2.033 | 46.64 | ok/18/104.89 | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | ok/12/132.40 |
| `bcsstk19` | 0.221 | 0.234/0.152 | 3.198 | not_converged（NotConverged） | not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG） | not_converged（NotConverged） |
## 9. 瓶颈拆解与 A1–A5 改造映射

以下瓶颈条目由本次 JSON 实测值直接筛选/汇总（括号内为基线路经与可复核字段）：

1. **B1 SpMV 与外部 SciPy 差距** — Native CSR SpMV MoonBit/SciPy 比 0.41x–11.86x（最好 `bcsstk03` 0.0012ms vs 0.0029ms；最差 `G3_circuit` 106.38ms vs 8.970ms），CSR 标量内核与编译 C/OpenMP 仍有系统性差距，且格式转换/校验开销在 LIL/DIA/SELL 上显著。（映射：A1）
2. **B2 多格式转换与校验开销** — 格式 SpMV 相对 CSR 标量比最高为 `adder_dcop_03` `dia` 576.76x（转换 9.099ms）；SELL 存在 padding、BSR 仍需库 API 补齐（当前仅转换+harness 参考内核）、LIL/DIA 每次调用有完整结构校验与嵌套数组访问成本。（映射：A1）
3. **B3 SIMD 收益与负优化/波动** — SIMD/标量比最高 5.63x（`turon_m` sell_sigma2_scalar_vs_simd，标量 3.379ms vs SIMD 19.02ms）；实测负优化 4 个 pair，SIMD CV 最高 9.0%，需要对齐/批处理/内核选择门控。（映射：A1）
4. **B4 SpGEMM 符号/数值融合与分配/填充** — 最耗时 SpGEMM `thermomech_dM` total 3587.09ms，输出 nnz 增长最高 `adder_dcop_03` 1.6e+02x；源码以稠密 acc+touched bitmap 融合实现，输出 push 增长与每行全 bitmap words 扫描（O(rows*ceil(cols/64))，G3_circuit 达 ~3.9e13 次）是热点，大批矩阵受 150M 预估乘加 / 1.5e9 bitmap 扫描保护跳过。（映射：A2）
5. **B5 Jacobi 默认预条件器与迭代爆炸** — 默认 Jacobi PCG 最高迭代 `bcsstk19` 3,000/3,000（status=not_converged，52.20ms，residual 0.58），适用 PCG 中非 ok 4 个；合成极端矩阵 `synth_spd_tridiag_scaled` 与预条件器对比表给出直接证据，需默认预条件器选择/ILU/IC/SSOR/BlockJacobi/Polynomial 策略与 breakdown 缓存。（映射：A3）
6. **B6 GMRES/FGMRES 未收敛与正交化/重复 SpMV 开销** — not_converged 案例 10 个（如 `turon_m` GMRES iterations=300 residual=0.46）；FGMRES 源码每内迭代含 Arnoldi SpMV + true-residual SpMV 与两遍 MGS，`source_derived_spmv_calls` 与向量归因在拆解表中给出。（映射：A3）
7. **B7 直接法因子化/填充与稠密工作区** — 直接法最慢 factor `synth_block4_spd` ldlt 5609.72ms（fill 0x）；LDLT 使用 O(n²) dense 工作区与 O(n³) 消元（rows>1500 保护跳过；n=2048 实测 95.8s），Cholesky/稀疏 LU 填充与符号阶段需 A4 优化。（映射：A4）
8. **B8 特征值算法耗时/残差与稠密 Schur 边界** — 最慢特征值实测 `synth_spd_tridiag_scaled` arnoldi 2926.39ms；全重正交/重启/双移位 QR 与稠密 O(n²) Schur（rows>300 保护跳过）是主要边界，Ritz 残差诊断已如实记录，不虚构误差界。（映射：A4）
9. **B9 排序 O(n²) 保护与填充质量** — 最慢排序实测 `ASIC_100k` rcm 26424.95ms，RCM/最小度/AMD/COLAMD 的带宽与符号填充见排序表；精确最小度/AMD/COLAMD 超过 rows>4000 保护全部标记 `skipped_size_guard`，fill_in_analysis 符号 Cholesky 在 rows>50000 或 nnz>2M 保护跳过（turon_m 符号填充耗尽内存，thermomech_dM 实测 983 MiB 堆峰值），大图需 A4 的近似/并行/外部排序替代（不引入 METIS）。 RCM 最慢 `ASIC_100k` 26424.95ms（ordering_adjacency 对每条边做线性 contains 去重，ASIC_100k 稠密行/列使去重退化为 O(deg²)）。（映射：A4）
10. **B10 分配次数/峰值内存与 GC 压力** — 分配次数最高为 `G3_circuit` load（111,180,518 次，4.32 GiB bytes）；峰值堆增量最高为 `G3_circuit` load（687.74 MiB）；每次 SpMV 的临时结果分配、求解器向量/基数组与格式嵌套数组是主要压力，A5 可引入复用缓冲/内存池/分批导出。（映射：A5）

### A1–A5 改造映射（仅 A0 报告建议，不实现）

| 阶段 | A0 发现的瓶颈证据 | 建议改造方向（A0 不做） |
| --- | --- | --- |
| A1 | SpMV CSR/SELL/BSR/LIL/DIA 实测、SIMD 对比、格式转换/对齐/启动开销 | 稳定 CSR/SELL/BSR SIMD 调度、消除重复校验与格式往返、补齐 BSR 公共 SpMV、按矩阵特征选择格式与 σ |
| A2 | SpGEMM total/symbolic/prealloc/分配/填充/格式转换 | 符号-数值分离、预分配/哈希或按行压缩策略、减少 bitmap 全列扫描与重分配、半环复用 |
| A3 | PCG/FGMRES/BiCGSTAB 迭代数/墙钟/残差/失败率、Jacobi 爆炸、预条件 apply/对比 | 默认预条件器策略与自动选择、FGMRES 重复 residual SpMV 消除、收敛门控/重启策略、迭代 breakdown 缓存 |
| A4 | Cholesky/LDLT/LU、Lanczos/Arnoldi/shift-invert/广义/restarted/实 Schur、RCM/最小度/AMD/COLAMD | 稀疏 LDLT/符号分析复用、填充降低排序/近似排序、特征值重启/收缩与稠密小核优化、排序规模扩展（保持纯 MoonBit，不引入 METIS） |
| A5 | 堆分配次数/字节/峰值内存、进程峰值、E2E import→solve→export | 对象/数组复用与内存池、warmup/预分配、导出流式/批量、Worker/线程扩展与 CI 固定口径回归 |

## 10. 未实测项、环境阻塞与一致性检查

- **未实测/保护/不适用项汇总**（逐条来自基线 JSON 状态，均非静默跳过）：
  - `thermomech_dM` spmv/dia: skipped_size_guard（DIA bandwidth span=408553 x min_dim=204316 estimates 83473914748 cells > 20000000 guard; bandwidth=204276, offsets=[-...）
  - `thermomech_dM` iterative.gmres: not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `thermomech_dM` iterative.fgmres: not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `thermomech_dM` direct.cholesky: skipped_size_guard（Cholesky symbolic+numeric fill guard rows<=12000 (A0 environment); rows=204316, nnz=1423116）
  - `thermomech_dM` direct.ldlt: skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=333960222848 for n=204316); guar...）
  - `thermomech_dM` direct.sparse_lu: skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=204316, nnz=1423116）
  - `thermomech_dM` eigen.lanczos: skipped_size_guard（Lanczos full-reorthogonalization basis guard rows<=12000 (A0 environment); rows=204316）
  - `thermomech_dM` eigen.arnoldi: skipped_size_guard（Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=204316）
  - `thermomech_dM` eigen.shift_invert: skipped_size_guard（shift-invert sparse LU factorization guard rows<=4000 (A0 environment); rows=204316）
  - `thermomech_dM` eigen.generalized: skipped_size_guard（generalized Lanczos deflated basis guard rows<=12000; rows=204316）
  - `thermomech_dM` eigen.restarted_arnoldi: skipped_size_guard（restarted Arnoldi basis guard rows<=12000; rows=204316）
  - `thermomech_dM` eigen.real_schur: skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=667920445696 bytes); guarded at r...）
  - `thermomech_dM` ordering.rcm.fill: skipped_size_guard（fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=204316, nnz=1423116); large symbolic...）
  - `thermomech_dM` ordering.minimum_degree: skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=204316）
  - `thermomech_dM` ordering.amd: skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=204316）
  - `thermomech_dM` ordering.colamd: skipped_size_guard（COLAMD ordering guard rows<=4000; rows=204316）
  - `turon_m` spmv/dia: skipped_size_guard（DIA bandwidth span=370705 x min_dim=189924 estimates 70405776420 cells > 20000000 guard; bandwidth=185352, offsets=[-...）
  - `turon_m` iterative.pcg: not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB）
  - `turon_m` iterative.gmres: not_converged（NotConverged）
  - `turon_m` iterative.fgmres: not_converged（NotConverged）
  - `turon_m` iterative.bicgstab: not_converged（NotConverged）
  - `turon_m` direct.cholesky: not_applicable（Cholesky requires SPD input）
  - `turon_m` direct.ldlt: skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=288569006208 for n=189924); guar...）
  - `turon_m` direct.sparse_lu: skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=189924, nnz=1690876）
  - `turon_m` eigen.lanczos: skipped_size_guard（Lanczos full-reorthogonalization basis guard rows<=12000 (A0 environment); rows=189924）
  - `turon_m` eigen.arnoldi: skipped_size_guard（Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=189924）
  - `turon_m` eigen.shift_invert: skipped_size_guard（shift-invert sparse LU factorization guard rows<=4000 (A0 environment); rows=189924）
  - `turon_m` eigen.generalized: not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A）
  - `turon_m` eigen.restarted_arnoldi: skipped_size_guard（restarted Arnoldi basis guard rows<=12000; rows=189924）
  - `turon_m` eigen.real_schur: skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=577138012416 bytes); guarded at r...）
  - `turon_m` ordering.rcm.fill: skipped_size_guard（fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=189924, nnz=1690876); large symbolic...）
  - `turon_m` ordering.minimum_degree: skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=189924）
  - `turon_m` ordering.amd: skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=189924）
  - `turon_m` ordering.colamd: skipped_size_guard（COLAMD ordering guard rows<=4000; rows=189924）
  - `twotone` spmv/dia: skipped_size_guard（DIA bandwidth span=43325 x min_dim=120750 estimates 5231493750 cells > 20000000 guard; bandwidth=21749, offsets=[-217...）
  - `twotone` iterative.pcg: not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB）
  - `twotone` iterative.gmres: not_converged（NotConverged）
  - `twotone` iterative.fgmres: not_converged（NotConverged）
  - `twotone` iterative.bicgstab: not_converged（NotConverged）
  - `twotone` direct.cholesky: not_applicable（Cholesky requires SPD input）
  - `twotone` direct.ldlt: not_applicable（LDLT requires a symmetric matrix）
  - `twotone` direct.sparse_lu: skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=120750, nnz=1224224）
  - `twotone` eigen.lanczos: not_applicable（Lanczos requires a square real symmetric matrix）
  - `twotone` eigen.arnoldi: skipped_size_guard（Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=120750）
  - `twotone` eigen.shift_invert: not_applicable（shift-invert Lanczos requires a square real symmetric matrix）
  - `twotone` eigen.generalized: not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A）
  - `twotone` eigen.restarted_arnoldi: skipped_size_guard（restarted Arnoldi basis guard rows<=12000; rows=120750）
  - `twotone` eigen.real_schur: skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=233289000000 bytes); guarded at r...）
  - `twotone` ordering.rcm.fill: skipped_size_guard（fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=120750, nnz=1224224); large symbolic...）
  - `twotone` ordering.minimum_degree: skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=120750）
  - `twotone` ordering.amd: skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=120750）
  - `twotone` ordering.colamd: skipped_size_guard（COLAMD ordering guard rows<=4000; rows=120750）
  - `image_interp` spmv/dia: skipped_size_guard（DIA bandwidth span=120401 x min_dim=120000 estimates 14448120000 cells > 20000000 guard; bandwidth=120000, offsets=[-...）
  - `image_interp` iterative.pcg: not_applicable（PCG requires a square matrix）
  - `image_interp` iterative.gmres: not_applicable（GMRES requires a square matrix）
  - `image_interp` iterative.fgmres: not_applicable（FGMRES requires a square matrix）
  - `image_interp` iterative.bicgstab: not_applicable（BiCGSTAB requires a square matrix）
  - `image_interp` direct.cholesky: not_applicable（Cholesky requires a square matrix）
  - `image_interp` direct.ldlt: not_applicable（LDLT requires a square matrix）
  - `image_interp` direct.sparse_lu: not_applicable（sparse LU requires a square matrix）
  - `image_interp` eigen.lanczos: not_applicable（Lanczos requires a square real symmetric matrix）
  - `image_interp` eigen.arnoldi: not_applicable（Arnoldi requires a square matrix）
  - `image_interp` eigen.shift_invert: not_applicable（shift-invert Lanczos requires a square real symmetric matrix）
  - `image_interp` eigen.generalized: not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A）
  - `image_interp` eigen.restarted_arnoldi: not_applicable（restarted Arnoldi requires a square matrix）
  - `image_interp` eigen.real_schur: not_applicable（real Schur requires a square matrix）
  - `bcsstk03` iterative.gmres: not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `bcsstk03` iterative.fgmres: not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `bcsstk03` iterative.bicgstab: numerical_breakdown
  - `bcsstk03` eigen.real_schur: not_converged
  - `laser` iterative.pcg: not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB）
  - `laser` iterative.gmres: failed（StructuralSingular）
  - `laser` iterative.fgmres: failed（StructuralSingular）
  - `laser` iterative.bicgstab: structural_singular
  - `laser` direct.cholesky: not_applicable（Cholesky requires SPD input）
  - `laser` direct.ldlt: skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=72096032 for n=3002); guarded at...）
  - `laser` direct.sparse_lu: failed（NumericalBreakdown）
  - `laser` eigen.lanczos: not_converged
  - `laser` eigen.arnoldi: not_converged
  - `laser` eigen.shift_invert: failed（NotConverged）
  - `laser` eigen.generalized: not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A）
  - `laser` eigen.restarted_arnoldi: failed（NotConverged）
  - `laser` eigen.real_schur: skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=144192064 bytes); guarded at rows...）
  - `gre_1107` iterative.pcg: not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB）
  - `gre_1107` iterative.gmres: not_converged（NotConverged）
  - `gre_1107` iterative.fgmres: not_converged（NotConverged）
  - `gre_1107` iterative.bicgstab: not_converged（NotConverged）
  - `gre_1107` direct.cholesky: not_applicable（Cholesky requires SPD input）
  - `gre_1107` direct.ldlt: not_applicable（LDLT requires a symmetric matrix）
  - `gre_1107` eigen.lanczos: not_applicable（Lanczos requires a square real symmetric matrix）
  - `gre_1107` eigen.arnoldi: not_converged
  - `gre_1107` eigen.shift_invert: not_applicable（shift-invert Lanczos requires a square real symmetric matrix）
  - `gre_1107` eigen.generalized: not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A）
  - `gre_1107` eigen.restarted_arnoldi: failed（NotConverged）
  - `gre_1107` eigen.real_schur: skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=19607184 bytes); guarded at rows<...）
  - `well1033` iterative.pcg: not_applicable（PCG requires a square matrix）
  - `well1033` iterative.gmres: not_applicable（GMRES requires a square matrix）
  - `well1033` iterative.fgmres: not_applicable（FGMRES requires a square matrix）
  - `well1033` iterative.bicgstab: not_applicable（BiCGSTAB requires a square matrix）
  - `well1033` direct.cholesky: not_applicable（Cholesky requires a square matrix）
  - `well1033` direct.ldlt: not_applicable（LDLT requires a square matrix）
  - `well1033` direct.sparse_lu: not_applicable（sparse LU requires a square matrix）
  - `well1033` eigen.lanczos: not_applicable（Lanczos requires a square real symmetric matrix）
  - `well1033` eigen.arnoldi: not_applicable（Arnoldi requires a square matrix）
  - `well1033` eigen.shift_invert: not_applicable（shift-invert Lanczos requires a square real symmetric matrix）
  - `well1033` eigen.generalized: not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A）
  - `well1033` eigen.restarted_arnoldi: not_applicable（restarted Arnoldi requires a square matrix）
  - `well1033` eigen.real_schur: not_applicable（real Schur requires a square matrix）
  - `cfd2` spmv/dia: skipped_size_guard（DIA bandwidth span=9003 x min_dim=123440 estimates 1111330320 cells > 20000000 guard; bandwidth=4501, offsets=[-4501,...）
  - `cfd2` iterative.pcg: not_converged（NotConverged）
  - `cfd2` iterative.gmres: not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `cfd2` iterative.fgmres: not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `cfd2` iterative.bicgstab: not_converged（NotConverged）
  - `cfd2` direct.cholesky: skipped_size_guard（Cholesky symbolic+numeric fill guard rows<=12000 (A0 environment); rows=123440, nnz=3087898）
  - `cfd2` direct.ldlt: skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=121899468800 for n=123440); guar...）
  - `cfd2` direct.sparse_lu: skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=123440, nnz=3087898）
  - `cfd2` eigen.lanczos: skipped_size_guard（Lanczos full-reorthogonalization basis guard rows<=12000 (A0 environment); rows=123440）
  - `cfd2` eigen.arnoldi: skipped_size_guard（Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=123440）
  - `cfd2` eigen.shift_invert: skipped_size_guard（shift-invert sparse LU factorization guard rows<=4000 (A0 environment); rows=123440）
  - `cfd2` eigen.generalized: skipped_size_guard（generalized Lanczos deflated basis guard rows<=12000; rows=123440）
  - `cfd2` eigen.restarted_arnoldi: skipped_size_guard（restarted Arnoldi basis guard rows<=12000; rows=123440）
  - `cfd2` eigen.real_schur: skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=243798937600 bytes); guarded at r...）
  - `cfd2` ordering.rcm.fill: skipped_size_guard（fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=123440, nnz=3087898); large symbolic...）
  - `cfd2` ordering.minimum_degree: skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=123440）
  - `cfd2` ordering.amd: skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=123440）
  - `cfd2` ordering.colamd: skipped_size_guard（COLAMD ordering guard rows<=4000; rows=123440）
  - `G3_circuit` spmv/lil: skipped_size_guard（LIL per-row nested arrays exceed A0 guard (rows<=300000 and nnz<=4000000); rows=1585478, nnz=7660826）
  - `G3_circuit` spmv/dia: skipped_size_guard（DIA bandwidth span=1894257 x min_dim=1585478 estimates 3003302799846 cells > 20000000 guard; bandwidth=947128, offset...）
  - `G3_circuit` spgemm: skipped_size_guard（SpGEMM A0 guard: predicted multiply-add cost 37669362 (limit 150000000) or dense touched-bitmap cleanup scan rows*cei...）
  - `G3_circuit` iterative.pcg: not_converged（NotConverged）
  - `G3_circuit` iterative.gmres: skipped_size_guard（GMRES Arnoldi basis/orthogonalization size guard rows<=250000 (A0 large-matrix budget); rows=1585478）
  - `G3_circuit` iterative.fgmres: skipped_size_guard（FGMRES dual-basis (V_m and Z_m) size guard rows<=250000 (A0 large-matrix budget); rows=1585478）
  - `G3_circuit` iterative.bicgstab: not_converged（NotConverged）
  - `G3_circuit` direct.cholesky: skipped_size_guard（Cholesky symbolic+numeric fill guard rows<=12000 (A0 environment); rows=1585478, nnz=7660826）
  - `G3_circuit` direct.ldlt: skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=20109923907872 for n=1585478); g...）
  - `G3_circuit` direct.sparse_lu: skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=1585478, nnz=7660826）
  - `G3_circuit` eigen.lanczos: skipped_size_guard（Lanczos full-reorthogonalization basis guard rows<=12000 (A0 environment); rows=1585478）
  - `G3_circuit` eigen.arnoldi: skipped_size_guard（Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=1585478）
  - `G3_circuit` eigen.shift_invert: skipped_size_guard（shift-invert sparse LU factorization guard rows<=4000 (A0 environment); rows=1585478）
  - `G3_circuit` eigen.generalized: skipped_size_guard（generalized Lanczos deflated basis guard rows<=12000; rows=1585478）
  - `G3_circuit` eigen.restarted_arnoldi: skipped_size_guard（restarted Arnoldi basis guard rows<=12000; rows=1585478）
  - `G3_circuit` eigen.real_schur: skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=40219847815744 bytes); guarded at...）
  - `G3_circuit` ordering.rcm.fill: skipped_size_guard（fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=1585478, nnz=7660826); large symboli...）
  - `G3_circuit` ordering.minimum_degree: skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=1585478）
  - `G3_circuit` ordering.amd: skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=1585478）
  - `G3_circuit` ordering.colamd: skipped_size_guard（COLAMD ordering guard rows<=4000; rows=1585478）
  - `ASIC_100k` spmv/dia: skipped_size_guard（DIA bandwidth span=198213 x min_dim=99340 estimates 19690479420 cells > 20000000 guard; bandwidth=99106, offsets=[-99...）
  - `ASIC_100k` spgemm: skipped_size_guard（SpGEMM A0 guard: predicted multiply-add cost 17609126851 (limit 150000000) or dense touched-bitmap cleanup scan rows*...）
  - `ASIC_100k` iterative.pcg: not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB）
  - `ASIC_100k` iterative.gmres: not_converged（NotConverged）
  - `ASIC_100k` iterative.fgmres: not_converged（NotConverged）
  - `ASIC_100k` iterative.bicgstab: not_converged（NotConverged）
  - `ASIC_100k` direct.cholesky: not_applicable（Cholesky requires SPD input）
  - `ASIC_100k` direct.ldlt: not_applicable（LDLT requires a symmetric matrix）
  - `ASIC_100k` direct.sparse_lu: skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=99340, nnz=954163）
  - `ASIC_100k` eigen.lanczos: not_applicable（Lanczos requires a square real symmetric matrix）
  - `ASIC_100k` eigen.arnoldi: skipped_size_guard（Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=99340）
  - `ASIC_100k` eigen.shift_invert: not_applicable（shift-invert Lanczos requires a square real symmetric matrix）
  - `ASIC_100k` eigen.generalized: not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A）
  - `ASIC_100k` eigen.restarted_arnoldi: skipped_size_guard（restarted Arnoldi basis guard rows<=12000; rows=99340）
  - `ASIC_100k` eigen.real_schur: skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=157894969600 bytes); guarded at r...）
  - `ASIC_100k` ordering.rcm.fill: skipped_size_guard（fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=99340, nnz=954163); large symbolic f...）
  - `ASIC_100k` ordering.minimum_degree: skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=99340）
  - `ASIC_100k` ordering.amd: skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=99340）
  - `ASIC_100k` ordering.colamd: skipped_size_guard（COLAMD ordering guard rows<=4000; rows=99340）
  - `adder_dcop_03` iterative.pcg: not_applicable（PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB）
  - `adder_dcop_03` iterative.gmres: not_converged（NotConverged）
  - `adder_dcop_03` iterative.fgmres: not_converged（NotConverged）
  - `adder_dcop_03` iterative.bicgstab: not_converged（NotConverged）
  - `adder_dcop_03` direct.cholesky: not_applicable（Cholesky requires SPD input）
  - `adder_dcop_03` direct.ldlt: not_applicable（LDLT requires a symmetric matrix）
  - `adder_dcop_03` eigen.lanczos: not_applicable（Lanczos requires a square real symmetric matrix）
  - `adder_dcop_03` eigen.shift_invert: not_applicable（shift-invert Lanczos requires a square real symmetric matrix）
  - `adder_dcop_03` eigen.generalized: not_applicable（generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A）
  - `adder_dcop_03` eigen.real_schur: skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=52591504 bytes); guarded at rows<...）
  - `fv1` iterative.gmres: not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `fv1` iterative.fgmres: not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `fv1` direct.ldlt: skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=737894528 for n=9604); guarded a...）
  - `fv1` direct.sparse_lu: skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=9604, nnz=85264）
  - `fv1` eigen.lanczos: not_converged
  - `fv1` eigen.arnoldi: not_converged
  - `fv1` eigen.shift_invert: skipped_size_guard（shift-invert sparse LU factorization guard rows<=4000 (A0 environment); rows=9604）
  - `fv1` eigen.generalized: failed（NotConverged）
  - `fv1` eigen.restarted_arnoldi: failed（NotConverged）
  - `fv1` eigen.real_schur: skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=1475789056 bytes); guarded at row...）
  - `fv1` ordering.minimum_degree: skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=9604）
  - `fv1` ordering.amd: skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=9604）
  - `fv1` ordering.colamd: skipped_size_guard（COLAMD ordering guard rows<=4000; rows=9604）
  - `ct20stif` spmv/dia: skipped_size_guard（DIA bandwidth span=98647 x min_dim=52329 estimates 5162098863 cells > 20000000 guard; bandwidth=49323, offsets=[-4932...）
  - `ct20stif` spgemm: skipped_size_guard（SpGEMM A0 guard: predicted multiply-add cost 154237335 (limit 150000000) or dense touched-bitmap cleanup scan rows*ce...）
  - `ct20stif` iterative.pcg: not_converged（NotConverged）
  - `ct20stif` iterative.gmres: not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `ct20stif` iterative.fgmres: not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `ct20stif` iterative.bicgstab: not_converged（NotConverged）
  - `ct20stif` direct.cholesky: skipped_size_guard（Cholesky symbolic+numeric fill guard rows<=12000 (A0 environment); rows=52329, nnz=2698463）
  - `ct20stif` direct.ldlt: skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=21906593928 for n=52329); guarde...）
  - `ct20stif` direct.sparse_lu: skipped_size_guard（sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=52329, nnz=2698463）
  - `ct20stif` eigen.lanczos: skipped_size_guard（Lanczos full-reorthogonalization basis guard rows<=12000 (A0 environment); rows=52329）
  - `ct20stif` eigen.arnoldi: skipped_size_guard（Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=52329）
  - `ct20stif` eigen.shift_invert: skipped_size_guard（shift-invert sparse LU factorization guard rows<=4000 (A0 environment); rows=52329）
  - `ct20stif` eigen.generalized: skipped_size_guard（generalized Lanczos deflated basis guard rows<=12000; rows=52329）
  - `ct20stif` eigen.restarted_arnoldi: skipped_size_guard（restarted Arnoldi basis guard rows<=12000; rows=52329）
  - `ct20stif` eigen.real_schur: skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=43813187856 bytes); guarded at ro...）
  - `ct20stif` ordering.rcm.fill: skipped_size_guard（fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=52329, nnz=2698463); large symbolic ...）
  - `ct20stif` ordering.minimum_degree: skipped_size_guard（exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=52329）
  - `ct20stif` ordering.amd: skipped_size_guard（AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=52329）
  - `ct20stif` ordering.colamd: skipped_size_guard（COLAMD ordering guard rows<=4000; rows=52329）
  - `bcsstk19` iterative.pcg: not_converged（NotConverged）
  - `bcsstk19` iterative.gmres: not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `bcsstk19` iterative.fgmres: not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `bcsstk19` iterative.bicgstab: not_converged（NotConverged）
  - `bcsstk19` eigen.restarted_arnoldi: failed（NotConverged）
  - `bcsstk19` eigen.real_schur: skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=10679824 bytes); guarded at rows<...）
  - `synth_spd_tridiag_scaled` iterative.gmres: not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `synth_spd_tridiag_scaled` iterative.fgmres: not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `synth_spd_tridiag_scaled` iterative.bicgstab: not_converged（NotConverged）
  - `synth_spd_tridiag_scaled` direct.ldlt: skipped_size_guard（LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=33554432 for n=2048); guarded at...）
  - `synth_spd_tridiag_scaled` eigen.generalized: failed（NotConverged）
  - `synth_spd_tridiag_scaled` eigen.real_schur: skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=67108864 bytes); guarded at rows<...）
  - `synth_block4_spd` iterative.gmres: not_applicable（GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `synth_block4_spd` iterative.fgmres: not_applicable（FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG）
  - `synth_block4_spd` eigen.arnoldi: not_converged
  - `synth_block4_spd` eigen.restarted_arnoldi: failed（NotConverged）
  - `synth_block4_spd` eigen.real_schur: skipped_size_guard（dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=16777216 bytes); guarded at rows<...）
  - SciPy `thermomech_dM` eigen.lanczos: skipped_size_guard（eigsh guard rows<=12000; rows=204316）
  - SciPy `thermomech_dM` eigen.arnoldi: skipped_size_guard（ARPACK eigenvalues guard rows<=12000; rows=204316）
  - SciPy `thermomech_dM` eigen.shift_invert: skipped_size_guard（shift-invert eigsh guard rows<=4000; rows=204316）
  - SciPy `thermomech_dM` eigen.generalized: skipped_size_guard（generalized eigsh guard rows<=12000; rows=204316）
  - SciPy `thermomech_dM` eigen.restarted_arnoldi: skipped_size_guard（ARPACK eigenvalues guard rows<=12000; rows=204316）
  - SciPy `thermomech_dM` eigen.real_schur: skipped_size_guard（dense real Schur guard rows<=300; rows=204316）
  - SciPy `thermomech_dM` direct.sparse_lu: skipped_size_guard（sparse LU guard rows<=4000; rows=204316）
  - SciPy `thermomech_dM` direct.cholesky: not_available（scikit-sparse/sksparse (CHOLMOD) not installed; dense Cholesky only measured for rows<=300 to avoid dense workspace）
  - SciPy `thermomech_dM` direct.ldlt: not_available（sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300）
  - SciPy `thermomech_dM` spmv/dia_scipy: skipped_size_guard（DIA span=408553 x min_dim=204316 estimates 83473914748 cells > 20000000 guard; offsets=[-204276,204276]）
  - SciPy `thermomech_dM` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `thermomech_dM` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
  - SciPy `thermomech_dM` ordering.amd: not_available（SciPy SuperLU exposes MMD_AT_PLUS_A factor ordering proxy only; separate AMD/COLAMD ordering functions come from scik...）
  - SciPy `thermomech_dM` ordering.colamd: not_available
  - SciPy `turon_m` eigen.lanczos: skipped_size_guard（eigsh guard rows<=12000; rows=189924）
  - SciPy `turon_m` eigen.arnoldi: skipped_size_guard（ARPACK eigenvalues guard rows<=12000; rows=189924）
  - SciPy `turon_m` eigen.shift_invert: skipped_size_guard（shift-invert eigsh guard rows<=4000; rows=189924）
  - SciPy `turon_m` eigen.generalized: not_applicable
  - SciPy `turon_m` eigen.restarted_arnoldi: skipped_size_guard（ARPACK eigenvalues guard rows<=12000; rows=189924）
  - SciPy `turon_m` eigen.real_schur: skipped_size_guard（dense real Schur guard rows<=300; rows=189924）
  - SciPy `turon_m` direct.sparse_lu: skipped_size_guard（sparse LU guard rows<=4000; rows=189924）
  - SciPy `turon_m` direct.cholesky: not_applicable
  - SciPy `turon_m` direct.ldlt: not_available（sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300）
  - SciPy `turon_m` spmv/dia_scipy: skipped_size_guard（DIA span=370705 x min_dim=189924 estimates 70405776420 cells > 20000000 guard; offsets=[-185352,185352]）
  - SciPy `turon_m` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `turon_m` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
  - SciPy `turon_m` ordering.amd: not_available（SciPy SuperLU exposes MMD_AT_PLUS_A factor ordering proxy only; separate AMD/COLAMD ordering functions come from scik...）
  - SciPy `turon_m` ordering.colamd: not_available
  - SciPy `twotone` eigen.lanczos: not_applicable
  - SciPy `twotone` eigen.arnoldi: skipped_size_guard（ARPACK eigenvalues guard rows<=12000; rows=120750）
  - SciPy `twotone` eigen.shift_invert: not_applicable
  - SciPy `twotone` eigen.generalized: not_applicable
  - SciPy `twotone` eigen.restarted_arnoldi: skipped_size_guard（ARPACK eigenvalues guard rows<=12000; rows=120750）
  - SciPy `twotone` eigen.real_schur: skipped_size_guard（dense real Schur guard rows<=300; rows=120750）
  - SciPy `twotone` direct.sparse_lu: skipped_size_guard（sparse LU guard rows<=4000; rows=120750）
  - SciPy `twotone` direct.cholesky: not_applicable
  - SciPy `twotone` direct.ldlt: not_available（sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300）
  - SciPy `twotone` spmv/bsr_scipy_b4: failed（ValueError: invalid blocksize (4, 4)）
  - SciPy `twotone` spmv/dia_scipy: skipped_size_guard（DIA span=43325 x min_dim=120750 estimates 5231493750 cells > 20000000 guard; offsets=[-21749,21575]）
  - SciPy `twotone` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `twotone` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
  - SciPy `twotone` ordering.amd: not_available（SciPy SuperLU exposes MMD_AT_PLUS_A factor ordering proxy only; separate AMD/COLAMD ordering functions come from scik...）
  - SciPy `twotone` ordering.colamd: not_available
  - SciPy `image_interp` direct.sparse_lu: not_applicable（sparse LU requires square matrix）
  - SciPy `image_interp` direct.cholesky: not_applicable（requires square SPD matrix）
  - SciPy `image_interp` direct.ldlt: not_applicable（requires square symmetric matrix）
  - SciPy `image_interp` spmv/dia_scipy: skipped_size_guard（DIA span=120401 x min_dim=120000 estimates 14448120000 cells > 20000000 guard; offsets=[-120000,400]）
  - SciPy `image_interp` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `bcsstk03` direct.ldlt: failed（LinAlgError: A singular matrix detected: slice(s) [0] are singular.）
  - SciPy `bcsstk03` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `bcsstk03` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
  - SciPy `laser` eigen.lanczos: failed（ArpackNoConvergence: ARPACK error -1: No convergence (101 iterations, 0/3 eigenvectors converged)）
  - SciPy `laser` eigen.arnoldi: failed（ArpackNoConvergence: ARPACK error -1: No convergence (101 iterations, 0/3 eigenvectors converged)）
  - SciPy `laser` eigen.shift_invert: failed（ArpackNoConvergence: ARPACK error -1: No convergence (61 iterations, 0/2 eigenvectors converged)）
  - SciPy `laser` eigen.generalized: not_applicable
  - SciPy `laser` eigen.restarted_arnoldi: failed（ArpackNoConvergence: ARPACK error -1: No convergence (101 iterations, 0/3 eigenvectors converged)）
  - SciPy `laser` eigen.real_schur: skipped_size_guard（dense real Schur guard rows<=300; rows=3002）
  - SciPy `laser` direct.sparse_lu: failed（RuntimeError: Factor is exactly singular）
  - SciPy `laser` direct.cholesky: not_applicable
  - SciPy `laser` direct.ldlt: not_available（sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300）
  - SciPy `laser` spmv/bsr_scipy_b4: failed（ValueError: invalid blocksize (4, 4)）
  - SciPy `laser` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `laser` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
  - SciPy `laser` ordering.amd: failed（RuntimeError: Factor is exactly singular）
  - SciPy `laser` ordering.colamd: failed（RuntimeError: Factor is exactly singular）
  - SciPy `gre_1107` eigen.lanczos: not_applicable
  - SciPy `gre_1107` eigen.shift_invert: not_applicable
  - SciPy `gre_1107` eigen.generalized: not_applicable
  - SciPy `gre_1107` eigen.real_schur: skipped_size_guard（dense real Schur guard rows<=300; rows=1107）
  - SciPy `gre_1107` direct.cholesky: not_applicable
  - SciPy `gre_1107` direct.ldlt: not_available（sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300）
  - SciPy `gre_1107` spmv/bsr_scipy_b2: failed（ValueError: invalid blocksize (2, 2)）
  - SciPy `gre_1107` spmv/bsr_scipy_b4: failed（ValueError: invalid blocksize (4, 4)）
  - SciPy `gre_1107` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `gre_1107` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
  - SciPy `well1033` direct.sparse_lu: not_applicable（sparse LU requires square matrix）
  - SciPy `well1033` direct.cholesky: not_applicable（requires square SPD matrix）
  - SciPy `well1033` direct.ldlt: not_applicable（requires square symmetric matrix）
  - SciPy `well1033` spmv/bsr_scipy_b2: failed（ValueError: invalid blocksize (2, 2)）
  - SciPy `well1033` spmv/bsr_scipy_b4: failed（ValueError: invalid blocksize (4, 4)）
  - SciPy `well1033` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `cfd2` eigen.lanczos: skipped_size_guard（eigsh guard rows<=12000; rows=123440）
  - SciPy `cfd2` eigen.arnoldi: skipped_size_guard（ARPACK eigenvalues guard rows<=12000; rows=123440）
  - SciPy `cfd2` eigen.shift_invert: skipped_size_guard（shift-invert eigsh guard rows<=4000; rows=123440）
  - SciPy `cfd2` eigen.generalized: skipped_size_guard（generalized eigsh guard rows<=12000; rows=123440）
  - SciPy `cfd2` eigen.restarted_arnoldi: skipped_size_guard（ARPACK eigenvalues guard rows<=12000; rows=123440）
  - SciPy `cfd2` eigen.real_schur: skipped_size_guard（dense real Schur guard rows<=300; rows=123440）
  - SciPy `cfd2` direct.sparse_lu: skipped_size_guard（sparse LU guard rows<=4000; rows=123440）
  - SciPy `cfd2` direct.cholesky: not_available（scikit-sparse/sksparse (CHOLMOD) not installed; dense Cholesky only measured for rows<=300 to avoid dense workspace）
  - SciPy `cfd2` direct.ldlt: not_available（sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300）
  - SciPy `cfd2` spmv/dia_scipy: skipped_size_guard（DIA span=9003 x min_dim=123440 estimates 1111330320 cells > 20000000 guard; offsets=[-4501,4501]）
  - SciPy `cfd2` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `cfd2` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
  - SciPy `cfd2` ordering.amd: not_available（SciPy SuperLU exposes MMD_AT_PLUS_A factor ordering proxy only; separate AMD/COLAMD ordering functions come from scik...）
  - SciPy `cfd2` ordering.colamd: not_available
  - SciPy `G3_circuit` eigen.lanczos: skipped_size_guard（eigsh guard rows<=12000; rows=1585478）
  - SciPy `G3_circuit` eigen.arnoldi: skipped_size_guard（ARPACK eigenvalues guard rows<=12000; rows=1585478）
  - SciPy `G3_circuit` eigen.shift_invert: skipped_size_guard（shift-invert eigsh guard rows<=4000; rows=1585478）
  - SciPy `G3_circuit` eigen.generalized: skipped_size_guard（generalized eigsh guard rows<=12000; rows=1585478）
  - SciPy `G3_circuit` eigen.restarted_arnoldi: skipped_size_guard（ARPACK eigenvalues guard rows<=12000; rows=1585478）
  - SciPy `G3_circuit` eigen.real_schur: skipped_size_guard（dense real Schur guard rows<=300; rows=1585478）
  - SciPy `G3_circuit` direct.sparse_lu: skipped_size_guard（sparse LU guard rows<=4000; rows=1585478）
  - SciPy `G3_circuit` direct.cholesky: not_available（scikit-sparse/sksparse (CHOLMOD) not installed; dense Cholesky only measured for rows<=300 to avoid dense workspace）
  - SciPy `G3_circuit` direct.ldlt: not_available（sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300）
  - SciPy `G3_circuit` spmv/lil_scipy: skipped_size_guard（LIL guard rows<=300000 and nnz<=4000000; rows=1585478, nnz=7660826）
  - SciPy `G3_circuit` spmv/dia_scipy: skipped_size_guard（DIA span=1894257 x min_dim=1585478 estimates 3003302799846 cells > 20000000 guard; offsets=[-947128,947128]）
  - SciPy `G3_circuit` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `G3_circuit` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
  - SciPy `G3_circuit` ordering.amd: not_available（SciPy SuperLU exposes MMD_AT_PLUS_A factor ordering proxy only; separate AMD/COLAMD ordering functions come from scik...）
  - SciPy `G3_circuit` ordering.colamd: not_available
  - SciPy `ASIC_100k` eigen.lanczos: not_applicable
  - SciPy `ASIC_100k` eigen.arnoldi: skipped_size_guard（ARPACK eigenvalues guard rows<=12000; rows=99340）
  - SciPy `ASIC_100k` eigen.shift_invert: not_applicable
  - SciPy `ASIC_100k` eigen.generalized: not_applicable
  - SciPy `ASIC_100k` eigen.restarted_arnoldi: skipped_size_guard（ARPACK eigenvalues guard rows<=12000; rows=99340）
  - SciPy `ASIC_100k` eigen.real_schur: skipped_size_guard（dense real Schur guard rows<=300; rows=99340）
  - SciPy `ASIC_100k` direct.sparse_lu: skipped_size_guard（sparse LU guard rows<=4000; rows=99340）
  - SciPy `ASIC_100k` direct.cholesky: not_applicable
  - SciPy `ASIC_100k` direct.ldlt: not_available（sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300）
  - SciPy `ASIC_100k` spmv/dia_scipy: skipped_size_guard（DIA span=198213 x min_dim=99340 estimates 19690479420 cells > 20000000 guard; offsets=[-99106,99106]）
  - SciPy `ASIC_100k` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `ASIC_100k` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
  - SciPy `ASIC_100k` ordering.amd: not_available（SciPy SuperLU exposes MMD_AT_PLUS_A factor ordering proxy only; separate AMD/COLAMD ordering functions come from scik...）
  - SciPy `ASIC_100k` ordering.colamd: not_available
  - SciPy `ASIC_100k` spgemm: skipped_size_guard（predicted multiply-add cost 17609126851 exceeds 150000000 guard）
  - SciPy `adder_dcop_03` eigen.lanczos: not_applicable
  - SciPy `adder_dcop_03` eigen.shift_invert: not_applicable
  - SciPy `adder_dcop_03` eigen.generalized: not_applicable
  - SciPy `adder_dcop_03` eigen.real_schur: skipped_size_guard（dense real Schur guard rows<=300; rows=1813）
  - SciPy `adder_dcop_03` direct.cholesky: not_applicable
  - SciPy `adder_dcop_03` direct.ldlt: not_available（sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300）
  - SciPy `adder_dcop_03` spmv/bsr_scipy_b2: failed（ValueError: invalid blocksize (2, 2)）
  - SciPy `adder_dcop_03` spmv/bsr_scipy_b4: failed（ValueError: invalid blocksize (4, 4)）
  - SciPy `adder_dcop_03` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `adder_dcop_03` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
  - SciPy `fv1` eigen.lanczos: failed（ArpackNoConvergence: ARPACK error -1: No convergence (101 iterations, 0/3 eigenvectors converged)）
  - SciPy `fv1` eigen.arnoldi: failed（ArpackNoConvergence: ARPACK error -1: No convergence (101 iterations, 0/3 eigenvectors converged)）
  - SciPy `fv1` eigen.shift_invert: skipped_size_guard（shift-invert eigsh guard rows<=4000; rows=9604）
  - SciPy `fv1` eigen.generalized: failed（ArpackNoConvergence: ARPACK error -1: No convergence (101 iterations, 0/2 eigenvectors converged)）
  - SciPy `fv1` eigen.restarted_arnoldi: failed（ArpackNoConvergence: ARPACK error -1: No convergence (101 iterations, 0/3 eigenvectors converged)）
  - SciPy `fv1` eigen.real_schur: skipped_size_guard（dense real Schur guard rows<=300; rows=9604）
  - SciPy `fv1` direct.sparse_lu: skipped_size_guard（sparse LU guard rows<=4000; rows=9604）
  - SciPy `fv1` direct.cholesky: not_available（scikit-sparse/sksparse (CHOLMOD) not installed; dense Cholesky only measured for rows<=300 to avoid dense workspace）
  - SciPy `fv1` direct.ldlt: not_available（sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300）
  - SciPy `fv1` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `fv1` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
  - SciPy `fv1` ordering.amd: not_available（SciPy SuperLU exposes MMD_AT_PLUS_A factor ordering proxy only; separate AMD/COLAMD ordering functions come from scik...）
  - SciPy `fv1` ordering.colamd: not_available
  - SciPy `ct20stif` eigen.lanczos: skipped_size_guard（eigsh guard rows<=12000; rows=52329）
  - SciPy `ct20stif` eigen.arnoldi: skipped_size_guard（ARPACK eigenvalues guard rows<=12000; rows=52329）
  - SciPy `ct20stif` eigen.shift_invert: skipped_size_guard（shift-invert eigsh guard rows<=4000; rows=52329）
  - SciPy `ct20stif` eigen.generalized: skipped_size_guard（generalized eigsh guard rows<=12000; rows=52329）
  - SciPy `ct20stif` eigen.restarted_arnoldi: skipped_size_guard（ARPACK eigenvalues guard rows<=12000; rows=52329）
  - SciPy `ct20stif` eigen.real_schur: skipped_size_guard（dense real Schur guard rows<=300; rows=52329）
  - SciPy `ct20stif` direct.sparse_lu: skipped_size_guard（sparse LU guard rows<=4000; rows=52329）
  - SciPy `ct20stif` direct.cholesky: not_available（scikit-sparse/sksparse (CHOLMOD) not installed; dense Cholesky only measured for rows<=300 to avoid dense workspace）
  - SciPy `ct20stif` direct.ldlt: not_available（sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300）
  - SciPy `ct20stif` spmv/bsr_scipy_b2: failed（ValueError: invalid blocksize (2, 2)）
  - SciPy `ct20stif` spmv/bsr_scipy_b4: failed（ValueError: invalid blocksize (4, 4)）
  - SciPy `ct20stif` spmv/dia_scipy: skipped_size_guard（DIA span=98647 x min_dim=52329 estimates 5162098863 cells > 20000000 guard; offsets=[-49323,49323]）
  - SciPy `ct20stif` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `ct20stif` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
  - SciPy `ct20stif` ordering.amd: not_available（SciPy SuperLU exposes MMD_AT_PLUS_A factor ordering proxy only; separate AMD/COLAMD ordering functions come from scik...）
  - SciPy `ct20stif` ordering.colamd: not_available
  - SciPy `ct20stif` spgemm: skipped_size_guard（predicted multiply-add cost 154237335 exceeds 150000000 guard）
  - SciPy `bcsstk19` eigen.real_schur: skipped_size_guard（dense real Schur guard rows<=300; rows=817）
  - SciPy `bcsstk19` direct.cholesky: not_available（scikit-sparse/sksparse (CHOLMOD) not installed; dense Cholesky only measured for rows<=300 to avoid dense workspace）
  - SciPy `bcsstk19` direct.ldlt: not_available（sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300）
  - SciPy `bcsstk19` spmv/bsr_scipy_b2: failed（ValueError: invalid blocksize (2, 2)）
  - SciPy `bcsstk19` spmv/bsr_scipy_b4: failed（ValueError: invalid blocksize (4, 4)）
  - SciPy `bcsstk19` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `bcsstk19` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
  - SciPy `synth_spd_tridiag_scaled` eigen.generalized: failed（ArpackNoConvergence: ARPACK error -1: No convergence (101 iterations, 0/2 eigenvectors converged)）
  - SciPy `synth_spd_tridiag_scaled` eigen.real_schur: skipped_size_guard（dense real Schur guard rows<=300; rows=2048）
  - SciPy `synth_spd_tridiag_scaled` direct.cholesky: not_available（scikit-sparse/sksparse (CHOLMOD) not installed; dense Cholesky only measured for rows<=300 to avoid dense workspace）
  - SciPy `synth_spd_tridiag_scaled` direct.ldlt: not_available（sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300）
  - SciPy `synth_spd_tridiag_scaled` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `synth_spd_tridiag_scaled` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
  - SciPy `synth_block4_spd` eigen.real_schur: skipped_size_guard（dense real Schur guard rows<=300; rows=1024）
  - SciPy `synth_block4_spd` direct.cholesky: not_available（scikit-sparse/sksparse (CHOLMOD) not installed; dense Cholesky only measured for rows<=300 to avoid dense workspace）
  - SciPy `synth_block4_spd` direct.ldlt: not_available（sparse LDLT package not installed; dense scipy.linalg.ldl limited to rows<=300）
  - SciPy `synth_block4_spd` spmv/sell_simd_sigma2: not_available（SciPy sparse has no SELL-C-sigma storage or SpMV kernel; MoonBit SELL SIMD timings are compared against SciPy CSR/BSR...）
  - SciPy `synth_block4_spd` ordering.minimum_degree: not_available（SciPy does not expose a standalone minimum-degree ordering API; COLAMD factor proxy reported below）
- **固定环境限制**：本机 SuiteSparse 外部库未安装（`scikit-sparse` 缺失，无 CHOLMOD/UMFPACK 绑定；SciPy 使用自带 SuperLU），因此 SciPy 侧稀疏 Cholesky/LDLT 标记 `not_available`，仅对小矩阵测量 dense 版本并在字段中注明；SciPy 无 SELL、无 flexible GMRES（FGMRES 行标记 `not_available`，以 GMRES 作最接近参考并明确差距）。
- **结构 API 现状**：0.11.0 公开 API 没有 BSR SpMV（只有 CSR↔BSR 转换），BSR SpMV 表项标注为 harness 参考内核（over public BSRMatrix fields），未修改生产公开 API；SpGEMM 生产实现融合符号/数值，相位拆解用 harness 结构镜像与独立预分配实测，均已在基线字段中标注方法。
- **Wasm 说明**：Native stub 仅作用于 native target；Wasm release 运行同一 harness，分配/进程内存字段为 `null` 并带 `allocator_available=false`，墙钟/GB/s/状态/残差等为真实 Wasm 运行值；完整 Wasm 命令与可选子集见第 8 节。
- **一致性检查**：Native SpMV 格式带输出 case 共 190 个，不匹配 0 个；各求解器状态/残差/迭代数在 JSON 中逐项可复核；本报告不包含任何估算冒充实测的数字。

## 11. 交付与验收记录

- 基线 JSON：`test_data/arch_a0_native_baseline.json`、`test_data/arch_a0_scipy_baseline.json`、`test_data/arch_a0_wasm_baseline.json`、`test_data/arch_a0_environment.json`。
- 报告生成/校验命令：`python tools/render_arch_a0_report.py --check`（应与本文件逐字一致）。
- 无生产 `.mbt` 算法/公开 API/`SparseError`/测试期望/benchmark 输入语义改动；仅新增 A0 harness/runner 与工具/报告/基线文件。
