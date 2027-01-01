///|
/// Aggregated numerical health report for a sparse matrix.
///
/// The report combines symmetry, the conservative three-valued positive
/// definiteness classification (`PositiveDefinite` / `NotPositiveDefinite` /
/// `Undecidable`), strict row diagonal dominance, an optional 2-norm condition
/// number estimate, structural rank, and a conservative singularity/risk
/// label. `Undecidable` is preserved as its own label and is never reported as
/// a positive definiteness conclusion.
pub(all) struct NumericalHealthReport {
  rows : Int32
  cols : Int32
  square : Bool
  symmetric : Bool
  positive_definite_status : @algebra.PositiveDefiniteStatus
  positive_definite_label : String
  diagonally_dominant : Bool
  condition_number_estimate : Double?
  conditioning : String
  structural_rank : Int32
  structurally_singular : Bool
  singularity_risk : String
  notes : Array[String]
}

///|
fn health_positive_definite_label(
  status : @algebra.PositiveDefiniteStatus,
) -> String {
  match status {
    @algebra.PositiveDefiniteStatus::PositiveDefinite => "positive_definite"
    @algebra.PositiveDefiniteStatus::NotPositiveDefinite =>
      "not_positive_definite"
    @algebra.PositiveDefiniteStatus::Undecidable => "undecidable"
  }
}

///|
/// Builds a numerical health report from existing diagnostic primitives.
///
/// Malformed CSR storage returns `Err(DimensionMismatch)` and non-finite
/// stored values return `Err(NumericalBreakdown)`. For valid input:
/// - symmetry, three-valued positive definiteness (D-02 semantics), and strict
///   diagonal dominance come from `@algebra`;
/// - the condition number estimate is `None` when `estimate_condition_number`
///   cannot provide a finite estimate (singular, non-square, or iteration
///   failure), with `conditioning` matching `estimate_conditioning`;
/// - `structural_rank` comes from `structural_rank_checked`, and
///   `structurally_singular` is `structural_rank < rows`;
/// - `singularity_risk` is one of `"structural_singular"`, `"unknown"`,
///   `"numerical_singularity"` (estimate above `1e12`), `"ill_conditioned"`
///   (estimate above `1e8`), or `"low"`.
pub fn numerical_health_report(
  a : @core.SparseMatrix[Double],
) -> Result[NumericalHealthReport, @core.SparseError] {
  if !@core.csr_structure_valid(a) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in a.values {
    if value.is_nan() || value.is_inf() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  let rows = a.row_ptr.length() - 1
  let cols = a.cols
  let square = rows == cols
  let symmetric = @algebra.is_symmetric(a)
  let positive_definite_status = match
    @algebra.is_positive_definite_checked(a) {
    Ok(status) => status
    Err(error) => return Err(error)
  }
  let positive_definite_label = health_positive_definite_label(
    positive_definite_status,
  )
  let diagonally_dominant = @algebra.is_diagonally_dominant(a)
  let condition_number_estimate : Double? = match
    @algebra.estimate_condition_number(a) {
    Ok(value) =>
      if !value.is_nan() && !value.is_inf() && value >= 0.0 {
        Some(value)
      } else {
        None
      }
    Err(_) => None
  }
  let conditioning = @algebra.estimate_conditioning(a)
  let structural_rank = match structural_rank_checked(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let structurally_singular = structural_rank < rows

  let singularity_risk = if structurally_singular {
    "structural_singular"
  } else {
    match condition_number_estimate {
      None => "unknown"
      Some(value) =>
        if value > 1.0e12 {
          "numerical_singularity"
        } else if value > 1.0e8 {
          "ill_conditioned"
        } else {
          "low"
        }
    }
  }

  let notes : Array[String] = []
  if rows == 0 {
    notes.push("empty matrix")
  }
  if !square {
    notes.push(
      "rectangular matrix: positive definiteness and condition number diagnostics are conservative or unavailable",
    )
  }
  if positive_definite_status is @algebra.PositiveDefiniteStatus::Undecidable {
    notes.push(
      "positive definiteness is undecidable by the conservative diagnostic and is not certified as SPD",
    )
  }
  if condition_number_estimate is None {
    notes.push(
      "condition number estimate is unavailable; singularity risk is not determined numerically",
    )
  }
  if structurally_singular {
    notes.push("structural rank is smaller than the row count")
  }

  Ok(NumericalHealthReport::{
    rows,
    cols,
    square,
    symmetric,
    positive_definite_status,
    positive_definite_label,
    diagonally_dominant,
    condition_number_estimate,
    conditioning,
    structural_rank,
    structurally_singular,
    singularity_risk,
    notes,
  })
}
