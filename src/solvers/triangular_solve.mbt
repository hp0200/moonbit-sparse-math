///|
fn triangular_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn triangular_prepare(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  lower : Bool,
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  if !@core.csr_structure_valid(a) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let rows = a.row_ptr.length() - 1
  if a.cols != rows || b.length() != rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in b {
    if !triangular_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in a.values {
    if !triangular_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  let normalized = match @core.normalize_sparse_matrix(a) {
    Ok(matrix) => matrix
    Err(error) => return Err(error)
  }
  for value in normalized.values {
    if !triangular_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for row = 0; row < rows; row = row + 1 {
    for position = normalized.row_ptr[row]
        position < normalized.row_ptr[row + 1]
        position = position + 1 {
      let col = normalized.col_indices[position]
      if lower {
        if col > row {
          return Err(@core.SparseError::DimensionMismatch)
        }
      } else if col < row {
        return Err(@core.SparseError::DimensionMismatch)
      }
    }
  }
  Ok(normalized)
}

///|
fn triangular_forward_solve(
  factor : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let n = factor.row_ptr.length() - 1
  let x : Array[Double] = Array::make(n, 0.0)
  for row = 0; row < n; row = row + 1 {
    let mut sum = b[row]
    let mut diagonal = 0.0
    let mut diagonal_found = false
    for position = factor.row_ptr[row]
        position < factor.row_ptr[row + 1]
        position = position + 1 {
      let col = factor.col_indices[position]
      let value = factor.values[position]
      if col < row {
        sum = sum - value * x[col]
        if !triangular_is_finite(sum) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
      } else if col == row {
        diagonal = value
        diagonal_found = true
      }
    }
    if !diagonal_found || diagonal == 0.0 || !triangular_is_finite(diagonal) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    x[row] = sum / diagonal
    if !triangular_is_finite(x[row]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(x)
}

///|
fn triangular_backward_solve(
  factor : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let n = factor.row_ptr.length() - 1
  let x : Array[Double] = Array::make(n, 0.0)
  let mut row = n - 1
  while row >= 0 {
    let mut sum = b[row]
    let mut diagonal = 0.0
    let mut diagonal_found = false
    for position = factor.row_ptr[row]
        position < factor.row_ptr[row + 1]
        position = position + 1 {
      let col = factor.col_indices[position]
      let value = factor.values[position]
      if col > row {
        sum = sum - value * x[col]
        if !triangular_is_finite(sum) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
      } else if col == row {
        diagonal = value
        diagonal_found = true
      }
    }
    if !diagonal_found || diagonal == 0.0 || !triangular_is_finite(diagonal) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    x[row] = sum / diagonal
    if !triangular_is_finite(x[row]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    row = row - 1
  }
  Ok(x)
}

///|
/// Solves the sparse lower-triangular system `L x = b` by forward
/// substitution.
///
/// This entry is independent of Cholesky/LDLT factorization: it accepts any
/// square CSR matrix whose canonicalized stored pattern lies on or below the
/// diagonal, allows negative or positive nonzero pivots, and does not require
/// symmetry or positive definiteness. Duplicate coordinates are merged and
/// exact zeros removed before solving. Malformed CSR storage, a non-square
/// explicit shape (`rows != cols`), a right-hand-side length mismatch, or a
/// stored entry above the diagonal returns `Err(DimensionMismatch)`;
/// non-finite values/rhs, a missing/zero pivot, or non-finite intermediate
/// results return `Err(NumericalBreakdown)`. A `0 × 0` system with an empty
/// right-hand side returns an empty solution.
pub fn sparse_lower_triangular_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let factor = match triangular_prepare(a, b, true) {
    Ok(matrix) => matrix
    Err(error) => return Err(error)
  }
  triangular_forward_solve(factor, b)
}

///|
/// Solves the sparse upper-triangular system `U x = b` by backward
/// substitution.
///
/// The validation contract matches `sparse_lower_triangular_solve`, except
/// that canonicalized stored entries must lie on or above the diagonal. Any
/// nonzero diagonal pivot is accepted; this entry does not perform Cholesky or
/// LDLT factorization.
pub fn sparse_upper_triangular_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let factor = match triangular_prepare(a, b, false) {
    Ok(matrix) => matrix
    Err(error) => return Err(error)
  }
  triangular_backward_solve(factor, b)
}
