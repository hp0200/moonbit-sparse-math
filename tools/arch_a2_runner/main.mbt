///|
fn a2_median(sorted : Array[Double]) -> Double {
  let n = sorted.length()
  if n == 0 {
    return 0.0
  }
  if n % 2 == 1 {
    sorted[n / 2]
  } else {
    (sorted[n / 2 - 1] + sorted[n / 2]) / 2.0
  }
}

///|
fn a2_bench_ms(
  run : () -> Unit,
  warmup : Int32,
  iters : Int32,
) -> (Double, Double, Double) {
  for round = 0; round < warmup; round = round + 1 {
    run()
  }
  let samples : Array[Double] = []
  for round = 0; round < iters; round = round + 1 {
    let started = @bench.monotonic_clock_start()
    run()
    let elapsed_us = @bench.monotonic_clock_end(started)
    samples.push(elapsed_us / 1000.0)
  }
  samples.sort_by((a, b) => a.compare(b))
  (a2_median(samples), samples[0], samples[samples.length() - 1])
}

///|
fn a2_vector_max_rel_l2(
  actual : Array[Double],
  expected : Array[Double],
) -> Double {
  if actual.length() != expected.length() {
    return 1.0e9
  }
  let mut diff_sq = 0.0
  let mut ref_sq = 0.0
  for i = 0; i < actual.length(); i = i + 1 {
    let diff = actual[i] - expected[i]
    diff_sq = diff_sq + diff * diff
    ref_sq = ref_sq + expected[i] * expected[i]
  }
  let denom = if ref_sq > 0.0 { ref_sq.sqrt() } else { 1.0 }
  diff_sq.sqrt() / denom
}

///|
fn a2_parse_int_arg(text : String, default_value : Int32) -> Int32 {
  match text.split_once("=") {
    Some((_, value)) => {
      let parsed : Int32 = @string.from_str(value) catch { _ => default_value }
      parsed
    }
    None => default_value
  }
}

///|
fn a2_print_kernel(
  name : String,
  median_ms : Double,
  min_ms : Double,
  max_ms : Double,
  rel_l2 : Double,
  report : @a2rt.HeroKernelReport,
) -> Unit {
  println(
    "KERNEL name=\{name} median_ms=\{median_ms} min_ms=\{min_ms} max_ms=\{max_ms} rel_l2=\{rel_l2} kernel=\{report.kernel} format=\{report.format} simd=\{report.use_simd} parallel=\{report.use_parallel} threads=\{report.effective_threads} chunks=\{report.chunk_count} aligned=\{report.aligned} fallback=\{report.fallback_reason} decision=\{report.simd_decision}",
  )
}

///|
fn main {
  let args = @env.args()[1:]
  let matrix_paths : Array[String] = []
  let mut threads = 8
  let mut iters = 5
  let mut do_spgemm = false
  let mut spgemm_iters = 1
  for arg in args {
    if arg == "--spgemm" {
      do_spgemm = true
    } else if arg.has_prefix("--threads=") {
      threads = a2_parse_int_arg(arg, 8)
    } else if arg.has_prefix("--iters=") {
      iters = a2_parse_int_arg(arg, 5)
    } else if arg.has_prefix("--spgemm-iters=") {
      spgemm_iters = a2_parse_int_arg(arg, 1)
    } else if arg.has_prefix("--") {
      println("ignoring unknown option \{arg}")
    } else {
      matrix_paths.push(arg)
    }
  }
  if matrix_paths.length() == 0 {
    println(
      "usage: arch_a2_runner [--threads=8] [--iters=5] [--spgemm] [--spgemm-iters=1] <matrix.mtx>...",
    )
    return
  }
  let configured = @a2rt.parallel_set_max_threads(threads)
  let caps = @a2rt.probe_hero_capabilities()
  println(
    "ENV target=\{caps.target} simd_v128=\{caps.simd_v128} native_pool=\{caps.native_thread_pool} configured_threads=\{configured} probe_ok=\{caps.native_pool_probe_ok} alignment_64=\{caps.alignment_64} wasm_worker_available=\{caps.wasm_worker_available} wasm_fallback=\{caps.wasm_fallback_reason} detail=\{caps.detail}",
  )
  for path in matrix_paths {
    let csr = match @core.read_mtx(path) {
      Ok(value) => value
      Err(message) => {
        println("ERROR matrix=\{path} message=\{message}")
        continue
      }
    }
    let rows = csr.row_ptr.length() - 1
    let cols = csr.cols
    let nnz = csr.values.length()
    println("MATRIX path=\{path} rows=\{rows} cols=\{cols} nnz=\{nnz}")
    let x = Array::makei(cols, i => (i % 5 - 2).to_double())
    let reference = match @core.spmv(csr, x) {
      Ok(value) => value
      Err(_) => {
        println("ERROR spmv reference failed matrix=\{path}")
        continue
      }
    }
    let sink = [0.0]
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        let value = @core.spmv(csr, x).unwrap()
        if value.length() > 0 {
          sink[0] = sink[0] + value[0]
        }
      },
      1,
      iters,
    )
    println(
      "KERNEL name=a0_csr_scalar median_ms=\{m} min_ms=\{mn} max_ms=\{mx} rel_l2=0.0",
    )
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        let value = @core.spmv_simd(csr, x)
        if value.length() > 0 {
          sink[0] = sink[0] + value[0]
        }
      },
      1,
      iters,
    )
    println(
      "KERNEL name=a0_csr_simd median_ms=\{m} min_ms=\{mn} max_ms=\{mx} rel_l2=0.0",
    )
    let legacy_sell2 = @core.csr_to_sell(csr, 2)
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        let value = @core.spmv_sell_scalar(legacy_sell2, x)
        if value.length() > 0 {
          sink[0] = sink[0] + value[0]
        }
      },
      1,
      iters,
    )
    println(
      "KERNEL name=a0_sell2_scalar median_ms=\{m} min_ms=\{mn} max_ms=\{mx} rel_l2=0.0",
    )
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        let value = @core.spmv_sell_simd(legacy_sell2, x)
        if value.length() > 0 {
          sink[0] = sink[0] + value[0]
        }
      },
      1,
      iters,
    )
    println(
      "KERNEL name=a0_sell2_simd median_ms=\{m} min_ms=\{mn} max_ms=\{mx} rel_l2=0.0",
    )
    let sell2 = @a2rt.HeroSellMatrix::from_csr(csr, 2).unwrap()
    let sell4 = @a2rt.HeroSellMatrix::from_csr(csr, 4).unwrap()
    let bsr2 = @a2rt.HeroBsrMatrix::from_csr(csr, 2).unwrap()
    let bsr4 = @a2rt.HeroBsrMatrix::from_csr(csr, 4).unwrap()
    let config = @a2rt.HeroKernelConfig::default().with_threads(threads)
    let engine = @a2rt.HeroKernelEngine::with_config(config)
    let scalar_engine = @a2rt.HeroKernelEngine::with_config(
      @a2rt.HeroKernelConfig::default()
      .with_threads(threads)
      .with_allow_simd(false),
    )
    let warm_csr = engine.spmv_with_format(csr, x, @a2rt.CsrChunk).unwrap()
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        let value = engine.spmv_with_format(csr, x, @a2rt.CsrChunk).unwrap()
        if value.value.length() > 0 {
          sink[0] = sink[0] + value.value[0]
        }
      },
      1,
      iters,
    )
    a2_print_kernel(
      "a2_csr_chunk",
      m,
      mn,
      mx,
      a2_vector_max_rel_l2(warm_csr.value, reference),
      warm_csr.report,
    )
    let warm_sell2 = engine.spmv_sell(sell2, x).unwrap()
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        let value = engine.spmv_sell(sell2, x).unwrap()
        if value.value.length() > 0 {
          sink[0] = sink[0] + value.value[0]
        }
      },
      1,
      iters,
    )
    a2_print_kernel(
      "a2_sell2",
      m,
      mn,
      mx,
      a2_vector_max_rel_l2(warm_sell2.value, reference),
      warm_sell2.report,
    )
    let warm_sell2_scalar = scalar_engine.spmv_sell(sell2, x).unwrap()
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        let value = scalar_engine.spmv_sell(sell2, x).unwrap()
        if value.value.length() > 0 {
          sink[0] = sink[0] + value.value[0]
        }
      },
      1,
      iters,
    )
    a2_print_kernel(
      "a2_sell2_forced_scalar",
      m,
      mn,
      mx,
      a2_vector_max_rel_l2(warm_sell2_scalar.value, reference),
      warm_sell2_scalar.report,
    )
    let warm_sell4 = engine.spmv_sell(sell4, x).unwrap()
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        let value = engine.spmv_sell(sell4, x).unwrap()
        if value.value.length() > 0 {
          sink[0] = sink[0] + value.value[0]
        }
      },
      1,
      iters,
    )
    a2_print_kernel(
      "a2_sell4",
      m,
      mn,
      mx,
      a2_vector_max_rel_l2(warm_sell4.value, reference),
      warm_sell4.report,
    )
    let warm_bsr2 = engine.spmv_bsr(bsr2, x).unwrap()
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        let value = engine.spmv_bsr(bsr2, x).unwrap()
        if value.value.length() > 0 {
          sink[0] = sink[0] + value.value[0]
        }
      },
      1,
      iters,
    )
    a2_print_kernel(
      "a2_bsr2",
      m,
      mn,
      mx,
      a2_vector_max_rel_l2(warm_bsr2.value, reference),
      warm_bsr2.report,
    )
    let warm_bsr4 = engine.spmv_bsr(bsr4, x).unwrap()
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        let value = engine.spmv_bsr(bsr4, x).unwrap()
        if value.value.length() > 0 {
          sink[0] = sink[0] + value.value[0]
        }
      },
      1,
      iters,
    )
    a2_print_kernel(
      "a2_bsr4",
      m,
      mn,
      mx,
      a2_vector_max_rel_l2(warm_bsr4.value, reference),
      warm_bsr4.report,
    )
    let warm_auto = engine.spmv_auto(csr, x).unwrap()
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        let value = engine.spmv_auto(csr, x).unwrap()
        if value.value.length() > 0 {
          sink[0] = sink[0] + value.value[0]
        }
      },
      1,
      iters,
    )
    a2_print_kernel(
      "a2_auto",
      m,
      mn,
      mx,
      a2_vector_max_rel_l2(warm_auto.value, reference),
      warm_auto.report,
    )
    let vy = Array::makei(cols, i => (i * 3 % 7 - 3).to_double())
    let vector_sink = [0.0]
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        vector_sink[0] = vector_sink[0] +
          @core.kernel_dot_range_scalar(x, vy, 0, cols)
      },
      1,
      iters,
    )
    println("VECTOR name=dot_scalar median_ms=\{m} min_ms=\{mn} max_ms=\{mx}")
    let (m, mn, mx) = a2_bench_ms(
      fn() { vector_sink[0] = vector_sink[0] + @core.kernel_dot(x, vy) },
      1,
      iters,
    )
    println("VECTOR name=dot_simd median_ms=\{m} min_ms=\{mn} max_ms=\{mx}")
    let warm_dot = engine.dot(x, vy).unwrap()
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        vector_sink[0] = vector_sink[0] + engine.dot(x, vy).unwrap().value
      },
      1,
      iters,
    )
    println(
      "VECTOR name=dot_hero median_ms=\{m} min_ms=\{mn} max_ms=\{mx} simd=\{warm_dot.report.use_simd} parallel=\{warm_dot.report.use_parallel} threads=\{warm_dot.report.effective_threads} chunks=\{warm_dot.report.chunk_count}",
    )
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        let value = @core.kernel_axpy(0.5, x, vy)
        if value.length() > 0 {
          vector_sink[0] = vector_sink[0] + value[0]
        }
      },
      1,
      iters,
    )
    println("VECTOR name=axpy_simd median_ms=\{m} min_ms=\{mn} max_ms=\{mx}")
    let warm_axpy = engine.axpy(0.5, x, vy).unwrap()
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        let value = engine.axpy(0.5, x, vy).unwrap()
        if value.value.length() > 0 {
          vector_sink[0] = vector_sink[0] + value.value[0]
        }
      },
      1,
      iters,
    )
    println(
      "VECTOR name=axpy_hero median_ms=\{m} min_ms=\{mn} max_ms=\{mx} simd=\{warm_axpy.report.use_simd} parallel=\{warm_axpy.report.use_parallel} threads=\{warm_axpy.report.effective_threads}",
    )
    let (m, mn, mx) = a2_bench_ms(
      fn() {
        vector_sink[0] = vector_sink[0] +
          @core.kernel_norm2_sq_range_scalar(x, 0, cols)
      },
      1,
      iters,
    )
    println(
      "VECTOR name=norm2_sq_scalar median_ms=\{m} min_ms=\{mn} max_ms=\{mx}",
    )
    let warm_norm = engine.norm2(x).unwrap()
    let (m, mn, mx) = a2_bench_ms(
      fn() { vector_sink[0] = vector_sink[0] + engine.norm2(x).unwrap().value },
      1,
      iters,
    )
    println(
      "VECTOR name=norm2_hero median_ms=\{m} min_ms=\{mn} max_ms=\{mx} simd=\{warm_norm.report.use_simd} parallel=\{warm_norm.report.use_parallel} threads=\{warm_norm.report.effective_threads}",
    )
    let _ = vector_sink
    if do_spgemm {
      let (legacy_ms, _, _) = a2_bench_ms(
        fn() {
          let value = @ops.matmul(csr, csr).unwrap()
          sink[0] = sink[0] + value.values.length().to_double()
        },
        0,
        spgemm_iters,
      )
      println("SPGEMM name=legacy_matmul median_ms=\{legacy_ms}")
      let (sym_first_ms, _, _) = a2_bench_ms(
        fn() {
          let value = engine.spgemm_symbolic(csr, csr).unwrap()
          sink[0] = sink[0] + value.value.nnz.to_double()
        },
        0,
        1,
      )
      let (sym_second_ms, _, _) = a2_bench_ms(
        fn() {
          let value = engine.spgemm_symbolic(csr, csr).unwrap()
          sink[0] = sink[0] + value.value.nnz.to_double()
        },
        0,
        1,
      )
      let sym_nnz = engine.spgemm_symbolic(csr, csr).unwrap().value.nnz
      println(
        "SPGEMM name=hero_symbolic first_ms=\{sym_first_ms} cached_ms=\{sym_second_ms} nnz=\{sym_nnz}",
      )
      let (num_first_ms, _, _) = a2_bench_ms(
        fn() {
          let value = engine.spgemm_numeric(csr, csr).unwrap()
          sink[0] = sink[0] + value.value.values.length().to_double()
        },
        0,
        1,
      )
      let num_warm = engine.spgemm_numeric(csr, csr).unwrap()
      let (num_second_ms, _, _) = a2_bench_ms(
        fn() {
          let value = engine.spgemm_numeric(csr, csr).unwrap()
          sink[0] = sink[0] + value.value.values.length().to_double()
        },
        0,
        spgemm_iters,
      )
      let legacy_matrix = @ops.matmul(csr, csr).unwrap()
      let same_pattern = legacy_matrix.row_ptr == num_warm.value.row_ptr &&
        legacy_matrix.col_indices == num_warm.value.col_indices
      let rel = a2_vector_max_rel_l2(
        num_warm.value.values,
        legacy_matrix.values,
      )
      println(
        "SPGEMM name=hero_numeric first_ms=\{num_first_ms} warm_ms=\{num_second_ms} output_nnz=\{num_warm.value.values.length()} same_pattern=\{same_pattern} rel_l2=\{rel} kernel=\{num_warm.report.kernel} parallel=\{num_warm.report.use_parallel} threads=\{num_warm.report.effective_threads} chunks=\{num_warm.report.chunk_count} decision=\{num_warm.report.simd_decision}",
      )
    }
    let _ = sink
  }
}
