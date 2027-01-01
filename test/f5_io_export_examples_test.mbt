///|
#warnings("-alert_internal")
#cfg(any(target="native", target="wasm"))
fn f5_io_read_text(path : String) -> Result[String, String] {
  let text : Array[String] = [""]
  let errors : Array[String] = []
  @runtime.with_event_loop(() => {
    try @fs.read_text(path) catch {
      err => errors.push(err.to_string())
    } noraise {
      content => text[0] = content
    }
  }) catch {
    err => return Err("failed to initialize file I/O: \{err}")
  }
  if errors.length() > 0 {
    Err(errors[0])
  } else {
    Ok(text[0])
  }
}

///|
#warnings("-alert_internal")
#cfg(any(target="native", target="wasm"))
fn f5_io_exists(path : String) -> Bool {
  let exists : Array[Bool] = [false]
  let errors : Array[String] = []
  @runtime.with_event_loop(() => {
    try @fs.exists(path) catch {
      err => errors.push(err.to_string())
    } noraise {
      value => exists[0] = value
    }
  }) catch {
    _ => return false
  }
  errors.length() == 0 && exists[0]
}

///|
fn f5_io_assert_vec_close(
  actual : Array[Double],
  expected : Array[Double],
  tolerance : Double,
  label : String,
) -> Unit raise {
  assert_eq(actual.length(), expected.length())
  for index = 0; index < actual.length(); index = index + 1 {
    if (actual[index] - expected[index]).abs() > tolerance {
      fail("\{label}: mismatch at index \{index}")
    }
  }
}

///|
fn f5_io_nonsymmetric_3x3() -> @core.SparseMatrix[Double] {
  @core.from_dense([[1.5, 0.5, -0.5], [-0.5, 2.5, 0.5], [-1.0, 1.0, 2.0]], 0.0)
}

///|
fn f5_io_assert_json(
  result : Result[String, @core.SparseError],
) -> String raise {
  match result {
    Ok(text) => {
      let _ = @json.parse(text) catch {
        _ => fail("export returned invalid JSON: \{text}")
      }
      text
    }
    Err(_) => fail("expected JSON export to succeed")
  }
}

///|
test "F5-1 CSR JSON roundtrip preserves shape storage duplicates and explicit cols" {
  let matrix : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.5, 0.0, -2.25, 3.0, 4.0],
    col_indices: [2, 0, 2, 1, 1],
    row_ptr: [0, 2, 4, 5],
    cols: 4,
  }
  let text = match @core.csr_to_json(matrix) {
    Ok(value) => value
    Err(_) => fail("csr_to_json failed on valid CSR")
  }
  assert_true(text.has_prefix("{"))
  assert_true(text.contains("\"rows\":3"))
  assert_true(text.contains("\"cols\":4"))
  assert_true(text.contains("\"row_ptr\":[0,2,4,5]"))
  assert_true(text.contains("\"col_indices\":[2,0,2,1,1]"))
  let _ = @json.parse(text) catch {
    _ => fail("csr_to_json produced invalid JSON")
  }
  let parsed = match @core.csr_from_json(text) {
    Ok(value) => value
    Err(_) => fail("csr_from_json failed on own output")
  }
  assert_eq(parsed.row_ptr, matrix.row_ptr)
  assert_eq(parsed.col_indices, matrix.col_indices)
  assert_eq(parsed.values, matrix.values)
  assert_eq(parsed.cols, 4)

  let random = @core.random_sparse_matrix(12, 10, 24, 8501L).unwrap()
  let random_text = @core.csr_to_json(random).unwrap()
  let random_parsed = @core.csr_from_json(random_text).unwrap()
  assert_eq(random_parsed.row_ptr, random.row_ptr)
  assert_eq(random_parsed.col_indices, random.col_indices)
  assert_eq(random_parsed.values, random.values)
  assert_eq(random_parsed.cols, 10)
}

///|
test "F5-1 CSR JSON handles empty rectangular and zero-column matrices" {
  let empty = @core.from_dense(([] : Array[Array[Double]]), 0.0)
  let empty_text = @core.csr_to_json(empty).unwrap()
  assert_eq(
    empty_text, "{\"rows\":0,\"cols\":0,\"row_ptr\":[0],\"col_indices\":[],\"values\":[]}",
  )
  let empty_parsed = @core.csr_from_json(empty_text).unwrap()
  assert_eq(empty_parsed.row_ptr, [0])
  assert_eq(empty_parsed.col_indices, [])
  assert_eq(empty_parsed.values, [])
  assert_eq(empty_parsed.cols, 0)

  let zero_columns : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0, 0, 0],
    cols: 0,
  }
  let zero_text = @core.csr_to_json(zero_columns).unwrap()
  let zero_parsed = @core.csr_from_json(zero_text).unwrap()
  assert_eq(zero_parsed.row_ptr, [0, 0, 0])
  assert_eq(zero_parsed.cols, 0)
  assert_eq(zero_parsed.values, [])

  let rectangular = @core.from_dense([[1.0, 2.0, 0.0], [0.0, 3.0, 4.0]], 0.0)
  let rect_text = @core.csr_to_json(rectangular).unwrap()
  let rect_parsed = @core.csr_from_json(rect_text).unwrap()
  assert_eq(rect_parsed.row_ptr, rectangular.row_ptr)
  assert_eq(rect_parsed.col_indices, rectangular.col_indices)
  assert_eq(rect_parsed.values, rectangular.values)
  assert_eq(rect_parsed.cols, 3)
  assert_eq(rect_parsed.row_ptr.length(), 3)

  let no_rows : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 3,
  }
  let no_rows_parsed = @core.csr_from_json(@core.csr_to_json(no_rows).unwrap()).unwrap()
  assert_eq(no_rows_parsed.row_ptr, [0])
  assert_eq(no_rows_parsed.cols, 3)
}

///|
test "F5-1 CSR JSON rejects malformed payloads and invalid columns" {
  let cases : Array[String] = [
    "{", "[]", "{\"rows\":1,\"cols\":1,\"row_ptr\":[0,1],\"col_indices\":[0]}", "{\"rows\":1,\"cols\":1,\"row_ptr\":[0,1],\"values\":[1.0]}",
    "{\"rows\":1,\"cols\":1,\"row_ptr\":[0],\"col_indices\":[0],\"values\":[1.0]}",
    "{\"rows\":-1,\"cols\":1,\"row_ptr\":[0],\"col_indices\":[],\"values\":[]}",
    "{\"rows\":1,\"cols\":-1,\"row_ptr\":[0,1],\"col_indices\":[0],\"values\":[1.0]}",
    "{\"rows\":2,\"cols\":2,\"row_ptr\":[0,1],\"col_indices\":[0],\"values\":[1.0]}",
    "{\"rows\":2,\"cols\":2,\"row_ptr\":[0,2,1],\"col_indices\":[0],\"values\":[1.0]}",
    "{\"rows\":1,\"cols\":2,\"row_ptr\":[0,1],\"col_indices\":[2],\"values\":[1.0]}",
    "{\"rows\":1,\"cols\":2,\"row_ptr\":[0,1],\"col_indices\":[-1],\"values\":[1.0]}",
    "{\"rows\":1,\"cols\":2,\"row_ptr\":[0,1],\"col_indices\":[0],\"values\":[1.0,2.0]}",
    "{\"rows\":1,\"cols\":2,\"row_ptr\":[0,1.5],\"col_indices\":[0],\"values\":[1.0]}",
    "{\"rows\":1,\"cols\":2,\"row_ptr\":[\"0\",1],\"col_indices\":[0],\"values\":[1.0]}",
    "{\"rows\":1,\"cols\":2,\"row_ptr\":[0,1],\"col_indices\":[0],\"values\":[\"x\"]}",
  ]
  for payload in cases {
    match @core.csr_from_json(payload) {
      Err(@core.SparseError::DimensionMismatch) => ()
      Err(_) => fail("expected DimensionMismatch for payload: \{payload}")
      Ok(_) => fail("accepted malformed CSR JSON payload: \{payload}")
    }
  }
  match
    @core.csr_from_json(
      "{\"rows\":1,\"cols\":1,\"row_ptr\":[0,1],\"col_indices\":[0],\"values\":[1e400]}",
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    Err(_) => fail("expected NumericalBreakdown for overflow value")
    Ok(_) => fail("accepted non-finite JSON value")
  }
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  match @core.csr_to_json(malformed) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch serializing malformed CSR")
  }
  let nonfinite : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 0.0 / 0.0],
    col_indices: [0, 1],
    row_ptr: [0, 1, 2],
    cols: 2,
  }
  match @core.csr_to_json(nonfinite) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown serializing non-finite CSR")
  }
}

///|
#cfg(any(target="native", target="wasm"))
test "F5-1 CSR JSON file roundtrip distinguishes JSON from CSV and MTX" {
  let matrix = @core.from_dense(
    [[1.5, 0.0, -2.0, 0.0], [0.0, 3.0, 0.0, 4.0]],
    0.0,
  )
  let path = "_build/f5_csr_json_roundtrip.json"
  match @core.write_csr_json(matrix, path) {
    Ok(_) => ()
    Err(_) => fail("write_csr_json failed")
  }
  let loaded = match @core.read_csr_json(path) {
    Ok(value) => value
    Err(_) => fail("read_csr_json failed on own output")
  }
  assert_eq(loaded.row_ptr, matrix.row_ptr)
  assert_eq(loaded.col_indices, matrix.col_indices)
  assert_eq(loaded.values, matrix.values)
  assert_eq(loaded.cols, 4)
  match @core.read_csv_matrix(path) {
    Err(_) => ()
    Ok(_) => fail("CSV reader accepted CSR JSON file")
  }
  match @core.read_mtx(path) {
    Err(_) => ()
    Ok(_) => fail("MTX reader accepted CSR JSON file")
  }
  let mtx = "%%MatrixMarket matrix coordinate real general\n2 2 1\n1 1 1.0\n"
  match @core.csr_from_json(mtx) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("JSON reader accepted Matrix Market text")
  }

  let invalid_path = "_build/f5_csr_json_invalid.json"
  let nonfinite : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [0.0 / 0.0],
    col_indices: [0],
    row_ptr: [0, 1],
    cols: 1,
  }
  match @core.write_csr_json(nonfinite, invalid_path) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown writing non-finite CSR JSON")
  }
  assert_false(f5_io_exists(invalid_path))

  match @core.write_csr_json(matrix, path) {
    Ok(_) => ()
    Err(_) => fail("second write_csr_json failed")
  }
  match @core.write_csr_json(nonfinite, path) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown overwriting with non-finite CSR")
  }
  let still = @core.read_csr_json(path).unwrap()
  assert_eq(still.values, matrix.values)
  assert_eq(still.cols, 4)
}

///|
test "F5-2 vector export formats and validation" {
  let values : Array[Double] = [1.5, -2.0, 0.0]
  let text = @solvers.export_vector(values, @solvers.ExportFormat::Text).unwrap()
  assert_eq(text, "1.5\n-2\n0\n")
  let csv = @solvers.export_vector(values, @solvers.ExportFormat::Csv).unwrap()
  assert_eq(csv, "index,value\n0,1.5\n1,-2\n2,0\n")
  let json = f5_io_assert_json(
    @solvers.export_vector(values, @solvers.ExportFormat::Json),
  )
  guard @json.parse(json) is @json.Json::Array(items) else {
    fail("vector JSON is not an array")
  }
  assert_eq(items.length(), 3)

  let empty : Array[Double] = []
  assert_eq(
    @solvers.export_vector(empty, @solvers.ExportFormat::Text).unwrap(),
    "",
  )
  assert_eq(
    @solvers.export_vector(empty, @solvers.ExportFormat::Csv).unwrap(),
    "index,value\n",
  )
  assert_eq(
    @solvers.export_vector(empty, @solvers.ExportFormat::Json).unwrap(),
    "[]",
  )

  let bad : Array[Double] = [1.0, 0.0 / 0.0]
  for
    format in [
      @solvers.ExportFormat::Text,
      @solvers.ExportFormat::Csv,
      @solvers.ExportFormat::Json,
    ] {
    match @solvers.export_vector(bad, format) {
      Err(@core.SparseError::NumericalBreakdown) => ()
      _ => fail("expected NumericalBreakdown exporting NaN vector")
    }
  }
}

///|
test "F5-2 eigenpair and Ritz exports preserve report fields" {
  let matrix = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  let pairs = @solvers.lanczos_eigen_with_options(
    matrix,
    2,
    12,
    1.0e-6,
    @solvers.LanczosOptions::default(),
  ).unwrap()
  let lanczos_csv = @solvers.export_lanczos_eigenpairs(
    pairs,
    @solvers.ExportFormat::Csv,
  ).unwrap()
  assert_true(
    lanczos_csv.has_prefix(
      "index,eigenvalue,residual_norm,converged,eigenvector\n",
    ),
  )
  let lanczos_text = @solvers.export_lanczos_eigenpairs(
    pairs,
    @solvers.ExportFormat::Text,
  ).unwrap()
  assert_true(lanczos_text.contains("pair[0].eigenvalue="))
  assert_true(lanczos_text.contains("pair[0].residual_norm="))
  assert_true(lanczos_text.contains("pair[0].eigenvector="))
  let lanczos_json = f5_io_assert_json(
    @solvers.export_lanczos_eigenpairs(pairs, @solvers.ExportFormat::Json),
  )
  assert_true(lanczos_json.contains("\"eigenvalue\""))
  assert_true(lanczos_json.contains("\"residual_norm\""))
  assert_true(lanczos_json.contains("\"eigenvector\""))
  let empty_pairs : Array[@solvers.LanczosEigenpair] = []
  assert_eq(
    @solvers.export_lanczos_eigenpairs(empty_pairs, @solvers.ExportFormat::Csv).unwrap(),
    "index,eigenvalue,residual_norm,converged,eigenvector\n",
  )
  assert_eq(
    @solvers.export_lanczos_eigenpairs(empty_pairs, @solvers.ExportFormat::Json).unwrap(),
    "[]",
  )

  let bad_pair : Array[@solvers.LanczosEigenpair] = [
    @solvers.LanczosEigenpair::{
      eigenvalue: 0.0 / 0.0,
      eigenvector: [1.0],
      residual_norm: 0.0,
      converged: false,
    },
  ]
  match
    @solvers.export_lanczos_eigenpairs(bad_pair, @solvers.ExportFormat::Json) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite Lanczos export")
  }
  let negative_residual : Array[@solvers.LanczosEigenpair] = [
    @solvers.LanczosEigenpair::{
      eigenvalue: 1.0,
      eigenvector: [1.0],
      residual_norm: -1.0,
      converged: false,
    },
  ]
  match
    @solvers.export_lanczos_eigenpairs(
      negative_residual,
      @solvers.ExportFormat::Csv,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for negative residual export")
  }

  let ritz_reports = @solvers.arnoldi_eigen_with_residuals(
    f5_io_nonsymmetric_3x3(),
    3,
    15,
    1.0e-8,
  ).unwrap()
  let ritz_csv = @solvers.export_arnoldi_ritz_values(
    ritz_reports,
    @solvers.ExportFormat::Csv,
  ).unwrap()
  assert_true(
    ritz_csv.has_prefix("index,value.real,value.imag,residual_norm,converged\n"),
  )
  let ritz_text = @solvers.export_arnoldi_ritz_values(
    ritz_reports,
    @solvers.ExportFormat::Text,
  ).unwrap()
  assert_true(ritz_text.contains("ritz[0].value.real="))
  assert_true(ritz_text.contains("ritz[0].converged="))
  let ritz_json = f5_io_assert_json(
    @solvers.export_arnoldi_ritz_values(
      ritz_reports,
      @solvers.ExportFormat::Json,
    ),
  )
  assert_true(ritz_json.contains("\"real\""))
  assert_true(ritz_json.contains("\"imag\""))
  assert_true(ritz_json.contains("\"residual_norm\""))
  let bad_ritz : Array[@solvers.ArnoldiRitzValue] = [
    @solvers.ArnoldiRitzValue::{
      value: @algebra.Complex::new(1.0, 0.0 / 0.0),
      residual_norm: 0.0,
      converged: false,
    },
  ]
  match
    @solvers.export_arnoldi_ritz_values(bad_ritz, @solvers.ExportFormat::Text) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite Ritz export")
  }
}

///|
test "F5-2 solver report exports preserve fields and reject invalid numbers" {
  let report = @solvers.SolverReport::{
    solution: [1.0, 2.0],
    method_used: "Cholesky",
    iterations: 2,
    residual: 1.0e-12,
    diagnostic_msg: "ok, \"quoted\"",
  }
  let text = @solvers.export_solver_report(report, @solvers.ExportFormat::Text).unwrap()
  assert_true(text.contains("method_used=Cholesky"))
  assert_true(text.contains("iterations=2"))
  assert_true(text.contains("solution=1;2"))
  let csv = @solvers.export_solver_report(report, @solvers.ExportFormat::Csv).unwrap()
  assert_true(
    csv.has_prefix("solution,method_used,iterations,residual,diagnostic_msg\n"),
  )
  assert_true(csv.contains("\"ok, \"\"quoted\"\"\""))
  let json = f5_io_assert_json(
    @solvers.export_solver_report(report, @solvers.ExportFormat::Json),
  )
  assert_true(json.contains("\"solution\""))
  assert_true(json.contains("\"method_used\":\"Cholesky\""))
  assert_true(json.contains("\"residual\""))

  let bad = @solvers.SolverReport::{
    solution: [0.0 / 0.0],
    method_used: "Cholesky",
    iterations: 0,
    residual: 0.0,
    diagnostic_msg: "",
  }
  match @solvers.export_solver_report(bad, @solvers.ExportFormat::Json) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite solution export")
  }
  let bad_iterations = @solvers.SolverReport::{
    solution: [1.0],
    method_used: "PCG",
    iterations: -1,
    residual: 0.0,
    diagnostic_msg: "",
  }
  match
    @solvers.export_solver_report(bad_iterations, @solvers.ExportFormat::Csv) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for negative iterations export")
  }

  let iterative : @solvers.IterativeSolverReport = {
    solution: [1.0, 2.0],
    method_used: "PCG",
    converged: false,
    failure_reason: "not_converged",
    error: Some(@core.SparseError::NotConverged),
    iterations: 4,
    matrix_nnz: 4,
    preconditioner_name: "Jacobi",
    initial_residual_norm: 5.0,
    final_residual_norm: 0.5,
    residual_history: [5.0, 0.5],
    preconditioned_residual_history: [4.0, 0.4],
    elapsed_ms: 1.25,
  }
  let iterative_text = @solvers.export_iterative_solver_report(
    iterative,
    @solvers.ExportFormat::Text,
  ).unwrap()
  assert_true(iterative_text.contains("failure_reason=not_converged"))
  assert_true(iterative_text.contains("error=NotConverged"))
  assert_true(iterative_text.contains("residual_history=5;0.5"))
  let iterative_csv = @solvers.export_iterative_solver_report(
    iterative,
    @solvers.ExportFormat::Csv,
  ).unwrap()
  assert_true(iterative_csv.has_prefix("solution,method_used,converged,"))
  let iterative_json = f5_io_assert_json(
    @solvers.export_iterative_solver_report(
      iterative,
      @solvers.ExportFormat::Json,
    ),
  )
  assert_true(iterative_json.contains("\"error\":\"NotConverged\""))
  assert_true(iterative_json.contains("\"preconditioned_residual_history\""))

  let bad_history : @solvers.IterativeSolverReport = {
    solution: [1.0],
    method_used: "PCG",
    converged: true,
    failure_reason: "converged",
    error: None,
    iterations: 1,
    matrix_nnz: 1,
    preconditioner_name: "Jacobi",
    initial_residual_norm: 0.0,
    final_residual_norm: 0.0,
    residual_history: [0.0 / 0.0],
    preconditioned_residual_history: [0.0],
    elapsed_ms: 0.0,
  }
  match
    @solvers.export_iterative_solver_report(
      bad_history,
      @solvers.ExportFormat::Json,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite history export")
  }
}

///|
test "F5-2 health graph and fill exports match diagnostic types" {
  let spd = @algebra.example_spd_matrix()
  let health = @solvers.numerical_health_report(spd).unwrap()
  let health_text = @solvers.export_health_report(
    health,
    @solvers.ExportFormat::Text,
  ).unwrap()
  assert_true(health_text.contains("positive_definite_status=PositiveDefinite"))
  assert_true(health_text.contains("positive_definite_label=positive_definite"))
  assert_true(health_text.contains("conditioning=Good"))
  let health_csv = @solvers.export_health_report(
    health,
    @solvers.ExportFormat::Csv,
  ).unwrap()
  assert_true(
    health_csv.has_prefix(
      "rows,cols,square,symmetric,positive_definite_status,positive_definite_label,",
    ),
  )
  let health_json = f5_io_assert_json(
    @solvers.export_health_report(health, @solvers.ExportFormat::Json),
  )
  assert_true(
    health_json.contains("\"positive_definite_status\":\"PositiveDefinite\""),
  )
  assert_true(health_json.contains("\"notes\""))

  let no_condition : @solvers.NumericalHealthReport = {
    rows: 2,
    cols: 2,
    square: true,
    symmetric: true,
    positive_definite_status: @algebra.PositiveDefiniteStatus::Undecidable,
    positive_definite_label: "undecidable",
    diagonally_dominant: false,
    condition_number_estimate: None,
    conditioning: "Unknown (Warning)",
    structural_rank: 2,
    structurally_singular: false,
    singularity_risk: "unknown",
    notes: ["positive definiteness is undecidable"],
  }
  let no_cond_text = @solvers.export_health_report(
    no_condition,
    @solvers.ExportFormat::Text,
  ).unwrap()
  assert_true(no_cond_text.contains("condition_number_estimate=none"))
  let no_cond_csv = @solvers.export_health_report(
    no_condition,
    @solvers.ExportFormat::Csv,
  ).unwrap()
  assert_true(no_cond_csv.contains(",unknown,"))
  let no_cond_json = f5_io_assert_json(
    @solvers.export_health_report(no_condition, @solvers.ExportFormat::Json),
  )
  assert_true(no_cond_json.contains("\"condition_number_estimate\":null"))
  let bad_health = @solvers.NumericalHealthReport::{
    rows: 2,
    cols: 2,
    square: true,
    symmetric: true,
    positive_definite_status: @algebra.PositiveDefiniteStatus::PositiveDefinite,
    positive_definite_label: "positive_definite",
    diagonally_dominant: true,
    condition_number_estimate: Some(0.0 / 0.0),
    conditioning: "Good",
    structural_rank: 2,
    structurally_singular: false,
    singularity_risk: "low",
    notes: [],
  }
  match @solvers.export_health_report(bad_health, @solvers.ExportFormat::Json) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite condition estimate")
  }

  let graph = @algebra.graph_structure_stats(@algebra.example_graph_matrix()).unwrap()
  let graph_text = @solvers.export_graph_structure_stats(
    graph,
    @solvers.ExportFormat::Text,
  ).unwrap()
  assert_true(graph_text.contains("nodes=4"))
  assert_true(graph_text.contains("isolated_nodes=3"))
  assert_true(graph_text.contains("self_loops=0"))
  let graph_json = f5_io_assert_json(
    @solvers.export_graph_structure_stats(graph, @solvers.ExportFormat::Json),
  )
  assert_true(graph_json.contains("\"degree_distribution\""))
  assert_true(graph_json.contains("\"component_sizes\""))

  let fill = @solvers.fill_in_analysis(spd).unwrap()
  let fill_text = @solvers.export_fill_analysis(
    fill,
    @solvers.ExportFormat::Text,
  ).unwrap()
  assert_true(fill_text.contains("factor_nnz=5"))
  let fill_csv = @solvers.export_fill_analysis(fill, @solvers.ExportFormat::Csv).unwrap()
  assert_true(
    fill_csv.has_prefix(
      "n,ordered,permutation,original_nnz,original_lower_nnz,factor_nnz,fill_nnz,fill_ratio,factor_to_matrix_ratio\n",
    ),
  )
  let fill_json = f5_io_assert_json(
    @solvers.export_fill_analysis(fill, @solvers.ExportFormat::Json),
  )
  assert_true(fill_json.contains("\"factor_to_matrix_ratio\""))
  let bad_fill = @solvers.FillInAnalysis::{
    n: 2,
    ordered: false,
    permutation: [0, 1],
    original_nnz: 3,
    original_lower_nnz: 3,
    factor_nnz: 3,
    fill_nnz: 0,
    fill_ratio: 0.0 / 0.0,
    factor_to_matrix_ratio: 1.0,
  }
  match @solvers.export_fill_analysis(bad_fill, @solvers.ExportFormat::Csv) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite fill ratio")
  }
}

///|
#cfg(any(target="native", target="wasm"))
test "F5-2 export file writers write valid files and reject invalid numbers without touching file" {
  let path = "_build/f5_export_vector.json"
  let values : Array[Double] = [1.0, -2.5, 3.25]
  match @solvers.write_vector_file(path, values, @solvers.ExportFormat::Json) {
    Ok(_) => ()
    Err(_) => fail("write_vector_file failed")
  }
  let content = match f5_io_read_text(path) {
    Ok(text) => text
    Err(message) => fail("failed to read exported vector: \{message}")
  }
  guard @json.parse(content) is @json.Json::Array(items) else {
    fail("written vector JSON is not an array")
  }
  assert_eq(items.length(), 3)
  let before = content
  match
    @solvers.write_vector_file(path, [0.0 / 0.0], @solvers.ExportFormat::Json) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown writing non-finite vector file")
  }
  let after = f5_io_read_text(path).unwrap()
  assert_eq(after, before)

  let report = @solvers.solve(
    @algebra.example_spd_matrix(),
    [1.0, 2.0, 3.0],
    @solvers.SolverConfig::default(),
  ).unwrap()
  let report_path = "_build/f5_export_solver_report.csv"
  match
    @solvers.write_solver_report_file(
      report_path,
      report,
      @solvers.ExportFormat::Csv,
    ) {
    Ok(_) => ()
    Err(_) => fail("write_solver_report_file failed")
  }
  let report_text = f5_io_read_text(report_path).unwrap()
  assert_true(report_text.has_prefix("solution,method_used,"))
  let bad_report = @solvers.SolverReport::{
    solution: [1.0],
    method_used: "PCG",
    iterations: 0,
    residual: 0.0 / 0.0,
    diagnostic_msg: "",
  }
  match
    @solvers.write_solver_report_file(
      report_path,
      bad_report,
      @solvers.ExportFormat::Csv,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown writing invalid solver report")
  }
  assert_eq(f5_io_read_text(report_path).unwrap(), report_text)

  let health = @solvers.numerical_health_report(@algebra.example_spd_matrix()).unwrap()
  let health_path = "_build/f5_export_health.json"
  @solvers.write_health_report_file(
    health_path,
    health,
    @solvers.ExportFormat::Json,
  ).unwrap()
  let health_json = f5_io_read_text(health_path).unwrap()
  let _ = @json.parse(health_json) catch {
    _ => fail("written health JSON is invalid")
  }
  assert_true(health_json.contains("\"positive_definite_status\""))

  let pairs = @solvers.lanczos_eigen_with_options(
    @algebra.example_spd_matrix(),
    1,
    20,
    1.0e-6,
    @solvers.LanczosOptions::default(),
  ).unwrap()
  let eigen_path = "_build/f5_export_eigen.txt"
  @solvers.write_lanczos_eigenpairs_file(
    eigen_path,
    pairs,
    @solvers.ExportFormat::Text,
  ).unwrap()
  assert_true(
    f5_io_read_text(eigen_path).unwrap().contains("pair[0].eigenvalue="),
  )

  let fill = @solvers.fill_in_analysis(@algebra.example_spd_matrix()).unwrap()
  let fill_path = "_build/f5_export_fill.json"
  @solvers.write_fill_analysis_file(
    fill_path,
    fill,
    @solvers.ExportFormat::Json,
  ).unwrap()
  let fill_json = f5_io_read_text(fill_path).unwrap()
  let _ = @json.parse(fill_json) catch {
    _ => fail("written fill JSON is invalid")
  }

  let ritz = @solvers.arnoldi_eigen_with_residuals(
    @algebra.example_nonsymmetric_matrix(),
    2,
    15,
    1.0e-8,
  ).unwrap()
  let ritz_path = "_build/f5_export_ritz.csv"
  @solvers.write_arnoldi_ritz_values_file(
    ritz_path,
    ritz,
    @solvers.ExportFormat::Csv,
  ).unwrap()
  assert_true(
    f5_io_read_text(ritz_path)
    .unwrap()
    .has_prefix("index,value.real,value.imag,residual_norm,converged\n"),
  )

  let iterative = @solvers.pcg_solve_typed_with_report(
    @algebra.example_spd_matrix(),
    [1.0, 2.0, 3.0],
    1.0e-10,
    100,
  )
  let iterative_path = "_build/f5_export_iterative.txt"
  @solvers.write_iterative_solver_report_file(
    iterative_path,
    iterative,
    @solvers.ExportFormat::Text,
  ).unwrap()
  assert_true(
    f5_io_read_text(iterative_path).unwrap().contains("method_used=PCG"),
  )

  let graph_stats = @algebra.graph_structure_stats(
    @algebra.example_graph_matrix(),
  ).unwrap()
  let graph_path = "_build/f5_export_graph.json"
  @solvers.write_graph_structure_stats_file(
    graph_path,
    graph_stats,
    @solvers.ExportFormat::Json,
  ).unwrap()
  let graph_written = f5_io_read_text(graph_path).unwrap()
  let _ = @json.parse(graph_written) catch {
    _ => fail("written graph JSON is invalid")
  }
  assert_true(graph_written.contains("\"nodes\":4"))
}

///|
test "F5-4 example matrices cover SPD indefinite nonsymmetric singular rectangular graph" {
  let catalog = @algebra.example_matrix_catalog()
  assert_eq(catalog.length(), 6)
  let names : Array[String] = []
  for entry in catalog {
    assert_true(entry.name.length() > 0)
    assert_true(entry.purpose.length() > 0)
    assert_true(@core.csr_structure_valid(entry.matrix))
    assert_false(names.contains(entry.name))
    names.push(entry.name)
  }
  assert_eq(names, [
    "spd_3x3", "symmetric_indefinite_3x3", "nonsymmetric_3x3", "singular_3x3", "rectangular_2x4",
    "graph_4x4",
  ])

  let spd = @algebra.example_spd_matrix()
  assert_eq(spd.cols, 3)
  assert_true(@algebra.is_symmetric(spd))
  assert_eq(
    @algebra.is_positive_definite_checked(spd).unwrap(),
    @algebra.PositiveDefiniteStatus::PositiveDefinite,
  )
  let expected = [1.0, 2.0, 3.0]
  let b = @core.spmv(spd, expected).unwrap()
  let x = @solvers.cholesky_solve(spd, b).unwrap()
  f5_io_assert_vec_close(x, expected, 1.0e-9, "example SPD Cholesky solve")

  let indefinite = @algebra.example_symmetric_indefinite_matrix()
  assert_true(@algebra.is_symmetric(indefinite))
  assert_eq(
    @algebra.is_positive_definite_checked(indefinite).unwrap(),
    @algebra.PositiveDefiniteStatus::NotPositiveDefinite,
  )
  match @solvers.numeric_cholesky(indefinite) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("Cholesky accepted the symmetric indefinite example")
  }
  let b_indef = @core.spmv(indefinite, expected).unwrap()
  let x_indef = @solvers.ldlt_solve(indefinite, b_indef).unwrap()
  f5_io_assert_vec_close(
    x_indef, expected, 1.0e-9, "example indefinite LDLT solve",
  )

  let nonsymmetric = @algebra.example_nonsymmetric_matrix()
  assert_false(@algebra.is_symmetric(nonsymmetric))
  let b_non = @core.spmv(nonsymmetric, expected).unwrap()
  let x_non = @solvers.gmres_solve(nonsymmetric, b_non, 3, 1.0e-10, 100).unwrap()
  f5_io_assert_vec_close(
    x_non, expected, 1.0e-8, "example nonsymmetric GMRES solve",
  )

  let singular = @algebra.example_singular_matrix()
  assert_eq(@solvers.structural_rank_checked(singular).unwrap(), 2)
  assert_true(@solvers.is_structurally_singular_checked(singular).unwrap())
  match
    @solvers.solve(singular, [1.0, 2.0, 3.0], @solvers.SolverConfig::default()) {
    Err(@core.SparseError::StructuralSingular) => ()
    _ => fail("solve accepted the singular example")
  }

  let rectangular = @algebra.example_rectangular_matrix()
  assert_eq(rectangular.row_ptr.length() - 1, 2)
  assert_eq(rectangular.cols, 4)
  assert_eq(@core.to_dense(rectangular, 0.0), [
    [1.0, 0.0, 2.0, 0.0],
    [0.0, 3.0, 0.0, 0.0],
  ])

  let graph_matrix = @algebra.example_graph_matrix()
  let stats = @algebra.graph_structure_stats(graph_matrix).unwrap()
  assert_eq(stats.nodes, 4)
  assert_eq(stats.edges, 5)
  assert_eq(stats.self_loops, [0])
  assert_eq(stats.isolated_nodes, [3])
  assert_eq(stats.component_count, 2)
  assert_eq(stats.component_sizes, [3, 1])
}

///|
test "F5 root facade re-exports JSON export and example matrix APIs" {
  let matrix = @root.example_spd_matrix()
  assert_eq(matrix.cols, 3)
  let catalog : Array[@root.ExampleMatrix] = @root.example_matrix_catalog()
  assert_eq(catalog.length(), 6)
  assert_eq(@root.example_nonsymmetric_matrix().cols, 3)
  assert_eq(@root.example_singular_matrix().cols, 3)
  assert_eq(@root.example_rectangular_matrix().cols, 4)
  assert_eq(@root.example_graph_matrix().cols, 4)
  assert_eq(@root.example_symmetric_indefinite_matrix().cols, 3)

  let json_text = @root.csr_to_json(matrix).unwrap()
  let parsed = @root.csr_from_json(json_text).unwrap()
  assert_eq(parsed.values, matrix.values)
  assert_eq(parsed.cols, 3)
  let vector_text = @root.export_vector([1.0, 2.0], @root.ExportFormat::Json).unwrap()
  assert_eq(vector_text, "[1,2]")
  let report = @root.numerical_health_report(matrix).unwrap()
  let report_text = @root.export_health_report(report, @root.ExportFormat::Text).unwrap()
  assert_true(report_text.contains("positive_definite_status=PositiveDefinite"))
  let graph = @root.graph_structure_stats(@root.example_graph_matrix()).unwrap()
  assert_true(
    @root.export_graph_structure_stats(graph, @root.ExportFormat::Json)
    .unwrap()
    .contains("\"nodes\":4"),
  )
  let fill = @root.fill_in_analysis(matrix).unwrap()
  assert_true(
    @root.export_fill_analysis(fill, @root.ExportFormat::Csv)
    .unwrap()
    .has_prefix("n,ordered,permutation,"),
  )
  let pairs = @root.lanczos_eigen_with_options(
    matrix,
    1,
    20,
    1.0e-6,
    @root.LanczosOptions::default(),
  ).unwrap()
  assert_true(
    @root.export_lanczos_eigenpairs(pairs, @root.ExportFormat::Json)
    .unwrap()
    .contains("\"eigenvalue\""),
  )
  let ritz = @root.arnoldi_eigen_with_residuals(
    @root.example_nonsymmetric_matrix(),
    2,
    15,
    1.0e-8,
  ).unwrap()
  assert_true(
    @root.export_arnoldi_ritz_values(ritz, @root.ExportFormat::Csv)
    .unwrap()
    .has_prefix("index,value.real,"),
  )
  let solver_report = @root.solve(
    matrix,
    [1.0, 2.0, 3.0],
    @root.SolverConfig::default(),
  ).unwrap()
  assert_true(
    @root.export_solver_report(solver_report, @root.ExportFormat::Json)
    .unwrap()
    .contains("\"method_used\""),
  )
  let iterative = @root.pcg_solve_typed_with_report(
    matrix,
    [1.0, 2.0, 3.0],
    1.0e-10,
    100,
  )
  assert_true(
    @root.export_iterative_solver_report(iterative, @root.ExportFormat::Text)
    .unwrap()
    .contains("method_used=PCG"),
  )
}
