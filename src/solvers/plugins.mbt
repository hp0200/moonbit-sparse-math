///|
const PLUGINS_DEFAULT_TOL : Double = 1.0e-10

///|
const PLUGINS_DEFAULT_MAX_ITER : Int32 = 200

///|
const PLUGINS_DEFAULT_GMRES_RESTART : Int32 = 32

///|
/// Configurable PCG solver plugin.
///
/// `PCGSolver::new` and `PCGSolver::default` keep the legacy Jacobi-only
/// default path and install no custom preconditioner. A custom preconditioner
/// is enabled only by constructing the solver through
/// `PCGSolver::with_preconditioner`.
pub struct PCGSolver {
  tol : Double
  max_iter : Int32
  precond : &Preconditioner?
}

///|
/// Creates a PCG solver using the legacy Jacobi preconditioner (no custom
/// preconditioner is installed; use `PCGSolver::with_preconditioner` for a
/// custom preconditioner).
pub fn PCGSolver::new(tol : Double, max_iter : Int32) -> PCGSolver {
  PCGSolver::{ tol, max_iter, precond: None, }
}

///|
/// Default PCG solver with the legacy Jacobi preconditioner and default
/// tolerance/iteration settings; no custom preconditioner is installed.
pub fn PCGSolver::default() -> PCGSolver {
  PCGSolver::new(PLUGINS_DEFAULT_TOL, PLUGINS_DEFAULT_MAX_ITER)
}

///|
/// Creates a PCG solver that applies the supplied preconditioner on each
/// iteration. Passing `JacobiPreconditioner` or `ILU0Preconditioner` selects
/// that preconditioner, while `PCGSolver::new` and `PCGSolver::default` keep
/// the legacy Jacobi behavior. This explicit constructor is the only
/// `PCGSolver` constructor that installs a custom preconditioner; the legacy
/// functions `pcg_solve` and `pcg_solve_typed` remain Jacobi-only.
pub fn PCGSolver::with_preconditioner(
  tol : Double,
  max_iter : Int32,
  precond : &Preconditioner,
) -> PCGSolver {
  PCGSolver::{ tol, max_iter, precond: Some(precond), }
}

///|
/// Runs PCG with the configured preconditioner and returns the solution along
/// with the iteration count. Without an explicit preconditioner this keeps the
/// legacy Jacobi behavior of `PCGSolver` unchanged.
pub fn PCGSolver::solve_with_iterations(
  self : PCGSolver,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[(Array[Double], Int32), @core.SparseError] {
  match self.precond {
    Some(preconditioner) =>
      pcg_solve_preconditioned_with_iterations(
        a,
        b,
        self.tol,
        self.max_iter,
        preconditioner,
      )
    None => pcg_solve_typed_with_iterations(a, b, self.tol, self.max_iter)
  }
}

///|
pub impl LinearSolver for PCGSolver with fn solve(
  self : PCGSolver,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  match self.solve_with_iterations(a, b) {
    Ok((solution, _)) => Ok(solution)
    Err(error) => Err(error)
  }
}

///|
/// Configurable restarted GMRES solver plugin.
pub struct GMRESSolver {
  restart : Int32
  tol : Double
  max_iter : Int32
}

///|
pub fn GMRESSolver::new(
  tol : Double,
  max_iter : Int32,
  restart : Int32,
) -> GMRESSolver {
  GMRESSolver::{ restart, tol, max_iter, }
}

///|
pub fn GMRESSolver::default() -> GMRESSolver {
  GMRESSolver::new(
    PLUGINS_DEFAULT_TOL,
    PLUGINS_DEFAULT_MAX_ITER,
    PLUGINS_DEFAULT_GMRES_RESTART,
  )
}

///|
pub impl LinearSolver for GMRESSolver with fn solve(
  self : GMRESSolver,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  gmres_solve(a, b, self.restart, self.tol, self.max_iter)
}

///|
/// Sparse Cholesky direct solver plugin.
pub struct CholeskySolver {}

///|
pub fn CholeskySolver::new() -> CholeskySolver {
  CholeskySolver::{ }
}

///|
pub fn CholeskySolver::default() -> CholeskySolver {
  CholeskySolver::new()
}

///|
pub impl LinearSolver for CholeskySolver with fn solve(
  _self : CholeskySolver,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  cholesky_solve(a, b)
}
