///|
fn facade_test_max_abs_error(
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
test "solve returns a Cholesky report for a small SPD system" {
  let matrix = @core.from_dense(
    [[4.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]],
    0.0,
  )
  let report = @solvers.solve(
    matrix,
    [1.0, 2.0, 3.0],
    @solvers.SolverConfig::default(),
  ).unwrap()
  assert_eq(report.method_used, "Cholesky")
  assert_eq(report.iterations, 0)
  assert_true(report.residual < 1.0e-9)
  assert_true(report.diagnostic_msg.length() > 0)
  assert_true(
    facade_test_max_abs_error(report.solution, [
      0.2222222222222222, 0.1111111111111111, 1.4444444444444444,
    ]) <
    1.0e-9,
  )
}

///|
test "solve routes a non-symmetric system to GMRES" {
  let matrix = @core.from_dense(
    [[4.0, 1.0, 2.0], [0.0, 3.0, 1.0], [1.0, 0.0, 2.0]],
    0.0,
  )
  let expected = [1.0, 2.0, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let report = @solvers.solve(matrix, b, @solvers.SolverConfig::default()).unwrap()
  assert_eq(report.method_used, "GMRES")
  assert_true(report.iterations > 0)
  assert_true(report.residual < 1.0e-8)
  assert_true(facade_test_max_abs_error(report.solution, expected) < 1.0e-6)
}

///|
test "solve routes a large SPD system to PCG" {
  let size = 129
  let dense : Array[Array[Double]] = []
  for row_index = 0; row_index < size; row_index = row_index + 1 {
    let row = Array::make(size, 0.0)
    row[row_index] = 2.0
    dense.push(row)
  }
  let matrix = @core.from_dense(dense, 0.0)
  let b = Array::make(size, 1.0)
  let report = @solvers.solve(
    matrix,
    b,
    @solvers.SolverConfig::new(1.0e-10, 20, false),
  ).unwrap()
  assert_eq(report.method_used, "PCG")
  assert_true(report.iterations > 0)
  assert_true(report.residual < 1.0e-9)
  assert_true(report.solution[0] > 0.499999)
  assert_true(report.solution[size - 1] < 0.500001)
}

///|
test "solve rejects a structurally singular system before factorization" {
  let matrix = @core.from_dense([[1.0, 0.0], [1.0, 0.0]], 0.0)
  match @solvers.solve(matrix, [1.0, 2.0], @solvers.SolverConfig::default()) {
    Err(@core.SparseError::StructuralSingular) => ()
    Err(_) => fail("unexpected error for structurally singular system")
    Ok(_) => fail("structurally singular system should be rejected")
  }
}

///|
test "quick_solve returns Err for a singular matrix" {
  match @solvers.quick_solve([[1.0, 0.0], [1.0, 0.0]], [1.0, 2.0]) {
    Err(@core.SparseError::StructuralSingular) => ()
    Err(_) => fail("unexpected error for structurally singular system")
    Ok(_) => fail("structurally singular system should return Err")
  }
}

///|
test "quick_solve solves a well-conditioned dense system" {
  let solution = @solvers.quick_solve([[4.0, 1.0], [1.0, 3.0]], [6.0, 7.0]).unwrap()
  assert_true(facade_test_max_abs_error(solution, [1.0, 2.0]) < 1.0e-8)
}

///|
test "solve routes near-tolerance undecidable SPD away from Cholesky" {
  let matrix = @core.from_dense([[1.0, 1.0], [1.0, 1.0 + 1.0e-14]], 0.0)
  match @solvers.solve(matrix, [1.0, 1.0], @solvers.SolverConfig::default()) {
    Ok(report) => {
      assert_eq(report.method_used, "GMRES")
      assert_true(report.diagnostic_msg.contains("不可判定"))
    }
    Err(@core.SparseError::NotConverged) => ()
    Err(_) => fail("unexpected error for near-tolerance undecidable SPD")
  }
}

///|
test "solve routes large undecidable SPD to GMRES safely" {
  let size = 129
  let dense : Array[Array[Double]] = []
  for row_index = 0; row_index < size; row_index = row_index + 1 {
    let row = Array::make(size, 0.0)
    if row_index == 0 {
      row[0] = 1.0
      row[1] = 2.0
    } else if row_index == 1 {
      row[0] = 2.0
      row[1] = 5.0
    } else {
      row[row_index] = 2.0
    }
    dense.push(row)
  }
  let matrix = @core.from_dense(dense, 0.0)
  let expected = Array::make(size, 1.0)
  let b = @core.spmv(matrix, expected).unwrap()
  let report = @solvers.solve(
    matrix,
    b,
    @solvers.SolverConfig::new(1.0e-10, 300, false),
  ).unwrap()
  assert_eq(report.method_used, "GMRES")
  assert_true(report.diagnostic_msg.contains("不可判定"))
  assert_true(report.residual < 1.0e-8)
  assert_true(facade_test_max_abs_error(report.solution, expected) < 1.0e-6)
}

///|
test "solve routes symmetric non-SPD system to GMRES without Cholesky" {
  let matrix = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  let expected = [1.0, -1.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let report = @solvers.solve(matrix, b, @solvers.SolverConfig::default()).unwrap()
  assert_eq(report.method_used, "GMRES")
  assert_true(report.diagnostic_msg.contains("非正定"))
  assert_true(report.residual < 1.0e-8)
  assert_true(facade_test_max_abs_error(report.solution, expected) < 1.0e-6)
}
