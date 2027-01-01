///|
const LSQR_BREAKDOWN_EPS : Double = 1.0e-300

///|
priv struct LsqrOutcome {
  solution : Array[Double]
  iterations : Int32
  residual_history : Array[Double]
  error : @core.SparseError?
}

///|
fn lsqr_fail(
  solution : Array[Double],
  iterations : Int32,
  history : Array[Double],
  error : @core.SparseError,
) -> LsqrOutcome {
  LsqrOutcome::{
    solution,
    iterations,
    residual_history: history,
    error: Some(error),
  }
}

///|
fn lsqr_core(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x0 : Array[Double],
  tol : Double,
  max_iter : Int32,
  callback : (SolverIteration) -> Unit,
) -> LsqrOutcome {
  let (rows, cols) = match pkg1_validate_rect(a, b, tol, max_iter) {
    Ok(value) => value
    Err(error) => return lsqr_fail([], 0, [], error)
  }
  match pkg1_validate_x0(x0, cols) {
    Ok(_) => ()
    Err(error) => return lsqr_fail([], 0, [], error)
  }
  let x_base = x0.copy()
  let history : Array[Double] = []
  let b_scale_norm = pkg1_norm(b)
  if !pkg1_is_finite(b_scale_norm) {
    return lsqr_fail(x_base, 0, history, @core.SparseError::NumericalBreakdown)
  }
  let scale_norm = if b_scale_norm > 0.0 { b_scale_norm } else { 1.0 }
  let threshold = tol * scale_norm
  if !pkg1_is_finite(threshold) {
    return lsqr_fail(x_base, 0, history, @core.SparseError::NumericalBreakdown)
  }
  // Shift the right-hand side when a nonzero initial guess is supplied:
  // min ||A(x0 + dx) - b|| == min ||A dx - (b - A x0)||.
  let b_eff = Array::make(rows, 0.0)
  if rows > 0 {
    let ax0 = pkg1_spmv(a, x_base, rows)
    for i = 0; i < rows; i = i + 1 {
      b_eff[i] = b[i] - ax0[i]
      if !pkg1_is_finite(b_eff[i]) {
        return lsqr_fail(
          x_base,
          0,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
    }
  }
  let beta1 = pkg1_norm(b_eff)
  if !pkg1_is_finite(beta1) {
    return lsqr_fail(x_base, 0, history, @core.SparseError::NumericalBreakdown)
  }
  history.push(beta1)
  pkg1_emit(callback, 0, beta1, b_scale_norm)
  if cols == 0 {
    return LsqrOutcome::{
      solution: x_base,
      iterations: 0,
      residual_history: history,
      error: None,
    }
  }
  let x_delta = Array::make(cols, 0.0)
  if beta1 <= threshold || rows == 0 {
    // For rows == 0, A x = b is empty; the returned vector has length cols.
    let solution = Array::make(cols, 0.0)
    for j = 0; j < cols; j = j + 1 {
      solution[j] = x_base[j] + x_delta[j]
    }
    if beta1 <= threshold || rows == 0 {
      return LsqrOutcome::{
        solution,
        iterations: 0,
        residual_history: history,
        error: None,
      }
    }
  }
  let mut a_norm_sq = 0.0
  for value in a.values {
    a_norm_sq = a_norm_sq + value * value
  }
  let a_norm = a_norm_sq.sqrt()
  if !pkg1_is_finite(a_norm) || !pkg1_is_finite(a_norm_sq) {
    return lsqr_fail(x_base, 0, history, @core.SparseError::NumericalBreakdown)
  }
  if a_norm <= LSQR_BREAKDOWN_EPS {
    let solution = x_base.copy()
    return LsqrOutcome::{
      solution,
      iterations: 0,
      residual_history: history,
      error: None,
    }
  }
  let u = Array::make(rows, 0.0)
  for i = 0; i < rows; i = i + 1 {
    u[i] = b_eff[i] / beta1
  }
  let atu0 = pkg1_transpose_mul(a, u, rows)
  let alpha1 = pkg1_norm(atu0)
  if !pkg1_is_finite(alpha1) {
    return lsqr_fail(x_base, 0, history, @core.SparseError::NumericalBreakdown)
  }
  if alpha1 <= LSQR_BREAKDOWN_EPS {
    return LsqrOutcome::{
      solution: x_base.copy(),
      iterations: 0,
      residual_history: history,
      error: None,
    }
  }
  let v = Array::make(cols, 0.0)
  for j = 0; j < cols; j = j + 1 {
    v[j] = atu0[j] / alpha1
  }
  let w = v.copy()
  let mut alpha = alpha1
  let mut rhobar = alpha1
  let mut phibar = beta1
  let normal_threshold = tol * (a_norm * beta1 + 1.0e-300)
  if !pkg1_is_finite(normal_threshold) {
    return lsqr_fail(x_base, 0, history, @core.SparseError::NumericalBreakdown)
  }
  let mut iteration = 0
  while iteration < max_iter {
    iteration = iteration + 1
    let av = pkg1_spmv(a, v, rows)
    for i = 0; i < rows; i = i + 1 {
      u[i] = av[i] - alpha * u[i]
      if !pkg1_is_finite(u[i]) {
        return lsqr_fail(
          x_base,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
    }
    let beta = pkg1_norm(u)
    if !pkg1_is_finite(beta) {
      return lsqr_fail(
        x_base,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    if beta > LSQR_BREAKDOWN_EPS {
      for i = 0; i < rows; i = i + 1 {
        u[i] = u[i] / beta
      }
    } else {
      for i = 0; i < rows; i = i + 1 {
        u[i] = 0.0
      }
    }
    let atu = pkg1_transpose_mul(a, u, rows)
    for j = 0; j < cols; j = j + 1 {
      v[j] = atu[j] - beta * v[j]
      if !pkg1_is_finite(v[j]) {
        return lsqr_fail(
          x_base,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
    }
    let alpha_new = pkg1_norm(v)
    if !pkg1_is_finite(alpha_new) {
      return lsqr_fail(
        x_base,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    if alpha_new > LSQR_BREAKDOWN_EPS {
      for j = 0; j < cols; j = j + 1 {
        v[j] = v[j] / alpha_new
      }
    } else {
      for j = 0; j < cols; j = j + 1 {
        v[j] = 0.0
      }
    }
    let rho_sq = rhobar * rhobar + beta * beta
    let rho = rho_sq.sqrt()
    if !pkg1_is_finite(rho) || rho <= LSQR_BREAKDOWN_EPS {
      return lsqr_fail(
        x_base,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    let c = rhobar / rho
    let s = beta / rho
    let theta = s * alpha_new
    rhobar = -c * alpha_new
    let phi = c * phibar
    phibar = s * phibar
    let x_scale = phi / rho
    for j = 0; j < cols; j = j + 1 {
      x_delta[j] = x_delta[j] + x_scale * w[j]
      if !pkg1_is_finite(x_delta[j]) {
        return lsqr_fail(
          x_base,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
    }
    let w_scale = theta / rho
    for j = 0; j < cols; j = j + 1 {
      w[j] = v[j] - w_scale * w[j]
      if !pkg1_is_finite(w[j]) {
        return lsqr_fail(
          x_base,
          iteration,
          history,
          @core.SparseError::NumericalBreakdown,
        )
      }
    }
    alpha = alpha_new
    let (res_norm, residual) = match
      pkg1_rect_residual_norm(a, b_eff, x_delta, rows, cols) {
      Ok(value) => value
      Err(error) => return lsqr_fail(x_base, iteration, history, error)
    }
    let atr = pkg1_transpose_mul(a, residual, rows)
    let normal_norm = pkg1_norm(atr)
    if !pkg1_is_finite(normal_norm) {
      return lsqr_fail(
        x_base,
        iteration,
        history,
        @core.SparseError::NumericalBreakdown,
      )
    }
    history.push(res_norm)
    pkg1_emit(callback, iteration, res_norm, b_scale_norm)
    let converged = res_norm <= threshold ||
      normal_norm <= normal_threshold ||
      (alpha_new <= LSQR_BREAKDOWN_EPS && beta <= LSQR_BREAKDOWN_EPS)
    if converged {
      let solution = Array::make(cols, 0.0)
      for j = 0; j < cols; j = j + 1 {
        solution[j] = x_base[j] + x_delta[j]
        if !pkg1_is_finite(solution[j]) {
          return lsqr_fail(
            x_base,
            iteration,
            history,
            @core.SparseError::NumericalBreakdown,
          )
        }
      }
      return LsqrOutcome::{
        solution,
        iterations: iteration,
        residual_history: history,
        error: None,
      }
    }
  }
  let solution = Array::make(cols, 0.0)
  for j = 0; j < cols; j = j + 1 {
    solution[j] = x_base[j] + x_delta[j]
  }
  LsqrOutcome::{
    solution,
    iterations: max_iter,
    residual_history: history,
    error: Some(@core.SparseError::NotConverged),
  }
}

///|
fn lsqr_outcome_result(
  outcome : LsqrOutcome,
) -> Result[Array[Double], @core.SparseError] {
  match outcome.error {
    None => Ok(outcome.solution)
    Some(error) => Err(error)
  }
}

///|
/// Solves the least-squares problem `min ||A x - b||_2` with LSQR using the
/// Paige-Saunders Golub-Kahan bidiagonalization (no normal equations).
pub fn lsqr_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  lsqr_solve_with_x0(
    a,
    b,
    Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0),
    tol,
    max_iter,
  )
}

///|
/// LSQR with an explicit initial guess (solved by right-hand-side shifting).
pub fn lsqr_solve_with_x0(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x0 : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  let outcome = lsqr_core(a, b, x0, tol, max_iter, pkg1_noop_iteration)
  lsqr_outcome_result(outcome)
}

///|
/// LSQR with callback starting from zero.
pub fn lsqr_solve_with_callback(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
  callback : (SolverIteration) -> Unit,
) -> Result[Array[Double], @core.SparseError] {
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  let outcome = lsqr_core(a, b, x0, tol, max_iter, callback)
  lsqr_outcome_result(outcome)
}

///|
/// LSQR returning solution and iteration count.
pub fn lsqr_solve_with_iterations(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[(Array[Double], Int32), @core.SparseError] {
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  let outcome = lsqr_core(a, b, x0, tol, max_iter, pkg1_noop_iteration)
  match outcome.error {
    None => Ok((outcome.solution, outcome.iterations))
    Some(error) => Err(error)
  }
}

///|
/// LSQR diagnostic report (`method_used = "LSQR"`, unprescribed
/// `preconditioner_name = "None"`).
pub fn lsqr_solve_with_report(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> IterativeSolverReport {
  let started = @env.now()
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  let outcome = lsqr_core(a, b, x0, tol, max_iter, pkg1_noop_iteration)
  solver_report_make(
    outcome.solution,
    "LSQR",
    outcome.error,
    outcome.iterations,
    a.values.length(),
    "None",
    outcome.residual_history,
    outcome.residual_history.copy(),
    started,
  )
}
