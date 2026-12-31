///|
test "explicit cols preserves trailing empty columns, zero columns, and empty shapes" {
  let trailing_dense : Array[Array[Double]] = [[1.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
  let trailing = @core.from_dense(trailing_dense, 0.0)
  assert_eq(trailing.cols, 3)
  assert_eq(@core.cols(trailing), 3)
  assert_eq(@core.to_dense(trailing, 0.0), trailing_dense)

  let zero_dense : Array[Array[Double]] = [[0.0, 0.0], [0.0, 0.0]]
  let zero = @core.from_dense(zero_dense, 0.0)
  assert_eq(zero.cols, 2)
  assert_eq(@core.cols(zero), 2)
  assert_eq(@core.to_dense(zero, 0.0), zero_dense)
  assert_eq(@core.spmv(zero, [1.0, 2.0]).unwrap(), [0.0, 0.0])
  match @core.spmv(zero, [1.0, 2.0, 3.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("spmv accepted a vector wider than explicit cols")
    Err(_) => fail("unexpected error for explicit cols mismatch")
  }

  let empty_rows_dense : Array[Array[Double]] = [[], []]
  let zero_columns = @core.from_dense(empty_rows_dense, 0.0)
  assert_eq(zero_columns.cols, 0)
  assert_eq(zero_columns.row_ptr, [0, 0, 0])
  assert_eq(@core.to_dense(zero_columns, 0.0), [[], []])
  assert_eq(@core.spmv(zero_columns, []).unwrap(), [0.0, 0.0])
  match @core.spmv(zero_columns, [1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("spmv accepted a non-empty vector for a zero-column matrix")
    Err(_) => fail("unexpected error for zero-column spmv")
  }
  match @core.to_dense_checked(zero_columns, 0.0) {
    Ok(rows) => assert_eq(rows.length(), 2)
    Err(_) => fail("to_dense_checked rejected a valid zero-column matrix")
  }

  let empty_dense : Array[Array[Double]] = []
  let empty = @core.from_dense(empty_dense, 0.0)
  assert_eq(empty.cols, 0)
  assert_eq(empty.row_ptr, [0])
  assert_eq(@core.to_dense(empty, 0.0), [])
  assert_eq(@core.spmv(empty, []).unwrap(), [])
}

///|
test "from_csr_checked validates explicit logical columns and storage" {
  let values : Array[Double] = [2.0]
  let col_indices : Array[Int32] = [1]
  let row_ptr : Array[Int32] = [0, 1]
  match @core.from_csr_checked(values, col_indices, row_ptr, 4) {
    Ok(matrix) => {
      assert_eq(matrix.cols, 4)
      assert_eq(@core.to_dense(matrix, 0.0), [[0.0, 2.0, 0.0, 0.0]])
    }
    Err(_) => fail("from_csr_checked rejected explicit trailing columns")
  }
  let empty_values : Array[Double] = []
  let empty_indices : Array[Int32] = []
  let empty_rows_ptr : Array[Int32] = [0, 0, 0]
  match @core.from_csr_checked(empty_values, empty_indices, empty_rows_ptr, 0) {
    Ok(matrix) => {
      assert_eq(matrix.cols, 0)
      assert_eq(@core.to_dense(matrix, 0.0), [[], []])
    }
    Err(_) => fail("from_csr_checked rejected a valid zero-column matrix")
  }
  let bad_cols : Array[Int32] = [0]
  let bad_rows : Array[Int32] = [0, 1]
  match @core.from_csr_checked([1.0], bad_cols, bad_rows, -1) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("from_csr_checked accepted negative cols")
    Err(_) => fail("unexpected error for negative cols")
  }
  match @core.from_csr_checked([1.0], bad_cols, bad_rows, 0) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("from_csr_checked accepted a column outside cols")
    Err(_) => fail("unexpected error for out-of-range column")
  }
  let tail_rows : Array[Int32] = [0, 2]
  match @core.from_csr_checked([1.0], bad_cols, tail_rows, 1) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("from_csr_checked accepted malformed row_ptr")
    Err(_) => fail("unexpected error for malformed row_ptr")
  }
}

///|
test "transpose COO and CSC conversions preserve explicit columns" {
  let dense : Array[Array[Double]] = [
    [1.0, 0.0, 2.0, 0.0],
    [0.0, 0.0, 0.0, 0.0],
  ]
  let original = @core.from_dense(dense, 0.0)
  assert_eq(original.cols, 4)

  let transposed = @core.transpose(original)
  assert_eq(transposed.cols, 2)
  assert_eq(transposed.row_ptr.length(), 5)
  assert_eq(@core.to_dense(transposed, 0.0), [
    [1.0, 0.0],
    [0.0, 0.0],
    [2.0, 0.0],
    [0.0, 0.0],
  ])
  match @core.transpose_checked(original) {
    Ok(checked) => assert_eq(checked.cols, 2)
    Err(_) => fail("transpose_checked rejected a rectangular matrix")
  }
  let back = @core.transpose(transposed)
  assert_eq(back.cols, 4)
  assert_eq(@core.to_dense(back, 0.0), dense)

  let coo = @core.to_coo(original)
  assert_eq(coo.rows, 2)
  assert_eq(coo.cols, 4)
  match @core.from_coo_checked(coo) {
    Ok(restored) => {
      assert_eq(restored.cols, 4)
      assert_eq(@core.to_dense(restored, 0.0), dense)
    }
    Err(_) => fail("from_coo_checked rejected explicit trailing columns")
  }
  match @core.to_coo_checked(original) {
    Ok(checked) => assert_eq(checked.cols, 4)
    Err(_) => fail("to_coo_checked rejected explicit trailing columns")
  }
  match @core.to_dense_checked(original, 0.0) {
    Ok(rows) => assert_eq(rows, dense)
    Err(_) => fail("to_dense_checked rejected explicit trailing columns")
  }

  let csc = @core.csr_to_csc(original)
  assert_eq(csc.cols, 4)
  let from_csc = @core.csc_to_csr(csc)
  assert_eq(from_csc.cols, 4)
  assert_eq(@core.to_dense(from_csc, 0.0), dense)
  match @core.csr_to_csc_checked(original) {
    Ok(checked_csc) => {
      assert_eq(checked_csc.cols, 4)
      match @core.csc_to_csr_checked(checked_csc) {
        Ok(restored) => assert_eq(restored.cols, 4)
        Err(_) => fail("csc_to_csr_checked rejected valid CSC columns")
      }
    }
    Err(_) => fail("csr_to_csc_checked rejected explicit trailing columns")
  }

  let trailing_coo = @core.CooMatrix::{
    values: [3.0],
    row_indices: [0],
    col_indices: [1],
    rows: 2,
    cols: 5,
  }
  let trailing_csc = @core.coo_to_csc(trailing_coo)
  assert_eq(trailing_csc.cols, 5)
  assert_eq(trailing_csc.col_ptr, [0, 0, 1, 1, 1, 1])
  let trailing_csr = @core.csc_to_csr(trailing_csc)
  assert_eq(trailing_csr.cols, 5)
  assert_eq(@core.to_dense(trailing_csr, 0.0), [
    [0.0, 3.0, 0.0, 0.0, 0.0],
    [0.0, 0.0, 0.0, 0.0, 0.0],
  ])
}

///|
test "spmv validates explicit cols and unlocks trailing-column vectors" {
  let trailing = @core.from_dense(
    [
      [1.0, 0.0, 0.0, 0.0, 0.0],
      [0.0, 2.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 3.0, 0.0, 0.0],
    ],
    0.0,
  )
  let x : Array[Double] = [1.0, 2.0, 3.0, 4.0, 5.0]
  assert_eq(trailing.cols, 5)
  assert_eq(@core.spmv(trailing, x).unwrap(), [1.0, 4.0, 9.0])
  assert_eq(@core.spmv_simd(trailing, x), [1.0, 4.0, 9.0])
  match @core.spmv(trailing, [1.0, 2.0, 3.0, 4.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("spmv accepted a vector shorter than explicit cols")
    Err(_) => fail("unexpected error for short spmv vector")
  }
  assert_eq(@core.spmv_simd(trailing, [1.0, 2.0, 3.0, 4.0]), [])

  let wide = @core.from_dense(
    [
      [1.0, 0.0, 0.0],
      [0.0, 0.0, 0.0],
      [0.0, 2.0, 0.0],
      [0.0, 0.0, 0.0],
      [0.0, 0.0, 0.0],
    ],
    0.0,
  )
  assert_eq(wide.cols, 3)
  assert_eq(@core.spmv(wide, [1.0, 2.0, 3.0]).unwrap(), [
    1.0, 0.0, 4.0, 0.0, 0.0,
  ])

  let literal : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [5.0],
    col_indices: [0],
    row_ptr: [0, 1],
    cols: 4,
  }
  assert_eq(@core.spmv(literal, [1.0, 2.0, 3.0, 4.0]).unwrap(), [5.0])
  assert_eq(@core.spmv_simd(literal, [1.0, 2.0, 3.0, 4.0]), [5.0])
  assert_eq(@core.spmv_simd(literal, [1.0, 2.0, 3.0]), [])

  let out_of_range : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [2],
    row_ptr: [0, 1],
    cols: 2,
  }
  match @core.spmv(out_of_range, [1.0, 2.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("spmv accepted a stored column outside explicit cols")
    Err(_) => fail("unexpected error for out-of-range stored column")
  }
  assert_eq(@core.spmv_simd(out_of_range, [1.0, 2.0]), [])

  let negative_cols : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [0],
    row_ptr: [0, 1],
    cols: -1,
  }
  match @core.spmv(negative_cols, [1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("spmv accepted negative explicit cols")
    Err(_) => fail("unexpected error for negative cols")
  }
}

///|
test "BSR and SELL conversions preserve explicit logical columns" {
  let dense : Array[Array[Double]] = [
    [1.0, 0.0, 0.0, 0.0],
    [0.0, 2.0, 0.0, 0.0],
  ]
  let csr = @core.from_dense(dense, 0.0)
  assert_eq(csr.cols, 4)

  let bsr = @core.csr_to_bsr(csr, 2)
  assert_eq(bsr.cols, 4)
  let restored = @core.bsr_to_csr(bsr)
  assert_eq(restored.cols, 4)
  assert_eq(@core.to_dense(restored, 0.0), dense)
  match @core.csr_to_bsr_checked(csr, 2) {
    Ok(checked_bsr) => {
      assert_eq(checked_bsr.cols, 4)
      match @core.bsr_to_csr_checked(checked_bsr) {
        Ok(checked_restored) => assert_eq(checked_restored.cols, 4)
        Err(_) => fail("bsr_to_csr_checked rejected explicit BSR columns")
      }
    }
    Err(_) => fail("csr_to_bsr_checked rejected explicit CSR columns")
  }
  let bad_block_col = @core.BSRMatrix::{
    block_size: 2,
    block_row_ptr: [0, 1],
    block_col_indices: [2],
    blocks: [[1.0, 0.0, 0.0, 0.0]],
    cols: 4,
  }
  match @core.bsr_to_csr_checked(bad_block_col) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("bsr_to_csr_checked accepted block columns outside cols")
    Err(_) => fail("unexpected error for BSR block column bounds")
  }

  let sell = @core.csr_to_sell(csr, 2)
  assert_eq(sell.cols, 4)
  let x : Array[Double] = [1.0, 2.0, 3.0, 4.0]
  let expected = @core.spmv(csr, x).unwrap()
  assert_eq(expected, [1.0, 4.0])
  assert_eq(@core.spmv_sell_scalar(sell, x), expected)
  assert_eq(@core.spmv_sell_simd(sell, x), expected)
  assert_eq(@core.spmv_sell_scalar(sell, [1.0, 2.0, 3.0]), [])
  assert_eq(@core.spmv_sell_simd(sell, [1.0, 2.0, 3.0]), [])
  match @core.csr_to_sell_checked(csr, 2) {
    Ok(checked_sell) => assert_eq(checked_sell.cols, 4)
    Err(_) => fail("csr_to_sell_checked rejected explicit CSR columns")
  }

  let empty_rows_dense : Array[Array[Double]] = [[], []]
  let zero_columns = @core.from_dense(empty_rows_dense, 0.0)
  let sell_zero = @core.csr_to_sell(zero_columns, 2)
  assert_eq(sell_zero.cols, 0)
  assert_eq(@core.spmv_sell_scalar(sell_zero, []), [0.0, 0.0])
  assert_eq(@core.spmv_sell_simd(sell_zero, []), [0.0, 0.0])
}

///|
test "ordering and diagnostics use explicit logical columns" {
  let rectangular = @core.from_dense(
    [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0]],
    0.0,
  )
  assert_false(@algebra.is_symmetric(rectangular))
  assert_eq(@core.rcm_ordering(rectangular), [])
  let permuted = @core.apply_ordering(rectangular, [0, 1])
  assert_eq(permuted.row_ptr, [0])
  assert_eq(permuted.cols, 0)
  match @algebra.estimate_condition_number(rectangular) {
    Err(_) => ()
    Ok(_) =>
      fail("condition estimate accepted a rectangular explicit-cols matrix")
  }

  let square = @core.from_dense(
    [[2.0, 0.0, 0.0], [0.0, 3.0, 0.0], [0.0, 0.0, 4.0]],
    0.0,
  )
  let reordered = @core.apply_ordering(square, [2, 0, 1])
  assert_eq(reordered.cols, 3)
  assert_eq(@core.to_dense(reordered, 0.0), [
    [4.0, 0.0, 0.0],
    [0.0, 2.0, 0.0],
    [0.0, 0.0, 3.0],
  ])
}

///|
#cfg(any(target="native", target="wasm"))
test "mtx and csv round trips preserve explicit trailing columns" {
  let dense : Array[Array[Double]] = [[1.0, 0.0, 0.0], [0.0, 2.0, 0.0]]
  let original = @core.from_dense(dense, 0.0)
  let mtx_path = "_build/explicit_cols_roundtrip.mtx"
  match @core.write_mtx(original, mtx_path) {
    Ok(_) => ()
    Err(_) => fail("write_mtx rejected explicit trailing columns")
  }
  match @core.read_mtx(mtx_path) {
    Ok(parsed) => {
      assert_eq(parsed.cols, 3)
      assert_eq(@core.to_dense(parsed, 0.0), dense)
    }
    Err(_) => fail("read_mtx failed for explicit trailing columns")
  }
  let csv_path = "_build/explicit_cols_roundtrip.csv"
  match @core.write_csv_matrix(original, csv_path) {
    Ok(_) => ()
    Err(_) => fail("write_csv_matrix rejected explicit trailing columns")
  }
  match @core.read_csv_matrix(csv_path) {
    Ok(parsed) => {
      assert_eq(parsed.cols, 3)
      assert_eq(@core.to_dense(parsed, 0.0), dense)
    }
    Err(_) => fail("read_csv_matrix failed for explicit trailing columns")
  }
}
