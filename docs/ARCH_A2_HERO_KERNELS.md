# 架构优化 A2：英雄内核（Native 线程池 + Wasm V128/Worker、SELL/BSR 主路径、SpGEMM 两阶段）

> 本文件记录 Issue #184（A2）的真实实现落点、公开 API、路由/回退语义、测试覆盖与本地实测结果。A2 不实现 A3–A5（求解管线重写、WebGPU、最终叙事）；不改变既有公开 API 默认行为、`SparseError`、既有测试期望、benchmark 输入或 P-01 阻塞说明；不引入 BLAS/LAPACK/METIS/MKL。

## 1. 环境与工具链

- 分支：`perf/arch-a2-hero-kernels`（基于 A1 提交 `2056a94`，本地 `main` 此前在 A0 提交 `23c871b`；A1 已在远端合并，本地 GitHub 拉取曾因网络不可达失败，A2 直接在 A1 提交上开发）。
- 工具链：`moon 0.1.20261218 (6ec65ea)`、`moonc v1.0.0-rc3+59b6157b9`、`moonrun 0.1.20261218`。
- 主机：Windows 11，Intel64 Family 6 Model 183 Stepping 1，逻辑线程 `24`（`NUMBER_OF_PROCESSORS=24`）。
- 核心算法全部位于 MoonBit `.mbt`；`src/runtime/native_stub.c` 仅提供原生对齐探针与 C 线程池 ABI/调度胶水；JS extern 仅用于能力探测与共享协议边界。

## 2. 模块落点

| 文件 | 内容 |
| --- | --- |
| `src/core/vector_kernels.mbt` | 共享向量内核：`kernel_dot_range_{scalar,simd}`、`kernel_norm2_sq_range_{scalar,simd}`、`kernel_axpy_range_{scalar,simd}`、`kernel_dot`、`kernel_norm2`、`kernel_axpy`（`f64x2` 双累加器 + 标量尾） |
| `src/runtime/hero_common.mbt` | `HeroKernelConfig`、`HeroKernelReport`、`HeroKernelResult[T]`、`HeroAutoTuner` 及其统计、`HeroKernelEngine`（持有 Workspace/SymbolicPlan/自动调优缓存/计划缓存） |
| `src/runtime/hero_util.mbt` | FixedArray/Array 转换、内容+结构 CSR 指纹（计划缓存防陈旧）、计时辅助、状态检查 |
| `src/runtime/hero_csr.mbt` | CSR 行块兼容 SIMD/标量内核与 native 回调 |
| `src/runtime/hero_sell.mbt` | 对齐 `HeroSellMatrix`（`AlignedBlock` 存储 64B 对齐/逻辑分块回退）、SELL-C-σ σ=2/4/8 SIMD 与标量内核、native 回调 |
| `src/runtime/hero_bsr.mbt` | 对齐 `HeroBsrMatrix`（块扁平存入 `AlignedBlock`）、BSR b=2/4 SIMD 与通用标量内核、边界列/行保护、native 回调 |
| `src/runtime/hero_spmv_engine.mbt` | `spmv_csr`/`spmv_sell`/`spmv_bsr`/`spmv_bsr_csr`/`spmv_with_format`/`spmv_auto`；对齐/阈值/自动调优/负优化回退/线程调度；顶层 `hero_spmv_*` |
| `src/runtime/hero_vector.mbt` | `HeroKernelEngine::{dot,norm2,axpy}`、统一分块、确定性顺序/成对树归约、native 回调、`hero_dot/norm2/axpy` |
| `src/runtime/hero_spgemm.mbt` | 两阶段 SpGEMM：`SymbolicPlan` 符号缓存 + Workspace 复用的数值阶段（并行/串行），预分配 scratch、单次精确大小输出，零消除与 `@ops.matmul` 一致 |
| `src/runtime/parallel.mbt` | Native 线程池配置/统计/FFI 分发（非 native 显式桩）、平衡行块/块起始规划 `runtime_balanced_chunk_starts`、线程阈值判定 |
| `src/runtime/wasm_worker.mbt` | Wasm/JS Worker/SharedArrayBuffer/Atomics 能力探测、`WasmChunkMessage` 编解码协议、SharedArrayBuffer 布局、分块消息生成、`plan_wasm_worker_job` 单线程显式回退计划 |
| `src/runtime/native_stub.c` | 对齐 helpers + 持久 Native 线程池（Win32 `CreateThread`/CRITICAL_SECTION/CONDITION_VARIABLE，非 Windows pthread 分支）、原子动态取块、静态均衡分块、按 worker 计数统计、事件/向量/CSR/SELL/BSR/SpGEMM 分发 wrapper |
| `src/runtime/backend.mbt` | `CoreSimdBackend` 接入 hero SpMV（保留 A1 名称与 SpMV-only 契约）；新增 `HeroKernelBackend`（六操作）；新增 `HeroCapabilities`/`probe_hero_capabilities`（真实并行池功能探针）；`BackendRouter` 新增 `route_*_hero` 容差/确定性/回退 |
| `src/solvers/{solver,gmres,bicgstab,package1_common,eigen,solver_report_ext}.mbt` | 求解器点积/范数/axpy 循环接入 `@core.kernel_*`（SIMD/V128 内核复用） |
| `src/runtime/native_stub.c` 外 `lib.mbt` | 根门面 `pub using @core` 重导出向量内核、`pub using @runtime` 重导出全部 A2 类型/函数 |

`.mbti` 由 `moon check` 自动生成并提交。

## 3. 公开 API 摘要

### 3.1 SpMV

- `HeroSellMatrix::from_csr(csr, sigma)` / `from_sell(sell)`；访问器 `rows/cols/sigma/block_count/padded_nnz/alignment_mode/is_address_aligned/fingerprint`。
- `HeroBsrMatrix::from_csr(csr, block_size)` / `from_bsr(bsr)`；访问器 `rows/cols/block_size/block_rows/block_count/padded_nnz/alignment_mode/is_address_aligned/fingerprint`。
- `HeroKernelEngine::spmv_csr/spmv_sell/spmv_bsr/spmv_bsr_csr/spmv_with_format/spmv_auto` 返回 `Result[HeroKernelResult[Array[Double]], SparseError]`；`HeroSpmvFormat::{Auto,SellCsr,BsrAligned,CsrChunk}`。
- 顶层便捷函数：`hero_spmv_csr`、`hero_spmv_sell`、`hero_spmv_bsr`、`hero_spmv_bsr_csr`、`hero_spmv_auto`。
- `HeroKernelReport` 暴露 `kernel/format/use_simd/use_parallel/effective_threads/chunk_count/aligned/deterministic/fallback_reason/simd_decision`。

### 3.2 两阶段 SpGEMM

- `HeroKernelEngine::spgemm_symbolic/spgemm_numeric` 与顶层 `hero_spgemm_symbolic`、`hero_spgemm_numeric`。
- 符号阶段走 `SymbolicPlan::spgemm_pattern`（结构指纹+参数缓存；命中/未命中统计可查询）；数值阶段从 Workspace 复用 `hero.spgemm.scratch`、`hero.spgemm.acc`/`worker_acc`、`hero.spgemm.touched`/`worker_touched`，按 symbolic `row_ptr` 写入预分配 scratch，再一次性分配精确大小结果数组，无动态 push 扩容；零元按 `@ops.matmul` 语义省略。

### 3.3 向量与线程运行时

- `HeroKernelEngine::{dot,norm2,axpy}` 与顶层 `hero_dot/norm2/axpy`；`HeroKernelConfig` 含 `threads/min_parallel_work/min_simd_work/deterministic/tolerance/allow_simd/allow_parallel`。
- `parallel_default_max_threads`、`parallel_set_max_threads`、`parallel_max_threads`、`parallel_stats`、`parallel_worker_chunk_count`、`parallel_target_is_native`、`parallel_effective_threads`、`runtime_balanced_chunk_starts`、`ParallelPoolStats`。
- `HeroAutoTuner` / `HeroAutoTuneEntry` / `HeroAutoTuneStats`（`lookup/record/clear/stats`）。

### 3.4 后端与 Wasm Worker 协议

- `HeroKernelBackend::{new,with_config,engine,capabilities}` 六操作 `ComputeBackend` 实现。
- `probe_hero_capabilities()` → `HeroCapabilities`（真实并行池功能探针、`native_pool_probe_ok/threads/chunks/active_workers`、SIMD/对齐/Wasm Worker 能力）。
- `BackendRouter::{route_spmv_hero, route_spgemm_symbolic_hero, route_spgemm_numeric_hero, route_dot_hero, route_axpy_hero, route_norm2_hero}` 支持 `tolerance` 与 `deterministic` 参数。
- `probe_wasm_worker_capabilities()` → `WasmWorkerCapabilities`；`WasmWorkerConfig::{default,new}`、`plan_wasm_worker_job(n_elements, config)`、`WasmWorkerPlan`、`WasmWorkerMode::{SharedArrayBufferWorker,SingleThreadFallback}`。
- 协议：`wasm_worker_protocol_magic/version/message_words`、`wasm_worker_opcode_code/decode`、`WasmChunkMessage`、`wasm_worker_pack_message/unpack_message`、`wasm_worker_shared_layout`、`wasm_worker_build_messages`。

## 4. 路由、对齐与自动回退语义

1. **布局主路径**：对齐 SELL-C-σ（`AlignedBlock` 64B 原生验证/非原生逻辑分块回退）与对齐 BSR 为主路径；CSR 分块作为兼容路径；`spmv_auto` 按平均行非零数选择 σ=2（短行）或 σ=4（长行），若 SELL 填充比超过 3.0 则回退 CSR 分块并报告原因；计划缓存键使用结构+值位模式内容指纹，防止就地数值修改命中陈旧计划。
2. **Native 并行**：持久线程池按 `threads` 配置创建真实 OS 线程（上限 64）；任务分块按累计非零量静态均衡（`runtime_balanced_chunk_starts`），worker 通过原子计数器动态取块实现再次负载均衡；工作量为零/低于 `min_parallel_work`/线程数 1/非 native 时自动串行；默认并行阈值 `1_000_000`（可配置），小任务不启线程池。`parallel_stats` 提供 `threads_created/last_chunks/last_effective_threads/active_workers/total_parallel_calls/total_serial_calls/total_chunks_executed` 与每 worker 块数。
3. **SIMD 负优化自动回退**：`HeroAutoTuner` 以矩阵内容指纹+格式+σ/块大小缓存决策：
   - 规模 ≥ 4096 时对完整串行 SIMD 与标量内核各测 2 轮取最小耗时，仅当 `simd_us <= scalar_us * required_ratio` 才启用 SIMD；
   - `required_ratio = 0.98`（一般路径），SELL σ=2 且平均填充行非零 < 12 时为 `0.75`；
   - 此外对 SELL σ=2 且平均填充行非零 < 12 设置结构性负优化保护（直接标量回退并写入缓存），覆盖 A0 暴露的 `turon_m` SELLσ2 负优化区间；CSR/BSR/SELL 的测量拒绝均写入 `fallback_reason/simd_decision`；
   - `HeroKernelEngine::clear_autotune()` 清空缓存与统计。
4. **归约与容差**：向量点积/范数按块写 partials 后归约；`deterministic=true` 严格按 chunk 顺序累加，`false` 使用确定的成对树归约；SpMV/SpGEMM 每行/块结果独立，多线程写不相交槽位，溢出/非有限值写 per-chunk status 后返回 `NumericalBreakdown`。`BackendRouter` 对候选与 Portable 结果按 `tolerance` 比较，不一致/报错/不支持/低于阈值/无对齐/PortableOnly 均显式 `fallback_reason` 并回退且递增计数。
5. **Wasm**：内核在 wasm 目标使用同一 `f64x2` V128 intrinsic 路径；`probe_wasm_worker_capabilities` 在 `js` 目标用真实 JS 全局探针检查 `SharedArrayBuffer/Worker/Atomics/hardwareConcurrency`，在原始 `wasm`/`wasm-gc` 目标无 JS 绑定时如实返回不可用与原因。`plan_wasm_worker_job` 仅当能力可用且元素数/每 worker 块数达到阈值才选择 `SharedArrayBufferWorker`，否则返回 `SingleThreadFallback` 并带明确原因（绝不静默假并行）。消息协议编码 `[magic,version,job_id,chunk_id,op_code,start,end,sequence]` 并校验畸形输入；共享布局为 16 词控制头 + 每块 f64 partial（2 词）+ 每块 status（1 词）。

## 5. 测试覆盖

新增测试：
- `test/arch_a2_kernels_test.mbt`（3）：CSR/SELL/BSR 串并行冒烟、向量内核串并行、两阶段 SpGEMM 符号缓存与数值对拍。
- `test/arch_a2_extra_test.mbt`（7）：CSR/SELL(σ2/4/8)/BSR(b1/2/3/4)/LIL/DIA/矩形/空/0列；SIMD 阈值/标量/负优化结构性回退/自动调优缓存/清空；Native 线程池真实并行、块统计与负载分配、SELL/BSR/向量并行；两阶段 SpGEMM 缓存命中、Workspace 复用（reuse 增长/grow 不增长）、零消除、维度错误；后端路由 hero/策略/阈值/容差/确定性、`HeroKernelBackend`、CoreSimdBackend 兼容、能力探测、根门面重导出；Wasm Worker 协议/Opcodes/畸形输入/共享布局/消息生成/阈值回退；畸形/非有限/溢出/维度/空向量/固定种子随机跨格式与 SpGEMM 对拍。

验证基线（最终复测）：`moon test test --target native` 463/463；`moon test --target native` 467/467；`moon test --target native --release` 467/467；`moon test --target wasm` 467/467；`moon test --target all` 实测 wasm 467/467、wasm-gc 453/453、js 453/453、native 467/467；`moon check --target all --deny-warn`、`moon fmt --check` 通过；harness small/medium 均 130/130；完整 mutation `moon test` baseline 通过且 70/70 killed（100%，见 `tools/mutation-report.json`）；`prove_windows.ps1` 4 valid / 0 invalid；`render_performance_report.py --check`、`render_arch_a0_report.py --check` 通过。

## 6. 本地实测（真实执行，不虚构）

测量工具：`tools/arch_a2_runner`（Native/Wasm release，逐矩阵独立进程运行，避免跨矩阵堆状态干扰；固定向量 `x[i]=(i%5)-2`；每个内核 warmup 后取 `iters` 次样本中位数；`A0` 列为同机同次运行旧内核，同时对照 `docs/ARCH_A0_BASELINE.md` 固化基线）。

命令：

```bash
moon run tools/arch_a2_runner --target native --release -- --threads=8 --iters=3 test_data/real/turon_m.mtx
moon run tools/arch_a2_runner --target wasm --release -- --threads=1 --iters=2 --spgemm --spgemm-iters=1 test_data/real/fv1.mtx
```

### 6.1 Native release SpMV（ms，中位数；8 线程；每矩阵独立进程）

| 矩阵 (nnz) | A0 CSR 标量 | A0 CSR SIMD | A0 SELLσ2 标量 | A0 SELLσ2 SIMD | A2 SELLσ2 | A2 SELLσ4 | A2 BSR b2 | A2 BSR b4 | A2 auto | A2 CSR chunk | 最大 rel L2 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `turon_m` (1,690,876) | 3.7717 | 2.7050 | 2.7185 | 2.5689 | **0.9606**（标量回退并行） | **0.9099**（SIMD 并行） | 1.4172 | 2.6194 | 9.6562* | 9.5763 | 0 |
| `thermomech_dM` (1,423,116) | 3.3767 | 2.9172 | 2.9547 | 2.6127 | **1.0928**（标量回退并行） | **0.8753**（SIMD 并行） | 1.5151 | 3.3547 | 7.8464* | 8.1877 | 0 |
| `twotone` (1,224,224) | 2.2511 | 1.5513 | 2.1385 | 2.2047 | **0.6110**（标量回退并行） | **0.4290**（SIMD 并行） | 0.8169 | 2.5074 | 6.5092* | 6.3775 | 0（与 7.91e-17） |
| `image_interp` (711,683) | 1.9141 | 1.6288 | 2.2738 | 2.1763 | 2.1811（标量回退串行） | **1.6173**（SIMD 串行） | **0.9164**（SIMD 并行） | 1.2170 | 5.7422* | 5.4493 | 0 |
| `fv1` (85,264) | 0.1869 | 0.1313 | 0.1020 | 0.0911 | 0.0996（标量回退串行） | **0.0675** | 0.0877 | 0.1296 | 0.4658* | 0.4709 | 0 |
| `adder_dcop_03` (11,148) | 0.0321 | 0.0232 | 0.0167 | 0.0160 | 0.0188（标量回退串行） | 0.0156 | 0.0186 | 0.0458 | 0.0680* | 0.0679 | 0 |

说明：
- `A2 auto` 列（带 `*`）包含每次调用对输入 CSR 的完整有限性/结构校验、内容指纹计算与缓存键查找（用于安全复用 SELL 计划），在真实矩阵上明显高于显式计划调用（`spmv_sell`/`spmv_bsr`：调用方持有已验证计划，无此开销）；显式计划路径才是 A2 主路径性能数字。A0 基线表来自 `docs/ARCH_A0_BASELINE.md` 的固化值（如 `turon_m` CSR 标量 3.490 ms、SELL σ2 标量/SIMD 2.653/2.594 ms、BSR b2/b4 13.07/17.76 ms），本次同机复测旧内核数值与其一致量级。
- 负优化回退验证：A0 报告中 `turon_m` SELLσ2 pair 实测 5.63x 负优化（标量 3.379 ms vs SIMD 19.016 ms，见 `docs/ARCH_A0_BASELINE.md` 第 2 节）。A2 运行 `turon_m` 时 `a2_sell2` 报告 `kernel=spmv_sell_scalar_parallel simd=false fallback="SIMD fallback: SELL-C-sigma structural negative-SIMD guard: sigma=2 avg padded nnz/row=8.902929592889787 < 12; scalar fallback (turon_m-like short-row regime)"`，自动走标量并行（0.9606 ms），不再进入默认 SIMD 路径；同时 CSR SpMV 自动调优测得 `simd_us=1882.2 scalar_us=1702.6 required_ratio=0.85` 并拒绝 SIMD 回退标量；SELL σ4 自动调优测得 `simd_us=1161.9 scalar_us=1877.3` 接受 SIMD。
- 其他矩阵也验证了自动调优：例如 `image_interp` 上 SELL σ4 串行 SIMD 接受（551.9 vs 1197.1 us），BSR b2/b4 接受 SIMD 并行；Wasm `fv1` 上 SELLσ4/BSR b2 因实测 SIMD 较慢被自动调优拒绝回退标量，BSR b4 接受 SIMD。

### 6.2 两阶段 SpGEMM（Native release，8 线程）

| 矩阵 | A0 文档 `@ops.matmul` | 同次旧 matmul | Hero 符号首次 / 缓存 | Hero 数值首次 / 热缓存 | 输出 nnz | 模式/数值一致 | 路径 |
| --- | ---: | ---: | --- | --- | ---: | --- | --- |
| `fv1` A*A | 3.540 ms | 3.6521 ms | 3.2800 / 0.7937 ms | 3.5396 / **2.8849 ms** | 234,256 | `same_pattern=true, rel_l2=0` | 串行（工作 404k < 1M 阈值） |
| `adder_dcop_03` A*A | 14.96 ms | 14.1442 ms | 8.8643 / 1.3226 ms | 13.9568 / **10.9487 ms** | 1,790,596 | `same_pattern=true, rel_l2=0` | 并行 8 线程 32 块 |

### 6.3 向量内核（Native/Wasm release，真实矩阵向量长度）

- Native（`turon_m` 长度 189,924）：`dot` 标量 0.0996 ms → SIMD `kernel_dot` 0.0987 ms（内存带宽主导，几乎持平）；`axpy` SIMD 0.4483 ms；`norm2` 标量平方和 0.0795 ms → hero `norm2`（含输入有限性校验）0.4504 ms；`thermomech_dM` 上 `dot` 0.0940 → 0.0888 ms、`norm2` 0.0854 → 0.4787 ms（含校验）。Hero 引擎在默认阈值 `min_parallel_work=1,000,000` 下小向量自动串行，避免小任务线程开销。
- Wasm release（`fv1` 长度 9,604）：`kernel_dot` 标量 0.01765 ms / SIMD 0.0227 ms（V128 路径真实执行；该规模下 V128 略慢，SpMV 自动调优已如实拒绝负优化路径）；Hero `spgemm_numeric` 热缓存 4.2817 ms vs 旧 matmul 13.3651 ms（3.1x），`same_pattern=true, rel_l2=0`。
- 求解器复用：`src/solvers` 中 `dot_product`/`gmres_dot`/`gmres_norm`/`bicgstab_dot`/`pkg1_dot`/`pkg1_norm(_sq)`/`eigen_dot`/`solver_report_dot` 已改为调用 `@core.kernel_dot/kernel_norm2*`；`cg_solve` 主迭代 x/r 更新调用 `@core.kernel_axpy_range_simd`。全套 solver 测试通过。

### 6.4 Wasm 实测与 Worker 环境边界

- `moon run tools/arch_a2_runner --target wasm --release -- ... test_data/real/fv1.mtx` 实测成功（V128 路径可运行）：`a0_csr_scalar=0.3390 ms`、`a0_csr_simd=0.2670 ms`、`a2_sell4` 自动调优拒绝 SIMD 走标量 `0.1372 ms`、`a2_bsr4` 接受 SIMD `0.2141 ms`、`a2_sell2` 结构性保护标量 `0.1568 ms`，SpGEMM 如上；Wasm 能力探测明确返回 `wasm_worker_available=false`、原因 “raw wasm target has no SharedArrayBuffer/Worker host binding compiled; explicit single-thread V128 chunk fallback”。
- 本机 `moonrun`/Node 环境没有 `SharedArrayBuffer + Worker + Atomics` 组合（`probe_wasm_worker_capabilities()` 的实时探针为 false），因此 Wasm Worker 并行路径按设计自动回退单线程并带显式原因；协议编解码、共享缓冲布局、消息生成与 `plan_wasm_worker_job` 阈值/能力回退均通过单元测试覆盖。浏览器/宿主若提供 `SharedArrayBuffer/Worker/Atomics`，`js` 目标能力探针会返回可用并计划 `SharedArrayBufferWorker` 模式；实际浏览器 Worker 宿主消息循环需由宿主页面提供（本机未实测浏览器 Worker 计算，不虚构浏览器性能数字，不把未实测项标为已验证）。
