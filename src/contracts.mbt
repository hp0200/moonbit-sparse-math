///|
pub const MAX_ITERATIONS : Int32 = 1000

///|
pub(all) struct PcgOutcome {
  solution : Array[Double]
  iterations : Int32
  residual_norm : Double
}

///|
fn contract_rows(matrix : @core.SparseMatrix[Double]) -> Int32 {
  matrix.row_ptr.length() - 1
}

///|
fn contract_cols(matrix : @core.SparseMatrix[Double]) -> Int32 {
  @core.cols(matrix)
}

///|
/// Explicit logical column count matching `@core.cols`.
fn contract_storage_cols(matrix : @core.SparseMatrix[Double]) -> Int32 {
  @core.cols(matrix)
}

///|
fn contract_nnz(matrix : @core.SparseMatrix[Double]) -> Int32 {
  matrix.values.length()
}

///|
fn contract_value_at(
  matrix : @core.SparseMatrix[Double],
  row : Int32,
  col : Int32,
) -> Double {
  let mut value = 0.0
  for pos = matrix.row_ptr[row]; pos < matrix.row_ptr[row + 1]; pos = pos + 1 {
    if matrix.col_indices[pos] == col {
      value = value + matrix.values[pos]
    }
  }
  value
}

///|
/// Compares a stored entry with its mirror using a caller-supplied tolerance.
/// C5 passes the same global tolerance used by `@algebra.is_symmetric`.
fn contract_close(left : Double, right : Double, tolerance : Double) -> Bool {
  (left - right).abs() <= tolerance
}

///|
/// Runtime predicate for a permutation of `0..perm.length()`.
pub fn is_permutation(perm : Array[Int32]) -> Bool {
  let n = perm.length()
  let seen = Array::make(n, false)
  for value in perm {
    if value < 0 || value >= n || seen[value] {
      return false
    }
    seen[value] = true
  }
  true
}

///|
/// Runtime bandwidth of a square CSR pattern: `max |row - col|` over stored
/// coordinates. An empty matrix has bandwidth zero. Malformed CSR storage
/// defensively returns `0` without panicking; C3/C4 validate input storage
/// through their `Result` entry points before using this helper.
pub fn bandwidth(matrix : @core.SparseMatrix[Double]) -> Int32 {
  if !@core.csr_structure_valid(matrix) {
    return 0
  }
  let rows = contract_rows(matrix)
  let mut bandwidth = 0
  for row = 0; row < rows; row = row + 1 {
    for pos = matrix.row_ptr[row]; pos < matrix.row_ptr[row + 1]; pos = pos + 1 {
      let col = matrix.col_indices[pos]
      let distance = if col >= row { col - row } else { row - col }
      if distance > bandwidth {
        bandwidth = distance
      }
    }
  }
  bandwidth
}

///|
/// Runtime predicate matching the library's Cholesky-based SPD diagnostic.
pub fn is_positive_definite(matrix : @core.SparseMatrix[Double]) -> Bool {
  @algebra.is_positive_definite(matrix)
}

///|
/// Contract C1: CSR to COO conversion preserves rows, explicit logical
/// columns, and nonzero count.
///
/// `@core.to_coo` copies the explicit `cols` field, including trailing empty
/// columns and zero-column shapes.
///
/// Returns `Err(DimensionMismatch)` for malformed CSR storage or a failed
/// postcondition check; expected failures never panic.
///
/// TODO: 需人工证明. `moon prove` currently does not model `Array<T>`, which is
/// the production CSR storage type.
pub fn csr_to_coo(
  matrix : @core.SparseMatrix[Double],
) -> Result[@core.CooMatrix[Double], @core.SparseError] {
  if !@core.csr_structure_valid(matrix) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let rows = contract_rows(matrix)
  let cols = contract_storage_cols(matrix)
  let nnz = contract_nnz(matrix)
  let result = @core.to_coo(matrix)
  if result.rows != rows || result.cols != cols {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if result.values.length() != nnz {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if result.row_indices.length() != nnz || result.col_indices.length() != nnz {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(result)
}

///|
/// Contract C2: transpose swaps explicit dimensions while preserving nonzero
/// count.
///
/// `@core.transpose` returns `cols` rows and `rows` logical columns, preserving
/// trailing empty rows and explicit trailing empty columns.
///
/// Returns `Err(DimensionMismatch)` for malformed CSR storage or a failed
/// postcondition check; expected failures never panic.
///
/// TODO: 需人工证明. `moon prove` currently does not model `Array<T>`.
pub fn transpose(
  matrix : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  if !@core.csr_structure_valid(matrix) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let cols = contract_storage_cols(matrix)
  let expected_result_cols = contract_rows(matrix)
  let nnz = contract_nnz(matrix)
  let result = @core.transpose(matrix)
  if contract_rows(result) != cols ||
    contract_cols(result) != expected_result_cols ||
    contract_nnz(result) != nnz {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(result)
}

///|
/// Contract C3: permutation preserves dimensions and normalized nonzero count.
///
/// `apply_ordering` sorts each row, merges duplicate output columns, and drops
/// exact zeros, so the normalized nonzero count can decrease but must never
/// exceed the input `contract_nnz(matrix)`.
///
/// The matrix must be a structurally valid square CSR matrix; malformed or
/// rectangular input, a wrong permutation length, or an invalid permutation
/// returns `Err(DimensionMismatch)`. Failed postcondition checks also return
/// `Err(DimensionMismatch)` instead of panicking.
///
/// TODO: 需人工证明. The prover cannot currently consume the `Array`-backed
/// production representation.
pub fn permute(
  matrix : @core.SparseMatrix[Double],
  perm : Array[Int32],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  if !@core.csr_structure_valid(matrix) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let rows = contract_rows(matrix)
  let cols = contract_cols(matrix)
  let nnz = contract_nnz(matrix)
  if cols != rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if perm.length() != rows || !is_permutation(perm) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let result = @core.apply_ordering(matrix, perm)
  if contract_rows(result) != rows ||
    contract_cols(result) != cols ||
    contract_nnz(result) > nnz {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(result)
}

///|
/// Contract C4: RCM returns a permutation and does not increase bandwidth.
///
/// The internal `permute` call inherits C3's normalized nnz semantics:
/// duplicate coordinates, explicit zeros, and cancellations may reduce nnz.
///
/// Malformed, rectangular, or non-symmetric input returns
/// `Err(DimensionMismatch)`; an invalid RCM permutation or a bandwidth
/// increase detected by the postcondition check also returns
/// `Err(DimensionMismatch)` instead of panicking.
///
/// TODO: 需人工证明. This proof requires an `Array`-level graph invariant that
/// the current proof backend does not model.
pub fn rcm(
  matrix : @core.SparseMatrix[Double],
) -> Result[Array[Int32], @core.SparseError] {
  if !@core.csr_structure_valid(matrix) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let rows = contract_rows(matrix)
  if matrix.cols != rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !@algebra.is_symmetric(matrix) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let before = bandwidth(matrix)
  let result = @core.rcm_ordering(matrix)
  if !is_permutation(result) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let permuted = match permute(matrix, result) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let after = bandwidth(permuted)
  if after > before {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(result)
}

///|
/// Contract C5: a positive symmetry diagnostic has no false positives under
/// the same global tolerance used by `@algebra.is_symmetric`.
///
/// Malformed CSR storage returns `Err(DimensionMismatch)`. A valid
/// asymmetric matrix returns `Ok(false)`; a positive diagnostic is re-checked
/// against the per-entry mirror values and returns `Err(NumericalBreakdown)`
/// if the recheck detects asymmetric values.
///
/// TODO: 需人工证明. `moon prove` does not model the `Array`-backed CSR.
pub fn is_symmetric(
  matrix : @core.SparseMatrix[Double],
) -> Result[Bool, @core.SparseError] {
  if !@core.csr_structure_valid(matrix) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let result = @algebra.is_symmetric(matrix)
  if result {
    let rows = contract_rows(matrix)
    let mut scale = 0.0
    for value in matrix.values {
      let magnitude = value.abs()
      if magnitude > scale {
        scale = magnitude
      }
    }
    let tolerance = scale * 1.0e-12
    for row = 0; row < rows; row = row + 1 {
      for pos = matrix.row_ptr[row]
          pos < matrix.row_ptr[row + 1]
          pos = pos + 1 {
        let col = matrix.col_indices[pos]
        if col < 0 || col >= rows {
          return Err(@core.SparseError::DimensionMismatch)
        }
        let value = matrix.values[pos]
        if value.abs() <= tolerance {
          continue
        }
        if !contract_close(
            value,
            contract_value_at(matrix, col, row),
            tolerance,
          ) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
      }
    }
  }
  Ok(result)
}

///|
fn contract_dot(left : Array[Double], right : Array[Double]) -> Double {
  let mut sum = 0.0
  for i = 0; i < left.length(); i = i + 1 {
    sum = sum + left[i] * right[i]
  }
  sum
}

///|
fn contract_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
/// Contract C6: PCG with an explicit initial guess.
///
/// All expected failures return `Result[PcgOutcome, SparseError]` and never
/// panic:
/// - malformed or non-square CSR, wrong `b`/`x0` length -> `DimensionMismatch`;
/// - non-finite matrix/vector values, non-symmetric or non-SPD matrix,
///   non-positive diagonal pivot, `spmv` failure, non-positive curvature or
///   preconditioned residual, and non-finite intermediates -> `NumericalBreakdown`;
/// - reaching `MAX_ITERATIONS` without convergence -> `NotConverged`.
///
/// On success the historical iteration count and residual semantics are
/// preserved, with explicit postcondition checks `iterations <= MAX_ITERATIONS`
/// and `residual_norm >= 0.0` returning `Err(NumericalBreakdown)` on violation.
///
/// TODO: 需人工证明. Floating-point PCG requires a numerical-analysis model
/// beyond the current proof backend.
pub fn pcg(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x0 : Array[Double],
) -> Result[PcgOutcome, @core.SparseError] {
  if !@core.csr_structure_valid(a) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let rows = contract_rows(a)
  if a.cols != rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if b.length() != rows || x0.length() != rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in a.values {
    if !contract_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in b {
    if !contract_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in x0 {
    if !contract_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  let symmetric = match is_symmetric(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if !symmetric || !is_positive_definite(a) {
    return Err(@core.SparseError::NumericalBreakdown)
  }

  let diagonal_inverse = Array::make(rows, 0.0)
  for row = 0; row < rows; row = row + 1 {
    let mut diagonal_found = false
    let mut diagonal = 0.0
    for pos = a.row_ptr[row]; pos < a.row_ptr[row + 1]; pos = pos + 1 {
      if a.col_indices[pos] == row {
        diagonal = a.values[pos]
        diagonal_found = true
      }
    }
    if !diagonal_found || diagonal <= 0.0 || !contract_is_finite(diagonal) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let inverse = 1.0 / diagonal
    if !contract_is_finite(inverse) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    diagonal_inverse[row] = inverse
  }

  let ax0 = match @core.spmv(a, x0) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let x = Array::make(rows, 0.0)
  let r = Array::make(rows, 0.0)
  let z = Array::make(rows, 0.0)
  let p = Array::make(rows, 0.0)
  for i = 0; i < rows; i = i + 1 {
    x[i] = x0[i]
    r[i] = b[i] - ax0[i]
    z[i] = diagonal_inverse[i] * r[i]
    p[i] = z[i]
  }

  let tolerance = 1.0e-10
  let b_norm_sq = contract_dot(b, b)
  if !contract_is_finite(b_norm_sq) || b_norm_sq < 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let scale = if b_norm_sq > 1.0 { b_norm_sq } else { 1.0 }
  let threshold = tolerance * tolerance * scale
  if !contract_is_finite(threshold) || threshold < 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut residual_sq = contract_dot(r, r)
  if !contract_is_finite(residual_sq) || residual_sq < 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut rz = contract_dot(r, z)
  let mut iterations : Int32 = 0

  if residual_sq <= threshold {
    let residual_norm = residual_sq.sqrt()
    if !contract_is_finite(residual_norm) ||
      residual_norm < 0.0 ||
      iterations > MAX_ITERATIONS {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    return Ok(PcgOutcome::{ solution: x, iterations, residual_norm, })
  }
  if !contract_is_finite(rz) || rz <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }

  while iterations < MAX_ITERATIONS {
    let ap = match @core.spmv(a, p) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let pap = contract_dot(p, ap)
    if !contract_is_finite(pap) || pap <= 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let alpha = rz / pap
    if !contract_is_finite(alpha) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for i = 0; i < rows; i = i + 1 {
      x[i] = x[i] + alpha * p[i]
      r[i] = r[i] - alpha * ap[i]
    }
    residual_sq = contract_dot(r, r)
    if !contract_is_finite(residual_sq) || residual_sq < 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if residual_sq <= threshold {
      let residual_norm = residual_sq.sqrt()
      if !contract_is_finite(residual_norm) ||
        residual_norm < 0.0 ||
        iterations > MAX_ITERATIONS {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      return Ok(PcgOutcome::{ solution: x, iterations, residual_norm, })
    }
    for i = 0; i < rows; i = i + 1 {
      z[i] = diagonal_inverse[i] * r[i]
    }
    let rz_new = contract_dot(r, z)
    if !contract_is_finite(rz_new) || rz_new <= 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let beta = rz_new / rz
    if !contract_is_finite(beta) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for i = 0; i < rows; i = i + 1 {
      p[i] = z[i] + beta * p[i]
    }
    rz = rz_new
    iterations = iterations + 1
  }
  Err(@core.SparseError::NotConverged)
}
