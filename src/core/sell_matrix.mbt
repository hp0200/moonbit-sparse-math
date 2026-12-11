///|
/// Sell-C-sigma sparse matrix storage for a Double matrix.
///
/// Rows are sorted by decreasing nonzero count and grouped into blocks of
/// `sigma` rows. Within a block, entries are flattened slice-major:
/// `slice_offsets[block] + slice * sigma + lane`.
pub(all) struct SellMatrix {
  values : Array[Double]
  col_indices : Array[Int32]
  slice_lengths : Array[Int32]
  slice_offsets : Array[Int32]
  row_lengths : Array[Int32]
  row_permutation : Array[Int32]
  inverse_permutation : Array[Int32]
  rows : Int32
  sigma : Int32
}

///|
fn sell_empty(rows : Int32, sigma : Int32) -> SellMatrix {
  SellMatrix::{
    values: [],
    col_indices: [],
    slice_lengths: [],
    slice_offsets: [0],
    row_lengths: [],
    row_permutation: [],
    inverse_permutation: [],
    rows,
    sigma,
  }
}

///|
/// Converts a CSR matrix to Sell-C-sigma layout.
///
/// Rows are sorted by descending nonzero count; equal lengths retain ascending
/// original row order. Each block is padded to `sigma` lanes and to the block's
/// maximum slice length. Padding values are zero and padding columns use 0.
pub fn csr_to_sell(csr : SparseMatrix[Double], sigma : Int32) -> SellMatrix {
  let rows = csr.row_ptr.length() - 1
  if sigma <= 0 {
    return sell_empty(rows, sigma)
  }

  let entries : Array[(Int32, Int32)] = []
  for row = 0; row < rows; row = row + 1 {
    let length = csr.row_ptr[row + 1] - csr.row_ptr[row]
    entries.push((row, length))
  }
  entries.sort_by((left, right) => {
    if left.1 != right.1 {
      right.1.compare(left.1)
    } else {
      left.0.compare(right.0)
    }
  })

  let row_permutation : Array[Int32] = []
  let inverse_permutation = Array::make(rows, 0)
  let row_lengths : Array[Int32] = []
  for sorted_row = 0; sorted_row < rows; sorted_row = sorted_row + 1 {
    let old_row = entries[sorted_row].0
    let row_length = entries[sorted_row].1
    row_permutation.push(old_row)
    inverse_permutation[old_row] = sorted_row
    row_lengths.push(row_length)
  }

  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let slice_lengths : Array[Int32] = []
  let slice_offsets : Array[Int32] = [0]
  let mut sorted_row_start = 0
  while sorted_row_start < rows {
    let block_end = if sorted_row_start + sigma < rows {
      sorted_row_start + sigma
    } else {
      rows
    }
    let block_rows = block_end - sorted_row_start
    let mut slice_length = 0
    for lane = 0; lane < block_rows; lane = lane + 1 {
      let row_length = row_lengths[sorted_row_start + lane]
      if row_length > slice_length {
        slice_length = row_length
      }
    }
    slice_lengths.push(slice_length)

    for slice = 0; slice < slice_length; slice = slice + 1 {
      for lane = 0; lane < sigma; lane = lane + 1 {
        if lane < block_rows && slice < row_lengths[sorted_row_start + lane] {
          let old_row = row_permutation[sorted_row_start + lane]
          let csr_pos = csr.row_ptr[old_row] + slice
          values.push(csr.values[csr_pos])
          col_indices.push(csr.col_indices[csr_pos])
        } else {
          values.push(0.0)
          col_indices.push(0)
        }
      }
    }
    slice_offsets.push(values.length())
    sorted_row_start = block_end
  }

  SellMatrix::{
    values,
    col_indices,
    slice_lengths,
    slice_offsets,
    row_lengths,
    row_permutation,
    inverse_permutation,
    rows,
    sigma,
  }
}

///|
/// Scalar SpMV for Sell-C-sigma matrices.
///
/// The returned vector is in original row order. Padding entries are skipped
/// through `row_lengths`. Invalid dimensions or layouts return an empty array.
pub fn spmv_sell_scalar(sell : SellMatrix, x : Array[Double]) -> Array[Double] {
  if sell.sigma <= 0 || x.length() != sell.rows {
    return []
  }
  if sell.row_lengths.length() != sell.rows ||
    sell.row_permutation.length() != sell.rows ||
    sell.inverse_permutation.length() != sell.rows ||
    sell.slice_offsets.length() != sell.slice_lengths.length() + 1 {
    return []
  }

  let sorted_y = Array::make(sell.rows, 0.0)
  for sorted_row = 0; sorted_row < sell.rows; sorted_row = sorted_row + 1 {
    let block = sorted_row / sell.sigma
    let lane = sorted_row % sell.sigma
    let row_length = sell.row_lengths[sorted_row]
    if block < 0 ||
      block >= sell.slice_lengths.length() ||
      row_length < 0 ||
      row_length > sell.slice_lengths[block] {
      return []
    }

    let block_start = sell.slice_offsets[block]
    let mut sum = 0.0
    for slice = 0; slice < row_length; slice = slice + 1 {
      let position = block_start + slice * sell.sigma + lane
      if position < 0 ||
        position >= sell.values.length() ||
        position >= sell.col_indices.length() {
        return []
      }
      let col = sell.col_indices[position]
      if col < 0 || col >= x.length() {
        return []
      }
      sum = sum + sell.values[position] * x[col]
    }
    sorted_y[sorted_row] = sum
  }

  let y = Array::make(sell.rows, 0.0)
  for old_row = 0; old_row < sell.rows; old_row = old_row + 1 {
    let sorted_row = sell.inverse_permutation[old_row]
    if sorted_row < 0 || sorted_row >= sell.rows {
      return []
    }
    y[old_row] = sorted_y[sorted_row]
  }
  y
}
