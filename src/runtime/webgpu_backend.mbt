///|
/// A4 optional WebGPU offload backend with real capability probing, WGSL
/// dispatch through the JS host bridge, read-back tolerance verification and
/// explicit Portable fallback. Core algorithms and scheduling remain in
/// MoonBit (.mbt / generated WGSL); JavaScript only owns WebGPU API plumbing
/// and read-back copying.

///|
pub(all) struct WebGpuCapabilities {
  target : String
  navigator_gpu_present : Bool
  adapter_available : Bool
  device_available : Bool
  adapter_vendor : String
  adapter_architecture : String
  adapter_device : String
  adapter_description : String
  shader_f16 : Bool
  timestamp_query : Bool
  max_compute_workgroup_storage_size : Int32
  max_compute_invocations_per_workgroup : Int32
  max_compute_workgroups_per_dimension : Int32
  max_storage_buffer_binding_size : Int64
  max_buffer_size : Int64
  available : Bool
  reason : String
}

///|
pub(all) struct WebGpuOffloadConfig {
  prefer_webgpu : Bool
  min_spmv_nnz : Int32
  min_vector_elements : Int32
  workgroup_size : Int32
  max_reduction_chunks : Int32
  tolerance : Double
  verify_against_portable : Bool
  allow_preconditioner_offload : Bool
}

///|
pub fn WebGpuOffloadConfig::default() -> WebGpuOffloadConfig {
  WebGpuOffloadConfig::{
    prefer_webgpu: true,
    min_spmv_nnz: 512,
    min_vector_elements: 1024,
    workgroup_size: 256,
    max_reduction_chunks: 64,
    tolerance: 1.0e-4,
    verify_against_portable: true,
    allow_preconditioner_offload: true,
  }
}

///|
pub fn WebGpuOffloadConfig::new(
  prefer_webgpu : Bool,
  tolerance : Double,
) -> WebGpuOffloadConfig {
  let base = WebGpuOffloadConfig::default()
  WebGpuOffloadConfig::{
    prefer_webgpu,
    min_spmv_nnz: base.min_spmv_nnz,
    min_vector_elements: base.min_vector_elements,
    workgroup_size: base.workgroup_size,
    max_reduction_chunks: base.max_reduction_chunks,
    tolerance,
    verify_against_portable: base.verify_against_portable,
    allow_preconditioner_offload: base.allow_preconditioner_offload,
  }
}

///|
pub fn WebGpuOffloadConfig::with_prefer_webgpu(
  self : WebGpuOffloadConfig,
  prefer_webgpu : Bool,
) -> WebGpuOffloadConfig {
  WebGpuOffloadConfig::{
    prefer_webgpu,
    min_spmv_nnz: self.min_spmv_nnz,
    min_vector_elements: self.min_vector_elements,
    workgroup_size: self.workgroup_size,
    max_reduction_chunks: self.max_reduction_chunks,
    tolerance: self.tolerance,
    verify_against_portable: self.verify_against_portable,
    allow_preconditioner_offload: self.allow_preconditioner_offload,
  }
}

///|
pub fn WebGpuOffloadConfig::with_thresholds(
  self : WebGpuOffloadConfig,
  min_spmv_nnz : Int32,
  min_vector_elements : Int32,
) -> WebGpuOffloadConfig {
  WebGpuOffloadConfig::{
    prefer_webgpu: self.prefer_webgpu,
    min_spmv_nnz,
    min_vector_elements,
    workgroup_size: self.workgroup_size,
    max_reduction_chunks: self.max_reduction_chunks,
    tolerance: self.tolerance,
    verify_against_portable: self.verify_against_portable,
    allow_preconditioner_offload: self.allow_preconditioner_offload,
  }
}

///|
pub fn WebGpuOffloadConfig::with_workgroup_size(
  self : WebGpuOffloadConfig,
  workgroup_size : Int32,
) -> WebGpuOffloadConfig {
  WebGpuOffloadConfig::{
    prefer_webgpu: self.prefer_webgpu,
    min_spmv_nnz: self.min_spmv_nnz,
    min_vector_elements: self.min_vector_elements,
    workgroup_size,
    max_reduction_chunks: self.max_reduction_chunks,
    tolerance: self.tolerance,
    verify_against_portable: self.verify_against_portable,
    allow_preconditioner_offload: self.allow_preconditioner_offload,
  }
}

///|
pub fn WebGpuOffloadConfig::with_tolerance(
  self : WebGpuOffloadConfig,
  tolerance : Double,
) -> WebGpuOffloadConfig {
  WebGpuOffloadConfig::{
    prefer_webgpu: self.prefer_webgpu,
    min_spmv_nnz: self.min_spmv_nnz,
    min_vector_elements: self.min_vector_elements,
    workgroup_size: self.workgroup_size,
    max_reduction_chunks: self.max_reduction_chunks,
    tolerance,
    verify_against_portable: self.verify_against_portable,
    allow_preconditioner_offload: self.allow_preconditioner_offload,
  }
}

///|
pub fn WebGpuOffloadConfig::with_verify_against_portable(
  self : WebGpuOffloadConfig,
  verify_against_portable : Bool,
) -> WebGpuOffloadConfig {
  WebGpuOffloadConfig::{
    prefer_webgpu: self.prefer_webgpu,
    min_spmv_nnz: self.min_spmv_nnz,
    min_vector_elements: self.min_vector_elements,
    workgroup_size: self.workgroup_size,
    max_reduction_chunks: self.max_reduction_chunks,
    tolerance: self.tolerance,
    verify_against_portable,
    allow_preconditioner_offload: self.allow_preconditioner_offload,
  }
}

///|
pub fn WebGpuOffloadConfig::with_preconditioner_offload(
  self : WebGpuOffloadConfig,
  allow_preconditioner_offload : Bool,
) -> WebGpuOffloadConfig {
  WebGpuOffloadConfig::{
    prefer_webgpu: self.prefer_webgpu,
    min_spmv_nnz: self.min_spmv_nnz,
    min_vector_elements: self.min_vector_elements,
    workgroup_size: self.workgroup_size,
    max_reduction_chunks: self.max_reduction_chunks,
    tolerance: self.tolerance,
    verify_against_portable: self.verify_against_portable,
    allow_preconditioner_offload,
  }
}

///|
pub(all) struct WebGpuExecutionInfo {
  operation : String
  backend_used : String
  device_used : Bool
  dispatched : Bool
  fallback_used : Bool
  fallback_reason : String
  consistency_checked : Bool
  consistent : Bool
  max_relative_error : Double
  tolerance : Double
  kernel_plan_name : String
  workgroups_dispatched : Int32
  preconditioner_kind : PreconditionerKind?
  preconditioner_plan_reason : String
  capabilities : WebGpuCapabilities
  host_error : String
}

///|
pub(all) struct WebGpuResult[T] {
  info : WebGpuExecutionInfo
  value : T
}

///|
pub(all) struct WebGpuBackendStats {
  calls : Int64
  device_calls : Int64
  fallback_calls : Int64
  threshold_fallbacks : Int64
  capability_fallbacks : Int64
  execution_error_fallbacks : Int64
  mismatch_count : Int64
  readback_checks : Int64
  max_relative_error_seen : Double
}

///|
pub struct WebGpuBackend {
  config : WebGpuOffloadConfig
  mut calls : Int64
  mut device_calls : Int64
  mut fallback_calls : Int64
  mut threshold_fallbacks : Int64
  mut capability_fallbacks : Int64
  mut execution_error_fallbacks : Int64
  mut mismatch_count : Int64
  mut readback_checks : Int64
  mut max_relative_error_seen : Double
}

///|
pub fn WebGpuBackend::new() -> WebGpuBackend {
  WebGpuBackend::with_config(WebGpuOffloadConfig::default())
}

///|
pub fn WebGpuBackend::default() -> WebGpuBackend {
  WebGpuBackend::new()
}

///|
pub fn WebGpuBackend::with_config(
  config : WebGpuOffloadConfig,
) -> WebGpuBackend {
  WebGpuBackend::{
    config,
    calls: 0L,
    device_calls: 0L,
    fallback_calls: 0L,
    threshold_fallbacks: 0L,
    capability_fallbacks: 0L,
    execution_error_fallbacks: 0L,
    mismatch_count: 0L,
    readback_checks: 0L,
    max_relative_error_seen: 0.0,
  }
}

///|
pub fn WebGpuBackend::config(self : WebGpuBackend) -> WebGpuOffloadConfig {
  self.config
}

///|
pub fn WebGpuBackend::stats(self : WebGpuBackend) -> WebGpuBackendStats {
  WebGpuBackendStats::{
    calls: self.calls,
    device_calls: self.device_calls,
    fallback_calls: self.fallback_calls,
    threshold_fallbacks: self.threshold_fallbacks,
    capability_fallbacks: self.capability_fallbacks,
    execution_error_fallbacks: self.execution_error_fallbacks,
    mismatch_count: self.mismatch_count,
    readback_checks: self.readback_checks,
    max_relative_error_seen: self.max_relative_error_seen,
  }
}

///|
fn webgpu_unavailable_capabilities(reason : String) -> WebGpuCapabilities {
  WebGpuCapabilities::{
    target: backend_target_name(),
    navigator_gpu_present: false,
    adapter_available: false,
    device_available: false,
    adapter_vendor: "",
    adapter_architecture: "",
    adapter_device: "",
    adapter_description: "",
    shader_f16: false,
    timestamp_query: false,
    max_compute_workgroup_storage_size: 0,
    max_compute_invocations_per_workgroup: 0,
    max_compute_workgroups_per_dimension: 0,
    max_storage_buffer_binding_size: 0L,
    max_buffer_size: 0L,
    available: false,
    reason,
  }
}

///|
#cfg(target="js")
fn webgpu_parse_capabilities_json(text : String) -> WebGpuCapabilities {
  let parsed = @json.parse(text) catch {
    _ =>
      return webgpu_unavailable_capabilities("malformed WebGPU capability JSON")
  }
  match parsed {
    {
      "available": Number(available_num, ..),
      "navigator_gpu": Number(navigator_num, ..),
      "adapter": Number(adapter_num, ..),
      "device": Number(device_num, ..),
      "vendor": String(vendor),
      "architecture": String(architecture),
      "device_name": String(device_name),
      "description": String(description),
      "shader_f16": Number(shader_f16_num, ..),
      "timestamp_query": Number(timestamp_num, ..),
      "max_compute_workgroup_storage_size": Number(storage_num, ..),
      "max_compute_invocations_per_workgroup": Number(invocations_num, ..),
      "max_compute_workgroups_per_dimension": Number(groups_num, ..),
      "max_storage_buffer_binding_size": Number(storage_binding_num, ..),
      "max_buffer_size": Number(buffer_size_num, ..),
      "reason": String(reason),
      ..
    } => {
      let available = available_num != 0.0
      WebGpuCapabilities::{
        target: backend_target_name(),
        navigator_gpu_present: navigator_num != 0.0,
        adapter_available: adapter_num != 0.0,
        device_available: device_num != 0.0,
        adapter_vendor: vendor,
        adapter_architecture: architecture,
        adapter_device: device_name,
        adapter_description: description,
        shader_f16: shader_f16_num != 0.0,
        timestamp_query: timestamp_num != 0.0,
        max_compute_workgroup_storage_size: storage_num.to_int(),
        max_compute_invocations_per_workgroup: invocations_num.to_int(),
        max_compute_workgroups_per_dimension: groups_num.to_int(),
        max_storage_buffer_binding_size: storage_binding_num.to_int64(),
        max_buffer_size: buffer_size_num.to_int64(),
        available,
        reason,
      }
    }
    _ =>
      webgpu_unavailable_capabilities("unexpected WebGPU capability JSON shape")
  }
}

///|
#cfg(target="js")
extern "js" fn webgpu_js_ensure_host() -> Unit =
  #|() => {
  #|  if (globalThis.__mbtSparseWebGpuHost) return;
  #|  const H = {};
  #|  const state = { init: null, adapter: null, device: null, info: null, limits: null, features: null };
  #|  function align4(n) { return Math.max(4, Math.ceil(Number(n) / 4) * 4); }
  #|  async function getDevice() {
  #|    if (state.device) return state.device;
  #|    if (!state.init) {
  #|      state.init = (async () => {
  #|        if (typeof navigator === "undefined" || !navigator.gpu) {
  #|          throw new Error("navigator.gpu unavailable in JS host");
  #|        }
  #|        const adapter = await navigator.gpu.requestAdapter();
  #|        if (!adapter) throw new Error("navigator.gpu.requestAdapter() returned null (no compatible adapter)");
  #|        const device = await adapter.requestDevice();
  #|        state.adapter = adapter;
  #|        state.device = device;
  #|        try {
  #|          state.info = adapter.info || (adapter.requestAdapterInfo ? await adapter.requestAdapterInfo() : {});
  #|        } catch (_e) { state.info = {}; }
  #|        state.limits = adapter.limits;
  #|        state.features = adapter.features;
  #|        return device;
  #|      })();
  #|    }
  #|    try { return await state.init; }
  #|    catch (e) { state.init = null; throw e; }
  #|  }
  #|  H.probe = async () => {
  #|    const base = {
  #|      available: 0, navigator_gpu: 0, adapter: 0, device: 0,
  #|      vendor: "", architecture: "", device_name: "", description: "",
  #|      shader_f16: 0, timestamp_query: 0,
  #|      max_compute_workgroup_storage_size: 0,
  #|      max_compute_invocations_per_workgroup: 0,
  #|      max_compute_workgroups_per_dimension: 0,
  #|      max_storage_buffer_binding_size: 0, max_buffer_size: 0,
  #|      reason: ""
  #|    };
  #|    if (typeof navigator === "undefined" || !navigator.gpu) {
  #|      base.reason = "navigator.gpu unavailable in JS host";
  #|      return JSON.stringify(base);
  #|    }
  #|    base.navigator_gpu = 1;
  #|    try {
  #|      await getDevice();
  #|      base.available = 1; base.adapter = 1; base.device = 1;
  #|      const info = state.info || {};
  #|      base.vendor = String(info.vendor || "");
  #|      base.architecture = String(info.architecture || "");
  #|      base.device_name = String(info.device || "");
  #|      base.description = String(info.description || "");
  #|      base.shader_f16 = state.features && state.features.has("shader-f16") ? 1 : 0;
  #|      base.timestamp_query = state.features && state.features.has("timestamp-query") ? 1 : 0;
  #|      const lim = state.limits;
  #|      if (lim) {
  #|        base.max_compute_workgroup_storage_size = Number(lim.maxComputeWorkgroupStorageSize || 0);
  #|        base.max_compute_invocations_per_workgroup = Number(lim.maxComputeInvocationsPerWorkgroup || 0);
  #|        base.max_compute_workgroups_per_dimension = Number(lim.maxComputeWorkgroupsPerDimension || 0);
  #|        base.max_storage_buffer_binding_size = Number(lim.maxStorageBufferBindingSize || 0);
  #|        base.max_buffer_size = Number(lim.maxBufferSize || 0);
  #|      }
  #|      base.reason = "WebGPU adapter and device acquired: vendor=" + base.vendor + " architecture=" + base.architecture;
  #|      return JSON.stringify(base);
  #|    } catch (e) {
  #|      base.reason = String(e && e.message || e);
  #|      return JSON.stringify(base);
  #|    }
  #|  };
  #|  async function compilePipeline(device, wgsl) {
  #|    const module = device.createShaderModule({ code: wgsl });
  #|    if (typeof module.getCompilationInfo === "function") {
  #|      const info = await module.getCompilationInfo();
  #|      const errors = (info.messages || []).filter((m) => m.type === "error");
  #|      if (errors.length > 0) {
  #|        throw new Error("WGSL compilation failed: " + errors.map((m) => `${m.lineNum}:${m.linePos} ${m.message}`).join("; "));
  #|      }
  #|    }
  #|    return await device.createComputePipelineAsync({ layout: "auto", compute: { module, entryPoint: "main" } });
  #|  }
  #|  function storageBuffer(device, typed) {
  #|    const size = align4(typed.byteLength);
  #|    const buffer = device.createBuffer({
  #|      size,
  #|      usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST | GPUBufferUsage.COPY_SRC
  #|    });
  #|    if (typed.byteLength > 0) {
  #|      device.queue.writeBuffer(buffer, 0, typed.buffer, typed.byteOffset, typed.byteLength);
  #|    }
  #|    return buffer;
  #|  }
  #|  function readbackBuffer(device, encoder, src, byteLength) {
  #|    const size = align4(byteLength);
  #|    const staging = device.createBuffer({ size, usage: GPUBufferUsage.MAP_READ | GPUBufferUsage.COPY_DST });
  #|    encoder.copyBufferToBuffer(src, 0, staging, 0, size);
  #|    return { staging, size };
  #|  }
  #|  async function runSpMV(args) {
  #|    const [wgsl, rows, cols, nnz, wg, workgroups, row_ptr, col_indices, values, x, out] = args;
  #|    const buffers = [];
  #|    let staging = null;
  #|    try {
  #|      const device = await getDevice();
  #|      device.pushErrorScope("validation");
  #|      const pipeline = await compilePipeline(device, wgsl);
  #|      const bRow = storageBuffer(device, Uint32Array.from(row_ptr));
  #|      const bCol = storageBuffer(device, Uint32Array.from(col_indices));
  #|      const bVal = storageBuffer(device, Float32Array.from(values));
  #|      const bX = storageBuffer(device, Float32Array.from(x));
  #|      const bY = device.createBuffer({ size: align4(rows * 4), usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC });
  #|      buffers.push(bRow, bCol, bVal, bX, bY);
  #|      const bindGroup = device.createBindGroup({
  #|        layout: pipeline.getBindGroupLayout(0),
  #|        entries: [
  #|          { binding: 0, resource: { buffer: bRow } },
  #|          { binding: 1, resource: { buffer: bCol } },
  #|          { binding: 2, resource: { buffer: bVal } },
  #|          { binding: 3, resource: { buffer: bX } },
  #|          { binding: 4, resource: { buffer: bY } }
  #|        ]
  #|      });
  #|      const encoder = device.createCommandEncoder();
  #|      const pass = encoder.beginComputePass();
  #|      pass.setPipeline(pipeline);
  #|      pass.setBindGroup(0, bindGroup);
  #|      pass.dispatchWorkgroups(workgroups, 1, 1);
  #|      pass.end();
  #|      const rb = readbackBuffer(device, encoder, bY, rows * 4);
  #|      staging = rb.staging;
  #|      device.queue.submit([encoder.finish()]);
  #|      const validation = await device.popErrorScope();
  #|      if (validation) throw new Error("WebGPU validation error: " + (validation.message || validation));
  #|      await staging.mapAsync(GPUMapMode.READ);
  #|      const view = new Float32Array(staging.getMappedRange());
  #|      for (let i = 0; i < rows; i += 1) out[i] = view[i];
  #|      staging.unmap();
  #|      return JSON.stringify({ ok: 1, error: "" });
  #|    } catch (e) {
  #|      return JSON.stringify({ ok: 0, error: String(e && e.message || e) });
  #|    } finally {
  #|      for (const b of buffers) { try { b.destroy(); } catch (_e) {} }
  #|      if (staging) { try { staging.destroy(); } catch (_e) {} }
  #|    }
  #|  }
  #|  async function runDot(args) {
  #|    const [wgslPartial, wgslFinalize, n, chunks, wg, x, y, outScalar] = args;
  #|    const buffers = [];
  #|    let staging = null;
  #|    try {
  #|      const device = await getDevice();
  #|      device.pushErrorScope("validation");
  #|      const pPartial = await compilePipeline(device, wgslPartial);
  #|      const pFinal = await compilePipeline(device, wgslFinalize);
  #|      const bX = storageBuffer(device, Float32Array.from(x));
  #|      const bY = storageBuffer(device, Float32Array.from(y));
  #|      const bPart = device.createBuffer({ size: align4(chunks * 4), usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC });
  #|      const bOut = device.createBuffer({ size: 4, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC });
  #|      buffers.push(bX, bY, bPart, bOut);
  #|      const gPartial = device.createBindGroup({
  #|        layout: pPartial.getBindGroupLayout(0),
  #|        entries: [
  #|          { binding: 0, resource: { buffer: bX } },
  #|          { binding: 1, resource: { buffer: bY } },
  #|          { binding: 2, resource: { buffer: bPart } }
  #|        ]
  #|      });
  #|      const gFinal = device.createBindGroup({
  #|        layout: pFinal.getBindGroupLayout(0),
  #|        entries: [
  #|          { binding: 2, resource: { buffer: bPart } },
  #|          { binding: 3, resource: { buffer: bOut } }
  #|        ]
  #|      });
  #|      const encoder = device.createCommandEncoder();
  #|      const p1 = encoder.beginComputePass();
  #|      p1.setPipeline(pPartial);
  #|      p1.setBindGroup(0, gPartial);
  #|      p1.dispatchWorkgroups(chunks, 1, 1);
  #|      p1.end();
  #|      const p2 = encoder.beginComputePass();
  #|      p2.setPipeline(pFinal);
  #|      p2.setBindGroup(0, gFinal);
  #|      p2.dispatchWorkgroups(1, 1, 1);
  #|      p2.end();
  #|      const rb = readbackBuffer(device, encoder, bOut, 4);
  #|      staging = rb.staging;
  #|      device.queue.submit([encoder.finish()]);
  #|      const validation = await device.popErrorScope();
  #|      if (validation) throw new Error("WebGPU validation error: " + (validation.message || validation));
  #|      await staging.mapAsync(GPUMapMode.READ);
  #|      const view = new Float32Array(staging.getMappedRange());
  #|      outScalar[0] = view[0];
  #|      staging.unmap();
  #|      return JSON.stringify({ ok: 1, error: "" });
  #|    } catch (e) {
  #|      return JSON.stringify({ ok: 0, error: String(e && e.message || e) });
  #|    } finally {
  #|      for (const b of buffers) { try { b.destroy(); } catch (_e) {} }
  #|      if (staging) { try { staging.destroy(); } catch (_e) {} }
  #|    }
  #|  }
  #|  async function runNorm2(args) {
  #|    const [wgslPartial, wgslFinalize, n, chunks, wg, x, outScalar] = args;
  #|    const buffers = [];
  #|    let staging = null;
  #|    try {
  #|      const device = await getDevice();
  #|      device.pushErrorScope("validation");
  #|      const pPartial = await compilePipeline(device, wgslPartial);
  #|      const pFinal = await compilePipeline(device, wgslFinalize);
  #|      const bX = storageBuffer(device, Float32Array.from(x));
  #|      const bPart = device.createBuffer({ size: align4(chunks * 4), usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC });
  #|      const bOut = device.createBuffer({ size: 4, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC });
  #|      buffers.push(bX, bPart, bOut);
  #|      const gPartial = device.createBindGroup({
  #|        layout: pPartial.getBindGroupLayout(0),
  #|        entries: [
  #|          { binding: 0, resource: { buffer: bX } },
  #|          { binding: 1, resource: { buffer: bPart } }
  #|        ]
  #|      });
  #|      const gFinal = device.createBindGroup({
  #|        layout: pFinal.getBindGroupLayout(0),
  #|        entries: [
  #|          { binding: 1, resource: { buffer: bPart } },
  #|          { binding: 2, resource: { buffer: bOut } }
  #|        ]
  #|      });
  #|      const encoder = device.createCommandEncoder();
  #|      const p1 = encoder.beginComputePass();
  #|      p1.setPipeline(pPartial);
  #|      p1.setBindGroup(0, gPartial);
  #|      p1.dispatchWorkgroups(chunks, 1, 1);
  #|      p1.end();
  #|      const p2 = encoder.beginComputePass();
  #|      p2.setPipeline(pFinal);
  #|      p2.setBindGroup(0, gFinal);
  #|      p2.dispatchWorkgroups(1, 1, 1);
  #|      p2.end();
  #|      const rb = readbackBuffer(device, encoder, bOut, 4);
  #|      staging = rb.staging;
  #|      device.queue.submit([encoder.finish()]);
  #|      const validation = await device.popErrorScope();
  #|      if (validation) throw new Error("WebGPU validation error: " + (validation.message || validation));
  #|      await staging.mapAsync(GPUMapMode.READ);
  #|      const view = new Float32Array(staging.getMappedRange());
  #|      outScalar[0] = view[0];
  #|      staging.unmap();
  #|      return JSON.stringify({ ok: 1, error: "" });
  #|    } catch (e) {
  #|      return JSON.stringify({ ok: 0, error: String(e && e.message || e) });
  #|    } finally {
  #|      for (const b of buffers) { try { b.destroy(); } catch (_e) {} }
  #|      if (staging) { try { staging.destroy(); } catch (_e) {} }
  #|    }
  #|  }
  #|  async function runAxpy(args) {
  #|    const [wgsl, n, wg, workgroups, alpha, x, y, out] = args;
  #|    const buffers = [];
  #|    let staging = null;
  #|    try {
  #|      const device = await getDevice();
  #|      device.pushErrorScope("validation");
  #|      const pipeline = await compilePipeline(device, wgsl);
  #|      const bX = storageBuffer(device, Float32Array.from(x));
  #|      const bY = storageBuffer(device, Float32Array.from(y));
  #|      const bAlpha = storageBuffer(device, Float32Array.from([alpha]));
  #|      const bOut = device.createBuffer({ size: align4(n * 4), usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC });
  #|      buffers.push(bX, bY, bAlpha, bOut);
  #|      const bindGroup = device.createBindGroup({
  #|        layout: pipeline.getBindGroupLayout(0),
  #|        entries: [
  #|          { binding: 0, resource: { buffer: bX } },
  #|          { binding: 1, resource: { buffer: bY } },
  #|          { binding: 2, resource: { buffer: bAlpha } },
  #|          { binding: 3, resource: { buffer: bOut } }
  #|        ]
  #|      });
  #|      const encoder = device.createCommandEncoder();
  #|      const pass = encoder.beginComputePass();
  #|      pass.setPipeline(pipeline);
  #|      pass.setBindGroup(0, bindGroup);
  #|      pass.dispatchWorkgroups(workgroups, 1, 1);
  #|      pass.end();
  #|      const rb = readbackBuffer(device, encoder, bOut, n * 4);
  #|      staging = rb.staging;
  #|      device.queue.submit([encoder.finish()]);
  #|      const validation = await device.popErrorScope();
  #|      if (validation) throw new Error("WebGPU validation error: " + (validation.message || validation));
  #|      await staging.mapAsync(GPUMapMode.READ);
  #|      const view = new Float32Array(staging.getMappedRange());
  #|      for (let i = 0; i < n; i += 1) out[i] = view[i];
  #|      staging.unmap();
  #|      return JSON.stringify({ ok: 1, error: "" });
  #|    } catch (e) {
  #|      return JSON.stringify({ ok: 0, error: String(e && e.message || e) });
  #|    } finally {
  #|      for (const b of buffers) { try { b.destroy(); } catch (_e) {} }
  #|      if (staging) { try { staging.destroy(); } catch (_e) {} }
  #|    }
  #|  }
  #|  async function runJacobi(args) {
  #|    const [wgsl, n, wg, workgroups, inv_diag, r, out] = args;
  #|    const buffers = [];
  #|    let staging = null;
  #|    try {
  #|      const device = await getDevice();
  #|      device.pushErrorScope("validation");
  #|      const pipeline = await compilePipeline(device, wgsl);
  #|      const bR = storageBuffer(device, Float32Array.from(r));
  #|      const bD = storageBuffer(device, Float32Array.from(inv_diag));
  #|      const bOut = device.createBuffer({ size: align4(n * 4), usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC });
  #|      buffers.push(bR, bD, bOut);
  #|      const bindGroup = device.createBindGroup({
  #|        layout: pipeline.getBindGroupLayout(0),
  #|        entries: [
  #|          { binding: 0, resource: { buffer: bR } },
  #|          { binding: 1, resource: { buffer: bD } },
  #|          { binding: 2, resource: { buffer: bOut } }
  #|        ]
  #|      });
  #|      const encoder = device.createCommandEncoder();
  #|      const pass = encoder.beginComputePass();
  #|      pass.setPipeline(pipeline);
  #|      pass.setBindGroup(0, bindGroup);
  #|      pass.dispatchWorkgroups(workgroups, 1, 1);
  #|      pass.end();
  #|      const rb = readbackBuffer(device, encoder, bOut, n * 4);
  #|      staging = rb.staging;
  #|      device.queue.submit([encoder.finish()]);
  #|      const validation = await device.popErrorScope();
  #|      if (validation) throw new Error("WebGPU validation error: " + (validation.message || validation));
  #|      await staging.mapAsync(GPUMapMode.READ);
  #|      const view = new Float32Array(staging.getMappedRange());
  #|      for (let i = 0; i < n; i += 1) out[i] = view[i];
  #|      staging.unmap();
  #|      return JSON.stringify({ ok: 1, error: "" });
  #|    } catch (e) {
  #|      return JSON.stringify({ ok: 0, error: String(e && e.message || e) });
  #|    } finally {
  #|      for (const b of buffers) { try { b.destroy(); } catch (_e) {} }
  #|      if (staging) { try { staging.destroy(); } catch (_e) {} }
  #|    }
  #|  }
  #|  async function runPoly(args) {
  #|    const [wgslInit, wgslStep, rows, nnz, degree, wg, workgroups, row_ptr, col_indices, values, omega, r, out] = args;
  #|    const buffers = [];
  #|    let staging = null;
  #|    try {
  #|      const device = await getDevice();
  #|      device.pushErrorScope("validation");
  #|      const pInit = await compilePipeline(device, wgslInit);
  #|      const pStep = await compilePipeline(device, wgslStep);
  #|      const bRow = storageBuffer(device, Uint32Array.from(row_ptr));
  #|      const bCol = storageBuffer(device, Uint32Array.from(col_indices));
  #|      const bVal = storageBuffer(device, Float32Array.from(values));
  #|      const bOmega = storageBuffer(device, Float32Array.from([omega]));
  #|      const bR = storageBuffer(device, Float32Array.from(r));
  #|      const bCur0 = device.createBuffer({ size: align4(rows * 4), usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC });
  #|      const bCur1 = device.createBuffer({ size: align4(rows * 4), usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC });
  #|      const bAcc = device.createBuffer({ size: align4(rows * 4), usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC });
  #|      buffers.push(bRow, bCol, bVal, bOmega, bR, bCur0, bCur1, bAcc);
  #|      const gInit = device.createBindGroup({
  #|        layout: pInit.getBindGroupLayout(0),
  #|        entries: [
  #|          { binding: 0, resource: { buffer: bR } },
  #|          { binding: 1, resource: { buffer: bOmega } },
  #|          { binding: 2, resource: { buffer: bCur0 } },
  #|          { binding: 3, resource: { buffer: bAcc } }
  #|        ]
  #|      });
  #|      const encoder = device.createCommandEncoder();
  #|      const p0 = encoder.beginComputePass();
  #|      p0.setPipeline(pInit);
  #|      p0.setBindGroup(0, gInit);
  #|      p0.dispatchWorkgroups(workgroups, 1, 1);
  #|      p0.end();
  #|      for (let step = 0; step < degree; step += 1) {
  #|        const cur = step % 2 === 0 ? bCur0 : bCur1;
  #|        const next = step % 2 === 0 ? bCur1 : bCur0;
  #|        const gStep = device.createBindGroup({
  #|          layout: pStep.getBindGroupLayout(0),
  #|          entries: [
  #|            { binding: 0, resource: { buffer: bRow } },
  #|            { binding: 1, resource: { buffer: bCol } },
  #|            { binding: 2, resource: { buffer: bVal } },
  #|            { binding: 3, resource: { buffer: cur } },
  #|            { binding: 4, resource: { buffer: next } },
  #|            { binding: 5, resource: { buffer: bAcc } },
  #|            { binding: 6, resource: { buffer: bOmega } }
  #|          ]
  #|        });
  #|        const ps = encoder.beginComputePass();
  #|        ps.setPipeline(pStep);
  #|        ps.setBindGroup(0, gStep);
  #|        ps.dispatchWorkgroups(workgroups, 1, 1);
  #|        ps.end();
  #|      }
  #|      const rb = readbackBuffer(device, encoder, bAcc, rows * 4);
  #|      staging = rb.staging;
  #|      device.queue.submit([encoder.finish()]);
  #|      const validation = await device.popErrorScope();
  #|      if (validation) throw new Error("WebGPU validation error: " + (validation.message || validation));
  #|      await staging.mapAsync(GPUMapMode.READ);
  #|      const view = new Float32Array(staging.getMappedRange());
  #|      for (let i = 0; i < rows; i += 1) out[i] = view[i];
  #|      staging.unmap();
  #|      return JSON.stringify({ ok: 1, error: "" });
  #|    } catch (e) {
  #|      return JSON.stringify({ ok: 0, error: String(e && e.message || e) });
  #|    } finally {
  #|      for (const b of buffers) { try { b.destroy(); } catch (_e) {} }
  #|      if (staging) { try { staging.destroy(); } catch (_e) {} }
  #|    }
  #|  }
  #|  H.probe = H.probe.bind(H);
  #|  H.spmv = (args) => runSpMV(args);
  #|  H.dot = (args) => runDot(args);
  #|  H.norm2 = (args) => runNorm2(args);
  #|  H.axpy = (args) => runAxpy(args);
  #|  H.jacobi = (args) => runJacobi(args);
  #|  H.poly = (args) => runPoly(args);
  #|  globalThis.__mbtSparseWebGpuHost = H;
  #|}

///|
#cfg(target="js")
extern "js" fn webgpu_js_probe_promise() -> @js_async.Promise[String] =
  #|() => globalThis.__mbtSparseWebGpuHost.probe()

///|
#cfg(target="js")
extern "js" fn webgpu_js_exec_spmv_promise(
  wgsl : String,
  rows : Int32,
  cols : Int32,
  nnz : Int32,
  wg : Int32,
  workgroups : Int32,
  row_ptr : FixedArray[Int32],
  col_indices : FixedArray[Int32],
  values : FixedArray[Double],
  x : FixedArray[Double],
  out : FixedArray[Double],
) -> @js_async.Promise[String] =
  #|(wgsl, rows, cols, nnz, wg, workgroups, row_ptr, col_indices, values, x, out) =>
  #|  globalThis.__mbtSparseWebGpuHost.spmv([wgsl, rows, cols, nnz, wg, workgroups, row_ptr, col_indices, values, x, out])

///|
#cfg(target="js")
extern "js" fn webgpu_js_exec_dot_promise(
  wgsl_partial : String,
  wgsl_finalize : String,
  n : Int32,
  chunks : Int32,
  wg : Int32,
  x : FixedArray[Double],
  y : FixedArray[Double],
  out_scalar : FixedArray[Double],
) -> @js_async.Promise[String] =
  #|(wgslPartial, wgslFinalize, n, chunks, wg, x, y, outScalar) =>
  #|  globalThis.__mbtSparseWebGpuHost.dot([wgslPartial, wgslFinalize, n, chunks, wg, x, y, outScalar])

///|
#cfg(target="js")
extern "js" fn webgpu_js_exec_norm2_promise(
  wgsl_partial : String,
  wgsl_finalize : String,
  n : Int32,
  chunks : Int32,
  wg : Int32,
  x : FixedArray[Double],
  out_scalar : FixedArray[Double],
) -> @js_async.Promise[String] =
  #|(wgslPartial, wgslFinalize, n, chunks, wg, x, outScalar) =>
  #|  globalThis.__mbtSparseWebGpuHost.norm2([wgslPartial, wgslFinalize, n, chunks, wg, x, outScalar])

///|
#cfg(target="js")
extern "js" fn webgpu_js_exec_axpy_promise(
  wgsl : String,
  n : Int32,
  wg : Int32,
  workgroups : Int32,
  alpha : Double,
  x : FixedArray[Double],
  y : FixedArray[Double],
  out : FixedArray[Double],
) -> @js_async.Promise[String] =
  #|(wgsl, n, wg, workgroups, alpha, x, y, out) =>
  #|  globalThis.__mbtSparseWebGpuHost.axpy([wgsl, n, wg, workgroups, alpha, x, y, out])

///|
#cfg(target="js")
extern "js" fn webgpu_js_exec_jacobi_promise(
  wgsl : String,
  n : Int32,
  wg : Int32,
  workgroups : Int32,
  inv_diag : FixedArray[Double],
  r : FixedArray[Double],
  out : FixedArray[Double],
) -> @js_async.Promise[String] =
  #|(wgsl, n, wg, workgroups, inv_diag, r, out) =>
  #|  globalThis.__mbtSparseWebGpuHost.jacobi([wgsl, n, wg, workgroups, inv_diag, r, out])

///|
#cfg(target="js")
extern "js" fn webgpu_js_exec_poly_promise(
  wgsl_init : String,
  wgsl_step : String,
  rows : Int32,
  nnz : Int32,
  degree : Int32,
  wg : Int32,
  workgroups : Int32,
  row_ptr : FixedArray[Int32],
  col_indices : FixedArray[Int32],
  values : FixedArray[Double],
  omega : Double,
  r : FixedArray[Double],
  out : FixedArray[Double],
) -> @js_async.Promise[String] =
  #|(wgslInit, wgslStep, rows, nnz, degree, wg, workgroups, row_ptr, col_indices, values, omega, r, out) =>
  #|  globalThis.__mbtSparseWebGpuHost.poly([wgslInit, wgslStep, rows, nnz, degree, wg, workgroups, row_ptr, col_indices, values, omega, r, out])

///|
#cfg(target="js")
async fn webgpu_probe_platform_async() -> WebGpuCapabilities {
  webgpu_js_ensure_host()
  let text = webgpu_js_probe_promise().wait() catch {
    err =>
      return webgpu_unavailable_capabilities(
        "WebGPU capability probe failed: \{err}",
      )
  }
  webgpu_parse_capabilities_json(text)
}

///|
#cfg(not(target="js"))
#warnings("-unused_async")
async fn webgpu_probe_platform_async() -> WebGpuCapabilities {
  webgpu_unavailable_capabilities(
    "\{backend_target_name()} target has no WebGPU JS host bindings; WebGPU reported unavailable",
  )
}

///|
/// Performs a real capability probe: on `js` targets this requests adapter and
/// device from `navigator.gpu` and reports adapter info, limits and features;
/// other targets report explicit unavailability with a reason.
pub async fn probe_webgpu_capabilities() -> WebGpuCapabilities {
  webgpu_probe_platform_async()
}

///|
#cfg(target="js")
fn webgpu_parse_host_status(text : String) -> Result[Unit, String] {
  let parsed = @json.parse(text) catch {
    _ => return Err("malformed WebGPU host status JSON")
  }
  match parsed {
    { "ok": Number(ok_num, ..), "error": String(error), .. } =>
      if ok_num != 0.0 {
        Ok(())
      } else if error.length() > 0 {
        Err(error)
      } else {
        Err("WebGPU host reported failure without message")
      }
    _ => Err("unexpected WebGPU host status shape")
  }
}

///|
#cfg(target="js")
fn webgpu_fixed_f64(values : Array[Double]) -> FixedArray[Double] {
  let result = FixedArray::make(values.length(), 0.0)
  for index = 0; index < values.length(); index = index + 1 {
    result[index] = values[index]
  }
  result
}

///|
#cfg(target="js")
fn webgpu_fixed_i32(values : Array[Int32]) -> FixedArray[Int32] {
  let result = FixedArray::make(values.length(), 0)
  for index = 0; index < values.length(); index = index + 1 {
    result[index] = values[index]
  }
  result
}

///|
#cfg(target="js")
fn webgpu_fixed_to_array_f64(values : FixedArray[Double]) -> Array[Double] {
  let result = Array::make(values.length(), 0.0)
  for index = 0; index < values.length(); index = index + 1 {
    result[index] = values[index]
  }
  result
}

///|
#cfg(target="js")
fn webgpu_host_error_text(error : Error) -> String {
  error.to_string()
}

///|
#cfg(target="js")
async fn webgpu_host_spmv(
  plan : WebGpuKernelPlan,
  a : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[Array[Double], String] {
  webgpu_js_ensure_host()
  let rows = a.row_ptr.length() - 1
  let wgsl = plan.stages[0].wgsl
  let row_ptr = webgpu_fixed_i32(a.row_ptr)
  let col_indices = webgpu_fixed_i32(a.col_indices)
  let values = webgpu_fixed_f64(a.values)
  let x_fixed = webgpu_fixed_f64(x)
  let out = FixedArray::make(rows, 0.0)
  let workgroups = plan.stages[0].dispatch.workgroups_x
  let promise = webgpu_js_exec_spmv_promise(
    wgsl,
    rows,
    a.cols,
    a.values.length(),
    plan.workgroup_size,
    workgroups,
    row_ptr,
    col_indices,
    values,
    x_fixed,
    out,
  )
  let status = promise.wait() catch {
    err =>
      return Err("WebGPU SpMV host call failed: \{webgpu_host_error_text(err)}")
  }
  match webgpu_parse_host_status(status) {
    Ok(_) => Ok(webgpu_fixed_to_array_f64(out))
    Err(error) => Err(error)
  }
}

///|
#cfg(not(target="js"))
#warnings("-unused_async")
async fn webgpu_host_spmv(
  _plan : WebGpuKernelPlan,
  _a : @core.SparseMatrix[Double],
  _x : Array[Double],
) -> Result[Array[Double], String] {
  Err("WebGPU host bindings are only available on the js target")
}

///|
#cfg(target="js")
async fn webgpu_host_dot(
  plan : WebGpuKernelPlan,
  x : Array[Double],
  y : Array[Double],
) -> Result[Double, String] {
  webgpu_js_ensure_host()
  let partial_wgsl = plan.stages[0].wgsl
  let finalize_wgsl = plan.stages[1].wgsl
  let chunks = plan.stages[0].dispatch.workgroups_x
  let x_fixed = webgpu_fixed_f64(x)
  let y_fixed = webgpu_fixed_f64(y)
  let out = FixedArray::make(1, 0.0)
  let promise = webgpu_js_exec_dot_promise(
    partial_wgsl,
    finalize_wgsl,
    x.length(),
    chunks,
    plan.workgroup_size,
    x_fixed,
    y_fixed,
    out,
  )
  let status = promise.wait() catch {
    err =>
      return Err("WebGPU dot host call failed: \{webgpu_host_error_text(err)}")
  }
  match webgpu_parse_host_status(status) {
    Ok(_) => Ok(out[0])
    Err(error) => Err(error)
  }
}

///|
#cfg(not(target="js"))
#warnings("-unused_async")
async fn webgpu_host_dot(
  _plan : WebGpuKernelPlan,
  _x : Array[Double],
  _y : Array[Double],
) -> Result[Double, String] {
  Err("WebGPU host bindings are only available on the js target")
}

///|
#cfg(target="js")
async fn webgpu_host_norm2(
  plan : WebGpuKernelPlan,
  x : Array[Double],
) -> Result[Double, String] {
  webgpu_js_ensure_host()
  let partial_wgsl = plan.stages[0].wgsl
  let finalize_wgsl = plan.stages[1].wgsl
  let chunks = plan.stages[0].dispatch.workgroups_x
  let x_fixed = webgpu_fixed_f64(x)
  let out = FixedArray::make(1, 0.0)
  let promise = webgpu_js_exec_norm2_promise(
    partial_wgsl,
    finalize_wgsl,
    x.length(),
    chunks,
    plan.workgroup_size,
    x_fixed,
    out,
  )
  let status = promise.wait() catch {
    err =>
      return Err(
        "WebGPU norm2 host call failed: \{webgpu_host_error_text(err)}",
      )
  }
  match webgpu_parse_host_status(status) {
    Ok(_) => Ok(out[0])
    Err(error) => Err(error)
  }
}

///|
#cfg(not(target="js"))
#warnings("-unused_async")
async fn webgpu_host_norm2(
  _plan : WebGpuKernelPlan,
  _x : Array[Double],
) -> Result[Double, String] {
  Err("WebGPU host bindings are only available on the js target")
}

///|
#cfg(target="js")
async fn webgpu_host_axpy(
  plan : WebGpuKernelPlan,
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
) -> Result[Array[Double], String] {
  webgpu_js_ensure_host()
  let wgsl = plan.stages[0].wgsl
  let n = x.length()
  let out = FixedArray::make(n, 0.0)
  let workgroups = plan.stages[0].dispatch.workgroups_x
  let promise = webgpu_js_exec_axpy_promise(
    wgsl,
    n,
    plan.workgroup_size,
    workgroups,
    alpha,
    webgpu_fixed_f64(x),
    webgpu_fixed_f64(y),
    out,
  )
  let status = promise.wait() catch {
    err =>
      return Err("WebGPU axpy host call failed: \{webgpu_host_error_text(err)}")
  }
  match webgpu_parse_host_status(status) {
    Ok(_) => Ok(webgpu_fixed_to_array_f64(out))
    Err(error) => Err(error)
  }
}

///|
#cfg(not(target="js"))
#warnings("-unused_async")
async fn webgpu_host_axpy(
  _plan : WebGpuKernelPlan,
  _alpha : Double,
  _x : Array[Double],
  _y : Array[Double],
) -> Result[Array[Double], String] {
  Err("WebGPU host bindings are only available on the js target")
}

///|
#cfg(target="js")
async fn webgpu_host_precond_jacobi(
  plan : WebGpuKernelPlan,
  inv_diag : Array[Double],
  r : Array[Double],
) -> Result[Array[Double], String] {
  webgpu_js_ensure_host()
  let wgsl = plan.stages[0].wgsl
  let n = r.length()
  let out = FixedArray::make(n, 0.0)
  let workgroups = plan.stages[0].dispatch.workgroups_x
  let promise = webgpu_js_exec_jacobi_promise(
    wgsl,
    n,
    plan.workgroup_size,
    workgroups,
    webgpu_fixed_f64(inv_diag),
    webgpu_fixed_f64(r),
    out,
  )
  let status = promise.wait() catch {
    err =>
      return Err(
        "WebGPU Jacobi apply host call failed: \{webgpu_host_error_text(err)}",
      )
  }
  match webgpu_parse_host_status(status) {
    Ok(_) => Ok(webgpu_fixed_to_array_f64(out))
    Err(error) => Err(error)
  }
}

///|
#cfg(not(target="js"))
#warnings("-unused_async")
async fn webgpu_host_precond_jacobi(
  _plan : WebGpuKernelPlan,
  _inv_diag : Array[Double],
  _r : Array[Double],
) -> Result[Array[Double], String] {
  Err("WebGPU host bindings are only available on the js target")
}

///|
#cfg(target="js")
async fn webgpu_host_precond_polynomial(
  plan : WebGpuKernelPlan,
  a : @core.SparseMatrix[Double],
  omega : Double,
  r : Array[Double],
) -> Result[Array[Double], String] {
  webgpu_js_ensure_host()
  let init_wgsl = plan.stages[0].wgsl
  let step_wgsl = plan.stages[1].wgsl
  let rows = a.row_ptr.length() - 1
  let out = FixedArray::make(rows, 0.0)
  let workgroups = plan.stages[0].dispatch.workgroups_x
  let promise = webgpu_js_exec_poly_promise(
    init_wgsl,
    step_wgsl,
    rows,
    a.values.length(),
    plan.stages[1].repeat_count,
    plan.workgroup_size,
    workgroups,
    webgpu_fixed_i32(a.row_ptr),
    webgpu_fixed_i32(a.col_indices),
    webgpu_fixed_f64(a.values),
    omega,
    webgpu_fixed_f64(r),
    out,
  )
  let status = promise.wait() catch {
    err =>
      return Err(
        "WebGPU polynomial apply host call failed: \{webgpu_host_error_text(err)}",
      )
  }
  match webgpu_parse_host_status(status) {
    Ok(_) => Ok(webgpu_fixed_to_array_f64(out))
    Err(error) => Err(error)
  }
}

///|
#cfg(not(target="js"))
#warnings("-unused_async")
async fn webgpu_host_precond_polynomial(
  _plan : WebGpuKernelPlan,
  _a : @core.SparseMatrix[Double],
  _omega : Double,
  _r : Array[Double],
) -> Result[Array[Double], String] {
  Err("WebGPU host bindings are only available on the js target")
}

///|
fn webgpu_backend_fallback_info(
  self : WebGpuBackend,
  operation : String,
  caps : WebGpuCapabilities,
  reason : String,
  kind : PreconditionerKind?,
  preconditioner_reason : String,
  threshold_fallback : Bool,
  capability_fallback : Bool,
  execution_error_fallback : Bool,
) -> WebGpuExecutionInfo {
  self.fallback_calls = self.fallback_calls + 1L
  if threshold_fallback {
    self.threshold_fallbacks = self.threshold_fallbacks + 1L
  }
  if capability_fallback {
    self.capability_fallbacks = self.capability_fallbacks + 1L
  }
  if execution_error_fallback {
    self.execution_error_fallbacks = self.execution_error_fallbacks + 1L
  }
  WebGpuExecutionInfo::{
    operation,
    backend_used: "portable_scalar",
    device_used: false,
    dispatched: false,
    fallback_used: true,
    fallback_reason: reason,
    consistency_checked: false,
    consistent: true,
    max_relative_error: 0.0,
    tolerance: self.config.tolerance,
    kernel_plan_name: "",
    workgroups_dispatched: 0,
    preconditioner_kind: kind,
    preconditioner_plan_reason: preconditioner_reason,
    capabilities: caps,
    host_error: "",
  }
}

///|
fn webgpu_backend_device_info(
  self : WebGpuBackend,
  operation : String,
  caps : WebGpuCapabilities,
  plan : WebGpuKernelPlan,
  check : WebGpuReadbackCheck,
  kind : PreconditionerKind?,
  preconditioner_reason : String,
  host_error : String,
) -> WebGpuExecutionInfo {
  self.device_calls = self.device_calls + 1L
  self.readback_checks = self.readback_checks + 1L
  if check.max_relative_error > self.max_relative_error_seen {
    self.max_relative_error_seen = check.max_relative_error
  }
  let mut workgroups = 0
  for stage in plan.stages {
    if stage.repeat_count > 0 {
      workgroups = workgroups + stage.dispatch.workgroups_x * stage.repeat_count
    }
  }
  WebGpuExecutionInfo::{
    operation,
    backend_used: "webgpu",
    device_used: true,
    dispatched: true,
    fallback_used: false,
    fallback_reason: "",
    consistency_checked: true,
    consistent: check.consistent,
    max_relative_error: check.max_relative_error,
    tolerance: check.tolerance,
    kernel_plan_name: plan.plan_name,
    workgroups_dispatched: workgroups,
    preconditioner_kind: kind,
    preconditioner_plan_reason: preconditioner_reason,
    capabilities: caps,
    host_error,
  }
}

///|
fn webgpu_backend_mismatch_info(
  self : WebGpuBackend,
  operation : String,
  caps : WebGpuCapabilities,
  plan : WebGpuKernelPlan,
  check : WebGpuReadbackCheck,
  kind : PreconditionerKind?,
  preconditioner_reason : String,
) -> WebGpuExecutionInfo {
  self.fallback_calls = self.fallback_calls + 1L
  self.mismatch_count = self.mismatch_count + 1L
  self.device_calls = self.device_calls + 1L
  self.readback_checks = self.readback_checks + 1L
  if check.max_relative_error > self.max_relative_error_seen {
    self.max_relative_error_seen = check.max_relative_error
  }
  WebGpuExecutionInfo::{
    operation,
    backend_used: "portable_scalar",
    device_used: true,
    dispatched: true,
    fallback_used: true,
    fallback_reason: if check.non_finite {
      "WebGPU read-back contained non-finite values; fell back to Portable scalar result"
    } else {
      "WebGPU read-back inconsistent with Portable scalar reference (max_relative_error=\{check.max_relative_error}, tolerance=\{check.tolerance}); fell back to Portable"
    },
    consistency_checked: true,
    consistent: false,
    max_relative_error: check.max_relative_error,
    tolerance: check.tolerance,
    kernel_plan_name: plan.plan_name,
    workgroups_dispatched: plan.stages[0].dispatch.workgroups_x,
    preconditioner_kind: kind,
    preconditioner_plan_reason: preconditioner_reason,
    capabilities: caps,
    host_error: "",
  }
}

///|
fn webgpu_backend_preconditioner_portable_apply(
  a : @core.SparseMatrix[Double],
  kind : PreconditionerKind,
  r : Array[Double],
  config : AutoPreconditionerConfig,
) -> Result[Array[Double], @core.SparseError] {
  let preconditioner = match build_solver_preconditioner(a, kind, config) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let rows = a.row_ptr.length() - 1
  if rows < 0 || a.cols != rows || r.length() != rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !runtime_vector_is_finite(r) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let out = Array::make(rows, 0.0)
  let work0 = Array::make(rows, 0.0)
  let work1 = Array::make(rows, 0.0)
  match preconditioner.apply_into(r, out, work0, work1, rows) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  for value in out {
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(out)
}

///|
fn webgpu_backend_jacobi_inv_diag(
  a : @core.SparseMatrix[Double],
) -> Result[Array[Double], @core.SparseError] {
  match runtime_validate_csr(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let rows = a.row_ptr.length() - 1
  if a.cols != rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let inv_diag = Array::make(rows, 0.0)
  for row = 0; row < rows; row = row + 1 {
    let start = a.row_ptr[row]
    let end = a.row_ptr[row + 1]
    let mut found = false
    let mut diagonal = 0.0
    for position = start; position < end; position = position + 1 {
      let col = a.col_indices[position]
      let value = a.values[position]
      if !runtime_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      if col == row {
        diagonal = value
        found = true
      }
    }
    if !found || diagonal == 0.0 || !runtime_is_finite(diagonal) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    inv_diag[row] = 1.0 / diagonal
  }
  Ok(inv_diag)
}

///|
pub async fn WebGpuBackend::spmv(
  self : WebGpuBackend,
  a : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[WebGpuResult[Array[Double]], @core.SparseError] {
  self.calls = self.calls + 1L
  let portable = match adapter_spmv_csr(a, x) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let rows = a.row_ptr.length() - 1
  let nnz = a.values.length()
  let caps = probe_webgpu_capabilities()
  if !self.config.prefer_webgpu {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "spmv_csr",
        caps,
        "WebGPU offload disabled by configuration (prefer_webgpu=false)",
        None,
        "",
        false,
        false,
        false,
      ),
      value: portable,
    })
  }
  if rows == 0 || a.cols == 0 || nnz == 0 {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "spmv_csr",
        caps,
        "empty or zero-size matrix (rows=\{rows}, cols=\{a.cols}, nnz=\{nnz}) uses Portable fallback",
        None,
        "",
        true,
        false,
        false,
      ),
      value: portable,
    })
  }
  if nnz < self.config.min_spmv_nnz {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "spmv_csr",
        caps,
        "matrix nnz \{nnz} below WebGPU SpMV threshold \{self.config.min_spmv_nnz}; using Portable",
        None,
        "",
        true,
        false,
        false,
      ),
      value: portable,
    })
  }
  if !caps.available {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "spmv_csr",
        caps,
        "WebGPU unavailable: \{caps.reason}",
        None,
        "",
        false,
        true,
        false,
      ),
      value: portable,
    })
  }
  let plan = match
    webgpu_plan_spmv(
      rows,
      a.cols,
      nnz,
      workgroup_size=self.config.workgroup_size,
    ) {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "spmv_csr",
          caps,
          "WebGPU SpMV planning failed: \{solver_pipeline_error_label(error)}; using Portable",
          None,
          "",
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  let actual = match webgpu_host_spmv(plan, a, x) {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "spmv_csr",
          caps,
          "WebGPU SpMV execution failed: \{error}; using Portable",
          None,
          "",
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  let check = match
    webgpu_compare_vectors(portable, actual, self.config.tolerance) {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "spmv_csr",
          caps,
          "WebGPU SpMV read-back validation failed: \{solver_pipeline_error_label(error)}; using Portable",
          None,
          "",
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  if !self.config.verify_against_portable && !check.non_finite {
    return Ok(WebGpuResult::{
      info: webgpu_backend_device_info(
        self,
        "spmv_csr",
        caps,
        plan,
        WebGpuReadbackCheck::{
          consistent: true,
          non_finite: false,
          elements_checked: check.elements_checked,
          max_relative_error: check.max_relative_error,
          tolerance: check.tolerance,
        },
        None,
        "",
        "",
      ),
      value: actual,
    })
  }
  if check.consistent {
    Ok(WebGpuResult::{
      info: webgpu_backend_device_info(
        self,
        "spmv_csr",
        caps,
        plan,
        check,
        None,
        "",
        "",
      ),
      value: actual,
    })
  } else {
    Ok(WebGpuResult::{
      info: webgpu_backend_mismatch_info(
        self,
        "spmv_csr",
        caps,
        plan,
        check,
        None,
        "",
      ),
      value: portable,
    })
  }
}

///|
pub async fn WebGpuBackend::dot(
  self : WebGpuBackend,
  x : Array[Double],
  y : Array[Double],
) -> Result[WebGpuResult[Double], @core.SparseError] {
  self.calls = self.calls + 1L
  let portable = match adapter_dot(x, y) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let n = x.length()
  let caps = probe_webgpu_capabilities()
  if !self.config.prefer_webgpu {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "dot",
        caps,
        "WebGPU offload disabled by configuration (prefer_webgpu=false)",
        None,
        "",
        false,
        false,
        false,
      ),
      value: portable,
    })
  }
  if n == 0 || n < self.config.min_vector_elements {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "dot",
        caps,
        "vector length \{n} below WebGPU dot threshold \{self.config.min_vector_elements}; using Portable",
        None,
        "",
        true,
        false,
        false,
      ),
      value: portable,
    })
  }
  if !caps.available {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "dot",
        caps,
        "WebGPU unavailable: \{caps.reason}",
        None,
        "",
        false,
        true,
        false,
      ),
      value: portable,
    })
  }
  let plan = match
    webgpu_plan_dot(
      n,
      workgroup_size=self.config.workgroup_size,
      max_chunks=self.config.max_reduction_chunks,
    ) {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "dot",
          caps,
          "WebGPU dot planning failed: \{solver_pipeline_error_label(error)}; using Portable",
          None,
          "",
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  let actual = match webgpu_host_dot(plan, x, y) {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "dot",
          caps,
          "WebGPU dot execution failed: \{error}; using Portable",
          None,
          "",
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  let check = match
    webgpu_compare_scalars(portable, actual, self.config.tolerance) {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "dot",
          caps,
          "WebGPU dot read-back validation failed: \{solver_pipeline_error_label(error)}; using Portable",
          None,
          "",
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  if check.consistent {
    Ok(WebGpuResult::{
      info: webgpu_backend_device_info(
        self,
        "dot",
        caps,
        plan,
        check,
        None,
        "",
        "",
      ),
      value: actual,
    })
  } else {
    Ok(WebGpuResult::{
      info: webgpu_backend_mismatch_info(
        self,
        "dot",
        caps,
        plan,
        check,
        None,
        "",
      ),
      value: portable,
    })
  }
}

///|
pub async fn WebGpuBackend::norm2(
  self : WebGpuBackend,
  x : Array[Double],
) -> Result[WebGpuResult[Double], @core.SparseError] {
  self.calls = self.calls + 1L
  let portable = match adapter_norm2(x) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let n = x.length()
  let caps = probe_webgpu_capabilities()
  if !self.config.prefer_webgpu {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "norm2",
        caps,
        "WebGPU offload disabled by configuration (prefer_webgpu=false)",
        None,
        "",
        false,
        false,
        false,
      ),
      value: portable,
    })
  }
  if n == 0 || n < self.config.min_vector_elements {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "norm2",
        caps,
        "vector length \{n} below WebGPU norm2 threshold \{self.config.min_vector_elements}; using Portable",
        None,
        "",
        true,
        false,
        false,
      ),
      value: portable,
    })
  }
  if !caps.available {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "norm2",
        caps,
        "WebGPU unavailable: \{caps.reason}",
        None,
        "",
        false,
        true,
        false,
      ),
      value: portable,
    })
  }
  let plan = match
    webgpu_plan_norm2(
      n,
      workgroup_size=self.config.workgroup_size,
      max_chunks=self.config.max_reduction_chunks,
    ) {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "norm2",
          caps,
          "WebGPU norm2 planning failed: \{solver_pipeline_error_label(error)}; using Portable",
          None,
          "",
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  let actual = match webgpu_host_norm2(plan, x) {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "norm2",
          caps,
          "WebGPU norm2 execution failed: \{error}; using Portable",
          None,
          "",
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  let check = match
    webgpu_compare_scalars(portable, actual, self.config.tolerance) {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "norm2",
          caps,
          "WebGPU norm2 read-back validation failed: \{solver_pipeline_error_label(error)}; using Portable",
          None,
          "",
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  if check.consistent {
    Ok(WebGpuResult::{
      info: webgpu_backend_device_info(
        self,
        "norm2",
        caps,
        plan,
        check,
        None,
        "",
        "",
      ),
      value: actual,
    })
  } else {
    Ok(WebGpuResult::{
      info: webgpu_backend_mismatch_info(
        self,
        "norm2",
        caps,
        plan,
        check,
        None,
        "",
      ),
      value: portable,
    })
  }
}

///|
pub async fn WebGpuBackend::axpy(
  self : WebGpuBackend,
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
) -> Result[WebGpuResult[Array[Double]], @core.SparseError] {
  self.calls = self.calls + 1L
  let portable = match adapter_axpy(alpha, x, y) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let n = x.length()
  let caps = probe_webgpu_capabilities()
  if !self.config.prefer_webgpu {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "axpy",
        caps,
        "WebGPU offload disabled by configuration (prefer_webgpu=false)",
        None,
        "",
        false,
        false,
        false,
      ),
      value: portable,
    })
  }
  if n == 0 || n < self.config.min_vector_elements {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "axpy",
        caps,
        "vector length \{n} below WebGPU axpy threshold \{self.config.min_vector_elements}; using Portable",
        None,
        "",
        true,
        false,
        false,
      ),
      value: portable,
    })
  }
  if !caps.available {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "axpy",
        caps,
        "WebGPU unavailable: \{caps.reason}",
        None,
        "",
        false,
        true,
        false,
      ),
      value: portable,
    })
  }
  let plan = match
    webgpu_plan_axpy(n, workgroup_size=self.config.workgroup_size) {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "axpy",
          caps,
          "WebGPU axpy planning failed: \{solver_pipeline_error_label(error)}; using Portable",
          None,
          "",
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  let actual = match webgpu_host_axpy(plan, alpha, x, y) {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "axpy",
          caps,
          "WebGPU axpy execution failed: \{error}; using Portable",
          None,
          "",
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  let check = match
    webgpu_compare_vectors(portable, actual, self.config.tolerance) {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "axpy",
          caps,
          "WebGPU axpy read-back validation failed: \{solver_pipeline_error_label(error)}; using Portable",
          None,
          "",
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  if check.consistent {
    Ok(WebGpuResult::{
      info: webgpu_backend_device_info(
        self,
        "axpy",
        caps,
        plan,
        check,
        None,
        "",
        "",
      ),
      value: actual,
    })
  } else {
    Ok(WebGpuResult::{
      info: webgpu_backend_mismatch_info(
        self,
        "axpy",
        caps,
        plan,
        check,
        None,
        "",
      ),
      value: portable,
    })
  }
}

///|
pub async fn WebGpuBackend::preconditioner_apply(
  self : WebGpuBackend,
  a : @core.SparseMatrix[Double],
  kind : PreconditionerKind,
  r : Array[Double],
  auto_config : AutoPreconditionerConfig,
) -> Result[WebGpuResult[Array[Double]], @core.SparseError] {
  self.calls = self.calls + 1L
  let portable = match
    webgpu_backend_preconditioner_portable_apply(a, kind, r, auto_config) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let rows = a.row_ptr.length() - 1
  let nnz = a.values.length()
  let caps = probe_webgpu_capabilities()
  let precond_plan = match
    webgpu_plan_preconditioner_apply(
      kind,
      rows,
      nnz,
      degree=auto_config.polynomial_degree,
      workgroup_size=self.config.workgroup_size,
    ) {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "preconditioner_apply",
          caps,
          "WebGPU preconditioner planning failed: \{solver_pipeline_error_label(error)}; using Portable",
          Some(kind),
          "",
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  if !self.config.prefer_webgpu {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "preconditioner_apply",
        caps,
        "WebGPU offload disabled by configuration (prefer_webgpu=false)",
        Some(kind),
        precond_plan.reason,
        false,
        false,
        false,
      ),
      value: portable,
    })
  }
  if !self.config.allow_preconditioner_offload {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "preconditioner_apply",
        caps,
        "WebGPU preconditioner offload disabled by configuration",
        Some(kind),
        precond_plan.reason,
        false,
        false,
        false,
      ),
      value: portable,
    })
  }
  if !precond_plan.supported {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "preconditioner_apply",
        caps,
        precond_plan.reason,
        Some(kind),
        precond_plan.reason,
        false,
        false,
        false,
      ),
      value: portable,
    })
  }
  if rows == 0 ||
    rows < self.config.min_vector_elements ||
    (kind == Polynomial && nnz < self.config.min_spmv_nnz) {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "preconditioner_apply",
        caps,
        "preconditioner size (rows=\{rows}, nnz=\{nnz}) below WebGPU offload thresholds (min_vector_elements=\{self.config.min_vector_elements}, min_spmv_nnz=\{self.config.min_spmv_nnz}); using Portable",
        Some(kind),
        precond_plan.reason,
        true,
        false,
        false,
      ),
      value: portable,
    })
  }
  if !caps.available {
    return Ok(WebGpuResult::{
      info: webgpu_backend_fallback_info(
        self,
        "preconditioner_apply",
        caps,
        "WebGPU unavailable: \{caps.reason}",
        Some(kind),
        precond_plan.reason,
        false,
        true,
        false,
      ),
      value: portable,
    })
  }
  let plan = match precond_plan.kernel_plan {
    Some(value) => value
    None =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "preconditioner_apply",
          caps,
          "WebGPU preconditioner plan missing kernel plan; using Portable",
          Some(kind),
          precond_plan.reason,
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  let actual_result : Result[Array[Double], String] = match kind {
    Jacobi => {
      let inv_diag = match webgpu_backend_jacobi_inv_diag(a) {
        Ok(value) => value
        Err(error) =>
          return Ok(WebGpuResult::{
            info: webgpu_backend_fallback_info(
              self,
              "preconditioner_apply",
              caps,
              "Jacobi diagonal preparation failed: \{solver_pipeline_error_label(error)}; using Portable",
              Some(kind),
              precond_plan.reason,
              false,
              false,
              true,
            ),
            value: portable,
          })
      }
      webgpu_host_precond_jacobi(plan, inv_diag, r)
    }
    Polynomial => {
      let polynomial = match
        @solvers.PolynomialPreconditioner::from_matrix(
          a,
          auto_config.polynomial_degree,
        ) {
        Ok(value) => value
        Err(error) =>
          return Ok(WebGpuResult::{
            info: webgpu_backend_fallback_info(
              self,
              "preconditioner_apply",
              caps,
              "polynomial preconditioner preparation failed: \{solver_pipeline_error_label(error)}; using Portable",
              Some(kind),
              precond_plan.reason,
              false,
              false,
              true,
            ),
            value: portable,
          })
      }
      webgpu_host_precond_polynomial(plan, a, polynomial.omega(), r)
    }
    _ => Err("unsupported preconditioner reached WebGPU execution")
  }
  let actual = match actual_result {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "preconditioner_apply",
          caps,
          "WebGPU preconditioner execution failed: \{error}; using Portable",
          Some(kind),
          precond_plan.reason,
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  let check = match
    webgpu_compare_vectors(portable, actual, self.config.tolerance) {
    Ok(value) => value
    Err(error) =>
      return Ok(WebGpuResult::{
        info: webgpu_backend_fallback_info(
          self,
          "preconditioner_apply",
          caps,
          "WebGPU preconditioner read-back validation failed: \{solver_pipeline_error_label(error)}; using Portable",
          Some(kind),
          precond_plan.reason,
          false,
          false,
          true,
        ),
        value: portable,
      })
  }
  if check.consistent {
    Ok(WebGpuResult::{
      info: webgpu_backend_device_info(
        self,
        "preconditioner_apply",
        caps,
        plan,
        check,
        Some(kind),
        precond_plan.reason,
        "",
      ),
      value: actual,
    })
  } else {
    Ok(WebGpuResult::{
      info: webgpu_backend_mismatch_info(
        self,
        "preconditioner_apply",
        caps,
        plan,
        check,
        Some(kind),
        precond_plan.reason,
      ),
      value: portable,
    })
  }
}
