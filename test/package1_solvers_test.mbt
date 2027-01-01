///|
fn p1_max_abs_error(actual : Array[Double], expected : Array[Double]) -> Double {
  let mut maximum = 0.0
  for i = 0; i < actual.length(); i = i + 1 {
    let error = (actual[i] - expected[i]).abs()
    if error > maximum {
      maximum = error
    }
  }
  maximum
}

///|
fn p1_empty_matrix() -> @core.SparseMatrix[Double] {
  let dense : Array[Array[Double]] = []
  @core.from_dense(dense, 0.0)
}

///|
fn p1_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn p1_norm(vector : Array[Double]) -> Double {
  let mut squared = 0.0
  for value in vector {
    squared = squared + value * value
  }
  squared.sqrt()
}

///|
fn p1_residual_norm(
  matrix : @core.SparseMatrix[Double],
  b : Array[Double],
  x : Array[Double],
) -> Double {
  let ax = @core.spmv(matrix, x).unwrap()
  let mut squared = 0.0
  for i = 0; i < b.length(); i = i + 1 {
    let difference = b[i] - ax[i]
    squared = squared + difference * difference
  }
  squared.sqrt()
}

///|
fn p1_assert_close(
  actual : Array[Double],
  expected : Array[Double],
  tolerance : Double,
  label : String,
) -> Unit raise {
  assert_eq(actual.length(), expected.length())
  if !(p1_max_abs_error(actual, expected) <= tolerance) {
    fail(label + ": vector mismatch")
  }
}

///|
fn p1_sym_indefinite_matrix() -> @core.SparseMatrix[Double] {
  @core.from_dense([[2.0, 1.0, 0.0], [1.0, -1.0, 1.0], [0.0, 1.0, 2.0]], 0.0)
}

///|
fn p1_nonsym_matrix() -> @core.SparseMatrix[Double] {
  @core.from_dense([[4.0, 1.0, 2.0], [0.0, 3.0, 1.0], [1.0, 0.0, 2.0]], 0.0)
}

///|
fn p1_random_spd(size : Int32, seed : Int32) -> @core.SparseMatrix[Double] {
  let dense : Array[Array[Double]] = []
  let mut state = seed
  for row = 0; row < size; row = row + 1 {
    let values = Array::make(size, 0.0)
    let mut off = 0.0
    for col = 0; col < row; col = col + 1 {
      state = (state * 1103 + 12345) % 32768
      let value = (state % 5 - 2).to_double() / 8.0
      values[col] = value
      off = off + value.abs()
    }
    let diagonal = off + 2.0 + (row % 3).to_double()
    values[row] = diagonal
    dense.push(values)
  }
  for row = 0; row < size; row = row + 1 {
    for col = row + 1; col < size; col = col + 1 {
      dense[row][col] = dense[col][row]
    }
  }
  @core.from_dense(dense, 0.0)
}

///|
fn p1_random_nonsym(size : Int32, seed : Int32) -> @core.SparseMatrix[Double] {
  let dense : Array[Array[Double]] = []
  let mut state = seed
  for row = 0; row < size; row = row + 1 {
    let values = Array::make(size, 0.0)
    let mut off = 0.0
    for col = 0; col < size; col = col + 1 {
      if row != col {
        state = (state * 1103 + 12345) % 32768
        let value = (state % 7 - 3).to_double() / 6.0
        values[col] = value
        off = off + value.abs()
      }
    }
    values[row] = off + 2.0 + (row % 4).to_double()
    dense.push(values)
  }
  @core.from_dense(dense, 0.0)
}

///|
fn p1_rect_consistent_matrix() -> @core.SparseMatrix[Double] {
  @core.from_dense([[1.0, 1.0], [2.0, 0.0], [0.0, 3.0]], 0.0)
}

///|
fn p1_rect_expected() -> Array[Double] {
  [1.0, 1.0]
}

///|
test "package1 FGMRES hand, restart, callback and report" {
  let matrix = p1_nonsym_matrix()
  let expected : Array[Double] = [1.0, 2.0, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let solution = match @solvers.fgmres_solve(matrix, b, 2, 1.0e-10, 60) {
    Ok(value) => value
    Err(_) => fail("FGMRES failed on a non-symmetric 3x3 system")
  }
  p1_assert_close(solution, expected, 1.0e-6, "FGMRES hand solution")
  assert_true(p1_residual_norm(matrix, b, solution) <= 1.0e-8)
  let history : Array[@solvers.SolverIteration] = []
  let solution_cb = match
    @solvers.fgmres_solve_with_callback(matrix, b, 3, 1.0e-10, 60, info => {
      history.push(info)
    }) {
    Ok(value) => value
    Err(_) => fail("FGMRES callback solve failed")
  }
  p1_assert_close(solution_cb, expected, 1.0e-6, "FGMRES callback solution")
  assert_true(history.length() >= 2)
  assert_eq(history[0].iteration, 0)
  assert_true(history[0].relative_residual <= 1.0 + 1.0e-12)
  assert_true(history[history.length() - 1].relative_residual <= 1.0e-8)
  let report = @solvers.fgmres_solve_with_report(matrix, b, 3, 1.0e-10, 60)
  assert_true(report.converged)
  assert_eq(report.method_used, "FGMRES(m)")
  assert_eq(report.preconditioner_name, "Identity")
  assert_true(report.residual_history.length() >= 2)
  assert_true(p1_is_finite(report.final_residual_norm))
  assert_true(report.final_residual_norm <= 1.0e-8)
}

///|
test "package1 FGMRES supports per-step changing preconditioner and Z basis" {
  let matrix = p1_random_nonsym(5, 7)
  let expected : Array[Double] = [1.0, -2.0, 0.5, 3.0, -1.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let steps : Array[Int32] = []
  let apply : (Int32, Array[Double]) -> Array[Double] = (step, vector) => {
    steps.push(step)
    let scale = if step % 2 == 0 { 0.5 } else { 2.0 }
    let result = Array::make(vector.length(), 0.0)
    for i = 0; i < vector.length(); i = i + 1 {
      result[i] = vector[i] / scale
    }
    result
  }
  let solution = match
    @solvers.fgmres_solve_flexible(matrix, b, 3, 1.0e-10, 120, apply) {
    Ok(value) => value
    Err(_) => fail("FGMRES flexible solve failed")
  }
  p1_assert_close(solution, expected, 1.0e-6, "FGMRES flexible")
  assert_true(p1_residual_norm(matrix, b, solution) <= 1.0e-8)
  assert_true(steps.length() >= 2)
  let mut saw_even = false
  let mut saw_odd = false
  for step in steps {
    if step % 2 == 0 {
      saw_even = true
    } else {
      saw_odd = true
    }
  }
  assert_true(saw_even && saw_odd)
  let jacobi = @solvers.JacobiPreconditioner::from_matrix(matrix).unwrap()
  let preconditioned = match
    @solvers.fgmres_solve_with_preconditioner(
      matrix, b, 3, 1.0e-10, 120, jacobi,
    ) {
    Ok(value) => value
    Err(_) => fail("FGMRES preconditioned solve failed")
  }
  p1_assert_close(preconditioned, expected, 1.0e-6, "FGMRES Jacobi")
  let report = @solvers.fgmres_solve_with_report_preconditioned(
    matrix, b, 3, 1.0e-10, 120, jacobi,
  )
  assert_true(report.converged)
  assert_eq(report.method_used, "FGMRES(m)")
  assert_eq(report.preconditioner_name, "Jacobi")
}

///|
test "package1 FGMRES edge cases and malformed inputs" {
  let matrix = p1_nonsym_matrix()
  let zero : Array[Double] = [0.0, 0.0, 0.0]
  let zero_solution = match
    @solvers.fgmres_solve(matrix, zero, 3, 1.0e-10, 20) {
    Ok(value) => value
    Err(_) => fail("FGMRES zero rhs failed")
  }
  assert_eq(zero_solution, zero)
  let empty = p1_empty_matrix()
  let empty_b : Array[Double] = []
  let empty_solution = match
    @solvers.fgmres_solve(empty, empty_b, 2, 1.0e-10, 10) {
    Ok(value) => value
    Err(_) => fail("FGMRES empty system failed")
  }
  assert_eq(empty_solution, empty_b)
  let wide = @core.from_dense([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], 0.0)
  match @solvers.fgmres_solve(wide, [1.0, 2.0], 2, 1.0e-10, 10) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("FGMRES rectangular should return DimensionMismatch")
  }
  match @solvers.fgmres_solve(matrix, [1.0, 2.0], 2, 1.0e-10, 10) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("FGMRES length mismatch should fail")
  }
  match @solvers.fgmres_solve(matrix, [1.0, 0.0 / 0.0, 1.0], 2, 1.0e-10, 10) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("FGMRES non-finite rhs should fail")
  }
  match @solvers.fgmres_solve(matrix, [1.0, 2.0, 3.0], 0, 1.0e-10, 10) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("FGMRES restart=0 should fail")
  }
  let bad : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 2,
  }
  match @solvers.fgmres_solve(bad, [1.0, 2.0], 2, 1.0e-10, 10) {
    Err(_) => ()
    Ok(_) => fail("FGMRES malformed CSR should fail")
  }
  let singular = @core.from_dense([[1.0, 1.0], [1.0, 1.0]], 0.0)
  match @solvers.fgmres_solve(singular, [1.0, 0.0], 2, 1.0e-10, 20) {
    Err(_) => ()
    Ok(_) => fail("FGMRES singular inconsistent system should fail")
  }
}

///|
test "package1 MINRES indefinite, x0, zero rhs, callback and report" {
  let matrix = p1_sym_indefinite_matrix()
  let expected : Array[Double] = [1.0, -2.0, 0.5]
  let b = @core.spmv(matrix, expected).unwrap()
  let solution = match @solvers.minres_solve(matrix, b, 1.0e-10, 80) {
    Ok(value) => value
    Err(_) => fail("MINRES failed on symmetric indefinite system")
  }
  p1_assert_close(solution, expected, 1.0e-6, "MINRES hand solution")
  assert_true(p1_residual_norm(matrix, b, solution) <= 1.0e-8)
  let from_x0 = match
    @solvers.minres_solve_with_x0(matrix, b, expected, 1.0e-10, 80) {
    Ok(value) => value
    Err(_) => fail("MINRES with exact x0 failed")
  }
  p1_assert_close(from_x0, expected, 1.0e-10, "MINRES x0")
  let zero : Array[Double] = [0.0, 0.0, 0.0]
  let zero_solution = match @solvers.minres_solve(matrix, zero, 1.0e-10, 20) {
    Ok(value) => value
    Err(_) => fail("MINRES zero rhs failed")
  }
  assert_eq(zero_solution, zero)
  let history : Array[@solvers.SolverIteration] = []
  let cb_solution = match
    @solvers.minres_solve_with_callback(matrix, b, 1.0e-10, 80, info => {
      history.push(info)
    }) {
    Ok(value) => value
    Err(_) => fail("MINRES callback failed")
  }
  p1_assert_close(cb_solution, expected, 1.0e-6, "MINRES callback")
  assert_true(history.length() >= 2)
  assert_eq(history[0].iteration, 0)
  let report = @solvers.minres_solve_with_report(matrix, b, 1.0e-10, 80)
  assert_true(report.converged)
  assert_eq(report.method_used, "MINRES")
  assert_eq(report.preconditioner_name, "None")
  assert_true(report.final_residual_norm <= 1.0e-8)
}

///|
test "package1 MINRES random SPD, singular and malformed cases" {
  let matrix = p1_random_spd(6, 13)
  let expected : Array[Double] = [1.0, -1.0, 2.0, 0.5, -0.5, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let solution = match @solvers.minres_solve(matrix, b, 1.0e-10, 150) {
    Ok(value) => value
    Err(_) => fail("MINRES random SPD failed")
  }
  p1_assert_close(solution, expected, 1.0e-5, "MINRES random SPD")
  let nonsym = p1_nonsym_matrix()
  let nonsym_b = @core.spmv(nonsym, [1.0, 2.0, 3.0]).unwrap()
  match @solvers.minres_solve(nonsym, nonsym_b, 1.0e-10, 20) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("MINRES non-symmetric should fail")
  }
  let singular = @core.from_dense([[1.0, 1.0], [1.0, 1.0]], 0.0)
  match @solvers.minres_solve(singular, [1.0, 0.0], 1.0e-10, 20) {
    Err(_) => ()
    Ok(_) => fail("MINRES singular inconsistent system should fail")
  }
  let empty = p1_empty_matrix()
  let empty_solution = match @solvers.minres_solve(empty, [], 1.0e-10, 10) {
    Ok(value) => value
    Err(_) => fail("MINRES empty system failed")
  }
  assert_eq(empty_solution, [])
  let wide = @core.from_dense([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], 0.0)
  match @solvers.minres_solve(wide, [1.0, 2.0], 1.0e-10, 10) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("MINRES rectangular should fail")
  }
  let non_finite_b = b.copy()
  non_finite_b[0] = 0.0 / 0.0
  match @solvers.minres_solve(matrix, non_finite_b, 1.0e-10, 10) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("MINRES non-finite rhs should fail")
  }
}

///|
test "package1 LSQR rectangular consistent and inconsistent references" {
  let matrix = p1_rect_consistent_matrix()
  let expected = p1_rect_expected()
  let b = @core.spmv(matrix, expected).unwrap()
  let solution = match @solvers.lsqr_solve(matrix, b, 1.0e-12, 40) {
    Ok(value) => value
    Err(_) => fail("LSQR consistent rectangular failed")
  }
  p1_assert_close(solution, expected, 1.0e-7, "LSQR consistent")
  let inconsistent_b : Array[Double] = [1.0, 0.0, 0.0]
  let least_squares = match
    @solvers.lsqr_solve(matrix, inconsistent_b, 1.0e-12, 40) {
    Ok(value) => value
    Err(_) => fail("LSQR inconsistent rectangular failed")
  }
  let reference : Array[Double] = [9.0 / 49.0, 4.0 / 49.0]
  p1_assert_close(least_squares, reference, 1.0e-6, "LSQR least squares")
  let residual = Array::make(3, 0.0)
  let ax = @core.spmv(matrix, least_squares).unwrap()
  for i = 0; i < 3; i = i + 1 {
    residual[i] = inconsistent_b[i] - ax[i]
  }
  let atr = @core.transpose_mul(matrix, residual).unwrap()
  assert_true(p1_norm(atr) <= 1.0e-8)
  let history : Array[@solvers.SolverIteration] = []
  let cb = match
    @solvers.lsqr_solve_with_callback(matrix, inconsistent_b, 1.0e-12, 40, info => {
      history.push(info)
    }) {
    Ok(value) => value
    Err(_) => fail("LSQR callback failed")
  }
  p1_assert_close(cb, reference, 1.0e-6, "LSQR callback")
  assert_true(history.length() >= 2)
  assert_eq(history[0].iteration, 0)
  let report = @solvers.lsqr_solve_with_report(matrix, b, 1.0e-12, 40)
  assert_true(report.converged)
  assert_eq(report.method_used, "LSQR")
  assert_eq(report.preconditioner_name, "None")
}

///|
test "package1 LSQR empty, malformed, non-finite and random rectangular" {
  let empty0 = p1_empty_matrix()
  let empty_solution = match @solvers.lsqr_solve(empty0, [], 1.0e-10, 20) {
    Ok(value) => value
    Err(_) => fail("LSQR 0x0 failed")
  }
  assert_eq(empty_solution, [])
  let zero_cols : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0, 0, 0],
    cols: 0,
  }
  let zero_cols_solution = match
    @solvers.lsqr_solve(zero_cols, [1.0, 2.0], 1.0e-10, 20) {
    Ok(value) => value
    Err(_) => fail("LSQR m x 0 failed")
  }
  assert_eq(zero_cols_solution, [])
  let zero_rows : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 3,
  }
  let zero_rows_solution = match
    @solvers.lsqr_solve(zero_rows, [], 1.0e-10, 20) {
    Ok(value) => value
    Err(_) => fail("LSQR 0 x n failed")
  }
  assert_eq(zero_rows_solution, [0.0, 0.0, 0.0])
  let matrix = p1_rect_consistent_matrix()
  match @solvers.lsqr_solve(matrix, [1.0], 1.0e-10, 20) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("LSQR rhs mismatch should fail")
  }
  match @solvers.lsqr_solve(matrix, [1.0, 0.0 / 0.0, 2.0], 1.0e-10, 20) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("LSQR non-finite rhs should fail")
  }
  match @solvers.lsqr_solve(matrix, [1.0, 2.0, 3.0], 0.0, 20) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("LSQR invalid tol should fail")
  }
  let bad : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 2,
  }
  match @solvers.lsqr_solve(bad, [1.0, 2.0], 1.0e-10, 20) {
    Err(_) => ()
    Ok(_) => fail("LSQR malformed CSR should fail")
  }
  // Fixed-seed rank-full overdetermined system.
  let rows = 6
  let cols = 3
  let dense : Array[Array[Double]] = []
  let mut state = 99
  for row = 0; row < rows; row = row + 1 {
    let values = Array::make(cols, 0.0)
    for col = 0; col < cols; col = col + 1 {
      state = (state * 1103 + 12345) % 32768
      values[col] = (state % 7 - 3).to_double() / 4.0
    }
    if row < cols {
      values[row] = values[row] + 5.0
    }
    dense.push(values)
  }
  let random_matrix = @core.from_dense(dense, 0.0)
  let expected : Array[Double] = [1.0, -2.0, 0.5]
  let b_random = @core.spmv(random_matrix, expected).unwrap()
  let solution = match
    @solvers.lsqr_solve(random_matrix, b_random, 1.0e-12, 80) {
    Ok(value) => value
    Err(_) => fail("LSQR random rectangular failed")
  }
  p1_assert_close(solution, expected, 1.0e-6, "LSQR random")
  let x0 : Array[Double] = [0.5, 0.5, 0.5]
  let shifted = match
    @solvers.lsqr_solve_with_x0(random_matrix, b_random, x0, 1.0e-12, 80) {
    Ok(value) => value
    Err(_) => fail("LSQR x0 solve failed")
  }
  p1_assert_close(shifted, expected, 1.0e-6, "LSQR x0")
  let singular = @core.from_dense([[1.0, 2.0], [2.0, 4.0], [3.0, 6.0]], 0.0)
  let singular_b : Array[Double] = [1.0, 2.0, 3.0]
  let singular_solution = match
    @solvers.lsqr_solve(singular, singular_b, 1.0e-10, 50) {
    Ok(value) => value
    Err(_) => fail("LSQR rank-deficient consistent system failed")
  }
  let ax = @core.spmv(singular, singular_solution).unwrap()
  let mut diff_sq = 0.0
  for i = 0; i < 3; i = i + 1 {
    let difference = singular_b[i] - ax[i]
    diff_sq = diff_sq + difference * difference
  }
  assert_true(diff_sq.sqrt() <= 1.0e-6)
}

///|
test "package1 TFQMR hand, callback, report, random and edge cases" {
  let matrix = p1_nonsym_matrix()
  let expected : Array[Double] = [1.0, 2.0, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let solution = match @solvers.tfqmr_solve(matrix, b, 1.0e-10, 80) {
    Ok(value) => value
    Err(_) => fail("TFQMR failed on non-symmetric 3x3")
  }
  p1_assert_close(solution, expected, 1.0e-6, "TFQMR hand")
  assert_true(p1_residual_norm(matrix, b, solution) <= 1.0e-8)
  let history : Array[@solvers.SolverIteration] = []
  let cb = match
    @solvers.tfqmr_solve_with_callback(matrix, b, 1.0e-10, 80, info => {
      history.push(info)
    }) {
    Ok(value) => value
    Err(_) => fail("TFQMR callback failed")
  }
  p1_assert_close(cb, expected, 1.0e-6, "TFQMR callback")
  assert_true(history.length() >= 2)
  assert_eq(history[0].iteration, 0)
  let report = @solvers.tfqmr_solve_with_report(matrix, b, 1.0e-10, 80)
  assert_true(report.converged)
  assert_eq(report.method_used, "TFQMR")
  assert_eq(report.preconditioner_name, "None")
  let random_matrix = p1_random_nonsym(5, 21)
  let random_expected : Array[Double] = [1.0, -2.0, 0.5, 3.0, -1.0]
  let random_b = @core.spmv(random_matrix, random_expected).unwrap()
  let random_solution = match
    @solvers.tfqmr_solve(random_matrix, random_b, 1.0e-8, 120) {
    Ok(value) => value
    Err(_) => fail("TFQMR random system failed")
  }
  p1_assert_close(random_solution, random_expected, 1.0e-5, "TFQMR random")
  let zero : Array[Double] = [0.0, 0.0, 0.0]
  let zero_solution = match @solvers.tfqmr_solve(matrix, zero, 1.0e-10, 20) {
    Ok(value) => value
    Err(_) => fail("TFQMR zero rhs failed")
  }
  assert_eq(zero_solution, zero)
  let empty = p1_empty_matrix()
  let empty_solution = match @solvers.tfqmr_solve(empty, [], 1.0e-10, 20) {
    Ok(value) => value
    Err(_) => fail("TFQMR empty failed")
  }
  assert_eq(empty_solution, [])
  let wide = @core.from_dense([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], 0.0)
  match @solvers.tfqmr_solve(wide, [1.0, 2.0], 1.0e-10, 20) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("TFQMR rectangular should fail")
  }
  match @solvers.tfqmr_solve(matrix, [1.0, 2.0], 1.0e-10, 20) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("TFQMR rhs mismatch should fail")
  }
  match @solvers.tfqmr_solve(matrix, [1.0, 0.0 / 0.0, 1.0], 1.0e-10, 20) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("TFQMR non-finite rhs should fail")
  }
  let singular = @core.from_dense([[1.0, 1.0], [1.0, 1.0]], 0.0)
  match @solvers.tfqmr_solve(singular, [1.0, 0.0], 1.0e-10, 20) {
    Err(_) => ()
    Ok(_) => fail("TFQMR singular inconsistent system should fail")
  }
  let bad : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 2,
  }
  match @solvers.tfqmr_solve(bad, [1.0, 2.0], 1.0e-10, 20) {
    Err(_) => ()
    Ok(_) => fail("TFQMR malformed CSR should fail")
  }
}

///|
test "package1 solver matrix validation edges for all four solvers" {
  let non_finite = @core.from_dense([[1.0, 0.0 / 0.0], [0.0, 2.0]], 0.0)
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0, 1],
    row_ptr: [0, 1, 3],
    cols: 2,
  }
  let invalid_b : Array[Double] = [1.0, 1.0]
  match @solvers.fgmres_solve(non_finite, invalid_b, 2, 1.0e-10, 10) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("FGMRES non-finite matrix should fail")
  }
  match @solvers.fgmres_solve(malformed, invalid_b, 2, 1.0e-10, 10) {
    Err(_) => ()
    Ok(_) => fail("FGMRES malformed matrix should fail")
  }
  match @solvers.minres_solve(non_finite, invalid_b, 1.0e-10, 10) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("MINRES non-finite matrix should fail")
  }
  match @solvers.minres_solve(malformed, invalid_b, 1.0e-10, 10) {
    Err(_) => ()
    Ok(_) => fail("MINRES malformed matrix should fail")
  }
  let non_symmetric = @core.from_dense([[1.0, 2.0], [0.0, 1.0]], 0.0)
  match @solvers.minres_solve(non_symmetric, [1.0, 1.0], 1.0e-10, 10) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("MINRES non-symmetric matrix should fail")
  }
  let non_finite_rect : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 0.0 / 0.0, 2.0],
    col_indices: [0, 0, 1],
    row_ptr: [0, 2, 3],
    cols: 2,
  }
  match @solvers.lsqr_solve(non_finite_rect, [1.0, 2.0], 1.0e-10, 10) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("LSQR non-finite matrix should fail")
  }
  match @solvers.lsqr_solve(malformed, invalid_b, 1.0e-10, 10) {
    Err(_) => ()
    Ok(_) => fail("LSQR malformed matrix should fail")
  }
  match @solvers.tfqmr_solve(non_finite, invalid_b, 1.0e-10, 10) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("TFQMR non-finite matrix should fail")
  }
  match @solvers.tfqmr_solve(malformed, invalid_b, 1.0e-10, 10) {
    Err(_) => ()
    Ok(_) => fail("TFQMR malformed matrix should fail")
  }
  let zero_pivot = @core.from_dense([[0.0, 0.0], [0.0, 1.0]], 0.0)
  let rhs : Array[Double] = [1.0, 1.0]
  assert_true(@solvers.fgmres_solve(zero_pivot, rhs, 2, 1.0e-10, 20) is Err(_))
  assert_true(@solvers.minres_solve(zero_pivot, rhs, 1.0e-10, 20) is Err(_))
  assert_true(@solvers.tfqmr_solve(zero_pivot, rhs, 1.0e-10, 20) is Err(_))
}

///|
test "package1 root facade reexports new solvers, preconditioners and sparse LU" {
  let matrix = p1_nonsym_matrix()
  let expected : Array[Double] = [1.0, 2.0, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  assert_true(@root.fgmres_solve(matrix, b, 3, 1.0e-10, 80) is Ok(_))
  assert_true(@root.tfqmr_solve(matrix, b, 1.0e-10, 80) is Ok(_))
  let indefinite = @core.from_dense(
    [[2.0, 1.0, 0.0], [1.0, -1.0, 1.0], [0.0, 1.0, 2.0]],
    0.0,
  )
  let x_indef : Array[Double] = [1.0, -2.0, 0.5]
  let b_indef = @core.spmv(indefinite, x_indef).unwrap()
  assert_true(@root.minres_solve(indefinite, b_indef, 1.0e-10, 80) is Ok(_))
  let rect = @core.from_dense([[1.0, 1.0], [2.0, 0.0], [0.0, 3.0]], 0.0)
  let rect_b = @core.spmv(rect, [1.0, 1.0]).unwrap()
  assert_true(@root.lsqr_solve(rect, rect_b, 1.0e-10, 40) is Ok(_))
  let lu = @root.sparse_lu_solve(matrix, b)
  assert_true(lu is Ok(_))
  let ilut = @root.ILUTPreconditioner::from_matrix(matrix, 2, 1.0e-5)
  assert_true(ilut is Ok(_))
  let block = @root.BlockJacobiPreconditioner::from_matrix(indefinite, 1)
  assert_true(block is Ok(_))
  let poly = @root.PolynomialPreconditioner::from_matrix(indefinite, 2)
  assert_true(poly is Ok(_))
}
