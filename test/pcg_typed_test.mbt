///|
fn pcg_typed_assert_error(
  result : Result[Array[Double], @core.SparseError],
  expected : @core.SparseError,
) -> Unit raise {
  match result {
    Err(error) => assert_eq(error, expected)
    Ok(_) => fail("expected a typed PCG error")
  }
}

///|
fn pcg_typed_assert_close(
  actual : Array[Double],
  expected : Array[Double],
) -> Unit raise {
  assert_eq(actual.length(), expected.length())
  for i = 0; i < actual.length(); i = i + 1 {
    assert_true((actual[i] - expected[i]).abs() < 1.0e-8)
  }
}

///|
test "typed pcg solves SPD systems and matches legacy pcg" {
  let matrix = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let b = [6.0, 7.0]
  let typed = @solvers.pcg_solve_typed(matrix, b, 1.0e-10, 20).unwrap()
  let legacy = @solvers.pcg_solve(matrix, b, 1.0e-10, 20).unwrap()
  pcg_typed_assert_close(typed, [1.0, 2.0])
  pcg_typed_assert_close(typed, legacy)
}

///|
test "typed pcg reports NotConverged when iteration budget is exhausted" {
  let matrix = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let b = [6.0, 7.0]
  pcg_typed_assert_error(
    @solvers.pcg_solve_typed(matrix, b, 1.0e-12, 1),
    @core.SparseError::NotConverged,
  )
}

///|
test "typed pcg reports NumericalBreakdown for zero diagonal and invalid values" {
  let zero_diagonal = @core.from_dense([[0.0, 1.0], [1.0, 0.0]], 0.0)
  let b = [1.0, 1.0]
  pcg_typed_assert_error(
    @solvers.pcg_solve_typed(zero_diagonal, b, 1.0e-10, 100),
    @core.SparseError::NumericalBreakdown,
  )

  let spd = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let non_finite_b : Array[Double] = [0.0 / 0.0, 7.0]
  pcg_typed_assert_error(
    @solvers.pcg_solve_typed(spd, non_finite_b, 1.0e-10, 20),
    @core.SparseError::NumericalBreakdown,
  )
  pcg_typed_assert_error(
    @solvers.pcg_solve_typed(spd, [6.0, 7.0], 0.0, 20),
    @core.SparseError::NumericalBreakdown,
  )
  pcg_typed_assert_error(
    @solvers.pcg_solve_typed(spd, [6.0, 7.0], 1.0e-10, 0),
    @core.SparseError::NumericalBreakdown,
  )
}

///|
test "typed pcg reports StructuralSingular for rank-deficient patterns" {
  let singular = @core.from_dense([[1.0, 0.0], [1.0, 0.0]], 0.0)
  pcg_typed_assert_error(
    @solvers.pcg_solve_typed(singular, [1.0, 2.0], 1.0e-10, 20),
    @core.SparseError::StructuralSingular,
  )
}

///|
test "typed pcg reports DimensionMismatch for incompatible right-hand sides" {
  let matrix = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  pcg_typed_assert_error(
    @solvers.pcg_solve_typed(matrix, [1.0], 1.0e-10, 20),
    @core.SparseError::DimensionMismatch,
  )
}

///|
test "legacy pcg keeps its existing string error behavior" {
  let matrix = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  match @solvers.pcg_solve(matrix, [6.0, 7.0], 1.0e-12, 1) {
    Err(message) => assert_eq(message, "Did not converge")
    Ok(_) => fail("legacy pcg unexpectedly converged with one iteration")
  }

  let zero_diagonal = @core.from_dense([[0.0, 1.0], [1.0, 0.0]], 0.0)
  match @solvers.pcg_solve(zero_diagonal, [1.0, 1.0], 1.0e-10, 100) {
    Err(message) =>
      assert_eq(message, "Matrix is singular or dimension mismatch")
    Ok(_) => fail("legacy pcg accepted a zero diagonal matrix")
  }
}

///|
test "PCGSolver plugin propagates typed SparseError variants" {
  let spd = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  pcg_typed_assert_error(
    @solvers.LinearSolver::solve(@solvers.PCGSolver::new(1.0e-12, 1), spd, [
      6.0, 7.0,
    ]),
    @core.SparseError::NotConverged,
  )
  pcg_typed_assert_error(
    @solvers.LinearSolver::solve(@solvers.PCGSolver::new(1.0e-10, 100), spd, [
      1.0,
    ]),
    @core.SparseError::DimensionMismatch,
  )

  let zero_diagonal = @core.from_dense([[0.0, 1.0], [1.0, 0.0]], 0.0)
  pcg_typed_assert_error(
    @solvers.LinearSolver::solve(
      @solvers.PCGSolver::new(1.0e-10, 100),
      zero_diagonal,
      [1.0, 1.0],
    ),
    @core.SparseError::NumericalBreakdown,
  )

  let singular = @core.from_dense([[1.0, 0.0], [1.0, 0.0]], 0.0)
  pcg_typed_assert_error(
    @solvers.LinearSolver::solve(
      @solvers.PCGSolver::new(1.0e-10, 100),
      singular,
      [1.0, 2.0],
    ),
    @core.SparseError::StructuralSingular,
  )
}

///|
test "facade PCG path returns typed NotConverged without string matching" {
  let size = 129
  let dense : Array[Array[Double]] = []
  for row_index = 0; row_index < size; row_index = row_index + 1 {
    let row = Array::make(size, 0.0)
    row[row_index] = 4.0
    if row_index > 0 {
      row[row_index - 1] = 1.0
    }
    if row_index + 1 < size {
      row[row_index + 1] = 1.0
    }
    dense.push(row)
  }
  let matrix = @core.from_dense(dense, 0.0)
  let b = Array::make(size, 1.0)
  let config = @solvers.SolverConfig::new(1.0e-12, 1, false)
  match @solvers.solve(matrix, b, config) {
    Err(@core.SparseError::NotConverged) => ()
    Err(_) => fail("unexpected error from facade PCG path")
    Ok(_) => fail("facade PCG unexpectedly converged with one iteration")
  }
}
