///|
#cfg(target="native")
const A0_TARGET : String = "native"

///|
#cfg(target="wasm")
const A0_TARGET : String = "wasm"

///|
#cfg(not(any(target="native", target="wasm")))
const A0_TARGET : String = "other"

///|
fn a0_micro_launch_json(metrics : A0Metrics) -> @json.Json {
  let csr = @core.SparseMatrix::{
    values: [2.0, 1.0, 1.0, 3.0],
    col_indices: [0, 1, 0, 1],
    row_ptr: [0, 2, 4],
    cols: 2,
  }
  let x = [1.0, 2.0]
  let sink = [0.0]
  let csr_f = fn() {
    let value = a0_spmv_csr(csr, x)
    if value.length() > 0 {
      sink[0] = sink[0] + value[0]
    }
  }
  let (csr_t, _) = a0_bench(metrics, csr_f, 50000.0, 5)
  let simd_f = fn() {
    let value = @core.spmv_simd(csr, x)
    if value.length() > 0 {
      sink[0] = sink[0] + value[0]
    }
  }
  let (simd_t, _) = a0_bench(metrics, simd_f, 50000.0, 5)
  let sell = @core.csr_to_sell(csr, 2)
  let sell_scalar_f = fn() {
    let value = @core.spmv_sell_scalar(sell, x)
    if value.length() > 0 {
      sink[0] = sink[0] + value[0]
    }
  }
  let (sell_scalar_t, _) = a0_bench(metrics, sell_scalar_f, 50000.0, 5)
  let sell_simd_f = fn() {
    let value = @core.spmv_sell_simd(sell, x)
    if value.length() > 0 {
      sink[0] = sink[0] + value[0]
    }
  }
  let (sell_simd_t, _) = a0_bench(metrics, sell_simd_f, 50000.0, 5)
  let bsr = @core.csr_to_bsr(csr, 2)
  let bsr_f = fn() {
    let value = a0_spmv_bsr_reference(bsr, x)
    if value.length() > 0 {
      sink[0] = sink[0] + value[0]
    }
  }
  let (bsr_t, _) = a0_bench(metrics, bsr_f, 50000.0, 5)
  let lil = @core.csr_to_lil(csr)
  let lil_f = fn() {
    let value = a0_spmv_lil(lil, x)
    if value.length() > 0 {
      sink[0] = sink[0] + value[0]
    }
  }
  let (lil_t, _) = a0_bench(metrics, lil_f, 50000.0, 5)
  let dia = @core.csr_to_dia(csr)
  let dia_f = fn() {
    let value = a0_spmv_dia(dia, x)
    if value.length() > 0 {
      sink[0] = sink[0] + value[0]
    }
  }
  let (dia_t, _) = a0_bench(metrics, dia_f, 50000.0, 5)
  let _ = sink[0]
  @json.Json::object({
    "status": @json.Json::string("ok"),
    "matrix_shape": @json.Json::string("2x2"),
    "purpose": @json.Json::string(
      "Launch/allocation overhead measured on a tiny 2x2 synthetic matrix; high-resolution monotonic clock in microseconds. SELL alignment/padding is reported per real matrix via padded_nnz and padding_ratio.",
    ),
    "launch_overhead_us": @json.Json::object({
      "csr_scalar": real_bench_double_json(csr_t.median_ms * 1000.0),
      "csr_simd": real_bench_double_json(simd_t.median_ms * 1000.0),
      "sell2_scalar": real_bench_double_json(sell_scalar_t.median_ms * 1000.0),
      "sell2_simd": real_bench_double_json(sell_simd_t.median_ms * 1000.0),
      "bsr2_reference": real_bench_double_json(bsr_t.median_ms * 1000.0),
      "lil": real_bench_double_json(lil_t.median_ms * 1000.0),
      "dia": real_bench_double_json(dia_t.median_ms * 1000.0),
    }),
  })
}

///|
fn a0_matrix_json(
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
) -> Result[@json.Json, String] {
  let (load_res, load_ms, load_mem) = a0_measure_call(metrics, () => {
    @core.read_mtx(spec.local_file)
  })
  let csr = match load_res {
    Err(message) => return Err("read_mtx failed: \{message}")
    Ok(value) => value
  }
  let rows = csr.row_ptr.length() - 1
  if rows != spec.rows {
    return Err("row count \{rows} does not match manifest \{spec.rows}")
  }
  let observed_columns = real_bench_observed_columns(csr)
  if observed_columns > spec.cols {
    return Err("column span \{observed_columns} exceeds manifest \{spec.cols}")
  }
  let input_columns = if spec.rows == spec.cols {
    spec.cols
  } else if observed_columns > 0 {
    observed_columns
  } else {
    spec.cols
  }
  let x = real_bench_vector(input_columns)
  let csr_result = a0_spmv_csr(csr, x)
  if csr_result.length() != rows {
    return Err("CSR SpMV returned unexpected length")
  }
  let spmv = a0_profile_spmv_formats(csr, x, csr_result, metrics)
  let vector_kernels = a0_vector_kernels_json(rows, metrics)
  let kernels = a0_measure_kernel_times(csr, x, metrics)
  let spgemm = a0_spgemm_json(csr, metrics)
  let it_pcg = a0_run_pcg(csr, spec, metrics, kernels)
  let it_gmres = a0_run_gmres(csr, spec, metrics, kernels)
  let it_fgmres = a0_run_fgmres(csr, spec, metrics, kernels)
  let it_bicgstab = a0_run_bicgstab(csr, spec, metrics, kernels)
  let it_precond = a0_preconditioners_json(csr, spec, metrics)
  let it_pcgcmp = a0_pcg_preconditioner_comparison(csr, spec, metrics)
  let iterative = @json.Json::object({
    "pcg": it_pcg,
    "gmres": it_gmres,
    "fgmres": it_fgmres,
    "bicgstab": it_bicgstab,
    "preconditioners": it_precond,
    "pcg_preconditioner_comparison": it_pcgcmp,
  })
  let direct = a0_direct_json(csr, spec, metrics)
  let eigen = a0_eigen_json(csr, spec, metrics)
  let ordering = a0_ordering_json(csr, spec, metrics)
  Ok(
    @json.Json::object({
      "id": @json.Json::string(spec.id),
      "category": @json.Json::string(spec.category),
      "rows": real_bench_int_json(spec.rows),
      "cols": real_bench_int_json(spec.cols),
      "observed_nnz": real_bench_int_json(csr.values.length()),
      "expanded_nnz": real_bench_int_json(spec.expanded_nnz),
      "symmetric": @json.Json::boolean(spec.symmetric),
      "positive_definite": @json.Json::boolean(spec.positive_definite),
      "load": @json.Json::object({
        "time_ms": real_bench_double_json(load_ms),
        "memory": a0_mem_json(load_mem),
        "csr_storage_bytes": real_bench_int64_json(a0_csr_storage_bytes(csr)),
      }),
      "process_memory": a0_process_memory_json(metrics),
      "spmv": spmv,
      "end_to_end": a0_e2e_json(csr, spec, metrics, load_ms),
      "vector_kernels": vector_kernels,
      "kernel_times_used_for_solver_breakdown": @json.Json::object({
        "n": real_bench_int_json(kernels.n),
        "spmv_ms": real_bench_double_json(kernels.spmv_ms),
        "dot_ms": real_bench_double_json(kernels.dot_ms),
        "axpy_ms": real_bench_double_json(kernels.axpy_ms),
        "copy_ms": real_bench_double_json(kernels.copy_ms),
        "norm_ms": real_bench_double_json(kernels.norm_ms),
      }),
      "spgemm": spgemm,
      "iterative": iterative,
      "direct": direct,
      "eigen": eigen,
      "ordering": ordering,
    }),
  )
}

///|
fn a0_options(
  args : Array[String],
) -> Result[(String, String?, Array[String]), String] {
  let mut manifest = "test_data/arch_a0_manifest.json"
  let mut output : String? = None
  let mut only : Array[String] = []
  for arg in args {
    if arg.has_prefix("--manifest=") {
      manifest = match arg.strip_prefix("--manifest=") {
        Some(value) => value.to_owned()
        None => return Err("invalid --manifest argument")
      }
    } else if arg.has_prefix("--output=") {
      output = Some(
        match arg.strip_prefix("--output=") {
          Some(value) => value.to_owned()
          None => return Err("invalid --output argument")
        },
      )
    } else if arg.has_prefix("--only=") {
      let value = match arg.strip_prefix("--only=") {
        Some(text) => text
        None => return Err("invalid --only argument")
      }
      only = []
      for token in value.split(",") {
        let item = token.trim().to_owned()
        if item.length() > 0 {
          only.push(item)
        }
      }
    } else if arg.has_prefix("--") {
      return Err("unknown argument: \{arg}")
    }
  }
  Ok((manifest, output, only))
}

///|
pub fn a0_run_manifest(
  manifest_path : String,
  only : Array[String],
  metrics : A0Metrics,
) -> Result[String, String] {
  let specs = match real_bench_load_manifest(manifest_path) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let matrices : Array[@json.Json] = []
  let missing : Array[String] = []
  for spec in specs {
    if only.length() > 0 && !only.contains(spec.id) {
      continue
    }
    if !real_bench_file_exists(spec.local_file) {
      missing.push(spec.local_file)
      continue
    }
    match a0_matrix_json(spec, metrics) {
      Err(message) => return Err("\{spec.id}: \{message}")
      Ok(value) => matrices.push(value)
    }
  }
  if missing.length() > 0 {
    return Err(
      "missing real matrices: \{missing.join(", ")}; run python tools/arch_a0_bench.py --fetch first",
    )
  }
  if matrices.length() == 0 {
    return Err("no matrices selected")
  }
  let micro = a0_micro_launch_json(metrics)
  let payload = @json.Json::object({
    "schema_version": real_bench_int_json(1),
    "generated_at_epoch_ms": @json.Json::string(@env.now().to_string()),
    "engine": @json.Json::string("MoonBit"),
    "target": @json.Json::string(A0_TARGET),
    "vector_formula": @json.Json::string("x[i] = (i % 5) - 2"),
    "metrics_backend": @json.Json::object({
      "allocator_available": @json.Json::boolean(metrics.available),
      "allocator_counter": @json.Json::string(
        if metrics.available {
          "native-stub malloc/free hook counts MoonBit heap allocations, requested bytes, live bytes and per-case peak live delta"
        } else {
          "unavailable on this target (Noop metrics); allocation fields are null"
        },
      ),
      "process_memory": @json.Json::string(
        if metrics.available {
          "Windows GetProcessMemoryInfo (PeakWorkingSetSize, WorkingSetSize, PeakPagefileUsage); process-wide peak is per runner process (one matrix per process in tools/arch_a0_bench.py)"
        } else {
          "unavailable on this target"
        },
      ),
    }),
    "microbenchmarks": micro,
    "matrices": @json.Json::array(matrices),
  })
  Ok(payload.stringify(indent=2))
}

///|
pub fn a0_run_main(args : Array[String], metrics : A0Metrics) -> Unit {
  let (manifest, output, only) = match a0_options(args) {
    Ok(options) => options
    Err(message) => {
      println("error: \{message}")
      @env.exit(2)
    }
  }
  let json = match a0_run_manifest(manifest, only, metrics) {
    Ok(value) => value
    Err(message) => {
      println("error: \{message}")
      @env.exit(2)
    }
  }
  match output {
    Some(path) =>
      match real_bench_write_text(path, json) {
        Ok(_) => println("wrote \{path}")
        Err(message) => {
          println("error: failed to write \{path}: \{message}")
          @env.exit(2)
        }
      }
    None => println(json)
  }
}

///|
fn a0_e2e_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
  load_ms : Double,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  if rows != csr.cols {
    return @json.Json::object({
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string(
        "end-to-end solver pipeline scoped to square linear systems; rectangular matrix has no square solve facade path",
      ),
      "import_ms": real_bench_double_json(load_ms),
    })
  }
  let b = real_bench_vector(rows)
  let config = @solvers.SolverConfig::new(1.0e-8, 200, false)
  let (solve_res, solve_ms, solve_mem) = a0_measure_call(metrics, () => {
    @solvers.solve(csr, b, config)
  })
  let solve_json = match solve_res {
    Err(error) =>
      @json.Json::object({
        "status": @json.Json::string("failed"),
        "error": @json.Json::string(real_bench_sparse_error_label(error)),
        "time_ms": real_bench_double_json(solve_ms),
        "memory": a0_mem_json(solve_mem),
      })
    Ok(report) =>
      @json.Json::object({
        "status": @json.Json::string("ok"),
        "method_used": @json.Json::string(report.method_used),
        "iterations": real_bench_int_json(report.iterations),
        "residual": real_bench_double_json(report.residual),
        "time_ms": real_bench_double_json(solve_ms),
        "memory": a0_mem_json(solve_mem),
      })
  }
  let export_path = "test_data/real/a0_e2e_export_\{spec.id}.mtx"
  let (export_res, export_ms, export_mem) = a0_measure_call(metrics, () => {
    @core.write_mtx(csr, export_path)
  })
  let export_json = match export_res {
    Err(message) =>
      @json.Json::object({
        "status": @json.Json::string("failed"),
        "error": @json.Json::string(message),
        "time_ms": real_bench_double_json(export_ms),
        "memory": a0_mem_json(export_mem),
      })
    Ok(_) =>
      @json.Json::object({
        "status": @json.Json::string("ok"),
        "path": @json.Json::string(export_path),
        "time_ms": real_bench_double_json(export_ms),
        "memory": a0_mem_json(export_mem),
      })
  }
  let total_ms = load_ms + solve_ms + export_ms
  @json.Json::object({
    "status": @json.Json::string("ok"),
    "tol": real_bench_double_json(1.0e-8),
    "max_iter": real_bench_int_json(200),
    "import": @json.Json::object({
      "time_ms": real_bench_double_json(load_ms),
      "note": @json.Json::string("reuses measured read_mtx stage from this run"),
    }),
    "solve": solve_json,
    "export": export_json,
    "stage_sum_latency_ms": real_bench_double_json(total_ms),
    "latency_note": @json.Json::string(
      "End-to-end import->solve->export latency reported as sum of three independently measured real stages (load time, solver facade time, write_mtx time) in this run; no synthetic sleep or estimate is added.",
    ),
  })
}

///|
fn a0_process_memory_json(metrics : A0Metrics) -> @json.Json {
  if !metrics.available {
    return @json.Json::object({
      "available": @json.Json::boolean(false),
      "process_peak_working_set_bytes": @json.Json::null(),
      "process_working_set_bytes": @json.Json::null(),
      "process_peak_pagefile_bytes": @json.Json::null(),
    })
  }
  @json.Json::object({
    "available": @json.Json::boolean(true),
    "process_peak_working_set_bytes": a0_json_int64_or_null(
      (metrics.process_peak_working_set)(),
      true,
    ),
    "process_working_set_bytes": a0_json_int64_or_null(
      (metrics.process_working_set)(),
      true,
    ),
    "process_peak_pagefile_bytes": a0_json_int64_or_null(
      (metrics.process_peak_pagefile)(),
      true,
    ),
  })
}
