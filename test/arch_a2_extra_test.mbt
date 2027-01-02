///|
fn a2_lcg_next(state : Int64) -> Int64 {
  (state * 6364136223846793005L + 1442695040888963407L) & 0x7FFF_FFFF_FFFF_FFFFL
}

///|
fn a2_next_unit(state : Int64) -> (Int64, Double) {
  let next = a2_lcg_next(state)
  let unit = ((next >> 11) & 0xFFFFF).to_double() / 1048576.0
  (next, unit)
}

///|
fn a2_random_dense(
  rows : Int32,
  cols : Int32,
  seed : Int64,
) -> Array[Array[Double]] {
  let dense : Array[Array[Double]] = []
  let mut state = seed
  for row = 0; row < rows; row = row + 1 {
    let values : Array[Double] = []
    for col = 0; col < cols; col = col + 1 {
      let (next, unit) = a2_next_unit(state)
      state = next
      if unit < 0.28 || row == col {
        let (next2, sign_unit) = a2_next_unit(state)
        state = next2
        let magnitude = (unit * 5.0 + 0.25).round() / 2.0 + 0.5
        let value = if sign_unit < 0.5 { magnitude } else { -magnitude }
        values.push(value)
      } else {
        values.push(0.0)
      }
    }
    dense.push(values)
  }
  dense
}

///|
fn a2_random_vector(n : Int32, seed : Int64) -> (Int64, Array[Double]) {
  let values : Array[Double] = []
  let mut state = seed
  for i = 0; i < n; i = i + 1 {
    let (next, unit) = a2_next_unit(state)
    state = next
    values.push((unit - 0.5) * 4.0 + (i % 3).to_double() * 0.25)
  }
  (state, values)
}

///|
test "A2 hero spmv covers CSR SELL BSR LIL DIA and edge shapes" {
  let csr = a2_small_csr()
  let x : Array[Double] = [1.5, -2.0, 0.25, 3.0, -1.25, 0.5, 2.0, -0.75]
  let expected = @core.spmv(csr, x).unwrap()
  let engine = @a1rt.HeroKernelEngine::with_config(
    @a1rt.HeroKernelConfig::default(),
  )
  for sigma in [2, 4, 8] {
    let sell = @a1rt.HeroSellMatrix::from_csr(csr, sigma).unwrap()
    assert_eq(sell.rows(), 8)
    assert_eq(sell.cols(), 8)
    assert_eq(sell.sigma(), sigma)
    let result = engine.spmv_sell(sell, x).unwrap()
    a1_assert_close_vec(result.value, expected, 1.0e-10, "sell sigma=\{sigma}")
  }
  for block_size in [1, 2, 3, 4] {
    let bsr = @a1rt.HeroBsrMatrix::from_csr(csr, block_size).unwrap()
    assert_eq(bsr.block_size(), block_size)
    assert_eq(bsr.rows(), 8)
    let result = engine.spmv_bsr(bsr, x).unwrap()
    a1_assert_close_vec(
      result.value,
      expected,
      1.0e-10,
      "bsr block=\{block_size}",
    )
  }
  // LIL and DIA round-trips feed the same CSR hero path.
  let lil = @core.csr_to_lil(csr)
  let from_lil = @core.lil_to_csr(lil)
  a1_assert_close_vec(
    engine.spmv_csr(from_lil, x).unwrap().value,
    expected,
    1.0e-10,
    "hero spmv via LIL",
  )
  let dia = @core.csr_to_dia(csr)
  let from_dia = @core.dia_to_csr(dia)
  a1_assert_close_vec(
    engine.spmv_csr(from_dia, x).unwrap().value,
    expected,
    1.0e-10,
    "hero spmv via DIA",
  )
  // Rectangular matrix with row/col boundaries not divisible by block sizes.
  let rect = @core.from_dense_checked(
    [
      [1.0, 0.0, 2.0, 0.0, 0.0, 3.0, 0.0],
      [0.0, 4.0, 0.0, 0.0, 5.0, 0.0, 0.0],
      [6.0, 0.0, 0.0, 7.0, 0.0, 0.0, 8.0],
      [0.0, 0.0, 9.0, 0.0, 1.0, 0.0, 0.0],
      [0.0, 2.0, 0.0, 0.0, 0.0, 3.0, 4.0],
    ],
    0.0,
  ).unwrap()
  let rect_x : Array[Double] = [1.0, -1.0, 2.0, 0.5, -2.0, 3.0, 0.25]
  let rect_expected = @core.spmv(rect, rect_x).unwrap()
  let rect_sell = @a1rt.HeroSellMatrix::from_csr(rect, 2).unwrap()
  a1_assert_close_vec(
    engine.spmv_sell(rect_sell, rect_x).unwrap().value,
    rect_expected,
    1.0e-10,
    "rect sell",
  )
  let rect_bsr = @a1rt.HeroBsrMatrix::from_csr(rect, 4).unwrap()
  a1_assert_close_vec(
    engine.spmv_bsr(rect_bsr, rect_x).unwrap().value,
    rect_expected,
    1.0e-10,
    "rect bsr4",
  )
  // Empty and zero-column matrices.
  let empty : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 0,
  }
  assert_eq(engine.spmv_csr(empty, []).unwrap().value, [])
  let zero_cols : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0, 0, 0, 0],
    cols: 0,
  }
  let zc = engine.spmv_csr(zero_cols, []).unwrap()
  a1_assert_close_vec(zc.value, [0.0, 0.0, 0.0], 0.0, "zero-col csr")
  let zc_sell = @a1rt.HeroSellMatrix::from_csr(zero_cols, 2).unwrap()
  a1_assert_close_vec(
    engine.spmv_sell(zc_sell, []).unwrap().value,
    [0.0, 0.0, 0.0],
    0.0,
    "zero-col sell",
  )
  let zc_bsr = @a1rt.HeroBsrMatrix::from_csr(zero_cols, 2).unwrap()
  a1_assert_close_vec(
    engine.spmv_bsr(zc_bsr, []).unwrap().value,
    [0.0, 0.0, 0.0],
    0.0,
    "zero-col bsr",
  )
}

///|
test "A2 hero spmv SIMD routing, thresholds and negative-optimization fallback" {
  // Dense 20x20 matrix: nnz=400 < 4096 (structural heuristic) and avg row=20.
  let rows = 20
  let dense : Array[Array[Double]] = []
  for i = 0; i < rows; i = i + 1 {
    let row : Array[Double] = []
    for j = 0; j < rows; j = j + 1 {
      row.push(
        if i == j {
          4.0
        } else if (i + j) % 2 == 0 {
          0.75
        } else {
          -0.25
        },
      )
    }
    dense.push(row)
  }
  let csr = @core.from_dense_checked(dense, 0.0).unwrap()
  let x = Array::makei(rows, i => (i % 5).to_double() - 2.0)
  let expected = @core.spmv(csr, x).unwrap()
  let simd_cfg = @a1rt.HeroKernelConfig::new(1, 1L, 1, true, 1.0e-10)
  let engine = @a1rt.HeroKernelEngine::with_config(simd_cfg)
  let csr_simd = engine.spmv_csr(csr, x).unwrap()
  assert_true(csr_simd.report.use_simd)
  assert_true(csr_simd.report.kernel.contains("simd"))
  a1_assert_close_vec(csr_simd.value, expected, 1.0e-10, "csr simd")
  let sell4 = @a1rt.HeroSellMatrix::from_csr(csr, 4).unwrap()
  let sell4_res = engine.spmv_sell(sell4, x).unwrap()
  assert_true(sell4_res.report.use_simd)
  assert_true(sell4_res.report.kernel.contains("simd"))
  a1_assert_close_vec(sell4_res.value, expected, 1.0e-10, "sell4 simd")
  assert_eq(sell4_res.report.aligned, sell4.is_address_aligned())
  let bsr4 = @a1rt.HeroBsrMatrix::from_csr(csr, 4).unwrap()
  let bsr4_res = engine.spmv_bsr(bsr4, x).unwrap()
  assert_true(bsr4_res.report.use_simd)
  assert_true(bsr4_res.report.kernel.contains("simd"))
  a1_assert_close_vec(bsr4_res.value, expected, 1.0e-10, "bsr4 simd")
  // Scalar fallback when SIMD is disabled.
  let scalar_engine = @a1rt.HeroKernelEngine::with_config(
    simd_cfg.with_allow_simd(false),
  )
  let scalar_res = scalar_engine.spmv_csr(csr, x).unwrap()
  assert_true(!scalar_res.report.use_simd)
  assert_true(scalar_res.report.kernel.contains("scalar"))
  assert_true(scalar_res.report.fallback_reason.contains("SIMD"))
  a1_assert_close_vec(scalar_res.value, expected, 1.0e-10, "csr scalar")
  // Small-matrix SIMD threshold forces scalar routing and reports reason.
  let threshold_engine = @a1rt.HeroKernelEngine::with_config(
    simd_cfg.with_min_simd_work(1_000_000),
  )
  let threshold_res = threshold_engine.spmv_csr(csr, x).unwrap()
  assert_true(!threshold_res.report.use_simd)
  assert_true(threshold_res.report.fallback_reason.contains("threshold"))
  // SELL sigma=2 short rows hit the structural negative-SIMD guard.
  let sell2 = @a1rt.HeroSellMatrix::from_csr(csr, 2).unwrap()
  // The 20x20 dense matrix has avg padded nnz > 12; use a sparse short-row matrix.
  let sparse_dense : Array[Array[Double]] = []
  for i = 0; i < 12; i = i + 1 {
    let row : Array[Double] = Array::make(12, 0.0)
    row[i] = 2.0
    if i + 1 < 12 {
      row[i + 1] = -1.0
    }
    sparse_dense.push(row)
  }
  let short_csr = @core.from_dense_checked(sparse_dense, 0.0).unwrap()
  let short_sell = @a1rt.HeroSellMatrix::from_csr(short_csr, 2).unwrap()
  let short_x = Array::makei(12, i => (i % 4).to_double())
  let short_expected = @core.spmv(short_csr, short_x).unwrap()
  let short_res = engine.spmv_sell(short_sell, short_x).unwrap()
  assert_true(!short_res.report.use_simd)
  assert_true(
    short_res.report.fallback_reason.contains("negative-SIMD guard") ||
    short_res.report.fallback_reason.contains("auto-tune rejected") ||
    short_res.report.fallback_reason.contains("below SIMD threshold"),
  )
  a1_assert_close_vec(short_res.value, short_expected, 1.0e-10, "sell2 guard")
  // Auto-tune cache records decisions and hits; clear resets counters.
  let tuner = engine.autotuner()
  assert_true(tuner.stats().entries >= 1)
  let _ = engine.spmv_csr(csr, x).unwrap()
  assert_true(tuner.stats().hits >= 1L)
  let _ = engine.spmv_csr(csr, x).unwrap()
  assert_true(tuner.stats().hits >= 2L)
  assert_true(tuner.stats().rejected >= 1L)
  engine.clear_autotune()
  assert_eq(tuner.stats().entries, 0)
  let _ = sell2
}

///|
test "A2 hero spmv parallel pool executes and distributes chunks" {
  if !@a1rt.parallel_target_is_native() {
    // Non-native targets must explicitly stay serial/fallback.
    let csr = a2_small_csr()
    let x : Array[Double] = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0]
    let engine = @a1rt.HeroKernelEngine::with_config(a2_parallel_config())
    let result = engine.spmv_csr(csr, x).unwrap()
    assert_true(!result.report.use_parallel)
    assert_eq(result.report.effective_threads, 1)
    return
  }
  let _ = @a1rt.parallel_set_max_threads(4)
  let rows = 192
  let cols = 192
  let dense : Array[Array[Double]] = []
  for i = 0; i < rows; i = i + 1 {
    let row : Array[Double] = Array::make(cols, 0.0)
    row[i] = 4.0
    for k = 1; k <= 4; k = k + 1 {
      row[(i + k * 7) % cols] = 0.25 * k.to_double()
    }
    dense.push(row)
  }
  let csr = @core.from_dense_checked(dense, 0.0).unwrap()
  let x = Array::makei(cols, i => (i % 9 - 4).to_double() * 0.5)
  let expected = @core.spmv(csr, x).unwrap()
  let cfg = @a1rt.HeroKernelConfig::new(4, 1L, 1, true, 1.0e-10)
  let engine = @a1rt.HeroKernelEngine::with_config(cfg)
  let result = engine.spmv_csr(csr, x).unwrap()
  assert_true(result.report.use_parallel)
  assert_true(result.report.effective_threads >= 2)
  assert_true(result.report.chunk_count > 1)
  a1_assert_close_vec(result.value, expected, 1.0e-9, "parallel csr")
  let stats = @a1rt.parallel_stats()
  assert_true(stats.target_supports_threads)
  assert_true(stats.threads_created >= 2)
  assert_true(stats.total_parallel_calls >= 1L)
  assert_eq(stats.last_effective_threads, result.report.effective_threads)
  assert_eq(stats.last_chunks, result.report.chunk_count)
  let mut executed = 0
  for worker = 0; worker < 64; worker = worker + 1 {
    executed = executed + @a1rt.parallel_worker_chunk_count(worker)
  }
  assert_eq(executed, result.report.chunk_count)
  // SELL and BSR parallel paths also match Portable reference.
  let sell4 = @a1rt.HeroSellMatrix::from_csr(csr, 4).unwrap()
  let sell_res = engine.spmv_sell(sell4, x).unwrap()
  assert_true(sell_res.report.use_parallel)
  a1_assert_close_vec(sell_res.value, expected, 1.0e-9, "parallel sell")
  let bsr2 = @a1rt.HeroBsrMatrix::from_csr(csr, 2).unwrap()
  let bsr_res = engine.spmv_bsr(bsr2, x).unwrap()
  assert_true(bsr_res.report.use_parallel)
  a1_assert_close_vec(bsr_res.value, expected, 1.0e-9, "parallel bsr")
  // Vector dot/axpy/norm parallel paths and deterministic reduction.
  let v = Array::makei(4096, i => (i % 17 - 8).to_double() * 0.25)
  let w = Array::makei(4096, i => (i % 11 - 5).to_double() * 0.5)
  let reference_dot = @core.kernel_dot_range_scalar(v, w, 0, 4096)
  let dot = engine.dot(v, w).unwrap()
  assert_true(dot.report.use_parallel)
  assert_true((dot.value - reference_dot).abs() <= 1.0e-8)
  let det1 = engine.dot(v, w).unwrap().value
  let det2 = engine.dot(v, w).unwrap().value
  assert_eq(det1, det2)
  let axpy_ref = @core.kernel_axpy(0.5, v, w)
  let axpy = engine.axpy(0.5, v, w).unwrap()
  assert_true(axpy.report.use_parallel)
  a1_assert_close_vec(axpy.value, axpy_ref, 1.0e-10, "parallel axpy")
  let norm_ref = @core.kernel_norm2(v)
  let norm = engine.norm2(v).unwrap()
  assert_true(norm.report.use_parallel)
  assert_true((norm.value - norm_ref).abs() <= 1.0e-8)
}

///|
test "A2 two-phase spgemm uses SymbolicPlan cache and reusable workspace" {
  let dense_a = a2_random_dense(24, 18, 0x12345L)
  let dense_b = a2_random_dense(18, 21, 0x6789AL)
  let a = @core.from_dense_checked(dense_a, 0.0).unwrap()
  let b = @core.from_dense_checked(dense_b, 0.0).unwrap()
  let reference = @ops.matmul(a, b).unwrap()
  let cfg = @a1rt.HeroKernelConfig::new(4, 1L, 1, true, 1.0e-10)
  let engine = @a1rt.HeroKernelEngine::with_config(cfg)
  let sym_ref = @a1rt.runtime_spgemm_symbolic_pattern(a, b).unwrap()
  let sym1 = engine.spgemm_symbolic(a, b).unwrap()
  assert_eq(sym1.value.row_ptr, sym_ref.row_ptr)
  assert_eq(sym1.value.col_indices, sym_ref.col_indices)
  assert_eq(sym1.value.nnz, sym_ref.nnz)
  let stats1 = engine.symbolic_plan().stats()
  assert_eq(stats1.misses, 1L)
  assert_eq(stats1.hits, 0L)
  let _ = engine.spgemm_symbolic(a, b).unwrap()
  let stats2 = engine.symbolic_plan().stats()
  assert_eq(stats2.hits, 1L)
  let num1 = engine.spgemm_numeric(a, b).unwrap()
  assert_eq(num1.value.row_ptr, reference.row_ptr)
  assert_eq(num1.value.col_indices, reference.col_indices)
  a1_assert_close_vec(num1.value.values, reference.values, 1.0e-10, "spgemm 1")
  let ws_before = engine.workspace().stats()
  let num2 = engine.spgemm_numeric(a, b).unwrap()
  let ws_after = engine.workspace().stats()
  assert_eq(num2.value.row_ptr, reference.row_ptr)
  a1_assert_close_vec(num2.value.values, reference.values, 1.0e-10, "spgemm 2")
  assert_true(ws_after.reuse_hits > ws_before.reuse_hits)
  assert_eq(ws_after.grow_count, ws_before.grow_count)
  let stats3 = engine.symbolic_plan().stats()
  assert_true(stats3.hits >= 2L)
  // Serial portable configuration must match exactly too.
  let portable_engine = @a1rt.HeroKernelEngine::with_config(
    @a1rt.HeroKernelConfig::portable(),
  )
  let serial = portable_engine.spgemm_numeric(a, b).unwrap()
  assert_eq(serial.value.row_ptr, reference.row_ptr)
  assert_eq(serial.value.col_indices, reference.col_indices)
  a1_assert_close_vec(
    serial.value.values,
    reference.values,
    1.0e-10,
    "spgemm portable config",
  )
  // Exact cancellation drops zeros like @ops.matmul.
  let cancellation = @core.from_dense_checked([[1.0, 1.0], [0.0, 1.0]], 0.0).unwrap()
  let cancel_b = @core.from_dense_checked([[1.0, 0.0], [-1.0, 0.0]], 0.0).unwrap()
  let cancel_ref = @ops.matmul(cancellation, cancel_b).unwrap()
  let cancel_res = engine.spgemm_numeric(cancellation, cancel_b).unwrap()
  assert_eq(cancel_res.value.row_ptr, cancel_ref.row_ptr)
  assert_eq(cancel_res.value.col_indices, cancel_ref.col_indices)
  assert_eq(cancel_res.value.values.length(), cancel_ref.values.length())
  // Empty and zero-column cases.
  let empty_a : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 0,
  }
  let empty_res = engine.spgemm_numeric(empty_a, b).unwrap()
  assert_eq(empty_res.value.row_ptr, [0])
  let zero_b : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0, 0, 0],
    cols: 0,
  }
  let zres = engine.spgemm_numeric(a, zero_b)
  // Dimension 18 != 3 should error before zero-column shortcut.
  match zres {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("spgemm zero-column wrong rows accepted")
  }
}

///|
test "A2 backend router hero integration and capability probes" {
  let caps = @a1rt.probe_hero_capabilities()
  assert_true(caps.detail.length() > 0)
  assert_true(caps.simd_v128 || !caps.simd_v128)
  if caps.native_thread_pool {
    assert_true(caps.native_pool_max_threads >= 1)
    if caps.native_pool_max_threads >= 2 {
      assert_true(caps.native_pool_probe_ok)
      assert_true(caps.native_pool_probe_threads >= 2)
      assert_true(caps.native_pool_probe_chunks > 1)
    }
  } else {
    assert_true(!caps.native_pool_probe_ok)
    assert_true(caps.wasm_fallback_reason.length() > 0)
  }
  let a = a2_small_csr()
  let b = @core.from_dense_checked(
    [
      [1.0, 0.0, 2.0, 0.0, 0.0, 0.0, 0.0, 0.0],
      [0.0, 3.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0],
      [2.0, 0.0, 4.0, 0.0, 0.0, 0.0, 0.0, 0.0],
      [0.0, 1.0, 0.0, 5.0, 0.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 0.0, 0.0, 6.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 0.0, 0.0, 0.0, 7.0, 0.0, 0.0],
      [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 8.0, 0.0],
      [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 9.0],
    ],
    0.0,
  ).unwrap()
  let x : Array[Double] = [1.0, -2.0, 0.5, 3.0, -1.0, 0.25, 2.0, -0.5]
  let y : Array[Double] = [0.5, 1.5, -2.5, 0.25, 3.5, -1.5, 2.5, 0.75]
  let router = @a1rt.BackendRouter::default()
  let spmv = router.route_spmv_hero(a, x).unwrap()
  assert_true(!spmv.info.fallback_used)
  assert_eq(spmv.info.used, "hero_kernel_backend")
  a1_assert_close_vec(
    spmv.value,
    @core.spmv(a, x).unwrap(),
    1.0e-10,
    "hero spmv",
  )
  let sym = router.route_spgemm_symbolic_hero(a, b).unwrap()
  assert_true(!sym.info.fallback_used)
  assert_eq(sym.info.used, "hero_kernel_backend")
  let num = router.route_spgemm_numeric_hero(a, b).unwrap()
  assert_true(!num.info.fallback_used)
  let num_ref = @ops.matmul(a, b).unwrap()
  assert_eq(num.value.row_ptr, num_ref.row_ptr)
  a1_assert_close_vec(
    num.value.values,
    num_ref.values,
    1.0e-10,
    "hero router spgemm",
  )
  let dot = router.route_dot_hero(x, y).unwrap()
  assert_true(!dot.info.fallback_used)
  assert_true((dot.value - @a1rt.adapter_dot(x, y).unwrap()).abs() <= 1.0e-10)
  let axpy = router.route_axpy_hero(0.75, x, y).unwrap()
  assert_true(!axpy.info.fallback_used)
  a1_assert_close_vec(
    axpy.value,
    @a1rt.adapter_axpy(0.75, x, y).unwrap(),
    1.0e-10,
    "hero router axpy",
  )
  let norm = router.route_norm2_hero(x).unwrap()
  assert_true(!norm.info.fallback_used)
  assert_true((norm.value - @a1rt.adapter_norm2(x).unwrap()).abs() <= 1.0e-10)
  let dot_pair = router
    .route_dot_hero(x, y, tolerance=1.0e-10, deterministic=false)
    .unwrap()
  assert_true((dot_pair.value - dot.value).abs() <= 1.0e-10)
  // PortableOnly and threshold policies fall back with explicit reasons.
  let portable_router = @a1rt.BackendRouter::new(
    @a1rt.RouterPolicy::portable_only(),
  )
  let forced = portable_router.route_spmv_hero(a, x).unwrap()
  assert_true(forced.info.fallback_used)
  assert_true(forced.info.fallback_reason.contains("PortableOnly"))
  a1_assert_close_vec(
    forced.value,
    @core.spmv(a, x).unwrap(),
    1.0e-10,
    "hero router portable fallback",
  )
  let threshold_router = @a1rt.BackendRouter::new(
    @a1rt.RouterPolicy::new(@a1rt.Auto, true, 100000, false),
  )
  let th = threshold_router.route_spmv_hero(a, x).unwrap()
  assert_true(th.info.fallback_used)
  assert_true(th.info.fallback_reason.contains("threshold"))
  // CoreSimdBackend remains SpMV-only; HeroKernelBackend supports all ops.
  let core = @a1rt.CoreSimdBackend::new()
  assert_true(@a1rt.ComputeBackend::supports(core, @a1rt.Spmv))
  assert_true(!@a1rt.ComputeBackend::supports(core, @a1rt.Dot))
  let hero_backend = @a1rt.HeroKernelBackend::new()
  for
    op in [
      @a1rt.Spmv,
      @a1rt.SpgemmSymbolic,
      @a1rt.SpgemmNumeric,
      @a1rt.Dot,
      @a1rt.Axpy,
      @a1rt.Norm2,
    ] {
    assert_true(@a1rt.ComputeBackend::supports(hero_backend, op))
  }
  assert_eq(
    @a1rt.ComputeBackend::backend_name(hero_backend),
    "hero_kernel_backend",
  )
  // Root facade re-exports the A2 API surface.
  let root_engine = @root.HeroKernelEngine::new()
  let root_spmv = root_engine.spmv_auto(a, x).unwrap()
  a1_assert_close_vec(
    root_spmv.value,
    @root.hero_spmv_auto(a, x).unwrap().value,
    1.0e-10,
    "root hero re-export",
  )
  let root_dot = @root.hero_dot(x, x).unwrap()
  assert_true((root_dot.value - @root.kernel_dot(x, x)).abs() <= 1.0e-10)
  let root_plan = @root.plan_wasm_worker_job(
    1024,
    @root.WasmWorkerConfig::default(),
  )
  assert_true(root_plan.reason.length() > 0)
}

///|
test "A2 wasm worker protocol, shared layout and explicit fallback" {
  let ops = [
    @a1rt.SpmvCsr,
    @a1rt.SpmvSell,
    @a1rt.SpmvBsr,
    @a1rt.Dot,
    @a1rt.Axpy,
    @a1rt.Norm2,
    @a1rt.SpgemmRows,
  ]
  for op in ops {
    let message = @a1rt.WasmChunkMessage::{
      job_id: 7,
      chunk_id: 3,
      op,
      start: 10,
      end: 20,
      sequence: 11,
    }
    let words = @a1rt.wasm_worker_pack_message(message)
    assert_eq(words.length(), @a1rt.wasm_worker_message_words)
    assert_eq(words[0], @a1rt.wasm_worker_protocol_magic)
    assert_eq(words[1], @a1rt.wasm_worker_protocol_version)
    let unpacked = @a1rt.wasm_worker_unpack_message(words).unwrap()
    assert_eq(unpacked.job_id, 7)
    assert_eq(unpacked.chunk_id, 3)
    assert_eq(unpacked.start, 10)
    assert_eq(unpacked.end, 20)
    assert_eq(unpacked.sequence, 11)
    assert_eq(
      @a1rt.wasm_worker_opcode_code(unpacked.op),
      @a1rt.wasm_worker_opcode_code(op),
    )
  }
  // Malformed protocol inputs.
  match @a1rt.wasm_worker_unpack_message([1, 2, 3]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("short wasm chunk message accepted")
  }
  let valid = @a1rt.wasm_worker_pack_message(@a1rt.WasmChunkMessage::{
    job_id: 1,
    chunk_id: 0,
    op: @a1rt.Dot,
    start: 0,
    end: 4,
    sequence: 0,
  })
  let bad_magic = valid.copy()
  bad_magic[0] = @a1rt.wasm_worker_protocol_magic + 1
  match @a1rt.wasm_worker_unpack_message(bad_magic) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("bad magic accepted")
  }
  let bad_version = valid.copy()
  bad_version[1] = @a1rt.wasm_worker_protocol_version + 1
  match @a1rt.wasm_worker_unpack_message(bad_version) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("bad version accepted")
  }
  let bad_opcode = valid.copy()
  bad_opcode[4] = 99
  match @a1rt.wasm_worker_unpack_message(bad_opcode) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("bad opcode accepted")
  }
  let bad_range = valid.copy()
  bad_range[5] = 10
  bad_range[6] = 5
  match @a1rt.wasm_worker_unpack_message(bad_range) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("inverted chunk range accepted")
  }
  // Balanced messages cover the whole range without overlap.
  let messages = @a1rt.wasm_worker_build_messages(42, @a1rt.Dot, 100, 7, 5).unwrap()
  assert_eq(messages.length(), 7)
  let mut cursor = 0
  for i = 0; i < messages.length(); i = i + 1 {
    let msg = messages[i]
    assert_eq(msg.start, cursor)
    assert_true(msg.end > msg.start)
    assert_eq(msg.sequence, 5 + i)
    cursor = msg.end
  }
  assert_eq(cursor, 100)
  let layout = @a1rt.wasm_worker_shared_layout(6).unwrap()
  assert_eq(layout.header_words, 16)
  assert_eq(layout.partials_offset_words, 16)
  assert_eq(layout.partials_words, 12)
  assert_eq(layout.status_offset_words, 28)
  assert_eq(layout.status_words, 6)
  assert_eq(layout.total_words, 34)
  assert_eq(layout.total_bytes, 136L)
  match @a1rt.wasm_worker_shared_layout(-1) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("negative shared layout accepted")
  }
  let caps = @a1rt.probe_wasm_worker_capabilities()
  assert_true(caps.reason.length() > 0)
  if caps.available {
    let plan = @a1rt.plan_wasm_worker_job(
      100000,
      @a1rt.WasmWorkerConfig::new(4, 2, 1000, true),
    )
    assert_eq(plan.mode, @a1rt.SharedArrayBufferWorker)
    assert_true(plan.effective_workers >= 2)
    assert_true(plan.shared_layout is Some(_))
  } else {
    let plan = @a1rt.plan_wasm_worker_job(
      100000,
      @a1rt.WasmWorkerConfig::new(4, 2, 1000, true),
    )
    assert_eq(plan.mode, @a1rt.SingleThreadFallback)
    assert_eq(plan.effective_workers, 1)
    assert_true(plan.reason.length() > 0)
    assert_true(plan.capabilities.reason.length() > 0)
  }
  // Threshold, worker_count and min_chunks conditions always fall back.
  let tiny = @a1rt.plan_wasm_worker_job(
    10,
    @a1rt.WasmWorkerConfig::new(4, 2, 1000, false),
  )
  assert_eq(tiny.mode, @a1rt.SingleThreadFallback)
  assert_true(tiny.reason.length() > 0)
  let one = @a1rt.plan_wasm_worker_job(
    1000000,
    @a1rt.WasmWorkerConfig::new(1, 2, 1, false),
  )
  assert_eq(one.mode, @a1rt.SingleThreadFallback)
  let no_chunks = @a1rt.plan_wasm_worker_job(
    1000000,
    @a1rt.WasmWorkerConfig::new(4, 0, 1, false),
  )
  assert_eq(no_chunks.mode, @a1rt.SingleThreadFallback)
}

///|
test "A2 validation errors, overflow and fixed-seed random cross-format" {
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [0],
    row_ptr: [0, 2],
    cols: 1,
  }
  let engine = @a1rt.HeroKernelEngine::with_config(
    @a1rt.HeroKernelConfig::new(4, 1L, 1, true, 1.0e-10),
  )
  match engine.spmv_csr(malformed, [1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("hero spmv accepted malformed CSR")
  }
  let a = a2_small_csr()
  match engine.spmv_csr(a, [1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("hero spmv accepted bad x length")
  }
  match engine.spmv_csr(a, Array::make(8, 0.0 / 0.0)) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("hero spmv accepted nonfinite x")
  }
  let nan_matrix = @core.from_dense_checked([[0.0 / 0.0]], 0.0).unwrap()
  match engine.spmv_csr(nan_matrix, [1.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("hero spmv accepted nonfinite matrix")
  }
  match @a1rt.HeroSellMatrix::from_csr(a, 0) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("SELL sigma=0 accepted")
  }
  match @a1rt.HeroBsrMatrix::from_csr(a, 0) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("BSR block_size=0 accepted")
  }
  let bad_sell = @core.SellMatrix::{
    values: [1.0],
    col_indices: [0],
    slice_lengths: [1],
    slice_offsets: [0, 2],
    row_lengths: [1],
    row_permutation: [0],
    inverse_permutation: [0],
    rows: 1,
    cols: 1,
    sigma: 2,
  }
  match @a1rt.HeroSellMatrix::from_sell(bad_sell) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("malformed SELL accepted")
  }
  let bad_bsr = @core.BSRMatrix::{
    block_size: 2,
    block_row_ptr: [0, 2],
    block_col_indices: [0],
    blocks: [[1.0, 0.0, 0.0, 1.0]],
    cols: 2,
  }
  match @a1rt.HeroBsrMatrix::from_bsr(bad_bsr) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("malformed BSR accepted")
  }
  // Overflow detection through finite inputs.
  let huge = @core.from_dense_checked([[1.0e308]], 0.0).unwrap()
  match engine.spmv_csr(huge, [1.0e308]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("hero spmv overflow not reported")
  }
  match engine.dot([0.0 / 0.0], [1.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("hero dot nonfinite accepted")
  }
  match engine.dot([1.0], [1.0, 2.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("hero dot dimension mismatch accepted")
  }
  match engine.axpy(0.0 / 0.0, [1.0], [1.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("hero axpy nonfinite alpha accepted")
  }
  match engine.norm2([0.0 / 0.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("hero norm2 nonfinite accepted")
  }
  // Empty vectors.
  assert_eq(engine.dot([], []).unwrap().value, 0.0)
  assert_eq(engine.norm2([]).unwrap().value, 0.0)
  assert_eq(engine.axpy(1.0, [], []).unwrap().value.length(), 0)
  // Fixed-seed random cross-format and SpGEMM consistency.
  let shapes = [(7, 5), (11, 13), (16, 16), (9, 4)]
  let mut seed = 0xDEADBEEFL
  for shape in shapes {
    let (rows, cols) = shape
    let dense = a2_random_dense(rows, cols, seed)
    seed = a2_lcg_next(seed)
    let csr = @core.from_dense_checked(dense, 0.0).unwrap()
    let (next_seed, x) = a2_random_vector(cols, seed)
    seed = next_seed
    let expected = @core.spmv(csr, x).unwrap()
    let parallel_res = engine.spmv_auto(csr, x).unwrap()
    a1_assert_close_vec(
      parallel_res.value,
      expected,
      1.0e-9,
      "random auto \{rows}x\{cols}",
    )
    for sigma in [2, 4, 8] {
      let sell = @a1rt.HeroSellMatrix::from_csr(csr, sigma).unwrap()
      a1_assert_close_vec(
        engine.spmv_sell(sell, x).unwrap().value,
        expected,
        1.0e-9,
        "random sell sigma=\{sigma}",
      )
    }
    for bs in [2, 4] {
      let bsr = @a1rt.HeroBsrMatrix::from_csr(csr, bs).unwrap()
      a1_assert_close_vec(
        engine.spmv_bsr(bsr, x).unwrap().value,
        expected,
        1.0e-9,
        "random bsr \{bs}",
      )
    }
    let (next_seed2, y) = a2_random_vector(rows, seed)
    seed = next_seed2
    let dot_ref = @core.kernel_dot_range_scalar(x, x, 0, cols)
    let dot = engine.dot(x, x).unwrap()
    assert_true((dot.value - dot_ref).abs() <= 1.0e-8)
    let axpy_ref = @core.kernel_axpy(0.75, x, x)
    a1_assert_close_vec(
      engine.axpy(0.75, x, x).unwrap().value,
      axpy_ref,
      1.0e-10,
      "random axpy",
    )
    let norm_ref = @core.kernel_norm2(x)
    assert_true((engine.norm2(x).unwrap().value - norm_ref).abs() <= 1.0e-8)
    let _ = (y, rows)
  }
  for pair in [(9, 7, 11), (12, 5, 8), (6, 6, 6)] {
    let (m, k, n) = pair
    let da = a2_random_dense(m, k, seed)
    seed = a2_lcg_next(seed)
    let db = a2_random_dense(k, n, seed)
    seed = a2_lcg_next(seed)
    let pa = @core.from_dense_checked(da, 0.0).unwrap()
    let pb = @core.from_dense_checked(db, 0.0).unwrap()
    let reference_product = @ops.matmul(pa, pb).unwrap()
    let got = engine.spgemm_numeric(pa, pb).unwrap()
    assert_eq(got.value.row_ptr, reference_product.row_ptr)
    assert_eq(got.value.col_indices, reference_product.col_indices)
    a1_assert_close_vec(
      got.value.values,
      reference_product.values,
      1.0e-9,
      "random spgemm \{m}x\{k}x\{n}",
    )
  }
}
