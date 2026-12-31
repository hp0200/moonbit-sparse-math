///|
fn rect_sell_csr(
  values : Array[Double],
  col_indices : Array[Int32],
  row_ptr : Array[Int32],
) -> @core.SparseMatrix[Double] {
  let mut cols = 0
  for col in col_indices {
    if col >= 0 && col + 1 > cols {
      cols = col + 1
    }
  }
  if cols == 0 && row_ptr.length() > 1 {
    cols = row_ptr.length() - 1
  }
  @core.SparseMatrix::{ values, col_indices, row_ptr, cols, }
}

///|
fn rect_sell_make(
  values : Array[Double],
  col_indices : Array[Int32],
  slice_lengths : Array[Int32],
  slice_offsets : Array[Int32],
  row_lengths : Array[Int32],
  row_permutation : Array[Int32],
  inverse_permutation : Array[Int32],
  rows : Int32,
  sigma : Int32,
) -> @core.SellMatrix {
  @core.SellMatrix::{
    values,
    col_indices,
    slice_lengths,
    slice_offsets,
    row_lengths,
    row_permutation,
    inverse_permutation,
    rows,
    cols: 2,
    sigma,
  }
}

///|
fn rect_sell_assert_close(
  actual : Array[Double],
  expected : Array[Double],
  tolerance : Double,
) -> Unit raise {
  assert_eq(actual.length(), expected.length())
  for i = 0; i < actual.length(); i = i + 1 {
    assert_true((actual[i] - expected[i]).abs() <= tolerance)
  }
}

///|
fn rect_sell_expect_rejected(
  sell : @core.SellMatrix,
  x : Array[Double],
) -> Unit raise {
  assert_eq(@core.spmv_sell_scalar(sell, x), [])
  assert_eq(@core.spmv_sell_simd(sell, x), [])
}

///|
fn rect_sell_check_sigmas(
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
  sigmas : Array[Int32],
) -> Unit raise {
  let expected = @core.spmv(csr, x).unwrap()
  let rows = csr.row_ptr.length() - 1
  for sigma in sigmas {
    let sell = @core.csr_to_sell(csr, sigma)
    assert_eq(sell.rows, rows)
    assert_eq(sell.sigma, sigma)
    assert_eq(sell.values.length(), sell.col_indices.length())
    rect_sell_assert_close(@core.spmv_sell_scalar(sell, x), expected, 1.0e-9)
    rect_sell_assert_close(@core.spmv_sell_simd(sell, x), expected, 1.0e-9)
    match @core.csr_to_sell_checked(csr, sigma) {
      Ok(checked) => {
        assert_eq(checked.values, sell.values)
        assert_eq(checked.col_indices, sell.col_indices)
        assert_eq(checked.slice_lengths, sell.slice_lengths)
        assert_eq(checked.slice_offsets, sell.slice_offsets)
        assert_eq(checked.row_lengths, sell.row_lengths)
        assert_eq(checked.row_permutation, sell.row_permutation)
        assert_eq(checked.inverse_permutation, sell.inverse_permutation)
        assert_eq(checked.rows, sell.rows)
        assert_eq(checked.sigma, sell.sigma)
      }
      Err(_) => fail("csr_to_sell_checked rejected a valid rectangular matrix")
    }
  }
}

///|
test "rectangular sell supports rows greater than cols" {
  let csr = @core.from_dense([[1.0, 2.0], [0.0, 3.0], [4.0, 0.0]], 0.0)
  let x : Array[Double] = [1.5, -2.0]
  rect_sell_check_sigmas(csr, x, [2, 3, 4])

  let sell = @core.csr_to_sell(csr, 2)
  assert_eq(sell.rows, 3)
  assert_eq(sell.row_lengths, [2, 1, 1])
  assert_eq(@core.spmv(csr, x).unwrap(), [-2.5, -6.0, 6.0])
}

///|
test "rectangular sell supports rows less than cols" {
  let csr = @core.from_dense(
    [[1.0, 0.0, 2.0, 0.0, 3.0], [0.0, 4.0, 0.0, 5.0, 0.0]],
    0.0,
  )
  let x : Array[Double] = [1.0, -1.0, 2.0, 0.5, -2.0]
  rect_sell_check_sigmas(csr, x, [2, 3])

  let sell = @core.csr_to_sell(csr, 2)
  assert_eq(sell.rows, 2)
  assert_eq(sell.row_lengths, [3, 2])
  assert_eq(sell.values.length(), sell.col_indices.length())
}

///|
test "rectangular sell handles empty rows explicit zeros and empty matrix" {
  let empty_rows_csr = @core.from_dense(
    [[0.0, 2.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [3.0, 0.0, 4.0]],
    0.0,
  )
  let x3 : Array[Double] = [1.0, -2.0, 3.0]
  rect_sell_check_sigmas(empty_rows_csr, x3, [2, 3])

  let explicit_z = rect_sell_csr([0.0, 2.0, 1.5, 0.0], [0, 3, 1, 2], [
    0, 2, 2, 4,
  ])
  let x4 : Array[Double] = [1.0, -1.0, 2.0, 0.5]
  rect_sell_check_sigmas(explicit_z, x4, [2, 3])

  let empty = rect_sell_csr([], [], [0])
  let empty_sell = @core.csr_to_sell(empty, 2)
  assert_eq(empty_sell.rows, 0)
  assert_eq(@core.spmv_sell_scalar(empty_sell, []), [])
  assert_eq(@core.spmv_sell_simd(empty_sell, []), [])
  assert_eq(@core.spmv_sell_scalar(empty_sell, [1.0]), [])
  assert_eq(@core.spmv_sell_simd(empty_sell, [1.0]), [])
  match @core.csr_to_sell_checked(empty, 2) {
    Ok(checked) => assert_eq(checked.rows, 0)
    Err(_) => fail("csr_to_sell_checked rejected the empty matrix")
  }

  let all_empty_rows = rect_sell_csr([], [], [0, 0, 0, 0])
  rect_sell_check_sigmas(all_empty_rows, [1.0, 2.0, 3.0], [2, 3])
  let all_empty_sell = @core.csr_to_sell(all_empty_rows, 2)
  assert_eq(@core.spmv_sell_scalar(all_empty_sell, [1.0, 2.0]), [])
  assert_eq(@core.spmv_sell_simd(all_empty_sell, []), [])
}

///|
test "rectangular sell infers logical columns from stored span" {
  let trailing = rect_sell_csr([1.0], [1], [0, 1, 1, 1])
  let x2 : Array[Double] = [2.0, 3.0]
  rect_sell_check_sigmas(trailing, x2, [2, 3])
  assert_eq(@core.spmv(trailing, x2).unwrap(), [3.0, 0.0, 0.0])

  let sell = @core.csr_to_sell(trailing, 2)
  rect_sell_expect_rejected(sell, [0.0, 0.0, 0.0, 0.0])
  match @core.spmv(trailing, [0.0, 0.0, 0.0, 0.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("CSR SpMV must reject a column span mismatch")
    Err(_) => fail("unexpected error for a column span mismatch")
  }
}

///|
test "rectangular sell rejects invalid vector lengths and sigma" {
  let csr = @core.from_dense([[1.0, 2.0], [0.0, 3.0], [4.0, 0.0]], 0.0)
  let sell = @core.csr_to_sell(csr, 2)
  rect_sell_expect_rejected(sell, [1.0])
  rect_sell_expect_rejected(sell, [1.0, 2.0, 3.0, 4.0])

  let square = @core.from_dense([[1.0, 0.0], [0.0, 2.0]], 0.0)
  let square_sell = @core.csr_to_sell(square, 2)
  rect_sell_expect_rejected(square_sell, [1.0, 2.0, 3.0])

  for sigma in [0, -1] {
    let invalid_sigma = @core.csr_to_sell(csr, sigma)
    rect_sell_expect_rejected(invalid_sigma, [1.0, 2.0])
    match @core.csr_to_sell_checked(csr, sigma) {
      Err(@core.SparseError::DimensionMismatch) => ()
      Ok(_) => fail("csr_to_sell_checked accepted invalid sigma")
      Err(_) => fail("unexpected error for invalid sigma")
    }
  }
}

///|
test "rectangular sell rejects malformed layouts without panicking" {
  let csr = @core.from_dense([[1.0, 2.0], [0.0, 3.0], [4.0, 0.0]], 0.0)
  let sell = @core.csr_to_sell(csr, 2)
  let x2 : Array[Double] = [1.0, 2.0]
  let x_rows : Array[Double] = [1.0, 2.0, 3.0]

  let bad_row_lengths = rect_sell_make(
    sell.values,
    sell.col_indices,
    sell.slice_lengths,
    sell.slice_offsets,
    [],
    sell.row_permutation,
    sell.inverse_permutation,
    sell.rows,
    sell.sigma,
  )
  rect_sell_expect_rejected(bad_row_lengths, x2)

  let bad_offsets = rect_sell_make(
    sell.values,
    sell.col_indices,
    sell.slice_lengths,
    [],
    sell.row_lengths,
    sell.row_permutation,
    sell.inverse_permutation,
    sell.rows,
    sell.sigma,
  )
  rect_sell_expect_rejected(bad_offsets, x2)

  let bad_slice_lengths = rect_sell_make(
    sell.values,
    sell.col_indices,
    [2],
    [0, 4],
    sell.row_lengths,
    sell.row_permutation,
    sell.inverse_permutation,
    sell.rows,
    sell.sigma,
  )
  rect_sell_expect_rejected(bad_slice_lengths, x2)

  let negative_lengths = sell.row_lengths.map(length => length)
  negative_lengths[0] = -1
  let bad_negative_length = rect_sell_make(
    sell.values,
    sell.col_indices,
    sell.slice_lengths,
    sell.slice_offsets,
    negative_lengths,
    sell.row_permutation,
    sell.inverse_permutation,
    sell.rows,
    sell.sigma,
  )
  rect_sell_expect_rejected(bad_negative_length, x2)

  let long_lengths = sell.row_lengths.map(length => length)
  long_lengths[0] = 7
  let bad_long_length = rect_sell_make(
    sell.values,
    sell.col_indices,
    sell.slice_lengths,
    sell.slice_offsets,
    long_lengths,
    sell.row_permutation,
    sell.inverse_permutation,
    sell.rows,
    sell.sigma,
  )
  rect_sell_expect_rejected(bad_long_length, x2)

  let negative_columns = sell.col_indices.map(col => col)
  negative_columns[0] = -1
  let bad_negative_column = rect_sell_make(
    sell.values,
    negative_columns,
    sell.slice_lengths,
    sell.slice_offsets,
    sell.row_lengths,
    sell.row_permutation,
    sell.inverse_permutation,
    sell.rows,
    sell.sigma,
  )
  rect_sell_expect_rejected(bad_negative_column, x2)
  rect_sell_expect_rejected(bad_negative_column, x_rows)

  let large_columns = sell.col_indices.map(col => col)
  large_columns[0] = 7
  let bad_large_column = rect_sell_make(
    sell.values,
    large_columns,
    sell.slice_lengths,
    sell.slice_offsets,
    sell.row_lengths,
    sell.row_permutation,
    sell.inverse_permutation,
    sell.rows,
    sell.sigma,
  )
  rect_sell_expect_rejected(bad_large_column, x2)
  rect_sell_expect_rejected(bad_large_column, x_rows)

  let bad_inverse = sell.inverse_permutation.map(value => value)
  bad_inverse[0] = 99
  let bad_inverse_sell = rect_sell_make(
    sell.values,
    sell.col_indices,
    sell.slice_lengths,
    sell.slice_offsets,
    sell.row_lengths,
    sell.row_permutation,
    bad_inverse,
    sell.rows,
    sell.sigma,
  )
  rect_sell_expect_rejected(bad_inverse_sell, x2)

  let bad_rows = rect_sell_make(
    sell.values,
    sell.col_indices,
    sell.slice_lengths,
    sell.slice_offsets,
    sell.row_lengths,
    sell.row_permutation,
    sell.inverse_permutation,
    -1,
    sell.sigma,
  )
  rect_sell_expect_rejected(bad_rows, [])
}

///|
test "rectangular sell checked conversion rejects malformed CSR" {
  let malformed : Array[@core.SparseMatrix[Double]] = [
    rect_sell_csr([], [], []),
    rect_sell_csr([1.0, 2.0], [0, 1], [0, 2, 1]),
    rect_sell_csr([1.0], [0], [1, 1]),
    rect_sell_csr([1.0], [0], [0, 2]),
    rect_sell_csr([1.0, 2.0], [0], [0, 1]),
    rect_sell_csr([1.0], [-1], [0, 1]),
  ]
  for matrix in malformed {
    match @core.csr_to_sell_checked(matrix, 2) {
      Err(@core.SparseError::DimensionMismatch) => ()
      Ok(_) => fail("csr_to_sell_checked accepted malformed CSR")
      Err(_) => fail("unexpected error for malformed CSR")
    }
    let sell = @core.csr_to_sell(matrix, 2)
    assert_eq(@core.spmv_sell_scalar(sell, []), [])
    assert_eq(@core.spmv_sell_simd(sell, []), [])
  }
}
