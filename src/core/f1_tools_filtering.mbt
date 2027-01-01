///|
/// Removes stored entries whose magnitude is strictly below `threshold`.
///
/// The threshold must be finite and non-negative; otherwise
/// `Err(NumericalBreakdown)` is returned. Malformed CSR storage returns
/// `Err(DimensionMismatch)`, non-finite stored magnitudes return
/// `Err(NumericalBreakdown)`, and the remaining entries keep their original
/// row and within-row order. Explicit `cols` and all row counts are preserved.
pub fn[T : SparseMagnitude] remove_below_threshold(
  csr : SparseMatrix[T],
  threshold : Double,
) -> Result[SparseMatrix[T], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  if !f1_is_finite_double(threshold) || threshold < 0.0 {
    return Err(NumericalBreakdown)
  }
  let rows = csr.row_ptr.length() - 1
  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(rows + 1, 0)
  for row = 0; row < rows; row = row + 1 {
    for position = csr.row_ptr[row]
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      let value = csr.values[position]
      let magnitude = SparseMagnitude::magnitude(value)
      if !f1_is_finite_double(magnitude) {
        return Err(NumericalBreakdown)
      }
      if magnitude >= threshold {
        values.push(value)
        col_indices.push(csr.col_indices[position])
      }
    }
    row_ptr[row + 1] = values.length()
  }
  Ok(SparseMatrix::{ values, col_indices, row_ptr, cols: csr.cols, })
}

///|
/// Removes stored entries equal to exact zero while preserving entry order.
///
/// Malformed CSR storage returns `Err(DimensionMismatch)`. Explicit `cols`,
/// row counts, duplicates, and the order of remaining entries are preserved.
pub fn[T : Zero + Eq] drop_exact_zeros(
  csr : SparseMatrix[T],
) -> Result[SparseMatrix[T], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(rows + 1, 0)
  for row = 0; row < rows; row = row + 1 {
    for position = csr.row_ptr[row]
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      let value = csr.values[position]
      if value != Zero::zero() {
        values.push(value)
        col_indices.push(csr.col_indices[position])
      }
    }
    row_ptr[row + 1] = values.length()
  }
  Ok(SparseMatrix::{ values, col_indices, row_ptr, cols: csr.cols, })
}

///|
/// Sorts each row by ascending column index without merging duplicates,
/// removing zeros, or changing the relative order of equal columns.
///
/// Malformed CSR storage returns `Err(DimensionMismatch)`. Explicit `cols`
/// and all rows are preserved.
pub fn[T] normalize_column_order(
  csr : SparseMatrix[T],
) -> Result[SparseMatrix[T], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(rows + 1, 0)
  for row = 0; row < rows; row = row + 1 {
    let start = csr.row_ptr[row]
    let end = csr.row_ptr[row + 1]
    let entries : Array[(Int32, Int32, T)] = []
    for position = start; position < end; position = position + 1 {
      entries.push(
        (csr.col_indices[position], position - start, csr.values[position]),
      )
    }
    entries.sort_by((left, right) => {
      if left.0 != right.0 {
        left.0.compare(right.0)
      } else {
        left.1.compare(right.1)
      }
    })
    for entry in entries {
      values.push(entry.2)
      col_indices.push(entry.0)
    }
    row_ptr[row + 1] = values.length()
  }
  Ok(SparseMatrix::{ values, col_indices, row_ptr, cols: csr.cols, })
}

///|
/// Merges duplicate coordinates within each row by summing their values.
///
/// Values for equal columns are added in their original stored order. The
/// result has strictly increasing column indices per row, but exact zeros
/// (including single explicit zeros and cancelled duplicate sums) are kept;
/// apply `drop_exact_zeros` or use `normalize_sparse_matrix` to remove them.
/// Malformed CSR storage returns `Err(DimensionMismatch)`. Explicit `cols` and
/// row counts are preserved.
pub fn[T : Add] merge_duplicate_coordinates(
  csr : SparseMatrix[T],
) -> Result[SparseMatrix[T], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(rows + 1, 0)
  for row = 0; row < rows; row = row + 1 {
    let start = csr.row_ptr[row]
    let end = csr.row_ptr[row + 1]
    let entries : Array[(Int32, Int32, T)] = []
    for position = start; position < end; position = position + 1 {
      entries.push(
        (csr.col_indices[position], position - start, csr.values[position]),
      )
    }
    entries.sort_by((left, right) => {
      if left.0 != right.0 {
        left.0.compare(right.0)
      } else {
        left.1.compare(right.1)
      }
    })
    let mut index = 0
    while index < entries.length() {
      let col = entries[index].0
      let mut total = entries[index].2
      index = index + 1
      while index < entries.length() && entries[index].0 == col {
        total = total + entries[index].2
        index = index + 1
      }
      values.push(total)
      col_indices.push(col)
    }
    row_ptr[row + 1] = values.length()
  }
  Ok(SparseMatrix::{ values, col_indices, row_ptr, cols: csr.cols, })
}

///|
/// Canonicalizes a CSR matrix: sorts each row by column, merges duplicate
/// coordinates by summing them in stored order, and removes exact zeros.
///
/// Malformed CSR storage returns `Err(DimensionMismatch)`. Explicit `cols` and
/// row counts are preserved.
pub fn[T : Add + Zero + Eq] normalize_sparse_matrix(
  csr : SparseMatrix[T],
) -> Result[SparseMatrix[T], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(rows + 1, 0)
  for row = 0; row < rows; row = row + 1 {
    let start = csr.row_ptr[row]
    let end = csr.row_ptr[row + 1]
    let entries : Array[(Int32, Int32, T)] = []
    for position = start; position < end; position = position + 1 {
      entries.push(
        (csr.col_indices[position], position - start, csr.values[position]),
      )
    }
    entries.sort_by((left, right) => {
      if left.0 != right.0 {
        left.0.compare(right.0)
      } else {
        left.1.compare(right.1)
      }
    })
    let mut index = 0
    while index < entries.length() {
      let col = entries[index].0
      let mut total = entries[index].2
      index = index + 1
      while index < entries.length() && entries[index].0 == col {
        total = total + entries[index].2
        index = index + 1
      }
      if total != Zero::zero() {
        values.push(total)
        col_indices.push(col)
      }
    }
    row_ptr[row + 1] = values.length()
  }
  Ok(SparseMatrix::{ values, col_indices, row_ptr, cols: csr.cols, })
}

///|
/// Checks whether every row has strictly increasing column indices.
///
/// Duplicate columns in a row make the result `false`. Malformed CSR storage
/// returns `Err(DimensionMismatch)`.
pub fn[T] is_columns_sorted(csr : SparseMatrix[T]) -> Result[Bool, SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  for row = 0; row < rows; row = row + 1 {
    for position = csr.row_ptr[row] + 1
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      if csr.col_indices[position] <= csr.col_indices[position - 1] {
        return Ok(false)
      }
    }
  }
  Ok(true)
}
