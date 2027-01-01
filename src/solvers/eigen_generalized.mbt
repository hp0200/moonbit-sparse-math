///|
/// Diagnostic report for the generalized symmetric eigenproblem
/// `A x = lambda M x` solved by Cholesky whitening and Lanczos.
pub(all) struct GeneralizedLanczosReport {
  method_used : String
  whitening : String
  pairs : Array[LanczosEigenpair]
  residual_summary : EigenResidualSummary
  converged : Bool
  failure_reason : String
  error : @core.SparseError?
  iterations : Int32
  boundary_note : String
}

///|
fn generalized_report_error(
  error : @core.SparseError,
) -> GeneralizedLanczosReport {
  GeneralizedLanczosReport::{
    method_used: "GeneralizedLanczos",
    whitening: "Cholesky",
    pairs: [],
    residual_summary: summarize_lanczos_residuals([]),
    converged: false,
    failure_reason: solver_report_error_reason(error),
    error: Some(error),
    iterations: 0,
    boundary_note: "No finite eigenpair residual data is available; no accuracy conclusion is claimed.",
  }
}

///|
fn generalized_report_from_pairs(
  k : Int32,
  pairs : Array[LanczosEigenpair],
  iterations : Int32,
) -> GeneralizedLanczosReport {
  let summary = summarize_lanczos_residuals(pairs)
  let mut all_converged = pairs.length() == k
  for pair in pairs {
    if !pair.converged {
      all_converged = false
    }
  }
  let error = if all_converged {
    None
  } else {
    Some(@core.SparseError::NotConverged)
  }
  GeneralizedLanczosReport::{
    method_used: "GeneralizedLanczos",
    whitening: "Cholesky",
    pairs,
    residual_summary: summary,
    converged: all_converged,
    failure_reason: if all_converged {
      "converged"
    } else {
      "not_converged"
    },
    error,
    iterations,
    boundary_note: summary.boundary_note,
  }
}

///|
fn generalized_validate_input(
  a : @core.SparseMatrix[Double],
  m : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
) -> Result[(Int32, Double, Double), @core.SparseError] {
  let (n, scale_a) = match eigen_operator_validate_square(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let (m_size, scale_m) = match eigen_operator_validate_square(m) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if m_size != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !@algebra.is_symmetric(a) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  match eigen_validate_parameters(n, k, max_iter, tol) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match @algebra.is_positive_definite_checked(m) {
    Ok(@algebra.PositiveDefiniteStatus::PositiveDefinite) => ()
    Ok(_) => return Err(@core.SparseError::NumericalBreakdown)
    Err(error) => return Err(error)
  }
  Ok((n, scale_a, scale_m))
}

///|
/// Runs Cholesky-whitened Lanczos for `A x = lambda M x` and returns a report.
///
/// `M` is validated with the three-valued `is_positive_definite_checked`
/// diagnostic; `NotPositiveDefinite` and `Undecidable` are both rejected with
/// `NumericalBreakdown`, while structural validation errors propagate. The
/// numeric Cholesky factor `L` of `M = L L^T` defines the symmetric operator
/// `C = L^{-1} A L^{-T}`. Lanczos is applied to `C` through triangular solves
/// and sparse matrix-vector products without forming a dense `C`; each Ritz
/// vector `y` is mapped back to `x = L^{-T} y` and checked with the explicit
/// generalized residual `||A x - lambda M x||_2`.
fn generalized_lanczos_run(
  a : @core.SparseMatrix[Double],
  m : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
  options : LanczosOptions,
  target : EigenvalueTarget,
  callback : (SolverIteration) -> Unit,
) -> Result[GeneralizedLanczosReport, @core.SparseError] {
  let (n, scale_a, scale_m) = match
    generalized_validate_input(a, m, k, max_iter, tol) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let factor = match numeric_cholesky(m) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let upper = @core.transpose(factor)
  let apply : (Array[Double]) -> Result[Array[Double], @core.SparseError] = vector => {
    let z = match triangular_backward_solve(upper, vector) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let product = match @core.spmv(a, z) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    triangular_forward_solve(factor, product)
  }
  let cycles = [0]
  let wrapped_callback : (SolverIteration) -> Unit = info => {
    cycles[0] = info.iteration
    callback(info)
  }
  let finalize : (Double, Array[Double]) -> Result[
    (Double, Array[Double], Double, Double),
    @core.SparseError,
  ] = (eigenvalue, working_vector) => {
    if !eigen_is_finite(eigenvalue) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let eigenvector = match triangular_backward_solve(upper, working_vector) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !eigen_normalize_in_place(eigenvector) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    eigen_canonicalize_direction(eigenvector)
    let ax = match @core.spmv(a, eigenvector) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let mx = match @core.spmv(m, eigenvector) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let mut squared = 0.0
    for index = 0; index < n; index = index + 1 {
      let difference = ax[index] - eigenvalue * mx[index]
      if !eigen_is_finite(difference) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      squared = squared + difference * difference
    }
    if !eigen_is_finite(squared) || squared < 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let residual_norm = squared.sqrt()
    let mut residual_scale = 1.0
    if scale_a > residual_scale {
      residual_scale = scale_a
    }
    let weighted_m = eigenvalue.abs() * scale_m
    if weighted_m > residual_scale {
      residual_scale = weighted_m
    }
    Ok((eigenvalue, eigenvector, residual_norm, residual_scale))
  }
  let pairs = match
    eigen_operator_lanczos_cycles(
      n,
      k,
      max_iter,
      tol,
      options.seed,
      apply,
      finalize,
      target,
      wrapped_callback,
    ) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(generalized_report_from_pairs(k, pairs, cycles[0]))
}

///|
/// Computes `k` eigenpairs of the generalized symmetric eigenproblem
/// `A x = lambda M x` with symmetric positive-definite `M`.
///
/// The default target is `LargestMagnitude`. The matrix `M` is validated using
/// the three-valued positive-definite diagnostic and factored by sparse
/// numeric Cholesky; therefore a non-symmetric, indefinite, singular, or
/// malformed `M` returns an explicit `Err` (`NumericalBreakdown` for a
/// validated non-SPD/singular matrix, validation errors for malformed input).
/// Each reported pair contains the generalized eigenvalue, the generalized
/// eigenvector `x`, and the explicit residual `||A x - lambda M x||_2`.
/// Returns `NotConverged` if any requested pair does not satisfy the residual
/// tolerance within the iteration budget.
pub fn generalized_lanczos_eigen(
  a : @core.SparseMatrix[Double],
  m : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
) -> Result[Array[(Double, Array[Double])], @core.SparseError] {
  let options = LanczosOptions::default()
  let report = match
    generalized_lanczos_run(
      a,
      m,
      k,
      max_iter,
      tol,
      options,
      EigenvalueTarget::LargestMagnitude,
      solver_noop_iteration,
    ) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if !report.converged {
    return Err(@core.SparseError::NotConverged)
  }
  let pairs : Array[(Double, Array[Double])] = []
  for pair in report.pairs {
    pairs.push((pair.eigenvalue, pair.eigenvector))
  }
  Ok(pairs)
}

///|
/// Generalized symmetric Lanczos returning per-pair residual reports.
///
/// `target` selects the ordering used to lock converged Ritz pairs.
/// `options` configures the deterministic seed and deflated cycles. Validation
/// or factorization errors return `Err`; a completed run with unconverged
/// pairs returns `Ok` reports carrying honest `converged = false` flags.
pub fn generalized_lanczos_eigen_with_options(
  a : @core.SparseMatrix[Double],
  m : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
  options : LanczosOptions,
  target : EigenvalueTarget,
) -> Result[Array[LanczosEigenpair], @core.SparseError] {
  let report = match
    generalized_lanczos_run(
      a, m, k, max_iter, tol, options, target, solver_noop_iteration,
    ) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(report.pairs)
}

///|
/// Generalized symmetric Lanczos with an additive per-cycle iteration
/// callback and per-pair residual reports.
pub fn generalized_lanczos_eigen_with_callback(
  a : @core.SparseMatrix[Double],
  m : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
  options : LanczosOptions,
  target : EigenvalueTarget,
  callback : (SolverIteration) -> Unit,
) -> Result[Array[LanczosEigenpair], @core.SparseError] {
  let report = match
    generalized_lanczos_run(a, m, k, max_iter, tol, options, target, callback) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(report.pairs)
}

///|
/// Generalized symmetric Lanczos diagnostic report with convergence code,
/// residual summary, and failure reason encoded in the report.
pub fn generalized_lanczos_eigen_with_report(
  a : @core.SparseMatrix[Double],
  m : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
  options : LanczosOptions,
  target : EigenvalueTarget,
) -> GeneralizedLanczosReport {
  match
    generalized_lanczos_run(
      a, m, k, max_iter, tol, options, target, solver_noop_iteration,
    ) {
    Ok(report) => report
    Err(error) => generalized_report_error(error)
  }
}

///|
/// Generalized symmetric Lanczos diagnostic report with an additive per-cycle
/// iteration callback.
pub fn generalized_lanczos_eigen_with_report_and_callback(
  a : @core.SparseMatrix[Double],
  m : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
  options : LanczosOptions,
  target : EigenvalueTarget,
  callback : (SolverIteration) -> Unit,
) -> GeneralizedLanczosReport {
  match
    generalized_lanczos_run(a, m, k, max_iter, tol, options, target, callback) {
    Ok(report) => report
    Err(error) => generalized_report_error(error)
  }
}
