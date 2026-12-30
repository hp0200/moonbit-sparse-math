///|
/// Block sparse row storage for dense `block_size * block_size` tiles.
///
/// `block_row_ptr` indexes `block_col_indices` and `blocks`. Blocks are stored
/// in row-major order and are zero-padded at matrix boundaries. Explicit zeros
/// inside a block represent empty cells and are removed by `bsr_to_csr`.
pub(all) struct BSRMatrix {
  block_size : Int32
  block_row_ptr : Array[Int32]
  block_col_indices : Array[Int32]
  blocks : Array[Array[Double]]
}

///|
fn bsr_empty(block_size : Int32) -> BSRMatrix {
  BSRMatrix::{
    block_size,
    block_row_ptr: [0],
    block_col_indices: [],
    blocks: [],
  }
}

///|
fn bsr_structure_valid(bsr : BSRMatrix) -> Bool {
  if bsr.block_size <= 0 || bsr.block_row_ptr.length() == 0 {
    return false
  }
  let block_area = bsr.block_size * bsr.block_size
  if block_area <= 0 {
    return false
  }
  let block_rows = bsr.block_row_ptr.length() - 1
  if bsr.block_row_ptr[0] != 0 ||
    bsr.block_row_ptr[block_rows] != bsr.block_col_indices.length() ||
    bsr.block_col_indices.length() != bsr.blocks.length() {
    return false
  }
  for block_row = 0; block_row < block_rows; block_row = block_row + 1 {
    let start = bsr.block_row_ptr[block_row]
    let end = bsr.block_row_ptr[block_row + 1]
    if start < 0 || end < start || end > bsr.blocks.length() {
      return false
    }
    for block_position = start
        block_position < end
        block_position = block_position + 1 {
      if bsr.blocks[block_position].length() < block_area {
        return false
      }
      if bsr.block_col_indices[block_position] < 0 {
        return false
      }
    }
  }
  true
}

///|
/// Converts a CSR matrix into fixed-size BSR blocks.
///
/// Nonzeros are grouped by `(row / block_size, col / block_size)`. Missing
/// cells and cells outside the original matrix dimensions are filled with
/// `0.0`, so every stored block has exactly `block_size * block_size` values.
pub fn csr_to_bsr(csr : SparseMatrix[Double], block_size : Int32) -> BSRMatrix {
  if block_size <= 0 {
    return bsr_empty(block_size)
  }

  let rows = csr.row_ptr.length() - 1
  if rows <= 0 {
    return bsr_empty(block_size)
  }
  if !csr_structure_valid(csr) {
    return bsr_empty(block_size)
  }

  let block_row_ptr : Array[Int32] = [0]
  let block_col_indices : Array[Int32] = []
  let blocks : Array[Array[Double]] = []
  let block_rows = (rows + block_size - 1) / block_size
  let block_area = block_size * block_size

  for block_row = 0; block_row < block_rows; block_row = block_row + 1 {
    let row_start = block_row * block_size
    let row_end = if row_start + block_size < rows {
      row_start + block_size
    } else {
      rows
    }

    let block_columns : Array[Int32] = []
    for row = row_start; row < row_end; row = row + 1 {
      for position = csr.row_ptr[row]
          position < csr.row_ptr[row + 1]
          position = position + 1 {
        let block_col = csr.col_indices[position] / block_size
        if !block_columns.contains(block_col) {
          block_columns.push(block_col)
        }
      }
    }
    block_columns.sort_by((left, right) => left.compare(right))

    for block_col in block_columns {
      let block = Array::make(block_area, 0.0)
      for row = row_start; row < row_end; row = row + 1 {
        let local_row = row - row_start
        for position = csr.row_ptr[row]
            position < csr.row_ptr[row + 1]
            position = position + 1 {
          let col = csr.col_indices[position]
          if col / block_size == block_col {
            let local_col = col % block_size
            let offset = local_row * block_size + local_col
            block[offset] = block[offset] + csr.values[position]
          }
        }
      }
      blocks.push(block)
      block_col_indices.push(block_col)
    }
    block_row_ptr.push(block_col_indices.length())
  }

  BSRMatrix::{ block_size, block_row_ptr, block_col_indices, blocks, }
}

///|
/// Validates a CSR matrix and block size before building BSR blocks.
///
/// Returns `Err(DimensionMismatch)` when `block_size <= 0` or the CSR storage
/// is malformed. Valid inputs produce the same result as `csr_to_bsr`.
pub fn csr_to_bsr_checked(
  csr : SparseMatrix[Double],
  block_size : Int32,
) -> Result[BSRMatrix, SparseError] {
  if block_size <= 0 || !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  Ok(csr_to_bsr(csr, block_size))
}

///|
/// Converts BSR storage back to CSR.
///
/// Every value inside a block is expanded to its original row and column, but
/// exact `0.0` values are omitted because they may come from block padding.
/// Trailing all-zero rows introduced by row padding are also removed.
pub fn bsr_to_csr(bsr : BSRMatrix) -> SparseMatrix[Double] {
  if bsr.block_size <= 0 || bsr.block_row_ptr.length() == 0 {
    return SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], }
  }

  let block_size = bsr.block_size
  let block_area = block_size * block_size
  if block_area <= 0 {
    return SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], }
  }
  let block_rows = bsr.block_row_ptr.length() - 1
  if block_rows < 0 ||
    bsr.block_row_ptr[0] != 0 ||
    bsr.block_row_ptr[block_rows] != bsr.block_col_indices.length() ||
    bsr.block_col_indices.length() != bsr.blocks.length() {
    return SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], }
  }

  let padded_rows = block_rows * block_size
  if padded_rows < 0 {
    return SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], }
  }
  let row_values : Array[Array[Double]] = []
  let row_cols : Array[Array[Int32]] = []
  for _row = 0; _row < padded_rows; _row = _row + 1 {
    row_values.push([])
    row_cols.push([])
  }

  for block_row = 0; block_row < block_rows; block_row = block_row + 1 {
    let start = bsr.block_row_ptr[block_row]
    let end = bsr.block_row_ptr[block_row + 1]
    if start < 0 || end < start || end > bsr.blocks.length() {
      return SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], }
    }
    for block_position = start
        block_position < end
        block_position = block_position + 1 {
      let block = bsr.blocks[block_position]
      if block.length() < block_area {
        return SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], }
      }
      let block_col = bsr.block_col_indices[block_position]
      if block_col < 0 {
        return SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], }
      }
      for local_row = 0; local_row < block_size; local_row = local_row + 1 {
        let row = block_row * block_size + local_row
        for local_col = 0; local_col < block_size; local_col = local_col + 1 {
          let value = block[local_row * block_size + local_col]
          if value != 0.0 {
            row_values[row].push(value)
            row_cols[row].push(block_col * block_size + local_col)
          }
        }
      }
    }
  }

  let mut last_nonempty_row = -1
  for row = 0; row < padded_rows; row = row + 1 {
    if row_values[row].length() > 0 {
      last_nonempty_row = row
    }
  }
  let rows = if last_nonempty_row >= 0 {
    last_nonempty_row + 1
  } else {
    padded_rows
  }

  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  for row = 0; row < rows; row = row + 1 {
    for i = 0; i < row_values[row].length(); i = i + 1 {
      values.push(row_values[row][i])
      col_indices.push(row_cols[row][i])
    }
    row_ptr.push(values.length())
  }

  SparseMatrix::{ values, col_indices, row_ptr, }
}

///|
/// Validates BSR storage before expanding it to CSR.
///
/// Returns `Err(DimensionMismatch)` for non-positive block sizes, empty or
/// non-monotonic `block_row_ptr`, mismatched block metadata lengths, undersized
/// blocks, or negative block column indices. Valid inputs produce the same
/// result as `bsr_to_csr`.
pub fn bsr_to_csr_checked(
  bsr : BSRMatrix,
) -> Result[SparseMatrix[Double], SparseError] {
  if !bsr_structure_valid(bsr) {
    return Err(DimensionMismatch)
  }
  Ok(bsr_to_csr(bsr))
}
