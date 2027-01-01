///|
fn f1_sell_structure_valid(sell : SellMatrix) -> Bool {
  if sell.sigma <= 0 || sell.rows < 0 || sell.cols < 0 {
    return false
  }
  let rows = sell.rows
  if sell.row_lengths.length() != rows ||
    sell.row_permutation.length() != rows ||
    sell.inverse_permutation.length() != rows {
    return false
  }
  if sell.slice_offsets.length() != sell.slice_lengths.length() + 1 {
    return false
  }
  if sell.slice_offsets.length() == 0 || sell.slice_offsets[0] != 0 {
    return false
  }
  if sell.values.length() != sell.col_indices.length() {
    return false
  }
  let sigma64 = sell.sigma.to_int64()
  let expected_blocks = if rows == 0 {
    0L
  } else {
    (rows.to_int64() + sigma64 - 1L) / sigma64
  }
  if sell.slice_lengths.length().to_int64() != expected_blocks {
    return false
  }
  for block = 0; block < sell.slice_lengths.length(); block = block + 1 {
    let slice_length = sell.slice_lengths[block]
    let start = sell.slice_offsets[block]
    let end = sell.slice_offsets[block + 1]
    if slice_length < 0 ||
      start < 0 ||
      end < start ||
      end > sell.values.length() {
      return false
    }
    if (end - start).to_int64() != slice_length.to_int64() * sigma64 {
      return false
    }
  }
  if sell.slice_offsets[sell.slice_lengths.length()] != sell.values.length() {
    return false
  }
  let seen = Array::make(rows, false)
  for sorted_row = 0; sorted_row < rows; sorted_row = sorted_row + 1 {
    let old_row = sell.row_permutation[sorted_row]
    if old_row < 0 || old_row >= rows || seen[old_row] {
      return false
    }
    seen[old_row] = true
    if sell.inverse_permutation[old_row] != sorted_row {
      return false
    }
    let row_length = sell.row_lengths[sorted_row]
    let block = sorted_row / sell.sigma
    let lane = sorted_row % sell.sigma
    if row_length < 0 ||
      block < 0 ||
      block >= sell.slice_lengths.length() ||
      row_length > sell.slice_lengths[block] {
      return false
    }
    let block_start = sell.slice_offsets[block]
    for slice = 0; slice < row_length; slice = slice + 1 {
      let position = block_start + slice * sell.sigma + lane
      if position < 0 ||
        position >= sell.values.length() ||
        position >= sell.col_indices.length() {
        return false
      }
      let col = sell.col_indices[position]
      if col < 0 || col >= sell.cols {
        return false
      }
    }
  }
  true
}

///|
fn f1_sell_to_csr_build(sell : SellMatrix) -> SparseMatrix[Double] {
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  let sigma = sell.sigma
  for old_row = 0; old_row < sell.rows; old_row = old_row + 1 {
    let sorted_row = sell.inverse_permutation[old_row]
    let block = sorted_row / sigma
    let lane = sorted_row % sigma
    let row_length = sell.row_lengths[sorted_row]
    let block_start = sell.slice_offsets[block]
    for slice = 0; slice < row_length; slice = slice + 1 {
      let position = block_start + slice * sigma + lane
      values.push(sell.values[position])
      col_indices.push(sell.col_indices[position])
    }
    row_ptr.push(values.length())
  }
  SparseMatrix::{ values, col_indices, row_ptr, cols: sell.cols, }
}

///|
/// Converts Sell-C-sigma storage back to CSR, restoring original row order.
///
/// Padding entries are skipped through `row_lengths`, so values, column
/// indices, duplicate/order semantics of the source rows, explicit `cols`,
/// rectangular shapes, trailing empty columns, zero rows, and zero columns
/// are preserved round-trip with `csr_to_sell`. Malformed SELL layout returns
/// an empty CSR matrix; use `sell_to_csr_checked` for
/// `Err(DimensionMismatch)`.
pub fn sell_to_csr(sell : SellMatrix) -> SparseMatrix[Double] {
  if !f1_sell_structure_valid(sell) {
    return SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], cols: 0, }
  }
  f1_sell_to_csr_build(sell)
}

///|
/// Validates SELL layout before converting it back to CSR.
///
/// Checks `sigma > 0`, non-negative `rows`/`cols`, matching row metadata
/// lengths, block count and slice offsets, permutation consistency, row
/// lengths within slice bounds, and every emitted column index in
/// `0..<cols`. Invalid input returns `Err(DimensionMismatch)`.
pub fn sell_to_csr_checked(
  sell : SellMatrix,
) -> Result[SparseMatrix[Double], SparseError] {
  if !f1_sell_structure_valid(sell) {
    return Err(DimensionMismatch)
  }
  Ok(f1_sell_to_csr_build(sell))
}
