///|
/// Aligned SELL-C-sigma plan and kernels.  Values live in a 64-byte aligned
/// `AlignedBlock` on Native (logical chunk fallback elsewhere); metadata is
/// stored in FixedArray form so native worker callbacks borrow it without
/// copying.

///|
pub struct HeroSellMatrix {
  rows : Int32
  cols : Int32
  sigma : Int32
  block_count : Int32
  padded_nnz : Int32
  values : AlignedBlock
  col_indices : FixedArray[Int32]
  slice_lengths : FixedArray[Int32]
  slice_offsets : FixedArray[Int32]
  row_lengths : FixedArray[Int32]
  row_permutation : FixedArray[Int32]
  inverse_permutation : FixedArray[Int32]
  fingerprint : Int64
  alignment_mode : AlignmentMode
  address_aligned : Bool
}

///|
fn hero_sell_fingerprint(
  rows : Int32,
  cols : Int32,
  sigma : Int32,
  row_lengths : Array[Int32],
  values : Array[Double],
) -> Int64 {
  let mut hash = 1469598103934665603L
  hash = ((hash ^ rows.to_int64()) * 1099511628211L) & 0x3FFF_FFFF_FFFF_FFFFL
  hash = ((hash ^ cols.to_int64()) * 1099511628211L) & 0x3FFF_FFFF_FFFF_FFFFL
  hash = ((hash ^ sigma.to_int64()) * 1099511628211L) & 0x3FFF_FFFF_FFFF_FFFFL
  for length in row_lengths {
    hash = ((hash ^ length.to_int64()) * 1099511628211L) &
      0x3FFF_FFFF_FFFF_FFFFL
  }
  for i = 0; i < values.length(); i = i + 1 {
    let zero_flag : Int64 = if values.unsafe_get(i) == 0.0 { 1L } else { 0L }
    hash = ((hash ^ zero_flag) * 1099511628211L) & 0x3FFF_FFFF_FFFF_FFFFL
  }
  hash
}

///|
fn hero_sell_build(
  rows : Int32,
  cols : Int32,
  sigma : Int32,
  values_array : Array[Double],
  col_array : Array[Int32],
  slice_lengths : Array[Int32],
  slice_offsets : Array[Int32],
  row_lengths : Array[Int32],
  row_permutation : Array[Int32],
  inverse_permutation : Array[Int32],
  fingerprint : Int64,
) -> Result[HeroSellMatrix, @core.SparseError] {
  let nnz = values_array.length()
  let block = match AlignedBlock::new(nnz) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let storage = block.storage
  let offset = block.offset
  for i = 0; i < nnz; i = i + 1 {
    storage.unsafe_set(offset + i, values_array.unsafe_get(i))
  }
  let block_count = slice_lengths.length()
  let padded_rows = block_count * sigma
  let padded_perm = FixedArray::make(padded_rows, -1)
  for i = 0; i < row_permutation.length(); i = i + 1 {
    padded_perm.unsafe_set(i, row_permutation.unsafe_get(i))
  }
  Ok(HeroSellMatrix::{
    rows,
    cols,
    sigma,
    block_count,
    padded_nnz: nnz,
    values: block,
    col_indices: hero_fixed_i32_from_array(col_array),
    slice_lengths: hero_fixed_i32_from_array(slice_lengths),
    slice_offsets: hero_fixed_i32_from_array(slice_offsets),
    row_lengths: hero_fixed_i32_from_array(row_lengths),
    row_permutation: padded_perm,
    inverse_permutation: hero_fixed_i32_from_array(inverse_permutation),
    fingerprint,
    alignment_mode: block.mode(),
    address_aligned: block.address_aligned(),
  })
}

///|
/// Converts a finite CSR matrix into an aligned SELL-C-sigma plan.
pub fn HeroSellMatrix::from_csr(
  csr : @core.SparseMatrix[Double],
  sigma : Int32,
) -> Result[HeroSellMatrix, @core.SparseError] {
  if sigma <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match runtime_validate_csr(csr) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let sell = match @core.csr_to_sell_checked(csr, sigma) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let rows = csr.row_ptr.length() - 1
  let fingerprint = hero_csr_content_fingerprint(csr)
  hero_sell_build(
    rows,
    csr.cols,
    sigma,
    sell.values,
    sell.col_indices,
    sell.slice_lengths,
    sell.slice_offsets,
    sell.row_lengths,
    sell.row_permutation,
    sell.inverse_permutation,
    fingerprint,
  )
}

///|
/// Converts an existing `SellMatrix` into an aligned plan, validating its
/// structure and finite values.
pub fn HeroSellMatrix::from_sell(
  sell : @core.SellMatrix,
) -> Result[HeroSellMatrix, @core.SparseError] {
  if sell.sigma <= 0 || sell.rows < 0 || sell.cols < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let block_count = sell.slice_lengths.length()
  if sell.row_lengths.length() != sell.rows ||
    sell.row_permutation.length() != sell.rows ||
    sell.inverse_permutation.length() != sell.rows ||
    sell.slice_offsets.length() != block_count + 1 ||
    sell.values.length() != sell.col_indices.length() ||
    sell.slice_offsets.length() == 0 ||
    sell.slice_offsets.unsafe_get(0) != 0 ||
    sell.slice_offsets.unsafe_get(block_count) != sell.values.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for block = 0; block < block_count; block = block + 1 {
    let start = sell.slice_offsets.unsafe_get(block)
    let end = sell.slice_offsets.unsafe_get(block + 1)
    let slice_len = sell.slice_lengths.unsafe_get(block)
    if start < 0 ||
      end < start ||
      slice_len < 0 ||
      end - start != slice_len * sell.sigma {
      return Err(@core.SparseError::DimensionMismatch)
    }
  }
  for value in sell.values {
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for pos = 0; pos < sell.col_indices.length(); pos = pos + 1 {
    let col = sell.col_indices.unsafe_get(pos)
    if col < 0 || col >= sell.cols {
      if sell.cols == 0 || col != 0 || sell.values.unsafe_get(pos) != 0.0 {
        return Err(@core.SparseError::DimensionMismatch)
      }
    }
  }
  let fingerprint = hero_sell_fingerprint(
    sell.rows,
    sell.cols,
    sell.sigma,
    sell.row_lengths,
    sell.values,
  )
  hero_sell_build(
    sell.rows,
    sell.cols,
    sell.sigma,
    sell.values,
    sell.col_indices,
    sell.slice_lengths,
    sell.slice_offsets,
    sell.row_lengths,
    sell.row_permutation,
    sell.inverse_permutation,
    fingerprint,
  )
}

///|
pub fn HeroSellMatrix::rows(self : HeroSellMatrix) -> Int32 {
  self.rows
}

///|
pub fn HeroSellMatrix::cols(self : HeroSellMatrix) -> Int32 {
  self.cols
}

///|
pub fn HeroSellMatrix::sigma(self : HeroSellMatrix) -> Int32 {
  self.sigma
}

///|
pub fn HeroSellMatrix::block_count(self : HeroSellMatrix) -> Int32 {
  self.block_count
}

///|
pub fn HeroSellMatrix::padded_nnz(self : HeroSellMatrix) -> Int32 {
  self.padded_nnz
}

///|
pub fn HeroSellMatrix::alignment_mode(self : HeroSellMatrix) -> AlignmentMode {
  self.alignment_mode
}

///|
pub fn HeroSellMatrix::is_address_aligned(self : HeroSellMatrix) -> Bool {
  self.address_aligned
}

///|
pub fn HeroSellMatrix::fingerprint(self : HeroSellMatrix) -> Int64 {
  self.fingerprint
}

///|
fn hero_spmv_sell_blocks_scalar(
  values : ArrayView[Double],
  values_offset : Int32,
  sigma : Int32,
  col_indices : ArrayView[Int32],
  slice_offsets : ArrayView[Int32],
  row_lengths : ArrayView[Int32],
  row_permutation : ArrayView[Int32],
  x : ArrayView[Double],
  y : FixedArray[Double],
  start_block : Int32,
  end_block : Int32,
) -> Bool {
  let mut finite = true
  for block = start_block; block < end_block; block = block + 1 {
    let block_start = slice_offsets.unsafe_get(block)
    for lane = 0; lane < sigma; lane = lane + 1 {
      let sorted_row = block * sigma + lane
      let old_row = row_permutation.unsafe_get(sorted_row)
      if old_row < 0 {
        continue
      }
      let row_length = row_lengths.unsafe_get(sorted_row)
      let mut sum = 0.0
      for slice = 0; slice < row_length; slice = slice + 1 {
        let pos = block_start + slice * sigma + lane
        sum = sum +
          values.unsafe_get(values_offset + pos) *
          x.unsafe_get(col_indices.unsafe_get(pos))
      }
      y.unsafe_set(old_row, sum)
      if !runtime_is_finite(sum) {
        finite = false
      }
    }
  }
  finite
}

///|
#warnings("-alert_experimental")
fn hero_spmv_sell_blocks_simd(
  values : ArrayView[Double],
  values_offset : Int32,
  sigma : Int32,
  col_indices : ArrayView[Int32],
  slice_lengths : ArrayView[Int32],
  slice_offsets : ArrayView[Int32],
  row_lengths : ArrayView[Int32],
  row_permutation : ArrayView[Int32],
  x : ArrayView[Double],
  y : FixedArray[Double],
  start_block : Int32,
  end_block : Int32,
) -> Bool {
  if sigma != 2 && sigma != 4 && sigma != 8 {
    return hero_spmv_sell_blocks_scalar(
      values, values_offset, sigma, col_indices, slice_offsets, row_lengths, row_permutation,
      x, y, start_block, end_block,
    )
  }
  let zero = @simd.f64x2_const(0.0, 0.0)
  let mut finite = true
  if sigma == 2 {
    for block = start_block; block < end_block; block = block + 1 {
      let base = slice_offsets.unsafe_get(block)
      let vbase = values_offset + base
      let slice_len = slice_lengths.unsafe_get(block)
      let mut acc0 = zero
      let mut acc1 = zero
      let mut slice = 0
      while slice + 1 < slice_len {
        let p0 = base + slice * 2
        let vp0 = vbase + slice * 2
        let v0 = @simd.f64x2_const(
          values.unsafe_get(vp0),
          values.unsafe_get(vp0 + 1),
        )
        let x0 = @simd.f64x2_const(
          x.unsafe_get(col_indices.unsafe_get(p0)),
          x.unsafe_get(col_indices.unsafe_get(p0 + 1)),
        )
        acc0 = @simd.f64x2_add(acc0, @simd.f64x2_mul(v0, x0))
        let p1 = p0 + 2
        let vp1 = vp0 + 2
        let v1 = @simd.f64x2_const(
          values.unsafe_get(vp1),
          values.unsafe_get(vp1 + 1),
        )
        let x1 = @simd.f64x2_const(
          x.unsafe_get(col_indices.unsafe_get(p1)),
          x.unsafe_get(col_indices.unsafe_get(p1 + 1)),
        )
        acc1 = @simd.f64x2_add(acc1, @simd.f64x2_mul(v1, x1))
        slice = slice + 2
      }
      if slice < slice_len {
        let p = base + slice * 2
        let vp = vbase + slice * 2
        let v = @simd.f64x2_const(
          values.unsafe_get(vp),
          values.unsafe_get(vp + 1),
        )
        let xv = @simd.f64x2_const(
          x.unsafe_get(col_indices.unsafe_get(p)),
          x.unsafe_get(col_indices.unsafe_get(p + 1)),
        )
        acc0 = @simd.f64x2_add(acc0, @simd.f64x2_mul(v, xv))
      }
      let sum0 = @simd.f64x2_extract_lane(acc0, 0) +
        @simd.f64x2_extract_lane(acc1, 0)
      let sum1 = @simd.f64x2_extract_lane(acc0, 1) +
        @simd.f64x2_extract_lane(acc1, 1)
      let row0 = row_permutation.unsafe_get(block * 2)
      let row1 = row_permutation.unsafe_get(block * 2 + 1)
      if row0 >= 0 {
        y.unsafe_set(row0, sum0)
        if !runtime_is_finite(sum0) {
          finite = false
        }
      }
      if row1 >= 0 {
        y.unsafe_set(row1, sum1)
        if !runtime_is_finite(sum1) {
          finite = false
        }
      }
    }
  } else if sigma == 4 {
    for block = start_block; block < end_block; block = block + 1 {
      let base = slice_offsets.unsafe_get(block)
      let vbase = values_offset + base
      let slice_len = slice_lengths.unsafe_get(block)
      let mut acc01 = zero
      let mut acc23 = zero
      for slice = 0; slice < slice_len; slice = slice + 1 {
        let p = base + slice * 4
        let vp = vbase + slice * 4
        let v01 = @simd.f64x2_const(
          values.unsafe_get(vp),
          values.unsafe_get(vp + 1),
        )
        let x01 = @simd.f64x2_const(
          x.unsafe_get(col_indices.unsafe_get(p)),
          x.unsafe_get(col_indices.unsafe_get(p + 1)),
        )
        acc01 = @simd.f64x2_add(acc01, @simd.f64x2_mul(v01, x01))
        let v23 = @simd.f64x2_const(
          values.unsafe_get(vp + 2),
          values.unsafe_get(vp + 3),
        )
        let x23 = @simd.f64x2_const(
          x.unsafe_get(col_indices.unsafe_get(p + 2)),
          x.unsafe_get(col_indices.unsafe_get(p + 3)),
        )
        acc23 = @simd.f64x2_add(acc23, @simd.f64x2_mul(v23, x23))
      }
      let row_base = block * 4
      let row0 = row_permutation.unsafe_get(row_base)
      let row1 = row_permutation.unsafe_get(row_base + 1)
      let row2 = row_permutation.unsafe_get(row_base + 2)
      let row3 = row_permutation.unsafe_get(row_base + 3)
      if row0 >= 0 {
        let value = @simd.f64x2_extract_lane(acc01, 0)
        y.unsafe_set(row0, value)
        if !runtime_is_finite(value) {
          finite = false
        }
      }
      if row1 >= 0 {
        let value = @simd.f64x2_extract_lane(acc01, 1)
        y.unsafe_set(row1, value)
        if !runtime_is_finite(value) {
          finite = false
        }
      }
      if row2 >= 0 {
        let value = @simd.f64x2_extract_lane(acc23, 0)
        y.unsafe_set(row2, value)
        if !runtime_is_finite(value) {
          finite = false
        }
      }
      if row3 >= 0 {
        let value = @simd.f64x2_extract_lane(acc23, 1)
        y.unsafe_set(row3, value)
        if !runtime_is_finite(value) {
          finite = false
        }
      }
    }
  } else {
    for block = start_block; block < end_block; block = block + 1 {
      let base = slice_offsets.unsafe_get(block)
      let vbase = values_offset + base
      let slice_len = slice_lengths.unsafe_get(block)
      let mut acc01 = zero
      let mut acc23 = zero
      let mut acc45 = zero
      let mut acc67 = zero
      for slice = 0; slice < slice_len; slice = slice + 1 {
        let p = base + slice * 8
        let vp = vbase + slice * 8
        let v01 = @simd.f64x2_const(
          values.unsafe_get(vp),
          values.unsafe_get(vp + 1),
        )
        let x01 = @simd.f64x2_const(
          x.unsafe_get(col_indices.unsafe_get(p)),
          x.unsafe_get(col_indices.unsafe_get(p + 1)),
        )
        acc01 = @simd.f64x2_add(acc01, @simd.f64x2_mul(v01, x01))
        let v23 = @simd.f64x2_const(
          values.unsafe_get(vp + 2),
          values.unsafe_get(vp + 3),
        )
        let x23 = @simd.f64x2_const(
          x.unsafe_get(col_indices.unsafe_get(p + 2)),
          x.unsafe_get(col_indices.unsafe_get(p + 3)),
        )
        acc23 = @simd.f64x2_add(acc23, @simd.f64x2_mul(v23, x23))
        let v45 = @simd.f64x2_const(
          values.unsafe_get(vp + 4),
          values.unsafe_get(vp + 5),
        )
        let x45 = @simd.f64x2_const(
          x.unsafe_get(col_indices.unsafe_get(p + 4)),
          x.unsafe_get(col_indices.unsafe_get(p + 5)),
        )
        acc45 = @simd.f64x2_add(acc45, @simd.f64x2_mul(v45, x45))
        let v67 = @simd.f64x2_const(
          values.unsafe_get(vp + 6),
          values.unsafe_get(vp + 7),
        )
        let x67 = @simd.f64x2_const(
          x.unsafe_get(col_indices.unsafe_get(p + 6)),
          x.unsafe_get(col_indices.unsafe_get(p + 7)),
        )
        acc67 = @simd.f64x2_add(acc67, @simd.f64x2_mul(v67, x67))
      }
      let row_base = block * 8
      let row0 = row_permutation.unsafe_get(row_base)
      if row0 >= 0 {
        let value = @simd.f64x2_extract_lane(acc01, 0)
        y.unsafe_set(row0, value)
        if !runtime_is_finite(value) {
          finite = false
        }
      }
      let row1 = row_permutation.unsafe_get(row_base + 1)
      if row1 >= 0 {
        let value = @simd.f64x2_extract_lane(acc01, 1)
        y.unsafe_set(row1, value)
        if !runtime_is_finite(value) {
          finite = false
        }
      }
      let row2 = row_permutation.unsafe_get(row_base + 2)
      if row2 >= 0 {
        let value = @simd.f64x2_extract_lane(acc23, 0)
        y.unsafe_set(row2, value)
        if !runtime_is_finite(value) {
          finite = false
        }
      }
      let row3 = row_permutation.unsafe_get(row_base + 3)
      if row3 >= 0 {
        let value = @simd.f64x2_extract_lane(acc23, 1)
        y.unsafe_set(row3, value)
        if !runtime_is_finite(value) {
          finite = false
        }
      }
      let row4 = row_permutation.unsafe_get(row_base + 4)
      if row4 >= 0 {
        let value = @simd.f64x2_extract_lane(acc45, 0)
        y.unsafe_set(row4, value)
        if !runtime_is_finite(value) {
          finite = false
        }
      }
      let row5 = row_permutation.unsafe_get(row_base + 5)
      if row5 >= 0 {
        let value = @simd.f64x2_extract_lane(acc45, 1)
        y.unsafe_set(row5, value)
        if !runtime_is_finite(value) {
          finite = false
        }
      }
      let row6 = row_permutation.unsafe_get(row_base + 6)
      if row6 >= 0 {
        let value = @simd.f64x2_extract_lane(acc67, 0)
        y.unsafe_set(row6, value)
        if !runtime_is_finite(value) {
          finite = false
        }
      }
      let row7 = row_permutation.unsafe_get(row_base + 7)
      if row7 >= 0 {
        let value = @simd.f64x2_extract_lane(acc67, 1)
        y.unsafe_set(row7, value)
        if !runtime_is_finite(value) {
          finite = false
        }
      }
    }
  }
  finite
}

///|
#warnings("-alert_experimental")
fn hero_spmv_sell_callback_simd() -> FuncRef[
  (
    Int32,
    Int32,
    Int32,
    Int32,
    FixedArray[Double],
    Int32,
    Int32,
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Double],
    FixedArray[Double],
    FixedArray[Int32],
  ) -> Unit,
] {
  fn(
    chunk : Int32,
    worker : Int32,
    start_block : Int32,
    end_block : Int32,
    values : FixedArray[Double],
    values_offset : Int32,
    sigma : Int32,
    col_indices : FixedArray[Int32],
    slice_lengths : FixedArray[Int32],
    slice_offsets : FixedArray[Int32],
    row_lengths : FixedArray[Int32],
    row_permutation : FixedArray[Int32],
    x : FixedArray[Double],
    y : FixedArray[Double],
    status : FixedArray[Int32],
  ) {
    let _ = worker
    let ok = hero_spmv_sell_blocks_simd(
      values[:],
      values_offset,
      sigma,
      col_indices[:],
      slice_lengths[:],
      slice_offsets[:],
      row_lengths[:],
      row_permutation[:],
      x[:],
      y,
      start_block,
      end_block,
    )
    if !ok {
      status.unsafe_set(chunk, 1)
    }
  }
}

///|
fn hero_spmv_sell_callback_scalar() -> FuncRef[
  (
    Int32,
    Int32,
    Int32,
    Int32,
    FixedArray[Double],
    Int32,
    Int32,
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Double],
    FixedArray[Double],
    FixedArray[Int32],
  ) -> Unit,
] {
  fn(
    chunk : Int32,
    worker : Int32,
    start_block : Int32,
    end_block : Int32,
    values : FixedArray[Double],
    values_offset : Int32,
    sigma : Int32,
    col_indices : FixedArray[Int32],
    _slice_lengths : FixedArray[Int32],
    slice_offsets : FixedArray[Int32],
    row_lengths : FixedArray[Int32],
    row_permutation : FixedArray[Int32],
    x : FixedArray[Double],
    y : FixedArray[Double],
    status : FixedArray[Int32],
  ) {
    let _ = worker
    let ok = hero_spmv_sell_blocks_scalar(
      values[:],
      values_offset,
      sigma,
      col_indices[:],
      slice_offsets[:],
      row_lengths[:],
      row_permutation[:],
      x[:],
      y,
      start_block,
      end_block,
    )
    if !ok {
      status.unsafe_set(chunk, 1)
    }
  }
}
