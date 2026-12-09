///|
fn gmres_test_matrix() -> @core.SparseMatrix[Double] {
  @core.from_dense([[4.0, 1.0, 2.0], [0.0, 3.0, 1.0], [1.0, 0.0, 2.0]], 0.0)
}

///|
fn gmres_max_abs_error(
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
fn gmres_relative_residual(
  matrix : @core.SparseMatrix[Double],
  x : Array[Double],
  b : Array[Double],
) -> Double {
  let ax = @core.spmv(matrix, x).unwrap()
  let mut residual_squared = 0.0
  let mut rhs_squared = 0.0
  for i = 0; i < b.length(); i = i + 1 {
    let residual = b[i] - ax[i]
    residual_squared = residual_squared + residual * residual
    rhs_squared = rhs_squared + b[i] * b[i]
  }
  if rhs_squared == 0.0 {
    return residual_squared.sqrt()
  }
  (residual_squared / rhs_squared).sqrt()
}

///|
fn gmres_error_label(error : @core.SparseError) -> String {
  match error {
    @core.SparseError::DimensionMismatch => "DimensionMismatch"
    @core.SparseError::NumericalBreakdown => "NumericalBreakdown"
    @core.SparseError::NotConverged => "NotConverged"
    @core.SparseError::StructuralSingular => "StructuralSingular"
  }
}

///|
test "gmres solves a non-symmetric 3x3 system" {
  let matrix = gmres_test_matrix()
  let expected = [1.0, 2.0, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let x = match @solvers.gmres_solve(matrix, b, 3, 1.0e-10, 50) {
    Ok(value) => value
    Err(error) => fail("GMRES failed: \{gmres_error_label(error)}")
  }
  assert_true(gmres_max_abs_error(x, expected) < 1.0e-6)
  assert_true(gmres_relative_residual(matrix, x, b) < 1.0e-8)
}

///|
test "gmres restart path converges" {
  let matrix = gmres_test_matrix()
  let expected = [1.0, 2.0, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let x = match @solvers.gmres_solve(matrix, b, 2, 1.0e-10, 20) {
    Ok(value) => value
    Err(error) => fail("restarted GMRES failed: \{gmres_error_label(error)}")
  }
  assert_true(gmres_max_abs_error(x, expected) < 1.0e-6)
}

///|
test "gmres rejects dimension mismatch" {
  let matrix = gmres_test_matrix()
  match @solvers.gmres_solve(matrix, [1.0, 2.0], 3, 1.0e-10, 20) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(error) => fail("unexpected GMRES error: \{gmres_error_label(error)}")
    Ok(_) => fail("dimension mismatch should return Err")
  }
}

///|
test "gmres rejects invalid parameters without panicking" {
  let matrix = gmres_test_matrix()
  let b = [12.0, 9.0, 7.0]
  match @solvers.gmres_solve(matrix, b, 0, 1.0e-10, 20) {
    Err(_) => ()
    Ok(_) => fail("restart=0 should return Err")
  }
  match @solvers.gmres_solve(matrix, b, 3, 0.0, 20) {
    Err(_) => ()
    Ok(_) => fail("tol=0 should return Err")
  }
  match @solvers.gmres_solve(matrix, b, 3, 1.0e-10, 0) {
    Err(_) => ()
    Ok(_) => fail("max_iter=0 should return Err")
  }
}

///|
test "gmres reports singular system as Err" {
  let matrix = @core.from_dense([[1.0, 1.0], [1.0, 1.0]], 0.0)
  match @solvers.gmres_solve(matrix, [1.0, 0.0], 2, 1.0e-10, 20) {
    Err(_) => ()
    Ok(_) => fail("singular inconsistent system should return Err")
  }
}

///|
test "gmres returns NotConverged when max_iter is exhausted" {
  let matrix = @core.from_dense(
    [[1.0, 0.0, 0.0], [0.0, 2.0, 0.0], [0.0, 0.0, 3.0]],
    0.0,
  )
  match @solvers.gmres_solve(matrix, [1.0, 1.0, 1.0], 3, 1.0e-14, 1) {
    Err(@core.SparseError::NotConverged) => ()
    Err(error) => fail("unexpected GMRES error: \{gmres_error_label(error)}")
    Ok(_) => fail("exhausted max_iter should return NotConverged")
  }
}

///|
test "gmres handles zero right-hand side" {
  let matrix = gmres_test_matrix()
  let x = match @solvers.gmres_solve(matrix, [0.0, 0.0, 0.0], 3, 1.0e-10, 20) {
    Ok(value) => value
    Err(error) =>
      fail("zero right-hand side failed: \{gmres_error_label(error)}")
  }
  assert_eq(x, [0.0, 0.0, 0.0])
}
