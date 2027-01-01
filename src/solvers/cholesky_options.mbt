///|
fn cholesky_permutation_valid(permutation : Array[Int32], n : Int32) -> Bool {
  if permutation.length() != n {
    return false
  }
  let seen = Array::make(n, false)
  for value in permutation {
    if value < 0 || value >= n || seen[value] {
      return false
    }
    seen[value] = true
  }
  true
}

///|
/// Validates Cholesky ordering options and returns the permuted matrix together
/// with its symbolic factor pattern. Explicit non-empty `permutation` takes
/// precedence over `ordered`; natural order is handled by callers.
fn cholesky_ordered_system(
  a : @core.SparseMatrix[Double],
  ordered : Bool,
  permutation : Array[Int32],
) -> Result[
  (@core.SparseMatrix[Double], @core.SparseMatrix[Double]),
  @core.SparseError,
] {
  let n = match symbolic_matrix_size(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let actual_permutation : Array[Int32] = if permutation.length() > 0 {
    if !cholesky_permutation_valid(permutation, n) {
      return Err(@core.SparseError::DimensionMismatch)
    }
    permutation.copy()
  } else if ordered {
    let info = match cholesky_ordering(a) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    info.permutation
  } else {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let permuted = @core.apply_ordering(a, actual_permutation)
  if permuted.row_ptr.length() != n + 1 || permuted.cols != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let pattern = match symbolic_cholesky(permuted) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok((permuted, pattern))
}

///|
fn numeric_cholesky_with_options(
  a : @core.SparseMatrix[Double],
  ordered : Bool,
  permutation : Array[Int32],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  if ordered || permutation.length() > 0 {
    let system = match cholesky_ordered_system(a, ordered, permutation) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    return numeric_cholesky_from_pattern(system.0, system.1)
  }
  let pattern = match symbolic_cholesky(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  numeric_cholesky_from_pattern(a, pattern)
}
