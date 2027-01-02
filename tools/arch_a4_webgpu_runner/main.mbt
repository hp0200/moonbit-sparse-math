///|
#cfg(target="js")
extern "js" fn a4_publish_result(text : String) -> Unit =
  #|(text) => {
  #|  if (typeof document !== "undefined") {
  #|    const el = document.getElementById("out");
  #|    if (el) el.textContent = text;
  #|    document.title = "A4_DONE";
  #|  }
  #|  if (typeof globalThis !== "undefined") {
  #|    globalThis.__a4Result = text;
  #|    if (typeof globalThis.dispatchEvent === "function" && typeof CustomEvent === "function") {
  #|      globalThis.dispatchEvent(new CustomEvent("a4-done", { detail: text }));
  #|    }
  #|  }
  #|  if (typeof console !== "undefined") console.log(text);
  #|}

///|
fn a4_runner_tridiag(n : Int32) -> @root.SparseMatrix[Double] {
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  for row = 0; row < n; row = row + 1 {
    if row > 0 {
      values.push(-1.0)
      col_indices.push(row - 1)
    }
    values.push(4.0)
    col_indices.push(row)
    if row + 1 < n {
      values.push(-1.0)
      col_indices.push(row + 1)
    }
    row_ptr.push(values.length())
  }
  @root.SparseMatrix::{ values, col_indices, row_ptr, cols: n, }
}

///|
fn a4_runner_vec(n : Int32, seed : Int32) -> Array[Double] {
  let out = Array::make(n, 0.0)
  for i = 0; i < n; i = i + 1 {
    out[i] = ((i * 7 + seed) % 11 - 5).to_double() * 0.25
  }
  out
}

///|
fn a4_runner_sample(values : Array[Double]) -> String {
  let builder = StringBuilder()
  builder.write_string("[")
  for i = 0; i < values.length() && i < 4; i = i + 1 {
    if i > 0 {
      builder.write_string(",")
    }
    builder.write_string(values[i].to_string())
  }
  builder.write_string("]")
  builder.to_string()
}

///|
fn a4_runner_info_json(info : @root.WebGpuExecutionInfo) -> Json {
  let precond = match info.preconditioner_kind {
    Some(kind) => kind.name()
    None => ""
  }
  {
    "operation": info.operation,
    "backend_used": info.backend_used,
    "device_used": info.device_used,
    "dispatched": info.dispatched,
    "fallback_used": info.fallback_used,
    "fallback_reason": info.fallback_reason,
    "consistency_checked": info.consistency_checked,
    "consistent": info.consistent,
    "max_relative_error": info.max_relative_error,
    "tolerance": info.tolerance,
    "kernel_plan_name": info.kernel_plan_name,
    "workgroups_dispatched": info.workgroups_dispatched,
    "preconditioner_kind": precond,
    "preconditioner_plan_reason": info.preconditioner_plan_reason,
    "host_error": info.host_error,
  }
}

///|
async fn main {
  let caps = @root.probe_webgpu_capabilities()
  let caps_json : Json = {
    "target": caps.target,
    "navigator_gpu_present": caps.navigator_gpu_present,
    "adapter_available": caps.adapter_available,
    "device_available": caps.device_available,
    "adapter_vendor": caps.adapter_vendor,
    "adapter_architecture": caps.adapter_architecture,
    "adapter_device": caps.adapter_device,
    "adapter_description": caps.adapter_description,
    "shader_f16": caps.shader_f16,
    "timestamp_query": caps.timestamp_query,
    "max_compute_workgroup_storage_size": caps.max_compute_workgroup_storage_size,
    "max_compute_invocations_per_workgroup": caps.max_compute_invocations_per_workgroup,
    "max_compute_workgroups_per_dimension": caps.max_compute_workgroups_per_dimension,
    "max_storage_buffer_binding_size": caps.max_storage_buffer_binding_size.to_double(),
    "max_buffer_size": caps.max_buffer_size.to_double(),
    "available": caps.available,
    "reason": caps.reason,
  }
  let n = 128
  let matrix = a4_runner_tridiag(n)
  let x = a4_runner_vec(n, 1)
  let y = a4_runner_vec(n, 3)
  let config = @root.WebGpuOffloadConfig::default()
    .with_thresholds(16, 16)
    .with_workgroup_size(32)
    .with_tolerance(1.0e-4)
  let backend = @root.WebGpuBackend::with_config(config)
  let spmv = match backend.spmv(matrix, x) {
    Ok(value) => value
    Err(_) => fail("runner spmv failed")
  }
  let dot = match backend.dot(x, y) {
    Ok(value) => value
    Err(_) => fail("runner dot failed")
  }
  let norm2 = match backend.norm2(x) {
    Ok(value) => value
    Err(_) => fail("runner norm2 failed")
  }
  let axpy = match backend.axpy(0.5, x, y) {
    Ok(value) => value
    Err(_) => fail("runner axpy failed")
  }
  let auto = @root.AutoPreconditionerConfig::default().with_polynomial_degree(2)
  let jacobi = match
    backend.preconditioner_apply(
      matrix,
      @root.PreconditionerKind::Jacobi,
      x,
      auto,
    ) {
    Ok(value) => value
    Err(_) => fail("runner jacobi failed")
  }
  let poly = match
    backend.preconditioner_apply(
      matrix,
      @root.PreconditionerKind::Polynomial,
      x,
      auto,
    ) {
    Ok(value) => value
    Err(_) => fail("runner polynomial failed")
  }
  let ilu_fallback = match
    backend.preconditioner_apply(
      matrix,
      @root.PreconditionerKind::ILU0,
      x,
      auto,
    ) {
    Ok(value) => value
    Err(_) => fail("runner ilu fallback failed")
  }
  let small_config = @root.WebGpuOffloadConfig::default().with_thresholds(
    100000, 100000,
  )
  let small_backend = @root.WebGpuBackend::with_config(small_config)
  let small_matrix = a4_runner_tridiag(8)
  let small_x = a4_runner_vec(8, 1)
  let small_fallback = match small_backend.spmv(small_matrix, small_x) {
    Ok(value) => value
    Err(_) => fail("runner small fallback failed")
  }
  // Deliberately strict tolerance verifies read-back mismatch fallback on GPU.
  let strict_backend = @root.WebGpuBackend::with_config(
    config.with_tolerance(1.0e-300),
  )
  let mismatch = match strict_backend.norm2(x) {
    Ok(value) => value
    Err(_) => fail("runner strict mismatch fallback failed")
  }
  // Zero-copy JS TypedArray/SharedArrayBuffer pipeline demonstration.
  let worker_caps = @root.probe_wasm_worker_capabilities()
  // SharedArrayBuffer requires a cross-origin isolated page; when the host
  // lacks it, the pipeline still uses zero-copy typed-array backing.
  let shared_zc = match worker_caps.shared_array_buffer {
    true =>
      match @root.zero_copy_js_alloc_f64_bytes(4, shared=true) {
        Ok(_) => true
        Err(_) => false
      }
    false => false
  }
  let zc_engine = @root.ZeroCopyPipelineEngine::new()
  let row_ptr_bytes = @root.zero_copy_js_alloc_i32_bytes(n + 1).unwrap()
  let col_bytes = @root.zero_copy_js_alloc_i32_bytes(matrix.values.length()).unwrap()
  let val_bytes = @root.zero_copy_js_alloc_f64_bytes(
    matrix.values.length(),
    shared=shared_zc,
  ).unwrap()
  for i = 0; i <= n; i = i + 1 {
    let _ = @root.zero_copy_js_store_i32_element(
      row_ptr_bytes,
      i,
      matrix.row_ptr[i],
    ).unwrap()
  }
  for i = 0; i < matrix.values.length(); i = i + 1 {
    let _ = @root.zero_copy_js_store_i32_element(
      col_bytes,
      i,
      matrix.col_indices[i],
    ).unwrap()
    let _ = @root.zero_copy_js_store_f64_element(val_bytes, i, matrix.values[i]).unwrap()
  }
  let csr_zc = zc_engine
    .import_csr_bytes(
      row_ptr_bytes,
      col_bytes,
      val_bytes,
      n,
      n,
      matrix.values.length(),
    )
    .unwrap()
  let x_bytes = @root.zero_copy_js_alloc_f64_bytes(n, shared=shared_zc).unwrap()
  for i = 0; i < n; i = i + 1 {
    let _ = @root.zero_copy_js_store_f64_element(x_bytes, i, x[i]).unwrap()
  }
  let x_zc = zc_engine.import_vector_bytes(x_bytes).unwrap()
  let out_bytes = @root.zero_copy_js_alloc_f64_bytes(n, shared=shared_zc).unwrap()
  let out_vec = @root.zero_copy_wrap_vector_bytes(out_bytes).unwrap()
  let zc_spmv = zc_engine
    .spmv(
      csr_zc.view,
      x_zc.vector,
      out_vec,
      csr_report=Some(csr_zc.report),
      x_report=Some(x_zc.report),
    )
    .unwrap()
  let zc_out = Array::make(n, 0.0)
  for i = 0; i < n; i = i + 1 {
    zc_out[i] = @root.zero_copy_vector_load(out_vec, i).unwrap()
  }
  let zc_portable = @root.spmv(matrix, x).unwrap()
  let zc_check = @root.webgpu_compare_vectors(zc_out, zc_portable, 1.0e-12).unwrap()
  let mis_bytes = @root.zero_copy_js_alloc_f64_bytes(
    n,
    shared=false,
    byte_offset=1,
  ).unwrap()
  for i = 0; i < n; i = i + 1 {
    let _ = @root.zero_copy_js_store_f64_element(mis_bytes, i, x[i]).unwrap()
  }
  let mis_import = zc_engine.import_vector_bytes(mis_bytes).unwrap()
  let stats = backend.stats()
  let report : Json = {
    "capabilities": caps_json,
    "spmv": a4_runner_info_json(spmv.info),
    "spmv_sample": a4_runner_sample(spmv.value),
    "dot": a4_runner_info_json(dot.info),
    "dot_value": dot.value,
    "norm2": a4_runner_info_json(norm2.info),
    "norm2_value": norm2.value,
    "axpy": a4_runner_info_json(axpy.info),
    "axpy_sample": a4_runner_sample(axpy.value),
    "jacobi_apply": a4_runner_info_json(jacobi.info),
    "jacobi_sample": a4_runner_sample(jacobi.value),
    "polynomial_apply": a4_runner_info_json(poly.info),
    "polynomial_sample": a4_runner_sample(poly.value),
    "ilu0_apply_fallback": a4_runner_info_json(ilu_fallback.info),
    "small_matrix_fallback": a4_runner_info_json(small_fallback.info),
    "mismatch_fallback": a4_runner_info_json(mismatch.info),
    "zero_copy_js": {
      "shared_array_buffer_used": shared_zc,
      "csr_source_kind": csr_zc.report.source_kind.name(),
      "csr_copy_count": csr_zc.report.copy_count,
      "csr_zero_copy": csr_zc.report.zero_copy_achieved,
      "vector_source_kind": x_zc.report.source_kind.name(),
      "vector_copy_count": x_zc.report.copy_count,
      "vector_zero_copy": x_zc.report.zero_copy_achieved,
      "spmv_total_copy_count": zc_spmv.total_copy_count,
      "spmv_zero_copy": zc_spmv.zero_copy_achieved,
      "spmv_peak_bytes": zc_spmv.peak_bytes,
      "spmv_consistent": zc_check.consistent,
      "spmv_max_relative_error": zc_check.max_relative_error,
      "misaligned_copy_count": mis_import.report.copy_count,
      "misaligned_zero_copy": mis_import.report.zero_copy_achieved,
      "misaligned_aligned_allocations_delta": mis_import.report.aligned_allocations_delta,
      "misaligned_note": mis_import.report.note,
    },
    "wasm_worker_prerequisites": {
      "target": worker_caps.target,
      "wasm_target": worker_caps.wasm_target,
      "v128_simd": worker_caps.v128_simd,
      "shared_array_buffer": worker_caps.shared_array_buffer,
      "worker": worker_caps.worker,
      "atomics": worker_caps.atomics,
      "hardware_threads": worker_caps.hardware_threads,
      "available": worker_caps.available,
      "reason": worker_caps.reason,
    },
    "stats": {
      "calls": stats.calls.to_double(),
      "device_calls": stats.device_calls.to_double(),
      "fallback_calls": stats.fallback_calls.to_double(),
      "threshold_fallbacks": stats.threshold_fallbacks.to_double(),
      "capability_fallbacks": stats.capability_fallbacks.to_double(),
      "execution_error_fallbacks": stats.execution_error_fallbacks.to_double(),
      "mismatch_count": stats.mismatch_count.to_double(),
      "readback_checks": stats.readback_checks.to_double(),
      "max_relative_error_seen": stats.max_relative_error_seen,
    },
  }
  let text = report.stringify()
  println(text)
  a4_publish_result(text)
}
