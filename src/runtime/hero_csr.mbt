///|
/// CSR chunk-compatibility kernels for the A2 hero SpMV backend.

///|
fn hero_spmv_csr_rows_scalar(
  row_ptr : ArrayView[Int32],
  col_indices : ArrayView[Int32],
  values : ArrayView[Double],
  x : ArrayView[Double],
  y : FixedArray[Double],
  start_row : Int32,
  end_row : Int32,
) -> Bool {
  let mut finite = true
  for row = start_row; row < end_row; row = row + 1 {
    let start = row_ptr.unsafe_get(row)
    let end = row_ptr.unsafe_get(row + 1)
    let mut sum = 0.0
    for pos = start; pos < end; pos = pos + 1 {
      sum = sum +
        values.unsafe_get(pos) * x.unsafe_get(col_indices.unsafe_get(pos))
    }
    y.unsafe_set(row, sum)
    if !runtime_is_finite(sum) {
      finite = false
    }
  }
  finite
}

///|
#warnings("-alert_experimental")
fn hero_spmv_csr_rows_simd(
  row_ptr : ArrayView[Int32],
  col_indices : ArrayView[Int32],
  values : ArrayView[Double],
  x : ArrayView[Double],
  y : FixedArray[Double],
  start_row : Int32,
  end_row : Int32,
) -> Bool {
  let zero = @simd.f64x2_const(0.0, 0.0)
  let mut finite = true
  for row = start_row; row < end_row; row = row + 1 {
    let start = row_ptr.unsafe_get(row)
    let end = row_ptr.unsafe_get(row + 1)
    let mut acc0 = zero
    let mut acc1 = zero
    let mut pos = start
    while pos + 3 < end {
      let v0 = @simd.f64x2_const(
        values.unsafe_get(pos),
        values.unsafe_get(pos + 1),
      )
      let x0 = @simd.f64x2_const(
        x.unsafe_get(col_indices.unsafe_get(pos)),
        x.unsafe_get(col_indices.unsafe_get(pos + 1)),
      )
      let v1 = @simd.f64x2_const(
        values.unsafe_get(pos + 2),
        values.unsafe_get(pos + 3),
      )
      let x1 = @simd.f64x2_const(
        x.unsafe_get(col_indices.unsafe_get(pos + 2)),
        x.unsafe_get(col_indices.unsafe_get(pos + 3)),
      )
      acc0 = @simd.f64x2_add(acc0, @simd.f64x2_mul(v0, x0))
      acc1 = @simd.f64x2_add(acc1, @simd.f64x2_mul(v1, x1))
      pos = pos + 4
    }
    let mut sum = @simd.f64x2_extract_lane(acc0, 0) +
      @simd.f64x2_extract_lane(acc0, 1) +
      @simd.f64x2_extract_lane(acc1, 0) +
      @simd.f64x2_extract_lane(acc1, 1)
    while pos < end {
      sum = sum +
        values.unsafe_get(pos) * x.unsafe_get(col_indices.unsafe_get(pos))
      pos = pos + 1
    }
    y.unsafe_set(row, sum)
    if !runtime_is_finite(sum) {
      finite = false
    }
  }
  finite
}

///|
#warnings("-alert_experimental")
fn hero_spmv_csr_callback_simd() -> FuncRef[
  (
    Int32,
    Int32,
    Int32,
    Int32,
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Double],
    FixedArray[Double],
    FixedArray[Double],
    FixedArray[Int32],
  ) -> Unit,
] {
  fn(
    chunk : Int32,
    worker : Int32,
    start_row : Int32,
    end_row : Int32,
    row_ptr : FixedArray[Int32],
    col_indices : FixedArray[Int32],
    values : FixedArray[Double],
    x : FixedArray[Double],
    y : FixedArray[Double],
    status : FixedArray[Int32],
  ) {
    let _ = worker
    let ok = hero_spmv_csr_rows_simd(
      row_ptr[:],
      col_indices[:],
      values[:],
      x[:],
      y,
      start_row,
      end_row,
    )
    if !ok {
      status.unsafe_set(chunk, 1)
    }
  }
}

///|
fn hero_spmv_csr_callback_scalar() -> FuncRef[
  (
    Int32,
    Int32,
    Int32,
    Int32,
    FixedArray[Int32],
    FixedArray[Int32],
    FixedArray[Double],
    FixedArray[Double],
    FixedArray[Double],
    FixedArray[Int32],
  ) -> Unit,
] {
  fn(
    chunk : Int32,
    worker : Int32,
    start_row : Int32,
    end_row : Int32,
    row_ptr : FixedArray[Int32],
    col_indices : FixedArray[Int32],
    values : FixedArray[Double],
    x : FixedArray[Double],
    y : FixedArray[Double],
    status : FixedArray[Int32],
  ) {
    let _ = worker
    let ok = hero_spmv_csr_rows_scalar(
      row_ptr[:],
      col_indices[:],
      values[:],
      x[:],
      y,
      start_row,
      end_row,
    )
    if !ok {
      status.unsafe_set(chunk, 1)
    }
  }
}
