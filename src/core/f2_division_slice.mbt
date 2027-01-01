///|
/// Protected elementwise division on the intersection of canonical supports.
///
/// Both inputs are canonicalized first: duplicate coordinates are merged by
/// summing in stored order and exact zeros are removed. Only coordinates
/// present in both canonical nonzero patterns are emitted, and the result is
/// `numerator / denominator` at those positions. Numerator-only or
/// denominator-only positions are silently filtered out (they represent a
/// missing/zero denominator, so no division is attempted); explicit zero
/// denominator entries and duplicate denominator sums that cancel to zero are
/// likewise filtered rather than raising an error. Structure mismatch in rows
/// or explicit `cols`, or malformed CSR storage, returns
/// `Err(DimensionMismatch)`. Rows, explicit `cols`, and column ordering of the
/// canonical left input are preserved.
pub fn[T : SparseField + Eq] elementwise_div(
  numerator : SparseMatrix[T],
  denominator : SparseMatrix[T],
) -> Result[SparseMatrix[T], SparseError] {
  let left = match normalize_sparse_matrix(numerator) {
    Ok(matrix) => matrix
    Err(error) => return Err(error)
  }
  let right = match normalize_sparse_matrix(denominator) {
    Ok(matrix) => matrix
    Err(error) => return Err(error)
  }
  let rows = left.row_ptr.length() - 1
  if rows != right.row_ptr.length() - 1 || left.cols != right.cols {
    return Err(DimensionMismatch)
  }
  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(rows + 1, 0)
  for row = 0; row < rows; row = row + 1 {
    let mut left_pos = left.row_ptr[row]
    let left_end = left.row_ptr[row + 1]
    let mut right_pos = right.row_ptr[row]
    let right_end = right.row_ptr[row + 1]
    while left_pos < left_end && right_pos < right_end {
      let left_col = left.col_indices[left_pos]
      let right_col = right.col_indices[right_pos]
      if left_col == right_col {
        if right.values[right_pos] != Zero::zero() {
          let value = left.values[left_pos] / right.values[right_pos]
          if value != Zero::zero() {
            values.push(value)
            col_indices.push(left_col)
          }
        }
        left_pos = left_pos + 1
        right_pos = right_pos + 1
      } else if left_col < right_col {
        left_pos = left_pos + 1
      } else {
        right_pos = right_pos + 1
      }
    }
    row_ptr[row + 1] = values.length()
  }
  Ok(SparseMatrix::{ values, col_indices, row_ptr, cols: left.cols, })
}

///|
/// Extracted submatrix together with its original row and column mappings.
///
/// `row_indices` maps each output row to the source row index and
/// `col_indices` maps each output column to the source column index. Range
/// slices produce ascending ranges; index-set extraction preserves the
/// requested order and any repeated indices.
pub(all) struct SparseSubmatrix[T] {
  matrix : SparseMatrix[T]
  row_indices : Array[Int32]
  col_indices : Array[Int32]
}

///|
fn f2_range_indices(start : Int32, end : Int32) -> Array[Int32] {
  let indices : Array[Int32] = []
  for index = start; index < end; index = index + 1 {
    indices.push(index)
  }
  indices
}

///|
/// Extracts the half-open submatrix `rows[row_start..row_end)` and
/// `cols[col_start..col_end)` from CSR storage.
///
/// Bounds must satisfy `0 <= row_start <= row_end <= rows` and
/// `0 <= col_start <= col_end <= csr.cols`; malformed CSR storage or invalid
/// ranges return `Err(DimensionMismatch)`. The result has
/// `row_end - row_start` rows and explicit `col_end - col_start` columns,
/// preserving empty rows, zero-column slices, trailing empty columns, stored
/// duplicates, explicit zeros, and within-row order.
pub fn[T] slice_matrix(
  csr : SparseMatrix[T],
  row_start : Int32,
  row_end : Int32,
  col_start : Int32,
  col_end : Int32,
) -> Result[SparseMatrix[T], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  if row_start < 0 ||
    row_end < row_start ||
    row_end > rows ||
    col_start < 0 ||
    col_end < col_start ||
    col_end > csr.cols {
    return Err(DimensionMismatch)
  }
  let new_rows = row_end - row_start
  let new_cols = col_end - col_start
  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(new_rows + 1, 0)
  for new_row = 0; new_row < new_rows; new_row = new_row + 1 {
    let source_row = row_start + new_row
    for position = csr.row_ptr[source_row]
        position < csr.row_ptr[source_row + 1]
        position = position + 1 {
      let col = csr.col_indices[position]
      if col >= col_start && col < col_end {
        values.push(csr.values[position])
        col_indices.push(col - col_start)
      }
    }
    row_ptr[new_row + 1] = values.length()
  }
  Ok(SparseMatrix::{ values, col_indices, row_ptr, cols: new_cols, })
}

///|
/// Range slice variant returning the submatrix and original index mappings.
///
/// `row_indices` is `[row_start, row_end)` and `col_indices` is
/// `[col_start, col_end)`. Validation matches `slice_matrix`.
pub fn[T] slice_matrix_with_map(
  csr : SparseMatrix[T],
  row_start : Int32,
  row_end : Int32,
  col_start : Int32,
  col_end : Int32,
) -> Result[SparseSubmatrix[T], SparseError] {
  let matrix = match slice_matrix(csr, row_start, row_end, col_start, col_end) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(SparseSubmatrix::{
    matrix,
    row_indices: f2_range_indices(row_start, row_end),
    col_indices: f2_range_indices(col_start, col_end),
  })
}

///|
/// Extracts rows and columns selected by explicit index arrays.
///
/// Output rows follow `row_indices` order and output columns follow
/// `col_indices` order; repeated indices are allowed and duplicate output
/// rows/columns are produced. Every index must satisfy
/// `0 <= row_index < rows` or `0 <= col_index < csr.cols`; out-of-range or
/// negative indices and malformed CSR storage return
/// `Err(DimensionMismatch)`. The result has explicit `cols =
/// col_indices.length()` and `rows = row_indices.length()`, preserving stored
/// values (including duplicates and explicit zeros) found at each selected
/// source coordinate.
pub fn[T] submatrix_by_indices(
  csr : SparseMatrix[T],
  row_indices : Array[Int32],
  col_indices : Array[Int32],
) -> Result[SparseMatrix[T], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  for row_index in row_indices {
    if row_index < 0 || row_index >= rows {
      return Err(DimensionMismatch)
    }
  }
  for col_index in col_indices {
    if col_index < 0 || col_index >= csr.cols {
      return Err(DimensionMismatch)
    }
  }
  let new_rows = row_indices.length()
  let new_cols = col_indices.length()
  let values : Array[T] = []
  let output_col_indices : Array[Int32] = []
  let row_ptr = Array::make(new_rows + 1, 0)
  for output_row = 0; output_row < new_rows; output_row = output_row + 1 {
    let source_row = row_indices[output_row]
    let row_values : Map[Int32, Array[T]] = Map([])
    for position = csr.row_ptr[source_row]
        position < csr.row_ptr[source_row + 1]
        position = position + 1 {
      let col = csr.col_indices[position]
      match row_values.get(col) {
        Some(list) => list.push(csr.values[position])
        None => row_values.set(col, [csr.values[position]])
      }
    }
    for output_col = 0; output_col < new_cols; output_col = output_col + 1 {
      let source_col = col_indices[output_col]
      match row_values.get(source_col) {
        Some(list) =>
          for value in list {
            values.push(value)
            output_col_indices.push(output_col)
          }
        None => ()
      }
    }
    row_ptr[output_row + 1] = values.length()
  }
  Ok(SparseMatrix::{
    values,
    col_indices: output_col_indices,
    row_ptr,
    cols: new_cols,
  })
}

///|
/// Index-set slice variant returning the submatrix and original index mappings.
///
/// The mapping arrays are copies of `row_indices` and `col_indices`, preserving
/// requested order and duplicate indices. Validation matches
/// `submatrix_by_indices`.
pub fn[T] submatrix_by_indices_with_map(
  csr : SparseMatrix[T],
  row_indices : Array[Int32],
  col_indices : Array[Int32],
) -> Result[SparseSubmatrix[T], SparseError] {
  let matrix = match submatrix_by_indices(csr, row_indices, col_indices) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(SparseSubmatrix::{
    matrix,
    row_indices: row_indices.copy(),
    col_indices: col_indices.copy(),
  })
}
