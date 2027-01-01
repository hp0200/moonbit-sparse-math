///|
const EIGEN_RESIDUAL_BOUNDARY_NOTE : String = "Residual norms (||A x - lambda x||_2 for real pairs or projected Ritz residuals) are diagnostics only; they are not guaranteed eigenvalue or eigenvector error bounds, especially for defective or highly non-normal matrices."

///|
const EIGEN_RESIDUAL_UNAVAILABLE_NOTE : String = "No finite eigenpair residual data is available; no accuracy conclusion is claimed."

///|
/// Summary of explicit residual diagnostics for approximate eigenpairs.
///
/// `available` is false when no finite residual samples are available
/// (`status = "unavailable"` and the numeric fields are `None`). When
/// available, `min_residual_norm`, `max_residual_norm`, and
/// `mean_residual_norm` summarize the supplied residual norms, and
/// `converged_count` / `all_converged` reflect the per-pair convergence flags.
/// The residual values are diagnostic quantities, not guaranteed error bounds;
/// see `boundary_note`.
pub(all) struct EigenResidualSummary {
  available : Bool
  count : Int32
  converged_count : Int32
  all_converged : Bool
  min_residual_norm : Double?
  max_residual_norm : Double?
  mean_residual_norm : Double?
  status : String
  boundary_note : String
}

///|
/// Computes the explicit real eigenpair residual norm `||A x - lambda x||_2`.
///
/// The matrix must be a structurally valid, finite, square CSR matrix with
/// explicit `cols`; the eigenvector length must equal `n` and `lambda` /
/// eigenvector entries must be finite. Returns `Err(DimensionMismatch)` for
/// malformed, rectangular, or mismatched-length input and
/// `Err(NumericalBreakdown)` for non-finite values or a non-finite residual.
/// The empty `0x0` case returns `Ok(0.0)`.
pub fn eigenpair_residual_norm(
  a : @core.SparseMatrix[Double],
  eigenvalue : Double,
  eigenvector : Array[Double],
) -> Result[Double, @core.SparseError] {
  if !@core.csr_structure_valid(a) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let n = a.row_ptr.length() - 1
  if a.cols != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if eigenvector.length() != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in a.values {
    if !eigen_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  if !eigen_is_finite(eigenvalue) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  for value in eigenvector {
    if !eigen_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  let product = match @core.spmv(a, eigenvector) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let mut residual_norm = 0.0
  for index = 0; index < n; index = index + 1 {
    let difference = product[index] - eigenvalue * eigenvector[index]
    residual_norm = eigen_hypot(residual_norm, difference)
  }
  if !eigen_is_finite(residual_norm) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(residual_norm)
}

///|
fn eigen_residual_summary_from_samples(
  residuals : Array[Double],
  converged : Array[Bool],
) -> EigenResidualSummary {
  let count = residuals.length()
  if count == 0 {
    return EigenResidualSummary::{
      available: false,
      count: 0,
      converged_count: 0,
      all_converged: false,
      min_residual_norm: None,
      max_residual_norm: None,
      mean_residual_norm: None,
      status: "unavailable",
      boundary_note: EIGEN_RESIDUAL_BOUNDARY_NOTE,
    }
  }
  let mut finite = true
  let mut minimum = 0.0
  let mut maximum = 0.0
  let mut sum = 0.0
  let mut converged_count = 0
  for index = 0; index < count; index = index + 1 {
    let residual = residuals[index]
    if !eigen_is_finite(residual) || residual < 0.0 {
      finite = false
    } else {
      if index == 0 || residual < minimum {
        minimum = residual
      }
      if index == 0 || residual > maximum {
        maximum = residual
      }
      sum = sum + residual
    }
    if index < converged.length() && converged[index] {
      converged_count = converged_count + 1
    }
  }
  let mean = if finite { sum / count.to_double() } else { 0.0 }
  if !finite || !eigen_is_finite(mean) {
    return EigenResidualSummary::{
      available: false,
      count,
      converged_count: 0,
      all_converged: false,
      min_residual_norm: None,
      max_residual_norm: None,
      mean_residual_norm: None,
      status: "unavailable",
      boundary_note: EIGEN_RESIDUAL_UNAVAILABLE_NOTE,
    }
  }
  EigenResidualSummary::{
    available: true,
    count,
    converged_count,
    all_converged: converged_count == count,
    min_residual_norm: Some(minimum),
    max_residual_norm: Some(maximum),
    mean_residual_norm: Some(mean),
    status: "available",
    boundary_note: EIGEN_RESIDUAL_BOUNDARY_NOTE,
  }
}

///|
/// Summarizes explicit residual norms from Lanczos eigenpair reports.
///
/// Empty input or non-finite/negative residual samples produce an unavailable
/// summary (`available = false`, `status = "unavailable"`, numeric fields
/// `None`) instead of inventing an accuracy claim.
pub fn summarize_lanczos_residuals(
  pairs : Array[LanczosEigenpair],
) -> EigenResidualSummary {
  let residuals : Array[Double] = []
  let converged : Array[Bool] = []
  for pair in pairs {
    residuals.push(pair.residual_norm)
    converged.push(pair.converged)
  }
  eigen_residual_summary_from_samples(residuals, converged)
}

///|
/// Summarizes explicit projected Ritz residual norms from Arnoldi reports.
///
/// Empty input or non-finite/negative residual samples produce an unavailable
/// summary (`available = false`, `status = "unavailable"`, numeric fields
/// `None`). For non-symmetric matrices these residuals are Galerkin
/// diagnostics, not guaranteed eigenvalue error bounds.
pub fn summarize_arnoldi_residuals(
  reports : Array[ArnoldiRitzValue],
) -> EigenResidualSummary {
  let residuals : Array[Double] = []
  let converged : Array[Bool] = []
  for report in reports {
    residuals.push(report.residual_norm)
    converged.push(report.converged)
  }
  eigen_residual_summary_from_samples(residuals, converged)
}
