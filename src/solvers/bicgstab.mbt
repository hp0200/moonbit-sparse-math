///|
const BICGSTAB_BREAKDOWN_FLOOR : Double = 1.0e-300

///|
fn bicgstab_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn bicgstab_dot(a : Array[Double], b : Array[Double]) -> Double {
  let mut sum = 0.0
  for i = 0; i < a.length(); i = i + 1 {
    sum = sum + a[i] * b[i]
  }
  sum
}

///|
fn bicgstab_emit(
  callback : (SolverIteration) -> Unit,
  iteration : Int32,
  residual_norm : Double,
  b_norm : Double,
) -> Unit {
  let relative_residual = if b_norm > 0.0 {
    residual_norm / b_norm
  } else {
    0.0
  }
  callback(SolverIteration::{ iteration, residual_norm, relative_residual, })
}

///|
fn bicgstab_noop_iteration(_info : SolverIteration) -> Unit {
  ()
}

///|
fn bicgstab_true_residual_norm(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x : Array[Double],
) -> Result[Double, @core.SparseError] {
  let ax = match @core.spmv(a, x) {
    Ok(value) => value
    Err(_) => return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut squared = 0.0
  for i = 0; i < b.length(); i = i + 1 {
    let difference = b[i] - ax[i]
    if !bicgstab_is_finite(difference) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    squared = squared + difference * difference
  }
  if !bicgstab_is_finite(squared) || squared < 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let norm = squared.sqrt()
  if !bicgstab_is_finite(norm) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(norm)
}

///|
priv struct BicgstabOutcome {
  solution : Array[Double]
  iterations : Int32
  residual_history : Array[Double]
  error : @core.SparseError?
}

///|
fn bicgstab_solve_core(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
  callback : (SolverIteration) -> Unit,
) -> BicgstabOutcome {
  let n = match validate_pcg_input(a, b, tol, max_iter) {
    Ok(value) => value
    Err(error) =>
      return BicgstabOutcome::{
        solution: [],
        iterations: 0,
        residual_history: [],
        error: Some(error),
      }
  }
  let x = Array::make(n, 0.0)
  if is_structurally_singular(a) {
    return BicgstabOutcome::{
      solution: x,
      iterations: 0,
      residual_history: [],
      error: Some(@core.SparseError::StructuralSingular),
    }
  }

  let r = Array::make(n, 0.0)
  let r_hat = Array::make(n, 0.0)
  let p = Array::make(n, 0.0)
  let v = Array::make(n, 0.0)
  for i = 0; i < n; i = i + 1 {
    r[i] = b[i]
    r_hat[i] = b[i]
  }
  let history : Array[Double] = []
  let b_norm_sq = bicgstab_dot(b, b)
  if !bicgstab_is_finite(b_norm_sq) || b_norm_sq < 0.0 {
    return BicgstabOutcome::{
      solution: x,
      iterations: 0,
      residual_history: history,
      error: Some(@core.SparseError::NumericalBreakdown),
    }
  }
  let b_norm = b_norm_sq.sqrt()
  if !bicgstab_is_finite(b_norm) {
    return BicgstabOutcome::{
      solution: x,
      iterations: 0,
      residual_history: history,
      error: Some(@core.SparseError::NumericalBreakdown),
    }
  }
  let threshold_norm = tol * (if b_norm > 1.0 { b_norm } else { 1.0 })
  if !bicgstab_is_finite(threshold_norm) {
    return BicgstabOutcome::{
      solution: x,
      iterations: 0,
      residual_history: history,
      error: Some(@core.SparseError::NumericalBreakdown),
    }
  }
  history.push(b_norm)
  bicgstab_emit(callback, 0, b_norm, b_norm)
  if b_norm <= threshold_norm {
    return BicgstabOutcome::{
      solution: x,
      iterations: 0,
      residual_history: history,
      error: None,
    }
  }

  let mut rho_prev = 1.0
  let mut alpha_prev = 1.0
  let mut omega_prev = 1.0
  let mut iteration = 0
  while iteration < max_iter {
    let rho = bicgstab_dot(r_hat, r)
    if !bicgstab_is_finite(rho) || rho.abs() <= BICGSTAB_BREAKDOWN_FLOOR {
      return BicgstabOutcome::{
        solution: x,
        iterations: iteration,
        residual_history: history,
        error: Some(@core.SparseError::NumericalBreakdown),
      }
    }
    if iteration == 0 {
      for i = 0; i < n; i = i + 1 {
        p[i] = r[i]
      }
    } else {
      if !bicgstab_is_finite(omega_prev) ||
        omega_prev.abs() <= BICGSTAB_BREAKDOWN_FLOOR {
        return BicgstabOutcome::{
          solution: x,
          iterations: iteration,
          residual_history: history,
          error: Some(@core.SparseError::NumericalBreakdown),
        }
      }
      let beta = rho / rho_prev * (alpha_prev / omega_prev)
      if !bicgstab_is_finite(beta) {
        return BicgstabOutcome::{
          solution: x,
          iterations: iteration,
          residual_history: history,
          error: Some(@core.SparseError::NumericalBreakdown),
        }
      }
      for i = 0; i < n; i = i + 1 {
        p[i] = r[i] + beta * (p[i] - omega_prev * v[i])
        if !bicgstab_is_finite(p[i]) {
          return BicgstabOutcome::{
            solution: x,
            iterations: iteration,
            residual_history: history,
            error: Some(@core.SparseError::NumericalBreakdown),
          }
        }
      }
    }

    let ap = match @core.spmv(a, p) {
      Ok(value) => value
      Err(_) =>
        return BicgstabOutcome::{
          solution: x,
          iterations: iteration,
          residual_history: history,
          error: Some(@core.SparseError::NumericalBreakdown),
        }
    }
    for i = 0; i < n; i = i + 1 {
      v[i] = ap[i]
      if !bicgstab_is_finite(v[i]) {
        return BicgstabOutcome::{
          solution: x,
          iterations: iteration,
          residual_history: history,
          error: Some(@core.SparseError::NumericalBreakdown),
        }
      }
    }
    let denominator = bicgstab_dot(r_hat, v)
    if !bicgstab_is_finite(denominator) ||
      denominator.abs() <= BICGSTAB_BREAKDOWN_FLOOR {
      return BicgstabOutcome::{
        solution: x,
        iterations: iteration,
        residual_history: history,
        error: Some(@core.SparseError::NumericalBreakdown),
      }
    }
    let alpha = rho / denominator
    if !bicgstab_is_finite(alpha) {
      return BicgstabOutcome::{
        solution: x,
        iterations: iteration,
        residual_history: history,
        error: Some(@core.SparseError::NumericalBreakdown),
      }
    }
    let s = Array::make(n, 0.0)
    for i = 0; i < n; i = i + 1 {
      s[i] = r[i] - alpha * v[i]
      if !bicgstab_is_finite(s[i]) {
        return BicgstabOutcome::{
          solution: x,
          iterations: iteration,
          residual_history: history,
          error: Some(@core.SparseError::NumericalBreakdown),
        }
      }
    }
    let s_norm_sq = bicgstab_dot(s, s)
    if !bicgstab_is_finite(s_norm_sq) || s_norm_sq < 0.0 {
      return BicgstabOutcome::{
        solution: x,
        iterations: iteration,
        residual_history: history,
        error: Some(@core.SparseError::NumericalBreakdown),
      }
    }
    let s_norm = s_norm_sq.sqrt()
    if !bicgstab_is_finite(s_norm) {
      return BicgstabOutcome::{
        solution: x,
        iterations: iteration,
        residual_history: history,
        error: Some(@core.SparseError::NumericalBreakdown),
      }
    }
    if s_norm <= threshold_norm {
      for i = 0; i < n; i = i + 1 {
        x[i] = x[i] + alpha * p[i]
        if !bicgstab_is_finite(x[i]) {
          return BicgstabOutcome::{
            solution: x,
            iterations: iteration,
            residual_history: history,
            error: Some(@core.SparseError::NumericalBreakdown),
          }
        }
      }
      let actual_norm = match bicgstab_true_residual_norm(a, b, x) {
        Ok(value) => value
        Err(error) =>
          return BicgstabOutcome::{
            solution: x,
            iterations: iteration,
            residual_history: history,
            error: Some(error),
          }
      }
      let completed = iteration + 1
      history.push(actual_norm)
      bicgstab_emit(callback, completed, actual_norm, b_norm)
      if actual_norm <= threshold_norm {
        return BicgstabOutcome::{
          solution: x,
          iterations: completed,
          residual_history: history,
          error: None,
        }
      }
      return BicgstabOutcome::{
        solution: x,
        iterations: completed,
        residual_history: history,
        error: Some(@core.SparseError::NumericalBreakdown),
      }
    }

    let t = match @core.spmv(a, s) {
      Ok(value) => value
      Err(_) =>
        return BicgstabOutcome::{
          solution: x,
          iterations: iteration,
          residual_history: history,
          error: Some(@core.SparseError::NumericalBreakdown),
        }
    }
    for i = 0; i < n; i = i + 1 {
      if !bicgstab_is_finite(t[i]) {
        return BicgstabOutcome::{
          solution: x,
          iterations: iteration,
          residual_history: history,
          error: Some(@core.SparseError::NumericalBreakdown),
        }
      }
    }
    let tt = bicgstab_dot(t, t)
    if !bicgstab_is_finite(tt) || tt <= BICGSTAB_BREAKDOWN_FLOOR {
      return BicgstabOutcome::{
        solution: x,
        iterations: iteration,
        residual_history: history,
        error: Some(@core.SparseError::NumericalBreakdown),
      }
    }
    let ts = bicgstab_dot(t, s)
    if !bicgstab_is_finite(ts) {
      return BicgstabOutcome::{
        solution: x,
        iterations: iteration,
        residual_history: history,
        error: Some(@core.SparseError::NumericalBreakdown),
      }
    }
    let omega = ts / tt
    if !bicgstab_is_finite(omega) || omega.abs() <= BICGSTAB_BREAKDOWN_FLOOR {
      return BicgstabOutcome::{
        solution: x,
        iterations: iteration,
        residual_history: history,
        error: Some(@core.SparseError::NumericalBreakdown),
      }
    }
    for i = 0; i < n; i = i + 1 {
      x[i] = x[i] + alpha * p[i] + omega * s[i]
      r[i] = s[i] - omega * t[i]
      if !bicgstab_is_finite(x[i]) || !bicgstab_is_finite(r[i]) {
        return BicgstabOutcome::{
          solution: x,
          iterations: iteration,
          residual_history: history,
          error: Some(@core.SparseError::NumericalBreakdown),
        }
      }
    }
    let actual_norm = match bicgstab_true_residual_norm(a, b, x) {
      Ok(value) => value
      Err(error) =>
        return BicgstabOutcome::{
          solution: x,
          iterations: iteration,
          residual_history: history,
          error: Some(error),
        }
    }
    iteration = iteration + 1
    history.push(actual_norm)
    bicgstab_emit(callback, iteration, actual_norm, b_norm)
    if actual_norm <= threshold_norm {
      return BicgstabOutcome::{
        solution: x,
        iterations: iteration,
        residual_history: history,
        error: None,
      }
    }
    rho_prev = rho
    alpha_prev = alpha
    omega_prev = omega
  }
  BicgstabOutcome::{
    solution: x,
    iterations: max_iter,
    residual_history: history,
    error: Some(@core.SparseError::NotConverged),
  }
}

///|
/// Solves a general non-symmetric sparse linear system `A x = b` with the
/// BiCGSTAB method.
///
/// Inputs are validated with the same convention as the typed PCG entries:
/// invalid tolerances/iteration budgets and malformed numerical values return
/// `NumericalBreakdown`; right-hand-side or explicit-column mismatches return
/// `DimensionMismatch`; structurally singular patterns return
/// `StructuralSingular`. Breakdown (zero/non-finite shadow residual, alpha,
/// omega or curvature) returns `NumericalBreakdown`; exhausting `max_iter`
/// returns `NotConverged`. The returned solution is verified against the true
/// residual and never silently succeeds with `NaN`/`Inf`.
pub fn bicgstab_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  match bicgstab_solve_core(a, b, tol, max_iter, bicgstab_noop_iteration) {
    outcome =>
      match outcome.error {
        None => Ok(outcome.solution)
        Some(error) => Err(error)
      }
  }
}

///|
/// BiCGSTAB counterpart returning both the solution and iteration count.
pub fn bicgstab_solve_with_iterations(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[(Array[Double], Int32), @core.SparseError] {
  match bicgstab_solve_core(a, b, tol, max_iter, bicgstab_noop_iteration) {
    outcome =>
      match outcome.error {
        None => Ok((outcome.solution, outcome.iterations))
        Some(error) => Err(error)
      }
  }
}

///|
/// BiCGSTAB solver that delivers `SolverIteration` residual records through
/// `callback`. Iteration `0` reports `||b||_2`; each completed iteration reports
/// the norm of the actual residual `||b - A x_k||_2` and its ratio to `||b||_2`.
/// Residual trajectories are not required to be monotone for BiCGSTAB.
pub fn bicgstab_solve_with_callback(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
  callback : (SolverIteration) -> Unit,
) -> Result[Array[Double], @core.SparseError] {
  match bicgstab_solve_core(a, b, tol, max_iter, callback) {
    outcome =>
      match outcome.error {
        None => Ok(outcome.solution)
        Some(error) => Err(error)
      }
  }
}

///|
/// Runs BiCGSTAB and returns a detailed diagnostic report.
///
/// The unpreconditioned solver reports `preconditioner_name = "None"` and
/// mirrors the residual trajectory into both history fields (identity
/// preconditioning). Failures return a report with `converged = false`,
/// structured error, failure reason, partial solution/iterations where
/// available, and elapsed time.
pub fn bicgstab_solve_with_report(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> IterativeSolverReport {
  let started = @env.now()
  let outcome = bicgstab_solve_core(
    a, b, tol, max_iter, bicgstab_noop_iteration,
  )
  let preconditioned_history = outcome.residual_history.copy()
  solver_report_make(
    outcome.solution,
    "BiCGSTAB",
    outcome.error,
    outcome.iterations,
    a.values.length(),
    "None",
    outcome.residual_history,
    preconditioned_history,
    started,
  )
}
