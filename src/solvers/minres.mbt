///|
const MINRES_BREAKDOWN_EPS : Double = 1.0e-300

///|
priv struct MinresOutcome {
  solution : Array[Double]
  iterations : Int32
  residual_history : Array[Double]
  error : @core.SparseError?
}

///|
fn minres_fail(
  solution : Array[Double],
  iterations : Int32,
  history : Array[Double],
  error : @core.SparseError,
) -> MinresOutcome {
  MinresOutcome::{
    solution,
    iterations,
    residual_history: history,
    error: Some(error),
  }
}

///|
fn minres_core(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x0 : Array[Double],
  tol : Double,
  max_iter : Int32,
  callback : (SolverIteration) -> Unit,
) -> MinresOutcome {
  let n = match pkg1_validate_square(a, b, tol, max_iter) {
    Ok(value) => value
    Err(error) => return minres_fail([], 0, [], error)
  }
  match pkg1_validate_x0(x0, n) {
    Ok(_) => ()
    Err(error) => return minres_fail([], 0, [], error)
  }
  let x = x0.copy()
  let history : Array[Double] = []
  if n == 0 {
    return MinresOutcome::{
      solution: x,
      iterations: 0,
      residual_history: history,
      error: None,
    }
  }
  if !@algebra.is_symmetric(a) {
    return minres_fail(x, 0, history, @core.SparseError::NumericalBreakdown)
  }
  if is_structurally_singular(a) {
    return minres_fail(x, 0, history, @core.SparseError::StructuralSingular)
  }
  let b_norm = pkg1_norm(b)
  if !pkg1_is_finite(b_norm) {
    return minres_fail(x, 0, history, @core.SparseError::NumericalBreakdown)
  }
  if b_norm == 0.0 {
    let zeros = Array::make(n, 0.0)
    history.push(0.0)
    pkg1_emit(callback, 0, 0.0, 0.0)
    return MinresOutcome::{
      solution: zeros,
      iterations: 0,
      residual_history: history,
      error: None,
    }
  }
  let scale_norm = if b_norm > 0.0 { b_norm } else { 1.0 }
  let threshold = tol * scale_norm
  if !pkg1_is_finite(threshold) {
    return minres_fail(x, 0, history, @core.SparseError::NumericalBreakdown)
  }
  let mut r1 = Array::make(n, 0.0)
  let ax0 = pkg1_spmv(a, x, n)
  for i = 0; i < n; i = i + 1 {
    r1[i] = b[i] - ax0[i]
    if !pkg1_is_finite(r1[i]) {
      return minres_fail(x, 0, history, @core.SparseError::NumericalBreakdown)
    }
  }
  let beta1 = pkg1_norm(r1)
  if !pkg1_is_finite(beta1) {
    return minres_fail(x, 0, history, @core.SparseError::NumericalBreakdown)
  }
  history.push(beta1)
  pkg1_emit(callback, 0, beta1, b_norm)
  if beta1 <= threshold {
    return MinresOutcome::{
      solution: x,
      iterations: 0,
      residual_history: history,
      error: None,
    }
  }
  let mut r2 = r1.copy()
  let mut oldb = 0.0
  let mut beta = beta1
  let mut dbar = 0.0
  let mut epsln = 0.0
  let mut phibar = beta1
  let mut rhs1 = beta1
  let mut rhs2 = 0.0
  let mut tnorm2 = 0.0
  let mut cs = -1.0
  let mut sn = 0.0
  let mut w_prev = Array::make(n, 0.0)
  let mut w_prev2 = Array::make(n, 0.0)
  let mut iteration = 0

  while iteration < max_iter {
    if beta <= MINRES_BREAKDOWN_EPS {
      return minres_fail(
        x,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    iteration = iteration + 1
    let s = 1.0 / beta
    let v = Array::make(n, 0.0)
    for i = 0; i < n; i = i + 1 {
      v[i] = s * r2[i]
      if !pkg1_is_finite(v[i]) {
        return minres_fail(
          x,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
    }
    let av = pkg1_spmv(a, v, n)
    let y = Array::make(n, 0.0)
    if iteration >= 2 {
      if oldb.abs() <= MINRES_BREAKDOWN_EPS {
        return minres_fail(
          x,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
      let factor = beta / oldb
      for i = 0; i < n; i = i + 1 {
        y[i] = av[i] - factor * r1[i]
      }
    } else {
      for i = 0; i < n; i = i + 1 {
        y[i] = av[i]
      }
    }
    let alfa = pkg1_dot(v, y)
    if !pkg1_is_finite(alfa) {
      return minres_fail(
        x,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    for i = 0; i < n; i = i + 1 {
      y[i] = y[i] - alfa / beta * r2[i]
      if !pkg1_is_finite(y[i]) {
        return minres_fail(
          x,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
    }
    r1 = r2
    r2 = y
    oldb = beta
    let beta_sq = pkg1_dot(r2, r2)
    if !pkg1_is_finite(beta_sq) || beta_sq < 0.0 {
      return minres_fail(
        x,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    beta = beta_sq.sqrt()
    if !pkg1_is_finite(beta) {
      return minres_fail(
        x,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    tnorm2 = tnorm2 + alfa * alfa + oldb * oldb + beta * beta
    if !pkg1_is_finite(tnorm2) {
      return minres_fail(
        x,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    let oldeps = epsln
    let delta = cs * dbar + sn * alfa
    let gbar = sn * dbar - cs * alfa
    epsln = sn * beta
    dbar = -cs * beta
    let gamma_raw = (gbar * gbar + beta * beta).sqrt()
    if !pkg1_is_finite(gamma_raw) {
      return minres_fail(
        x,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    let gamma = if gamma_raw > MINRES_BREAKDOWN_EPS {
      gamma_raw
    } else {
      MINRES_BREAKDOWN_EPS
    }
    cs = gbar / gamma
    sn = beta / gamma
    let phi = cs * phibar
    phibar = sn * phibar
    let new_w = Array::make(n, 0.0)
    let inv_gamma = 1.0 / gamma
    for i = 0; i < n; i = i + 1 {
      new_w[i] = (v[i] - oldeps * w_prev2[i] - delta * w_prev[i]) * inv_gamma
      if !pkg1_is_finite(new_w[i]) {
        return minres_fail(
          x,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
    }
    for i = 0; i < n; i = i + 1 {
      x[i] = x[i] + phi * new_w[i]
      if !pkg1_is_finite(x[i]) {
        return minres_fail(
          x,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
    }
    w_prev2 = w_prev
    w_prev = new_w
    let z = rhs1 / gamma
    rhs1 = rhs2 - delta * z
    rhs2 = -epsln * z
    if !pkg1_is_finite(rhs1) || !pkg1_is_finite(rhs2) {
      return minres_fail(
        x,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    let true_residual = match pkg1_residual_norm(a, b, x, n) {
      Ok(value) => value
      Err(error) => return minres_fail(x, iteration, history, error)
    }
    history.push(true_residual)
    pkg1_emit(callback, iteration, true_residual, b_norm)
    if true_residual <= threshold {
      return MinresOutcome::{
        solution: x,
        iterations: iteration,
        residual_history: history,
        error: None,
      }
    }
  }
  MinresOutcome::{
    solution: x,
    iterations: max_iter,
    residual_history: history,
    error: Some(@core.SparseError::NotConverged),
  }
}

///|
fn minres_outcome_result(
  outcome : MinresOutcome,
) -> Result[Array[Double], @core.SparseError] {
  match outcome.error {
    None => Ok(outcome.solution)
    Some(error) => Err(error)
  }
}

///|
/// Solves a symmetric (possibly indefinite) system with MINRES.
pub fn minres_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  minres_solve_with_x0(
    a,
    b,
    Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0),
    tol,
    max_iter,
  )
}

///|
/// Solves a symmetric (possibly indefinite) system with MINRES from `x0`.
pub fn minres_solve_with_x0(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x0 : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  let outcome = minres_core(a, b, x0, tol, max_iter, pkg1_noop_iteration)
  minres_outcome_result(outcome)
}

///|
/// MINRES with callback and an explicit initial guess.
pub fn minres_solve_with_x0_and_callback(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x0 : Array[Double],
  tol : Double,
  max_iter : Int32,
  callback : (SolverIteration) -> Unit,
) -> Result[Array[Double], @core.SparseError] {
  let outcome = minres_core(a, b, x0, tol, max_iter, callback)
  minres_outcome_result(outcome)
}

///|
/// MINRES with callback starting from zero.
pub fn minres_solve_with_callback(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
  callback : (SolverIteration) -> Unit,
) -> Result[Array[Double], @core.SparseError] {
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  minres_solve_with_x0_and_callback(a, b, x0, tol, max_iter, callback)
}

///|
/// MINRES returning solution and iteration count.
pub fn minres_solve_with_iterations(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[(Array[Double], Int32), @core.SparseError] {
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  let outcome = minres_core(a, b, x0, tol, max_iter, pkg1_noop_iteration)
  match outcome.error {
    None => Ok((outcome.solution, outcome.iterations))
    Some(error) => Err(error)
  }
}

///|
/// MINRES diagnostic report. `method_used` is `"MINRES"` and the
/// unpreconditioned run reports `preconditioner_name = "None"`.
pub fn minres_solve_with_report(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> IterativeSolverReport {
  let started = @env.now()
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  let outcome = minres_core(a, b, x0, tol, max_iter, pkg1_noop_iteration)
  solver_report_make(
    outcome.solution,
    "MINRES",
    outcome.error,
    outcome.iterations,
    a.values.length(),
    "None",
    outcome.residual_history,
    outcome.residual_history.copy(),
    started,
  )
}
