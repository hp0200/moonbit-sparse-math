///|
fn symbolic_matrix_size(
  a : @core.SparseMatrix[Double],
) -> Result[Int32, @core.SparseError] {
  if a.row_ptr.length() == 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if a.values.length() != a.col_indices.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }

  let n = a.row_ptr.length() - 1
  if a.cols != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if a.row_ptr[0] != 0 || a.row_ptr[n] != a.values.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  for row = 0; row < n; row = row + 1 {
    let start = a.row_ptr[row]
    let end = a.row_ptr[row + 1]
    if start < 0 || end < start || end > a.values.length() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for position = 0; position < a.values.length(); position = position + 1 {
    let col = a.col_indices[position]
    let value = a.values[position]
    if col < 0 || col >= n {
      return Err(@core.SparseError::DimensionMismatch)
    }
    if value.is_nan() || value.is_inf() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(n)
}

///|
fn symbolic_lower_entries(
  a : @core.SparseMatrix[Double],
  n : Int32,
) -> Array[Array[Int32]] {
  let lower_rows : Array[Array[Int32]] = []
  for _i = 0; _i < n; _i = _i + 1 {
    lower_rows.push([])
  }

  for row = 0; row < n; row = row + 1 {
    for position = a.row_ptr[row]
        position < a.row_ptr[row + 1]
        position = position + 1 {
      let col = a.col_indices[position]
      if col == row || a.values[position] == 0.0 {
        continue
      }
      let high = if row > col { row } else { col }
      let low = if row < col { row } else { col }
      lower_rows[high].push(low)
    }
  }
  lower_rows
}

///|
/// Computes the elimination tree of a structurally symmetric sparse matrix.
///
/// The returned array stores parent indices in the convention used by sparse
/// Cholesky: `parent[j]` is the smallest row index `i > j` for which `L[i, j]`
/// is structurally non-zero, or `-1` if `j` is a root. The implementation
/// traverses the upper-triangular pattern and uses an independent ancestor
/// array for path compression, so the final parent links are not modified.
pub fn build_elimination_tree(a : @core.SparseMatrix[Double]) -> Array[Int32] {
  let n = match symbolic_matrix_size(a) {
    Ok(value) => value
    Err(_) => return []
  }
  if n == 0 {
    return []
  }

  let lower_rows = symbolic_lower_entries(a, n)
  let parent : Array[Int32] = Array::make(n, -1)
  let ancestor : Array[Int32] = Array::make(n, -1)
  for k = 0; k < n; k = k + 1 {
    for i in lower_rows[k] {
      let mut node = i
      while node >= 0 && node < k {
        let next = ancestor[node]
        ancestor[node] = k
        if next == -1 {
          parent[node] = k
        }
        node = next
      }
    }
  }
  parent
}
