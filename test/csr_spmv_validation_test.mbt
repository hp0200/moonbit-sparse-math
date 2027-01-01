///|
fn spmv_bounds_assert_rejected(
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Unit raise {
  match @core.spmv(csr, x) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("malformed CSR must be rejected by spmv")
    Err(_) => fail("unexpected error for malformed CSR")
  }
  assert_eq(@core.spmv_simd(csr, x).length(), 0)
}

///|
test "csr cols exposes explicit logical columns without changing the matrix" {
  let rectangular = @core.from_dense([[1.0, 2.0, 0.0], [0.0, 3.0, 4.0]], 0.0)
  assert_eq(@core.cols(rectangular), 3)
  assert_eq(rectangular.cols, 3)
  assert_eq(@core.spmv(rectangular, [1.0, 2.0, 3.0]).unwrap(), [5.0, 18.0])

  let zero = @core.from_dense([[0.0, 0.0], [0.0, 0.0]], 0.0)
  assert_eq(@core.cols(zero), 2)

  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [-1],
    row_ptr: [0, 1],
    cols: 0,
  }
  assert_eq(@core.cols(malformed), 0)
  assert_eq(malformed.col_indices, [-1])
}

///|
test "csr spmv rejects negative and out-of-range column indices" {
  let negative : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [-1],
    row_ptr: [0, 1],
    cols: 0,
  }
  spmv_bounds_assert_rejected(negative, [1.0])

  let equal_bound : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [2],
    row_ptr: [0, 1, 1],
    cols: 2,
  }
  spmv_bounds_assert_rejected(equal_bound, [1.0, 2.0])

  let above_bound : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [3],
    row_ptr: [0, 1, 1],
    cols: 2,
  }
  spmv_bounds_assert_rejected(above_bound, [1.0, 2.0])
}

///|
test "csr spmv rejects malformed row_ptr" {
  let non_monotonic : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0, 1],
    row_ptr: [0, 2, 1, 2],
    cols: 2,
  }
  spmv_bounds_assert_rejected(non_monotonic, [1.0, 2.0, 3.0])

  let overrun : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [0],
    row_ptr: [0, 2],
    cols: 1,
  }
  spmv_bounds_assert_rejected(overrun, [1.0])

  let incomplete : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0, 1],
    row_ptr: [0, 1, 1],
    cols: 2,
  }
  spmv_bounds_assert_rejected(incomplete, [1.0, 2.0])

  let wrong_start : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [0],
    row_ptr: [1, 1],
    cols: 1,
  }
  spmv_bounds_assert_rejected(wrong_start, [1.0])
}

///|
test "csr spmv rejects mismatched values and column arrays" {
  let mismatched : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  spmv_bounds_assert_rejected(mismatched, [1.0, 1.0])
}

///|
test "csr spmv rejects empty row_ptr and keeps valid empty matrix behavior" {
  let empty_storage : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [],
    cols: 0,
  }
  spmv_bounds_assert_rejected(empty_storage, [])

  let empty : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 0,
  }
  assert_eq(@core.cols(empty), 0)
  let result = @core.spmv(empty, []).unwrap()
  assert_eq(result.length(), 0)
  assert_eq(@core.spmv_simd(empty, []).length(), 0)
  match @core.spmv(empty, [1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("non-empty vector must be rejected for an empty matrix")
    Err(_) => fail("unexpected error for empty matrix with non-empty vector")
  }
}
