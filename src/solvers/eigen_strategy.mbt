///|
/// Target used to rank approximate eigenvalues before selecting `k` pairs.
///
/// `LargestAlgebraic` / `SmallestAlgebraic` compare the real eigenvalue for
/// Lanczos or the real part of a Ritz value for Arnoldi. `LargestMagnitude` /
/// `SmallestMagnitude` compare the modulus (`|lambda|` for real values and
/// `hypot(real, imag)` for complex Ritz values). Ties keep the earlier input
/// position, so selection is deterministic.
#derive(Eq, Debug)
pub(all) enum EigenvalueTarget {
  LargestAlgebraic
  SmallestAlgebraic
  LargestMagnitude
  SmallestMagnitude
}

///|
fn eigen_select_validate_k(
  available : Int32,
  k : Int32,
) -> Result[Unit, @core.SparseError] {
  if k <= 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if k > available {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(())
}

///|
fn eigen_lanczos_value_better(
  candidate : Double,
  current : Double,
  target : EigenvalueTarget,
) -> Bool {
  match target {
    EigenvalueTarget::LargestAlgebraic => candidate > current
    EigenvalueTarget::SmallestAlgebraic => candidate < current
    EigenvalueTarget::LargestMagnitude => candidate.abs() > current.abs()
    EigenvalueTarget::SmallestMagnitude => candidate.abs() < current.abs()
  }
}

///|
fn eigen_ritz_value_better(
  candidate : @algebra.Complex,
  current : @algebra.Complex,
  target : EigenvalueTarget,
) -> Bool {
  match target {
    EigenvalueTarget::LargestAlgebraic => candidate.real > current.real
    EigenvalueTarget::SmallestAlgebraic => candidate.real < current.real
    EigenvalueTarget::LargestMagnitude =>
      eigen_complex_modulus(candidate) > eigen_complex_modulus(current)
    EigenvalueTarget::SmallestMagnitude =>
      eigen_complex_modulus(candidate) < eigen_complex_modulus(current)
  }
}

///|
/// Selects `k` Lanczos eigenpairs from an existing report array according to
/// `target`.
///
/// Returns `Err(NumericalBreakdown)` for `k <= 0` or non-finite eigenvalues,
/// and `Err(DimensionMismatch)` when `k` exceeds the number of available
/// reports.
pub fn select_lanczos_eigenpairs(
  pairs : Array[LanczosEigenpair],
  k : Int32,
  target : EigenvalueTarget,
) -> Result[Array[LanczosEigenpair], @core.SparseError] {
  match eigen_select_validate_k(pairs.length(), k) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  for pair in pairs {
    if !eigen_is_finite(pair.eigenvalue) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  let used = Array::make(pairs.length(), false)
  let selected : Array[LanczosEigenpair] = []
  for _position = 0; _position < k; _position = _position + 1 {
    let mut best : Int32 = -1
    for index = 0; index < pairs.length(); index = index + 1 {
      if used[index] {
        continue
      }
      if best < 0 ||
        eigen_lanczos_value_better(
          pairs[index].eigenvalue,
          pairs[best].eigenvalue,
          target,
        ) {
        best = index
      }
    }
    if best < 0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    used[best] = true
    selected.push(pairs[best])
  }
  Ok(selected)
}

///|
/// Selects `k` Arnoldi Ritz values from an existing report array according to
/// `target`.
///
/// Algebraic targets use the Ritz value real part. Returns
/// `Err(NumericalBreakdown)` for `k <= 0` or non-finite Ritz values, and
/// `Err(DimensionMismatch)` when `k` exceeds the number of available reports.
pub fn select_arnoldi_ritz_values(
  values : Array[ArnoldiRitzValue],
  k : Int32,
  target : EigenvalueTarget,
) -> Result[Array[ArnoldiRitzValue], @core.SparseError] {
  match eigen_select_validate_k(values.length(), k) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  for report in values {
    if !eigen_complex_is_finite(report.value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  let used = Array::make(values.length(), false)
  let selected : Array[ArnoldiRitzValue] = []
  for _position = 0; _position < k; _position = _position + 1 {
    let mut best : Int32 = -1
    for index = 0; index < values.length(); index = index + 1 {
      if used[index] {
        continue
      }
      if best < 0 ||
        eigen_ritz_value_better(values[index].value, values[best].value, target) {
        best = index
      }
    }
    if best < 0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    used[best] = true
    selected.push(values[best])
  }
  Ok(selected)
}

///|
/// Computes symmetric Lanczos eigenpairs and selects `k` of them according to
/// `target`.
///
/// The underlying Lanczos solver first computes the full projected spectrum
/// (requesting `n` pairs) so that targets such as `SmallestAlgebraic` are not
/// limited to the magnitude-ordered subset. `max_iter` is passed through to
/// the solver; when it is smaller than `n`, full-spectrum extraction can
/// return `Err(NotConverged)`. The returned reports keep the explicit
/// residual and convergence flags from `lanczos_eigen_with_options`.
///
/// Validation follows the existing Lanczos API: non-symmetric input returns
/// `Err(NumericalBreakdown)`, `k <= 0` or invalid tolerance/iteration budget
/// returns `Err(NumericalBreakdown)`, and `k > n` or empty input returns
/// `Err(DimensionMismatch)`.
pub fn lanczos_eigen_selected_with_options(
  a : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
  target : EigenvalueTarget,
  options : LanczosOptions,
) -> Result[Array[LanczosEigenpair], @core.SparseError] {
  let (n, _matrix_scale) = match eigen_validate(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  match eigen_validate_parameters(n, k, max_iter, tol) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  if !@algebra.is_symmetric(a) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let full = match lanczos_eigen_with_options(a, n, max_iter, tol, options) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  select_lanczos_eigenpairs(full, k, target)
}

///|
/// Computes symmetric Lanczos eigenpairs with default options and selects `k`
/// according to `target`.
pub fn lanczos_eigen_selected(
  a : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
  target : EigenvalueTarget,
) -> Result[Array[LanczosEigenpair], @core.SparseError] {
  lanczos_eigen_selected_with_options(
    a,
    k,
    max_iter,
    tol,
    target,
    LanczosOptions::default(),
  )
}

///|
/// Computes Arnoldi Ritz values and selects `k` of them according to `target`.
///
/// The Arnoldi solver is first run with `k = n` to obtain the full projected
/// spectrum. If the Krylov basis terminates before `n` (for example a
/// defective or repeated-eigenvalue matrix whose minimal polynomial is smaller
/// than `n`), the underlying solver returns `Err(NotConverged)`; this is an
/// explicit boundary rather than an accuracy claim.
///
/// Validation follows `arnoldi_eigen_with_residuals`: `k <= 0` or invalid
/// tolerance/iteration budget returns `Err(NumericalBreakdown)`, while
/// `k > n`, empty input, or malformed shape returns `Err(DimensionMismatch)`.
pub fn arnoldi_eigen_selected_with_residuals(
  a : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
  target : EigenvalueTarget,
) -> Result[Array[ArnoldiRitzValue], @core.SparseError] {
  let (n, _matrix_scale) = match eigen_validate(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  match eigen_validate_parameters(n, k, max_iter, tol) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let full = match eigen_arnoldi_with_reports(a, n, max_iter, tol) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  select_arnoldi_ritz_values(full, k, target)
}

///|
/// Computes selected Arnoldi Ritz values according to `target`, requiring
/// every selected Ritz value to satisfy the explicit residual criterion.
pub fn arnoldi_eigen_selected(
  a : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
  target : EigenvalueTarget,
) -> Result[Array[@algebra.Complex], @core.SparseError] {
  let reports = match
    arnoldi_eigen_selected_with_residuals(a, k, max_iter, tol, target) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let values : Array[@algebra.Complex] = []
  for report in reports {
    if !report.converged {
      return Err(@core.SparseError::NotConverged)
    }
    values.push(report.value)
  }
  Ok(values)
}
