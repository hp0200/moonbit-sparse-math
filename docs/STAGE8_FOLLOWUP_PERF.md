# 阶段 8 后续性能专项评估与基线记录

> Issue: [#143](https://github.com/hp0200/moonbit-sparse-math/issues/143)
> 分支：`perf/stage8-followup-hotpaths`（基于 main `f246061dd7a57a6608b057cabd9967e12c84736b`）
>
> 本文记录阶段 8 后续 P2/P3/P4 评估、Native release / Wasm release 微基准基线，以及
> `spmv_sell_simd` 偶发约 82 µs 波动的调查结论。所有性能数字均来自本机实际运行；
> `docs/PERFORMANCE_REPORT.md` 仍由真实矩阵基线 JSON 自动生成，未改动其生成逻辑，
> `python tools/render_performance_report.py --check` 通过；未实测项不虚构数字。

## 1. 实测环境、命令与计时口径

| 项目 | 值 |
| --- | --- |
| OS / 架构 | Windows_NT / AMD64 |
| CPU | `Intel64 Family 6 Model 183 Stepping 1, GenuineIntel`，24 个逻辑处理器 |
| MoonBit | `moon 0.1.20261218 (6ec65ea 2026-12-18)` |
| 编译器 | `moonc v1.0.0-rc3+59b6157b9 (2026-12-22)` |
| Wasm 运行器 | `moonrun 0.1.20261218 (6ec65ea 2026-12-18)` |
| Native 构建/运行 | `moon bench --release --target native` |
| Wasm 构建/运行 | `moon bench --release --target wasm`（本机可通过 `moonrun` 运行 Wasm release） |
| 仓库 `@bench` 计时口径 | `monotonic_clock`（Native 使用 `QueryPerformanceCounter`）；自动按约 100 ms 目标批量、每个 bench 10 个样本、5% winsorize；输出 `mean ± σ` 与 10 个样本的 `min … max` |
| 仓库 `@bench` 输入 | 未修改 `test/benchmark_test.mbt`：`generate_random_csr(1000, 1L)`（1000×1000、1% 稀疏度、确定性种子），向量 `x = Array::make(1000, 1.0)` |
| 重复次数 | 标准基准表为每次构建独立运行 3 轮，报告 3 轮 `mean` 的中位数与全部样本范围的全局 `min … max` |
| 热机 | 每轮 `@bench` 通过 `iter_count` 的倍增 trial 自动热机（累计超过 100 ms）；受控探针先执行 2000 次调用热机再计时 |
| 受控探针 | 同一矩阵/`sell = csr_to_sell(matrix, 2)`；用 `@bench.monotonic_clock_start/end` 计时，15 批 × 5000 次调用，报告批平均的 `min / median / max` |

> 测量期间观察到主机偶发整体降速窗口（见第 6 节）：异常窗口可能使同一轮无关基准也整体
> 变慢约 7.5–8x。下表采用无降速窗口的 3 轮 clean 数据，并保留 median 与全样本范围，不以单次极值宣称收益。

## 2. Native release 基线

### 2.1 仓库 `test/benchmark_test.mbt`（Native release，3 轮）

| 指标 | 平均值中位数 | 全样本 min … max | 说明 |
| --- | ---: | ---: | --- |
| `matmul_map` | 9.17 ms | 8.95 ms … 9.74 ms | benchmark 内 map/排序基线 |
| `matmul_spa` | 2.16 ms | 2.06 ms … 2.28 ms | benchmark 内旧 SPA 探针对照（非生产入口） |
| `spmv_scalar` | 16.76 µs | 16.06 µs … 17.94 µs | CSR 泛型 SpMV，Double |
| `spmv_simd` | 13.48 µs | 13.17 µs … 13.76 µs | CSR Double `f64x2` SIMD |
| `spmv_csr_scalar_for_sell` | 16.73 µs | 16.23 µs … 17.31 µs | Sell 组内 CSR 标量对照 |
| `spmv_sell_scalar` | 11.45 µs | 11.15 µs … 12.56 µs | SELL 标量 SpMV |
| `spmv_sell_simd` | 10.92 µs | 10.71 µs … 11.15 µs | SELL-C-2 `f64x2` SIMD |

### 2.2 生产 SpGEMM 与 Complex SpMV 探针（Native release）

| 路径 | 平均值中位数 | 全样本 min … max | 说明 |
| --- | ---: | ---: | --- |
| `@ops.matmul`（改动前生产路径） | 2.23 ms | 2.05 ms … 2.34 ms | 改动前单次 10 样本基准；旧本地同算法探针 3 轮中位数 2.32 ms（2.13–2.47 ms） |
| `@ops.matmul`（本次 bitset SPA） | 0.812 ms | 0.785 ms … 0.845 ms | 3 轮中位数；同轮旧本地探针 2.32 ms → 0.812 ms |
| `@core.spmv`（Complex 泛型路径） | 551.49 µs | 535.16 µs … 559.97 µs | 3 轮中位数；保持现有泛型实现 |
| Complex 手工字段循环候选 | 46.43 µs | 45.28 µs … 48.30 µs | 仅探针候选，未落地（见 P4） |

## 3. Wasm release 基线与对比

Wasm release 在本机可运行（`moonrun`）。下表左右分别为 Native release 与 Wasm release 的
3 轮中位数（全样本 min … max）；对比列为同一输入下的中位数比值。

| 指标 | Native release | Wasm release | Wasm / Native | Native / CSR 标量 | Wasm / CSR 标量 |
| --- | ---: | ---: | ---: | ---: | ---: |
| CSR SpMV 标量 | 16.76 µs (16.06–17.94) | 42.08 µs (40.34–44.06) | 2.51x | 1.00x | 1.00x |
| CSR SpMV SIMD | 13.48 µs (13.17–13.76) | 33.82 µs (32.94–34.94) | 2.51x | 0.80x | 0.80x |
| SELL 标量 | 11.45 µs (11.15–12.56) | 45.31 µs (43.99–47.13) | 3.96x | 0.68x | 1.08x |
| SELL SIMD | 10.92 µs (10.71–11.15) | 29.64 µs (28.78–31.29) | 2.71x | 0.65x | 0.70x |
| 生产 SpGEMM（新） | 0.812 ms (0.785–0.845) | 1.14 ms (1.11–1.17) | 1.40x | — | — |
| 生产 SpGEMM（旧本地对照） | 2.32 ms (2.13–2.47) | 2.71 ms (2.62–2.82) | 1.17x | — | — |
| Complex SpMV 泛型 | 551.49 µs (535.16–559.97) | 387.34 µs (377.80–403.43) | 0.70x | — | — |
| Complex 手动候选（未落地） | 46.43 µs (45.28–48.30) | 62.14 µs (60.34–63.68) | 1.34x | — | — |

补充：

- 改动前生产 SpGEMM 单次 10 样本基线：Native 2.23 ms（2.05–2.34 ms），Wasm 2.81 ms（2.75–2.93 ms）。
- Wasm release 上 CSR SIMD 相对 CSR 标量约快 20%（0.80x），SELL SIMD 相对 CSR 标量约快 30%（0.70x）；SELL 标量在 Wasm 上略慢于 CSR 标量（1.08x），保持原实现未强行调参。
- 受控 `spmv_sell_simd` 探针：Native `min/median/max = 10.41 / 10.62 / 10.94 µs`，Wasm `28.38 / 29.03 / 30.17 µs`。

## 4. P2：SpGEMM SPA 清理与内存访问评估（已落地）

### 4.1 评估过的方案

1. **PR-14 已评估的“touched 列列表 + 行尾排序”**：约 4.23 ms，对比原生产约 2.23 ms（约慢 1.9x），未重复该方案。
2. **完全移除 touched、逐个检查 `acc[b_col] != zero`**：正确性等价，但每行需要读取整个 `acc`（1000 个 Double，约 8 KB）而原 `touched` 只扫描 1 KB 布尔数组；实测 Native 2.33 ms（原 2.23 ms）、Wasm 2.98 ms（原 2.81 ms），约回退 4–6%，已回退。
3. **采用 64 位位图 `touched: Array[UInt64]`（落地）**：
   - 行循环外一次性分配 `(b_col_count + 63) / 64` 个 `UInt64`，对 1000 列仅需 16 words（128 B），小于原 1000 个 `Bool`；
   - 内层用 `b_col >> 6` 与 `1UL << (b_col & 63)` 设置位，累加逻辑不变；
   - 行尾只扫描非零 word，用 `bits.ctz()` 从小到大枚举出列号，天然保持输出列升序、重复坐标累加、精确零剔除语义；
   - 每行结束把 word 清零，不增加热路径堆分配、trait object/vtable、闭包或运行时证书。

### 4.2 落地前后收益

| 目标 | 改动前 | 改动后（3 轮中位数） | 同轮旧本地对照 | 结论 |
| --- | ---: | ---: | ---: | --- |
| Native production SpGEMM | 2.23 ms | 0.812 ms（0.785–0.845 ms） | 2.32 ms → 0.812 ms（约 2.86x） | 明确收益，落地 |
| Wasm production SpGEMM | 2.81 ms | 1.14 ms（1.11–1.17 ms） | 2.71 ms → 1.14 ms（约 2.38x） | 明确收益，落地 |

最终文档基线（0.11.0 同步）：`moon check --target all --deny-warn`、`moon test`（native/wasm 441/441、wasm-gc/js 427/427）、`moon test test` 437/437、Harness small/medium 130/130 均通过；本阶段 SpGEMM 输出排序、重复合并与零剔除语义不变。

改动文件：`src/ops/spgemm.mbt`。由于行号变化，已同步 `tools/mutate.py` 中 SpGEMM 锚点（算术/关系/累加 47 行、关系 57 行）并执行对应 5 个变异体验证（5/5 killed），合并后的 `tools/mutation-report.json` 保持 **70/70 killed（100%）**；`python tools/mutate.py --dry-run` 通过。

## 5. P3：Sell-C-σ 内联边界与布局评估（保持原实现）

- PR-14 已评估的“去掉 `sorted_y` 临时数组直接写 `y`”约 10.85 µs，与基线持平，未重复。
- 本次评估了**循环外提数组引用与长度**（`values`/`col_indices`/`x.length()`/`values.length()`/`col_indices.length()` 及 `rows`/`sigma` 局部化），分别测试标量路径和 SIMD 路径，保持 slice-major 访问和异常布局返回 `[]` 的行为不变：

| 候选 | Native 基线 → 候选 | Wasm 基线 → 候选 | 结果 |
| --- | ---: | ---: | --- |
| `spmv_sell_scalar` 局部化 | 11.48 µs → 13.74 µs（回退约 20%） | 45.23 µs → 35.32 µs（约 -22%） | 跨目标不一致，回退 |
| `spmv_sell_simd` 局部化 | 10.70 µs → 11.23 µs（约 +5%） | 29.64 µs → 26.63 µs（约 -10%） | 跨目标不一致，回退 |

同轮 CSR 对照也随之波动，且没有同时稳定改善 scalar 与 SIMD 的收益；为避免破坏既有 SIMD 内核或引入不安全边界跳过，本次**不修改** `src/core/sell_matrix.mbt`，保留原有标量/SIMD 实现与矩形契约。

## 6. P4：Complex SpMV 泛型 `SparseRing` 路径评估（保持泛型实现）

- 基线：Complex 泛型 `@core.spmv` Native 551.49 µs（3 轮中位数），Wasm 387.34 µs。
- 开销来源：检查生成 C 可见 Native 已按 Complex 单态化 `spmv`（无额外 trait object/vtable），但 `Array[Complex]` 是对象指针数组，且每次 `Complex` 算术都调用 `Complex::new` → `moonbit_malloc` 分配新对象并伴随引用计数。泛型循环中每个非零元执行 `values[k] * x[col]` 与累加，产生 2 次 Complex 堆分配。
- 对比候选（仅探针，未提交接口）：在测试包中手工按 `real/imag` 字段直接累加 `sum_real/sum_imag`，与现有泛型结果逐元素误差 < 1e-12（探针断言通过）。其性能为 Native 46.43 µs（约 11.9x）、Wasm 62.14 µs（约 6.2x）。
- 结论：该收益必须通过按标量类型的专用化入口或修改公开 trait/`Complex` 布局才能暴露给调用方，违反“不改变公开 API、类型布局、算子语义与 `SparseRing` 公开契约”的约束；不新增隐藏/公开特化入口，保留现有泛型实现。

## 7. `spmv_sell_simd` 约 82 µs 波动调查

### 7.1 可复现测量方案

保持 benchmark 输入不变：`matrix = generate_random_csr(1000, 1L)`、`x = Array::make(1000, 1.0)`、`sell = csr_to_sell(matrix, 2)`。

- 仓库 `@bench`：`moon bench --release --target native test/benchmark_test.mbt -i 2` 或完整 `moon bench --release --target native`；Wasm 同命令换 `--target wasm`。
- 受控探针：独立临时测试先热机 2000 次，再用 `@bench.monotonic_clock_start/end` 跑 15 批 × 5000 次只测 `spmv_sell_simd`，输出 `min/median/max`；另做过 200 批 × 5000 次（约 10 s）持续测量与 `b.keep` / 原生直调对照。
- 附加验证：clean build（`moon clean` 后重建）、增量构建、Native release/debug、Wasm release/wasm-gc、`--no-parallelize`、单测与整包运行，以及 Native 运行时 `moonbit_cycle_collection_threshold()` 探针。

### 7.2 观测结果

- 正常状态下：Native `@bench` 约 **10.7–11.0 µs**，Wasm 约 **28.8–30.7 µs**；受控探针 Native median **10.62–10.78 µs**（min 10.41、max 11.44）；10 s 持续 200 批探针 `slow_count = 0`，median 10.78 µs；`b.bench`、手工 `b.keep` 与原生直调均约 10.8–11.0 µs。
- 异常窗口确实出现：在一次连续压测中，Native `@bench` 的 `spmv_sell_simd` 报 **83.58 µs**（范围 62.43–86.96 µs）及 **93.13–94.66 µs**（范围 72.22–100.99 µs，与历史记录中的 82–95 µs 一致）；同一时段受控原生直调探针仍为 10.5–10.6 µs。又如在 Wasm 连续整包运行中，后续轮次**所有无关指标**同时整体放慢约 7.5–8x（如 `spmv_scalar` 303–315 µs 对比正常 40–42 µs，`matmul_map` 70 ms 对比正常 10.7 ms，`spmv_sell_simd` 228–233 µs 对比正常 29–30 µs），clean 重建后首轮恢复 10.82 µs，随后连续 8 次运行均稳定在 10.79–11.04 µs。
- Native cycle collection threshold 探针在基准后保持 0，未见 root buffer 触发；无 panic、错误结果或正确性变化。

### 7.3 根因结论

该异常不是 `spmv_sell_simd` 内核回归：同一源码在 clean build、增量构建、Native/Wasm/wasm-gc、隔离/整包与受控探针中均稳定得到约 10–11 µs（Native）/29 µs（Wasm）；异常轮次同时使**无关内核**发生近似统一的 7.5–8x 放大（Wasm 全指标；历史记录中 `elementwise_mul`/`diag_scale`/`get_row_slice` 也同步变慢），符合主机/虚拟化环境的 CPU 频率/调度/资源竞争或测量窗口噪声，而非 SELL 算法变化。`@bench` 使用墙钟时间与约 100 ms 批平均、且不固定 CPU 频率/亲和性，环境状态漂移时 trial 估算的 `batch_size` 还会与后续样本速度不一致（因此出现 `in 10 × 10093 runs` 却报约 90 µs 的现象），会放大这类测量噪声；未修改 `@bench` 框架，也未硬改 SpMV 内核。建议后续使用隔离命令、连续多轮取 median/min/max，并同轮对照 CSR/标量指标判断是否属于环境整体降速。

## 8. 复现命令与前提

```bash
# Native release 标准基准（CSR SpMV scalar/SIMD、Sell scalar/SIMD、benchmark 内 SpGEMM 对照）
moon bench --release --target native

# Wasm release 标准基准（本机具备 moonrun 即可）
moon bench --release --target wasm

# 单测校验/隔离运行 Sell 组
moon bench --release --target native test/benchmark_test.mbt -i 2

# 生产 @ops.matmul / Complex SpMV 基线与候选探针：
# 在 test 包临时加入使用同一 generate_random_csr(1000, 1L) 的 @bench 测试后运行
moon bench --release --target native test/perf_probe_test.mbt
moon bench --release --target wasm test/perf_probe_test.mbt
# 探针验证后已删除；仓库现有 test/benchmark_test.mbt 输入未改动。
```

Wasm release 前提：当前工具链包含 `moonrun`（本机 `0.1.20261218`），无需额外 wasmtime；若换环境缺少 Wasm 运行器，应保持对应项为“待本地运行”并补齐上述命令。`docs/PERFORMANCE_REPORT.md` 保持由真实矩阵基线 JSON 驱动，本次未改动 `test_data/*_baseline.json`，其中既有 `image_interp` SELL 待运行占位未虚构回填。

## 9. 验证摘要

- `moon check --target all --deny-warn`：exit 0
- `moon test test --target native`：437/437（0.11.0 最终基线）
- `moon test --target native` / `--release`：441/441（0.11.0 最终基线）
- `moon test --target all`：wasm 441/441、wasm-gc 427/427、js 427/427、native 441/441（0.11.0 最终基线）
- Harness：small 130/130、medium 130/130
- Mutation：`python tools/mutate.py --dry-run` 通过；SpGEMM 5 个受影响变异体 5/5 killed，`tools/mutation-report.json` 70/70（100%）
- 报告：`python tools/render_performance_report.py --check` 通过
- 格式：`moon fmt --check src/ops/spgemm.mbt` 通过
- 证明：Windows `moon prove` 路径问题不影响既有门槛，使用既有 `moonc-prove.exe -prove-whyml ... -why3-config ...` 回退验证得到 `valid = 4`（仅为 `FixedArray<Int32>` 模型证书，不代表生产代码证明）
