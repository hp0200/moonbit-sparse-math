///|
fn cholesky_ordering_hilbert_dense(n : Int32) -> Array[Array[Double]] {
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
fn cholesky_ordering_residual(
  matrix : @core.SparseMatrix[Double],
  b : Array[Double],
  x : Array[Double],
) -> Double {
  let ax = @core.spmv(matrix, x).unwrap()
  let mut squared = 0.0
  for i = 0; i < b.length(); i = i + 1 {
    let difference = ax[i] - b[i]
    squared = squared + difference * difference
  }
  squared.sqrt()
}

///|
test "cholesky solve handles poorly ordered star systems without panic" {
  let n = 6
  let star : Array[Array[Double]] = []
  for row = 0; row < n; row = row + 1 {
    let values = Array::make(n, 0.0)
    values[row] = 4.0
    if row == 0 {
      for col = 1; col < n; col = col + 1 {
        values[col] = 1.0
      }
    } else {
      values[0] = 1.0
    }
    star.push(values)
  }
  let matrix = @core.from_dense(star, 0.0)
  let exact = Array::make(n, 1.0)
  let b = @core.spmv(matrix, exact).unwrap()
  let solution = match @solvers.cholesky_solve(matrix, b) {
    Ok(value) => value
    Err(_) => fail("cholesky solve failed for poorly ordered star matrix")
  }
  assert_true(cholesky_ordering_residual(matrix, b, solution) < 1.0e-8)
}

///|
test "cholesky solve returns result or breakdown on near-singular SPD input" {
  let n = 6
  let dense = cholesky_ordering_hilbert_dense(n)
  let matrix = @core.from_dense(dense, 0.0)
  let b : Array[Double] = []
  for row in dense {
    let mut sum = 0.0
    for value in row {
      sum = sum + value
    }
    b.push(sum)
  }
  match @solvers.cholesky_solve(matrix, b) {
    Ok(solution) => {
      assert_eq(solution.length(), n)
      for value in solution {
        assert_false(value.is_nan() || value.is_inf())
      }
      assert_true(cholesky_ordering_residual(matrix, b, solution) < 1.0e-4)
    }
    Err(@core.SparseError::NumericalBreakdown) => ()
    Err(_) => fail("unexpected error for near-singular SPD input")
  }
}
