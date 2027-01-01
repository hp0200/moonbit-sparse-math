///|
fn malformed_empty_storage() -> @core.SparseMatrix[Double] {
  @core.SparseMatrix::{ values: [], col_indices: [], row_ptr: [], cols: 0, }
}

///|
fn malformed_length_mismatch() -> @core.SparseMatrix[Double] {
  @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
}

///|
fn malformed_non_monotonic() -> @core.SparseMatrix[Double] {
  @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0, 1],
    row_ptr: [0, 2, 1, 2],
    cols: 2,
  }
}

///|
fn malformed_wrong_start() -> @core.SparseMatrix[Double] {
  @core.SparseMatrix::{
    values: [1.0],
    col_indices: [0],
    row_ptr: [1, 1],
    cols: 1,
  }
}

///|
fn malformed_negative_column() -> @core.SparseMatrix[Double] {
  @core.SparseMatrix::{
    values: [1.0],
    col_indices: [-1],
    row_ptr: [0, 1],
    cols: 0,
  }
}

///|
fn malformed_out_of_range_column() -> @core.SparseMatrix[Double] {
  @core.SparseMatrix::{
    values: [1.0],
    col_indices: [2],
    row_ptr: [0, 1],
    cols: 3,
  }
}

///|
fn malformed_non_finite() -> @core.SparseMatrix[Double] {
  @core.from_dense([[4.0, 0.0 / 0.0], [1.0, 3.0]], 0.0)
}

///|
fn malformed_zero_diagonal() -> @core.SparseMatrix[Double] {
  @core.from_dense([[0.0, 1.0], [1.0, 0.0]], 0.0)
}

///|
fn malformed_non_finite_diagonal() -> @core.SparseMatrix[Double] {
  @core.from_dense([[0.0 / 0.0, 1.0], [1.0, 3.0]], 0.0)
}

///|
fn malformed_duplicate_coordinate() -> @core.SparseMatrix[Double] {
  @core.SparseMatrix::{
    values: [1.0, 2.0, 3.0],
    col_indices: [0, 0, 1],
    row_ptr: [0, 2, 3],
    cols: 2,
  }
}

///|
fn malformed_rhs_for(matrix : @core.SparseMatrix[Double]) -> Array[Double] {
  let rows = if matrix.row_ptr.length() > 0 {
    matrix.row_ptr.length() - 1
  } else {
    0
  }
  let rhs = Array::make(rows, 1.0)
  rhs
}

///|
fn malformed_expect_sparse_err(
  result : Result[Array[Double], @core.SparseError],
  label : String,
) -> Unit raise {
  match result {
    Err(_) => ()
    Ok(_) => fail("expected Err for malformed input: \{label}")
  }
}

///|
test "malformed input: pcg_solve_typed and pcg_solve reject malformed CSR safely" {
  let cases : Array[(String, @core.SparseMatrix[Double])] = [
    ("empty_storage", malformed_empty_storage()),
    ("length_mismatch", malformed_length_mismatch()),
    ("non_monotonic", malformed_non_monotonic()),
    ("wrong_start", malformed_wrong_start()),
    ("negative_column", malformed_negative_column()),
    ("out_of_range_column", malformed_out_of_range_column()),
    ("non_finite", malformed_non_finite()),
    ("zero_diagonal", malformed_zero_diagonal()),
  ]
  for item in cases {
    let (label, matrix) = item
    let rhs = malformed_rhs_for(matrix)
    malformed_expect_sparse_err(
      @solvers.pcg_solve_typed(matrix, rhs, 1.0e-10, 10),
      label,
    )
  }
  let valid = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  malformed_expect_sparse_err(
    @solvers.pcg_solve_typed(valid, [1.0], 1.0e-10, 10),
    "rhs_dimension_mismatch",
  )
  malformed_expect_sparse_err(
    @solvers.pcg_solve_typed(valid, [1.0, 2.0], 0.0, 10),
    "zero_tol",
  )
  malformed_expect_sparse_err(
    @solvers.pcg_solve_typed(valid, [1.0, 2.0], 1.0e-10, 0),
    "zero_max_iter",
  )

  match @solvers.pcg_solve(malformed_empty_storage(), [], 1.0e-10, 10) {
    Err(_) => ()
    Ok(_) => fail("legacy pcg_solve accepted empty malformed storage")
  }
  match @solvers.pcg_solve(malformed_zero_diagonal(), [1.0, 1.0], 1.0e-10, 10) {
    Err(_) => ()
    Ok(_) => fail("legacy pcg_solve accepted zero diagonal")
  }
  match @solvers.pcg_solve(valid, [1.0], 1.0e-10, 10) {
    Err(_) => ()
    Ok(_) => fail("legacy pcg_solve accepted mismatched right-hand side")
  }
}

///|
test "malformed input: gmres_solve rejects malformed CSR and parameters" {
  let cases : Array[(String, @core.SparseMatrix[Double])] = [
    ("empty_storage", malformed_empty_storage()),
    ("length_mismatch", malformed_length_mismatch()),
    ("non_monotonic", malformed_non_monotonic()),
    ("wrong_start", malformed_wrong_start()),
    ("negative_column", malformed_negative_column()),
    ("out_of_range_column", malformed_out_of_range_column()),
    ("non_finite", malformed_non_finite()),
  ]
  for item in cases {
    let (label, matrix) = item
    let rhs = malformed_rhs_for(matrix)
    malformed_expect_sparse_err(
      @solvers.gmres_solve(matrix, rhs, 2, 1.0e-10, 20),
      label,
    )
  }
  let valid = @core.from_dense([[4.0, 1.0], [0.0, 3.0]], 0.0)
  malformed_expect_sparse_err(
    @solvers.gmres_solve(valid, [1.0], 2, 1.0e-10, 20),
    "rhs_dimension_mismatch",
  )
  malformed_expect_sparse_err(
    @solvers.gmres_solve(valid, [1.0, 2.0], 0, 1.0e-10, 20),
    "zero_restart",
  )
  malformed_expect_sparse_err(
    @solvers.gmres_solve(valid, [1.0, 2.0], 2, 0.0, 20),
    "zero_tol",
  )
  malformed_expect_sparse_err(
    @solvers.gmres_solve(valid, [1.0, 2.0], 2, 1.0e-10, 0),
    "zero_max_iter",
  )
}

///|
test "malformed input: Cholesky and LDLT reject malformed CSR and vectors" {
  let cholesky_cases : Array[(String, @core.SparseMatrix[Double])] = [
    ("empty_storage", malformed_empty_storage()),
    ("length_mismatch", malformed_length_mismatch()),
    ("non_monotonic", malformed_non_monotonic()),
    ("wrong_start", malformed_wrong_start()),
    ("negative_column", malformed_negative_column()),
  ]
  for item in cholesky_cases {
    let (label, matrix) = item
    let rhs = malformed_rhs_for(matrix)
    malformed_expect_sparse_err(
      @solvers.cholesky_solve(matrix, rhs),
      "cholesky:\{label}",
    )
    let ldlt_err = match @solvers.ldlt_solve(matrix, rhs) {
      Err(_) => false
      Ok(_) => true
    }
    assert_false(ldlt_err)
  }
  let valid = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  malformed_expect_sparse_err(
    @solvers.cholesky_solve(valid, [1.0]),
    "cholesky:rhs_dimension_mismatch",
  )
  malformed_expect_sparse_err(
    @solvers.cholesky_solve(valid, [0.0 / 0.0, 1.0]),
    "cholesky:non_finite_rhs",
  )

  let ldlt_cases : Array[(String, @core.SparseMatrix[Double])] = [
    ("empty_storage", malformed_empty_storage()),
    ("length_mismatch", malformed_length_mismatch()),
    ("non_monotonic", malformed_non_monotonic()),
    ("wrong_start", malformed_wrong_start()),
    ("negative_column", malformed_negative_column()),
    ("non_finite", malformed_non_finite()),
  ]
  for item in ldlt_cases {
    let (label, matrix) = item
    match @solvers.ldlt_factor(matrix) {
      Err(_) => ()
      Ok(_) => fail("ldlt_factor accepted malformed input: \{label}")
    }
  }
  let non_symmetric = @core.from_dense([[1.0, 2.0], [0.0, 1.0]], 0.0)
  match @solvers.ldlt_factor(non_symmetric) {
    Err(_) => ()
    Ok(_) => fail("ldlt_factor accepted non-symmetric matrix")
  }
  match @solvers.ldlt_solve(valid, [1.0]) {
    Err(_) => ()
    Ok(_) => fail("ldlt_solve accepted mismatched right-hand side")
  }
}

///|
test "malformed input: structural rank returns safe fallback without panic" {
  let cases : Array[(String, @core.SparseMatrix[Double])] = [
    ("empty_storage", malformed_empty_storage()),
    ("length_mismatch", malformed_length_mismatch()),
    ("non_monotonic", malformed_non_monotonic()),
    ("wrong_start", malformed_wrong_start()),
    ("negative_column", malformed_negative_column()),
  ]
  for item in cases {
    let (_label, matrix) = item
    assert_eq(@solvers.structural_rank(matrix), 0)
    assert_true(@solvers.is_structurally_singular(matrix))
  }
}

///|
test "malformed input: Jacobi and ILU(0) preconditioners reject malformed CSR" {
  let jacobi_cases : Array[(String, @core.SparseMatrix[Double])] = [
    ("empty_storage", malformed_empty_storage()),
    ("length_mismatch", malformed_length_mismatch()),
    ("non_monotonic", malformed_non_monotonic()),
    ("wrong_start", malformed_wrong_start()),
    ("negative_column", malformed_negative_column()),
    ("out_of_range_column", malformed_out_of_range_column()),
    ("non_finite_diagonal", malformed_non_finite_diagonal()),
    ("non_finite_diagonal_inf", malformed_non_finite_inf_diagonal()),
    ("non_finite_off_diagonal_nan", malformed_non_finite()),
    ("non_finite_off_diagonal_inf", malformed_non_finite_inf()),
    ("zero_diagonal", malformed_zero_diagonal()),
  ]
  for item in jacobi_cases {
    let (label, matrix) = item
    match @solvers.JacobiPreconditioner::from_matrix(matrix) {
      Err(_) => ()
      Ok(_) => fail("JacobiPreconditioner accepted malformed input: \{label}")
    }
  }
  let ilu_cases : Array[(String, @core.SparseMatrix[Double])] = [
    ("empty_storage", malformed_empty_storage()),
    ("length_mismatch", malformed_length_mismatch()),
    ("non_monotonic", malformed_non_monotonic()),
    ("wrong_start", malformed_wrong_start()),
    ("negative_column", malformed_negative_column()),
    ("out_of_range_column", malformed_out_of_range_column()),
    ("non_finite", malformed_non_finite()),
    ("zero_diagonal", malformed_zero_diagonal()),
    ("duplicate_coordinate", malformed_duplicate_coordinate()),
  ]
  for item in ilu_cases {
    let (label, matrix) = item
    match @solvers.ILU0Preconditioner::from_matrix(matrix) {
      Err(_) => ()
      Ok(_) => fail("ILU0Preconditioner accepted malformed input: \{label}")
    }
  }
  let zero = @core.from_dense([[0.0, 0.0], [0.0, 0.0]], 0.0)
  match @solvers.ILU0Preconditioner::from_matrix(zero) {
    Err(_) => ()
    Ok(_) => fail("ILU0Preconditioner accepted zero matrix with no diagonal")
  }
}

///|
test "malformed input: conversion and sparse-op entry points return Err" {
  match @core.from_dense_checked([[1.0, 2.0], [3.0]], 0.0) {
    Err(_) => ()
    Ok(_) => fail("from_dense_checked accepted ragged dense input")
  }
  let bad_coo = @core.CooMatrix::{
    values: [1.0],
    row_indices: [2],
    col_indices: [0],
    rows: 2,
    cols: 2,
  }
  match @core.from_coo_checked(bad_coo) {
    Err(_) => ()
    Ok(_) => fail("from_coo_checked accepted out-of-range COO row")
  }
  let a = @core.from_dense([[1.0, 0.0], [0.0, 2.0]], 0.0)
  let b = @core.from_dense([[1.0, 0.0, 0.0]], 0.0)
  match @ops.add(a, b) {
    Err(_) => ()
    Ok(_) => fail("add accepted mismatched matrix dimensions")
  }
  match @ops.elementwise_mul(a, b) {
    Err(_) => ()
    Ok(_) => fail("elementwise_mul accepted mismatched matrix dimensions")
  }
  match @ops.diag_scale(a, [1.0]) {
    Err(_) => ()
    Ok(_) => fail("diag_scale accepted mismatched diagonal length")
  }
  match @ops.get_row_slice(a, -1, 1) {
    Err(_) => ()
    Ok(_) => fail("get_row_slice accepted negative start")
  }
  match @ops.get_row_slice(a, 0, 3) {
    Err(_) => ()
    Ok(_) => fail("get_row_slice accepted end beyond row count")
  }
  match @ops.get_row_slice(a, 2, 1) {
    Err(_) => ()
    Ok(_) => fail("get_row_slice accepted inverted bounds")
  }
  match @ops.matmul(a, b) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(_) => fail("unexpected matmul error for dimension mismatch")
    Ok(_) => fail("matmul accepted mismatched operands")
  }
  match @core.spmv(malformed_negative_column(), [1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(_) => fail("unexpected spmv error for negative column index")
    Ok(_) => fail("spmv accepted negative column index")
  }
}

///|
fn malformed_tail_out_of_bounds() -> @core.SparseMatrix[Double] {
  @core.SparseMatrix::{
    values: [1.0],
    col_indices: [0],
    row_ptr: [0, 2],
    cols: 1,
  }
}

///|
fn malformed_non_finite_inf() -> @core.SparseMatrix[Double] {
  @core.from_dense([[4.0, 1.0 / 0.0], [1.0, 3.0]], 0.0)
}

///|
fn malformed_expect_legacy_pcg_err(
  result : Result[Array[Double], String],
  expected_message : String,
  label : String,
) -> Unit raise {
  match result {
    Err(message) => assert_eq(message, expected_message)
    Ok(_) => fail("expected legacy pcg_solve Err for \{label}")
  }
}

///|
test "malformed input: legacy pcg_solve rejects malformed CSR with semantic strings" {
  let cases : Array[(String, @core.SparseMatrix[Double], String)] = [
    ("non_monotonic", malformed_non_monotonic(), "Numerical breakdown"),
    ("wrong_start", malformed_wrong_start(), "Numerical breakdown"),
    (
      "tail_out_of_bounds",
      malformed_tail_out_of_bounds(),
      "Numerical breakdown",
    ),
    ("length_mismatch", malformed_length_mismatch(), "Numerical breakdown"),
    ("empty_row_ptr", malformed_empty_storage(), "Numerical breakdown"),
    ("negative_column", malformed_negative_column(), "Dimension mismatch"),
    (
      "out_of_range_column",
      malformed_out_of_range_column(),
      "Dimension mismatch",
    ),
    ("non_finite_nan", malformed_non_finite(), "Numerical breakdown"),
    ("non_finite_inf", malformed_non_finite_inf(), "Numerical breakdown"),
  ]
  for item in cases {
    let (label, matrix, expected) = item
    let rhs = malformed_rhs_for(matrix)
    malformed_expect_legacy_pcg_err(
      @solvers.pcg_solve(matrix, rhs, 1.0e-10, 10),
      expected,
      label,
    )
  }
  let valid = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  malformed_expect_legacy_pcg_err(
    @solvers.pcg_solve(valid, [0.0 / 0.0, 7.0], 1.0e-10, 20),
    "Numerical breakdown",
    "rhs_nan",
  )
  malformed_expect_legacy_pcg_err(
    @solvers.pcg_solve(valid, [1.0 / 0.0, 7.0], 1.0e-10, 20),
    "Numerical breakdown",
    "rhs_inf",
  )
  let solution = @solvers.pcg_solve(valid, [6.0, 7.0], 1.0e-10, 20).unwrap()
  assert_eq(solution.length(), 2)
  assert_true((solution[0] - 1.0).abs() < 1.0e-8)
  assert_true((solution[1] - 2.0).abs() < 1.0e-8)
}

///|
fn malformed_non_finite_inf_diagonal() -> @core.SparseMatrix[Double] {
  @core.from_dense([[1.0 / 0.0, 1.0], [1.0, 3.0]], 0.0)
}

///|
test "malformed input: JacobiPreconditioner rejects non-finite stored values" {
  let cases : Array[(String, @core.SparseMatrix[Double])] = [
    ("off_diagonal_nan", malformed_non_finite()),
    ("off_diagonal_inf", malformed_non_finite_inf()),
    ("diagonal_nan", malformed_non_finite_diagonal()),
    ("diagonal_inf", malformed_non_finite_inf_diagonal()),
  ]
  for item in cases {
    let (label, matrix) = item
    match @solvers.JacobiPreconditioner::from_matrix(matrix) {
      Err(@core.SparseError::NumericalBreakdown) => ()
      Err(_) => fail("unexpected Jacobi error for \{label}")
      Ok(_) => fail("JacobiPreconditioner accepted non-finite input: \{label}")
    }
  }
  let finite = @core.from_dense([[4.0, 1.0], [1.0, 2.0]], 0.0)
  let preconditioner = @solvers.JacobiPreconditioner::from_matrix(finite).unwrap()
  let applied = @solvers.Preconditioner::apply(preconditioner, [8.0, 6.0])
  assert_true((applied[0] - 2.0).abs() < 1.0e-12)
  assert_true((applied[1] - 3.0).abs() < 1.0e-12)
}

///|
test "malformed input: to_dense keeps safe behavior on malformed CSR" {
  let non_monotonic = @core.to_dense(malformed_non_monotonic(), 0.0)
  assert_eq(non_monotonic.length(), 3)
  assert_eq(non_monotonic[0], [1.0, 2.0])
  assert_eq(non_monotonic[1], [0.0, 0.0])
  assert_eq(non_monotonic[2], [0.0, 2.0])

  let out_of_range = @core.to_dense(malformed_out_of_range_column(), 0.0)
  assert_eq(out_of_range.length(), 1)
  assert_eq(out_of_range[0], [0.0, 0.0, 1.0])

  let empty_row_ptr = @core.to_dense(malformed_empty_storage(), 0.0)
  assert_eq(empty_row_ptr.length(), 0)
}

///|
test "malformed input: to_coo keeps safe behavior on malformed CSR" {
  let non_monotonic = @core.to_coo(malformed_non_monotonic())
  assert_eq(non_monotonic.rows, 3)
  assert_eq(non_monotonic.cols, 2)
  assert_eq(non_monotonic.values, [1.0, 2.0, 2.0])
  assert_eq(non_monotonic.row_indices, [0, 0, 2])
  assert_eq(non_monotonic.col_indices, [0, 1, 1])

  let negative = @core.to_coo(malformed_negative_column())
  assert_eq(negative.rows, 1)
  assert_eq(negative.cols, 0)
  assert_eq(negative.values, [1.0])
  assert_eq(negative.row_indices, [0])
  assert_eq(negative.col_indices, [-1])
}

///|
test "malformed input: transpose keeps safe behavior on malformed CSR" {
  let empty_row_ptr = @core.transpose(malformed_empty_storage())
  assert_eq(empty_row_ptr.values.length(), 0)
  assert_eq(empty_row_ptr.col_indices.length(), 0)
  assert_eq(empty_row_ptr.row_ptr, [0])

  let wrong_start = @core.transpose(malformed_wrong_start())
  assert_eq(wrong_start.values, [0.0])
  assert_eq(wrong_start.col_indices, [0])
  assert_eq(wrong_start.row_ptr, [0, 1])

  let out_of_range = @core.transpose(malformed_out_of_range_column())
  assert_eq(out_of_range.values, [1.0])
  assert_eq(out_of_range.col_indices, [0])
  assert_eq(out_of_range.row_ptr, [0, 0, 0, 1])
}

///|
test "malformed input: coo_to_csc keeps safe behavior on malformed COO" {
  let negative_col = @core.CooMatrix::{
    values: [1.0],
    row_indices: [0],
    col_indices: [-1],
    rows: 2,
    cols: 2,
  }
  let dropped = @core.coo_to_csc(negative_col)
  assert_eq(dropped.values.length(), 0)
  assert_eq(dropped.row_indices.length(), 0)
  assert_eq(dropped.col_ptr, [0, 0, 0])
  assert_eq(dropped.rows, 2)
  assert_eq(dropped.cols, 2)

  let out_of_range_row = @core.CooMatrix::{
    values: [1.0],
    row_indices: [5],
    col_indices: [1],
    rows: 2,
    cols: 2,
  }
  let preserved = @core.coo_to_csc(out_of_range_row)
  assert_eq(preserved.values, [1.0])
  assert_eq(preserved.row_indices, [5])
  assert_eq(preserved.col_ptr, [0, 0, 1])
  assert_eq(preserved.rows, 2)
  assert_eq(preserved.cols, 2)

  let shorter_values = @core.CooMatrix::{
    values: [1.0],
    row_indices: [0, 1],
    col_indices: [1, 0],
    rows: 2,
    cols: 2,
  }
  let ignored = @core.coo_to_csc(shorter_values)
  assert_eq(ignored.values, [1.0])
  assert_eq(ignored.row_indices, [0])
  assert_eq(ignored.col_ptr, [0, 0, 1])
}
