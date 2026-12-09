///|
fn numeric_cholesky_max_abs_error(
  actual : Array[Double],
  expected : Array[Double],
) -> Double {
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
fn numeric_cholesky_hilbert_dense(n : Int32) -> Array[Array[Double]] {
  let dense : Array[Array[Double]] = []
  for row = 0; row < n; row = row + 1 {
    dense.push(Array::make(n, 0.0))
  }
  for row = 0; row < n; row = row + 1 {
    for col = 0; col < n; col = col + 1 {
      dense[row][col] = 1.0 / (row + col + 1).to_double()
    }
  }
  dense
}

///|
fn numeric_cholesky_row_sums(dense : Array[Array[Double]]) -> Array[Double] {
  let sums : Array[Double] = []
  for row in dense {
    let mut sum = 0.0
    for value in row {
      sum = sum + value
    }
    sums.push(sum)
  }
  sums
}

///|
test "cholesky_solve matches analytic 3x3 SPD solution" {
  let dense = [[4.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]]
  let matrix = @core.from_dense(dense, 0.0)
  let expected = [2.0 / 9.0, 1.0 / 9.0, 13.0 / 9.0]
  let solution = match @solvers.cholesky_solve(matrix, [1.0, 2.0, 3.0]) {
    Ok(value) => value
    Err(_) => fail("cholesky solve failed for analytic SPD matrix")
  }
  assert_true(numeric_cholesky_max_abs_error(solution, expected) < 1.0e-6)

  let numeric = match @solvers.numeric_cholesky(matrix) {
    Ok(value) => value
    Err(_) => fail("numeric cholesky failed for analytic SPD matrix")
  }
  let symbolic = match @solvers.symbolic_cholesky(matrix) {
    Ok(value) => value
    Err(_) => fail("symbolic cholesky failed for analytic SPD matrix")
  }
  assert_eq(numeric.row_ptr, symbolic.row_ptr)
  assert_eq(numeric.col_indices, symbolic.col_indices)
  assert_eq(numeric.values.length(), symbolic.values.length())
}

///|
test "numeric cholesky rejects a non-positive-definite matrix" {
  let matrix = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  match @solvers.numeric_cholesky(matrix) {
    Ok(_) => fail("numeric cholesky accepted a non-PD matrix")
    Err(error) => assert_eq(error, @core.SparseError::NumericalBreakdown)
  }
  match @solvers.cholesky_solve(matrix, [1.0, 1.0]) {
    Ok(_) => fail("cholesky solve accepted a non-PD matrix")
    Err(error) => assert_eq(error, @core.SparseError::NumericalBreakdown)
  }
}

///|
test "cholesky_solve handles an ill-conditioned Hilbert SPD system" {
  let dense = numeric_cholesky_hilbert_dense(5)
  let matrix = @core.from_dense(dense, 0.0)
  let right_hand_side = numeric_cholesky_row_sums(dense)
  let exact = [1.0, 1.0, 1.0, 1.0, 1.0]
  let direct = match @solvers.cholesky_solve(matrix, right_hand_side) {
    Ok(value) => value
    Err(_) => fail("cholesky solve failed for Hilbert matrix")
  }
  let direct_error = numeric_cholesky_max_abs_error(direct, exact)
  assert_true(direct_error < 1.0e-6)

  match @solvers.pcg_solve(matrix, right_hand_side, 1.0e-12, 2000) {
    Ok(iterative) => {
      let iterative_error = numeric_cholesky_max_abs_error(iterative, exact)
      assert_true(direct_error <= iterative_error + 1.0e-8)
    }
    Err(_) => ()
  }
}

///|
test "numeric cholesky solves a filled sparse star system" {
  let dense = [
    [4.0, 1.0, 1.0, 1.0],
    [1.0, 4.0, 0.0, 0.0],
    [1.0, 0.0, 4.0, 0.0],
    [1.0, 0.0, 0.0, 4.0],
  ]
  let matrix = @core.from_dense(dense, 0.0)
  let solution = match @solvers.cholesky_solve(matrix, [7.0, 5.0, 5.0, 5.0]) {
    Ok(value) => value
    Err(_) => fail("cholesky solve failed for filled star matrix")
  }
  assert_true(
    numeric_cholesky_max_abs_error(solution, [1.0, 1.0, 1.0, 1.0]) < 1.0e-9,
  )

  let factor = match @solvers.numeric_cholesky(matrix) {
    Ok(value) => value
    Err(_) => fail("numeric cholesky failed for filled star matrix")
  }
  assert_eq(factor.col_indices, [0, 0, 1, 0, 1, 2, 0, 1, 2, 3])
}

///|
test "cholesky_solve rejects dimension mismatches" {
  let matrix = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  match @solvers.cholesky_solve(matrix, [1.0]) {
    Ok(_) => fail("cholesky solve accepted a mismatched right-hand side")
    Err(error) => assert_eq(error, @core.SparseError::DimensionMismatch)
  }
}
