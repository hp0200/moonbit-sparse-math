///|
fn f3_max_abs_error(actual : Array[Double], expected : Array[Double]) -> Double {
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
fn f3_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn f3_residual_norm(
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
fn f3_norm(vector : Array[Double]) -> Double {
  let mut squared = 0.0
  for value in vector {
    squared = squared + value * value
  }
  squared.sqrt()
}

///|
fn f3_assert_vec_close(
  actual : Array[Double],
  expected : Array[Double],
  tolerance : Double,
  label : String,
) -> Unit raise {
  assert_eq(actual.length(), expected.length())
  if f3_max_abs_error(actual, expected) > tolerance {
    fail("\{label}: vector mismatch")
  }
}

///|
fn f3_dense_lower_factor(dense : Array[Array[Double]]) -> Array[Array[Double]] {
  let n = dense.length()
  let lower : Array[Array[Double]] = []
  for _i = 0; _i < n; _i = _i + 1 {
    lower.push(Array::make(n, 0.0))
  }
  for i = 0; i < n; i = i + 1 {
    for j = 0; j < i; j = j + 1 {
      if dense[i][j] != 0.0 {
        let mut sum = dense[i][j]
        for k = 0; k < j; k = k + 1 {
          sum = sum - lower[i][k] * lower[j][k]
        }
        lower[i][j] = sum / lower[j][j]
      }
    }
    let mut diagonal = dense[i][i]
    for k = 0; k < i; k = k + 1 {
      diagonal = diagonal - lower[i][k] * lower[i][k]
    }
    lower[i][i] = diagonal.sqrt()
  }
  lower
}

///|
fn f3_dense_ic0_apply(
  dense : Array[Array[Double]],
  r : Array[Double],
) -> Array[Double] {
  let n = dense.length()
  let lower = f3_dense_lower_factor(dense)
  let y = Array::make(n, 0.0)
  for row = 0; row < n; row = row + 1 {
    let mut sum = r[row]
    for col = 0; col < row; col = col + 1 {
      sum = sum - lower[row][col] * y[col]
    }
    y[row] = sum / lower[row][row]
  }
  let x = Array::make(n, 0.0)
  let mut row = n - 1
  while row >= 0 {
    let mut sum = y[row]
    for col = row + 1; col < n; col = col + 1 {
      sum = sum - lower[col][row] * x[col]
    }
    x[row] = sum / lower[row][row]
    row = row - 1
  }
  x
}

///|
fn f3_dense_ssor_apply(
  dense : Array[Array[Double]],
  omega : Double,
  r : Array[Double],
) -> Array[Double] {
  let n = dense.length()
  let y = Array::make(n, 0.0)
  for row = 0; row < n; row = row + 1 {
    let mut sum = r[row]
    for col = 0; col < row; col = col + 1 {
      sum = sum - omega * dense[row][col] * y[col]
    }
    y[row] = sum / dense[row][row]
  }
  let z = Array::make(n, 0.0)
  for row = 0; row < n; row = row + 1 {
    z[row] = dense[row][row] * y[row]
  }
  let x = Array::make(n, 0.0)
  let mut row = n - 1
  while row >= 0 {
    let mut sum = z[row]
    for col = row + 1; col < n; col = col + 1 {
      sum = sum - omega * dense[row][col] * x[col]
    }
    x[row] = sum / dense[row][row]
    row = row - 1
  }
  let scale = omega * (2.0 - omega)
  for index = 0; index < n; index = index + 1 {
    x[index] = x[index] * scale
  }
  x
}

///|
fn f3_nonsymmetric_matrix() -> @core.SparseMatrix[Double] {
  @core.from_dense([[4.0, 1.0, 2.0], [0.0, 3.0, 1.0], [1.0, 0.0, 2.0]], 0.0)
}

///|
fn f3_spd_tridiagonal(n : Int32) -> @core.SparseMatrix[Double] {
  let dense : Array[Array[Double]] = []
  for row_index = 0; row_index < n; row_index = row_index + 1 {
    let row = Array::make(n, 0.0)
    row[row_index] = 4.0
    if row_index > 0 {
      row[row_index - 1] = -1.0
    }
    if row_index + 1 < n {
      row[row_index + 1] = -1.0
    }
    dense.push(row)
  }
  @core.from_dense(dense, 0.0)
}

///|
fn f3_random_nonsymmetric_matrix(
  n : Int32,
  seed : Int32,
) -> @core.SparseMatrix[Double] {
  let dense : Array[Array[Double]] = []
  let mut state = seed
  for row_index = 0; row_index < n; row_index = row_index + 1 {
    let row = Array::make(n, 0.0)
    let mut off_abs = 0.0
    for col_index = 0; col_index < n; col_index = col_index + 1 {
      if row_index != col_index {
        state = (state * 1103 + 12345) % 32768
        let value = (state % 7 - 3).to_double() / 4.0
        row[col_index] = value
        off_abs = off_abs + value.abs()
      }
    }
    row[row_index] = off_abs + 2.0 + (row_index % 3).to_double()
    dense.push(row)
  }
  @core.from_dense(dense, 0.0)
}

///|
test "f3-1 bicgstab solves hand and dense-reference non-symmetric systems" {
  let matrix = f3_nonsymmetric_matrix()
  let expected : Array[Double] = [1.0, 2.0, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let solution = match @solvers.bicgstab_solve(matrix, b, 1.0e-10, 50) {
    Ok(value) => value
    Err(_) => fail("BiCGSTAB failed on a non-symmetric 3x3 system")
  }
  f3_assert_vec_close(solution, expected, 1.0e-6, "BiCGSTAB hand solution")
  assert_true(f3_residual_norm(matrix, b, solution) < 1.0e-8)
  let (solution_iter, iterations) = match
    @solvers.bicgstab_solve_with_iterations(matrix, b, 1.0e-10, 50) {
    Ok(value) => value
    Err(_) => fail("BiCGSTAB with iterations failed")
  }
  f3_assert_vec_close(solution_iter, solution, 1.0e-12, "BiCGSTAB iterations")
  assert_true(iterations > 0)

  let upper_dense : Array[Array[Double]] = [
    [2.0, 1.0, 0.0],
    [0.0, 3.0, 1.0],
    [0.0, 0.0, 4.0],
  ]
  let upper = @core.from_dense(upper_dense, 0.0)
  let upper_expected : Array[Double] = [1.0, 2.0, 3.0]
  let upper_b = @core.spmv(upper, upper_expected).unwrap()
  let upper_x = match @solvers.bicgstab_solve(upper, upper_b, 1.0e-12, 20) {
    Ok(value) => value
    Err(_) => fail("BiCGSTAB failed on upper triangular matrix")
  }
  f3_assert_vec_close(upper_x, upper_expected, 1.0e-9, "BiCGSTAB triangular")

  let dense = [[5.0, -1.0, 0.0], [2.0, 4.0, -1.0], [0.0, 3.0, 6.0]]
  let dense_matrix = @core.from_dense(dense, 0.0)
  let dense_expected : Array[Double] = [0.5, -1.5, 2.0]
  let dense_b = @core.spmv(dense_matrix, dense_expected).unwrap()
  let dense_x = match
    @solvers.bicgstab_solve(dense_matrix, dense_b, 1.0e-12, 50) {
    Ok(value) => value
    Err(_) => fail("BiCGSTAB failed on dense-reference matrix")
  }
  f3_assert_vec_close(dense_x, dense_expected, 1.0e-7, "BiCGSTAB dense ref")
}

///|
test "f3-1 bicgstab callback and fixed-seed random systems" {
  let matrix = f3_nonsymmetric_matrix()
  let expected : Array[Double] = [1.0, 2.0, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let history : Array[@solvers.SolverIteration] = []
  let solution = match
    @solvers.bicgstab_solve_with_callback(matrix, b, 1.0e-10, 50, info => {
      history.push(info)
    }) {
    Ok(value) => value
    Err(_) => fail("BiCGSTAB callback solve failed")
  }
  assert_true(f3_max_abs_error(solution, expected) < 1.0e-6)
  assert_true(history.length() >= 2)
  assert_eq(history[0].iteration, 0)
  assert_true((history[0].relative_residual - 1.0).abs() < 1.0e-12)
  assert_true(f3_is_finite(history[0].residual_norm))
  let last = history[history.length() - 1]
  assert_true(last.iteration + 1 == history.length())
  assert_true(last.relative_residual <= 1.0e-8)
  for info in history {
    assert_true(f3_is_finite(info.residual_norm))
    assert_true(f3_is_finite(info.relative_residual))
    assert_true(info.residual_norm >= 0.0)
  }

  for seed = 1; seed <= 3; seed = seed + 1 {
    let random_matrix = f3_random_nonsymmetric_matrix(5, seed)
    let expected_random : Array[Double] = [1.0, -2.0, 0.5, 3.0, -1.0]
    let random_b = @core.spmv(random_matrix, expected_random).unwrap()
    let random_x = match
      @solvers.bicgstab_solve(random_matrix, random_b, 1.0e-10, 200) {
      Ok(value) => value
      Err(_) => fail("BiCGSTAB failed on fixed-seed random matrix")
    }
    assert_true(f3_residual_norm(random_matrix, random_b, random_x) < 1.0e-8)
    assert_true(f3_max_abs_error(random_x, expected_random) < 1.0e-5)
  }

  let zero_b = Array::make(3, 0.0)
  let zero_x = match @solvers.bicgstab_solve(matrix, zero_b, 1.0e-10, 10) {
    Ok(value) => value
    Err(_) => fail("BiCGSTAB rejected a zero right-hand side")
  }
  assert_true(f3_max_abs_error(zero_x, zero_b) < 1.0e-12)
}

///|
test "f3-1 bicgstab reports validation, singular, breakdown, and iteration errors" {
  let matrix = f3_nonsymmetric_matrix()
  let b = [12.0, 9.0, 7.0]
  match @solvers.bicgstab_solve(matrix, [1.0, 2.0], 1.0e-10, 20) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(_) => fail("unexpected error for BiCGSTAB dimension mismatch")
    Ok(_) => fail("BiCGSTAB accepted mismatched right-hand side")
  }
  let wide = @core.from_dense([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], 0.0)
  match @solvers.bicgstab_solve(wide, [1.0, 2.0], 1.0e-10, 20) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(_) => fail("unexpected error for non-square BiCGSTAB input")
    Ok(_) => fail("BiCGSTAB accepted non-square matrix")
  }
  match @solvers.bicgstab_solve(matrix, b, 0.0, 20) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    Err(_) => fail("unexpected error for zero BiCGSTAB tolerance")
    Ok(_) => fail("BiCGSTAB accepted zero tolerance")
  }
  match @solvers.bicgstab_solve(matrix, b, 1.0e-10, 0) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    Err(_) => fail("unexpected error for zero BiCGSTAB max_iter")
    Ok(_) => fail("BiCGSTAB accepted zero max_iter")
  }
  let nan_b : Array[Double] = [1.0, 0.0 / 0.0, 2.0]
  match @solvers.bicgstab_solve(matrix, nan_b, 1.0e-10, 20) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    Err(_) => fail("unexpected error for non-finite BiCGSTAB rhs")
    Ok(_) => fail("BiCGSTAB accepted non-finite rhs")
  }
  let nan_matrix = @core.from_dense(
    [[4.0, 0.0 / 0.0, 0.0], [0.0, 3.0, 0.0], [0.0, 0.0, 2.0]],
    0.0,
  )
  match @solvers.bicgstab_solve(nan_matrix, b, 1.0e-10, 20) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    Err(_) => fail("unexpected error for non-finite BiCGSTAB matrix")
    Ok(_) => fail("BiCGSTAB accepted non-finite matrix")
  }
  let singular = @core.from_dense([[1.0, 0.0], [1.0, 0.0]], 0.0)
  match @solvers.bicgstab_solve(singular, [1.0, 2.0], 1.0e-10, 20) {
    Err(@core.SparseError::StructuralSingular) => ()
    Err(_) => fail("unexpected error for structurally singular BiCGSTAB")
    Ok(_) => fail("BiCGSTAB accepted structurally singular matrix")
  }
  let singular_values = @core.from_dense([[1.0, 1.0], [1.0, 1.0]], 0.0)
  match @solvers.bicgstab_solve(singular_values, [1.0, 2.0], 1.0e-10, 20) {
    Err(_) => ()
    Ok(solution) => {
      assert_true(f3_is_finite(solution[0]))
      assert_true(f3_is_finite(solution[1]))
      fail("BiCGSTAB silently accepted singular inconsistent system")
    }
  }
  let identity = @core.from_dense(
    [[1.0, 0.0, 0.0], [0.0, 2.0, 0.0], [0.0, 0.0, 3.0]],
    0.0,
  )
  match @solvers.bicgstab_solve(identity, [1.0, 1.0, 1.0], 1.0e-14, 1) {
    Err(_) => ()
    Ok(_) => fail("BiCGSTAB unexpectedly converged within one iteration")
  }
}

///|
test "f3-5 iterative solver report captures success and failure details" {
  let spd = @core.from_dense(
    [[4.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]],
    0.0,
  )
  let b = [1.0, 2.0, 3.0]
  let report = @solvers.pcg_solve_typed_with_report(spd, b, 1.0e-10, 100)
  assert_true(report.converged)
  assert_eq(report.method_used, "PCG")
  assert_eq(report.failure_reason, "converged")
  match report.error {
    None => ()
    Some(_) => fail("converged report should have no error")
  }
  assert_eq(report.preconditioner_name, "Jacobi")
  assert_eq(report.matrix_nnz, spd.values.length())
  assert_true(report.iterations > 0)
  assert_eq(report.residual_history.length(), report.iterations + 1)
  assert_eq(
    report.preconditioned_residual_history.length(),
    report.residual_history.length(),
  )
  for value in report.residual_history {
    assert_true(f3_is_finite(value))
    assert_true(value >= 0.0)
  }
  for value in report.preconditioned_residual_history {
    assert_true(f3_is_finite(value))
    assert_true(value >= 0.0)
  }
  assert_true((report.initial_residual_norm - f3_norm(b)).abs() < 1.0e-12)
  assert_true(
    (report.final_residual_norm - f3_residual_norm(spd, b, report.solution)).abs() <
    1.0e-8,
  )
  assert_true(f3_is_finite(report.elapsed_ms))
  assert_true(report.elapsed_ms >= 0.0)
  let reference = @solvers.pcg_solve_typed(spd, b, 1.0e-10, 100).unwrap()
  f3_assert_vec_close(report.solution, reference, 1.0e-9, "report PCG solution")

  let ssor = @solvers.SSORPreconditioner::from_matrix(spd, 1.0).unwrap()
  let ssor_report = @solvers.pcg_solve_with_report(spd, b, 1.0e-10, 100, ssor)
  assert_true(ssor_report.converged)
  assert_eq(ssor_report.preconditioner_name, "SSOR")
  assert_eq(
    ssor_report.preconditioned_residual_history.length(),
    ssor_report.residual_history.length(),
  )
  let applied_b = @solvers.Preconditioner::apply(ssor, b)
  assert_true(
    (ssor_report.preconditioned_residual_history[0] - f3_norm(applied_b)).abs() <
    1.0e-10,
  )

  let not_converged = @solvers.pcg_solve_typed_with_report(spd, b, 1.0e-12, 1)
  assert_false(not_converged.converged)
  assert_eq(not_converged.failure_reason, "not_converged")
  match not_converged.error {
    Some(error) => assert_eq(error, @core.SparseError::NotConverged)
    None => fail("failed report should carry an error")
  }
  assert_eq(not_converged.iterations, 1)

  let dimension_failure = @solvers.pcg_solve_typed_with_report(
    spd,
    [1.0],
    1.0e-10,
    10,
  )
  assert_false(dimension_failure.converged)
  assert_eq(dimension_failure.failure_reason, "dimension_mismatch")
  match dimension_failure.error {
    Some(error) => assert_eq(error, @core.SparseError::DimensionMismatch)
    None => fail("dimension failure should carry DimensionMismatch")
  }

  let singular = @core.from_dense([[1.0, 0.0], [1.0, 0.0]], 0.0)
  let singular_report = @solvers.pcg_solve_typed_with_report(
    singular,
    [1.0, 2.0],
    1.0e-10,
    10,
  )
  assert_false(singular_report.converged)
  assert_eq(singular_report.failure_reason, "structural_singular")
  match singular_report.error {
    Some(error) => assert_eq(error, @core.SparseError::StructuralSingular)
    None => fail("singular report should carry StructuralSingular")
  }

  let matrix = f3_nonsymmetric_matrix()
  let rhs = @core.spmv(matrix, [1.0, 2.0, 3.0]).unwrap()
  let bi_report = @solvers.bicgstab_solve_with_report(matrix, rhs, 1.0e-10, 50)
  assert_true(bi_report.converged)
  assert_eq(bi_report.method_used, "BiCGSTAB")
  assert_eq(bi_report.preconditioner_name, "None")
  assert_eq(bi_report.failure_reason, "converged")
  assert_eq(bi_report.matrix_nnz, matrix.values.length())
  assert_eq(bi_report.residual_history.length(), bi_report.iterations + 1)
  assert_eq(
    bi_report.preconditioned_residual_history,
    bi_report.residual_history,
  )
  assert_true(bi_report.final_residual_norm < 1.0e-8)
  assert_true(f3_is_finite(bi_report.elapsed_ms))
  assert_true(bi_report.elapsed_ms >= 0.0)

  let bi_failure = @solvers.bicgstab_solve_with_report(
    matrix,
    [1.0],
    1.0e-10,
    10,
  )
  assert_false(bi_failure.converged)
  assert_eq(bi_failure.failure_reason, "dimension_mismatch")
}

///|
fn[T] f3_expect_error(
  result : Result[T, @core.SparseError],
  expected : @core.SparseError,
  label : String,
) -> Unit raise {
  match result {
    Err(error) => assert_eq(error, expected)
    Ok(_) => fail("expected error for \{label}")
  }
}

///|
fn f3_dense_transpose(dense : Array[Array[Double]]) -> Array[Array[Double]] {
  let rows = dense.length()
  let cols = if rows > 0 { dense[0].length() } else { 0 }
  let result : Array[Array[Double]] = []
  for _col = 0; _col < cols; _col = _col + 1 {
    result.push(Array::make(rows, 0.0))
  }
  for row = 0; row < rows; row = row + 1 {
    for col = 0; col < cols; col = col + 1 {
      result[col][row] = dense[row][col]
    }
  }
  result
}

///|
fn f3_dense_mul(
  a : Array[Array[Double]],
  b : Array[Array[Double]],
) -> Array[Array[Double]] {
  let rows = a.length()
  let inner = if rows > 0 { a[0].length() } else { 0 }
  let cols = if b.length() > 0 { b[0].length() } else { 0 }
  let result : Array[Array[Double]] = []
  for _row = 0; _row < rows; _row = _row + 1 {
    result.push(Array::make(cols, 0.0))
  }
  for row = 0; row < rows; row = row + 1 {
    for col = 0; col < cols; col = col + 1 {
      let mut sum = 0.0
      for k = 0; k < inner; k = k + 1 {
        sum = sum + a[row][k] * b[k][col]
      }
      result[row][col] = sum
    }
  }
  result
}

///|
fn f3_assert_dense_close(
  actual : Array[Array[Double]],
  expected : Array[Array[Double]],
  tolerance : Double,
  label : String,
) -> Unit raise {
  assert_eq(actual.length(), expected.length())
  for row = 0; row < actual.length(); row = row + 1 {
    assert_eq(actual[row].length(), expected[row].length())
    for col = 0; col < actual[row].length(); col = col + 1 {
      if (actual[row][col] - expected[row][col]).abs() > tolerance {
        fail("\{label}: mismatch at (\{row},\{col})")
      }
    }
  }
}

///|
test "f3-2 SSOR preconditioner matches dense reference and validates inputs" {
  let dense : Array[Array[Double]] = [
    [4.0, 1.0, 0.0],
    [1.0, 3.0, 1.0],
    [0.0, 1.0, 2.0],
  ]
  let matrix = @core.from_dense(dense, 0.0)
  let residual : Array[Double] = [1.0, -2.0, 3.0]
  for omega in [0.5, 1.0, 1.25] {
    let preconditioner = match
      @solvers.SSORPreconditioner::from_matrix(matrix, omega) {
      Ok(value) => value
      Err(_) => fail("SSOR rejected valid omega")
    }
    assert_eq(preconditioner.omega(), omega)
    assert_eq(preconditioner.size(), 3)
    assert_eq(@solvers.preconditioner_name(preconditioner), "SSOR")
    let applied = @solvers.Preconditioner::apply(preconditioner, residual)
    let expected = f3_dense_ssor_apply(dense, omega, residual)
    f3_assert_vec_close(applied, expected, 1.0e-12, "SSOR dense oracle")
    let mismatched = @solvers.Preconditioner::apply(preconditioner, [1.0, 2.0])
    assert_eq(mismatched.length(), 0)
  }

  for invalid_omega in [-1.0, 0.0, 2.0, 2.5, 0.0 / 0.0, 1.0 / 0.0] {
    f3_expect_error(
      @solvers.SSORPreconditioner::from_matrix(matrix, invalid_omega),
      @core.SparseError::NumericalBreakdown,
      "invalid SSOR omega",
    )
  }
  let wide = @core.from_dense([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], 0.0)
  let tall = @core.from_dense([[1.0, 2.0], [3.0, 4.0], [5.0, 6.0]], 0.0)
  f3_expect_error(
    @solvers.SSORPreconditioner::from_matrix(wide, 1.0),
    @core.SparseError::DimensionMismatch,
    "SSOR wide matrix",
  )
  f3_expect_error(
    @solvers.SSORPreconditioner::from_matrix(tall, 1.0),
    @core.SparseError::DimensionMismatch,
    "SSOR tall matrix",
  )
  let zero_diagonal = @core.from_dense([[0.0, 1.0], [1.0, 0.0]], 0.0)
  f3_expect_error(
    @solvers.SSORPreconditioner::from_matrix(zero_diagonal, 1.0),
    @core.SparseError::NumericalBreakdown,
    "SSOR zero diagonal",
  )
  let non_finite = @core.from_dense([[4.0, 0.0 / 0.0], [1.0, 3.0]], 0.0)
  f3_expect_error(
    @solvers.SSORPreconditioner::from_matrix(non_finite, 1.0),
    @core.SparseError::NumericalBreakdown,
    "SSOR non-finite matrix",
  )
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  f3_expect_error(
    @solvers.SSORPreconditioner::from_matrix(malformed, 1.0),
    @core.SparseError::NumericalBreakdown,
    "SSOR malformed CSR",
  )
  let duplicate_diagonal : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [2.0, 2.0],
    col_indices: [0, 0],
    row_ptr: [0, 2],
    cols: 1,
  }
  let merged = match
    @solvers.SSORPreconditioner::from_matrix(duplicate_diagonal, 1.0) {
    Ok(value) => value
    Err(_) => fail("SSOR rejected duplicate diagonal coordinates")
  }
  let merged_applied = @solvers.Preconditioner::apply(merged, [8.0])
  f3_assert_vec_close(merged_applied, [2.0], 1.0e-12, "SSOR duplicate merge")
}

///|
test "f3-2 SSOR preconditioned PCG converges and integrates with solver plugins" {
  let size = 8
  let matrix = f3_spd_tridiagonal(size)
  let exact : Array[Double] = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0]
  let b = @core.spmv(matrix, exact).unwrap()
  let jacobi = @solvers.JacobiPreconditioner::from_matrix(matrix).unwrap()
  let ssor = @solvers.SSORPreconditioner::from_matrix(matrix, 1.0).unwrap()
  let (jacobi_x, jacobi_iterations) = @solvers.pcg_solve_preconditioned_with_iterations(
    matrix,
    b,
    1.0e-12,
    200,
    jacobi as &@solvers.Preconditioner,
  ).unwrap()
  let (ssor_x, ssor_iterations) = @solvers.pcg_solve_preconditioned_with_iterations(
    matrix,
    b,
    1.0e-12,
    200,
    ssor as &@solvers.Preconditioner,
  ).unwrap()
  assert_true(jacobi_iterations > 0)
  assert_true(ssor_iterations > 0)
  assert_true(f3_residual_norm(matrix, b, jacobi_x) < 1.0e-9)
  assert_true(f3_residual_norm(matrix, b, ssor_x) < 1.0e-9)
  assert_true(f3_max_abs_error(ssor_x, exact) < 1.0e-8)
  let solver = @solvers.PCGSolver::with_preconditioner(
    1.0e-12,
    200,
    ssor as &@solvers.Preconditioner,
  )
  let plugin_x = @solvers.PCGSolver::solve_with_iterations(solver, matrix, b).unwrap().0
  f3_assert_vec_close(plugin_x, ssor_x, 1.0e-9, "SSOR plugin solve")
  assert_true(@solvers.Preconditioner::apply(ssor, b).length() == size)
}

///|
test "f3-3 IC0 matches dense reference and accelerates PCG" {
  let dense : Array[Array[Double]] = [
    [4.0, 1.0, 1.0, 0.0],
    [1.0, 4.0, 0.0, 0.0],
    [1.0, 0.0, 4.0, 0.0],
    [0.0, 0.0, 0.0, 4.0],
  ]
  let matrix = @core.from_dense(dense, 0.0)
  let preconditioner = match @solvers.IC0Preconditioner::from_matrix(matrix) {
    Ok(value) => value
    Err(_) => fail("IC(0) rejected a valid SPD matrix")
  }
  assert_eq(preconditioner.size(), 4)
  assert_eq(preconditioner.factor_nnz(), 6)
  assert_eq(@solvers.preconditioner_name(preconditioner), "IC(0)")
  let residual : Array[Double] = [1.0, 2.0, 3.0, 4.0]
  let applied = @solvers.Preconditioner::apply(preconditioner, residual)
  let expected = f3_dense_ic0_apply(dense, residual)
  f3_assert_vec_close(applied, expected, 1.0e-12, "IC(0) dense oracle")
  let mismatched = @solvers.Preconditioner::apply(preconditioner, [1.0, 2.0])
  assert_eq(mismatched.length(), 0)

  let size = 8
  let tridiagonal = f3_spd_tridiagonal(size)
  let exact : Array[Double] = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0]
  let b = @core.spmv(tridiagonal, exact).unwrap()
  let jacobi = @solvers.JacobiPreconditioner::from_matrix(tridiagonal).unwrap()
  let ic0 = @solvers.IC0Preconditioner::from_matrix(tridiagonal).unwrap()
  let (jacobi_x, jacobi_iterations) = @solvers.pcg_solve_preconditioned_with_iterations(
    tridiagonal,
    b,
    1.0e-12,
    200,
    jacobi as &@solvers.Preconditioner,
  ).unwrap()
  let (ic0_x, ic0_iterations) = @solvers.pcg_solve_preconditioned_with_iterations(
    tridiagonal,
    b,
    1.0e-12,
    200,
    ic0 as &@solvers.Preconditioner,
  ).unwrap()
  assert_true(jacobi_iterations > 0)
  assert_true(ic0_iterations > 0)
  assert_true(ic0_iterations <= jacobi_iterations)
  assert_true(f3_residual_norm(tridiagonal, b, jacobi_x) < 1.0e-9)
  assert_true(f3_residual_norm(tridiagonal, b, ic0_x) < 1.0e-9)
  assert_true(f3_max_abs_error(ic0_x, exact) < 1.0e-8)
  let solver = @solvers.PCGSolver::with_preconditioner(
    1.0e-12,
    200,
    ic0 as &@solvers.Preconditioner,
  )
  let plugin_x = @solvers.PCGSolver::solve_with_iterations(
      solver, tridiagonal, b,
    ).unwrap().0
  f3_assert_vec_close(plugin_x, ic0_x, 1.0e-9, "IC(0) plugin solve")
}

///|
test "f3-3 IC0 rejects invalid matrices without dense fallback" {
  let non_symmetric = @core.from_dense([[2.0, 1.0], [0.0, 2.0]], 0.0)
  f3_expect_error(
    @solvers.IC0Preconditioner::from_matrix(non_symmetric),
    @core.SparseError::NumericalBreakdown,
    "IC(0) non-symmetric",
  )
  let indefinite = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  f3_expect_error(
    @solvers.IC0Preconditioner::from_matrix(indefinite),
    @core.SparseError::NumericalBreakdown,
    "IC(0) indefinite",
  )
  let semidefinite = @core.from_dense([[1.0, 1.0], [1.0, 1.0]], 0.0)
  f3_expect_error(
    @solvers.IC0Preconditioner::from_matrix(semidefinite),
    @core.SparseError::NumericalBreakdown,
    "IC(0) semidefinite",
  )
  let missing_diagonal = @core.from_dense([[0.0, 1.0], [1.0, 0.0]], 0.0)
  f3_expect_error(
    @solvers.IC0Preconditioner::from_matrix(missing_diagonal),
    @core.SparseError::NumericalBreakdown,
    "IC(0) missing diagonal",
  )
  let wide = @core.from_dense([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], 0.0)
  f3_expect_error(
    @solvers.IC0Preconditioner::from_matrix(wide),
    @core.SparseError::DimensionMismatch,
    "IC(0) wide matrix",
  )
  let explicit_cols_mismatch : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [2.0, 1.0, 1.0, 2.0],
    col_indices: [0, 1, 0, 1],
    row_ptr: [0, 2, 4],
    cols: 3,
  }
  f3_expect_error(
    @solvers.IC0Preconditioner::from_matrix(explicit_cols_mismatch),
    @core.SparseError::DimensionMismatch,
    "IC(0) explicit cols mismatch",
  )
  let non_finite = @core.from_dense([[4.0, 0.0 / 0.0], [0.0, 3.0]], 0.0)
  f3_expect_error(
    @solvers.IC0Preconditioner::from_matrix(non_finite),
    @core.SparseError::NumericalBreakdown,
    "IC(0) non-finite",
  )
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  f3_expect_error(
    @solvers.IC0Preconditioner::from_matrix(malformed),
    @core.SparseError::NumericalBreakdown,
    "IC(0) malformed",
  )
  let empty = @core.from_dense(([] : Array[Array[Double]]), 0.0)
  let empty_ic0 = match @solvers.IC0Preconditioner::from_matrix(empty) {
    Ok(value) => value
    Err(_) => fail("IC(0) rejected 0x0 matrix")
  }
  assert_eq(empty_ic0.size(), 0)
  assert_eq(empty_ic0.factor_nnz(), 0)
  assert_eq(@solvers.Preconditioner::apply(empty_ic0, []).length(), 0)
}

///|
test "f3-4 preconditioner interface names, apply, and PCG replacement" {
  let matrix = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let b = [6.0, 7.0]
  let expected = @solvers.cholesky_solve(matrix, b).unwrap()
  let identity = @solvers.IdentityPreconditioner::new()
  let jacobi = @solvers.JacobiPreconditioner::from_matrix(matrix).unwrap()
  let ilu = @solvers.ILU0Preconditioner::from_matrix(matrix).unwrap()
  let ssor = @solvers.SSORPreconditioner::from_matrix(matrix, 1.0).unwrap()
  let ic0 = @solvers.IC0Preconditioner::from_matrix(matrix).unwrap()
  assert_eq(@solvers.preconditioner_name(identity), "Identity")
  assert_eq(@solvers.preconditioner_name(jacobi), "Jacobi")
  assert_eq(@solvers.preconditioner_name(ilu), "ILU(0)")
  assert_eq(@solvers.preconditioner_name(ssor), "SSOR")
  assert_eq(@solvers.preconditioner_name(ic0), "IC(0)")
  assert_eq(@solvers.PreconditionerInfo::name(ssor), "SSOR")

  let preconditioners : Array[&@solvers.Preconditioner] = [
    identity as &@solvers.Preconditioner,
    jacobi as &@solvers.Preconditioner,
    ilu as &@solvers.Preconditioner,
    ssor as &@solvers.Preconditioner,
    ic0 as &@solvers.Preconditioner,
  ]
  for preconditioner in preconditioners {
    let applied = @solvers.Preconditioner::apply(preconditioner, b)
    assert_eq(applied.length(), 2)
    assert_true(f3_is_finite(applied[0]))
    assert_true(f3_is_finite(applied[1]))
    let solver = @solvers.PCGSolver::with_preconditioner(
      1.0e-12, 100, preconditioner,
    )
    let solution = @solvers.PCGSolver::solve_with_iterations(solver, matrix, b).unwrap().0
    f3_assert_vec_close(solution, expected, 1.0e-9, "preconditioner swap")
  }
  let identity_applied = @solvers.Preconditioner::apply(identity, b)
  assert_eq(identity_applied, b)
  let larger = f3_spd_tridiagonal(4)
  let wrong_dimension_solver = @solvers.PCGSolver::with_preconditioner(
    1.0e-10,
    50,
    ssor as &@solvers.Preconditioner,
  )
  match
    @solvers.LinearSolver::solve(wrong_dimension_solver, larger, [
      1.0, 2.0, 3.0, 4.0,
    ]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(_) => fail("unexpected error for preconditioner dimension mismatch")
    Ok(_) => fail("wrong-dimension preconditioner should fail")
  }
}

///|
test "L-03 cholesky ordering options match natural order and ordered factors" {
  let dense : Array[Array[Double]] = [
    [4.0, 1.0, 1.0, 0.0],
    [1.0, 4.0, 0.0, 0.0],
    [1.0, 0.0, 4.0, 0.0],
    [0.0, 0.0, 0.0, 4.0],
  ]
  let matrix = @core.from_dense(dense, 0.0)
  let natural_pattern = match @solvers.symbolic_cholesky(matrix) {
    Ok(value) => value
    Err(_) => fail("natural symbolic Cholesky failed")
  }
  let natural_factor = match @solvers.numeric_cholesky(matrix) {
    Ok(value) => value
    Err(_) => fail("natural numeric Cholesky failed")
  }
  assert_eq(natural_pattern.cols, 4)
  assert_eq(natural_factor.cols, 4)
  let natural_factor_dense = @core.to_dense(natural_factor, 0.0)
  let natural_reconstructed = f3_dense_mul(
    natural_factor_dense,
    f3_dense_transpose(natural_factor_dense),
  )
  f3_assert_dense_close(
    natural_reconstructed, dense, 1.0e-10, "natural Cholesky reconstruction",
  )

  let info = match @solvers.cholesky_ordering(matrix) {
    Ok(value) => value
    Err(_) => fail("cholesky_ordering failed on SPD matrix")
  }
  assert_eq(info.permutation.length(), 4)
  assert_eq(info.inverse_permutation.length(), 4)
  for new_index = 0; new_index < 4; new_index = new_index + 1 {
    let old_index = info.permutation[new_index]
    assert_true(old_index >= 0 && old_index < 4)
    assert_eq(info.inverse_permutation[old_index], new_index)
  }
  let permuted_matrix = @core.apply_ordering(matrix, info.permutation)
  let ordered_pattern = match @solvers.symbolic_cholesky(matrix, ordered=true) {
    Ok(value) => value
    Err(_) => fail("ordered symbolic Cholesky failed")
  }
  let expected_ordered_pattern = match
    @solvers.symbolic_cholesky(permuted_matrix) {
    Ok(value) => value
    Err(_) => fail("permuted natural symbolic Cholesky failed")
  }
  assert_eq(ordered_pattern.row_ptr, expected_ordered_pattern.row_ptr)
  assert_eq(ordered_pattern.col_indices, expected_ordered_pattern.col_indices)
  assert_eq(
    ordered_pattern.values.length(),
    expected_ordered_pattern.values.length(),
  )
  let explicit_pattern = match
    @solvers.symbolic_cholesky(matrix, permutation=info.permutation) {
    Ok(value) => value
    Err(_) => fail("explicit permutation symbolic Cholesky failed")
  }
  assert_eq(explicit_pattern.row_ptr, ordered_pattern.row_ptr)
  assert_eq(explicit_pattern.col_indices, ordered_pattern.col_indices)

  let ordered_factor = match @solvers.numeric_cholesky(matrix, ordered=true) {
    Ok(value) => value
    Err(_) => fail("ordered numeric Cholesky failed")
  }
  let explicit_factor = match
    @solvers.numeric_cholesky(matrix, permutation=info.permutation) {
    Ok(value) => value
    Err(_) => fail("explicit permutation numeric Cholesky failed")
  }
  assert_eq(ordered_factor.row_ptr, explicit_factor.row_ptr)
  assert_eq(ordered_factor.col_indices, explicit_factor.col_indices)
  f3_assert_vec_close(
    ordered_factor.values,
    explicit_factor.values,
    1.0e-12,
    "ordered vs explicit Cholesky factor",
  )
  let permuted_dense = @core.to_dense(permuted_matrix, 0.0)
  let ordered_factor_dense = @core.to_dense(ordered_factor, 0.0)
  let ordered_reconstructed = f3_dense_mul(
    ordered_factor_dense,
    f3_dense_transpose(ordered_factor_dense),
  )
  f3_assert_dense_close(
    ordered_reconstructed, permuted_dense, 1.0e-10, "ordered Cholesky reconstruction",
  )

  let identity_permutation : Array[Int32] = [0, 1, 2, 3]
  let natural_explicit_factor = match
    @solvers.numeric_cholesky(matrix, permutation=identity_permutation) {
    Ok(value) => value
    Err(_) => fail("identity-permutation numeric Cholesky failed")
  }
  assert_eq(natural_explicit_factor.row_ptr, natural_factor.row_ptr)
  assert_eq(natural_explicit_factor.col_indices, natural_factor.col_indices)
  f3_assert_vec_close(
    natural_explicit_factor.values,
    natural_factor.values,
    1.0e-12,
    "identity permutation natural compatibility",
  )

  let expected_solution : Array[Double] = [1.0, -2.0, 0.5, 3.0]
  let b = @core.spmv(matrix, expected_solution).unwrap()
  let direct = match @solvers.cholesky_solve(matrix, b) {
    Ok(value) => value
    Err(_) => fail("cholesky_solve failed")
  }
  let permuted_b = Array::make(4, 0.0)
  for new_index = 0; new_index < 4; new_index = new_index + 1 {
    permuted_b[new_index] = b[info.permutation[new_index]]
  }
  let y = match
    @solvers.sparse_lower_triangular_solve(ordered_factor, permuted_b) {
    Ok(value) => value
    Err(_) => fail("ordered forward solve failed")
  }
  let upper_factor = @core.transpose(ordered_factor)
  let permuted_x = match
    @solvers.sparse_upper_triangular_solve(upper_factor, y) {
    Ok(value) => value
    Err(_) => fail("ordered backward solve failed")
  }
  let reordered_x = Array::make(4, 0.0)
  for old_index = 0; old_index < 4; old_index = old_index + 1 {
    reordered_x[old_index] = permuted_x[info.inverse_permutation[old_index]]
  }
  f3_assert_vec_close(reordered_x, direct, 1.0e-8, "ordered Cholesky solve")
  f3_assert_vec_close(
    reordered_x, expected_solution, 1.0e-7, "ordered Cholesky exact",
  )
}

///|
test "L-03 cholesky options validate permutations, cols, and failures" {
  let matrix = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let invalid_permutations : Array[Array[Int32]] = [
    [0],
    [0, 1, 2],
    [0, 0],
    [1, 2],
    [-1, 1],
  ]
  for permutation in invalid_permutations {
    f3_expect_error(
      @solvers.symbolic_cholesky(matrix, permutation~),
      @core.SparseError::DimensionMismatch,
      "invalid symbolic Cholesky permutation",
    )
    f3_expect_error(
      @solvers.numeric_cholesky(matrix, permutation~),
      @core.SparseError::DimensionMismatch,
      "invalid numeric Cholesky permutation",
    )
  }
  let wide = @core.from_dense([[4.0, 1.0, 0.0], [1.0, 3.0, 0.0]], 0.0)
  f3_expect_error(
    @solvers.symbolic_cholesky(wide),
    @core.SparseError::DimensionMismatch,
    "wide symbolic Cholesky",
  )
  f3_expect_error(
    @solvers.symbolic_cholesky(wide, ordered=true),
    @core.SparseError::DimensionMismatch,
    "ordered wide symbolic Cholesky",
  )
  f3_expect_error(
    @solvers.numeric_cholesky(wide, ordered=true),
    @core.SparseError::DimensionMismatch,
    "ordered wide numeric Cholesky",
  )
  f3_expect_error(
    @solvers.cholesky_ordering(wide),
    @core.SparseError::DimensionMismatch,
    "cholesky_ordering wide matrix",
  )
  let explicit_cols_mismatch : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [2.0, 1.0, 1.0, 3.0],
    col_indices: [0, 1, 0, 1],
    row_ptr: [0, 2, 4],
    cols: 3,
  }
  f3_expect_error(
    @solvers.symbolic_cholesky(explicit_cols_mismatch, ordered=true),
    @core.SparseError::DimensionMismatch,
    "explicit cols mismatch symbolic Cholesky",
  )
  f3_expect_error(
    @solvers.numeric_cholesky(explicit_cols_mismatch, ordered=true),
    @core.SparseError::DimensionMismatch,
    "explicit cols mismatch numeric Cholesky",
  )
  let indefinite = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  f3_expect_error(
    @solvers.numeric_cholesky(indefinite, ordered=true),
    @core.SparseError::NumericalBreakdown,
    "ordered non-PD numeric Cholesky",
  )
  f3_expect_error(
    @solvers.numeric_cholesky(indefinite),
    @core.SparseError::NumericalBreakdown,
    "natural non-PD numeric Cholesky",
  )
  let non_finite = @core.from_dense([[4.0, 0.0 / 0.0], [0.0, 3.0]], 0.0)
  f3_expect_error(
    @solvers.symbolic_cholesky(non_finite, ordered=true),
    @core.SparseError::NumericalBreakdown,
    "non-finite ordered symbolic Cholesky",
  )
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  f3_expect_error(
    @solvers.numeric_cholesky(malformed, ordered=true),
    @core.SparseError::NumericalBreakdown,
    "malformed numeric Cholesky",
  )
  let empty = @core.from_dense(([] : Array[Array[Double]]), 0.0)
  let empty_ordering = match @solvers.cholesky_ordering(empty) {
    Ok(value) => value
    Err(_) => fail("cholesky_ordering rejected 0x0 matrix")
  }
  assert_eq(empty_ordering.permutation, [])
  assert_eq(empty_ordering.inverse_permutation, [])
  let empty_symbolic = match @solvers.symbolic_cholesky(empty, ordered=true) {
    Ok(value) => value
    Err(_) => fail("ordered symbolic Cholesky rejected 0x0 matrix")
  }
  assert_eq(empty_symbolic.row_ptr, [0])
  assert_eq(empty_symbolic.cols, 0)
  let empty_numeric = match @solvers.numeric_cholesky(empty, ordered=true) {
    Ok(value) => value
    Err(_) => fail("ordered numeric Cholesky rejected 0x0 matrix")
  }
  assert_eq(empty_numeric.row_ptr, [0])
  assert_eq(empty_numeric.cols, 0)
  let identity_permutation : Array[Int32] = [0, 1]
  let ordered_with_explicit = match
    @solvers.numeric_cholesky(
      matrix,
      ordered=true,
      permutation=identity_permutation,
    ) {
    Ok(value) => value
    Err(_) => fail("explicit permutation should take precedence")
  }
  let natural = @solvers.numeric_cholesky(matrix).unwrap()
  f3_assert_vec_close(
    ordered_with_explicit.values,
    natural.values,
    1.0e-12,
    "explicit permutation precedence",
  )
} ///|

///|
fn f3_random_spd_tridiagonal(
  n : Int32,
  seed : Int32,
) -> @core.SparseMatrix[Double] {
  let dense : Array[Array[Double]] = []
  for _row = 0; _row < n; _row = _row + 1 {
    dense.push(Array::make(n, 0.0))
  }
  let mut state = seed
  for row = 0; row < n; row = row + 1 {
    state = (state * 1103 + 12345) % 32768
    dense[row][row] = 4.0 + (state % 5).to_double() / 4.0
    if row + 1 < n {
      state = (state * 1103 + 12345) % 32768
      let off_diagonal = -0.5 - (state % 4).to_double() / 10.0
      dense[row][row + 1] = off_diagonal
      dense[row + 1][row] = off_diagonal
    }
  }
  @core.from_dense(dense, 0.0)
}

///|
test "f3 fixed-seed random SPD systems with SSOR and IC0 PCG" {
  for seed = 1; seed <= 3; seed = seed + 1 {
    let matrix = f3_random_spd_tridiagonal(6, seed)
    let exact : Array[Double] = [1.0, -2.0, 0.5, 3.0, -1.0, 2.0]
    let b = @core.spmv(matrix, exact).unwrap()
    let ssor = @solvers.SSORPreconditioner::from_matrix(matrix, 1.0).unwrap()
    let (ssor_x, ssor_iterations) = @solvers.pcg_solve_preconditioned_with_iterations(
      matrix,
      b,
      1.0e-11,
      200,
      ssor as &@solvers.Preconditioner,
    ).unwrap()
    assert_true(ssor_iterations > 0)
    assert_true(f3_residual_norm(matrix, b, ssor_x) < 1.0e-8)
    assert_true(f3_max_abs_error(ssor_x, exact) < 1.0e-6)
    let ic0 = @solvers.IC0Preconditioner::from_matrix(matrix).unwrap()
    let (ic0_x, ic0_iterations) = @solvers.pcg_solve_preconditioned_with_iterations(
      matrix,
      b,
      1.0e-11,
      200,
      ic0 as &@solvers.Preconditioner,
    ).unwrap()
    assert_true(ic0_iterations > 0)
    assert_true(f3_residual_norm(matrix, b, ic0_x) < 1.0e-8)
    assert_true(f3_max_abs_error(ic0_x, exact) < 1.0e-6)
    assert_true(ic0_iterations <= ssor_iterations)
  }
}

///|
test "f3 root facade reexports solvers, preconditioners, reports, Cholesky options" {
  let matrix : @root.SparseMatrix[Double] = @root.from_dense(
    [[4.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]],
    0.0,
  )
  let b = [1.0, 2.0, 3.0]
  let reference = @solvers.cholesky_solve(matrix, b).unwrap()
  let bicgstab_x = @root.bicgstab_solve(matrix, b, 1.0e-10, 100).unwrap()
  f3_assert_vec_close(bicgstab_x, reference, 1.0e-6, "root BiCGSTAB")
  let history : Array[@root.SolverIteration] = []
  let callback_x = @root.bicgstab_solve_with_callback(matrix, b, 1.0e-10, 100, info => {
    history.push(info)
  }).unwrap()
  f3_assert_vec_close(callback_x, reference, 1.0e-6, "root BiCGSTAB callback")
  let (iterations_x, iterations) = @root.bicgstab_solve_with_iterations(
    matrix, b, 1.0e-10, 100,
  ).unwrap()
  assert_true(iterations > 0)
  f3_assert_vec_close(iterations_x, reference, 1.0e-6, "root BiCGSTAB iters")

  let ssor : @root.SSORPreconditioner = @root.SSORPreconditioner::from_matrix(
    matrix, 1.0,
  ).unwrap()
  let ic0 : @root.IC0Preconditioner = @root.IC0Preconditioner::from_matrix(
    matrix,
  ).unwrap()
  assert_eq(@root.preconditioner_name(ssor), "SSOR")
  assert_eq(@root.preconditioner_name(ic0), "IC(0)")
  assert_eq(ssor.omega(), 1.0)
  assert_true(ic0.factor_nnz() > 0)

  let report : @root.IterativeSolverReport = @root.pcg_solve_typed_with_report(
    matrix, b, 1.0e-10, 100,
  )
  assert_true(report.converged)
  assert_eq(report.preconditioner_name, "Jacobi")
  let ssor_report : @root.IterativeSolverReport = @root.pcg_solve_with_report(
    matrix, b, 1.0e-10, 100, ssor,
  )
  assert_true(ssor_report.converged)
  assert_eq(ssor_report.preconditioner_name, "SSOR")
  let bi_report : @root.IterativeSolverReport = @root.bicgstab_solve_with_report(
    matrix, b, 1.0e-10, 100,
  )
  assert_true(bi_report.converged)
  assert_eq(bi_report.method_used, "BiCGSTAB")

  let ordering : @root.CholeskyOrderingInfo = @root.cholesky_ordering(matrix).unwrap()
  let ordered_symbolic = @root.symbolic_cholesky(matrix, ordered=true).unwrap()
  assert_eq(ordered_symbolic.cols, 3)
  let ordered_numeric = @root.numeric_cholesky(
    matrix,
    permutation=ordering.permutation,
  ).unwrap()
  assert_eq(ordered_numeric.cols, 3)
  let natural_numeric = @root.numeric_cholesky(matrix).unwrap()
  assert_eq(natural_numeric.cols, 3)
}
