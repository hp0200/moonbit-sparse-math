///|
/// Sell-C-sigma sparse matrix storage for a Double matrix.
///
/// Rows are sorted by decreasing nonzero count and grouped into blocks of
/// `sigma` rows. Within a block, entries are flattened slice-major:
/// `slice_offsets[block] + slice * sigma + lane`.
///
/// Both square and rectangular matrices are supported. Like `SparseMatrix`,
/// `SellMatrix` stores `rows` but no separate logical column count; the
/// logical column span is inferred from the stored indices as
/// `max(col_indices) + 1`.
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
/// Accepts square and rectangular CSR storage. Rows are sorted by descending
/// nonzero count; equal lengths retain ascending original row order. Each
/// block is padded to `sigma` lanes and to the block's maximum slice length.
/// Padding values are zero and padding columns use 0. The logical column span
/// is inferred from the stored CSR columns, matching `cols(csr)`.
pub fn csr_to_sell(csr : SparseMatrix[Double], sigma : Int32) -> SellMatrix {
  let rows = csr.row_ptr.length() - 1
  if sigma <= 0 {
    return sell_empty(rows, sigma)
  }
  if rows < 0 || !csr_structure_valid(csr) {
    return sell_empty(if rows < 0 { 0 } else { rows }, sigma)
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
/// Validates a CSR matrix and `sigma` before converting to Sell-C-sigma.
///
/// Returns `Err(DimensionMismatch)` when `sigma <= 0` or the CSR storage is
/// malformed. Valid square and rectangular inputs produce the same result as
/// `csr_to_sell`.
pub fn csr_to_sell_checked(
  csr : SparseMatrix[Double],
  sigma : Int32,
) -> Result[SellMatrix, SparseError] {
  if sigma <= 0 || !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  Ok(csr_to_sell(csr, sigma))
}

///|
/// Validates SELL layout and the input vector length.
///
/// `x_len == rows` preserves the legacy square/common fast path. For
/// rectangular matrices, `x_len` must match the observed column span
/// `max(col_indices) + 1`, mirroring CSR SpMV validation.
fn sell_input_valid(sell : SellMatrix, x_len : Int32) -> Bool {
  if sell.sigma <= 0 || sell.rows < 0 {
    return false
  }
  if sell.row_lengths.length() != sell.rows ||
    sell.row_permutation.length() != sell.rows ||
    sell.inverse_permutation.length() != sell.rows ||
    sell.slice_offsets.length() != sell.slice_lengths.length() + 1 {
    return false
  }
  if x_len == sell.rows {
    return true
  }
  if x_len <= 0 {
    return false
  }
  let mut observed_columns : Int32 = 0
  for col in sell.col_indices {
    if col < 0 || col >= x_len {
      return false
    }
    if col + 1 > observed_columns {
      observed_columns = col + 1
    }
  }
  observed_columns == x_len
}

///|
/// Scalar SpMV for Sell-C-sigma matrices.
///
/// Supports square and rectangular matrices. The returned vector is in
/// original row order. `x` must have length `sell.rows` (legacy square/common
/// path) or match the observed column span `max(col_indices) + 1` for
/// rectangular matrices. Padding entries are skipped through `row_lengths`.
/// Invalid dimensions, layouts, or column indices return an empty array.
pub fn spmv_sell_scalar(sell : SellMatrix, x : Array[Double]) -> Array[Double] {
  if !sell_input_valid(sell, x.length()) {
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

///|
/// V128 SIMD SpMV for Sell-C-sigma matrices.
///
/// Supports square and rectangular matrices with the same input-length contract
/// as `spmv_sell_scalar`. Full two-row blocks use f64x2 multiply-add across
/// slices. A final partial block and matrices with `sigma != 2` fall back to
/// scalar computation.
#warnings("-alert_experimental")
pub fn spmv_sell_simd(sell : SellMatrix, x : Array[Double]) -> Array[Double] {
  if !sell_input_valid(sell, x.length()) {
    return []
  }
  if sell.sigma != 2 {
    return spmv_sell_scalar(sell, x)
  }

  let block_count = (sell.rows + 1) / 2
  if sell.slice_lengths.length() != block_count {
    return []
  }

  let sorted_y = Array::make(sell.rows, 0.0)
  let zero = @simd.f64x2_const(0.0, 0.0)
  for block = 0; block < block_count; block = block + 1 {
    let sorted_row_start = block * 2
    if sorted_row_start < 0 || sorted_row_start >= sell.rows {
      return []
    }
    let block_start = sell.slice_offsets[block]
    let slice_length = sell.slice_lengths[block]
    if slice_length < 0 {
      return []
    }

    if sorted_row_start + 1 < sell.rows {
      let second_row = sorted_row_start + 1
      let first_length = sell.row_lengths[sorted_row_start]
      let second_length = sell.row_lengths[second_row]
      if first_length < 0 ||
        second_length < 0 ||
        first_length > slice_length ||
        second_length > slice_length {
        return []
      }

      let block_end = block_start + slice_length * 2
      if block_start < 0 ||
        block_end < block_start ||
        block_end > sell.values.length() ||
        block_end > sell.col_indices.length() {
        return []
      }

      let mut first_acc = zero
      let mut second_acc = zero
      let mut slice = 0
      let mut position = block_start
      while slice + 1 < slice_length {
        let first_col = sell.col_indices[position]
        let second_col = sell.col_indices[position + 1]
        if first_col < 0 ||
          first_col >= x.length() ||
          second_col < 0 ||
          second_col >= x.length() {
          return []
        }
        first_acc = @simd.f64x2_add(
          first_acc,
          @simd.f64x2_mul(
            @simd.f64x2_const(sell.values[position], sell.values[position + 1]),
            @simd.f64x2_const(x[first_col], x[second_col]),
          ),
        )

        let next_position = position + 2
        let next_first_col = sell.col_indices[next_position]
        let next_second_col = sell.col_indices[next_position + 1]
        if next_first_col < 0 ||
          next_first_col >= x.length() ||
          next_second_col < 0 ||
          next_second_col >= x.length() {
          return []
        }
        second_acc = @simd.f64x2_add(
          second_acc,
          @simd.f64x2_mul(
            @simd.f64x2_const(
              sell.values[next_position],
              sell.values[next_position + 1],
            ),
            @simd.f64x2_const(x[next_first_col], x[next_second_col]),
          ),
        )
        slice = slice + 2
        position = position + 4
      }

      if slice < slice_length {
        let tail_first_col = sell.col_indices[position]
        let tail_second_col = sell.col_indices[position + 1]
        if tail_first_col < 0 ||
          tail_first_col >= x.length() ||
          tail_second_col < 0 ||
          tail_second_col >= x.length() {
          return []
        }
        first_acc = @simd.f64x2_add(
          first_acc,
          @simd.f64x2_mul(
            @simd.f64x2_const(sell.values[position], sell.values[position + 1]),
            @simd.f64x2_const(x[tail_first_col], x[tail_second_col]),
          ),
        )
      }
      let accumulator = @simd.f64x2_add(first_acc, second_acc)
      sorted_y[sorted_row_start] = @simd.f64x2_extract_lane(accumulator, 0)
      sorted_y[second_row] = @simd.f64x2_extract_lane(accumulator, 1)
    } else {
      let row_length = sell.row_lengths[sorted_row_start]
      if row_length < 0 || row_length > slice_length {
        return []
      }
      let mut sum = 0.0
      for slice = 0; slice < row_length; slice = slice + 1 {
        let position = block_start + slice * 2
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
      sorted_y[sorted_row_start] = sum
    }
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
