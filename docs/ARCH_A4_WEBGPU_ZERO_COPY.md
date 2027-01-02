# 架构优化 A4：WebGPU 可选卸载与端到端零拷贝管线

> 本文件记录 Issue #188（A4）的真实实现落点、公开 API、WebGPU 可选卸载/回退策略、流式解析与零拷贝/单次拷贝口径、Demo 部署前提、真实 GPU 对拍结果、测试覆盖与限制。A4 只做可选 WebGPU 卸载与零拷贝管线；不做 A5，不改动既有公开 API 默认行为、`SparseError` 语义、既有测试期望或 benchmark 输入，保留 Portable 标量兜底，不引入 BLAS/LAPACK/METIS/MKL。核心调度、WGSL 生成、流式解析与零拷贝路径均在 MoonBit `.mbt` 中实现；C 只做 ABI/内存/线程胶水，JS 只做 WebGPU API plumbing 与加载/展示。

## 1. 环境与工具链

- 分支：`perf/arch-a4-webgpu-zerocopy`，基线 `2e70314`（A3 PR #187 已合并；A3 提交 `f4b9aad`，A2 合并 `dd9c90b`）。
- 工具链：`moon 0.1.20261218 (6ec65ea)`、`moonc v1.0.0-rc3+59b6157b9`、`moonrun 0.1.20261218`。
- 主机：Windows 11，Intel64 Family 6 Model 183，逻辑线程 `24`。
- 浏览器/运行时：Node `v24.22.1`（无 `navigator.gpu`，`Worker` 未定义，`SharedArrayBuffer` 存在）；Microsoft Edge `159.0.4402.78`（headless CDP；本机 GPU 为 Intel UHD + RTX 5060，无头 Edge 实际选到 adapter `vendor=intel, architecture=gen-12lp`）。
- 目标范围：WebGPU 卸载仅在 `js` 目标可用（浏览器或带 `navigator.gpu` 的 JS 宿主）；`native` / `wasm` / `wasm-gc` 显式报告不可用并返回 Portable 结果，不虚构 GPU 路径。

## 2. 模块落点

| 文件 | 内容 |
| --- | --- |
| `src/core/streaming_io.mbt` | 流式分块解析：`parse_mtx_chunks`、`parse_csv_chunks`、`read_text_file_chunks`、`mtx_visit_chunks`、`csv_visit_chunks` 及 `MtxChunkVisitMeta`/`CsvChunkVisitMeta`；不拼接全文，支持任意分块与跨行断点，语义/错误文本与原 parser 一致 |
| `src/runtime/webgpu_plan.mbt` | `WebGpuOperation`、`WebGpuBufferBinding`、`WebGpuBufferLayout`、`WebGpuDispatch`、`WebGpuKernelStage`、`WebGpuKernelPlan`、`WebGpuPreconditionerPlan`、`WebGpuReadbackCheck`；WGSL 生成（SpMV、dot partial/finalize、norm2 partial/finalize、axpy、Jacobi、Polynomial init/step）；计划构造与尺寸/Workgroup 校验；向量/标量容差对拍 |
| `src/runtime/webgpu_backend.mbt` | `WebGpuCapabilities`、`WebGpuOffloadConfig`、`WebGpuExecutionInfo`、`WebGpuResult[T]`、`WebGpuBackendStats`、`WebGpuBackend`、`probe_webgpu_capabilities`；JS host `globalThis.__mbtSparseWebGpuHost` 仅做 WebGPU buffer/pipeline/dispatch/readback 与 validation error scope |
| `src/runtime/zero_copy_core.mbt` | 外部/对齐缓冲区类型（`ExternalByteBuffer`、`ExternalI32Buffer`、`NativeRawBuffer`、`ZeroCopyVector`、`ZeroCopyCsrView` 等）、拷贝/峰值报告、Native raw pointer FFI、JS TypedArray/SharedArrayBuffer 视图与元素读写、CSR/向量导入、直接 SpMV/dot/norm2/axpy/PCG、显式导出与边界校验 |
| `src/runtime/zero_copy_stream.mbt` | `ZeroCopyPipelineEngine` 与流式解析到 Workspace CSR 的零中间物化管线：`zero_copy_parse_mtx_chunks/csv_chunks`、`zero_copy_parse_mtx_file/csv_file`、`ZeroCopyStreamParseReport/Result` |
| `src/runtime/workspace.mbt` | Workspace 新增 64B 对齐槽位：`WorkspaceAlignedStats`、`temp_aligned_block`、`aligned_slot_count`、`aligned_stats`、`reset_peak_memory` |
| `src/runtime/memory.mbt` | `BufferPool::reset_peak_live_bytes` |
| `src/runtime/native_stub.c` | Native raw pointer 分配/释放/对齐检查/读写胶水（带 8 字节头保存 malloc 基址以支持任意对齐） |
| `src/runtime/moon.pkg` | 仅 `#cfg(target="js")` 导入 `moonbitlang/core/async/js_async` 与 `moonbitlang/core/json`，保持 native/wasm 无新增公共依赖 |
| `lib.mbt` | 根门面重导出 A4 新增 core/runtime 类型与函数 |
| `test/arch_a4_webgpu_zero_copy_test.mbt` | A4 单元测试（9 个；按 target 条件启用） |
| `tools/arch_a4_webgpu_runner/` | JS 可执行 WebGPU/零拷贝测量入口（输出 JSON 报告到 DOM `#out`、`globalThis.__a4Result` 与 `a4-done` 事件） |
| `tools/run_arch_a4_webgpu_edge.mjs` | 可复现无头 Edge/Chromium 验证脚本（构建 runner 后用 CDP WebSocket 等待异步报告并做规则断言） |
| `examples/arch_a4_webgpu_demo.html` | 中文展示页：加载 MoonBit 生成的 runner JS，仅渲染 JSON 报告与能力/回退信息 |

## 3. 公开 API 摘要

### 3.1 WebGPU 计划与 WGSL

- `WebGpuOperation::{WebGpuSpmvCsr,WebGpuDot,WebGpuAxpy,WebGpuNorm2,WebGpuPreconditionerApply}`。
- 布局/计划类型：`WebGpuBufferBinding`、`WebGpuBufferLayout`（`binding(name)`）、`WebGpuDispatch`、`WebGpuKernelStage`、`WebGpuKernelPlan`、`WebGpuPreconditionerPlan`、`WebGpuReadbackCheck`。
- WGSL 生成器：`webgpu_generate_spmv_wgsl`、`webgpu_generate_dot_partial_wgsl`、`webgpu_generate_dot_finalize_wgsl`、`webgpu_generate_norm2_partial_wgsl`、`webgpu_generate_norm2_finalize_wgsl`、`webgpu_generate_axpy_wgsl`、`webgpu_generate_precond_jacobi_wgsl`、`webgpu_generate_poly_init_wgsl`、`webgpu_generate_poly_step_wgsl`。
- 计划入口：`webgpu_plan_spmv`、`webgpu_plan_dot`、`webgpu_plan_norm2`、`webgpu_plan_axpy`、`webgpu_plan_preconditioner_apply`（默认 `workgroup_size=256`，要求为 2 的幂且 `<= 1024`；负尺寸/非法参数返回 `DimensionMismatch`；Jacobi 与 Polynomial 有真实内核计划，IC0/ILU0/SSOR/ILUT/BlockJacobi 显式 `supported=false` 并附原因）。
- 对拍：`webgpu_compare_vectors(expected, actual, tolerance)`、`webgpu_compare_scalars(expected, actual, tolerance)`。

### 3.2 WebGPU 后端与回退

- `probe_webgpu_capabilities()`（async）：JS 上真实调用 `navigator.gpu.requestAdapter()` / `adapter.requestDevice()` 并读取 limits/features；非 JS 或缺少 `navigator.gpu` 时返回 `available=false` 与明确 `reason`。
- `WebGpuCapabilities` 字段：`target`、`navigator_gpu_present`、`adapter_available`、`device_available`、`adapter_vendor`、`adapter_architecture`、`adapter_device`、`adapter_description`、`shader_f16`、`timestamp_query`、`max_compute_workgroup_storage_size`、`max_compute_invocations_per_workgroup`、`max_compute_workgroups_per_dimension`、`max_storage_buffer_binding_size`、`max_buffer_size`、`available`、`reason`。
- `WebGpuOffloadConfig`：`prefer_webgpu`（默认 `true`）、`min_spmv_nnz=512`、`min_vector_elements=1024`、`workgroup_size=256`、`max_reduction_chunks=64`、`tolerance=1e-4`、`verify_against_portable=true`、`allow_preconditioner_offload=true`；提供 `default/new` 与 `with_prefer_webgpu/with_thresholds/with_workgroup_size/with_tolerance/with_verify_against_portable/with_preconditioner_offload`。
- `WebGpuExecutionInfo`：`operation`、`backend_used`、`device_used`、`dispatched`、`fallback_used`、`fallback_reason`、`consistency_checked`、`consistent`、`max_relative_error`、`tolerance`、`kernel_plan_name`、`workgroups_dispatched`、`preconditioner_kind`、`preconditioner_plan_reason`、`capabilities`、`host_error`。
- `WebGpuBackend::{new,default,with_config,config,stats}`（async 方法 `spmv`、`dot`、`norm2`、`axpy`、`preconditioner_apply`），返回 `Result[WebGpuResult[T], SparseError]`；`WebGpuResult[T]` 包含 `value` 与 `info`。
- `WebGpuBackendStats`：`calls`、`device_calls`、`fallback_calls`、`threshold_fallbacks`、`capability_fallbacks`、`execution_error_fallbacks`、`mismatch_count`、`readback_checks`、`max_relative_error_seen`。

**执行与回退策略**：每次调用先计算 Portable 标量参考结果，再依次检查 `prefer_webgpu`、规模阈值、空输入、设备能力与内核计划；不满足时直接返回 Portable 结果并写入明确 `fallback_reason`。满足时通过 JS host 在 GPU 执行 WGSL kernel 并回读；`verify_against_portable=true` 时按容差对拍，不一致、非有限或宿主执行错误全部回退 Portable、记录原因并增加对应计数。GPU 内核使用 `f32` 计算并与 `f64` Portable 参考对拍；未支持预条件器（IC0/ILU0/SSOR/ILUT/BlockJacobi）显式 unsupported 回退。

### 3.3 流式解析

- `parse_mtx_chunks(chunks) -> Result[SparseMatrix[Double], String]`、`parse_csv_chunks(chunks) -> Result[SparseMatrix[Double], SparseError]`：仅消费字符串块，不拼接全文。
- `read_text_file_chunks(path, chunk_bytes) -> Result[Array[String], String]`（native/wasm 真实读文件按行分块；其他目标显式 `Err`）。
- `mtx_visit_chunks(chunks, on_entry)` / `csv_visit_chunks(chunks, on_entry)`：流式校验并逐项回调，返回 `MtxChunkVisitMeta` / `CsvChunkVisitMeta`。
- `ZeroCopyPipelineEngine::{new,default,with_workspace,workspace}`：`import_mtx_chunks`、`import_csv_chunks`、`import_mtx_file`、`import_csv_file` 直接物化一次到 Workspace CSR；同时提供 `import_csr_*`、`import_vector_*`、`spmv`、`dot`、`norm2`、`axpy`、`solve_pcg`。
- `ZeroCopyStreamParseReport`：`format`、`chunks_processed`、`input_bytes`、`rows`、`cols`、`nnz`、`raw_nnz`、`parser_materialization_count`（=1）、`text_concatenation_copy_count`（=0）、`zero_copy_view`、Workspace/aligned 分配增量、`peak_bytes`、`bounds_validated`、`finite_validated`、`alignment_mode`、`alignment_verified`、`note`；解析保持原语义（合并重复坐标、symmetric 展开、显式列/尾随空列、注释/分隔符、非有限校验）。
- 顶层函数：`zero_copy_parse_mtx_chunks`、`zero_copy_parse_csv_chunks`、`zero_copy_parse_mtx_file`、`zero_copy_parse_csv_file`。

### 3.4 零拷贝 / 单次拷贝管线

- 后端类型：`ZeroCopyBackingKind::{ManagedBuffer, WorkspaceAlignedBuffer, JsTypedArrayBuffer, JsSharedArrayBuffer, NativeRawPointer, WorkspaceStagedCopy}`；拷贝模式 `ZeroCopyCopyMode::{ZeroCopyShared, SingleCopyAligned}`。
- 视图：`ExternalByteBuffer`、`ExternalI32Buffer`、`NativeRawBuffer`、`NativeRawVector`、`NativeRawCsr`、`ExternalCsrBytes`、`WorkspaceStagedCsr`、`ZeroCopyVector::{ZcManaged, ZcWorkspaceAligned, ZcJsBytes, ZcNativeRaw}`、`ZeroCopyCsrView`。
- 报告：`ZeroCopyImportReport`、`ZeroCopyVectorImport`、`ZeroCopyCsrImport`、`ZeroCopyOperationReport`（含 `total_copy_count`、`zero_copy_achieved`、`copied_bytes`、`peak_bytes`、Workspace/aligned 增量、`within_copy_budget(max)`、`within_peak_budget(max)`）、`ZeroCopyScalarResult`、`ZeroCopySolveResult`、`ZeroCopyExportReport`。
- Native raw API（仅 native 可用，其他目标显式失败）：`native_raw_buffer_alloc(byte_length, alignment_bytes~=64)`、`NativeRawBuffer::free`、`zero_copy_raw_load_f64/store_f64/load_i32/store_i32`、`zero_copy_wrap_native_raw_vector`、`zero_copy_import_vector_raw`、`zero_copy_import_csr_raw`。
- JS API（仅 js 有真实视图，其他目标显式失败）：`zero_copy_js_alloc_f64_bytes(length, shared~, byte_offset~)`、`zero_copy_js_alloc_i32_bytes`、`zero_copy_js_store_f64_element`、`zero_copy_js_store_i32_element`、`zero_copy_wrap_js_f64_buffer`、`zero_copy_wrap_js_i32_buffer`、`zero_copy_wrap_vector_bytes`、`zero_copy_import_vector_bytes`、`zero_copy_import_csr_bytes`。
- 导入与访问：`zero_copy_import_csr_managed`、`zero_copy_import_vector_managed`；`zero_copy_vector_{length,kind,alignment_mode,load,store,validate_finite,dot,norm2}`；`zero_copy_csr_{rows,cols,nnz,backing_kind,row_ptr,col,value,validate}`。
- 直接算子：`zero_copy_spmv_direct`、`zero_copy_dot_direct`、`zero_copy_norm2_direct`、`zero_copy_axpy_direct`、`zero_copy_pcg_solve_direct`（plain CG，工作向量来自 Workspace，solution 写出到输出视图记 1 次输出拷贝）；`zero_copy_export_vector` 显式记 1 次导出拷贝。

**零拷贝判定与计数口径**：

- Managed 数组直接共享（`copy_count=0`、`ZeroCopyShared`）。
- JS TypedArray/SharedArrayBuffer：`byteOffset` 同时满足 Float64/Int32 对齐与 64 字节分块对齐时直接共享（`copy_count=0`）；否则只复制一次到 `Workspace::temp_aligned_block`（`SingleCopyAligned`、`copy_count=1`、`alignment_verified=true`）。
- Native raw pointer：指针 64 字节对齐且数值有限时直接共享（`copy_count=0`）；否则单次复制到对齐 Workspace 槽位/暂存（`copy_count=1`）。
- 每个导入/直接算子报告实际拷贝次数、复制字节数、Workspace 池与 aligned 槽位分配增量、复用命中；`peak_bytes` 取 Workspace 峰值增量与 aligned 槽位实时峰值的较大值，避免槽位复用掩盖真实峰值。
- 畸形 CSR（row_ptr 长度/首尾/单调、列越界、非有限值）、越界访问返回 `DimensionMismatch`/`NumericalBreakdown`；越界或非有限 store 被拒绝。

## 4. Demo、验证脚本与部署前提

- 构建 runner：`moon build tools/arch_a4_webgpu_runner --target js --release`，产物为 `_build/js/release/build/tools/arch_a4_webgpu_runner/arch_a4_webgpu_runner.js`。
- 无头 Edge 一键验证：`node tools/run_arch_a4_webgpu_edge.mjs --require-webgpu`。脚本启动 headless Edge（`--enable-unsafe-webgpu` + 临时 profile + 空闲调试端口），通过 CDP Runtime.evaluate 轮询 DOM `#out` 等待异步报告（`--dump-dom` 会在 `pending` 处提前结束），输出完整 JSON 并按规则断言；无浏览器/GPU 时以明确阻塞信息退出。
- 展示页：`examples/arch_a4_webgpu_demo.html` 从 runner 构建产物动态加载 ES module 并展示报告；JS 仅加载/渲染，不做数值计算。
- 部署前提：WebGPU 需要安全上下文（HTTPS 或 `http://localhost`），且需浏览器支持 `navigator.gpu`；`SharedArrayBuffer` 与 Wasm Worker + Atomics 需要跨源隔离（响应头 `Cross-Origin-Opener-Policy: same-origin` 与 `Cross-Origin-Embedder-Policy: require-corp`）。缺少任一条件时运行时会显式报告不可用原因并回退 Portable / 单线程路径，不静默假装可用。
- Node 没有 `navigator.gpu`，直接运行 runner JS 会得到 `capabilities.available=false` 与明确回退原因（预期行为）。

## 5. 真实实测（本地）

### 5.1 Headless Edge 真实 WebGPU（CDP，Intel gen-12lp）

能力探测：`available=true`、`navigator_gpu_present=true`、`adapter_available=true`、`device_available=true`、`adapter_vendor="intel"`、`adapter_architecture="gen-12lp"`、`shader_f16=true`、`timestamp_query=true`、`max_compute_workgroup_storage_size=32768`、`max_compute_invocations_per_workgroup=1024`、`max_compute_workgroups_per_dimension=65535`、`max_storage_buffer_binding_size=2147483644`、`max_buffer_size=2147483648`。

128 阶拟三对角矩阵/向量（runner threshold 16/16、workgroup 32、tolerance 1e-4）实测：

| 操作 | backend | device_used | consistent | max_relative_error | kernel_plan | workgroups |
| --- | --- | --- | --- | --- | --- | --- |
| SpMV | `webgpu` | true | true | `0` | `spmv_csr_f32` | 4 |
| dot | `webgpu` | true | true | `0` | `dot_f32` | 5 |
| norm2 | `webgpu` | true | true | `4.3555564441831546e-8` | `norm2_f32` | 5 |
| axpy | `webgpu` | true | true | `0` | `axpy_f32` | 4 |
| Jacobi 预条件 | `webgpu` | true | true | `0` | `precond_jacobi_f32` | 4 |
| Polynomial 预条件（degree 2） | `webgpu` | true | true | `1.876442523585098e-8` | `precond_polynomial_f32` | 12 |

回退与统计：

- ILU(0) 预条件：`backend_used="portable_scalar"`、`fallback_used=true`，原因含 `unsupported`（显式不支持卸载）。
- 小矩阵阈值：`nnz 22 below WebGPU SpMV threshold 100000`，回退 Portable。
- 严格容差（`tolerance=1e-300`）触发真实回读不一致回退：`device_used=true`、`dispatched=true`、`consistent=false`、`max_relative_error=4.3555564441831546e-8`、`fallback_used=true`，返回 Portable 结果。
- 首轮 7 次调用统计：`calls=7`、`device_calls=6`、`fallback_calls=1`、`mismatch_count=0`、`readback_checks=6`、`max_relative_error_seen=4.3555564441831546e-8`。
- JS 零拷贝管线（同一页面，因无 COOP/COEP 未启用 SharedArrayBuffer，使用普通 TypedArray）：CSR 导入 `csr_source_kind="js_typed_array"`、`csr_copy_count=0`、`vector_copy_count=0`、SpMV `total_copy_count=0`、与 Portable 对拍 `consistent=true`、`max_relative_error=0`；`byte_offset=1` 的非对齐向量走单次拷贝：`misaligned_copy_count=1`、`zero_copy=false`、`aligned_allocations_delta=1`。
- Wasm Worker 前提探测（file:// 无跨源隔离）：`shared_array_buffer=false`、`worker=true`、`atomics=true`、`hardware_threads=24`、`available=false`，原因明确给出缺少 `SharedArrayBuffer` 并回退单线程路径。

> 上述结果来自本机 headless Edge 真实适配器/设备执行与回读对拍；未测量也未声称 GPU 相对 Native SIMD/Portable 的性能加速比。

### 5.2 Node JS 宿主显式回退

直接运行 runner JS（Node `v24.22.1`，无 `navigator.gpu`）：退出码 0，`capabilities.available=false`、`reason="navigator.gpu unavailable in JS host"`；所有操作均返回 Portable 结果并在 `fallback_reason` 中说明不可用或阈值原因。

## 6. 测试覆盖

`test/arch_a4_webgpu_zero_copy_test.mbt` 共 9 个测试（按目标条件启用）：

1. WGSL buffer layout / dispatch / readback 计划与校验（全目标）。
2. WebGPU 能力探测、回退与预条件器路由（async test，全目标）。
3. 流式 MatrixMarket 分块解析、重复坐标合并与 Workspace 使用（全目标）。
4. 流式 CSV 分块边界校验与 Workspace 复用（全目标）。
5. 真实 `.mtx` 文件按 `chunk_bytes=37` 流式解析（native/wasm）。
6. Managed 零拷贝管线拷贝/峰值门禁与 PCG 求解（全目标）。
7. 零拷贝导出拷贝报告与越界/非有限校验（全目标）。
8. Native raw pointer 零拷贝与对齐 Workspace 单次拷贝回退（native）。
9. JS TypedArray/SharedArrayBuffer 零拷贝与非对齐单次拷贝回退（js）。

本机最终验证实测：`moon test test --target native -j 1` **482/482**；`moon test --target native` **486/486**；`moon test --target native --release` **486/486**；`moon test --target wasm` **485/485**；`moon test --target wasm-gc` **470 total / 469 passed / 0 failed / 1 unsupported**；`moon test --target js` **471/471**；`moon test --target all` 通过；`harness/runner` small/medium 均 **130/130**；`python tools/mutate.py` **70/70 killed**（baseline passed）；`tools/prove_windows.ps1` **4 valid / 0 invalid**；`moon fmt --check`、`moon check --target all --deny-warn`、两份报告 `--check` 均通过；`node tools/run_arch_a4_webgpu_edge.mjs --require-webgpu` 退出码 0（真实 Edge WebGPU 断言全过），Node 直接运行 runner 退出码 0 并显式报告 `navigator.gpu` 不可用。测试数字与 `README.md`“测试与验证基线”一致。

## 7. 限制与诚实边界

- WebGPU 卸载仅 `js` 目标实现，本机实测仅在无头 Edge（Intel gen-12lp）真实适配器上完成；其他浏览器/GPU 依赖其 WebGPU 实现与 limits 探测，未声称跨 GPU 性能。
- GPU kernel 以 `f32` 计算并对拍容差内回退 `f64` Portable；严格容差下会真实触发回退，这是设计行为而非失败。
- 预条件器卸载仅覆盖 Jacobi 与 Polynomial；IC0/ILU0/SSOR/ILUT/BlockJacobi 明确不支持并回退 Portable。
- Wasm Worker 浏览器端真实消息循环/SharedArrayBuffer 共享执行未在跨源隔离页面下实测；当前仅完成能力探测与显式回退/前提说明（file:// 下 `SharedArrayBuffer=false` 已实测）。
- 零拷贝指标为代码路径与分配/拷贝计数，不是 GPU 传输带宽基准；未虚构 GPU 加速比或零拷贝带宽数字。
- P-01 形式化证明边界不变：仍只有 4 条独立模型证书，未证明生产 WebGPU/零拷贝代码。
