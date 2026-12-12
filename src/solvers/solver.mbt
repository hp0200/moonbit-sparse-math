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
  let n = b.length()
  let rows = a.row_ptr.length() - 1
  if n == 0 || n != rows {
    return Err("Matrix is singular or dimension mismatch")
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
