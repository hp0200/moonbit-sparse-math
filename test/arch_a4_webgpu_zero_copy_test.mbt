///|
fn a4_tridiag(n : Int32) -> @root.SparseMatrix[Double] {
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
fn a4_vec(n : Int32, seed : Int32) -> Array[Double] {
  let out = Array::make(n, 0.0)
  for i = 0; i < n; i = i + 1 {
    out[i] = ((i * 5 + seed) % 9 - 4).to_double() * 0.5
  }
  out
}

///|
fn a4_assert_close(
  actual : Double,
  expected : Double,
  tolerance : Double,
  label : String,
) -> Unit raise {
  if !actual.is_nan() && !actual.is_inf() {
    let scale = if expected.abs() > 1.0 { expected.abs() } else { 1.0 }
    if (actual - expected).abs() <= tolerance * scale {
      return
    }
  }
  fail("\{label}: actual=\{actual} expected=\{expected} tolerance=\{tolerance}")
}

///|
fn a4_assert_vec_close(
  actual : Array[Double],
  expected : Array[Double],
  tolerance : Double,
  label : String,
) -> Unit raise {
  if actual.length() != expected.length() {
    fail("\{label}: length \{actual.length()} != \{expected.length()}")
  }
  for i = 0; i < actual.length(); i = i + 1 {
    a4_assert_close(actual[i], expected[i], tolerance, "\{label}[\{i}]")
  }
}

///|
fn a4_dense_from_view(view : @root.ZeroCopyCsrView) -> Array[Array[Double]] {
  let rows = @root.zero_copy_csr_rows(view)
  let cols = @root.zero_copy_csr_cols(view)
  let dense : Array[Array[Double]] = []
  for r = 0; r < rows; r = r + 1 {
    let row = Array::make(cols, 0.0)
    let start = @root.zero_copy_csr_row_ptr(view, r).unwrap()
    let end = @root.zero_copy_csr_row_ptr(view, r + 1).unwrap()
    for p = start; p < end; p = p + 1 {
      let c = @root.zero_copy_csr_col(view, p).unwrap()
      let v = @root.zero_copy_csr_value(view, p).unwrap()
      row[c] = row[c] + v
    }
    dense.push(row)
  }
  dense
}

///|
fn a4_assert_dense_close(
  actual : Array[Array[Double]],
  expected : Array[Array[Double]],
  tolerance : Double,
  label : String,
) -> Unit raise {
  if actual.length() != expected.length() {
    fail("\{label}: dense rows mismatch")
  }
  for r = 0; r < actual.length(); r = r + 1 {
    a4_assert_vec_close(actual[r], expected[r], tolerance, "\{label}[row=\{r}]")
  }
}

///|
fn a4_split_chunks(text : String, pattern : Array[Int32]) -> Array[String] {
  let chunks : Array[String] = []
  let mut pos = 0
  let mut pindex = 0
  while pos < text.length() {
    let size = pattern[pindex % pattern.length()]
    let end = if pos + size < text.length() {
      pos + size
    } else {
      text.length()
    }
    chunks.push(text[pos:end].to_owned())
    pos = end
    pindex = pindex + 1
  }
  chunks
}

///|
fn a4_csr_to_mtx_text(
  csr : @root.SparseMatrix[Double],
  symmetric_header : Bool,
) -> String {
  let rows = csr.row_ptr.length() - 1
  let builder = StringBuilder()
  if symmetric_header {
    builder.write_string("%%MatrixMarket matrix coordinate real symmetric\n")
  } else {
    builder.write_string("%%MatrixMarket matrix coordinate real general\n")
  }
  builder.write_string("% comment line\n")
  builder.write_string("\{rows} \{csr.cols} \{csr.values.length()}\n")
  for row = 0; row < rows; row = row + 1 {
    for p = csr.row_ptr[row]; p < csr.row_ptr[row + 1]; p = p + 1 {
      builder.write_string(
        "\{row + 1} \{csr.col_indices[p] + 1} \{csr.values[p]}\n",
      )
    }
  }
  builder.to_string()
}

///|
test "A4 WebGPU WGSL buffer layout dispatch and readback plans" {
  let spmv = @root.webgpu_plan_spmv(10, 8, 20, workgroup_size=4).unwrap()
  assert_eq(spmv.operation, @root.WebGpuOperation::WebGpuSpmvCsr)
  assert_eq(spmv.plan_name, "spmv_csr_f32")
  assert_eq(spmv.stages.length(), 1)
  assert_eq(spmv.stages[0].dispatch.workgroups_x, 3)
  assert_eq(spmv.stages[0].dispatch.threads_launched, 12L)
  assert_true(spmv.stages[0].wgsl.contains("@group(0) @binding(0)"))
  assert_true(spmv.stages[0].wgsl.contains("row_ptr[row]"))
  assert_true(spmv.stages[0].wgsl.contains("@workgroup_size(4)"))
  match spmv.layout.binding("row_ptr") {
    Some(binding) => {
      assert_eq(binding.element_type, "u32")
      assert_eq(binding.element_count, 11)
      assert_eq(binding.byte_size, 44L)
    }
    None => fail("row_ptr binding missing")
  }
  match spmv.layout.binding("y") {
    Some(binding) => assert_true(!binding.read_only)
    None => fail("y binding missing")
  }
  assert_eq(spmv.layout.alignment_bytes, 4)
  assert_true(spmv.layout.total_bytes > 0L)
  let dot = @root.webgpu_plan_dot(100, workgroup_size=8, max_chunks=3).unwrap()
  assert_eq(dot.stages.length(), 2)
  assert_eq(dot.stages[0].dispatch.workgroups_x, 3)
  assert_eq(dot.stages[1].dispatch.workgroups_x, 1)
  assert_true(dot.scalar_result)
  assert_true(dot.stages[0].wgsl.contains("wg_tmp"))
  assert_true(dot.stages[0].wgsl.contains("partials[wid.x]"))
  assert_true(dot.stages[1].wgsl.contains("@binding(2)"))
  let norm2 = @root.webgpu_plan_norm2(64, workgroup_size=16).unwrap()
  assert_eq(norm2.stages.length(), 2)
  assert_true(norm2.stages[1].wgsl.contains("sqrt(wg_tmp[0])"))
  assert_eq(norm2.stages[0].dispatch.workgroups_x, 4)
  let axpy = @root.webgpu_plan_axpy(15, workgroup_size=8).unwrap()
  assert_eq(axpy.stages[0].dispatch.workgroups_x, 2)
  assert_true(axpy.stages[0].wgsl.contains("alpha_buf[0]"))
  match axpy.layout.binding("alpha") {
    Some(binding) => assert_eq(binding.byte_size, 4L)
    None => fail("alpha binding missing")
  }
  let jacobi = @root.webgpu_plan_preconditioner_apply(
    @root.PreconditionerKind::Jacobi,
    32,
    96,
    workgroup_size=16,
  ).unwrap()
  assert_true(jacobi.supported)
  assert_true(jacobi.requires_diagonal)
  assert_eq(jacobi.polynomial_degree, 0)
  let poly = @root.webgpu_plan_preconditioner_apply(
    @root.PreconditionerKind::Polynomial,
    32,
    96,
    degree=3,
    workgroup_size=16,
  ).unwrap()
  assert_true(poly.supported)
  assert_eq(poly.polynomial_degree, 3)
  match poly.kernel_plan {
    Some(plan) => {
      assert_eq(plan.stages.length(), 2)
      assert_eq(plan.stages[1].repeat_count, 3)
      assert_true(plan.stages[0].wgsl.contains("acc[i] = omega_buf[0] * v"))
      assert_true(
        plan.stages[1].wgsl.contains("acc[row] = acc[row] + omega * next_val"),
      )
    }
    None => fail("polynomial kernel plan missing")
  }
  let ilu = @root.webgpu_plan_preconditioner_apply(
    @root.PreconditionerKind::ILU0,
    32,
    96,
  ).unwrap()
  assert_true(!ilu.supported)
  assert_true(ilu.reason.contains("unsupported"))
  assert_true(ilu.reason.contains("falls back to Portable"))
  match ilu.kernel_plan {
    None => ()
    Some(_) => fail("unsupported preconditioner produced a kernel plan")
  }
  for
    kind in [
      @root.PreconditionerKind::IC0,
      @root.PreconditionerKind::SSOR,
      @root.PreconditionerKind::ILUT,
      @root.PreconditionerKind::BlockJacobi,
    ] {
    let plan = @root.webgpu_plan_preconditioner_apply(kind, 32, 96).unwrap()
    assert_true(!plan.supported)
  }
  match @root.webgpu_plan_spmv(-1, 4, 4) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("negative rows accepted")
  }
  match @root.webgpu_plan_axpy(4, workgroup_size=3) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("non power-of-two workgroup accepted")
  }
  match @root.webgpu_plan_dot(0) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("zero-size dot plan accepted")
  }
  match
    @root.webgpu_plan_preconditioner_apply(
      @root.PreconditionerKind::Polynomial,
      8,
      16,
      degree=0,
    ) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("degree zero polynomial plan accepted")
  }
  let ok = @root.webgpu_compare_vectors(
    [1.0, 2.0, -3.0],
    [1.0 + 1.0e-6, 2.0 - 2.0e-6, -3.000001],
    1.0e-4,
  ).unwrap()
  assert_true(ok.consistent)
  assert_eq(ok.elements_checked, 3)
  assert_true(!ok.non_finite)
  let bad = @root.webgpu_compare_vectors([1.0, 2.0], [1.0, 2.5], 1.0e-4).unwrap()
  assert_true(!bad.consistent)
  assert_true(bad.max_relative_error > 0.1)
  let nan_check = @root.webgpu_compare_vectors(
    [1.0],
    [@double.not_a_number],
    1.0e-4,
  ).unwrap()
  assert_true(!nan_check.consistent)
  assert_true(nan_check.non_finite)
  match @root.webgpu_compare_vectors([1.0], [1.0, 2.0], 1.0e-4) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("mismatched vector lengths accepted")
  }
  let scalar = @root.webgpu_compare_scalars(4.0, 4.00001, 1.0e-4).unwrap()
  assert_true(scalar.consistent)
}

///|
async test "A4 WebGPU capability probe fallback and preconditioner routing" {
  let caps = @root.probe_webgpu_capabilities()
  if caps.available {
    assert_true(caps.navigator_gpu_present)
    assert_true(caps.adapter_available)
    assert_true(caps.device_available)
    assert_true(caps.reason.length() > 0)
  } else {
    assert_true(caps.reason.length() > 0)
  }
  let matrix = a4_tridiag(8)
  let x = a4_vec(8, 1)
  let y = a4_vec(8, 2)
  let portable_spmv = @root.spmv(matrix, x).unwrap()
  let config = @root.WebGpuOffloadConfig::default()
    .with_thresholds(100000, 100000)
    .with_prefer_webgpu(true)
  let backend = @root.WebGpuBackend::with_config(config)
  let spmv = backend.spmv(matrix, x).unwrap()
  assert_true(spmv.info.fallback_used)
  assert_true(!spmv.info.device_used)
  assert_eq(spmv.info.backend_used, "portable_scalar")
  assert_true(spmv.info.fallback_reason.length() > 0)
  a4_assert_vec_close(
    spmv.value,
    portable_spmv,
    1.0e-12,
    "webgpu spmv fallback",
  )
  let dot = backend.dot(x, y).unwrap()
  assert_true(dot.info.fallback_used)
  a4_assert_close(
    dot.value,
    @root.kernel_dot(x, y),
    1.0e-12,
    "webgpu dot fallback",
  )
  let norm2 = backend.norm2(x).unwrap()
  assert_true(norm2.info.fallback_used)
  a4_assert_close(
    norm2.value,
    @root.kernel_norm2(x),
    1.0e-12,
    "webgpu norm2 fallback",
  )
  let axpy = backend.axpy(0.5, x, y).unwrap()
  assert_true(axpy.info.fallback_used)
  let expected_axpy = @root.adapter_axpy(0.5, x, y).unwrap()
  a4_assert_vec_close(
    axpy.value,
    expected_axpy,
    1.0e-12,
    "webgpu axpy fallback",
  )
  let auto = @root.AutoPreconditionerConfig::default()
  let ilu = backend
    .preconditioner_apply(matrix, @root.PreconditionerKind::ILU0, x, auto)
    .unwrap()
  assert_true(ilu.info.fallback_used)
  assert_true(ilu.info.fallback_reason.contains("unsupported"))
  let jacobi = backend
    .preconditioner_apply(matrix, @root.PreconditionerKind::Jacobi, x, auto)
    .unwrap()
  assert_true(jacobi.info.fallback_used)
  assert_true(jacobi.info.fallback_reason.contains("threshold"))
  let disabled = @root.WebGpuBackend::with_config(
    @root.WebGpuOffloadConfig::default().with_prefer_webgpu(false),
  )
  let off = disabled.spmv(matrix, x).unwrap()
  assert_true(off.info.fallback_used)
  assert_true(off.info.fallback_reason.contains("disabled"))
  let stats = backend.stats()
  assert_eq(stats.calls, 6L)
  assert_true(stats.fallback_calls >= 6L)
  assert_eq(stats.device_calls, 0L)
  // If a host provides a real WebGPU adapter, exercise the device path too.
  if caps.available {
    let gpu_cfg = @root.WebGpuOffloadConfig::default()
      .with_thresholds(16, 16)
      .with_workgroup_size(32)
      .with_tolerance(1.0e-4)
    let gpu_backend = @root.WebGpuBackend::with_config(gpu_cfg)
    let big = a4_tridiag(128)
    let vec = a4_vec(128, 3)
    let out = gpu_backend.spmv(big, vec).unwrap()
    if out.info.device_used {
      assert_eq(out.info.backend_used, "webgpu")
      assert_true(out.info.dispatched)
      assert_true(out.info.consistency_checked)
      assert_true(out.info.consistent)
      assert_true(out.info.fallback_reason == "")
    }
  }
}

///|
test "A4 streaming MatrixMarket chunk parser uses Workspace and merges duplicates" {
  let workspace = @root.Workspace::new()
  let engine = @root.ZeroCopyPipelineEngine::with_workspace(workspace)
  let text =
    #|%%MatrixMarket matrix coordinate real general
    #|% split across arbitrary chunks
    #|4 5 5
    #|1 1 2.0
    #|1 1 3.0
    #|2 3 -4.5
    #|4 5 6.0
    #|3 2 1.25
  let chunks = a4_split_chunks(text, [1, 3, 2, 7, 5])
  let parsed = engine.import_mtx_chunks(chunks).unwrap()
  assert_eq(parsed.report.format, "matrix_market")
  assert_eq(parsed.report.chunks_processed, chunks.length())
  assert_eq(parsed.report.rows, 4)
  assert_eq(parsed.report.cols, 5)
  assert_eq(parsed.report.raw_nnz, 5)
  assert_eq(parsed.report.nnz, 4)
  assert_eq(parsed.report.text_concatenation_copy_count, 0)
  assert_eq(parsed.report.parser_materialization_count, 1)
  assert_true(parsed.report.zero_copy_view)
  assert_true(parsed.report.bounds_validated)
  assert_true(parsed.report.finite_validated)
  assert_true(parsed.report.aligned_allocations_delta >= 1L)
  assert_eq(@root.zero_copy_csr_nnz(parsed.view), 4)
  let dense = a4_dense_from_view(parsed.view)
  a4_assert_vec_close(dense[0], [5.0, 0.0, 0.0, 0.0, 0.0], 1.0e-12, "mtx row0")
  a4_assert_vec_close(dense[1], [0.0, 0.0, -4.5, 0.0, 0.0], 1.0e-12, "mtx row1")
  a4_assert_vec_close(dense[2], [0.0, 1.25, 0.0, 0.0, 0.0], 1.0e-12, "mtx row2")
  a4_assert_vec_close(dense[3], [0.0, 0.0, 0.0, 0.0, 6.0], 1.0e-12, "mtx row3")
  let vec = [1.0, 2.0, 3.0, 4.0, 5.0]
  let out = Array::make(4, 0.0)
  let x_import = engine.import_vector_managed(vec).unwrap()
  let out_import = engine.import_vector_managed(out).unwrap()
  let spmv_report = engine
    .spmv(
      parsed.view,
      x_import.vector,
      out_import.vector,
      x_report=Some(x_import.report),
    )
    .unwrap()
  let expected = @root.adapter_spmv_csr(
    @root.SparseMatrix::{
      values: [5.0, -4.5, 1.25, 6.0],
      col_indices: [0, 2, 1, 4],
      row_ptr: [0, 1, 2, 3, 4],
      cols: 5,
    },
    vec,
  ).unwrap()
  a4_assert_vec_close(out, expected, 1.0e-12, "streaming spmv")
  assert_eq(spmv_report.total_copy_count, 0)
  assert_true(spmv_report.zero_copy_achieved)
  assert_true(spmv_report.within_copy_budget(0))
  // Repeat parse reuses Workspace int slots and aligned value block.
  let parsed2 = engine.import_mtx_chunks(chunks).unwrap()
  assert_eq(parsed2.report.nnz, 4)
  assert_eq(parsed2.report.aligned_allocations_delta, 0L)
  assert_true(parsed2.report.workspace_reuse_hits_delta > 0L)
  // Symmetric header expands off-diagonal entries.
  let sym_text =
    #|%%MatrixMarket matrix coordinate real symmetric
    #|3 3 3
    #|1 1 4
    #|2 2 5
    #|1 2 -1
  let sym_chunks = a4_split_chunks(sym_text, [2, 1, 4])
  let sym = engine.import_mtx_chunks(sym_chunks).unwrap()
  let sym_dense = a4_dense_from_view(sym.view)
  a4_assert_vec_close(sym_dense[0], [4.0, -1.0, 0.0], 1.0e-12, "sym row0")
  a4_assert_vec_close(sym_dense[1], [-1.0, 5.0, 0.0], 1.0e-12, "sym row1")
  a4_assert_vec_close(sym_dense[2], [0.0, 0.0, 0.0], 1.0e-12, "sym row2")
  assert_eq(sym.report.raw_nnz, 4)
  assert_eq(sym.report.nnz, 4)
  // Rectangular with trailing empty columns and zero nnz.
  let rect_text =
    #|%%MatrixMarket matrix coordinate real general
    #|3 4 0
  let rect = engine.import_mtx_chunks([rect_text]).unwrap()
  assert_eq(rect.report.rows, 3)
  assert_eq(rect.report.cols, 4)
  assert_eq(rect.report.nnz, 0)
  let rect_dense = a4_dense_from_view(rect.view)
  a4_assert_vec_close(rect_dense[0], [0.0, 0.0, 0.0, 0.0], 1.0e-12, "rect0")
  // Malformed and non-finite inputs.
  match
    engine.import_mtx_chunks([
      "%%MatrixMarket matrix coordinate real general\n2 2 1\n1 3 1.0\n",
    ]) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("out-of-range MTX column accepted")
  }
  match
    engine.import_mtx_chunks([
      "%%MatrixMarket matrix coordinate real general\n2 2 1\n1 1 NaN\n",
    ]) {
    Err(@root.SparseError::NumericalBreakdown) => ()
    _ => fail("non-finite MTX value accepted")
  }
  match
    engine.import_mtx_chunks([
      "%%MatrixMarket matrix coordinate real general\n2 2 1\n1 1 not_a_number\n",
    ]) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("malformed MTX value accepted")
  }
  match engine.import_mtx_chunks([]) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("empty MTX chunks accepted")
  }
  match engine.import_mtx_chunks(["bad header\n1 1 0\n"]) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("bad MTX header accepted")
  }
  // Fixed-seed random matrix roundtrip through MTX chunks.
  let random = @root.random_sparse_matrix_with_density(12, 9, 0.35, 4242).unwrap()
  let mtx_text = a4_csr_to_mtx_text(random, false)
  let random_chunks = a4_split_chunks(mtx_text, [3, 11, 2, 17])
  let random_parsed = engine.import_mtx_chunks(random_chunks).unwrap()
  a4_assert_dense_close(
    a4_dense_from_view(random_parsed.view),
    @root.to_dense(random, 0.0),
    1.0e-12,
    "random mtx streaming",
  )
}

///|
test "A4 streaming CSV chunks boundary validation and Workspace reuse" {
  let workspace = @root.Workspace::new()
  let engine = @root.ZeroCopyPipelineEngine::with_workspace(workspace)
  let csv =
    #|# comment
    #|1.0,0.0,2.5,0.0
    #|0.0,3.0,0.0,0.0
    #|0.0,0.0,0.0,4.0
  let chunks = a4_split_chunks(csv, [2, 5, 3])
  let parsed = engine.import_csv_chunks(chunks).unwrap()
  assert_eq(parsed.report.format, "csv")
  assert_eq(parsed.report.rows, 3)
  assert_eq(parsed.report.cols, 4)
  assert_eq(parsed.report.nnz, 4)
  assert_eq(parsed.report.parser_materialization_count, 1)
  assert_eq(parsed.report.text_concatenation_copy_count, 0)
  assert_true(parsed.report.zero_copy_view)
  let dense = a4_dense_from_view(parsed.view)
  a4_assert_vec_close(dense[0], [1.0, 0.0, 2.5, 0.0], 1.0e-12, "csv row0")
  a4_assert_vec_close(dense[1], [0.0, 3.0, 0.0, 0.0], 1.0e-12, "csv row1")
  a4_assert_vec_close(dense[2], [0.0, 0.0, 0.0, 4.0], 1.0e-12, "csv row2")
  // Trailing empty column preserved as explicit cols=3.
  let trailing = engine.import_csv_chunks(["1,0,\n0,2,\n"]).unwrap()
  assert_eq(trailing.report.cols, 3)
  assert_eq(trailing.report.rows, 2)
  let trailing_dense = a4_dense_from_view(trailing.view)
  a4_assert_vec_close(trailing_dense[0], [1.0, 0.0, 0.0], 1.0e-12, "trailing0")
  a4_assert_vec_close(trailing_dense[1], [0.0, 2.0, 0.0], 1.0e-12, "trailing1")
  // Empty row between non-empty rows.
  let sparse_rows = engine.import_csv_chunks(["0,0\n1,0\n0,0\n0,2\n"]).unwrap()
  let sr_dense = a4_dense_from_view(sparse_rows.view)
  a4_assert_vec_close(sr_dense[0], [0.0, 0.0], 1.0e-12, "sparse row0")
  a4_assert_vec_close(sr_dense[1], [1.0, 0.0], 1.0e-12, "sparse row1")
  a4_assert_vec_close(sr_dense[2], [0.0, 0.0], 1.0e-12, "sparse row2")
  a4_assert_vec_close(sr_dense[3], [0.0, 2.0], 1.0e-12, "sparse row3")
  let parsed2 = engine.import_csv_chunks(chunks).unwrap()
  assert_eq(parsed2.report.aligned_allocations_delta, 0L)
  assert_true(parsed2.report.workspace_reuse_hits_delta > 0L)
  // Ragged / non-finite / empty errors preserved across chunks.
  match engine.import_csv_chunks(["1,2\n3\n"]) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("ragged CSV accepted")
  }
  match engine.import_csv_chunks(["1,NaN\n"]) {
    Err(@root.SparseError::NumericalBreakdown) => ()
    _ => fail("NaN CSV accepted")
  }
  match engine.import_csv_chunks(["1,Inf\n"]) {
    Err(@root.SparseError::NumericalBreakdown) => ()
    _ => fail("Inf CSV accepted")
  }
  match engine.import_csv_chunks(["# only comment\n"]) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("empty CSV accepted")
  }
  match engine.import_csv_chunks(["1;2\n3;4\n"]) {
    Ok(value) => {
      assert_eq(value.report.cols, 2)
      assert_eq(value.report.nnz, 4)
    }
    Err(_) => fail("semicolon CSV chunk parsing failed")
  }
  let random = @root.random_sparse_matrix_with_density(8, 6, 0.4, 99).unwrap()
  let dense_random = @root.to_dense(random, 0.0)
  let builder = StringBuilder()
  for row in dense_random {
    for col = 0; col < row.length(); col = col + 1 {
      if col > 0 {
        builder.write_string(",")
      }
      builder.write_string(row[col].to_string())
    }
    builder.write_string("\n")
  }
  let csv_chunks = a4_split_chunks(builder.to_string(), [4, 9, 1])
  let csv_parsed = engine.import_csv_chunks(csv_chunks).unwrap()
  a4_assert_dense_close(
    a4_dense_from_view(csv_parsed.view),
    dense_random,
    1.0e-12,
    "random csv streaming",
  )
}

///|
#cfg(any(target="native", target="wasm"))
test "A4 streaming file reader parses real Matrix Market file in chunks" {
  let workspace = @root.Workspace::new()
  let engine = @root.ZeroCopyPipelineEngine::with_workspace(workspace)
  let path = "test_data/bcsstk01.mtx"
  let parsed = engine.import_mtx_file(path, chunk_bytes=37).unwrap()
  assert_true(parsed.report.chunks_processed > 1)
  let reference = @root.read_mtx(path).unwrap()
  let rows = reference.row_ptr.length() - 1
  assert_eq(parsed.report.rows, rows)
  assert_eq(parsed.report.cols, reference.cols)
  assert_eq(parsed.report.nnz, reference.values.length())
  a4_assert_dense_close(
    a4_dense_from_view(parsed.view),
    @root.to_dense(reference, 0.0),
    1.0e-12,
    "file streaming bcsstk01",
  )
}

///|
test "A4 managed zero-copy pipeline copies peak memory gate and PCG solve" {
  let engine = @root.ZeroCopyPipelineEngine::new()
  let matrix = a4_tridiag(16)
  let x = a4_vec(16, 1)
  let y = a4_vec(16, 2)
  let out = Array::make(16, 0.0)
  let csr_import = engine.import_csr_managed(matrix).unwrap()
  let x_import = engine.import_vector_managed(x).unwrap()
  let y_import = engine.import_vector_managed(y).unwrap()
  let out_import = engine.import_vector_managed(out).unwrap()
  assert_eq(csr_import.report.copy_count, 0)
  assert_true(csr_import.report.zero_copy_achieved)
  assert_eq(x_import.report.copy_count, 0)
  assert_true(x_import.report.zero_copy_achieved)
  let spmv_report = engine
    .spmv(
      csr_import.view,
      x_import.vector,
      out_import.vector,
      csr_report=Some(csr_import.report),
      x_report=Some(x_import.report),
    )
    .unwrap()
  let expected_spmv = @root.spmv(matrix, x).unwrap()
  a4_assert_vec_close(out, expected_spmv, 1.0e-12, "managed spmv")
  assert_eq(spmv_report.total_copy_count, 0)
  assert_true(spmv_report.zero_copy_achieved)
  assert_true(spmv_report.within_copy_budget(0))
  assert_eq(spmv_report.peak_bytes, 0L)
  let dot_report = engine.dot(x_import.vector, y_import.vector).unwrap()
  a4_assert_close(
    dot_report.value,
    @root.kernel_dot(x, y),
    1.0e-12,
    "managed dot",
  )
  assert_eq(dot_report.report.total_copy_count, 0)
  let norm_report = engine.norm2(x_import.vector).unwrap()
  a4_assert_close(
    norm_report.value,
    @root.kernel_norm2(x),
    1.0e-12,
    "managed norm2",
  )
  let axpy_out = Array::make(16, 0.0)
  let axpy_import = engine.import_vector_managed(axpy_out).unwrap()
  let axpy_report = engine
    .axpy(0.25, x_import.vector, y_import.vector, axpy_import.vector)
    .unwrap()
  let expected_axpy = @root.adapter_axpy(0.25, x, y).unwrap()
  a4_assert_vec_close(axpy_out, expected_axpy, 1.0e-12, "managed axpy")
  assert_eq(axpy_report.total_copy_count, 0)
  assert_true(axpy_report.zero_copy_achieved)
  // PCG solve over imported views writes solution once.
  let b = a4_vec(16, 4)
  let solution = Array::make(16, 0.0)
  let b_import = engine.import_vector_managed(b).unwrap()
  let sol_import = engine.import_vector_managed(solution).unwrap()
  let solved = engine
    .solve_pcg(
      csr_import.view,
      b_import.vector,
      sol_import.vector,
      1.0e-10,
      300,
      csr_report=Some(csr_import.report),
      b_report=Some(b_import.report),
    )
    .unwrap()
  assert_true(solved.converged)
  assert_true(solved.iterations > 0)
  assert_true(solved.final_residual_norm <= 1.0e-10)
  assert_eq(solved.report.csr_copy_count, 0)
  assert_eq(solved.report.input_copy_count, 0)
  assert_eq(solved.report.output_copy_count, 1)
  assert_eq(solved.report.total_copy_count, 1)
  assert_true(!solved.report.zero_copy_achieved)
  assert_true(solved.report.within_copy_budget(1))
  assert_true(!solved.report.within_copy_budget(0))
  assert_true(solved.report.peak_bytes > 0L)
  assert_true(solved.report.within_peak_budget(solved.report.peak_bytes))
  let residual = @root.spmv(matrix, solution).unwrap()
  for i = 0; i < 16; i = i + 1 {
    residual[i] = b[i] - residual[i]
  }
  assert_true(@root.kernel_norm2(residual) <= 1.0e-8)
  // Malformed / non-finite imports rejected.
  match engine.import_vector_managed([1.0, @double.not_a_number]) {
    Err(@root.SparseError::NumericalBreakdown) => ()
    _ => fail("non-finite managed vector accepted")
  }
  match
    engine.import_csr_managed(@root.SparseMatrix::{
      values: [1.0],
      col_indices: [3],
      row_ptr: [0, 1],
      cols: 2,
    }) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("out-of-range CSR accepted")
  }
}

///|
test "A4 zero-copy export copy report and bounds validation" {
  let engine = @root.ZeroCopyPipelineEngine::new()
  let src = engine.import_vector_managed([1.0, 2.0, 3.0]).unwrap()
  let dst_arr = [0.0, 0.0, 0.0]
  let dst = engine.import_vector_managed(dst_arr).unwrap()
  let report = @root.zero_copy_export_vector(src.vector, dst.vector).unwrap()
  assert_eq(report.copy_count, 1)
  assert_eq(report.copied_bytes, 24L)
  assert_true(report.bounds_validated)
  assert_true(report.finite_validated)
  a4_assert_vec_close(dst_arr, [1.0, 2.0, 3.0], 1.0e-12, "export copy")
  match
    @root.zero_copy_export_vector(
      src.vector,
      engine.import_vector_managed([0.0, 0.0]).unwrap().vector,
    ) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("mismatched export lengths accepted")
  }
  match @root.zero_copy_vector_load(src.vector, 3) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("out-of-bounds vector load accepted")
  }
  match @root.zero_copy_vector_store(src.vector, 3, 1.0) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("out-of-bounds vector store accepted")
  }
}

///|
#cfg(target="native")
test "A4 native raw pointer zero-copy and aligned Workspace single-copy fallback" {
  let engine = @root.ZeroCopyPipelineEngine::new()
  let n = 16
  let input = a4_vec(n, 2)
  let raw = @root.native_raw_buffer_alloc(n.to_int64() * 8L, alignment_bytes=64).unwrap()
  for i = 0; i < n; i = i + 1 {
    match @root.zero_copy_raw_store_f64(raw.address, i, input[i]) {
      Ok(_) => ()
      Err(_) => fail("raw store failed")
    }
  }
  let imported = engine.import_vector_raw(raw.address, n).unwrap()
  assert_eq(
    imported.report.source_kind,
    @root.ZeroCopyBackingKind::NativeRawPointer,
  )
  assert_eq(imported.report.copy_count, 0)
  assert_true(imported.report.zero_copy_achieved)
  assert_eq(imported.report.copy_mode, @root.ZeroCopyCopyMode::ZeroCopyShared)
  match imported.report.alignment_mode {
    @root.AlignmentMode::AddressAligned64 => ()
    @root.AlignmentMode::LogicalChunkFallback =>
      fail("native aligned raw import reported logical fallback")
  }
  assert_true(imported.report.alignment_verified)
  assert_true(imported.report.alignment_checked)
  let norm = engine.norm2(imported.vector).unwrap()
  a4_assert_close(norm.value, @root.kernel_norm2(input), 1.0e-12, "raw norm2")
  assert_eq(norm.report.total_copy_count, 0)
  assert_true(norm.report.zero_copy_achieved)
  // Misaligned (8-byte but not 64-byte aligned) pointer copies once into Workspace.
  let raw_unaligned = @root.native_raw_buffer_alloc(
    (n + 1).to_int64() * 8L,
    alignment_bytes=64,
  ).unwrap()
  let shifted = raw_unaligned.address + 8UL
  for i = 0; i < n; i = i + 1 {
    match @root.zero_copy_raw_store_f64(shifted, i, input[i]) {
      Ok(_) => ()
      Err(_) => fail("shifted raw store failed")
    }
  }
  let fallback = engine.import_vector_raw(shifted, n).unwrap()
  assert_eq(fallback.report.copy_count, 1)
  assert_true(!fallback.report.zero_copy_achieved)
  assert_eq(
    fallback.report.copy_mode,
    @root.ZeroCopyCopyMode::SingleCopyAligned,
  )
  assert_true(fallback.report.aligned_allocations_delta >= 1L)
  assert_true(fallback.report.aligned_peak_live_bytes > 0L)
  assert_true(fallback.report.note.contains("not 64-byte aligned"))
  let norm2 = engine.norm2(fallback.vector).unwrap()
  a4_assert_close(
    norm2.value,
    @root.kernel_norm2(input),
    1.0e-12,
    "raw fallback norm2",
  )
  let dot_expected = @root.kernel_dot(input, input)
  let dot = engine.dot(fallback.vector, fallback.vector).unwrap()
  a4_assert_close(dot.value, dot_expected, 1.0e-12, "raw fallback dot")
  // Native raw CSR zero-copy and misaligned single-copy fallback.
  let matrix = a4_tridiag(8)
  let rows = 8
  let row_ptr_len = rows + 1
  let nnz = matrix.values.length()
  let rp_buf = @root.native_raw_buffer_alloc(row_ptr_len.to_int64() * 4L).unwrap()
  let col_buf = @root.native_raw_buffer_alloc(nnz.to_int64() * 4L).unwrap()
  let val_buf = @root.native_raw_buffer_alloc(nnz.to_int64() * 8L).unwrap()
  for i = 0; i < row_ptr_len; i = i + 1 {
    let _ = @root.zero_copy_raw_store_i32(rp_buf.address, i, matrix.row_ptr[i])
  }
  for i = 0; i < nnz; i = i + 1 {
    let _ = @root.zero_copy_raw_store_i32(
      col_buf.address,
      i,
      matrix.col_indices[i],
    )
    let _ = @root.zero_copy_raw_store_f64(val_buf.address, i, matrix.values[i])
  }
  let csr = engine
    .import_csr_raw(
      rp_buf.address,
      row_ptr_len,
      col_buf.address,
      nnz,
      val_buf.address,
      nnz,
      rows,
      rows,
      nnz,
    )
    .unwrap()
  assert_eq(csr.report.source_kind, @root.ZeroCopyBackingKind::NativeRawPointer)
  assert_eq(csr.report.copy_count, 0)
  assert_true(csr.report.zero_copy_achieved)
  assert_eq(
    @root.zero_copy_csr_backing_kind(csr.view),
    @root.ZeroCopyBackingKind::NativeRawPointer,
  )
  let x = a4_vec(rows, 3)
  let out_arr = Array::make(rows, 0.0)
  let x_imp = engine.import_vector_raw(raw.address, rows).unwrap()
  let out_imp = engine.import_vector_managed(out_arr).unwrap()
  let spmv = engine
    .spmv(
      csr.view,
      x_imp.vector,
      out_imp.vector,
      csr_report=Some(csr.report),
      x_report=Some(x_imp.report),
    )
    .unwrap()
  // raw holds only 16 values from previous input; use managed x instead for clarity.
  let x_managed = engine.import_vector_managed(x).unwrap()
  let out_arr2 = Array::make(rows, 0.0)
  let out_imp2 = engine.import_vector_managed(out_arr2).unwrap()
  let spmv2 = engine
    .spmv(
      csr.view,
      x_managed.vector,
      out_imp2.vector,
      csr_report=Some(csr.report),
      x_report=Some(x_managed.report),
    )
    .unwrap()
  let expected = @root.spmv(matrix, x).unwrap()
  a4_assert_vec_close(out_arr2, expected, 1.0e-12, "raw csr spmv")
  let _ = (spmv, out_imp)
  assert_eq(spmv2.total_copy_count, 0)
  assert_true(spmv2.zero_copy_achieved)
  // Misaligned values pointer copies once into Workspace staging.
  let val_unaligned = @root.native_raw_buffer_alloc((nnz + 1).to_int64() * 8L).unwrap()
  let val_shifted = val_unaligned.address + 8UL
  for i = 0; i < nnz; i = i + 1 {
    let _ = @root.zero_copy_raw_store_f64(val_shifted, i, matrix.values[i])
  }
  let csr_fallback = engine
    .import_csr_raw(
      rp_buf.address,
      row_ptr_len,
      col_buf.address,
      nnz,
      val_shifted,
      nnz,
      rows,
      rows,
      nnz,
    )
    .unwrap()
  assert_eq(csr_fallback.report.copy_count, 1)
  assert_true(!csr_fallback.report.zero_copy_achieved)
  assert_eq(
    csr_fallback.report.source_kind,
    @root.ZeroCopyBackingKind::WorkspaceStagedCopy,
  )
  let out_arr3 = Array::make(rows, 0.0)
  let out_imp3 = engine.import_vector_managed(out_arr3).unwrap()
  let spmv3 = engine
    .spmv(
      csr_fallback.view,
      x_managed.vector,
      out_imp3.vector,
      csr_report=Some(csr_fallback.report),
      x_report=Some(x_managed.report),
    )
    .unwrap()
  a4_assert_vec_close(out_arr3, expected, 1.0e-12, "raw fallback csr spmv")
  assert_eq(spmv3.total_copy_count, 1)
  assert_true(spmv3.within_copy_budget(1))
  assert_true(!spmv3.within_copy_budget(0))
  assert_true(spmv3.peak_bytes > 0L)
  assert_true(spmv3.within_peak_budget(spmv3.peak_bytes))
  // Validation errors: wrong lengths, out-of-range col, non-finite, null pointer.
  match
    engine.import_csr_raw(
      rp_buf.address,
      row_ptr_len + 1,
      col_buf.address,
      nnz,
      val_buf.address,
      nnz,
      rows,
      rows,
      nnz,
    ) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("bad raw row_ptr length accepted")
  }
  let _ = @root.zero_copy_raw_store_i32(col_buf.address, 0, 99)
  match
    engine.import_csr_raw(
      rp_buf.address,
      row_ptr_len,
      col_buf.address,
      nnz,
      val_buf.address,
      nnz,
      rows,
      rows,
      nnz,
    ) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("out-of-range raw CSR col accepted")
  }
  let _ = @root.zero_copy_raw_store_i32(
    col_buf.address,
    0,
    matrix.col_indices[0],
  )
  let _ = @root.zero_copy_raw_store_f64(
    val_buf.address,
    0,
    @double.not_a_number,
  )
  match
    engine.import_csr_raw(
      rp_buf.address,
      row_ptr_len,
      col_buf.address,
      nnz,
      val_buf.address,
      nnz,
      rows,
      rows,
      nnz,
    ) {
    Err(@root.SparseError::NumericalBreakdown) => ()
    _ => fail("non-finite raw CSR accepted")
  }
  match engine.import_vector_raw(0UL, 4) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("null raw pointer accepted")
  }
  raw.free()
  raw_unaligned.free()
  rp_buf.free()
  col_buf.free()
  val_buf.free()
  val_unaligned.free()
}

///|
#cfg(target="js")
test "A4 JS TypedArray and SharedArrayBuffer zero-copy vs single-copy fallback" {
  let engine = @root.ZeroCopyPipelineEngine::new()
  let n = 8
  let values = a4_vec(n, 1)
  // Aligned, non-shared TypedArray view.
  let bytes = @root.zero_copy_js_alloc_f64_bytes(n, shared=false, byte_offset=0).unwrap()
  for i = 0; i < n; i = i + 1 {
    let _ = @root.zero_copy_js_store_f64_element(bytes, i, values[i]).unwrap()
  }
  let aligned = engine.import_vector_bytes(bytes).unwrap()
  assert_eq(
    aligned.report.source_kind,
    @root.ZeroCopyBackingKind::JsTypedArrayBuffer,
  )
  assert_eq(aligned.report.copy_count, 0)
  assert_eq(aligned.report.copy_mode, @root.ZeroCopyCopyMode::ZeroCopyShared)
  assert_true(aligned.report.zero_copy_achieved)
  assert_true(aligned.report.alignment_checked)
  assert_true(aligned.report.alignment_verified)
  let norm = engine.norm2(aligned.vector).unwrap()
  a4_assert_close(
    norm.value,
    @root.kernel_norm2(values),
    1.0e-12,
    "js aligned norm2",
  )
  assert_eq(norm.report.total_copy_count, 0)
  // SharedArrayBuffer view.
  let shared_bytes = @root.zero_copy_js_alloc_f64_bytes(
    n,
    shared=true,
    byte_offset=0,
  ).unwrap()
  for i = 0; i < n; i = i + 1 {
    let _ = @root.zero_copy_js_store_f64_element(shared_bytes, i, values[i]).unwrap()
  }
  let shared_imp = engine.import_vector_bytes(shared_bytes).unwrap()
  assert_eq(
    shared_imp.report.source_kind,
    @root.ZeroCopyBackingKind::JsSharedArrayBuffer,
  )
  assert_eq(shared_imp.report.copy_count, 0)
  assert_true(shared_imp.report.zero_copy_achieved)
  let dot = engine.dot(aligned.vector, shared_imp.vector).unwrap()
  a4_assert_close(
    dot.value,
    @root.kernel_dot(values, values),
    1.0e-12,
    "js shared dot",
  )
  // Misaligned Float64 offset copies once into aligned Workspace.
  let misaligned = @root.zero_copy_js_alloc_f64_bytes(
    n,
    shared=false,
    byte_offset=1,
  ).unwrap()
  for i = 0; i < n; i = i + 1 {
    let _ = @root.zero_copy_js_store_f64_element(misaligned, i, values[i]).unwrap()
  }
  let fallback = engine.import_vector_bytes(misaligned).unwrap()
  assert_eq(fallback.report.copy_count, 1)
  assert_eq(
    fallback.report.copy_mode,
    @root.ZeroCopyCopyMode::SingleCopyAligned,
  )
  assert_true(!fallback.report.zero_copy_achieved)
  assert_true(fallback.report.aligned_allocations_delta >= 1L)
  assert_true(fallback.report.note.contains("not Float64 aligned"))
  let norm_fb = engine.norm2(fallback.vector).unwrap()
  a4_assert_close(
    norm_fb.value,
    @root.kernel_norm2(values),
    1.0e-12,
    "js fallback norm2",
  )
  // 8-byte aligned but not 64-byte chunk aligned also requires one copy.
  let chunk_misaligned = @root.zero_copy_js_alloc_f64_bytes(
    4,
    shared=false,
    byte_offset=8,
  ).unwrap()
  for i = 0; i < 4; i = i + 1 {
    let _ = @root.zero_copy_js_store_f64_element(
      chunk_misaligned,
      i,
      (i + 1).to_double(),
    ).unwrap()
  }
  let chunk_fb = engine.import_vector_bytes(chunk_misaligned).unwrap()
  assert_eq(chunk_fb.report.copy_count, 1)
  assert_true(chunk_fb.report.note.contains("not 64-byte chunk aligned"))
  // JS CSR bytes zero-copy (values in SharedArrayBuffer, indices in TypedArray).
  let matrix = a4_tridiag(8)
  let rows = 8
  let row_ptr_len = rows + 1
  let nnz = matrix.values.length()
  let rp_bytes = @root.zero_copy_js_alloc_i32_bytes(row_ptr_len).unwrap()
  let col_bytes = @root.zero_copy_js_alloc_i32_bytes(nnz).unwrap()
  let val_bytes = @root.zero_copy_js_alloc_f64_bytes(nnz, shared=true).unwrap()
  for i = 0; i < row_ptr_len; i = i + 1 {
    let _ = @root.zero_copy_js_store_i32_element(rp_bytes, i, matrix.row_ptr[i]).unwrap()
  }
  for i = 0; i < nnz; i = i + 1 {
    let _ = @root.zero_copy_js_store_i32_element(
      col_bytes,
      i,
      matrix.col_indices[i],
    ).unwrap()
    let _ = @root.zero_copy_js_store_f64_element(val_bytes, i, matrix.values[i]).unwrap()
  }
  let csr = engine
    .import_csr_bytes(rp_bytes, col_bytes, val_bytes, rows, rows, nnz)
    .unwrap()
  assert_eq(
    csr.report.source_kind,
    @root.ZeroCopyBackingKind::JsSharedArrayBuffer,
  )
  assert_eq(csr.report.copy_count, 0)
  assert_true(csr.report.zero_copy_achieved)
  let x = a4_vec(rows, 2)
  let x_bytes = @root.zero_copy_js_alloc_f64_bytes(rows).unwrap()
  for i = 0; i < rows; i = i + 1 {
    let _ = @root.zero_copy_js_store_f64_element(x_bytes, i, x[i]).unwrap()
  }
  let x_imp = engine.import_vector_bytes(x_bytes).unwrap()
  let out_bytes = @root.zero_copy_js_alloc_f64_bytes(rows).unwrap()
  let out_vec = @root.zero_copy_wrap_vector_bytes(out_bytes).unwrap()
  let spmv = engine
    .spmv(
      csr.view,
      x_imp.vector,
      out_vec,
      csr_report=Some(csr.report),
      x_report=Some(x_imp.report),
    )
    .unwrap()
  let expected = @root.spmv(matrix, x).unwrap()
  let out_read = Array::make(rows, 0.0)
  for i = 0; i < rows; i = i + 1 {
    out_read[i] = @root.zero_copy_vector_load(out_vec, i).unwrap()
  }
  a4_assert_vec_close(out_read, expected, 1.0e-12, "js csr zero-copy spmv")
  assert_eq(spmv.total_copy_count, 0)
  assert_true(spmv.zero_copy_achieved)
  assert_true(spmv.within_copy_budget(0))
  assert_eq(spmv.output_kind, @root.ZeroCopyBackingKind::JsTypedArrayBuffer)
  // Misaligned CSR bytes -> one Workspace copy; misaligned vector -> one copy.
  let col_bad = @root.zero_copy_js_alloc_i32_bytes(
    nnz,
    shared=false,
    byte_offset=4,
  ).unwrap()
  for i = 0; i < nnz; i = i + 1 {
    let _ = @root.zero_copy_js_store_i32_element(
      col_bad,
      i,
      matrix.col_indices[i],
    ).unwrap()
  }
  let csr_staged = engine
    .import_csr_bytes(rp_bytes, col_bad, val_bytes, rows, rows, nnz)
    .unwrap()
  assert_eq(csr_staged.report.copy_count, 1)
  assert_true(!csr_staged.report.zero_copy_achieved)
  assert_eq(
    csr_staged.report.source_kind,
    @root.ZeroCopyBackingKind::WorkspaceStagedCopy,
  )
  let x_bad = @root.zero_copy_js_alloc_f64_bytes(
    rows,
    shared=false,
    byte_offset=1,
  ).unwrap()
  for i = 0; i < rows; i = i + 1 {
    let _ = @root.zero_copy_js_store_f64_element(x_bad, i, x[i]).unwrap()
  }
  let x_staged = engine.import_vector_bytes(x_bad).unwrap()
  assert_eq(x_staged.report.copy_count, 1)
  let out_staged = Array::make(rows, 0.0)
  let out_staged_imp = engine.import_vector_managed(out_staged).unwrap()
  let spmv_staged = engine
    .spmv(
      csr_staged.view,
      x_staged.vector,
      out_staged_imp.vector,
      csr_report=Some(csr_staged.report),
      x_report=Some(x_staged.report),
    )
    .unwrap()
  a4_assert_vec_close(out_staged, expected, 1.0e-12, "js staged spmv")
  assert_eq(spmv_staged.total_copy_count, 2)
  assert_true(spmv_staged.within_copy_budget(2))
  assert_true(!spmv_staged.within_copy_budget(1))
  assert_true(spmv_staged.peak_bytes > 0L)
  assert_true(spmv_staged.within_peak_budget(spmv_staged.peak_bytes))
  // Export into a misaligned JS byte destination is one explicit copy.
  let out_unaligned = @root.zero_copy_js_alloc_f64_bytes(
    rows,
    shared=false,
    byte_offset=8,
  ).unwrap()
  let out_unaligned_vec = @root.zero_copy_wrap_vector_bytes(out_unaligned).unwrap()
  let managed_src = engine.import_vector_managed(expected).unwrap()
  let export_report = @root.zero_copy_export_vector(
    managed_src.vector,
    out_unaligned_vec,
  ).unwrap()
  assert_eq(export_report.copy_count, 1)
  assert_eq(
    export_report.target_kind,
    @root.ZeroCopyBackingKind::JsTypedArrayBuffer,
  )
  for i = 0; i < rows; i = i + 1 {
    a4_assert_close(
      @root.zero_copy_vector_load(out_unaligned_vec, i).unwrap(),
      expected[i],
      1.0e-12,
      "js export copy",
    )
  }
  // Invalid lengths / non-finite / out-of-range validation.
  let short_bytes = @root.zero_copy_js_alloc_f64_bytes(3).unwrap()
  match engine.import_vector_bytes(short_bytes) {
    Ok(_) => ()
    Err(_) => fail("valid short vector rejected")
  }
  match
    @root.zero_copy_wrap_js_f64_buffer(
      @root.zero_copy_js_alloc_f64_bytes(0).unwrap(),
    ) {
    Ok(buffer) => assert_eq(buffer.length_f64, 0)
    Err(_) => fail("empty f64 buffer rejected")
  }
  let bad_vals = @root.zero_copy_js_alloc_f64_bytes(nnz).unwrap()
  for i = 0; i < nnz; i = i + 1 {
    let _ = @root.zero_copy_js_store_f64_element(bad_vals, i, matrix.values[i]).unwrap()
  }
  let _ = @root.zero_copy_js_store_f64_element(
    bad_vals, 0, @double.not_a_number,
  )
  match
    engine.import_csr_bytes(rp_bytes, col_bytes, bad_vals, rows, rows, nnz) {
    Err(@root.SparseError::NumericalBreakdown) => ()
    _ => fail("non-finite JS CSR accepted")
  }
  let short_csr = @root.zero_copy_js_alloc_i32_bytes(nnz - 1).unwrap()
  match
    engine.import_csr_bytes(rp_bytes, short_csr, val_bytes, rows, rows, nnz) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("short JS CSR buffer accepted")
  }
  let _ = @root.zero_copy_js_store_i32_element(col_bad, 0, 99).unwrap()
  let col_bad_zero = @root.zero_copy_js_alloc_i32_bytes(nnz).unwrap()
  for i = 0; i < nnz; i = i + 1 {
    let _ = @root.zero_copy_js_store_i32_element(
      col_bad_zero,
      i,
      matrix.col_indices[i],
    ).unwrap()
  }
  let _ = @root.zero_copy_js_store_i32_element(col_bad_zero, 0, 99).unwrap()
  match
    engine.import_csr_bytes(rp_bytes, col_bad_zero, val_bytes, rows, rows, nnz) {
    Err(@root.SparseError::DimensionMismatch) => ()
    _ => fail("out-of-range JS CSR col accepted")
  }
}
