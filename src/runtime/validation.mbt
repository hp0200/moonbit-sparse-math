///|
/// Shared validation and fingerprint helpers for the A1 runtime layer.
pub fn runtime_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
pub fn runtime_vector_is_finite(vector : Array[Double]) -> Bool {
  let n = vector.length()
  for index = 0; index < n; index = index + 1 {
    if !runtime_is_finite(vector.unsafe_get(index)) {
      return false
    }
  }
  true
}

///|
/// Validates finite double CSR storage: structural errors return
/// `DimensionMismatch`, non-finite stored values return `NumericalBreakdown`.
pub fn runtime_validate_csr(
  matrix : @core.SparseMatrix[Double],
) -> Result[Unit, @core.SparseError] {
  if !@core.csr_structure_valid(matrix) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let value_count = matrix.values.length()
  for index = 0; index < value_count; index = index + 1 {
    if !runtime_is_finite(matrix.values.unsafe_get(index)) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(())
}

///|
fn runtime_fnv_mix(hash : Int64, value : Int64) -> Int64 {
  ((hash ^ value) * 1099511628211L) & 0x3FFF_FFFF_FFFF_FFFFL
}

///|
/// Deterministic 62-bit structural fingerprint over dimensions, row_ptr,
/// col_indices and explicit-zero flags.  It is used as a cache reuse key for
/// symbolic plans (pattern-only; numerical signs/magnitudes do not alter it).
pub fn runtime_matrix_structural_fingerprint(
  matrix : @core.SparseMatrix[Double],
) -> Int64 {
  let mut hash = 1469598103934665603L
  if matrix.row_ptr.length() == 0 {
    return hash
  }
  let rows = matrix.row_ptr.length() - 1
  hash = runtime_fnv_mix(hash, rows.to_int64())
  hash = runtime_fnv_mix(hash, matrix.cols.to_int64())
  hash = runtime_fnv_mix(hash, matrix.row_ptr.length().to_int64())
  hash = runtime_fnv_mix(hash, matrix.col_indices.length().to_int64())
  let row_ptr_count = matrix.row_ptr.length()
  for index = 0; index < row_ptr_count; index = index + 1 {
    hash = runtime_fnv_mix(hash, matrix.row_ptr.unsafe_get(index).to_int64())
  }
  let entries = matrix.col_indices.length()
  let value_count = matrix.values.length()
  for index = 0; index < entries; index = index + 1 {
    hash = runtime_fnv_mix(
      hash,
      matrix.col_indices.unsafe_get(index).to_int64(),
    )
    let zero_flag = if index < value_count &&
      matrix.values.unsafe_get(index) == 0.0 {
      1L
    } else {
      0L
    }
    hash = runtime_fnv_mix(hash, zero_flag)
  }
  hash
}
