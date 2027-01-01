///|
/// Computes the Kronecker product `A ⊗ B` of two CSR matrices.
///
/// For `A` of shape `mA × nA` and `B` of shape `mB × nB`, the result has
/// explicit shape `(mA * mB) × (nA * nB)`: output entry
/// `(iA * mB + iB, jA * nB + jB)` equals `A[iA, jA] * B[iB, jB]`.
/// Inputs are canonicalized first (duplicate coordinates merged in stored
/// order, exact zeros removed), outputs are row-major with sorted column
/// indices, and exact-zero products are omitted. Rectangular, empty, and
/// zero-column inputs preserve their explicit dimensions; dimension products
/// that overflow `Int32` or malformed CSR storage return
/// `Err(DimensionMismatch)`.
pub fn[T : SparseRing + Eq] kronecker_product(
  a : SparseMatrix[T],
  b : SparseMatrix[T],
) -> Result[SparseMatrix[T], SparseError] {
  let left = match normalize_sparse_matrix(a) {
    Ok(matrix) => matrix
    Err(error) => return Err(error)
  }
  let right = match normalize_sparse_matrix(b) {
    Ok(matrix) => matrix
    Err(error) => return Err(error)
  }
  let a_rows = left.row_ptr.length() - 1
  let a_cols = left.cols
  let b_rows = right.row_ptr.length() - 1
  let b_cols = right.cols
  let result_rows64 = a_rows.to_int64() * b_rows.to_int64()
  let result_cols64 = a_cols.to_int64() * b_cols.to_int64()
  if result_rows64 > 2147483647L || result_cols64 > 2147483647L {
    return Err(DimensionMismatch)
  }
  let result_rows = result_rows64.to_int()
  let result_cols = result_cols64.to_int()
  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(result_rows + 1, 0)
  for a_row = 0; a_row < a_rows; a_row = a_row + 1 {
    let a_start = left.row_ptr[a_row]
    let a_end = left.row_ptr[a_row + 1]
    for b_row = 0; b_row < b_rows; b_row = b_row + 1 {
      let b_start = right.row_ptr[b_row]
      let b_end = right.row_ptr[b_row + 1]
      for a_position = a_start; a_position < a_end; a_position = a_position + 1 {
        let a_col = left.col_indices[a_position]
        let a_value = left.values[a_position]
        for b_position = b_start
            b_position < b_end
            b_position = b_position + 1 {
          let value = a_value * right.values[b_position]
          if value != Zero::zero() {
            values.push(value)
            col_indices.push(a_col * b_cols + right.col_indices[b_position])
          }
        }
      }
      row_ptr[a_row * b_rows + b_row + 1] = values.length()
    }
  }
  Ok(SparseMatrix::{ values, col_indices, row_ptr, cols: result_cols, })
}

///|
/// Placement metadata for one block in a block-diagonal assembly.
pub(all) struct BlockDiagonalEntry {
  row_offset : Int32
  col_offset : Int32
  rows : Int32
  cols : Int32
}

///|
/// Assembles multiple CSR matrices into a block-diagonal CSR matrix.
///
/// Blocks are placed in input order with `row_offset` and `col_offset` equal
/// to the cumulative dimensions of preceding blocks. Rectangular blocks,
/// empty-row blocks, zero-column blocks, and trailing empty columns are
/// preserved through the explicit total column count. Stored entries are
/// copied without reordering or normalization. An empty block list produces a
/// `0 × 0` matrix and empty metadata. Malformed block storage or total
/// dimension overflow returns `Err(DimensionMismatch)`.
pub fn[T] block_diagonal(
  blocks : Array[SparseMatrix[T]],
) -> Result[(SparseMatrix[T], Array[BlockDiagonalEntry]), SparseError] {
  let entries : Array[BlockDiagonalEntry] = []
  let mut total_rows64 = 0L
  let mut total_cols64 = 0L
  for block in blocks {
    if !csr_structure_valid(block) {
      return Err(DimensionMismatch)
    }
    let block_rows = block.row_ptr.length() - 1
    let row_offset = total_rows64.to_int()
    let col_offset = total_cols64.to_int()
    entries.push(BlockDiagonalEntry::{
      row_offset,
      col_offset,
      rows: block_rows,
      cols: block.cols,
    })
    total_rows64 = total_rows64 + block_rows.to_int64()
    total_cols64 = total_cols64 + block.cols.to_int64()
    if total_rows64 > 2147483647L || total_cols64 > 2147483647L {
      return Err(DimensionMismatch)
    }
  }
  let total_rows = total_rows64.to_int()
  let total_cols = total_cols64.to_int()
  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(total_rows + 1, 0)
  let mut row_cursor = 0
  for block_index = 0
      block_index < blocks.length()
      block_index = block_index + 1 {
    let block = blocks[block_index]
    let entry = entries[block_index]
    for local_row = 0; local_row < entry.rows; local_row = local_row + 1 {
      for position = block.row_ptr[local_row]
          position < block.row_ptr[local_row + 1]
          position = position + 1 {
        values.push(block.values[position])
        col_indices.push(block.col_indices[position] + entry.col_offset)
      }
      row_cursor = row_cursor + 1
      row_ptr[row_cursor] = values.length()
    }
  }
  Ok(
    (SparseMatrix::{ values, col_indices, row_ptr, cols: total_cols, }, entries),
  )
}
