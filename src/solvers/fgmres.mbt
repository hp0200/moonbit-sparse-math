///|
const FGMRES_BREAKDOWN_EPS : Double = 1.0e-30

///|
priv struct FgmresOutcome {
  solution : Array[Double]
  iterations : Int32
  residual_history : Array[Double]
  preconditioned_residual_history : Array[Double]
  error : @core.SparseError?
}

///|
fn fgmres_fail(
  solution : Array[Double],
  iterations : Int32,
  residual_history : Array[Double],
  preconditioned_history : Array[Double],
  error : @core.SparseError,
) -> FgmresOutcome {
  FgmresOutcome::{
    solution,
    iterations,
    residual_history,
    preconditioned_residual_history: preconditioned_history,
    error: Some(error),
  }
}

///|
fn fgmres_solve_upper(
  used : Int32,
  h : Array[Array[Double]],
  g : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let y = Array::make(used, 0.0)
  let mut i = used - 1
  while i >= 0 {
    let mut sum = g[i]
    for j = i + 1; j < used; j = j + 1 {
      sum = sum - h[i][j] * y[j]
    }
    let diagonal = h[i][i]
    if !pkg1_is_finite(diagonal) || diagonal.abs() <= FGMRES_BREAKDOWN_EPS {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let value = sum / diagonal
    if !pkg1_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    y[i] = value
    i = i - 1
  }
  Ok(y)
}

///|
fn fgmres_identity_apply(
  _step : Int32,
  vector : Array[Double],
) -> Array[Double] {
  vector.copy()
}

///|
/// Flexible GMRES core. The callback `apply_z(step, v_j)` is invoked once per
/// Arnoldi step with a monotonically increasing global step index, so callers
/// can change the preconditioner M_k at every step. Both the Arnoldi basis V_m
/// and preconditioned basis Z_m = [M_0^{-1} v_0, ..., M_{m-1}^{-1} v_{m-1}]
/// are retained, and the solution update uses Z_m, not V_m.
fn fgmres_core(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x0 : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  apply_z : (Int32, Array[Double]) -> Array[Double],
  callback : (SolverIteration) -> Unit,
) -> FgmresOutcome {
  let n = match pkg1_validate_square(a, b, tol, max_iter) {
    Ok(value) => value
    Err(error) => return fgmres_fail([], 0, [], [], error)
  }
  if restart <= 0 {
    return fgmres_fail([], 0, [], [], @core.SparseError::NumericalBreakdown)
  }
  match pkg1_validate_x0(x0, n) {
    Ok(_) => ()
    Err(error) => return fgmres_fail([], 0, [], [], error)
  }
  let mut x = x0.copy()
  let history : Array[Double] = []
  let preconditioned : Array[Double] = []
  if n == 0 {
    return FgmresOutcome::{
      solution: x,
      iterations: 0,
      residual_history: history,
      preconditioned_residual_history: preconditioned,
      error: None,
    }
  }
  if is_structurally_singular(a) {
    return fgmres_fail(
      x,
      0,
      history,
      preconditioned,
      @core.SparseError::StructuralSingular,
    )
  }
  let b_norm = pkg1_norm(b)
  if !pkg1_is_finite(b_norm) {
    return fgmres_fail(
      x,
      0,
      history,
      preconditioned,
      @core.SparseError::NumericalBreakdown,
    )
  }
  let scale_norm = if b_norm > 0.0 { b_norm } else { 1.0 }
  let threshold = tol * scale_norm
  if !pkg1_is_finite(threshold) {
    return fgmres_fail(
      x,
      0,
      history,
      preconditioned,
      @core.SparseError::NumericalBreakdown,
    )
  }
  let residual = Array::make(n, 0.0)
  let ax = pkg1_spmv(a, x, n)
  for i = 0; i < n; i = i + 1 {
    residual[i] = b[i] - ax[i]
    if !pkg1_is_finite(residual[i]) {
      return fgmres_fail(
        x,
        0,
        history,
        preconditioned,
        @core.SparseError::NumericalBreakdown,
      )
    }
  }
  let mut beta = pkg1_norm(residual)
  if !pkg1_is_finite(beta) {
    return fgmres_fail(
      x,
      0,
      history,
      preconditioned,
      @core.SparseError::NumericalBreakdown,
    )
  }
  let mut total_iterations = 0
  history.push(beta)
  preconditioned.push(beta)
  pkg1_emit(callback, 0, beta, b_norm)
  if beta <= threshold {
    return FgmresOutcome::{
      solution: x,
      iterations: 0,
      residual_history: history,
      preconditioned_residual_history: preconditioned,
      error: None,
    }
  }

  let mut last_x = x.copy()
  while total_iterations < max_iter {
    let remaining = max_iter - total_iterations
    let m = if restart < remaining { restart } else { remaining }
    let v_basis : Array[Array[Double]] = []
    for _i = 0; _i <= m; _i = _i + 1 {
      v_basis.push(Array::make(n, 0.0))
    }
    let z_basis : Array[Array[Double]] = []
    for _i = 0; _i < m; _i = _i + 1 {
      z_basis.push(Array::make(n, 0.0))
    }
    let h : Array[Array[Double]] = []
    for _i = 0; _i <= m; _i = _i + 1 {
      h.push(Array::make(m, 0.0))
    }
    let cs = Array::make(m, 0.0)
    let sn = Array::make(m, 0.0)
    let g = Array::make(m + 1, 0.0)
    let x_cycle = x.copy()
    for i = 0; i < n; i = i + 1 {
      v_basis[0][i] = residual[i] / beta
      if !pkg1_is_finite(v_basis[0][i]) {
        return fgmres_fail(
          last_x,
          total_iterations,
          history,
          preconditioned,
          @core.SparseError::NumericalBreakdown,
        )
      }
    }
    g[0] = beta
    let mut inner_used = 0
    let mut inner_stopped = false
    for j = 0; j < m; j = j + 1 {
      if total_iterations >= max_iter {
        inner_stopped = true
        break
      }
      let z_j = apply_z(total_iterations, v_basis[j])
      if z_j.length() != n {
        return fgmres_fail(
          last_x,
          total_iterations,
          history,
          preconditioned,
          @core.SparseError::DimensionMismatch,
        )
      }
      for value in z_j {
        if !pkg1_is_finite(value) {
          return fgmres_fail(
            last_x,
            total_iterations,
            history,
            preconditioned,
            @core.SparseError::NumericalBreakdown,
          )
        }
      }
      z_basis[j] = z_j
      let w = pkg1_spmv(a, z_j, n)
      for value in w {
        if !pkg1_is_finite(value) {
          return fgmres_fail(
            last_x,
            total_iterations,
            history,
            preconditioned,
            @core.SparseError::NumericalBreakdown,
          )
        }
      }
      // Modified Gram-Schmidt with one reorthogonalization pass.
      for i = 0; i <= j; i = i + 1 {
        let coefficient = pkg1_dot(w, v_basis[i])
        h[i][j] = h[i][j] + coefficient
        for row = 0; row < n; row = row + 1 {
          w[row] = w[row] - coefficient * v_basis[i][row]
        }
      }
      for i = 0; i <= j; i = i + 1 {
        let correction = pkg1_dot(w, v_basis[i])
        h[i][j] = h[i][j] + correction
        for row = 0; row < n; row = row + 1 {
          w[row] = w[row] - correction * v_basis[i][row]
        }
      }
      let next_norm = pkg1_norm(w)
      if !pkg1_is_finite(next_norm) {
        return fgmres_fail(
          last_x,
          total_iterations,
          history,
          preconditioned,
          @core.SparseError::NumericalBreakdown,
        )
      }
      h[j + 1][j] = next_norm
      for i = 0; i < j; i = i + 1 {
        let upper = h[i][j]
        let lower = h[i + 1][j]
        h[i][j] = cs[i] * upper + sn[i] * lower
        h[i + 1][j] = -sn[i] * upper + cs[i] * lower
      }
      let diagonal = h[j][j]
      let below = h[j + 1][j]
      let rotation_norm = (diagonal * diagonal + below * below).sqrt()
      if !pkg1_is_finite(rotation_norm) {
        return fgmres_fail(
          last_x,
          total_iterations,
          history,
          preconditioned,
          @core.SparseError::NumericalBreakdown,
        )
      }
      if rotation_norm <= FGMRES_BREAKDOWN_EPS {
        cs[j] = 1.0
        sn[j] = 0.0
        h[j][j] = diagonal
        h[j + 1][j] = 0.0
      } else {
        cs[j] = diagonal / rotation_norm
        sn[j] = below / rotation_norm
        h[j][j] = rotation_norm
        h[j + 1][j] = 0.0
      }
      let old_g = g[j]
      g[j] = cs[j] * old_g
      g[j + 1] = -sn[j] * old_g
      if !pkg1_is_finite(g[j]) || !pkg1_is_finite(g[j + 1]) {
        return fgmres_fail(
          last_x,
          total_iterations,
          history,
          preconditioned,
          @core.SparseError::NumericalBreakdown,
        )
      }
      total_iterations = total_iterations + 1
      inner_used = j + 1
      let coefficients = match fgmres_solve_upper(inner_used, h, g) {
        Ok(value) => value
        Err(error) =>
          return fgmres_fail(
            last_x, total_iterations, history, preconditioned, error,
          )
      }
      let trial = x_cycle.copy()
      for i = 0; i < inner_used; i = i + 1 {
        let coefficient = coefficients[i]
        if !pkg1_is_finite(coefficient) {
          return fgmres_fail(
            last_x,
            total_iterations,
            history,
            preconditioned,
            @core.SparseError::NumericalBreakdown,
          )
        }
        for row = 0; row < n; row = row + 1 {
          trial[row] = trial[row] + coefficient * z_basis[i][row]
          if !pkg1_is_finite(trial[row]) {
            return fgmres_fail(
              last_x,
              total_iterations,
              history,
              preconditioned,
              @core.SparseError::NumericalBreakdown,
            )
          }
        }
      }
      last_x = trial
      let true_residual = match pkg1_residual_norm(a, b, trial, n) {
        Ok(value) => value
        Err(error) =>
          return fgmres_fail(
            last_x, total_iterations, history, preconditioned, error,
          )
      }
      history.push(true_residual)
      let z_norm = pkg1_norm(z_j)
      if !pkg1_is_finite(z_norm) {
        return fgmres_fail(
          last_x,
          total_iterations,
          history,
          preconditioned,
          @core.SparseError::NumericalBreakdown,
        )
      }
      preconditioned.push(z_norm)
      pkg1_emit(callback, total_iterations, true_residual, b_norm)
      if true_residual <= threshold {
        return FgmresOutcome::{
          solution: trial,
          iterations: total_iterations,
          residual_history: history,
          preconditioned_residual_history: preconditioned,
          error: None,
        }
      }
      if next_norm <= FGMRES_BREAKDOWN_EPS {
        return fgmres_fail(
          trial,
          total_iterations,
          history,
          preconditioned,
          @core.SparseError::NumericalBreakdown,
        )
      }
      for row = 0; row < n; row = row + 1 {
        v_basis[j + 1][row] = w[row] / next_norm
        if !pkg1_is_finite(v_basis[j + 1][row]) {
          return fgmres_fail(
            trial,
            total_iterations,
            history,
            preconditioned,
            @core.SparseError::NumericalBreakdown,
          )
        }
      }
      if j + 1 == m {
        x = trial.copy()
        let ax_next = pkg1_spmv(a, x, n)
        for i = 0; i < n; i = i + 1 {
          residual[i] = b[i] - ax_next[i]
        }
        beta = true_residual
        inner_stopped = true
        break
      }
    }
    if !inner_stopped && inner_used == 0 {
      return fgmres_fail(
        last_x,
        total_iterations,
        history,
        preconditioned,
        @core.SparseError::NotConverged,
      )
    }
  }
  FgmresOutcome::{
    solution: last_x,
    iterations: total_iterations,
    residual_history: history,
    preconditioned_residual_history: preconditioned,
    error: Some(@core.SparseError::NotConverged),
  }
}

///|
fn fgmres_outcome_solution(
  outcome : FgmresOutcome,
) -> Result[Array[Double], @core.SparseError] {
  match outcome.error {
    None => Ok(outcome.solution)
    Some(error) => Err(error)
  }
}

///|
/// Solves `A x = b` with restarted FGMRES using the identity preconditioner.
pub fn fgmres_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  fgmres_solve_flexible(a, b, restart, tol, max_iter, fgmres_identity_apply)
}

///|
/// Solves `A x = b` with flexible GMRES and a per-step preconditioner
/// callback `apply_z(step, v_j) -> z_j = M_step^{-1} v_j`.
pub fn fgmres_solve_flexible(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  apply_z : (Int32, Array[Double]) -> Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  fgmres_solve_flexible_with_callback(
    a, b, restart, tol, max_iter, apply_z, pkg1_noop_iteration,
  )
}

///|
/// Flexible GMRES with callback and per-step preconditioner callback.
pub fn fgmres_solve_flexible_with_callback(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  apply_z : (Int32, Array[Double]) -> Array[Double],
  callback : (SolverIteration) -> Unit,
) -> Result[Array[Double], @core.SparseError] {
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  let outcome = fgmres_core(a, b, x0, restart, tol, max_iter, apply_z, callback)
  fgmres_outcome_solution(outcome)
}

///|
/// Flexible GMRES with a constant `Preconditioner` implementation.
pub fn fgmres_solve_with_preconditioner(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  preconditioner : &Preconditioner,
) -> Result[Array[Double], @core.SparseError] {
  let apply : (Int32, Array[Double]) -> Array[Double] = (_step, vector) => {
    Preconditioner::apply(preconditioner, vector)
  }
  fgmres_solve_flexible(a, b, restart, tol, max_iter, apply)
}

///|
/// Flexible GMRES with constant preconditioner and solver callback.
pub fn fgmres_solve_with_preconditioner_and_callback(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  preconditioner : &Preconditioner,
  callback : (SolverIteration) -> Unit,
) -> Result[Array[Double], @core.SparseError] {
  let apply : (Int32, Array[Double]) -> Array[Double] = (_step, vector) => {
    Preconditioner::apply(preconditioner, vector)
  }
  fgmres_solve_flexible_with_callback(
    a, b, restart, tol, max_iter, apply, callback,
  )
}

///|
/// Flexible GMRES with solver callback and identity preconditioner.
pub fn fgmres_solve_with_callback(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  callback : (SolverIteration) -> Unit,
) -> Result[Array[Double], @core.SparseError] {
  fgmres_solve_flexible_with_callback(
    a, b, restart, tol, max_iter, fgmres_identity_apply, callback,
  )
}

///|
/// Runs FGMRES with the identity preconditioner and returns a diagnostic
/// report. `method_used` is the fixed label `"FGMRES(m)"` and
/// `preconditioner_name` is `"Identity"`.
pub fn fgmres_solve_with_report(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
) -> IterativeSolverReport {
  let started = @env.now()
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  let outcome = fgmres_core(
    a, b, x0, restart, tol, max_iter, fgmres_identity_apply, pkg1_noop_iteration,
  )
  solver_report_make(
    outcome.solution,
    "FGMRES(m)",
    outcome.error,
    outcome.iterations,
    a.values.length(),
    "Identity",
    outcome.residual_history,
    outcome.preconditioned_residual_history,
    started,
  )
}

///|
/// Runs FGMRES with a concrete preconditioner and returns a diagnostic report.
pub fn[P : Preconditioner + PreconditionerInfo] fgmres_solve_with_report_preconditioned(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  preconditioner : P,
) -> IterativeSolverReport {
  let started = @env.now()
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  let apply : (Int32, Array[Double]) -> Array[Double] = (_step, vector) => {
    Preconditioner::apply(preconditioner, vector)
  }
  let outcome = fgmres_core(
    a, b, x0, restart, tol, max_iter, apply, pkg1_noop_iteration,
  )
  solver_report_make(
    outcome.solution,
    "FGMRES(m)",
    outcome.error,
    outcome.iterations,
    a.values.length(),
    PreconditionerInfo::name(preconditioner),
    outcome.residual_history,
    outcome.preconditioned_residual_history,
    started,
  )
}

///|
/// Flexible GMRES returning the solution and total iteration count.
pub fn fgmres_solve_with_iterations(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
) -> Result[(Array[Double], Int32), @core.SparseError] {
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  let outcome = fgmres_core(
    a, b, x0, restart, tol, max_iter, fgmres_identity_apply, pkg1_noop_iteration,
  )
  match outcome.error {
    None => Ok((outcome.solution, outcome.iterations))
    Some(error) => Err(error)
  }
}

///|
/// Flexible GMRES with per-step preconditioner callback, solution and
/// iteration count.
pub fn fgmres_solve_flexible_with_iterations(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  apply_z : (Int32, Array[Double]) -> Array[Double],
) -> Result[(Array[Double], Int32), @core.SparseError] {
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  let outcome = fgmres_core(
    a, b, x0, restart, tol, max_iter, apply_z, pkg1_noop_iteration,
  )
  match outcome.error {
    None => Ok((outcome.solution, outcome.iterations))
    Some(error) => Err(error)
  }
}

///|
/// Flexible GMRES with per-step preconditioner callback and diagnostic report.
/// `method_used` is `"FGMRES(m)"` and `preconditioner_name` is `"Flexible"`.
pub fn fgmres_solve_flexible_with_report(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  apply_z : (Int32, Array[Double]) -> Array[Double],
) -> IterativeSolverReport {
  let started = @env.now()
  let x0 = Array::make(if a.cols > 0 { a.cols } else { 0 }, 0.0)
  let outcome = fgmres_core(
    a, b, x0, restart, tol, max_iter, apply_z, pkg1_noop_iteration,
  )
  solver_report_make(
    outcome.solution,
    "FGMRES(m)",
    outcome.error,
    outcome.iterations,
    a.values.length(),
    "Flexible",
    outcome.residual_history,
    outcome.preconditioned_residual_history,
    started,
  )
}
