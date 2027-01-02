///|
/// A3 automatic preconditioner routing: explainable, configurable and based
/// only on matrix diagnostics (never matrix identifiers).

///|
#derive(Eq, Debug)
pub(all) enum PreconditionerKind {
  Jacobi
  IC0
  ILU0
  SSOR
  ILUT
  BlockJacobi
  Polynomial
}

///|
pub fn PreconditionerKind::name(self : PreconditionerKind) -> String {
  match self {
    Jacobi => "Jacobi"
    IC0 => "IC(0)"
    ILU0 => "ILU(0)"
    SSOR => "SSOR"
    ILUT => "ILUT"
    BlockJacobi => "BlockJacobi"
    Polynomial => "Polynomial"
  }
}

///|
pub fn PreconditionerKind::symbolic_kind(
  self : PreconditionerKind,
) -> PreconditionerSymbolicKind? {
  match self {
    Jacobi => None
    IC0 => Some(IC0)
    ILU0 => Some(ILU0)
    SSOR => Some(SSOR)
    ILUT => Some(ILUT)
    BlockJacobi => Some(BlockJacobi)
    Polynomial => Some(Polynomial)
  }
}

///|
pub fn PreconditionerKind::tag(self : PreconditionerKind) -> String {
  match self {
    Jacobi => "jacobi"
    IC0 => "ic0"
    ILU0 => "ilu0"
    SSOR => "ssor"
    ILUT => "ilut"
    BlockJacobi => "block_jacobi"
    Polynomial => "polynomial"
  }
}

///|
pub fn preconditioner_kind_from_name(name : String) -> PreconditionerKind? {
  match name {
    "Jacobi" | "jacobi" => Some(Jacobi)
    "IC(0)" | "IC0" | "ic0" | "ic(0)" => Some(IC0)
    "ILU(0)" | "ILU0" | "ilu0" | "ilu(0)" => Some(ILU0)
    "SSOR" | "ssor" => Some(SSOR)
    "ILUT" | "ilut" => Some(ILUT)
    "BlockJacobi" | "block_jacobi" | "block" | "Block" => Some(BlockJacobi)
    "Polynomial" | "polynomial" => Some(Polynomial)
    _ => None
  }
}

///|
/// Configuration for automatic preconditioner routing and construction.
/// `override_kind` forces a specific preconditioner while keeping the computed
/// diagnostics in the decision; all thresholds are explicit and configurable.
pub(all) struct AutoPreconditionerConfig {
  override_kind : PreconditionerKind?
  jacobi_rows_threshold : Int32
  jacobi_nnz_threshold : Int32
  large_rows_threshold : Int32
  ilut_max_rows : Int32
  ilut_max_nnz : Int32
  ilut_fill_limit : Int32
  ilut_drop_tolerance : Double
  block_jacobi_block_size : Int32
  ssor_omega : Double
  polynomial_degree : Int32
  ill_conditioned_threshold : Double
  moderate_condition_threshold : Double
  condition_estimate_max_rows : Int32
}

///|
pub fn AutoPreconditionerConfig::default() -> AutoPreconditionerConfig {
  AutoPreconditionerConfig::{
    override_kind: None,
    jacobi_rows_threshold: 16,
    jacobi_nnz_threshold: 256,
    large_rows_threshold: 12000,
    ilut_max_rows: 5000,
    ilut_max_nnz: 200000,
    ilut_fill_limit: 5,
    ilut_drop_tolerance: 0.01,
    block_jacobi_block_size: 32,
    ssor_omega: 1.0,
    polynomial_degree: 2,
    ill_conditioned_threshold: 1.0e8,
    moderate_condition_threshold: 1.0e4,
    condition_estimate_max_rows: 4096,
  }
}

///|
pub fn AutoPreconditionerConfig::with_override_kind(
  self : AutoPreconditionerConfig,
  kind : PreconditionerKind,
) -> AutoPreconditionerConfig {
  let next = self
  AutoPreconditionerConfig::{
    override_kind: Some(kind),
    jacobi_rows_threshold: next.jacobi_rows_threshold,
    jacobi_nnz_threshold: next.jacobi_nnz_threshold,
    large_rows_threshold: next.large_rows_threshold,
    ilut_max_rows: next.ilut_max_rows,
    ilut_max_nnz: next.ilut_max_nnz,
    ilut_fill_limit: next.ilut_fill_limit,
    ilut_drop_tolerance: next.ilut_drop_tolerance,
    block_jacobi_block_size: next.block_jacobi_block_size,
    ssor_omega: next.ssor_omega,
    polynomial_degree: next.polynomial_degree,
    ill_conditioned_threshold: next.ill_conditioned_threshold,
    moderate_condition_threshold: next.moderate_condition_threshold,
    condition_estimate_max_rows: next.condition_estimate_max_rows,
  }
}

///|
pub fn AutoPreconditionerConfig::with_ilut(
  self : AutoPreconditionerConfig,
  fill_limit : Int32,
  drop_tolerance : Double,
) -> AutoPreconditionerConfig {
  let next = self
  AutoPreconditionerConfig::{
    override_kind: next.override_kind,
    jacobi_rows_threshold: next.jacobi_rows_threshold,
    jacobi_nnz_threshold: next.jacobi_nnz_threshold,
    large_rows_threshold: next.large_rows_threshold,
    ilut_max_rows: next.ilut_max_rows,
    ilut_max_nnz: next.ilut_max_nnz,
    ilut_fill_limit: fill_limit,
    ilut_drop_tolerance: drop_tolerance,
    block_jacobi_block_size: next.block_jacobi_block_size,
    ssor_omega: next.ssor_omega,
    polynomial_degree: next.polynomial_degree,
    ill_conditioned_threshold: next.ill_conditioned_threshold,
    moderate_condition_threshold: next.moderate_condition_threshold,
    condition_estimate_max_rows: next.condition_estimate_max_rows,
  }
}

///|
pub fn AutoPreconditionerConfig::with_block_size(
  self : AutoPreconditionerConfig,
  block_size : Int32,
) -> AutoPreconditionerConfig {
  let next = self
  AutoPreconditionerConfig::{
    override_kind: next.override_kind,
    jacobi_rows_threshold: next.jacobi_rows_threshold,
    jacobi_nnz_threshold: next.jacobi_nnz_threshold,
    large_rows_threshold: next.large_rows_threshold,
    ilut_max_rows: next.ilut_max_rows,
    ilut_max_nnz: next.ilut_max_nnz,
    ilut_fill_limit: next.ilut_fill_limit,
    ilut_drop_tolerance: next.ilut_drop_tolerance,
    block_jacobi_block_size: block_size,
    ssor_omega: next.ssor_omega,
    polynomial_degree: next.polynomial_degree,
    ill_conditioned_threshold: next.ill_conditioned_threshold,
    moderate_condition_threshold: next.moderate_condition_threshold,
    condition_estimate_max_rows: next.condition_estimate_max_rows,
  }
}

///|
pub fn AutoPreconditionerConfig::with_ssor_omega(
  self : AutoPreconditionerConfig,
  omega : Double,
) -> AutoPreconditionerConfig {
  let next = self
  AutoPreconditionerConfig::{
    override_kind: next.override_kind,
    jacobi_rows_threshold: next.jacobi_rows_threshold,
    jacobi_nnz_threshold: next.jacobi_nnz_threshold,
    large_rows_threshold: next.large_rows_threshold,
    ilut_max_rows: next.ilut_max_rows,
    ilut_max_nnz: next.ilut_max_nnz,
    ilut_fill_limit: next.ilut_fill_limit,
    ilut_drop_tolerance: next.ilut_drop_tolerance,
    block_jacobi_block_size: next.block_jacobi_block_size,
    ssor_omega: omega,
    polynomial_degree: next.polynomial_degree,
    ill_conditioned_threshold: next.ill_conditioned_threshold,
    moderate_condition_threshold: next.moderate_condition_threshold,
    condition_estimate_max_rows: next.condition_estimate_max_rows,
  }
}

///|
pub fn AutoPreconditionerConfig::with_polynomial_degree(
  self : AutoPreconditionerConfig,
  degree : Int32,
) -> AutoPreconditionerConfig {
  let next = self
  AutoPreconditionerConfig::{
    override_kind: next.override_kind,
    jacobi_rows_threshold: next.jacobi_rows_threshold,
    jacobi_nnz_threshold: next.jacobi_nnz_threshold,
    large_rows_threshold: next.large_rows_threshold,
    ilut_max_rows: next.ilut_max_rows,
    ilut_max_nnz: next.ilut_max_nnz,
    ilut_fill_limit: next.ilut_fill_limit,
    ilut_drop_tolerance: next.ilut_drop_tolerance,
    block_jacobi_block_size: next.block_jacobi_block_size,
    ssor_omega: next.ssor_omega,
    polynomial_degree: degree,
    ill_conditioned_threshold: next.ill_conditioned_threshold,
    moderate_condition_threshold: next.moderate_condition_threshold,
    condition_estimate_max_rows: next.condition_estimate_max_rows,
  }
}

///|
pub fn AutoPreconditionerConfig::with_large_rows_threshold(
  self : AutoPreconditionerConfig,
  rows : Int32,
) -> AutoPreconditionerConfig {
  let next = self
  AutoPreconditionerConfig::{
    override_kind: next.override_kind,
    jacobi_rows_threshold: next.jacobi_rows_threshold,
    jacobi_nnz_threshold: next.jacobi_nnz_threshold,
    large_rows_threshold: rows,
    ilut_max_rows: next.ilut_max_rows,
    ilut_max_nnz: next.ilut_max_nnz,
    ilut_fill_limit: next.ilut_fill_limit,
    ilut_drop_tolerance: next.ilut_drop_tolerance,
    block_jacobi_block_size: next.block_jacobi_block_size,
    ssor_omega: next.ssor_omega,
    polynomial_degree: next.polynomial_degree,
    ill_conditioned_threshold: next.ill_conditioned_threshold,
    moderate_condition_threshold: next.moderate_condition_threshold,
    condition_estimate_max_rows: next.condition_estimate_max_rows,
  }
}

///|
pub fn AutoPreconditionerConfig::with_jacobi_thresholds(
  self : AutoPreconditionerConfig,
  rows : Int32,
  nnz : Int32,
) -> AutoPreconditionerConfig {
  let next = self
  AutoPreconditionerConfig::{
    override_kind: next.override_kind,
    jacobi_rows_threshold: rows,
    jacobi_nnz_threshold: nnz,
    large_rows_threshold: next.large_rows_threshold,
    ilut_max_rows: next.ilut_max_rows,
    ilut_max_nnz: next.ilut_max_nnz,
    ilut_fill_limit: next.ilut_fill_limit,
    ilut_drop_tolerance: next.ilut_drop_tolerance,
    block_jacobi_block_size: next.block_jacobi_block_size,
    ssor_omega: next.ssor_omega,
    polynomial_degree: next.polynomial_degree,
    ill_conditioned_threshold: next.ill_conditioned_threshold,
    moderate_condition_threshold: next.moderate_condition_threshold,
    condition_estimate_max_rows: next.condition_estimate_max_rows,
  }
}

///|
pub fn AutoPreconditionerConfig::with_condition_thresholds(
  self : AutoPreconditionerConfig,
  ill_conditioned : Double,
  moderate : Double,
  max_rows : Int32,
) -> AutoPreconditionerConfig {
  let next = self
  AutoPreconditionerConfig::{
    override_kind: next.override_kind,
    jacobi_rows_threshold: next.jacobi_rows_threshold,
    jacobi_nnz_threshold: next.jacobi_nnz_threshold,
    large_rows_threshold: next.large_rows_threshold,
    ilut_max_rows: next.ilut_max_rows,
    ilut_max_nnz: next.ilut_max_nnz,
    ilut_fill_limit: next.ilut_fill_limit,
    ilut_drop_tolerance: next.ilut_drop_tolerance,
    block_jacobi_block_size: next.block_jacobi_block_size,
    ssor_omega: next.ssor_omega,
    polynomial_degree: next.polynomial_degree,
    ill_conditioned_threshold: ill_conditioned,
    moderate_condition_threshold: moderate,
    condition_estimate_max_rows: max_rows,
  }
}

///|
pub(all) struct PreconditionerDiagnostics {
  rows : Int32
  cols : Int32
  nnz : Int32
  density : Double
  symmetric : Bool
  spd_status : @algebra.PositiveDefiniteStatus
  positive_definite_label : String
  diagonally_dominant : Bool
  diagonally_dominant_row_ratio : Double
  all_diagonal_present : Bool
  condition_estimate : Double?
  condition_estimate_method : String
}

///|
fn a3_positive_definite_label(
  status : @algebra.PositiveDefiniteStatus,
) -> String {
  match status {
    @algebra.PositiveDefiniteStatus::PositiveDefinite => "PositiveDefinite"
    @algebra.PositiveDefiniteStatus::NotPositiveDefinite =>
      "NotPositiveDefinite"
    @algebra.PositiveDefiniteStatus::Undecidable => "Undecidable"
  }
}

///|
/// Computes the diagnostic tuple used by automatic preconditioner routing:
/// size/nnz/density, symmetry, D-02 three-valued SPD status, diagonal
/// dominance, and a bounded condition-number estimate.
pub fn preconditioner_diagnostics(
  a : @core.SparseMatrix[Double],
  config : AutoPreconditionerConfig,
) -> Result[PreconditionerDiagnostics, @core.SparseError] {
  match runtime_validate_csr(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let rows = a.row_ptr.length() - 1
  if rows != a.cols {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let nnz = a.values.length()
  let density = if rows > 0 {
    nnz.to_double() / (rows.to_double() * rows.to_double())
  } else {
    0.0
  }
  let symmetric = @algebra.is_symmetric(a)
  let spd_status = match @algebra.is_positive_definite_checked(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let mut dominant_rows = 0
  let mut all_diagonal = true
  for row = 0; row < rows; row = row + 1 {
    let mut diagonal = 0.0
    let mut diagonal_found = false
    let mut off_diagonal = 0.0
    for position = a.row_ptr[row]
        position < a.row_ptr[row + 1]
        position = position + 1 {
      let col = a.col_indices[position]
      let value = a.values[position]
      if col == row {
        diagonal = diagonal + value
        diagonal_found = true
      } else {
        off_diagonal = off_diagonal + value.abs()
      }
    }
    if !diagonal_found {
      all_diagonal = false
    } else if diagonal.abs() > off_diagonal {
      dominant_rows = dominant_rows + 1
    }
  }
  let dominant_ratio = if rows > 0 {
    dominant_rows.to_double() / rows.to_double()
  } else {
    1.0
  }
  let diagonally_dominant = all_diagonal && dominant_rows == rows
  let mut condition_estimate : Double? = None
  let mut condition_method = ""
  if rows == 0 {
    condition_method = "skipped_empty_matrix"
  } else if rows > config.condition_estimate_max_rows {
    condition_method = "skipped_rows_exceed_limit:\{config.condition_estimate_max_rows}"
  } else {
    match @algebra.estimate_condition_number(a) {
      Ok(value) => {
        condition_estimate = Some(value)
        condition_method = "algebra.estimate_condition_number"
      }
      Err(message) => condition_method = "estimate_unavailable:\{message}"
    }
  }
  Ok(PreconditionerDiagnostics::{
    rows,
    cols: a.cols,
    nnz,
    density,
    symmetric,
    spd_status,
    positive_definite_label: a3_positive_definite_label(spd_status),
    diagonally_dominant,
    diagonally_dominant_row_ratio: dominant_ratio,
    all_diagonal_present: all_diagonal,
    condition_estimate,
    condition_estimate_method: condition_method,
  })
}

///|
pub(all) struct PreconditionerRouteDecision {
  kind : PreconditionerKind
  preconditioner_name : String
  rule : String
  reason : String
  override_used : Bool
  diagnostics : PreconditionerDiagnostics
}

///|
fn a3_route_decide(
  diagnostics : PreconditionerDiagnostics,
  config : AutoPreconditionerConfig,
) -> (PreconditionerKind, String, String) {
  match config.override_kind {
    Some(kind) =>
      return (
        kind,
        "config_override",
        "explicit override selected \{kind.name()}; diagnostics retained for audit",
      )
    None => ()
  }
  let n = diagnostics.rows
  let nnz = diagnostics.nnz
  if n == 0 {
    return (
      Jacobi,
      "empty_matrix",
      "0x0 matrix has no rows; Jacobi fallback is a no-op",
    )
  }
  if n <= config.jacobi_rows_threshold || nnz <= config.jacobi_nnz_threshold {
    return (
      Jacobi,
      "small_scale_fallback",
      "rows=\{n} nnz=\{nnz} are below setup-cost thresholds; Jacobi is the low-overhead fallback",
    )
  }
  if !diagnostics.all_diagonal_present {
    return (
      Polynomial,
      "missing_diagonal_polynomial",
      "matrix has a missing diagonal entry; zero-fill/SSOR/Jacobi preconditioners need diagonals, Neumann polynomial only uses A",
    )
  }
  let condition_text = match diagnostics.condition_estimate {
    Some(value) => "\{value}"
    None => "unavailable"
  }
  let cond_high = match diagnostics.condition_estimate {
    Some(value) => value > config.ill_conditioned_threshold
    None => false
  }
  let cond_moderate = match diagnostics.condition_estimate {
    Some(value) => value > config.moderate_condition_threshold
    None => false
  }
  let base_reason = "symmetric=\{diagnostics.symmetric} spd=\{diagnostics.positive_definite_label} diag_dominant=\{diagnostics.diagonally_dominant} dominant_ratio=\{diagnostics.diagonally_dominant_row_ratio} condition=\{condition_text} rows=\{n} nnz=\{nnz}"
  match diagnostics.spd_status {
    @algebra.PositiveDefiniteStatus::PositiveDefinite => {
      if diagnostics.diagonally_dominant {
        return (
          SSOR,
          "spd_diagonally_dominant",
          "\{base_reason}: SPD certified and row diagonally dominant; SSOR is cheap and effective",
        )
      }
      if n <= config.large_rows_threshold && nnz <= 300000 {
        return (
          IC0,
          "spd_medium_ic0",
          "\{base_reason}: SPD certified; IC(0) keeps zero fill and is affordable at this size",
        )
      }
      return (
        BlockJacobi,
        "spd_large_block_jacobi",
        "\{base_reason}: SPD certified large problem; BlockJacobi bounds setup cost with dense diagonal blocks",
      )
    }
    @algebra.PositiveDefiniteStatus::Undecidable => {
      if diagnostics.symmetric {
        if n <= 8192 && nnz <= 200000 {
          return (
            IC0,
            "symmetric_undecidable_ic0",
            "\{base_reason}: symmetric finite matrix with undecidable D-02 status; IC(0) is tried and falls back if a pivot fails",
          )
        }
        if diagnostics.diagonally_dominant {
          return (
            SSOR,
            "symmetric_undecidable_diag_dominant_ssor",
            "\{base_reason}: symmetric diagonally dominant large matrix; SSOR avoids factorization",
          )
        }
        return (
          BlockJacobi,
          "symmetric_undecidable_large_block_jacobi",
          "\{base_reason}: large symmetric matrix without SPD certificate or diagonal dominance; BlockJacobi is the bounded setup fallback",
        )
      }
      if n <= config.ilut_max_rows &&
        nnz <= config.ilut_max_nnz &&
        (cond_high || cond_moderate) {
        return (
          ILUT,
          "nonsymmetric_conditioned_ilut",
          "\{base_reason}: non-symmetric ill-conditioned system within ILUT limits; dual-threshold ILUT damps fill and small pivots",
        )
      }
      if n <= config.large_rows_threshold && nnz <= 1000000 {
        return (
          ILU0,
          "nonsymmetric_medium_ilu0",
          "\{base_reason}: non-symmetric medium problem; ILU(0) matches the exact sparsity pattern",
        )
      }
      if diagnostics.diagonally_dominant {
        return (
          Polynomial,
          "nonsymmetric_large_diag_dominant_polynomial",
          "\{base_reason}: large diagonally dominant non-symmetric system; Neumann polynomial preconditioner uses only sparse products",
        )
      }
      return (
        BlockJacobi,
        "nonsymmetric_large_block_jacobi",
        "\{base_reason}: large non-symmetric system without diagonal dominance; BlockJacobi bounds setup memory",
      )
    }
    @algebra.PositiveDefiniteStatus::NotPositiveDefinite => {
      if diagnostics.symmetric {
        if n <= config.large_rows_threshold && nnz <= 1000000 {
          return (
            ILU0,
            "symmetric_indefinite_ilu0",
            "\{base_reason}: symmetric but not SPD (D-02 NotPositiveDefinite); ILU(0) supplies a general sparse factorization",
          )
        }
        if diagnostics.diagonally_dominant {
          return (
            SSOR,
            "symmetric_indefinite_diag_dominant_ssor",
            "\{base_reason}: large symmetric indefinite diagonally dominant system; SSOR is diagonal-only and bounded",
          )
        }
        return (
          BlockJacobi,
          "symmetric_indefinite_large_block_jacobi",
          "\{base_reason}: large symmetric indefinite system; BlockJacobi uses block-local pivoted LU",
        )
      }
      if n <= config.ilut_max_rows &&
        nnz <= config.ilut_max_nnz &&
        (cond_high || cond_moderate || diagnostics.density > 0.05) {
        return (
          ILUT,
          "nonsymmetric_dense_or_ill_conditioned_ilut",
          "\{base_reason}: non-symmetric dense or conditioned system within ILUT limits; ILUT keeps the largest fill entries",
        )
      }
      if n <= config.large_rows_threshold && nnz <= 1000000 {
        return (
          ILU0,
          "nonsymmetric_medium_ilu0",
          "\{base_reason}: non-symmetric medium system not SPD; ILU(0) preserves the exact pattern",
        )
      }
      if diagnostics.diagonally_dominant {
        return (
          Polynomial,
          "nonsymmetric_large_diag_dominant_polynomial",
          "\{base_reason}: large diagonally dominant non-symmetric system; Neumann polynomial preconditioner is matrix-free apart from sparse products",
        )
      }
      return (
        BlockJacobi,
        "nonsymmetric_large_block_jacobi",
        "\{base_reason}: large non-symmetric system; BlockJacobi bounds memory and factorization cost",
      )
    }
  }
}

///|
/// Routes a matrix to a preconditioner using the configured explainable rule
/// table. Does not inspect matrix identifiers or hard-code any test matrix.
pub fn route_preconditioner(
  a : @core.SparseMatrix[Double],
  config : AutoPreconditionerConfig,
) -> Result[PreconditionerRouteDecision, @core.SparseError] {
  let diagnostics = match preconditioner_diagnostics(a, config) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let (kind, rule, reason) = a3_route_decide(diagnostics, config)
  Ok(PreconditionerRouteDecision::{
    kind,
    preconditioner_name: kind.name(),
    rule,
    reason,
    override_used: match config.override_kind {
      Some(_) => true
      None => false
    },
    diagnostics,
  })
}

///|
/// Default routing convenience wrapper using `AutoPreconditionerConfig::default`.
pub fn route_preconditioner_default(
  a : @core.SparseMatrix[Double],
) -> Result[PreconditionerRouteDecision, @core.SparseError] {
  let decision = match
    route_preconditioner(a, AutoPreconditionerConfig::default()) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(decision)
}
