///|
/// Shared validation and fingerprint helpers for the A1 runtime layer.
pub fn runtime_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
pub fn runtime_vector_is_finite(vector : Array[Double]) -> Bool {
  for value in vector {
    if !runtime_is_finite(value) {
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
  for value in matrix.values {
    if !runtime_is_finite(value) {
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
  for value in matrix.row_ptr {
    hash = runtime_fnv_mix(hash, value.to_int64())
  }
  let entries = matrix.col_indices.length()
  for index = 0; index < entries; index = index + 1 {
    hash = runtime_fnv_mix(hash, matrix.col_indices[index].to_int64())
    let zero_flag = if index < matrix.values.length() &&
      matrix.values[index] == 0.0 {
      1L
    } else {
      0L
    }
    hash = runtime_fnv_mix(hash, zero_flag)
  }
  hash
}
