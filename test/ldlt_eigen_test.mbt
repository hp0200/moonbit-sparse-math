///|
fn ldlt_eigen_max_abs_error(
  actual : Array[Double],
  expected : Array[Double],
) -> Double {
  let mut maximum = 0.0
  for index = 0; index < actual.length(); index = index + 1 {
    let error = (actual[index] - expected[index]).abs()
    if error > maximum {
      maximum = error
    }
  }
  maximum
}

///|
fn ldlt_eigen_residual_norm(
  matrix : @core.SparseMatrix[Double],
  eigenvalue : Double,
  vector : Array[Double],
) -> Double {
  let product = @core.spmv(matrix, vector).unwrap()
  let mut squared = 0.0
  for index = 0; index < product.length(); index = index + 1 {
    let difference = product[index] - eigenvalue * vector[index]
    squared = squared + difference * difference
  }
  squared.sqrt()
}

///|
test "ldlt solves a symmetric indefinite matrix where Cholesky fails" {
  let matrix = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  match @solvers.numeric_cholesky(matrix) {
    Ok(_) => fail("numeric_cholesky accepted a symmetric indefinite matrix")
    Err(_) => ()
  }

  let right_hand_side = [1.0, 1.0]
  let expected = [1.0 / 3.0, 1.0 / 3.0]
  let solution = match @solvers.ldlt_solve(matrix, right_hand_side) {
    Ok(value) => value
    Err(_) => fail("ldlt_solve failed for a symmetric indefinite matrix")
  }
  assert_true(ldlt_eigen_max_abs_error(solution, expected) < 1.0e-10)

  let factors = match @solvers.ldlt_factor(matrix) {
    Ok(value) => value
    Err(_) => fail("ldlt_factor failed for a symmetric indefinite matrix")
  }
  let factor_solution = match
    @solvers.LDLTFactors::solve(factors, right_hand_side) {
    Ok(value) => value
    Err(_) => fail("pre-factored LDLT solve failed")
  }
  assert_true(ldlt_eigen_max_abs_error(factor_solution, expected) < 1.0e-10)
}

///|
test "LDLTSolver satisfies LinearSolver for indefinite systems" {
  let matrix = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  let solver : &@solvers.LinearSolver = @solvers.LDLTSolver::new()
    as &@solvers.LinearSolver
  let solution = match
    @solvers.LinearSolver::solve(solver, matrix, [1.0, 1.0]) {
    Ok(value) => value
    Err(_) => fail("LDLTSolver trait solve failed")
  }
  assert_true(
    ldlt_eigen_max_abs_error(solution, [1.0 / 3.0, 1.0 / 3.0]) < 1.0e-10,
  )
}

///|
test "ldlt rejects a singular matrix with a zero pivot" {
  let singular = @core.from_dense([[1.0, 1.0], [1.0, 1.0]], 0.0)
  match @solvers.ldlt_factor(singular) {
    Ok(_) => fail("ldlt_factor accepted a singular matrix")
    Err(@core.SparseError::NumericalBreakdown) => ()
    Err(_) => fail("unexpected error for a singular LDLT matrix")
  }
  match @solvers.ldlt_solve(singular, [1.0, 1.0]) {
    Ok(_) => fail("ldlt_solve accepted a singular matrix")
    Err(@core.SparseError::NumericalBreakdown) => ()
    Err(_) => fail("unexpected error for singular LDLT solve")
  }
}

///|
test "ldlt handles a zero-diagonal indefinite 2x2 pivot block" {
  let matrix = @core.from_dense([[0.0, 1.0], [1.0, 0.0]], 0.0)
  let solution = match @solvers.ldlt_solve(matrix, [2.0, 3.0]) {
    Ok(value) => value
    Err(_) => fail("ldlt_solve failed for a zero-diagonal pivot block")
  }
  assert_true(ldlt_eigen_max_abs_error(solution, [3.0, 2.0]) < 1.0e-10)
}

///|
test "ldlt applies 2x2 pivoting inside a larger indefinite system" {
  let matrix = @core.from_dense(
    [[0.0, 1.0, 2.0], [1.0, 0.0, 3.0], [2.0, 3.0, 0.0]],
    0.0,
  )
  let solution = match @solvers.ldlt_solve(matrix, [8.0, 10.0, 8.0]) {
    Ok(value) => value
    Err(_) => fail("ldlt_solve failed for a 3x3 indefinite pivot block")
  }
  assert_true(ldlt_eigen_max_abs_error(solution, [1.0, 2.0, 3.0]) < 1.0e-10)
}

///|
test "ldlt solves a 4x4 zero-diagonal indefinite system" {
  let matrix = @core.from_dense(
    [
      [0.0, 1.0, 2.0, 3.0],
      [1.0, 0.0, 4.0, 5.0],
      [2.0, 4.0, 0.0, 6.0],
      [3.0, 5.0, 6.0, 0.0],
    ],
    0.0,
  )
  let expected = [1.0, 2.0, 3.0, 4.0]
  let right_hand_side = @core.spmv(matrix, expected).unwrap()
  let solution = match @solvers.ldlt_solve(matrix, right_hand_side) {
    Ok(value) => value
    Err(_) => fail("ldlt_solve failed for a 4x4 indefinite system")
  }
  assert_true(ldlt_eigen_max_abs_error(solution, expected) < 1.0e-10)
}

///|
test "ldlt rejects non-symmetric matrices and dimension mismatches" {
  let non_symmetric = @core.from_dense([[1.0, 2.0], [0.0, 1.0]], 0.0)
  match @solvers.ldlt_factor(non_symmetric) {
    Ok(_) => fail("ldlt_factor accepted a non-symmetric matrix")
    Err(@core.SparseError::NumericalBreakdown) => ()
    Err(_) => fail("unexpected error for a non-symmetric matrix")
  }
  let symmetric = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  match @solvers.ldlt_solve(symmetric, [1.0]) {
    Ok(_) => fail("ldlt_solve accepted a mismatched right-hand side")
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(_) => fail("unexpected error for an LDLT dimension mismatch")
  }
}

///|
test "lanczos_eigen matches analytic 2x2 symmetric eigenpairs" {
  let matrix = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  let pairs = match @solvers.lanczos_eigen(matrix, 2, 12, 1.0e-6) {
    Ok(value) => value
    Err(_) => fail("lanczos_eigen failed on a 2x2 symmetric matrix")
  }
  assert_eq(pairs.length(), 2)
  assert_true((pairs[0].0 - 3.0).abs() < 1.0e-6)
  assert_true((pairs[1].0 + 1.0).abs() < 1.0e-6)
  for pair in pairs {
    assert_true(ldlt_eigen_residual_norm(matrix, pair.0, pair.1) < 1.0e-6)
  }
  let positive_sum = pairs[0].1[0] + pairs[0].1[1]
  assert_true((positive_sum.abs() - 2.0.sqrt()).abs() < 1.0e-6)
}

///|
test "lanczos_eigen matches analytic 3x3 path Laplacian eigenvalues" {
  let matrix = @core.from_dense(
    [[1.0, -1.0, 0.0], [-1.0, 2.0, -1.0], [0.0, -1.0, 1.0]],
    0.0,
  )
  let pairs = match @solvers.lanczos_eigen(matrix, 3, 15, 1.0e-6) {
    Ok(value) => value
    Err(_) => fail("lanczos_eigen failed on a 3x3 symmetric matrix")
  }
  assert_eq(pairs.length(), 3)
  let expected = [3.0, 1.0, 0.0]
  for index = 0; index < 3; index = index + 1 {
    assert_true((pairs[index].0 - expected[index]).abs() < 1.0e-6)
    assert_true(
      ldlt_eigen_residual_norm(matrix, pairs[index].0, pairs[index].1) < 1.0e-6,
    )
  }
}

///|
test "arnoldi_eigen approximates real eigenvalues of a non-symmetric matrix" {
  let matrix = @core.from_dense(
    [[1.5, 0.5, -0.5], [-0.5, 2.5, 0.5], [-1.0, 1.0, 2.0]],
    0.0,
  )
  let values = match @solvers.arnoldi_eigen(matrix, 3, 12, 1.0e-8) {
    Ok(value) => value
    Err(_) => fail("arnoldi_eigen failed on a real-spectrum matrix")
  }
  assert_eq(values.length(), 3)
  let expected = [3.0, 2.0, 1.0]
  for index = 0; index < 3; index = index + 1 {
    assert_true((values[index].real - expected[index]).abs() < 1.0e-6)
    assert_true(values[index].imag.abs() < 1.0e-6)
  }
}

///|
test "arnoldi_eigen returns complex conjugate Ritz pairs" {
  let matrix = @core.from_dense([[0.0, -1.0], [1.0, 0.0]], 0.0)
  let values = match @solvers.arnoldi_eigen(matrix, 2, 8, 1.0e-8) {
    Ok(value) => value
    Err(_) => fail("arnoldi_eigen failed on a rotation matrix")
  }
  assert_eq(values.length(), 2)
  for value in values {
    assert_true(value.real.abs() < 1.0e-6)
    assert_true((value.imag.abs() - 1.0).abs() < 1.0e-6)
  }
}

///|
test "arnoldi_eigen handles a 3x3 matrix with mixed complex and real spectrum" {
  let matrix = @core.from_dense(
    [[0.0, -1.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.0, 2.0]],
    0.0,
  )
  let values = match @solvers.arnoldi_eigen(matrix, 3, 15, 1.0e-8) {
    Ok(value) => value
    Err(_) => fail("arnoldi_eigen failed on a mixed-spectrum matrix")
  }
  assert_eq(values.length(), 3)
  assert_true((values[0].real - 2.0).abs() < 1.0e-6)
  assert_true(values[0].imag.abs() < 1.0e-6)
  let mut unit_imag_count = 0
  for index = 1; index < 3; index = index + 1 {
    assert_true(values[index].real.abs() < 1.0e-6)
    if (values[index].imag.abs() - 1.0).abs() < 1.0e-6 {
      unit_imag_count = unit_imag_count + 1
    }
  }
  assert_eq(unit_imag_count, 2)
}

///|
test "eigen solvers reject invalid dimensions and non-symmetric Lanczos input" {
  let non_symmetric = @core.from_dense([[1.0, 2.0], [0.0, 1.0]], 0.0)
  match @solvers.lanczos_eigen(non_symmetric, 1, 10, 1.0e-6) {
    Ok(_) => fail("lanczos_eigen accepted a non-symmetric matrix")
    Err(@core.SparseError::NumericalBreakdown) => ()
    Err(_) => fail("unexpected error for non-symmetric Lanczos input")
  }
  match @solvers.lanczos_eigen(non_symmetric, 0, 10, 1.0e-6) {
    Ok(_) => fail("lanczos_eigen accepted k = 0")
    Err(@core.SparseError::NumericalBreakdown) => ()
    Err(_) => fail("unexpected error for k = 0")
  }
  match @solvers.arnoldi_eigen(non_symmetric, 3, 10, 1.0e-6) {
    Ok(_) => fail("arnoldi_eigen accepted k greater than the matrix size")
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(_) => fail("unexpected error for oversized Arnoldi k")
  }
}
