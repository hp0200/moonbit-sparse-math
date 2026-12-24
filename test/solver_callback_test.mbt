///|
fn solver_callback_max_abs_error(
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
test "pcg callback records monotonic residual trajectory without changing solution" {
  let matrix = @core.from_dense(
    [[4.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]],
    0.0,
  )
  let b = [1.0, 2.0, 3.0]
  let history : Array[@solvers.SolverIteration] = []
  let solution = match
    @solvers.pcg_solve_typed_with_callback(matrix, b, 1.0e-10, 100, info => {
      history.push(info)
    }) {
    Ok(value) => value
    Err(_) => fail("pcg callback solve failed")
  }
  let reference = @solvers.pcg_solve_typed(matrix, b, 1.0e-10, 100).unwrap()
  assert_true(solver_callback_max_abs_error(solution, reference) < 1.0e-12)
  assert_true(history.length() >= 2)
  assert_eq(history[0].iteration, 0)
  assert_true((history[0].relative_residual - 1.0).abs() < 1.0e-12)
  assert_true(history[0].residual_norm > 0.0)
  for index = 1; index < history.length(); index = index + 1 {
    assert_eq(history[index].iteration, index)
    assert_true(history[index].relative_residual >= 0.0)
    assert_true(history[index].residual_norm.is_nan() == false)
    assert_true(history[index].residual_norm.is_inf() == false)
    assert_true(
      history[index].residual_norm <= history[index - 1].residual_norm + 1.0e-12,
    )
  }
  let last = history[history.length() - 1]
  assert_true(last.iteration + 1 == history.length())
  assert_true(last.relative_residual <= 1.0e-9)
}

///|
test "pcg callback records max_iter exhaustion before returning NotConverged" {
  let matrix = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let history : Array[@solvers.SolverIteration] = []
  match
    @solvers.pcg_solve_typed_with_callback(matrix, [6.0, 7.0], 1.0e-12, 1, info => {
      history.push(info)
    }) {
    Err(@core.SparseError::NotConverged) => ()
    Err(_) => fail("unexpected PCG callback error")
    Ok(_) => fail("PCG callback unexpectedly converged in one iteration")
  }
  assert_eq(history.length(), 2)
  assert_eq(history[0].iteration, 0)
  assert_eq(history[1].iteration, 1)
}

///|
test "gmres callback records non-increasing residual estimates without changing solution" {
  let matrix = @core.from_dense(
    [[4.0, 1.0, 2.0], [0.0, 3.0, 1.0], [1.0, 0.0, 2.0]],
    0.0,
  )
  let expected = [1.0, 2.0, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let history : Array[@solvers.SolverIteration] = []
  let solution = match
    @solvers.gmres_solve_with_callback(matrix, b, 3, 1.0e-10, 50, info => {
      history.push(info)
    }) {
    Ok(value) => value
    Err(_) => fail("GMRES callback solve failed")
  }
  let reference = @solvers.gmres_solve(matrix, b, 3, 1.0e-10, 50).unwrap()
  assert_true(solver_callback_max_abs_error(solution, reference) < 1.0e-12)
  assert_true(solver_callback_max_abs_error(solution, expected) < 1.0e-6)
  assert_true(history.length() >= 2)
  assert_eq(history[0].iteration, 0)
  assert_true((history[0].relative_residual - 1.0).abs() < 1.0e-12)
  for index = 1; index < history.length(); index = index + 1 {
    assert_eq(history[index].iteration, index)
    assert_true(history[index].relative_residual >= 0.0)
    assert_true(
      history[index].residual_norm <= history[index - 1].residual_norm + 1.0e-12,
    )
  }
  let last = history[history.length() - 1]
  assert_true(last.iteration + 1 == history.length())
  assert_true(last.relative_residual <= 1.0e-9)
}

///|
test "gmres callback records max_iter exhaustion before returning NotConverged" {
  let matrix = @core.from_dense(
    [[1.0, 0.0, 0.0], [0.0, 2.0, 0.0], [0.0, 0.0, 3.0]],
    0.0,
  )
  let history : Array[@solvers.SolverIteration] = []
  match
    @solvers.gmres_solve_with_callback(matrix, [1.0, 1.0, 1.0], 3, 1.0e-14, 1, info => {
      history.push(info)
    }) {
    Err(@core.SparseError::NotConverged) => ()
    Err(_) => fail("unexpected GMRES callback error")
    Ok(_) => fail("GMRES callback unexpectedly converged in one iteration")
  }
  assert_eq(history.length(), 2)
  assert_eq(history[0].iteration, 0)
  assert_eq(history[1].iteration, 1)
}
