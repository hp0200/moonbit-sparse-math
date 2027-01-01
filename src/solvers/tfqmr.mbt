///|
const TFQMR_BREAKDOWN_EPS : Double = 1.0e-300

///|
priv struct TfqmrOutcome {
  solution : Array[Double]
  iterations : Int32
  residual_history : Array[Double]
  error : @core.SparseError?
}

///|
fn tfqmr_fail(
  solution : Array[Double],
  iterations : Int32,
  history : Array[Double],
  error : @core.SparseError,
) -> TfqmrOutcome {
  TfqmrOutcome::{
    solution,
    iterations,
    residual_history: history,
    error: Some(error),
  }
}

///|
/// Transpose-free QMR for general non-symmetric systems. This is the
/// unpreconditioned Freund recurrence using the quasi-minimal residual
/// sequence; it does not call GMRES or any other solver as a fallback.
fn tfqmr_core(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x0 : Array[Double],
  tol : Double,
  max_iter : Int32,
  callback : (SolverIteration) -> Unit,
) -> TfqmrOutcome {
  let n = match pkg1_validate_square(a, b, tol, max_iter) {
    Ok(value) => value
    Err(error) => return tfqmr_fail([], 0, [], error)
  }
  match pkg1_validate_x0(x0, n) {
    Ok(_) => ()
    Err(error) => return tfqmr_fail([], 0, [], error)
  }
  let x = x0.copy()
  let history : Array[Double] = []
  if n == 0 {
    return TfqmrOutcome::{
      solution: x,
      iterations: 0,
      residual_history: history,
      error: None,
    }
  }
  if is_structurally_singular(a) {
    return tfqmr_fail(x, 0, history, @core.SparseError::StructuralSingular)
  }
  let b_norm = pkg1_norm(b)
  if !pkg1_is_finite(b_norm) {
    return tfqmr_fail(x, 0, history, @core.SparseError::NumericalBreakdown)
  }
  if b_norm == 0.0 {
    let zeros = Array::make(n, 0.0)
    history.push(0.0)
    pkg1_emit(callback, 0, 0.0, 0.0)
    return TfqmrOutcome::{
      solution: zeros,
      iterations: 0,
      residual_history: history,
      error: None,
    }
  }
  let scale_norm = if b_norm > 0.0 { b_norm } else { 1.0 }
  let threshold = tol * scale_norm
  if !pkg1_is_finite(threshold) {
    return tfqmr_fail(x, 0, history, @core.SparseError::NumericalBreakdown)
  }
  let ax0 = pkg1_spmv(a, x, n)
  let r = Array::make(n, 0.0)
  for i = 0; i < n; i = i + 1 {
    r[i] = b[i] - ax0[i]
    if !pkg1_is_finite(r[i]) {
      return tfqmr_fail(x, 0, history, @core.SparseError::NumericalBreakdown)
    }
  }
  let r0norm = pkg1_norm(r)
  if !pkg1_is_finite(r0norm) {
    return tfqmr_fail(x, 0, history, @core.SparseError::NumericalBreakdown)
  }
  history.push(r0norm)
  pkg1_emit(callback, 0, r0norm, b_norm)
  if r0norm <= threshold {
    return TfqmrOutcome::{
      solution: x,
      iterations: 0,
      residual_history: history,
      error: None,
    }
  }
  let mut u = r.copy()
  let mut w = r.copy()
  let rstar = r.copy()
  let au = pkg1_spmv(a, u, n)
  let mut v = au.copy()
  let mut uhat = v.copy()
  let mut d = Array::make(n, 0.0)
  let mut theta = 0.0
  let mut eta = 0.0
  let mut rho = pkg1_dot(rstar, r)
  let mut rho_last = rho
  let mut tau = r0norm
  let mut alpha = 0.0
  let mut iteration = 0
  while iteration < max_iter {
    let even = iteration % 2 == 0
    let u_next = u.copy()
    if even {
      let vtrstar = pkg1_dot(rstar, v)
      if !pkg1_is_finite(vtrstar) || vtrstar.abs() <= TFQMR_BREAKDOWN_EPS {
        return tfqmr_fail(
          x,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
      alpha = rho / vtrstar
      if !pkg1_is_finite(alpha) || alpha.abs() <= TFQMR_BREAKDOWN_EPS {
        return tfqmr_fail(
          x,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
      for i = 0; i < n; i = i + 1 {
        u_next[i] = u[i] - alpha * v[i]
        if !pkg1_is_finite(u_next[i]) {
          return tfqmr_fail(
            x,
            iteration,
            history,
            @core.SparseError::NumericalBreakdown,
          )
        }
      }
    }
    let w_new = Array::make(n, 0.0)
    for i = 0; i < n; i = i + 1 {
      w_new[i] = w[i] - alpha * uhat[i]
      if !pkg1_is_finite(w_new[i]) {
        return tfqmr_fail(
          x,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
    }
    w = w_new
    let d_factor = theta * theta / alpha * eta
    let d_new = Array::make(n, 0.0)
    for i = 0; i < n; i = i + 1 {
      d_new[i] = u[i] + d_factor * d[i]
      if !pkg1_is_finite(d_new[i]) {
        return tfqmr_fail(
          x,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
    }
    d = d_new
    if tau <= TFQMR_BREAKDOWN_EPS || !pkg1_is_finite(tau) {
      return tfqmr_fail(
        x,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    theta = pkg1_norm(w) / tau
    if !pkg1_is_finite(theta) {
      return tfqmr_fail(
        x,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    let c = (1.0 / (1.0 + theta * theta)).sqrt()
    if !pkg1_is_finite(c) {
      return tfqmr_fail(
        x,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    tau = tau * theta * c
    eta = c * c * alpha
    if !pkg1_is_finite(tau) || !pkg1_is_finite(eta) {
      return tfqmr_fail(
        x,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    for i = 0; i < n; i = i + 1 {
      x[i] = x[i] + eta * d[i]
      if !pkg1_is_finite(x[i]) {
        return tfqmr_fail(
          x,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
    }
    iteration = iteration + 1
    let true_residual = match pkg1_residual_norm(a, b, x, n) {
      Ok(value) => value
      Err(error) => return tfqmr_fail(x, iteration, history, error)
    }
    history.push(true_residual)
    pkg1_emit(callback, iteration, true_residual, b_norm)
    if true_residual <= threshold {
      return TfqmrOutcome::{
        solution: x,
        iterations: iteration,
        residual_history: history,
        error: None,
      }
    }
    if !even {
      if rho_last.abs() <= TFQMR_BREAKDOWN_EPS || !pkg1_is_finite(rho_last) {
        return tfqmr_fail(
          x,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
      rho = pkg1_dot(rstar, w)
      if !pkg1_is_finite(rho) {
        return tfqmr_fail(
          x,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
      let beta = rho / rho_last
      if !pkg1_is_finite(beta) {
        return tfqmr_fail(
          x,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
      let beta_sq = beta * beta
      let u_updated = Array::make(n, 0.0)
      let v_updated = Array::make(n, 0.0)
      for i = 0; i < n; i = i + 1 {
        u_updated[i] = w[i] + beta * u[i]
        v_updated[i] = beta * uhat[i] + beta_sq * v[i]
        if !pkg1_is_finite(u_updated[i]) || !pkg1_is_finite(v_updated[i]) {
          return tfqmr_fail(
            x,
            iteration,
            history,
            @core.SparseError::NumericalBreakdown,
          )
        }
      }
      let au_new = pkg1_spmv(a, u_updated, n)
      for i = 0; i < n; i = i + 1 {
        v_updated[i] = v_updated[i] + au_new[i]
        if !pkg1_is_finite(v_updated[i]) {
          return tfqmr_fail(
            x,
            iteration,
            history,
            @core.SparseError::NumericalBreakdown,
          )
        }
      }
      u = u_updated
      v = v_updated
      uhat = au_new
    } else {
      let au_next = pkg1_spmv(a, u_next, n)
      for value in au_next {
        if !pkg1_is_finite(value) {
          return tfqmr_fail(
            x,
            iteration,
            history,
            @core.SparseError::NumericalBreakdown,
          )
        }
      }
      uhat = au_next
      u = u_next
      rho_last = rho
    }
  }
  TfqmrOutcome::{
    solution: x,
    iterations: max_iter,
    residual_history: history,
    error: Some(@core.SparseError::NotConverged),
  }
}

///|
fn tfqmr_outcome_result(
  outcome : TfqmrOutcome,
) -> Result[Array[Double], @core.SparseError] {
  match outcome.error {
    None => Ok(outcome.solution)
    Some(error) => Err(error)
  }
}

///|
/// Solves a general non-symmetric sparse system with TFQMR.
pub fn tfqmr_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  tfqmr_outcome_result(tfqmr_core(a, b, x0, tol, max_iter, pkg1_noop_iteration))
}

///|
/// TFQMR with an explicit initial guess.
pub fn tfqmr_solve_with_x0(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x0 : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  tfqmr_outcome_result(tfqmr_core(a, b, x0, tol, max_iter, pkg1_noop_iteration))
}

///|
/// TFQMR with callback.
pub fn tfqmr_solve_with_callback(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
  callback : (SolverIteration) -> Unit,
) -> Result[Array[Double], @core.SparseError] {
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  tfqmr_outcome_result(tfqmr_core(a, b, x0, tol, max_iter, callback))
}

///|
/// TFQMR returning solution and iteration count.
pub fn tfqmr_solve_with_iterations(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[(Array[Double], Int32), @core.SparseError] {
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  let outcome = tfqmr_core(a, b, x0, tol, max_iter, pkg1_noop_iteration)
  match outcome.error {
    None => Ok((outcome.solution, outcome.iterations))
    Some(error) => Err(error)
  }
}

///|
/// TFQMR diagnostic report (`method_used = "TFQMR"`, `preconditioner_name =
/// "None"`).
pub fn tfqmr_solve_with_report(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> IterativeSolverReport {
  let started = @env.now()
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  let outcome = tfqmr_core(a, b, x0, tol, max_iter, pkg1_noop_iteration)
  solver_report_make(
    outcome.solution,
    "TFQMR",
    outcome.error,
    outcome.iterations,
    a.values.length(),
    "None",
    outcome.residual_history,
    outcome.residual_history.copy(),
    started,
  )
}
