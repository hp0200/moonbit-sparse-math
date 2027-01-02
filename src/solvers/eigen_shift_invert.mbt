///|
/// Factorization strategy used internally by shift-and-invert Lanczos.
#derive(Eq, Debug)
pub(all) enum ShiftInvertSolver {
  SparseLU
  Cholesky
  LDLT
}

///|
fn shift_invert_solver_name(solver : ShiftInvertSolver) -> String {
  match solver {
    ShiftInvertSolver::SparseLU => "SparseLU"
    ShiftInvertSolver::Cholesky => "Cholesky"
    ShiftInvertSolver::LDLT => "LDLT"
  }
}

///|
/// Diagnostic report for shift-and-invert Lanczos.
///
/// `pairs` contains up to `k` eigenpairs ordered by decreasing magnitude of
/// the inverted operator `(A - sigma I)^{-1}`, i.e. by increasing distance
/// from `sigma`. `error` and `failure_reason` use the same failure taxonomy as
/// `IterativeSolverReport`: `"converged"`, `"dimension_mismatch"`,
/// `"numerical_breakdown"`, `"not_converged"`, or `"structural_singular"`.
/// Residual norms are explicit diagnostics and not guaranteed eigenvalue
/// error bounds.
pub(all) struct ShiftInvertLanczosReport {
  method_used : String
  sigma : Double
  solver_name : String
  pairs : Array[LanczosEigenpair]
  residual_summary : EigenResidualSummary
  converged : Bool
  failure_reason : String
  error : @core.SparseError?
  iterations : Int32
  boundary_note : String
}

///|
fn shift_invert_report_error(
  sigma : Double,
  solver_name : String,
  error : @core.SparseError,
) -> ShiftInvertLanczosReport {
  ShiftInvertLanczosReport::{
    method_used: "ShiftInvertLanczos",
    sigma,
    solver_name,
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
fn shift_invert_report_from_pairs(
  sigma : Double,
  solver_name : String,
  k : Int32,
  pairs : Array[LanczosEigenpair],
  iterations : Int32,
) -> ShiftInvertLanczosReport {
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
  let failure_reason = if all_converged { "converged" } else { "not_converged" }
  ShiftInvertLanczosReport::{
    method_used: "ShiftInvertLanczos",
    sigma,
    solver_name,
    pairs,
    residual_summary: summary,
    converged: all_converged,
    failure_reason,
    error,
    iterations,
    boundary_note: summary.boundary_note,
  }
}

///|
fn shift_invert_validate_input(
  a : @core.SparseMatrix[Double],
  sigma : Double,
  k : Int32,
  max_iter : Int32,
  tol : Double,
) -> Result[(Int32, Double), @core.SparseError] {
  let (n, matrix_scale) = match eigen_operator_validate_square(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if !eigen_is_finite(sigma) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if !@algebra.is_symmetric(a) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  match eigen_validate_parameters(n, k, max_iter, tol) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  Ok((n, matrix_scale))
}

///|
fn shift_invert_run_with_apply(
  a : @core.SparseMatrix[Double],
  sigma : Double,
  k : Int32,
  max_iter : Int32,
  tol : Double,
  options : LanczosOptions,
  solver_name : String,
  apply : (Array[Double]) -> Result[Array[Double], @core.SparseError],
  callback : (SolverIteration) -> Unit,
) -> Result[ShiftInvertLanczosReport, @core.SparseError] {
  let (n, matrix_scale) = match
    shift_invert_validate_input(a, sigma, k, max_iter, tol) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let cycles = [0]
  let wrapped_callback : (SolverIteration) -> Unit = info => {
    cycles[0] = info.iteration
    callback(info)
  }
  let finalize : (Double, Array[Double]) -> Result[
    (Double, Array[Double], Double, Double),
    @core.SparseError,
  ] = (inverted_value, vector) => {
    if !eigen_is_finite(inverted_value) || inverted_value == 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let eigenvalue = sigma + 1.0 / inverted_value
    if !eigen_is_finite(eigenvalue) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let eigenvector = vector.copy()
    eigen_canonicalize_direction(eigenvector)
    let residual_norm = match
      eigen_pair_residual_norm(a, eigenvalue, eigenvector) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let mut residual_scale = 1.0
    if matrix_scale > residual_scale {
      residual_scale = matrix_scale
    }
    let abs_eigenvalue = eigenvalue.abs()
    if abs_eigenvalue > residual_scale {
      residual_scale = abs_eigenvalue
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
      EigenvalueTarget::LargestMagnitude,
      wrapped_callback,
    ) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(shift_invert_report_from_pairs(sigma, solver_name, k, pairs, cycles[0]))
}

///|
fn shift_invert_with_method_apply(
  a : @core.SparseMatrix[Double],
  sigma : Double,
  k : Int32,
  max_iter : Int32,
  tol : Double,
  solver_kind : ShiftInvertSolver,
  options : LanczosOptions,
  callback : (SolverIteration) -> Unit,
) -> Result[ShiftInvertLanczosReport, @core.SparseError] {
  let (n, _matrix_scale) = match
    shift_invert_validate_input(a, sigma, k, max_iter, tol) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let shifted = match eigen_shift_matrix(a, sigma, n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  match solver_kind {
    ShiftInvertSolver::SparseLU =>
      match sparse_lu_factor(shifted) {
        Ok(factors) =>
          shift_invert_run_with_apply(
            a,
            sigma,
            k,
            max_iter,
            tol,
            options,
            shift_invert_solver_name(solver_kind),
            vector => factors.solve(vector),
            callback,
          )
        Err(error) => Err(error)
      }
    ShiftInvertSolver::Cholesky =>
      match numeric_cholesky(shifted) {
        Ok(factor) =>
          shift_invert_run_with_apply(
            a,
            sigma,
            k,
            max_iter,
            tol,
            options,
            shift_invert_solver_name(solver_kind),
            vector => cholesky_solve_with_factor_sized(n, factor, vector),
            callback,
          )
        Err(error) => Err(error)
      }
    ShiftInvertSolver::LDLT =>
      match ldlt_factor(shifted) {
        Ok(factors) =>
          shift_invert_run_with_apply(
            a,
            sigma,
            k,
            max_iter,
            tol,
            options,
            shift_invert_solver_name(solver_kind),
            vector => factors.solve(vector),
            callback,
          )
        Err(error) => Err(error)
      }
  }
}

///|
/// Computes `k` eigenpairs of a real symmetric sparse matrix nearest to the
/// finite shift `sigma` using shift-and-invert Lanczos.
///
/// The shifted matrix `A - sigma I` is factored once with sparse LU, and each
/// Lanczos step solves a linear system with the reusable factors. Eigenvalues
/// closest to `sigma` correspond to the largest-magnitude eigenvalues of
/// `(A - sigma I)^{-1}`; the returned values are mapped back to `A` and
/// checked with explicit residuals `||A x - lambda x||_2`. The default solver
/// is sparse LU; see `shift_invert_lanczos_eigen_with_options` for Cholesky,
/// LDL^T, or for inspecting unconverged pairs.
///
/// Non-symmetric `a` or non-finite `sigma` returns `NumericalBreakdown`;
/// malformed or rectangular input returns `DimensionMismatch`; factor failure
/// (including a singular shift `A - sigma I`) propagates the factorization
/// `SparseError` (typically `NumericalBreakdown`); failure to satisfy the
/// residual tolerance returns `NotConverged`.
pub fn shift_invert_lanczos_eigen(
  a : @core.SparseMatrix[Double],
  sigma : Double,
  k : Int32,
  max_iter : Int32,
  tol : Double,
) -> Result[Array[(Double, Array[Double])], @core.SparseError] {
  let options = LanczosOptions::default()
  let report = match
    shift_invert_with_method_apply(
      a,
      sigma,
      k,
      max_iter,
      tol,
      ShiftInvertSolver::SparseLU,
      options,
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
/// Shift-and-invert Lanczos returning per-pair reports with convergence flags.
///
/// This selected-factorization variant supports sparse LU, Cholesky (when
/// `A - sigma I` is symmetric positive definite), and LDL^T (symmetric
/// indefinite). Validation and factorization errors are returned as `Err`;
/// a completed run with residual tolerance failures is returned as `Ok`
/// reports whose `converged` flags are false.
pub fn shift_invert_lanczos_eigen_with_options(
  a : @core.SparseMatrix[Double],
  sigma : Double,
  k : Int32,
  max_iter : Int32,
  tol : Double,
  solver_kind : ShiftInvertSolver,
  options : LanczosOptions,
) -> Result[Array[LanczosEigenpair], @core.SparseError] {
  let report = match
    shift_invert_with_method_apply(
      a, sigma, k, max_iter, tol, solver_kind, options, solver_noop_iteration,
    ) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(report.pairs)
}

///|
/// Shift-and-invert Lanczos with an explicit solve callback.
///
/// `solve` must solve `(A - sigma I) y = b`; it is called once per Lanczos
/// step and may reuse an external factorization. Any `Err` returned by
/// `solve` aborts the run with that `SparseError`. `callback` receives one
/// `SolverIteration` record per cycle with the current Ritz residual.
pub fn shift_invert_lanczos_eigen_with_callback(
  a : @core.SparseMatrix[Double],
  sigma : Double,
  k : Int32,
  max_iter : Int32,
  tol : Double,
  solve : (Array[Double]) -> Result[Array[Double], @core.SparseError],
  callback : (SolverIteration) -> Unit,
  options : LanczosOptions,
) -> Result[Array[LanczosEigenpair], @core.SparseError] {
  let report = match
    shift_invert_run_with_apply(
      a, sigma, k, max_iter, tol, options, "Callback", solve, callback,
    ) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(report.pairs)
}

///|
/// Shift-and-invert Lanczos diagnostic report with a selected factorization.
///
/// Errors during validation or factorization are encoded in the returned
/// report (`error = Some(...)`, `converged = false`) rather than raised. The
/// iteration callback is a no-op; use
/// `shift_invert_lanczos_eigen_with_report_and_callback` to observe cycles.
pub fn shift_invert_lanczos_eigen_with_report(
  a : @core.SparseMatrix[Double],
  sigma : Double,
  k : Int32,
  max_iter : Int32,
  tol : Double,
  solver_kind : ShiftInvertSolver,
  options : LanczosOptions,
) -> ShiftInvertLanczosReport {
  let solver_name = shift_invert_solver_name(solver_kind)
  match
    shift_invert_with_method_apply(
      a, sigma, k, max_iter, tol, solver_kind, options, solver_noop_iteration,
    ) {
    Ok(report) => report
    Err(error) => shift_invert_report_error(sigma, solver_name, error)
  }
}

///|
/// Shift-and-invert Lanczos diagnostic report with factorization selection and
/// an additive per-cycle iteration callback.
pub fn shift_invert_lanczos_eigen_with_report_and_callback(
  a : @core.SparseMatrix[Double],
  sigma : Double,
  k : Int32,
  max_iter : Int32,
  tol : Double,
  solver_kind : ShiftInvertSolver,
  options : LanczosOptions,
  callback : (SolverIteration) -> Unit,
) -> ShiftInvertLanczosReport {
  let solver_name = shift_invert_solver_name(solver_kind)
  match
    shift_invert_with_method_apply(
      a, sigma, k, max_iter, tol, solver_kind, options, callback,
    ) {
    Ok(report) => report
    Err(error) => shift_invert_report_error(sigma, solver_name, error)
  }
}

///|
/// Shift-and-invert Lanczos diagnostic report with an explicit solve callback
/// and per-cycle iteration callback.
pub fn shift_invert_lanczos_eigen_with_callback_report(
  a : @core.SparseMatrix[Double],
  sigma : Double,
  k : Int32,
  max_iter : Int32,
  tol : Double,
  solve : (Array[Double]) -> Result[Array[Double], @core.SparseError],
  options : LanczosOptions,
  callback : (SolverIteration) -> Unit,
) -> ShiftInvertLanczosReport {
  match
    shift_invert_run_with_apply(
      a, sigma, k, max_iter, tol, options, "Callback", solve, callback,
    ) {
    Ok(report) => report
    Err(error) => shift_invert_report_error(sigma, "Callback", error)
  }
}
