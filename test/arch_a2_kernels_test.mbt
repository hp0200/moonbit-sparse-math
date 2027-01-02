///|
fn a2_small_csr() -> @core.SparseMatrix[Double] raise {
  let dense : Array[Array[Double]] = [
    [4.0, 1.0, 0.0, 0.0, 2.0, 0.0, 0.0, 0.0],
    [1.0, 5.0, 2.0, 0.0, 0.0, 1.0, 0.0, 0.0],
    [0.0, 2.0, 6.0, 1.0, 0.0, 0.0, 2.0, 0.0],
    [0.0, 0.0, 1.0, 7.0, 1.0, 0.0, 0.0, 3.0],
    [2.0, 0.0, 0.0, 1.0, 8.0, 2.0, 0.0, 0.0],
    [0.0, 1.0, 0.0, 0.0, 2.0, 9.0, 1.0, 0.0],
    [0.0, 0.0, 2.0, 0.0, 0.0, 1.0, 10.0, 2.0],
    [0.0, 0.0, 0.0, 3.0, 0.0, 0.0, 2.0, 11.0],
  ]
  match @core.from_dense_checked(dense, 0.0) {
    Ok(value) => value
    Err(_) => fail("small CSR construction failed")
  }
}

///|
fn a2_parallel_config() -> @a1rt.HeroKernelConfig {
  let _ = @a1rt.parallel_set_max_threads(4)
  @a1rt.HeroKernelConfig::new(4, 1L, 1, true, 1.0e-10)
}

///|
test "A2 hero spmv smoke: CSR SELL BSR serial and native parallel" {
  let csr = a2_small_csr()
  let x : Array[Double] = [1.0, -2.0, 0.5, 3.0, -1.0, 0.25, 2.0, -0.5]
  let expected = @core.spmv(csr, x).unwrap()
  let serial_cfg = @a1rt.HeroKernelConfig::portable()
  let serial_engine = @a1rt.HeroKernelEngine::with_config(serial_cfg)
  let csr_serial = serial_engine.spmv_csr(csr, x).unwrap()
  a1_assert_close_vec(csr_serial.value, expected, 1.0e-10, "csr serial")
  let parallel_engine = @a1rt.HeroKernelEngine::with_config(
    a2_parallel_config(),
  )
  let csr_parallel = parallel_engine.spmv_csr(csr, x).unwrap()
  a1_assert_close_vec(csr_parallel.value, expected, 1.0e-10, "csr parallel")
  let sell2 = @a1rt.HeroSellMatrix::from_csr(csr, 2).unwrap()
  let sell2_res = parallel_engine.spmv_sell(sell2, x).unwrap()
  a1_assert_close_vec(sell2_res.value, expected, 1.0e-10, "sell sigma2")
  let sell4 = @a1rt.HeroSellMatrix::from_csr(csr, 4).unwrap()
  let sell4_res = parallel_engine.spmv_sell(sell4, x).unwrap()
  a1_assert_close_vec(sell4_res.value, expected, 1.0e-10, "sell sigma4")
  let bsr2 = @a1rt.HeroBsrMatrix::from_csr(csr, 2).unwrap()
  let bsr2_res = parallel_engine.spmv_bsr(bsr2, x).unwrap()
  a1_assert_close_vec(bsr2_res.value, expected, 1.0e-10, "bsr b2")
  let bsr4 = @a1rt.HeroBsrMatrix::from_csr(csr, 4).unwrap()
  let bsr4_res = parallel_engine.spmv_bsr(bsr4, x).unwrap()
  a1_assert_close_vec(bsr4_res.value, expected, 1.0e-10, "bsr b4")
}

///|
test "A2 hero vector smoke: dot axpy norm2 serial and parallel" {
  let n = 128
  let x = Array::makei(n, i => (i % 7).to_double() - 3.0)
  let y = Array::makei(n, i => (i * 3 % 11).to_double() - 5.0)
  let serial_engine = @a1rt.HeroKernelEngine::with_config(
    @a1rt.HeroKernelConfig::portable(),
  )
  let parallel_engine = @a1rt.HeroKernelEngine::with_config(
    a2_parallel_config(),
  )
  let expected_dot = @root.kernel_dot(x, y)
  let dot_s = serial_engine.dot(x, y).unwrap()
  let dot_p = parallel_engine.dot(x, y).unwrap()
  assert_true((dot_s.value - expected_dot).abs() <= 1.0e-9)
  assert_true((dot_p.value - expected_dot).abs() <= 1.0e-9)
  let expected_norm = @root.kernel_norm2(x)
  assert_true(
    (serial_engine.norm2(x).unwrap().value - expected_norm).abs() <= 1.0e-9,
  )
  assert_true(
    (parallel_engine.norm2(x).unwrap().value - expected_norm).abs() <= 1.0e-9,
  )
  let axpy_expected = @root.kernel_axpy(0.5, x, y)
  let axpy_s = serial_engine.axpy(0.5, x, y).unwrap()
  let axpy_p = parallel_engine.axpy(0.5, x, y).unwrap()
  a1_assert_close_vec(axpy_s.value, axpy_expected, 1.0e-12, "axpy serial")
  a1_assert_close_vec(axpy_p.value, axpy_expected, 1.0e-12, "axpy parallel")
}

///|
test "A2 two-phase spgemm smoke: symbolic cache and numeric equality" {
  let a = a2_small_csr()
  let b = @core.from_dense(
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
  )
  let engine = @a1rt.HeroKernelEngine::with_config(a2_parallel_config())
  let sym_reference = @a1rt.runtime_spgemm_symbolic_pattern(a, b).unwrap()
  let sym1 = engine.spgemm_symbolic(a, b).unwrap()
  assert_eq(sym1.value.nnz, sym_reference.nnz)
  let sym2 = engine.spgemm_symbolic(a, b).unwrap()
  assert_eq(sym2.value.row_ptr, sym1.value.row_ptr)
  assert_true(engine.symbolic_plan().stats().hits >= 1L)
  let serial_engine = @a1rt.HeroKernelEngine::with_config(
    @a1rt.HeroKernelConfig::portable(),
  )
  let serial = serial_engine.spgemm_numeric(a, b).unwrap()
  let parallel = engine.spgemm_numeric(a, b).unwrap()
  let reference = @ops.matmul(a, b).unwrap()
  assert_eq(serial.value.row_ptr, reference.row_ptr)
  assert_eq(serial.value.col_indices, reference.col_indices)
  assert_eq(parallel.value.row_ptr, reference.row_ptr)
  assert_eq(parallel.value.col_indices, reference.col_indices)
  a1_assert_close_vec(
    serial.value.values,
    reference.values,
    1.0e-10,
    "spgemm serial",
  )
  a1_assert_close_vec(
    parallel.value.values,
    reference.values,
    1.0e-10,
    "spgemm parallel",
  )
}
