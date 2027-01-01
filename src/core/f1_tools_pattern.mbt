///|
priv enum F1PatternOperation {
  F1Union
  F1Intersection
  F1Difference
}

///|
fn[T : Add + Zero + One + Eq] f1_pattern_operation(
  a : SparseMatrix[T],
  b : SparseMatrix[T],
  operation : F1PatternOperation,
  keep_values : Bool,
) -> Result[SparseMatrix[T], SparseError] {
  let left = match normalize_sparse_matrix(a) {
    Ok(matrix) => matrix
    Err(error) => return Err(error)
  }
  let right = match normalize_sparse_matrix(b) {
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
    while left_pos < left_end || right_pos < right_end {
      if left_pos < left_end &&
        right_pos < right_end &&
        left.col_indices[left_pos] == right.col_indices[right_pos] {
        let col = left.col_indices[left_pos]
        match operation {
          F1Union | F1Intersection => {
            values.push(
              if keep_values {
                left.values[left_pos]
              } else {
                One::one()
              },
            )
            col_indices.push(col)
          }
          F1Difference => ()
        }
        left_pos = left_pos + 1
        right_pos = right_pos + 1
      } else if right_pos >= right_end ||
        (
          left_pos < left_end &&
          left.col_indices[left_pos] < right.col_indices[right_pos]
        ) {
        let col = left.col_indices[left_pos]
        match operation {
          F1Union | F1Difference => {
            values.push(
              if keep_values {
                left.values[left_pos]
              } else {
                One::one()
              },
            )
            col_indices.push(col)
          }
          F1Intersection => ()
        }
        left_pos = left_pos + 1
      } else {
        let col = right.col_indices[right_pos]
        match operation {
          F1Union => {
            values.push(
              if keep_values {
                right.values[right_pos]
              } else {
                One::one()
              },
            )
            col_indices.push(col)
          }
          F1Intersection | F1Difference => ()
        }
        right_pos = right_pos + 1
      }
    }
    row_ptr[row + 1] = values.length()
  }
  Ok(SparseMatrix::{ values, col_indices, row_ptr, cols: left.cols, })
}

///|
/// Union of two CSR sparsity patterns after canonicalizing both inputs.
///
/// Duplicate coordinates are merged and exact zeros are removed before the
/// set operation. When `keep_values` is `true`, a position shared by both
/// inputs keeps the left operand's value and a right-only position keeps the
/// right value; when `false`, every selected position stores `One::one()`.
/// Dimension mismatches (including explicit column counts) and malformed CSR
/// storage return `Err(DimensionMismatch)`. Row counts and explicit `cols`
/// are preserved, including rectangular and zero-column matrices.
pub fn[T : Add + Zero + One + Eq] pattern_union(
  a : SparseMatrix[T],
  b : SparseMatrix[T],
  keep_values : Bool,
) -> Result[SparseMatrix[T], SparseError] {
  f1_pattern_operation(a, b, F1Union, keep_values)
}

///|
/// Intersection of two CSR sparsity patterns after canonicalizing both inputs.
///
/// Selected positions store the left operand's value when `keep_values` is
/// `true` and `One::one()` otherwise. Dimension mismatches and malformed CSR
/// storage return `Err(DimensionMismatch)`; explicit `cols` and rows are
/// preserved.
pub fn[T : Add + Zero + One + Eq] pattern_intersection(
  a : SparseMatrix[T],
  b : SparseMatrix[T],
  keep_values : Bool,
) -> Result[SparseMatrix[T], SparseError] {
  f1_pattern_operation(a, b, F1Intersection, keep_values)
}

///|
/// Difference `A \ B` of two CSR sparsity patterns after canonicalizing both
/// inputs.
///
/// Selected positions store the left operand's value when `keep_values` is
/// `true` and `One::one()` otherwise. Dimension mismatches and malformed CSR
/// storage return `Err(DimensionMismatch)`; explicit `cols` and rows are
/// preserved.
pub fn[T : Add + Zero + One + Eq] pattern_difference(
  a : SparseMatrix[T],
  b : SparseMatrix[T],
  keep_values : Bool,
) -> Result[SparseMatrix[T], SparseError] {
  f1_pattern_operation(a, b, F1Difference, keep_values)
}
