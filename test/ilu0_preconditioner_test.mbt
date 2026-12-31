///|
fn ilu0_max_abs_error(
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
fn ilu0_residual_norm(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x : Array[Double],
) -> Double {
  let ax = @core.spmv(a, x).unwrap()
  let mut squared = 0.0
  for i = 0; i < b.length(); i = i + 1 {
    let difference = b[i] - ax[i]
    squared = squared + difference * difference
  }
  squared.sqrt()
}

///|
fn ilu0_expect_error(
  result : Result[@solvers.ILU0Preconditioner, @core.SparseError],
  expected : @core.SparseError,
) -> Unit raise {
  match result {
    Err(error) => assert_eq(error, expected)
    Ok(_) => fail("expected an ILU(0) construction error")
  }
}

///|
fn ilu0_tridiagonal_spd(size : Int32) -> @core.SparseMatrix[Double] {
  let dense : Array[Array[Double]] = []
  for row_index = 0; row_index < size; row_index = row_index + 1 {
    let row = Array::make(size, 0.0)
    row[row_index] = 4.0
    if row_index > 0 {
      row[row_index - 1] = -1.0
    }
    if row_index + 1 < size {
      row[row_index + 1] = -1.0
    }
    dense.push(row)
  }
  @core.from_dense(dense, 0.0)
}

///|
fn ilu0_laplacian_2d(size : Int32) -> @core.SparseMatrix[Double] {
  let n = size * size
  let dense : Array[Array[Double]] = []
  for row = 0; row < n; row = row + 1 {
    let entries = Array::make(n, 0.0)
    let grid_row = row / size
    let grid_col = row % size
    entries[row] = 4.0
    if grid_col > 0 {
      entries[row - 1] = -1.0
    }
    if grid_col + 1 < size {
      entries[row + 1] = -1.0
    }
    if grid_row > 0 {
      entries[row - size] = -1.0
    }
    if grid_row + 1 < size {
      entries[row + size] = -1.0
    }
    dense.push(entries)
  }
  @core.from_dense(dense, 0.0)
}

///|
test "ILU0Preconditioner applies forward and backward substitution" {
  let matrix = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let preconditioner = @solvers.ILU0Preconditioner::from_matrix(matrix).unwrap()
  let applied = @solvers.Preconditioner::apply(preconditioner, [6.0, 7.0])
  assert_true(ilu0_max_abs_error(applied, [1.0, 2.0]) < 1.0e-12)
  let mismatched = @solvers.Preconditioner::apply(preconditioner, [
    1.0, 2.0, 3.0,
  ])
  assert_eq(mismatched.length(), 0)
}

///|
test "ILU0Preconditioner rejects zero pivots" {
  let missing_diagonal = @core.from_dense([[0.0, 1.0], [1.0, 0.0]], 0.0)
  ilu0_expect_error(
    @solvers.ILU0Preconditioner::from_matrix(missing_diagonal),
    @core.SparseError::NumericalBreakdown,
  )
  let zero_schur = @core.from_dense([[1.0, 1.0], [1.0, 1.0]], 0.0)
  ilu0_expect_error(
    @solvers.ILU0Preconditioner::from_matrix(zero_schur),
    @core.SparseError::NumericalBreakdown,
  )
}

///|
test "ILU0Preconditioner rejects non-finite values" {
  let non_finite = @core.from_dense([[4.0, 0.0 / 0.0], [1.0, 3.0]], 0.0)
  ilu0_expect_error(
    @solvers.ILU0Preconditioner::from_matrix(non_finite),
    @core.SparseError::NumericalBreakdown,
  )
}

///|
test "ILU0Preconditioner rejects non-square matrices and malformed CSR" {
  let wide = @core.from_dense([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], 0.0)
  ilu0_expect_error(
    @solvers.ILU0Preconditioner::from_matrix(wide),
    @core.SparseError::DimensionMismatch,
  )
  let tall = @core.from_dense([[1.0, 2.0], [3.0, 4.0], [5.0, 6.0]], 0.0)
  ilu0_expect_error(
    @solvers.ILU0Preconditioner::from_matrix(tall),
    @core.SparseError::DimensionMismatch,
  )
  let length_mismatch : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  ilu0_expect_error(
    @solvers.ILU0Preconditioner::from_matrix(length_mismatch),
    @core.SparseError::NumericalBreakdown,
  )
  let bad_row_ptr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0, 1],
    row_ptr: [0, 1, 3],
    cols: 2,
  }
  ilu0_expect_error(
    @solvers.ILU0Preconditioner::from_matrix(bad_row_ptr),
    @core.SparseError::NumericalBreakdown,
  )
}

///|
test "ILU0 preconditioned PCG is no worse than Jacobi on a SPD matrix" {
  let size = 8
  let matrix = ilu0_tridiagonal_spd(size)
  let exact : Array[Double] = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0]
  let b = @core.spmv(matrix, exact).unwrap()
  let jacobi = @solvers.JacobiPreconditioner::from_matrix(matrix).unwrap()
  let ilu = @solvers.ILU0Preconditioner::from_matrix(matrix).unwrap()
  let (jacobi_solution, jacobi_iterations) = @solvers.pcg_solve_preconditioned_with_iterations(
    matrix,
    b,
    1.0e-12,
    200,
    jacobi as &@solvers.Preconditioner,
  ).unwrap()
  let (ilu_solution, ilu_iterations) = @solvers.pcg_solve_preconditioned_with_iterations(
    matrix,
    b,
    1.0e-12,
    200,
    ilu as &@solvers.Preconditioner,
  ).unwrap()
  let jacobi_residual = ilu0_residual_norm(matrix, b, jacobi_solution)
  let ilu_residual = ilu0_residual_norm(matrix, b, ilu_solution)
  println(
    "ILU(0) PCG: iterations=\{ilu_iterations}, residual=\{ilu_residual}; Jacobi PCG: iterations=\{jacobi_iterations}, residual=\{jacobi_residual}",
  )
  assert_true(ilu_iterations <= jacobi_iterations)
  assert_true(ilu_residual < 1.0e-9)
  assert_true(jacobi_residual < 1.0e-9)
  assert_true(ilu0_max_abs_error(ilu_solution, exact) < 1.0e-8)
  assert_true(ilu0_max_abs_error(jacobi_solution, exact) < 1.0e-8)
}

///|
test "PCGSolver default and explicit Jacobi keep legacy results" {
  let matrix = @core.from_dense(
    [[4.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]],
    0.0,
  )
  let b = [1.0, 2.0, 3.0]
  let reference = @solvers.cholesky_solve(matrix, b).unwrap()
  let typed_solution = @solvers.pcg_solve_typed(matrix, b, 1.0e-10, 200).unwrap()
  let legacy_solution = @solvers.pcg_solve(matrix, b, 1.0e-10, 200).unwrap()
  let default_solution = @solvers.LinearSolver::solve(
    @solvers.PCGSolver::default(),
    matrix,
    b,
  ).unwrap()
  let jacobi = @solvers.JacobiPreconditioner::from_matrix(matrix).unwrap()
  let jacobi_solver = @solvers.PCGSolver::with_preconditioner(
    1.0e-10,
    200,
    jacobi as &@solvers.Preconditioner,
  )
  let jacobi_solution = @solvers.LinearSolver::solve(jacobi_solver, matrix, b).unwrap()
  assert_true(ilu0_max_abs_error(typed_solution, reference) < 1.0e-9)
  assert_true(ilu0_max_abs_error(legacy_solution, reference) < 1.0e-9)
  assert_true(ilu0_max_abs_error(default_solution, reference) < 1.0e-9)
  assert_true(ilu0_max_abs_error(jacobi_solution, reference) < 1.0e-9)
}

///|
test "PCGSolver accepts IdentityPreconditioner and ILU0 on SPD systems" {
  let matrix = ilu0_laplacian_2d(3)
  let b : Array[Double] = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0]
  let identity = @solvers.IdentityPreconditioner::new()
  let identity_solver = @solvers.PCGSolver::with_preconditioner(
    1.0e-12,
    200,
    identity as &@solvers.Preconditioner,
  )
  let identity_solution = @solvers.LinearSolver::solve(
    identity_solver, matrix, b,
  ).unwrap()
  assert_true(ilu0_residual_norm(matrix, b, identity_solution) < 1.0e-9)

  let ilu = @solvers.ILU0Preconditioner::from_matrix(matrix).unwrap()
  let ilu_solver = @solvers.PCGSolver::with_preconditioner(
    1.0e-12,
    200,
    ilu as &@solvers.Preconditioner,
  )
  let (ilu_solution, iterations) = @solvers.PCGSolver::solve_with_iterations(
    ilu_solver, matrix, b,
  ).unwrap()
  assert_true(iterations > 0)
  assert_true(ilu0_residual_norm(matrix, b, ilu_solution) < 1.0e-9)
  let direct_solution = @solvers.pcg_solve_typed_with_preconditioner(
    matrix,
    b,
    1.0e-12,
    200,
    ilu as &@solvers.Preconditioner,
  ).unwrap()
  assert_true(ilu0_max_abs_error(ilu_solution, direct_solution) < 1.0e-9)
}

///|
test "PCGSolver rejects a preconditioner built for another dimension" {
  let matrix = ilu0_tridiagonal_spd(4)
  let smaller = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let ilu = @solvers.ILU0Preconditioner::from_matrix(smaller).unwrap()
  let solver = @solvers.PCGSolver::with_preconditioner(
    1.0e-10,
    200,
    ilu as &@solvers.Preconditioner,
  )
  match @solvers.LinearSolver::solve(solver, matrix, [1.0, 2.0, 3.0, 4.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(_) => fail("unexpected error for preconditioner dimension mismatch")
    Ok(_) => fail("dimension mismatch preconditioner should return Err")
  }
}
