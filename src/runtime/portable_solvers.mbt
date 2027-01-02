///|
/// Compatibility adapters exposing the existing public APIs through the A1
/// runtime layer without changing legacy call signatures or behavior.
pub fn adapter_spmv_csr(
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let backend = PortableScalarBackend::new()
  ComputeBackend::spmv(backend, csr, x)
}

///|
pub fn adapter_spmv_view(
  view : SparseMatrixView,
  x : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  view.spmv(x)
}

///|
pub fn adapter_spgemm_symbolic(
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[SpgemmSymbolicPattern, @core.SparseError] {
  let backend = PortableScalarBackend::new()
  ComputeBackend::spgemm_symbolic(backend, a, b)
}

///|
pub fn adapter_spgemm_numeric(
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  let backend = PortableScalarBackend::new()
  ComputeBackend::spgemm_numeric(backend, a, b)
}

///|
pub fn adapter_dot(
  x : Array[Double],
  y : Array[Double],
) -> Result[Double, @core.SparseError] {
  let backend = PortableScalarBackend::new()
  ComputeBackend::dot(backend, x, y)
}

///|
pub fn adapter_axpy(
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let backend = PortableScalarBackend::new()
  ComputeBackend::axpy(backend, alpha, x, y)
}

///|
pub fn adapter_norm2(x : Array[Double]) -> Result[Double, @core.SparseError] {
  let backend = PortableScalarBackend::new()
  ComputeBackend::norm2(backend, x)
}

///|
/// Legacy-compatible adapter delegating to `@solvers.pcg_solve_typed`.
pub fn adapter_pcg_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  @solvers.pcg_solve_typed(a, b, tol, max_iter)
}

///|
/// Legacy-compatible adapter delegating to `@solvers.gmres_solve`.
pub fn adapter_gmres_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  @solvers.gmres_solve(a, b, restart, tol, max_iter)
}

///|
/// Legacy-compatible adapter delegating to `@solvers.fgmres_solve`.
pub fn adapter_fgmres_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  @solvers.fgmres_solve(a, b, restart, tol, max_iter)
}

///|
/// Legacy-compatible adapter delegating to `@solvers.bicgstab_solve`.
pub fn adapter_bicgstab_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  @solvers.bicgstab_solve(a, b, tol, max_iter)
}

///|
fn portable_solver_validate(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Int32, @core.SparseError] {
  if !runtime_is_finite(tol) || tol <= 0.0 || max_iter <= 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  match runtime_validate_csr(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let n = a.row_ptr.length() - 1
  if n != a.cols {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if b.length() != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !runtime_vector_is_finite(b) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(n)
}

///|
fn portable_spmv_into(
  a : @core.SparseMatrix[Double],
  x : Array[Double],
  y : Array[Double],
) -> Result[Unit, @core.SparseError] {
  let n = a.row_ptr.length() - 1
  if x.length() < a.cols || y.length() < n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for row = 0; row < n; row = row + 1 {
    let mut sum = 0.0
    for position = a.row_ptr[row]
        position < a.row_ptr[row + 1]
        position = position + 1 {
      sum = sum + a.values[position] * x[a.col_indices[position]]
      if !runtime_is_finite(sum) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    y[row] = sum
  }
  Ok(())
}

///|
fn portable_dot(x : Array[Double], y : Array[Double]) -> Double {
  let mut sum = 0.0
  for index = 0; index < x.length(); index = index + 1 {
    sum = sum + x[index] * y[index]
  }
  sum
}

///|
fn portable_dot_n(x : Array[Double], y : Array[Double], n : Int32) -> Double {
  let mut sum = 0.0
  for index = 0; index < n; index = index + 1 {
    sum = sum + x[index] * y[index]
  }
  sum
}

///|
fn portable_norm(x : Array[Double]) -> Double {
  portable_dot(x, x).sqrt()
}

///|
fn portable_norm_n(x : Array[Double], n : Int32) -> Double {
  portable_dot_n(x, x, n).sqrt()
}

///|
/// Portable Jacobi-preconditioned conjugate gradient using `Workspace`
/// PCG scratch buffers (`r`, `z`, `p`, `Ap`) and a reusable inverse-diagonal
/// slot.  Intended as the A1 workspace-backed reference/adapter path; the
/// legacy public solvers remain unchanged.
pub fn portable_pcg_solve_with_workspace(
  workspace : Workspace,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  let n = match portable_solver_validate(a, b, tol, max_iter) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let ws = match workspace.prepare_pcg(n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let inv_diag = match workspace.temp_doubles("pcg.inv_diag", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  for row = 0; row < n; row = row + 1 {
    let mut diagonal = 0.0
    let mut found = false
    for position = a.row_ptr[row]
        position < a.row_ptr[row + 1]
        position = position + 1 {
      if a.col_indices[position] == row {
        diagonal = a.values[position]
        found = true
      }
    }
    if !found || diagonal == 0.0 || !runtime_is_finite(diagonal) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    inv_diag[row] = 1.0 / diagonal
  }
  let x = Array::make(n, 0.0)
  let r = ws.r
  let z = ws.z
  let p = ws.p
  let ap = ws.ap
  for index = 0; index < n; index = index + 1 {
    r[index] = b[index]
    z[index] = inv_diag[index] * r[index]
    p[index] = z[index]
  }
  let b_norm_sq = portable_dot_n(b, b, n)
  let scale = if b_norm_sq > 1.0 { b_norm_sq } else { 1.0 }
  let threshold = tol * tol * scale
  let mut residual_sq = portable_dot_n(r, r, n)
  if residual_sq <= threshold {
    return Ok(x)
  }
  let mut rz = portable_dot_n(r, z, n)
  if !runtime_is_finite(rz) || rz <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut iteration = 0
  while iteration < max_iter {
    match portable_spmv_into(a, p, ap) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
    let pap = portable_dot_n(p, ap, n)
    if !runtime_is_finite(pap) || pap <= 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let alpha = rz / pap
    if !runtime_is_finite(alpha) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for index = 0; index < n; index = index + 1 {
      x[index] = x[index] + alpha * p[index]
      r[index] = r[index] - alpha * ap[index]
      if !runtime_is_finite(x[index]) || !runtime_is_finite(r[index]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    residual_sq = portable_dot_n(r, r, n)
    iteration = iteration + 1
    if residual_sq <= threshold {
      return Ok(x)
    }
    for index = 0; index < n; index = index + 1 {
      z[index] = inv_diag[index] * r[index]
    }
    let rz_new = portable_dot_n(r, z, n)
    if !runtime_is_finite(rz_new) || rz_new <= 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let beta = rz_new / rz
    for index = 0; index < n; index = index + 1 {
      p[index] = z[index] + beta * p[index]
    }
    rz = rz_new
  }
  Err(@core.SparseError::NotConverged)
}

///|
/// Portable BiCGSTAB using `Workspace` BiCGSTAB scratch vectors.  Legacy
/// `@solvers.bicgstab_solve` remains available through `adapter_bicgstab_solve`.
pub fn portable_bicgstab_solve_with_workspace(
  workspace : Workspace,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  let n = match portable_solver_validate(a, b, tol, max_iter) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let ws = match workspace.prepare_bicgstab(n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let x = Array::make(n, 0.0)
  let r = ws.r
  let r_hat = ws.r_hat
  let p = ws.p
  let v = ws.v
  let s = ws.s
  let t = ws.t
  for index = 0; index < n; index = index + 1 {
    r[index] = b[index]
    r_hat[index] = b[index]
    p[index] = 0.0
    v[index] = 0.0
  }
  let b_norm = portable_norm_n(b, n)
  let threshold = tol * (if b_norm > 1.0 { b_norm } else { 1.0 })
  if portable_norm_n(r, n) <= threshold {
    return Ok(x)
  }
  let mut rho_prev = 1.0
  let mut alpha_prev = 1.0
  let mut omega_prev = 1.0
  let mut iteration = 0
  while iteration < max_iter {
    let rho = portable_dot_n(r_hat, r, n)
    if !runtime_is_finite(rho) || rho.abs() <= 1.0e-300 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if iteration == 0 {
      for index = 0; index < n; index = index + 1 {
        p[index] = r[index]
      }
    } else {
      if !runtime_is_finite(omega_prev) || omega_prev.abs() <= 1.0e-300 {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      let beta = rho / rho_prev * (alpha_prev / omega_prev)
      if !runtime_is_finite(beta) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      for index = 0; index < n; index = index + 1 {
        p[index] = r[index] + beta * (p[index] - omega_prev * v[index])
        if !runtime_is_finite(p[index]) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
      }
    }
    match portable_spmv_into(a, p, v) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
    let denominator = portable_dot_n(r_hat, v, n)
    if !runtime_is_finite(denominator) || denominator.abs() <= 1.0e-300 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let alpha = rho / denominator
    if !runtime_is_finite(alpha) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for index = 0; index < n; index = index + 1 {
      s[index] = r[index] - alpha * v[index]
      if !runtime_is_finite(s[index]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    if portable_norm_n(s, n) <= threshold {
      for index = 0; index < n; index = index + 1 {
        x[index] = x[index] + alpha * p[index]
      }
      return Ok(x)
    }
    match portable_spmv_into(a, s, t) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
    let tt = portable_dot_n(t, t, n)
    if !runtime_is_finite(tt) || tt.abs() <= 1.0e-300 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let omega = portable_dot_n(t, s, n) / tt
    if !runtime_is_finite(omega) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for index = 0; index < n; index = index + 1 {
      x[index] = x[index] + alpha * p[index] + omega * s[index]
      r[index] = s[index] - omega * t[index]
      if !runtime_is_finite(x[index]) || !runtime_is_finite(r[index]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    iteration = iteration + 1
    if portable_norm_n(r, n) <= threshold {
      return Ok(x)
    }
    rho_prev = rho
    alpha_prev = alpha
    omega_prev = omega
  }
  Err(@core.SparseError::NotConverged)
}

///|
fn portable_gmres_apply_givens(
  a : Double,
  b : Double,
  cs : Double,
  sn : Double,
) -> (Double, Double) {
  (cs * a + sn * b, -sn * a + cs * b)
}

///|
fn portable_gmres_impl(
  workspace : Workspace,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  flexible : Bool,
  apply_z : (Int32, Array[Double]) -> Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  if restart <= 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let n = match portable_solver_validate(a, b, tol, max_iter) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if n == 0 {
    return Ok([])
  }
  let ws = match workspace.prepare_fgmres(n, restart) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let m = if restart < n { restart } else { n }
  let x = Array::make(n, 0.0)
  let b_norm = portable_norm(b)
  let threshold = tol * (if b_norm > 1.0 { b_norm } else { 1.0 })
  let basis = ws.basis
  let z_basis = ws.z_basis
  let w = ws.w
  let residual = ws.r
  let h : Array[Double] = Array::make((m + 1) * m, 0.0)
  let cs = Array::make(m, 0.0)
  let sn = Array::make(m, 0.0)
  let g = Array::make(m + 1, 0.0)
  let y = Array::make(m, 0.0)
  let step_vec = match workspace.temp_doubles("gmres.step_vec", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let mut total_iterations = 0
  while total_iterations < max_iter {
    match portable_spmv_into(a, x, w) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
    let mut beta_sq = 0.0
    for index = 0; index < n; index = index + 1 {
      residual[index] = b[index] - w[index]
      if !runtime_is_finite(residual[index]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      beta_sq = beta_sq + residual[index] * residual[index]
    }
    let beta = beta_sq.sqrt()
    if beta <= threshold {
      return Ok(x)
    }
    for index = 0; index < n; index = index + 1 {
      basis[index] = residual[index] / beta
    }
    for index = 0; index < h.length(); index = index + 1 {
      h[index] = 0.0
    }
    for index = 0; index < m; index = index + 1 {
      cs[index] = 0.0
      sn[index] = 0.0
    }
    for index = 0; index <= m; index = index + 1 {
      g[index] = 0.0
    }
    g[0] = beta
    let mut used = 0
    let mut converged = false
    let mut inner = 0
    while inner < m && total_iterations < max_iter {
      let v_offset = inner * n
      if flexible {
        for index = 0; index < n; index = index + 1 {
          step_vec[index] = basis[v_offset + index]
        }
        let z = apply_z(total_iterations, step_vec)
        if z.length() < n {
          return Err(@core.SparseError::DimensionMismatch)
        }
        for index = 0; index < n; index = index + 1 {
          z_basis[v_offset + index] = z[index]
        }
        match portable_spmv_into(a, z, w) {
          Ok(_) => ()
          Err(error) => return Err(error)
        }
      } else {
        for index = 0; index < n; index = index + 1 {
          step_vec[index] = basis[v_offset + index]
        }
        match portable_spmv_into(a, step_vec, w) {
          Ok(_) => ()
          Err(error) => return Err(error)
        }
      }
      for row = 0; row <= inner; row = row + 1 {
        let row_offset = row * n
        let mut dot = 0.0
        for index = 0; index < n; index = index + 1 {
          dot = dot + basis[row_offset + index] * w[index]
        }
        h[row * m + inner] = dot
        for index = 0; index < n; index = index + 1 {
          w[index] = w[index] - dot * basis[row_offset + index]
        }
      }
      let mut norm_w_sq = 0.0
      for index = 0; index < n; index = index + 1 {
        if !runtime_is_finite(w[index]) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        norm_w_sq = norm_w_sq + w[index] * w[index]
      }
      let norm_w = norm_w_sq.sqrt()
      h[(inner + 1) * m + inner] = norm_w
      if norm_w > 1.0e-30 {
        let next_offset = (inner + 1) * n
        for index = 0; index < n; index = index + 1 {
          basis[next_offset + index] = w[index] / norm_w
        }
      }
      for row = 0; row < inner; row = row + 1 {
        let upper = h[row * m + inner]
        let lower = h[(row + 1) * m + inner]
        let (rotated_upper, rotated_lower) = portable_gmres_apply_givens(
          upper,
          lower,
          cs[row],
          sn[row],
        )
        h[row * m + inner] = rotated_upper
        h[(row + 1) * m + inner] = rotated_lower
      }
      let diagonal = h[inner * m + inner]
      let subdiagonal = h[(inner + 1) * m + inner]
      let denom = (diagonal * diagonal + subdiagonal * subdiagonal).sqrt()
      if denom <= 1.0e-30 {
        cs[inner] = 1.0
        sn[inner] = 0.0
      } else {
        cs[inner] = diagonal / denom
        sn[inner] = subdiagonal / denom
      }
      let (rotated_diag, rotated_sub) = portable_gmres_apply_givens(
        diagonal,
        subdiagonal,
        cs[inner],
        sn[inner],
      )
      h[inner * m + inner] = rotated_diag
      h[(inner + 1) * m + inner] = 0.0
      let (rotated_g0, rotated_g1) = portable_gmres_apply_givens(
        g[inner],
        g[inner + 1],
        cs[inner],
        sn[inner],
      )
      g[inner] = rotated_g0
      g[inner + 1] = rotated_g1
      let _ = rotated_sub
      used = inner + 1
      total_iterations = total_iterations + 1
      inner = inner + 1
      if g[inner].abs() <= threshold || norm_w <= 1.0e-30 {
        converged = true
        break
      }
    }
    for index = 0; index < used; index = index + 1 {
      y[index] = 0.0
    }
    let mut row = used - 1
    while row >= 0 {
      let mut sum = g[row]
      for col = row + 1; col < used; col = col + 1 {
        sum = sum - h[row * m + col] * y[col]
      }
      let diagonal = h[row * m + row]
      if !runtime_is_finite(diagonal) || diagonal.abs() <= 1.0e-30 {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      y[row] = sum / diagonal
      row = row - 1
    }
    for i = 0; i < used; i = i + 1 {
      let coefficient = y[i]
      let offset = i * n
      if flexible {
        for index = 0; index < n; index = index + 1 {
          x[index] = x[index] + coefficient * z_basis[offset + index]
        }
      } else {
        for index = 0; index < n; index = index + 1 {
          x[index] = x[index] + coefficient * basis[offset + index]
        }
      }
      for index = 0; index < n; index = index + 1 {
        if !runtime_is_finite(x[index]) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
      }
    }
    if converged {
      return Ok(x)
    }
  }
  Err(@core.SparseError::NotConverged)
}

///|
/// Restarted GMRES using `Workspace` FGMRES basis/vector scratch buffers
/// (`basis`, `w`, `r`; `z_basis` reserved by the shared preparation helper).
pub fn portable_gmres_solve_with_workspace(
  workspace : Workspace,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  portable_gmres_impl(workspace, a, b, restart, tol, max_iter, false, (
    _step,
    _v,
  ) => [])
}

///|
/// Flexible GMRES(m) using `Workspace` basis + preconditioned basis buffers
/// and a caller-supplied per-step preconditioner callback.
pub fn portable_fgmres_solve_with_workspace(
  workspace : Workspace,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  apply_z : (Int32, Array[Double]) -> Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  portable_gmres_impl(workspace, a, b, restart, tol, max_iter, true, apply_z)
}
