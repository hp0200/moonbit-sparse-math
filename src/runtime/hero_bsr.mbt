///|
/// Aligned BSR plan and kernels.  All blocks are flattened into one contiguous
/// 64-byte aligned `AlignedBlock` (row-major within each block).

///|
pub struct HeroBsrMatrix {
  rows : Int32
  cols : Int32
  block_size : Int32
  block_rows : Int32
  block_count : Int32
  padded_nnz : Int32
  block_row_ptr : FixedArray[Int32]
  block_col_indices : FixedArray[Int32]
  values : AlignedBlock
  fingerprint : Int64
  alignment_mode : AlignmentMode
  address_aligned : Bool
}

///|
fn hero_bsr_build(
  rows : Int32,
  cols : Int32,
  block_size : Int32,
  block_rows : Int32,
  block_row_ptr : Array[Int32],
  block_col_indices : Array[Int32],
  values_array : Array[Double],
  fingerprint : Int64,
) -> Result[HeroBsrMatrix, @core.SparseError] {
  let block = match AlignedBlock::new(values_array.length()) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let storage = block.storage
  let offset = block.offset
  for i = 0; i < values_array.length(); i = i + 1 {
    storage.unsafe_set(offset + i, values_array.unsafe_get(i))
  }
  Ok(HeroBsrMatrix::{
    rows,
    cols,
    block_size,
    block_rows,
    block_count: block_col_indices.length(),
    padded_nnz: values_array.length(),
    block_row_ptr: hero_fixed_i32_from_array(block_row_ptr),
    block_col_indices: hero_fixed_i32_from_array(block_col_indices),
    values: block,
    fingerprint,
    alignment_mode: block.mode(),
    address_aligned: block.address_aligned(),
  })
}

///|
/// Converts a finite CSR matrix into an aligned BSR plan.
pub fn HeroBsrMatrix::from_csr(
  csr : @core.SparseMatrix[Double],
  block_size : Int32,
) -> Result[HeroBsrMatrix, @core.SparseError] {
  if block_size <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match runtime_validate_csr(csr) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let bsr = match @core.csr_to_bsr_checked(csr, block_size) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let rows = csr.row_ptr.length() - 1
  if rows == 0 {
    return hero_bsr_build(
      rows,
      csr.cols,
      block_size,
      0,
      bsr.block_row_ptr,
      bsr.block_col_indices,
      [],
      hero_csr_content_fingerprint(csr),
    )
  }
  let block_rows = bsr.block_row_ptr.length() - 1
  let area = block_size * block_size
  let values_array = Array::make(bsr.blocks.length() * area, 0.0)
  for block_index = 0
      block_index < bsr.blocks.length()
      block_index = block_index + 1 {
    let block = bsr.blocks.unsafe_get(block_index)
    if block.length() < area {
      return Err(@core.SparseError::DimensionMismatch)
    }
    for cell = 0; cell < area; cell = cell + 1 {
      values_array.unsafe_set(block_index * area + cell, block.unsafe_get(cell))
    }
  }
  hero_bsr_build(
    rows,
    csr.cols,
    block_size,
    block_rows,
    bsr.block_row_ptr,
    bsr.block_col_indices,
    values_array,
    hero_csr_content_fingerprint(csr),
  )
}

///|
/// Converts an existing `BSRMatrix` into an aligned plan.
pub fn HeroBsrMatrix::from_bsr(
  bsr : @core.BSRMatrix,
) -> Result[HeroBsrMatrix, @core.SparseError] {
  if bsr.block_size <= 0 || bsr.block_row_ptr.length() == 0 || bsr.cols < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let block_rows = bsr.block_row_ptr.length() - 1
  if bsr.block_row_ptr.unsafe_get(0) != 0 ||
    bsr.block_row_ptr.unsafe_get(block_rows) != bsr.block_col_indices.length() ||
    bsr.block_col_indices.length() != bsr.blocks.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let area = bsr.block_size * bsr.block_size
  let values_array = Array::make(bsr.blocks.length() * area, 0.0)
  for block_index = 0
      block_index < bsr.blocks.length()
      block_index = block_index + 1 {
    let block = bsr.blocks.unsafe_get(block_index)
    if block.length() < area {
      return Err(@core.SparseError::DimensionMismatch)
    }
    for cell = 0; cell < area; cell = cell + 1 {
      let value = block.unsafe_get(cell)
      if !runtime_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      values_array.unsafe_set(block_index * area + cell, value)
    }
  }
  let mut hash = 1469598103934665603L
  hash = ((hash ^ block_rows.to_int64()) * 1099511628211L) &
    0x3FFF_FFFF_FFFF_FFFFL
  hash = ((hash ^ bsr.cols.to_int64()) * 1099511628211L) &
    0x3FFF_FFFF_FFFF_FFFFL
  hash = ((hash ^ bsr.block_size.to_int64()) * 1099511628211L) &
    0x3FFF_FFFF_FFFF_FFFFL
  for value in bsr.block_row_ptr {
    hash = ((hash ^ value.to_int64()) * 1099511628211L) & 0x3FFF_FFFF_FFFF_FFFFL
  }
  for value in bsr.block_col_indices {
    hash = ((hash ^ value.to_int64()) * 1099511628211L) & 0x3FFF_FFFF_FFFF_FFFFL
  }
  hero_bsr_build(
    block_rows * bsr.block_size,
    bsr.cols,
    bsr.block_size,
    block_rows,
    bsr.block_row_ptr,
    bsr.block_col_indices,
    values_array,
    hash,
  )
}

///|
pub fn HeroBsrMatrix::rows(self : HeroBsrMatrix) -> Int32 {
  self.rows
}

///|
pub fn HeroBsrMatrix::cols(self : HeroBsrMatrix) -> Int32 {
  self.cols
}

///|
pub fn HeroBsrMatrix::block_size(self : HeroBsrMatrix) -> Int32 {
  self.block_size
}

///|
pub fn HeroBsrMatrix::block_rows(self : HeroBsrMatrix) -> Int32 {
  self.block_rows
}

///|
pub fn HeroBsrMatrix::block_count(self : HeroBsrMatrix) -> Int32 {
  self.block_count
}

///|
pub fn HeroBsrMatrix::padded_nnz(self : HeroBsrMatrix) -> Int32 {
  self.padded_nnz
}

///|
pub fn HeroBsrMatrix::alignment_mode(self : HeroBsrMatrix) -> AlignmentMode {
  self.alignment_mode
}

///|
pub fn HeroBsrMatrix::is_address_aligned(self : HeroBsrMatrix) -> Bool {
  self.address_aligned
}

///|
pub fn HeroBsrMatrix::fingerprint(self : HeroBsrMatrix) -> Int64 {
  self.fingerprint
}

///|
fn hero_spmv_bsr_blocks_scalar(
  block_row_ptr : ArrayView[Int32],
  block_col_indices : ArrayView[Int32],
  values : ArrayView[Double],
  values_offset : Int32,
  block_size : Int32,
  cols : Int32,
  rows : Int32,
  x : ArrayView[Double],
  y : FixedArray[Double],
  start_block_row : Int32,
  end_block_row : Int32,
) -> Bool {
  let area = block_size * block_size
  let mut finite = true
  for block_row = start_block_row
      block_row < end_block_row
      block_row = block_row + 1 {
    let row_base = block_row * block_size
    let start = block_row_ptr.unsafe_get(block_row)
    let end = block_row_ptr.unsafe_get(block_row + 1)
    for local_row = 0; local_row < block_size; local_row = local_row + 1 {
      let row = row_base + local_row
      if row >= rows {
        continue
      }
      let mut sum = 0.0
      for block_pos = start; block_pos < end; block_pos = block_pos + 1 {
        let col_base = block_col_indices.unsafe_get(block_pos) * block_size
        let value_base = values_offset +
          block_pos * area +
          local_row * block_size
        for local_col = 0; local_col < block_size; local_col = local_col + 1 {
          let col = col_base + local_col
          if col < cols {
            sum = sum +
              values.unsafe_get(value_base + local_col) * x.unsafe_get(col)
          }
        }
      }
      y.unsafe_set(row, sum)
      if !runtime_is_finite(sum) {
        finite = false
      }
    }
  }
  finite
}

///|
#warnings("-alert_experimental")
fn hero_spmv_bsr_blocks_simd(
  block_row_ptr : ArrayView[Int32],
  block_col_indices : ArrayView[Int32],
  values : ArrayView[Double],
  values_offset : Int32,
  block_size : Int32,
  cols : Int32,
  rows : Int32,
  x : ArrayView[Double],
  y : FixedArray[Double],
  start_block_row : Int32,
  end_block_row : Int32,
) -> Bool {
  if block_size != 2 && block_size != 4 {
    return hero_spmv_bsr_blocks_scalar(
      block_row_ptr, block_col_indices, values, values_offset, block_size, cols,
      rows, x, y, start_block_row, end_block_row,
    )
  }
  let zero = @simd.f64x2_const(0.0, 0.0)
  let mut finite = true
  if block_size == 2 {
    for block_row = start_block_row
        block_row < end_block_row
        block_row = block_row + 1 {
      let start = block_row_ptr.unsafe_get(block_row)
      let end = block_row_ptr.unsafe_get(block_row + 1)
      let mut acc0 = zero
      let mut acc1 = zero
      for block_pos = start; block_pos < end; block_pos = block_pos + 1 {
        let col_base = block_col_indices.unsafe_get(block_pos) * 2
        let mut x0 = 0.0
        let mut x1 = 0.0
        if col_base + 2 <= cols {
          x0 = x.unsafe_get(col_base)
          x1 = x.unsafe_get(col_base + 1)
        } else if col_base < cols {
          x0 = x.unsafe_get(col_base)
        }
        let xv = @simd.f64x2_const(x0, x1)
        let base = values_offset + block_pos * 4
        let v0 = @simd.f64x2_const(
          values.unsafe_get(base),
          values.unsafe_get(base + 1),
        )
        acc0 = @simd.f64x2_add(acc0, @simd.f64x2_mul(v0, xv))
        let v1 = @simd.f64x2_const(
          values.unsafe_get(base + 2),
          values.unsafe_get(base + 3),
        )
        acc1 = @simd.f64x2_add(acc1, @simd.f64x2_mul(v1, xv))
      }
      let row0 = block_row * 2
      if row0 < rows {
        let value = @simd.f64x2_extract_lane(acc0, 0) +
          @simd.f64x2_extract_lane(acc0, 1)
        y.unsafe_set(row0, value)
        if !runtime_is_finite(value) {
          finite = false
        }
      }
      let row1 = row0 + 1
      if row1 < rows {
        let value = @simd.f64x2_extract_lane(acc1, 0) +
          @simd.f64x2_extract_lane(acc1, 1)
        y.unsafe_set(row1, value)
        if !runtime_is_finite(value) {
          finite = false
        }
      }
    }
  } else {
    for block_row = start_block_row
        block_row < end_block_row
        block_row = block_row + 1 {
      let start = block_row_ptr.unsafe_get(block_row)
      let end = block_row_ptr.unsafe_get(block_row + 1)
      let mut y0 = 0.0
      let mut y1 = 0.0
      let mut y2 = 0.0
      let mut y3 = 0.0
      for block_pos = start; block_pos < end; block_pos = block_pos + 1 {
        let col_base = block_col_indices.unsafe_get(block_pos) * 4
        let mut c0 = 0.0
        let mut c1 = 0.0
        let mut c2 = 0.0
        let mut c3 = 0.0
        if col_base + 4 <= cols {
          c0 = x.unsafe_get(col_base)
          c1 = x.unsafe_get(col_base + 1)
          c2 = x.unsafe_get(col_base + 2)
          c3 = x.unsafe_get(col_base + 3)
        } else {
          if col_base < cols {
            c0 = x.unsafe_get(col_base)
          }
          if col_base + 1 < cols {
            c1 = x.unsafe_get(col_base + 1)
          }
          if col_base + 2 < cols {
            c2 = x.unsafe_get(col_base + 2)
          }
          if col_base + 3 < cols {
            c3 = x.unsafe_get(col_base + 3)
          }
        }
        let x01 = @simd.f64x2_const(c0, c1)
        let x23 = @simd.f64x2_const(c2, c3)
        let base = values_offset + block_pos * 16
        let v00 = @simd.f64x2_const(
          values.unsafe_get(base),
          values.unsafe_get(base + 1),
        )
        let v01 = @simd.f64x2_const(
          values.unsafe_get(base + 2),
          values.unsafe_get(base + 3),
        )
        let p00 = @simd.f64x2_mul(v00, x01)
        let p01 = @simd.f64x2_mul(v01, x23)
        y0 = y0 +
          @simd.f64x2_extract_lane(p00, 0) +
          @simd.f64x2_extract_lane(p00, 1) +
          @simd.f64x2_extract_lane(p01, 0) +
          @simd.f64x2_extract_lane(p01, 1)
        let v10 = @simd.f64x2_const(
          values.unsafe_get(base + 4),
          values.unsafe_get(base + 5),
        )
        let v11 = @simd.f64x2_const(
          values.unsafe_get(base + 6),
          values.unsafe_get(base + 7),
        )
        let p10 = @simd.f64x2_mul(v10, x01)
        let p11 = @simd.f64x2_mul(v11, x23)
        y1 = y1 +
          @simd.f64x2_extract_lane(p10, 0) +
          @simd.f64x2_extract_lane(p10, 1) +
          @simd.f64x2_extract_lane(p11, 0) +
          @simd.f64x2_extract_lane(p11, 1)
        let v20 = @simd.f64x2_const(
          values.unsafe_get(base + 8),
          values.unsafe_get(base + 9),
        )
        let v21 = @simd.f64x2_const(
          values.unsafe_get(base + 10),
          values.unsafe_get(base + 11),
        )
        let p20 = @simd.f64x2_mul(v20, x01)
        let p21 = @simd.f64x2_mul(v21, x23)
        y2 = y2 +
          @simd.f64x2_extract_lane(p20, 0) +
          @simd.f64x2_extract_lane(p20, 1) +
          @simd.f64x2_extract_lane(p21, 0) +
          @simd.f64x2_extract_lane(p21, 1)
        let v30 = @simd.f64x2_const(
          values.unsafe_get(base + 12),
          values.unsafe_get(base + 13),
        )
        let v31 = @simd.f64x2_const(
          values.unsafe_get(base + 14),
          values.unsafe_get(base + 15),
        )
        let p30 = @simd.f64x2_mul(v30, x01)
        let p31 = @simd.f64x2_mul(v31, x23)
        y3 = y3 +
          @simd.f64x2_extract_lane(p30, 0) +
          @simd.f64x2_extract_lane(p30, 1) +
          @simd.f64x2_extract_lane(p31, 0) +
          @simd.f64x2_extract_lane(p31, 1)
      }
      let row_base = block_row * 4
      if row_base < rows {
        y.unsafe_set(row_base, y0)
        if !runtime_is_finite(y0) {
          finite = false
        }
      }
      if row_base + 1 < rows {
        y.unsafe_set(row_base + 1, y1)
        if !runtime_is_finite(y1) {
          finite = false
        }
      }
      if row_base + 2 < rows {
        y.unsafe_set(row_base + 2, y2)
        if !runtime_is_finite(y2) {
          finite = false
        }
      }
      if row_base + 3 < rows {
        y.unsafe_set(row_base + 3, y3)
        if !runtime_is_finite(y3) {
          finite = false
        }
      }
    }
  }
  finite
}

///|
#warnings("-alert_experimental")
fn hero_spmv_bsr_callback_simd() -> FuncRef[
  (
    Int32,
    Int32,
    Int32,
    Int32,
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Double],
    Int32,
    Int32,
    Int32,
    Int32,
    FixedArray[Double],
    FixedArray[Double],
    FixedArray[Int32],
  ) -> Unit,
] {
  fn(
    chunk : Int32,
    worker : Int32,
    start_block_row : Int32,
    end_block_row : Int32,
    block_row_ptr : FixedArray[Int32],
    block_col_indices : FixedArray[Int32],
    values : FixedArray[Double],
    values_offset : Int32,
    block_size : Int32,
    cols : Int32,
    rows : Int32,
    x : FixedArray[Double],
    y : FixedArray[Double],
    status : FixedArray[Int32],
  ) {
    let _ = worker
    let ok = hero_spmv_bsr_blocks_simd(
      block_row_ptr[:],
      block_col_indices[:],
      values[:],
      values_offset,
      block_size,
      cols,
      rows,
      x[:],
      y,
      start_block_row,
      end_block_row,
    )
    if !ok {
      status.unsafe_set(chunk, 1)
    }
  }
}

///|
fn hero_spmv_bsr_callback_scalar() -> FuncRef[
  (
    Int32,
    Int32,
    Int32,
    Int32,
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Double],
    Int32,
    Int32,
    Int32,
    Int32,
    FixedArray[Double],
    FixedArray[Double],
    FixedArray[Int32],
  ) -> Unit,
] {
  fn(
    chunk : Int32,
    worker : Int32,
    start_block_row : Int32,
    end_block_row : Int32,
    block_row_ptr : FixedArray[Int32],
    block_col_indices : FixedArray[Int32],
    values : FixedArray[Double],
    values_offset : Int32,
    block_size : Int32,
    cols : Int32,
    rows : Int32,
    x : FixedArray[Double],
    y : FixedArray[Double],
    status : FixedArray[Int32],
  ) {
    let _ = worker
    let ok = hero_spmv_bsr_blocks_scalar(
      block_row_ptr[:],
      block_col_indices[:],
      values[:],
      values_offset,
      block_size,
      cols,
      rows,
      x[:],
      y,
      start_block_row,
      end_block_row,
    )
    if !ok {
      status.unsafe_set(chunk, 1)
    }
  }
}
