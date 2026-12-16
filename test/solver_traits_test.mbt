///|
fn solver_traits_max_abs_error(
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
test "IdentityPreconditioner leaves a residual unchanged" {
  let preconditioner = @solvers.IdentityPreconditioner::new()
  let residual = [1.0, -2.0, 3.5]
  let applied = @solvers.Preconditioner::apply(preconditioner, residual)
  assert_eq(applied, residual)
}

///|
test "JacobiPreconditioner applies the inverse diagonal" {
  let matrix = @core.from_dense([[4.0, 1.0], [1.0, 2.0]], 0.0)
  let preconditioner = @solvers.JacobiPreconditioner::from_matrix(matrix).unwrap()
  let applied = @solvers.Preconditioner::apply(preconditioner, [8.0, 6.0])
  assert_true(solver_traits_max_abs_error(applied, [2.0, 3.0]) < 1.0e-12)
}

///|
test "JacobiPreconditioner rejects a zero diagonal" {
  let matrix = @core.from_dense([[0.0, 1.0], [1.0, 0.0]], 0.0)
  match @solvers.JacobiPreconditioner::from_matrix(matrix) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    Err(_) => fail("unexpected error for zero diagonal")
    Ok(_) => fail("zero diagonal should return Err")
  }
}

///|
test "LinearSolver trait dispatches PCG, GMRES, and Cholesky" {
  let matrix = @core.from_dense(
    [[4.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]],
    0.0,
  )
  let b = [1.0, 2.0, 3.0]
  let expected = [0.2222222222222222, 0.1111111111111111, 1.4444444444444444]
  let solvers : Array[&@solvers.LinearSolver] = [
    @solvers.PCGSolver::default() as &@solvers.LinearSolver,
    @solvers.GMRESSolver::default() as &@solvers.LinearSolver,
    @solvers.CholeskySolver::new() as &@solvers.LinearSolver,
  ]
  for solver in solvers {
    let solution = @solvers.LinearSolver::solve(solver, matrix, b).unwrap()
    assert_true(solver_traits_max_abs_error(solution, expected) < 1.0e-6)
  }
}

///|
test "trait solver plugins match compatibility free functions" {
  let spd = @core.from_dense(
    [[4.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]],
    0.0,
  )
  let spd_rhs = [1.0, 2.0, 3.0]
  let pcg_legacy = @solvers.pcg_solve(spd, spd_rhs, 1.0e-10, 200).unwrap()
  let pcg_plugin = @solvers.LinearSolver::solve(
    @solvers.PCGSolver::default(),
    spd,
    spd_rhs,
  ).unwrap()
  assert_true(solver_traits_max_abs_error(pcg_plugin, pcg_legacy) < 1.0e-12)

  let cholesky_legacy = @solvers.cholesky_solve(spd, spd_rhs).unwrap()
  let cholesky_plugin = @solvers.LinearSolver::solve(
    @solvers.CholeskySolver::new(),
    spd,
    spd_rhs,
  ).unwrap()
  assert_true(
    solver_traits_max_abs_error(cholesky_plugin, cholesky_legacy) < 1.0e-12,
  )

  let nonsymmetric = @core.from_dense(
    [[4.0, 1.0, 2.0], [0.0, 3.0, 1.0], [1.0, 0.0, 2.0]],
    0.0,
  )
  let expected = [1.0, 2.0, 3.0]
  let rhs = @core.spmv(nonsymmetric, expected).unwrap()
  let gmres_legacy = @solvers.gmres_solve(nonsymmetric, rhs, 32, 1.0e-10, 200).unwrap()
  let gmres_plugin = @solvers.LinearSolver::solve(
    @solvers.GMRESSolver::default(),
    nonsymmetric,
    rhs,
  ).unwrap()
  assert_true(solver_traits_max_abs_error(gmres_plugin, gmres_legacy) < 1.0e-12)
}
