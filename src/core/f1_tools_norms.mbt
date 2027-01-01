///|
/// Frobenius norm of a CSR matrix, computed over its stored values.
///
/// Malformed CSR storage returns `Err(DimensionMismatch)` and any non-finite
/// stored magnitude or intermediate value returns
/// `Err(NumericalBreakdown)`. Empty matrices, zero-column matrices, and
/// trailing empty columns contribute zero and are valid.
pub fn[T : SparseMagnitude] matrix_frobenius_norm(
  csr : SparseMatrix[T],
) -> Result[Double, SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let mut sum_squares = 0.0
  for value in csr.values {
    let magnitude = SparseMagnitude::magnitude(value)
    if !f1_is_finite_double(magnitude) {
      return Err(NumericalBreakdown)
    }
    sum_squares = sum_squares + magnitude * magnitude
    if !f1_is_finite_double(sum_squares) {
      return Err(NumericalBreakdown)
    }
  }
  let norm = sum_squares.sqrt()
  if !f1_is_finite_double(norm) {
    return Err(NumericalBreakdown)
  }
  Ok(norm)
}

///|
/// Maximum absolute row sum (infinity norm) of a CSR matrix.
///
/// Malformed CSR storage returns `Err(DimensionMismatch)` and any non-finite
/// magnitude or row sum returns `Err(NumericalBreakdown)`.
pub fn[T : SparseMagnitude] matrix_infinity_norm(
  csr : SparseMatrix[T],
) -> Result[Double, SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  let mut maximum_row_sum = 0.0
  for row = 0; row < rows; row = row + 1 {
    let mut row_sum = 0.0
    for position = csr.row_ptr[row]
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      let magnitude = SparseMagnitude::magnitude(csr.values[position])
      if !f1_is_finite_double(magnitude) {
        return Err(NumericalBreakdown)
      }
      row_sum = row_sum + magnitude
      if !f1_is_finite_double(row_sum) {
        return Err(NumericalBreakdown)
      }
    }
    if row_sum > maximum_row_sum {
      maximum_row_sum = row_sum
    }
  }
  Ok(maximum_row_sum)
}

///|
/// Largest absolute stored element of a CSR matrix, or `0.0` when empty.
///
/// Malformed CSR storage returns `Err(DimensionMismatch)` and non-finite
/// stored magnitudes return `Err(NumericalBreakdown)`.
pub fn[T : SparseMagnitude] matrix_max_abs_element(
  csr : SparseMatrix[T],
) -> Result[Double, SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let mut maximum = 0.0
  for value in csr.values {
    let magnitude = SparseMagnitude::magnitude(value)
    if !f1_is_finite_double(magnitude) {
      return Err(NumericalBreakdown)
    }
    if magnitude > maximum {
      maximum = magnitude
    }
  }
  Ok(maximum)
}

///|
/// Vector 1-norm (sum of absolute entries). Non-finite magnitudes return
/// `Err(NumericalBreakdown)`; an empty vector has norm `0.0`.
pub fn[T : SparseMagnitude] vector_l1_norm(
  vector : Array[T],
) -> Result[Double, SparseError] {
  let mut sum = 0.0
  for value in vector {
    let magnitude = SparseMagnitude::magnitude(value)
    if !f1_is_finite_double(magnitude) {
      return Err(NumericalBreakdown)
    }
    sum = sum + magnitude
    if !f1_is_finite_double(sum) {
      return Err(NumericalBreakdown)
    }
  }
  Ok(sum)
}

///|
/// Vector Euclidean (2-)norm. Non-finite magnitudes or overflow return
/// `Err(NumericalBreakdown)`; an empty vector has norm `0.0`.
pub fn[T : SparseMagnitude] vector_l2_norm(
  vector : Array[T],
) -> Result[Double, SparseError] {
  let mut sum_squares = 0.0
  for value in vector {
    let magnitude = SparseMagnitude::magnitude(value)
    if !f1_is_finite_double(magnitude) {
      return Err(NumericalBreakdown)
    }
    sum_squares = sum_squares + magnitude * magnitude
    if !f1_is_finite_double(sum_squares) {
      return Err(NumericalBreakdown)
    }
  }
  let norm = sum_squares.sqrt()
  if !f1_is_finite_double(norm) {
    return Err(NumericalBreakdown)
  }
  Ok(norm)
}

///|
/// Vector infinity norm (maximum absolute entry), or `0.0` when empty.
/// Non-finite magnitudes return `Err(NumericalBreakdown)`.
pub fn[T : SparseMagnitude] vector_infinity_norm(
  vector : Array[T],
) -> Result[Double, SparseError] {
  let mut maximum = 0.0
  for value in vector {
    let magnitude = SparseMagnitude::magnitude(value)
    if !f1_is_finite_double(magnitude) {
      return Err(NumericalBreakdown)
    }
    if magnitude > maximum {
      maximum = magnitude
    }
  }
  Ok(maximum)
}
