///|
fn a1_test_capabilities() -> @a1rt.BackendCapabilities {
  let real = @a1rt.probe_backend_capabilities()
  @a1rt.BackendCapabilities::{
    target: "test",
    simd_v128: true,
    simd_detail: "test backend advertised simd",
    logical_threads: real.logical_threads,
    thread_detail: real.thread_detail,
    alignment_64: true,
    alignment_detail: "test backend advertised alignment",
    wasm_target: false,
    wasm_v128: false,
    wasm_shared_array_buffer: false,
    wasm_worker: false,
    wasm_webgpu_adapter: false,
    wasm_detail: "not wasm",
  }
}

///|
struct A1FaultyBackend {
  fail_instead_of_mismatch : Bool
}

///|
fn A1FaultyBackend::new(fail : Bool) -> A1FaultyBackend {
  A1FaultyBackend::{ fail_instead_of_mismatch: fail, }
}

///|
impl @a1rt.ComputeBackend for A1FaultyBackend with fn backend_name(
  self : A1FaultyBackend,
) -> String {
  let _ = self
  "faulty_test_backend"
}

///|
impl @a1rt.ComputeBackend for A1FaultyBackend with fn backend_capabilities(
  self : A1FaultyBackend,
) -> @a1rt.BackendCapabilities {
  let _ = self
  a1_test_capabilities()
}

///|
impl @a1rt.ComputeBackend for A1FaultyBackend with fn supports(
  self : A1FaultyBackend,
  operation : @a1rt.BackendOperation,
) -> Bool {
  let _ = (self, operation)
  true
}

///|
impl @a1rt.ComputeBackend for A1FaultyBackend with fn spmv(
  self : A1FaultyBackend,
  a : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let _ = x
  if self.fail_instead_of_mismatch {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let rows = a.row_ptr.length() - 1
  Ok(Array::make(rows, 123.0))
}

///|
impl @a1rt.ComputeBackend for A1FaultyBackend with fn spgemm_symbolic(
  self : A1FaultyBackend,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[@a1rt.SpgemmSymbolicPattern, @core.SparseError] {
  let _ = (self, a, b)
  Ok(@a1rt.SpgemmSymbolicPattern::{
    rows: 0,
    cols: 0,
    row_ptr: [0],
    col_indices: [],
    nnz: 0,
  })
}

///|
impl @a1rt.ComputeBackend for A1FaultyBackend with fn spgemm_numeric(
  self : A1FaultyBackend,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  let _ = (self, a)
  Ok(@core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: b.cols,
  })
}

///|
impl @a1rt.ComputeBackend for A1FaultyBackend with fn dot(
  self : A1FaultyBackend,
  x : Array[Double],
  y : Array[Double],
) -> Result[Double, @core.SparseError] {
  let _ = (self, x, y)
  Ok(999.0)
}

///|
impl @a1rt.ComputeBackend for A1FaultyBackend with fn axpy(
  self : A1FaultyBackend,
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let _ = (self, alpha, x)
  Ok(Array::make(y.length(), -1.0))
}

///|
impl @a1rt.ComputeBackend for A1FaultyBackend with fn norm2(
  self : A1FaultyBackend,
  x : Array[Double],
) -> Result[Double, @core.SparseError] {
  let _ = (self, x)
  Ok(999.0)
}

///|
struct A1CorrectBackend {}

///|
fn A1CorrectBackend::new() -> A1CorrectBackend {
  A1CorrectBackend::{ }
}

///|
impl @a1rt.ComputeBackend for A1CorrectBackend with fn backend_name(
  self : A1CorrectBackend,
) -> String {
  let _ = self
  "correct_test_backend"
}

///|
impl @a1rt.ComputeBackend for A1CorrectBackend with fn backend_capabilities(
  self : A1CorrectBackend,
) -> @a1rt.BackendCapabilities {
  let _ = self
  a1_test_capabilities()
}

///|
impl @a1rt.ComputeBackend for A1CorrectBackend with fn supports(
  self : A1CorrectBackend,
  operation : @a1rt.BackendOperation,
) -> Bool {
  let _ = (self, operation)
  true
}

///|
impl @a1rt.ComputeBackend for A1CorrectBackend with fn spmv(
  self : A1CorrectBackend,
  a : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let _ = self
  let portable = @a1rt.PortableScalarBackend::new()
  @a1rt.ComputeBackend::spmv(portable, a, x)
}

///|
impl @a1rt.ComputeBackend for A1CorrectBackend with fn spgemm_symbolic(
  self : A1CorrectBackend,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[@a1rt.SpgemmSymbolicPattern, @core.SparseError] {
  let _ = self
  @a1rt.adapter_spgemm_symbolic(a, b)
}

///|
impl @a1rt.ComputeBackend for A1CorrectBackend with fn spgemm_numeric(
  self : A1CorrectBackend,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  let _ = self
  @a1rt.adapter_spgemm_numeric(a, b)
}

///|
impl @a1rt.ComputeBackend for A1CorrectBackend with fn dot(
  self : A1CorrectBackend,
  x : Array[Double],
  y : Array[Double],
) -> Result[Double, @core.SparseError] {
  let _ = self
  @a1rt.adapter_dot(x, y)
}

///|
impl @a1rt.ComputeBackend for A1CorrectBackend with fn axpy(
  self : A1CorrectBackend,
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let _ = self
  @a1rt.adapter_axpy(alpha, x, y)
}

///|
impl @a1rt.ComputeBackend for A1CorrectBackend with fn norm2(
  self : A1CorrectBackend,
  x : Array[Double],
) -> Result[Double, @core.SparseError] {
  let _ = self
  @a1rt.adapter_norm2(x)
}

///|
test "A1 capability probes match functional probes and target boundaries" {
  let caps = @a1rt.probe_backend_capabilities()
  assert_true(caps.target.length() > 0)
  assert_true(caps.logical_threads >= 1)
  assert_true(caps.simd_detail.length() > 0)
  assert_true(caps.thread_detail.length() > 0)
  assert_true(caps.alignment_detail.length() > 0)
  assert_true(caps.wasm_detail.length() > 0)
  let probe_csr = @core.from_dense([[2.0, 1.0], [1.0, 3.0]], 0.0)
  let probe_x : Array[Double] = [1.0, 2.0]
  let scalar = @core.spmv(probe_csr, probe_x).unwrap()
  let simd = @core.spmv_simd(probe_csr, probe_x)
  let mut probe_ok = simd.length() == scalar.length()
  if probe_ok {
    for index = 0; index < scalar.length(); index = index + 1 {
      if (simd[index] - scalar[index]).abs() > 1.0e-12 {
        probe_ok = false
      }
    }
  }
  assert_eq(caps.simd_v128, probe_ok)
  assert_eq(
    caps.alignment_64,
    @a1rt.alignment_target_supports_pointer_alignment(),
  )
  if caps.target == "native" {
    assert_true(caps.simd_v128)
    assert_true(caps.alignment_64)
    assert_true(!caps.wasm_target)
    assert_true(!caps.wasm_v128)
    assert_true(!caps.wasm_shared_array_buffer)
    assert_true(!caps.wasm_worker)
    assert_true(!caps.wasm_webgpu_adapter)
  } else {
    assert_true(caps.wasm_target)
    assert_eq(caps.wasm_v128, caps.simd_v128)
    assert_true(!caps.alignment_64)
  }
  let portable_caps = @a1rt.PortableScalarBackend::capabilities()
  assert_eq(portable_caps.target, caps.target)
  assert_eq(portable_caps.simd_v128, caps.simd_v128)
  assert_eq(portable_caps.alignment_64, caps.alignment_64)
}

///|
test "A1 PortableScalarBackend covers all operations with explicit validation" {
  let backend = @a1rt.PortableScalarBackend::new()
  assert_eq(@a1rt.ComputeBackend::backend_name(backend), "portable_scalar")
  for
    operation in [
      @a1rt.Spmv,
      @a1rt.SpgemmSymbolic,
      @a1rt.SpgemmNumeric,
      @a1rt.Dot,
      @a1rt.Axpy,
      @a1rt.Norm2,
    ] {
    assert_true(@a1rt.ComputeBackend::supports(backend, operation))
  }
  let a = @core.from_dense([[2.0, 1.0], [0.0, 3.0]], 0.0)
  let b = @core.from_dense([[1.0, 0.0], [2.0, 4.0]], 0.0)
  let x : Array[Double] = [1.5, -2.0]
  let y : Array[Double] = [0.5, 3.0]
  let backend_spmv = @a1rt.ComputeBackend::spmv(backend, a, x).unwrap()
  a1_assert_close_vec(
    backend_spmv,
    @core.spmv(a, x).unwrap(),
    1.0e-12,
    "portable spmv",
  )
  let pattern = @a1rt.ComputeBackend::spgemm_symbolic(backend, a, b).unwrap()
  assert_eq(pattern.rows, 2)
  assert_eq(pattern.cols, 2)
  assert_eq(pattern.nnz, 4)
  assert_eq(pattern.row_ptr, [0, 2, 4])
  let numeric = @a1rt.ComputeBackend::spgemm_numeric(backend, a, b).unwrap()
  let legacy = @ops.matmul(a, b).unwrap()
  assert_eq(@core.to_dense(numeric, 0.0), @core.to_dense(legacy, 0.0))
  let dot = @a1rt.ComputeBackend::dot(backend, x, y).unwrap()
  assert_true((dot - (1.5 * 0.5 + -2.0 * 3.0)).abs() < 1.0e-12)
  let axpy = @a1rt.ComputeBackend::axpy(backend, 2.0, x, y).unwrap()
  a1_assert_close_vec(axpy, [3.5, -1.0], 1.0e-12, "portable axpy")
  let norm = @a1rt.ComputeBackend::norm2(backend, x).unwrap()
  assert_true((norm - (1.5 * 1.5 + 4.0).sqrt()).abs() < 1.0e-12)
  assert_eq(@a1rt.ComputeBackend::norm2(backend, []).unwrap(), 0.0)
  // Validation errors
  match @a1rt.ComputeBackend::spmv(backend, a, [1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("portable spmv accepted bad vector length")
  }
  match @a1rt.ComputeBackend::spmv(backend, a, [1.0, 0.0 / 0.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("portable spmv accepted non-finite x")
  }
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [0],
    row_ptr: [0, 2],
    cols: 1,
  }
  match @a1rt.ComputeBackend::spmv(backend, malformed, [1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("portable spmv accepted malformed CSR")
  }
  let nan_matrix = @core.from_dense([[0.0 / 0.0]], 0.0)
  match @a1rt.ComputeBackend::spmv(backend, nan_matrix, [1.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("portable spmv accepted non-finite matrix")
  }
  match @a1rt.ComputeBackend::dot(backend, [1.0], [1.0, 2.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("portable dot accepted dimension mismatch")
  }
  match @a1rt.ComputeBackend::axpy(backend, 1.0, [1.0], [1.0, 2.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("portable axpy accepted dimension mismatch")
  }
  match @a1rt.ComputeBackend::axpy(backend, 0.0 / 0.0, [1.0], [1.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("portable axpy accepted non-finite alpha")
  }
  match @a1rt.ComputeBackend::norm2(backend, [0.0 / 0.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("portable norm2 accepted non-finite vector")
  }
  match
    @a1rt.ComputeBackend::spgemm_numeric(
      backend,
      a,
      @core.from_dense([[1.0]], 0.0),
    ) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("portable spgemm accepted incompatible dimensions")
  }
}

///|
test "A1 BackendRouter auto routing, policy thresholds and fallback paths" {
  let a = @core.from_dense([[2.0, 1.0], [0.0, 3.0]], 0.0)
  let b = @core.from_dense([[1.0, 0.0], [2.0, 4.0]], 0.0)
  let x : Array[Double] = [1.5, -2.0]
  let y : Array[Double] = [0.5, 3.0]
  let expected = @core.spmv(a, x).unwrap()
  let caps = @a1rt.probe_backend_capabilities()
  let router = @a1rt.BackendRouter::default()
  assert_eq(router.capabilities().target, caps.target)
  let auto = router.route_spmv_auto(a, x).unwrap()
  a1_assert_close_vec(auto.value, expected, 1.0e-12, "auto route value")
  if caps.simd_v128 {
    assert_true(!auto.info.fallback_used)
    assert_eq(auto.info.used, "core_simd_spmv_adapter")
    assert_true(auto.info.consistency_checked)
    assert_true(auto.info.consistent)
    assert_eq(auto.info.fallback_reason, "")
  } else {
    assert_true(auto.info.fallback_used)
    assert_eq(auto.info.used, "portable_scalar")
    assert_true(auto.info.fallback_reason.length() > 0)
  }
  let portable_router = @a1rt.BackendRouter::new(
    @a1rt.RouterPolicy::portable_only(),
  )
  let forced = portable_router.route_spmv_auto(a, x).unwrap()
  assert_true(forced.info.fallback_used)
  assert_true(forced.info.fallback_reason.contains("PortableOnly"))
  a1_assert_close_vec(forced.value, expected, 1.0e-12, "portable route value")
  let threshold_router = @a1rt.BackendRouter::new(
    @a1rt.RouterPolicy::new(@a1rt.Auto, true, 1000, false),
  )
  let threshold = threshold_router.route_spmv_auto(a, x).unwrap()
  assert_true(threshold.info.fallback_used)
  assert_true(threshold.info.fallback_reason.contains("threshold"))
  let alignment_router = @a1rt.BackendRouter::new(
    @a1rt.RouterPolicy::new(@a1rt.Auto, true, 1, true),
  )
  let alignment = alignment_router.route_spmv_auto(a, x).unwrap()
  if caps.alignment_64 {
    assert_true(!alignment.info.fallback_used)
  } else {
    assert_true(alignment.info.fallback_used)
    assert_true(alignment.info.fallback_reason.contains("alignment"))
  }
  // Correct custom candidate succeeds across all routed operations.
  let correct = A1CorrectBackend::new()
  let correct_ref : &@a1rt.ComputeBackend = correct as &@a1rt.ComputeBackend
  let good_router = @a1rt.BackendRouter::default()
  let spmv_good = good_router.route_spmv(correct_ref, a, x).unwrap()
  assert_true(!spmv_good.info.fallback_used)
  assert_eq(spmv_good.info.used, "correct_test_backend")
  assert_true(spmv_good.info.consistent)
  let sym_good = good_router.route_spgemm_symbolic(correct_ref, a, b).unwrap()
  assert_true(!sym_good.info.fallback_used)
  assert_eq(sym_good.info.used, "correct_test_backend")
  let num_good = good_router.route_spgemm_numeric(correct_ref, a, b).unwrap()
  assert_true(!num_good.info.fallback_used)
  assert_eq(num_good.value.values.length(), 4)
  let dot_good = good_router.route_dot(correct_ref, x, y).unwrap()
  assert_true(!dot_good.info.fallback_used)
  assert_eq(dot_good.value, @a1rt.adapter_dot(x, y).unwrap())
  let axpy_good = good_router.route_axpy(correct_ref, 2.0, x, y).unwrap()
  assert_true(!axpy_good.info.fallback_used)
  assert_eq(axpy_good.value.length(), 2)
  let norm_good = good_router.route_norm2(correct_ref, x).unwrap()
  assert_true(!norm_good.info.fallback_used)
  assert_eq(norm_good.value, @a1rt.adapter_norm2(x).unwrap())
}

///|
test "A1 BackendRouter detects mismatch/error and falls back to Portable" {
  let a = @core.from_dense([[2.0, 1.0], [0.0, 3.0]], 0.0)
  let b = @core.from_dense([[1.0, 0.0], [2.0, 4.0]], 0.0)
  let x : Array[Double] = [1.5, -2.0]
  let y : Array[Double] = [0.5, 3.0]
  let expected_spmv = @core.spmv(a, x).unwrap()
  let expected_sym = @a1rt.adapter_spgemm_symbolic(a, b).unwrap()
  let expected_num = @ops.matmul(a, b).unwrap()
  let expected_dot = @a1rt.adapter_dot(x, y).unwrap()
  let expected_axpy = @a1rt.adapter_axpy(2.0, x, y).unwrap()
  let expected_norm = @a1rt.adapter_norm2(x).unwrap()
  let faulty = A1FaultyBackend::new(false)
  let faulty_ref : &@a1rt.ComputeBackend = faulty as &@a1rt.ComputeBackend
  let router = @a1rt.BackendRouter::default()
  let spmv_mismatch = router.route_spmv(faulty_ref, a, x).unwrap()
  assert_true(spmv_mismatch.info.fallback_used)
  assert_true(spmv_mismatch.info.consistency_checked)
  assert_true(!spmv_mismatch.info.consistent)
  assert_true(spmv_mismatch.info.fallback_reason.contains("inconsistent"))
  assert_eq(spmv_mismatch.info.used, "portable_scalar")
  a1_assert_close_vec(
    spmv_mismatch.value,
    expected_spmv,
    1.0e-12,
    "mismatch fallback spmv",
  )
  assert_eq(router.mismatch_count(), 1L)
  assert_eq(router.fallback_calls(), 1L)
  let sym_mismatch = router.route_spgemm_symbolic(faulty_ref, a, b).unwrap()
  assert_true(sym_mismatch.info.fallback_used)
  assert_true(!sym_mismatch.info.consistent)
  assert_eq(sym_mismatch.value.nnz, expected_sym.nnz)
  let num_mismatch = router.route_spgemm_numeric(faulty_ref, a, b).unwrap()
  assert_true(num_mismatch.info.fallback_used)
  assert_true(!num_mismatch.info.consistent)
  assert_eq(
    @core.to_dense(num_mismatch.value, 0.0),
    @core.to_dense(expected_num, 0.0),
  )
  let dot_mismatch = router.route_dot(faulty_ref, x, y).unwrap()
  assert_true(dot_mismatch.info.fallback_used)
  assert_true(!dot_mismatch.info.consistent)
  assert_eq(dot_mismatch.value, expected_dot)
  let axpy_mismatch = router.route_axpy(faulty_ref, 2.0, x, y).unwrap()
  assert_true(axpy_mismatch.info.fallback_used)
  assert_true(!axpy_mismatch.info.consistent)
  a1_assert_close_vec(
    axpy_mismatch.value,
    expected_axpy,
    1.0e-12,
    "mismatch fallback axpy",
  )
  let norm_mismatch = router.route_norm2(faulty_ref, x).unwrap()
  assert_true(norm_mismatch.info.fallback_used)
  assert_true(!norm_mismatch.info.consistent)
  assert_true((norm_mismatch.value - expected_norm).abs() < 1.0e-12)
  assert_eq(router.mismatch_count(), 6L)
  // Candidate that raises errors triggers error-reported fallback.
  let failing = A1FaultyBackend::new(true)
  let failing_ref : &@a1rt.ComputeBackend = failing as &@a1rt.ComputeBackend
  let error_route = router.route_spmv(failing_ref, a, x).unwrap()
  assert_true(error_route.info.fallback_used)
  assert_true(error_route.info.fallback_reason.contains("candidate error"))
  a1_assert_close_vec(
    error_route.value,
    expected_spmv,
    1.0e-12,
    "error fallback spmv",
  )
  // CoreSimdBackend only supports SpMV; other routed ops report unsupported.
  let simd_backend = @a1rt.CoreSimdBackend::new()
  let simd_ref : &@a1rt.ComputeBackend = simd_backend as &@a1rt.ComputeBackend
  assert_true(@a1rt.ComputeBackend::supports(simd_backend, @a1rt.Spmv))
  assert_true(!@a1rt.ComputeBackend::supports(simd_backend, @a1rt.Dot))
  let unsupported = router.route_dot(simd_ref, x, y).unwrap()
  assert_true(unsupported.info.fallback_used)
  assert_true(unsupported.info.fallback_reason.contains("does not support"))
  assert_eq(unsupported.value, expected_dot)
  let unsupported_sym = router.route_spgemm_symbolic(simd_ref, a, b).unwrap()
  assert_true(unsupported_sym.info.fallback_used)
  let unsupported_num = router.route_spgemm_numeric(simd_ref, a, b).unwrap()
  assert_true(unsupported_num.info.fallback_used)
  let unsupported_axpy = router.route_axpy(simd_ref, 1.0, x, y).unwrap()
  assert_true(unsupported_axpy.info.fallback_used)
  let unsupported_norm = router.route_norm2(simd_ref, x).unwrap()
  assert_true(unsupported_norm.info.fallback_used)
}

///|
test "A1 root facade reexports runtime APIs and legacy adapters stay compatible" {
  let pool = @root.BufferPool::default()
  let lease = pool.acquire(4).unwrap()
  assert_true(lease.capacity() >= 4)
  lease.release().unwrap()
  let workspace = @root.Workspace::new()
  let pcg_ws = workspace.prepare_pcg(3).unwrap()
  assert_true(pcg_ws.r.length() >= 3)
  let a = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let x : Array[Double] = [1.0, 2.0]
  let view = @root.SparseMatrixView::from_csr(a)
  let view_y = view.spmv(x).unwrap()
  let legacy_y = @root.spmv(a, x).unwrap()
  a1_assert_close_vec(view_y, legacy_y, 1.0e-12, "root facade view spmv")
  let adapter_y = @root.adapter_spmv_csr(a, x).unwrap()
  a1_assert_close_vec(adapter_y, legacy_y, 1.0e-12, "root adapter spmv")
  let plan = @root.SymbolicPlan::new()
  let pattern = plan
    .spgemm_pattern(a, @core.from_dense([[1.0], [2.0]], 0.0))
    .unwrap()
  assert_eq(pattern.cols, 1)
  let caps = @root.probe_backend_capabilities()
  assert_true(caps.target.length() > 0)
  let backend = @root.PortableScalarBackend::new()
  let routed = @root.adapter_dot(x, x).unwrap()
  assert_eq(routed, 5.0)
  let solver = @root.adapter_pcg_solve(a, [5.0, 7.0], 1.0e-10, 50).unwrap()
  let legacy_solver = @root.pcg_solve_typed(a, [5.0, 7.0], 1.0e-10, 50).unwrap()
  a1_assert_close_vec(solver, legacy_solver, 1.0e-12, "root PCG adapter")
  let gmres = @root.adapter_gmres_solve(a, [5.0, 7.0], 2, 1.0e-10, 50).unwrap()
  let legacy_gmres = @root.gmres_solve(a, [5.0, 7.0], 2, 1.0e-10, 50).unwrap()
  a1_assert_close_vec(gmres, legacy_gmres, 1.0e-12, "root GMRES adapter")
  let bicg = @root.adapter_bicgstab_solve(a, [5.0, 7.0], 1.0e-10, 50).unwrap()
  let legacy_bicg = @root.bicgstab_solve(a, [5.0, 7.0], 1.0e-10, 50).unwrap()
  a1_assert_close_vec(bicg, legacy_bicg, 1.0e-10, "root BiCGSTAB adapter")
  let fgmres = @root.adapter_fgmres_solve(a, [5.0, 7.0], 2, 1.0e-10, 50).unwrap()
  let legacy_fgmres = @root.fgmres_solve(a, [5.0, 7.0], 2, 1.0e-10, 50).unwrap()
  a1_assert_close_vec(fgmres, legacy_fgmres, 1.0e-12, "root FGMRES adapter")
  let _ = backend
}
