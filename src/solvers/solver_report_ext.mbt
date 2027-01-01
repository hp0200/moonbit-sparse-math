///|
/// Detailed iterative solver diagnostic report.
///
/// All fields use stable value types: numeric/string/array/option values with
/// no raw memory pointers. `residual_history` records the unpreconditioned
/// residual norm at iteration `0` and after each completed iteration;
/// `preconditioned_residual_history` records the norm of the preconditioned
/// residual at the same checkpoints (for unpreconditioned runs it equals
/// `residual_history`). `failure_reason` is `"converged"` on success or one of
/// `"dimension_mismatch"`, `"numerical_breakdown"`, `"not_converged"`,
/// `"structural_singular"` on failure.
pub(all) struct IterativeSolverReport {
  solution : Array[Double]
  method_used : String
  converged : Bool
  failure_reason : String
  error : @core.SparseError?
  iterations : Int32
  matrix_nnz : Int32
  preconditioner_name : String
  initial_residual_norm : Double
  final_residual_norm : Double
  residual_history : Array[Double]
  preconditioned_residual_history : Array[Double]
  elapsed_ms : Double
}

///|
fn solver_report_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn solver_report_dot(a : Array[Double], b : Array[Double]) -> Double {
  let mut sum = 0.0
  for i = 0; i < a.length(); i = i + 1 {
    sum = sum + a[i] * b[i]
  }
  sum
}

///|
fn solver_report_error_reason(error : @core.SparseError) -> String {
  match error {
    @core.SparseError::DimensionMismatch => "dimension_mismatch"
    @core.SparseError::NumericalBreakdown => "numerical_breakdown"
    @core.SparseError::NotConverged => "not_converged"
    @core.SparseError::StructuralSingular => "structural_singular"
  }
}

///|
fn solver_report_make(
  solution : Array[Double],
  method_name : String,
  error : @core.SparseError?,
  iterations : Int32,
  matrix_nnz : Int32,
  preconditioner_name : String,
  residual_history : Array[Double],
  preconditioned_residual_history : Array[Double],
  started : UInt64,
) -> IterativeSolverReport {
  let converged = match error {
    None => true
    Some(_) => false
  }
  let failure_reason = match error {
    None => "converged"
    Some(value) => solver_report_error_reason(value)
  }
  let initial_residual_norm = if residual_history.length() > 0 {
    residual_history[0]
  } else {
    0.0
  }
  let final_residual_norm = if residual_history.length() > 0 {
    residual_history[residual_history.length() - 1]
  } else {
    0.0
  }
  let elapsed_ms = (@env.now() - started).to_double()
  IterativeSolverReport::{
    solution,
    method_used: method_name,
    converged,
    failure_reason,
    error,
    iterations,
    matrix_nnz,
    preconditioner_name,
    initial_residual_norm,
    final_residual_norm,
    residual_history,
    preconditioned_residual_history,
    elapsed_ms,
  }
}

///|
fn[P : Preconditioner] solver_report_apply_preconditioner(
  preconditioner : P,
  residual : Array[Double],
  n : Int32,
) -> Result[Array[Double], @core.SparseError] {
  let applied = Preconditioner::apply(preconditioner, residual)
  if applied.length() != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in applied {
    if !solver_report_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(applied)
}

///|
fn[P : Preconditioner + PreconditionerInfo] solver_report_pcg_run(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
  preconditioner : P,
  started : UInt64,
) -> IterativeSolverReport {
  let preconditioner_name = PreconditionerInfo::name(preconditioner)
  let residuals : Array[Double] = []
  let preconditioned : Array[Double] = []
  let n = match validate_pcg_input(a, b, tol, max_iter) {
    Ok(value) => value
    Err(error) =>
      return solver_report_make(
        [],
        "PCG",
        Some(error),
        0,
        a.values.length(),
        preconditioner_name,
        residuals,
        preconditioned,
        started,
      )
  }
  if is_structurally_singular(a) {
    return solver_report_make(
      Array::make(n, 0.0),
      "PCG",
      Some(@core.SparseError::StructuralSingular),
      0,
      a.values.length(),
      preconditioner_name,
      residuals,
      preconditioned,
      started,
    )
  }
  let x = Array::make(n, 0.0)
  let r = Array::make(n, 0.0)
  for i = 0; i < n; i = i + 1 {
    r[i] = b[i]
  }
  let b_norm_sq = solver_report_dot(b, b)
  if !solver_report_is_finite(b_norm_sq) || b_norm_sq < 0.0 {
    return solver_report_make(
      x,
      "PCG",
      Some(@core.SparseError::NumericalBreakdown),
      0,
      a.values.length(),
      preconditioner_name,
      residuals,
      preconditioned,
      started,
    )
  }
  let b_norm = b_norm_sq.sqrt()
  if !solver_report_is_finite(b_norm) {
    return solver_report_make(
      x,
      "PCG",
      Some(@core.SparseError::NumericalBreakdown),
      0,
      a.values.length(),
      preconditioner_name,
      residuals,
      preconditioned,
      started,
    )
  }
  let scale = if b_norm_sq > 1.0 { b_norm_sq } else { 1.0 }
  let threshold = tol * tol * scale
  if !solver_report_is_finite(threshold) {
    return solver_report_make(
      x,
      "PCG",
      Some(@core.SparseError::NumericalBreakdown),
      0,
      a.values.length(),
      preconditioner_name,
      residuals,
      preconditioned,
      started,
    )
  }
  let mut residual_sq = b_norm_sq
  residuals.push(b_norm)
  let z = match solver_report_apply_preconditioner(preconditioner, r, n) {
    Ok(value) => value
    Err(error) =>
      return solver_report_make(
        x,
        "PCG",
        Some(error),
        0,
        a.values.length(),
        preconditioner_name,
        residuals,
        preconditioned,
        started,
      )
  }
  let z_norm_sq = solver_report_dot(z, z)
  if !solver_report_is_finite(z_norm_sq) || z_norm_sq < 0.0 {
    return solver_report_make(
      x,
      "PCG",
      Some(@core.SparseError::NumericalBreakdown),
      0,
      a.values.length(),
      preconditioner_name,
      residuals,
      preconditioned,
      started,
    )
  }
  let z_norm = z_norm_sq.sqrt()
  if !solver_report_is_finite(z_norm) {
    return solver_report_make(
      x,
      "PCG",
      Some(@core.SparseError::NumericalBreakdown),
      0,
      a.values.length(),
      preconditioner_name,
      residuals,
      preconditioned,
      started,
    )
  }
  preconditioned.push(z_norm)
  if residual_sq <= threshold {
    return solver_report_make(
      x,
      "PCG",
      None,
      0,
      a.values.length(),
      preconditioner_name,
      residuals,
      preconditioned,
      started,
    )
  }
  let mut rz = solver_report_dot(r, z)
  if !solver_report_is_finite(rz) || rz <= 0.0 {
    return solver_report_make(
      x,
      "PCG",
      Some(@core.SparseError::NumericalBreakdown),
      0,
      a.values.length(),
      preconditioner_name,
      residuals,
      preconditioned,
      started,
    )
  }
  let p = Array::make(n, 0.0)
  for i = 0; i < n; i = i + 1 {
    p[i] = z[i]
  }
  let mut iter = 0
  while iter < max_iter {
    let ap = match @core.spmv(a, p) {
      Ok(value) => value
      Err(_) =>
        return solver_report_make(
          x,
          "PCG",
          Some(@core.SparseError::NumericalBreakdown),
          iter,
          a.values.length(),
          preconditioner_name,
          residuals,
          preconditioned,
          started,
        )
    }
    let pap = solver_report_dot(p, ap)
    if !solver_report_is_finite(pap) || pap <= 0.0 {
      return solver_report_make(
        x,
        "PCG",
        Some(@core.SparseError::NumericalBreakdown),
        iter,
        a.values.length(),
        preconditioner_name,
        residuals,
        preconditioned,
        started,
      )
    }
    let alpha = rz / pap
    if !solver_report_is_finite(alpha) {
      return solver_report_make(
        x,
        "PCG",
        Some(@core.SparseError::NumericalBreakdown),
        iter,
        a.values.length(),
        preconditioner_name,
        residuals,
        preconditioned,
        started,
      )
    }
    for i = 0; i < n; i = i + 1 {
      x[i] = x[i] + alpha * p[i]
      r[i] = r[i] - alpha * ap[i]
      if !solver_report_is_finite(x[i]) || !solver_report_is_finite(r[i]) {
        return solver_report_make(
          x,
          "PCG",
          Some(@core.SparseError::NumericalBreakdown),
          iter,
          a.values.length(),
          preconditioner_name,
          residuals,
          preconditioned,
          started,
        )
      }
    }
    residual_sq = solver_report_dot(r, r)
    if !solver_report_is_finite(residual_sq) || residual_sq < 0.0 {
      return solver_report_make(
        x,
        "PCG",
        Some(@core.SparseError::NumericalBreakdown),
        iter,
        a.values.length(),
        preconditioner_name,
        residuals,
        preconditioned,
        started,
      )
    }
    let residual_norm = residual_sq.sqrt()
    if !solver_report_is_finite(residual_norm) {
      return solver_report_make(
        x,
        "PCG",
        Some(@core.SparseError::NumericalBreakdown),
        iter,
        a.values.length(),
        preconditioner_name,
        residuals,
        preconditioned,
        started,
      )
    }
    iter = iter + 1
    residuals.push(residual_norm)
    let z_next = match
      solver_report_apply_preconditioner(preconditioner, r, n) {
      Ok(value) => value
      Err(error) =>
        return solver_report_make(
          x,
          "PCG",
          Some(error),
          iter,
          a.values.length(),
          preconditioner_name,
          residuals,
          preconditioned,
          started,
        )
    }
    let z_next_sq = solver_report_dot(z_next, z_next)
    if !solver_report_is_finite(z_next_sq) || z_next_sq < 0.0 {
      return solver_report_make(
        x,
        "PCG",
        Some(@core.SparseError::NumericalBreakdown),
        iter,
        a.values.length(),
        preconditioner_name,
        residuals,
        preconditioned,
        started,
      )
    }
    let z_next_norm = z_next_sq.sqrt()
    if !solver_report_is_finite(z_next_norm) {
      return solver_report_make(
        x,
        "PCG",
        Some(@core.SparseError::NumericalBreakdown),
        iter,
        a.values.length(),
        preconditioner_name,
        residuals,
        preconditioned,
        started,
      )
    }
    preconditioned.push(z_next_norm)
    if residual_sq <= threshold {
      return solver_report_make(
        x,
        "PCG",
        None,
        iter,
        a.values.length(),
        preconditioner_name,
        residuals,
        preconditioned,
        started,
      )
    }
    let rz_new = solver_report_dot(r, z_next)
    if !solver_report_is_finite(rz_new) || rz_new <= 0.0 {
      return solver_report_make(
        x,
        "PCG",
        Some(@core.SparseError::NumericalBreakdown),
        iter,
        a.values.length(),
        preconditioner_name,
        residuals,
        preconditioned,
        started,
      )
    }
    let beta = rz_new / rz
    if !solver_report_is_finite(beta) {
      return solver_report_make(
        x,
        "PCG",
        Some(@core.SparseError::NumericalBreakdown),
        iter,
        a.values.length(),
        preconditioner_name,
        residuals,
        preconditioned,
        started,
      )
    }
    for i = 0; i < n; i = i + 1 {
      p[i] = z_next[i] + beta * p[i]
      if !solver_report_is_finite(p[i]) {
        return solver_report_make(
          x,
          "PCG",
          Some(@core.SparseError::NumericalBreakdown),
          iter,
          a.values.length(),
          preconditioner_name,
          residuals,
          preconditioned,
          started,
        )
      }
    }
    rz = rz_new
  }
  solver_report_make(
    x,
    "PCG",
    Some(@core.SparseError::NotConverged),
    iter,
    a.values.length(),
    preconditioner_name,
    residuals,
    preconditioned,
    started,
  )
}

///|
/// Runs preconditioned PCG and returns a detailed diagnostic report.
///
/// The caller supplies a concrete preconditioner implementing both
/// `Preconditioner` and `PreconditionerInfo` (for example Identity, Jacobi,
/// ILU(0), SSOR, or IC(0)). Input validation, residual histories before and
/// after preconditioning, convergence/failure reason, iteration count, matrix
/// nnz, preconditioner name, and elapsed time are reported without raising.
pub fn[P : Preconditioner + PreconditionerInfo] pcg_solve_with_report(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
  preconditioner : P,
) -> IterativeSolverReport {
  let started = @env.now()
  solver_report_pcg_run(a, b, tol, max_iter, preconditioner, started)
}

///|
/// Runs the default Jacobi-preconditioned PCG path and returns a detailed
/// diagnostic report. On success the fields match `pcg_solve_typed` behavior;
/// failures still return a report with `converged = false`, structured error,
/// failure reason, and any recorded residual history.
pub fn pcg_solve_typed_with_report(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> IterativeSolverReport {
  let started = @env.now()
  let name = "Jacobi"
  let n = match validate_pcg_input(a, b, tol, max_iter) {
    Ok(value) => value
    Err(error) =>
      return solver_report_make(
        [],
        "PCG",
        Some(error),
        0,
        a.values.length(),
        name,
        [],
        [],
        started,
      )
  }
  if is_structurally_singular(a) {
    return solver_report_make(
      Array::make(n, 0.0),
      "PCG",
      Some(@core.SparseError::StructuralSingular),
      0,
      a.values.length(),
      name,
      [],
      [],
      started,
    )
  }
  let jacobi = match JacobiPreconditioner::from_matrix(a) {
    Ok(value) => value
    Err(error) =>
      return solver_report_make(
        Array::make(n, 0.0),
        "PCG",
        Some(error),
        0,
        a.values.length(),
        name,
        [],
        [],
        started,
      )
  }
  solver_report_pcg_run(a, b, tol, max_iter, jacobi, started)
}
