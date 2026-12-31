///|
fn dot_product(a : Array[Double], b : Array[Double]) -> Double {
  let mut sum = 0.0
  for i = 0; i < a.length(); i = i + 1 {
    sum = sum + a[i] * b[i]
  }
  sum
}

///|
fn solver_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn validate_cg_input(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
) -> Result[Int32, @core.SparseError] {
  if !solver_is_finite(tol) || tol <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if a.row_ptr.length() == 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if a.values.length() != a.col_indices.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }

  let rows = a.row_ptr.length() - 1
  if b.length() != rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if a.row_ptr[0] != 0 || a.row_ptr[rows] != a.values.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  for row = 0; row < rows; row = row + 1 {
    let start = a.row_ptr[row]
    let end = a.row_ptr[row + 1]
    if start < 0 || end < start || end > a.values.length() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  if a.cols != rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for pos = 0; pos < a.values.length(); pos = pos + 1 {
    let col = a.col_indices[pos]
    if col < 0 || col >= rows || !solver_is_finite(a.values[pos]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in b {
    if !solver_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(rows)
}

///|
/// Solves `A x = b` with the conjugate gradient method.
///
/// Returns `DimensionMismatch` for incompatible inputs and
/// `StructuralSingular` when the sparsity pattern cannot support a full-rank
/// solve. `NumericalBreakdown` is returned for invalid values, non-positive
/// curvature, convergence failure, or other numerical breakdowns. This
/// function never panics on malformed numerical input.
pub fn cg_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
) -> Result[Array[Double], @core.SparseError] {
  let n = match validate_cg_input(a, b, tol) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if is_structurally_singular(a) {
    return Err(@core.SparseError::StructuralSingular)
  }
  let x : Array[Double] = []
  let r : Array[Double] = []
  let p : Array[Double] = []

  for i = 0; i < n; i = i + 1 {
    x.push(0.0)
    r.push(b[i])
    p.push(b[i])
  }

  let mut rsold = dot_product(r, r)
  let mut iter = 0
  let rhs_norm_sq = dot_product(b, b)
  let scale = if rhs_norm_sq > 1.0 { rhs_norm_sq } else { 1.0 }
  let threshold = tol * tol * scale
  let breakdown_floor = 1.0e-30 * (1.0 + rsold)
  if rsold <= threshold {
    return Ok(x)
  }

  while iter < n * 2 {
    let ap = match @core.spmv(a, p) {
      Ok(value) => value
      Err(_) => return Err(@core.SparseError::NumericalBreakdown)
    }
    let pap = dot_product(p, ap)

    if !solver_is_finite(pap) || pap <= breakdown_floor {
      return Err(@core.SparseError::NumericalBreakdown)
    }

    let alpha = rsold / pap
    if !solver_is_finite(alpha) {
      return Err(@core.SparseError::NumericalBreakdown)
    }

    for i = 0; i < n; i = i + 1 {
      x[i] = x[i] + alpha * p[i]
      r[i] = r[i] - alpha * ap[i]
    }

    let rsnew = dot_product(r, r)
    if !solver_is_finite(rsnew) || rsnew < 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if rsnew <= threshold {
      return Ok(x)
    }
    if rsold <= breakdown_floor {
      return Err(@core.SparseError::NumericalBreakdown)
    }

    let beta = rsnew / rsold
    if !solver_is_finite(beta) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for i = 0; i < n; i = i + 1 {
      p[i] = r[i] + beta * p[i]
    }

    rsold = rsnew
    iter = iter + 1
  }

  Err(@core.SparseError::NumericalBreakdown)
}

///|
fn pcg_solve_with_iterations(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[(Array[Double], Int32), String] {
  let n = match validate_pcg_input(a, b, tol, max_iter) {
    Ok(value) => value
    Err(error) => return Err(pcg_legacy_error_message(error))
  }

  let m_inv : Array[Double] = Array::make(n, 0.0)
  for i = 0; i < n; i = i + 1 {
    let mut diagonal_found = false
    let mut diagonal = 0.0
    for k = a.row_ptr[i]; k < a.row_ptr[i + 1]; k = k + 1 {
      if a.col_indices[k] == i {
        diagonal = a.values[k]
        diagonal_found = true
      }
    }
    if !diagonal_found || diagonal == 0.0 {
      return Err("Matrix is singular or dimension mismatch")
    }
    m_inv[i] = 1.0 / diagonal
  }

  let x : Array[Double] = Array::make(n, 0.0)
  let r : Array[Double] = Array::make(n, 0.0)
  let z : Array[Double] = Array::make(n, 0.0)
  let p : Array[Double] = Array::make(n, 0.0)

  for i = 0; i < n; i = i + 1 {
    r[i] = b[i]
    z[i] = m_inv[i] * r[i]
    p[i] = z[i]
  }

  let b_norm_sq = dot_product(b, b)
  let scale = if b_norm_sq > 1.0 { b_norm_sq } else { 1.0 }
  let effective_tol = tol.abs()
  let threshold = effective_tol * effective_tol * scale
  let mut residual_sq = dot_product(r, r)
  let mut rz = dot_product(r, z)
  let mut iter = 0

  if residual_sq <= threshold {
    return Ok((x, 0))
  }
  if rz <= 0.0 {
    return Err("Matrix is singular or dimension mismatch")
  }

  while iter < max_iter {
    let ap = match @core.spmv(a, p) {
      Ok(value) => value
      Err(_) => return Err("Matrix is singular or dimension mismatch")
    }
    let pap = dot_product(p, ap)
    if pap <= 0.0 {
      return Err("Matrix is singular or dimension mismatch")
    }

    let alpha = rz / pap
    for i = 0; i < n; i = i + 1 {
      x[i] = x[i] + alpha * p[i]
      r[i] = r[i] - alpha * ap[i]
    }

    residual_sq = dot_product(r, r)
    iter = iter + 1
    if residual_sq <= threshold {
      return Ok((x, iter))
    }

    for i = 0; i < n; i = i + 1 {
      z[i] = m_inv[i] * r[i]
    }
    let rz_new = dot_product(r, z)
    if rz_new <= 0.0 {
      return Err("Matrix is singular or dimension mismatch")
    }

    let beta = rz_new / rz
    for i = 0; i < n; i = i + 1 {
      p[i] = z[i] + beta * p[i]
    }
    rz = rz_new
  }

  Err("Did not converge")
}

///|
/// Compatibility entry point returning legacy string errors.
/// New callers should prefer `pcg_solve_typed` for structured `SparseError` results.
/// Input validation is shared with `pcg_solve_typed`, so malformed CSR inputs
/// return `Err` instead of panicking.
/// This legacy path uses the Jacobi preconditioner only; custom preconditioners
/// are available only through explicit entry points such as
/// `pcg_solve_typed_with_preconditioner` and
/// `pcg_solve_preconditioned_with_iterations`.
pub fn pcg_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], String] {
  match pcg_solve_with_iterations(a, b, tol, max_iter) {
    Ok((solution, _)) => Ok(solution)
    Err(message) => Err(message)
  }
}

///|
fn pcg_legacy_error_message(error : @core.SparseError) -> String {
  match error {
    @core.SparseError::DimensionMismatch => "Dimension mismatch"
    @core.SparseError::NumericalBreakdown => "Numerical breakdown"
    @core.SparseError::StructuralSingular => "Matrix is structurally singular"
    @core.SparseError::NotConverged => "Did not converge"
  }
}

///|
fn validate_pcg_input(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Int32, @core.SparseError] {
  if !solver_is_finite(tol) || tol <= 0.0 || max_iter <= 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if a.row_ptr.length() == 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if a.values.length() != a.col_indices.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let rows = a.row_ptr.length() - 1
  if b.length() != rows || rows == 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if a.row_ptr[0] != 0 || a.row_ptr[rows] != a.values.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  for row = 0; row < rows; row = row + 1 {
    let start = a.row_ptr[row]
    let end = a.row_ptr[row + 1]
    if start < 0 || end < start || end > a.values.length() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  if a.cols != rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for pos = 0; pos < a.values.length(); pos = pos + 1 {
    let col = a.col_indices[pos]
    if col < 0 || col >= rows {
      return Err(@core.SparseError::DimensionMismatch)
    }
    if !solver_is_finite(a.values[pos]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in b {
    if !solver_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(rows)
}

///|
fn pcg_solve_typed_core(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
  callback : (SolverIteration) -> Unit,
) -> Result[(Array[Double], Int32), @core.SparseError] {
  let n = match validate_pcg_input(a, b, tol, max_iter) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if is_structurally_singular(a) {
    return Err(@core.SparseError::StructuralSingular)
  }

  let m_inv : Array[Double] = Array::make(n, 0.0)
  for i = 0; i < n; i = i + 1 {
    let mut diagonal_found = false
    let mut diagonal = 0.0
    for k = a.row_ptr[i]; k < a.row_ptr[i + 1]; k = k + 1 {
      if a.col_indices[k] == i {
        diagonal = a.values[k]
        diagonal_found = true
      }
    }
    if !diagonal_found || diagonal == 0.0 || !solver_is_finite(diagonal) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let inverse = 1.0 / diagonal
    if !solver_is_finite(inverse) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    m_inv[i] = inverse
  }

  let x : Array[Double] = Array::make(n, 0.0)
  let r : Array[Double] = Array::make(n, 0.0)
  let z : Array[Double] = Array::make(n, 0.0)
  let p : Array[Double] = Array::make(n, 0.0)
  for i = 0; i < n; i = i + 1 {
    r[i] = b[i]
    z[i] = m_inv[i] * r[i]
    p[i] = z[i]
  }

  let b_norm_sq = dot_product(b, b)
  if !solver_is_finite(b_norm_sq) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let scale = if b_norm_sq > 1.0 { b_norm_sq } else { 1.0 }
  let threshold = tol * tol * scale
  if !solver_is_finite(threshold) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let b_norm = b_norm_sq.sqrt()
  if !solver_is_finite(b_norm) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut residual_sq = dot_product(r, r)
  if !solver_is_finite(residual_sq) || residual_sq < 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut rz = dot_product(r, z)
  if !solver_is_finite(rz) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut iter = 0
  pcg_emit_iteration(callback, 0, residual_sq, b_norm)
  if residual_sq <= threshold {
    return Ok((x, 0))
  }
  if rz <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }

  while iter < max_iter {
    let ap = match @core.spmv(a, p) {
      Ok(value) => value
      Err(_) => return Err(@core.SparseError::NumericalBreakdown)
    }
    let pap = dot_product(p, ap)
    if !solver_is_finite(pap) || pap <= 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let alpha = rz / pap
    if !solver_is_finite(alpha) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for i = 0; i < n; i = i + 1 {
      x[i] = x[i] + alpha * p[i]
      r[i] = r[i] - alpha * ap[i]
    }
    residual_sq = dot_product(r, r)
    if !solver_is_finite(residual_sq) || residual_sq < 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    iter = iter + 1
    pcg_emit_iteration(callback, iter, residual_sq, b_norm)
    if residual_sq <= threshold {
      return Ok((x, iter))
    }

    for i = 0; i < n; i = i + 1 {
      z[i] = m_inv[i] * r[i]
    }
    let rz_new = dot_product(r, z)
    if !solver_is_finite(rz_new) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if rz_new <= 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let beta = rz_new / rz
    if !solver_is_finite(beta) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for i = 0; i < n; i = i + 1 {
      p[i] = z[i] + beta * p[i]
    }
    rz = rz_new
  }

  Err(@core.SparseError::NotConverged)
}

///|
/// Solves `A x = b` with Jacobi-preconditioned CG and structured errors.
///
/// This default typed entry point is fixed to Jacobi preconditioning and does
/// not accept a custom preconditioner; use `pcg_solve_typed_with_preconditioner`
/// or `pcg_solve_preconditioned_with_iterations` to supply one explicitly.
/// Returns `NotConverged` when `max_iter` is exhausted, `StructuralSingular`
/// for structurally singular patterns, `DimensionMismatch` for incompatible
/// dimensions/column indices, and `NumericalBreakdown` for invalid parameters,
/// non-finite values, or numerical failures.
pub fn pcg_solve_typed(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  match pcg_solve_typed_with_iterations(a, b, tol, max_iter) {
    Ok((solution, _)) => Ok(solution)
    Err(error) => Err(error)
  }
}

///|
fn pcg_apply_preconditioner(
  preconditioner : &Preconditioner,
  residual : Array[Double],
  n : Int32,
  output : Array[Double],
) -> Result[Unit, @core.SparseError] {
  let applied = Preconditioner::apply(preconditioner, residual)
  if applied.length() != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for i = 0; i < n; i = i + 1 {
    let value = applied[i]
    if !solver_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    output[i] = value
  }
  Ok(())
}

///|
/// Solves `A x = b` with preconditioned CG using an explicit preconditioner,
/// returning the solution and iteration count with structured errors.
///
/// The preconditioner is supplied by the caller (for example
/// `JacobiPreconditioner`, `ILU0Preconditioner`, or `IdentityPreconditioner`).
/// Invalid matrices, non-finite preconditioned residuals, non-positive search
/// curvature, and iteration exhaustion are reported as `SparseError` values.
pub fn pcg_solve_preconditioned_with_iterations(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
  preconditioner : &Preconditioner,
) -> Result[(Array[Double], Int32), @core.SparseError] {
  let n = match validate_pcg_input(a, b, tol, max_iter) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if is_structurally_singular(a) {
    return Err(@core.SparseError::StructuralSingular)
  }

  let x = Array::make(n, 0.0)
  let r = Array::make(n, 0.0)
  let z = Array::make(n, 0.0)
  let p = Array::make(n, 0.0)
  for i = 0; i < n; i = i + 1 {
    r[i] = b[i]
  }
  match pcg_apply_preconditioner(preconditioner, r, n, z) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  for i = 0; i < n; i = i + 1 {
    p[i] = z[i]
  }

  let b_norm_sq = dot_product(b, b)
  if !solver_is_finite(b_norm_sq) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let scale = if b_norm_sq > 1.0 { b_norm_sq } else { 1.0 }
  let threshold = tol * tol * scale
  if !solver_is_finite(threshold) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut residual_sq = dot_product(r, r)
  if !solver_is_finite(residual_sq) || residual_sq < 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut rz = dot_product(r, z)
  if !solver_is_finite(rz) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut iter = 0
  if residual_sq <= threshold {
    return Ok((x, 0))
  }
  if rz <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }

  while iter < max_iter {
    let ap = match @core.spmv(a, p) {
      Ok(value) => value
      Err(_) => return Err(@core.SparseError::NumericalBreakdown)
    }
    let pap = dot_product(p, ap)
    if !solver_is_finite(pap) || pap <= 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let alpha = rz / pap
    if !solver_is_finite(alpha) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for i = 0; i < n; i = i + 1 {
      x[i] = x[i] + alpha * p[i]
      r[i] = r[i] - alpha * ap[i]
    }
    residual_sq = dot_product(r, r)
    if !solver_is_finite(residual_sq) || residual_sq < 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    iter = iter + 1
    if residual_sq <= threshold {
      return Ok((x, iter))
    }

    match pcg_apply_preconditioner(preconditioner, r, n, z) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
    let rz_new = dot_product(r, z)
    if !solver_is_finite(rz_new) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if rz_new <= 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let beta = rz_new / rz
    if !solver_is_finite(beta) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for i = 0; i < n; i = i + 1 {
      p[i] = z[i] + beta * p[i]
    }
    rz = rz_new
  }

  Err(@core.SparseError::NotConverged)
}

///|
/// Solves `A x = b` with preconditioned CG using an explicit preconditioner
/// and structured errors. This is the preconditioned counterpart of
/// `pcg_solve_typed`; the legacy Jacobi-only entry points (`pcg_solve` and
/// `pcg_solve_typed`) are unchanged, and custom preconditioning is enabled
/// only by calling an explicit entry point such as this one,
/// `pcg_solve_preconditioned_with_iterations`, or
/// `PCGSolver::with_preconditioner`.
pub fn pcg_solve_typed_with_preconditioner(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
  preconditioner : &Preconditioner,
) -> Result[Array[Double], @core.SparseError] {
  match
    pcg_solve_preconditioned_with_iterations(
      a, b, tol, max_iter, preconditioner,
    ) {
    Ok((solution, _)) => Ok(solution)
    Err(error) => Err(error)
  }
}

///|
/// Per-iteration trace record delivered to additive solver callbacks.
///
/// Iteration `0` reports the initial residual before any Krylov step; later
/// records are the residual norm after each completed iteration. The relative
/// residual is `residual_norm / ||b||_2` (or `0.0` when `||b||_2 == 0`).
pub(all) struct SolverIteration {
  iteration : Int32
  residual_norm : Double
  relative_residual : Double
}

///|
fn solver_noop_iteration(_info : SolverIteration) -> Unit {

}

///|
fn pcg_emit_iteration(
  callback : (SolverIteration) -> Unit,
  iteration : Int32,
  residual_sq : Double,
  b_norm : Double,
) -> Unit {
  let residual_norm = residual_sq.sqrt()
  let relative_residual = if b_norm > 0.0 {
    residual_norm / b_norm
  } else {
    0.0
  }
  callback(SolverIteration::{ iteration, residual_norm, relative_residual, })
}

///|
fn pcg_solve_typed_with_iterations(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[(Array[Double], Int32), @core.SparseError] {
  pcg_solve_typed_core(a, b, tol, max_iter, solver_noop_iteration)
}

///|
/// Solves `A x = b` with Jacobi-preconditioned CG and delivers explicit
/// per-iteration residual records through `callback`.
///
/// This is an additive counterpart of `pcg_solve_typed`; the legacy entry
/// points and their default behavior are unchanged. The callback receives an
/// initial record at iteration `0` and one record after each completed
/// iteration, using the CG recursive residual `r_k` and relative residual
/// `||r_k||_2 / ||b||_2`, matching SciPy's residual trajectory convention
/// within recurrence/tolerance rounding.
pub fn pcg_solve_typed_with_callback(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
  callback : (SolverIteration) -> Unit,
) -> Result[Array[Double], @core.SparseError] {
  match pcg_solve_typed_core(a, b, tol, max_iter, callback) {
    Ok((solution, _)) => Ok(solution)
    Err(error) => Err(error)
  }
}
