///|
fn[T] conversion_checked_expect_err(
  result : Result[T, @core.SparseError],
  label : String,
) -> Unit raise {
  match result {
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(_) => fail("unexpected sparse error for \{label}")
    Ok(_) => fail("checked conversion accepted malformed input: \{label}")
  }
}

///|
fn conversion_csr(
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
  @core.SparseMatrix::{ values, col_indices, row_ptr, cols, }
}

///|
fn conversion_csc(
  rows : Int32,
  cols : Int32,
  col_ptr : Array[Int32],
  values : Array[Double],
  row_indices : Array[Int32],
) -> @core.CscMatrix[Double] {
  @core.CscMatrix::{ values, row_indices, col_ptr, rows, cols, }
}

///|
fn conversion_coo(
  rows : Int32,
  cols : Int32,
  values : Array[Double],
  row_indices : Array[Int32],
  col_indices : Array[Int32],
) -> @core.CooMatrix[Double] {
  @core.CooMatrix::{ values, row_indices, col_indices, rows, cols, }
}

///|
fn conversion_bsr(
  block_size : Int32,
  block_row_ptr : Array[Int32],
  block_col_indices : Array[Int32],
  blocks : Array[Array[Double]],
) -> @core.BSRMatrix {
  let mut cols = 0
  for block_col in block_col_indices {
    if block_col >= 0 {
      let width = (block_col + 1) * block_size
      if width > cols {
        cols = width
      }
    }
  }
  @core.BSRMatrix::{
    block_size,
    block_row_ptr,
    block_col_indices,
    blocks,
    cols,
  }
}

///|
fn conversion_empty_storage() -> @core.SparseMatrix[Double] {
  conversion_csr([], [], [])
}

///|
fn conversion_length_mismatch() -> @core.SparseMatrix[Double] {
  conversion_csr([1.0, 2.0], [0], [0, 1, 2])
}

///|
fn conversion_non_monotonic() -> @core.SparseMatrix[Double] {
  conversion_csr([1.0, 2.0], [0, 1], [0, 2, 1, 2])
}

///|
fn conversion_wrong_start() -> @core.SparseMatrix[Double] {
  conversion_csr([1.0], [0], [1, 1])
}

///|
fn conversion_negative_column() -> @core.SparseMatrix[Double] {
  conversion_csr([1.0], [-1], [0, 1])
}

///|
fn conversion_tail_out_of_bounds() -> @core.SparseMatrix[Double] {
  conversion_csr([1.0], [0], [0, 2])
}

///|
fn conversion_malformed_csr_cases() -> Array[
  (String, @core.SparseMatrix[Double]),
] {
  [
    ("empty_storage", conversion_empty_storage()),
    ("length_mismatch", conversion_length_mismatch()),
    ("non_monotonic", conversion_non_monotonic()),
    ("wrong_start", conversion_wrong_start()),
    ("negative_column", conversion_negative_column()),
    ("tail_out_of_bounds", conversion_tail_out_of_bounds()),
  ]
}

///|
fn conversion_malformed_csc_cases() -> Array[(String, @core.CscMatrix[Double])] {
  [
    ("negative_rows", conversion_csc(-1, 2, [0, 0, 0], [], [])),
    ("negative_cols", conversion_csc(2, -1, [0], [], [])),
    ("short_col_ptr", conversion_csc(2, 2, [0, 0], [], [])),
    ("empty_col_ptr", conversion_csc(2, 2, [], [], [])),
    (
      "non_monotonic_col_ptr",
      conversion_csc(2, 2, [0, 2, 1], [1.0, 2.0], [0, 1]),
    ),
    ("uncovered_values", conversion_csc(2, 2, [0, 1, 1], [1.0, 2.0], [0, 0])),
    ("length_mismatch", conversion_csc(2, 2, [0, 1, 2], [1.0, 2.0], [0])),
    ("negative_row", conversion_csc(2, 2, [0, 1, 1], [1.0], [-1])),
    ("out_of_range_row", conversion_csc(2, 2, [0, 1, 1], [1.0], [5])),
    ("negative_col_ptr", conversion_csc(2, 2, [0, -1, 0], [1.0], [0])),
  ]
}

///|
fn conversion_malformed_coo_cases() -> Array[(String, @core.CooMatrix[Double])] {
  [
    ("negative_rows", conversion_coo(-1, 2, [], [], [])),
    ("negative_cols", conversion_coo(2, -1, [], [], [])),
    ("negative_row_coord", conversion_coo(2, 2, [1.0], [-1], [0])),
    ("negative_col_coord", conversion_coo(2, 2, [1.0], [0], [-1])),
    ("out_of_range_row", conversion_coo(2, 2, [1.0], [2], [0])),
    ("out_of_range_col", conversion_coo(2, 2, [1.0], [0], [2])),
    (
      "values_longer_than_row_indices",
      conversion_coo(2, 2, [1.0, 2.0], [0], [0, 1]),
    ),
    ("shorter_values", conversion_coo(2, 2, [1.0], [0, 1], [1, 0])),
    ("shorter_col_indices", conversion_coo(2, 2, [1.0], [0], [])),
  ]
}

///|
test "conversion checked: to_dense_checked matches to_dense on valid shapes" {
  let rectangular = @core.from_dense([[1.0, 0.0, 2.0], [0.0, 3.0, 0.0]], 0.0)
  let expected = @core.to_dense(rectangular, 0.0)
  match @core.to_dense_checked(rectangular, 0.0) {
    Ok(actual) => assert_eq(actual, expected)
    Err(_) => fail("to_dense_checked rejected a valid rectangular matrix")
  }
  assert_eq(expected, [[1.0, 0.0, 2.0], [0.0, 3.0, 0.0]])

  let trailing = conversion_csr([5.0], [2], [0, 1, 1, 1])
  match @core.to_dense_checked(trailing, 0.0) {
    Ok(actual) => {
      assert_eq(actual.length(), 3)
      assert_eq(actual[0], [0.0, 0.0, 5.0])
      assert_eq(actual[1], [0.0, 0.0, 0.0])
      assert_eq(actual[2], [0.0, 0.0, 0.0])
    }
    Err(_) => fail("to_dense_checked rejected trailing empty rows")
  }

  let empty = conversion_csr([], [], [0])
  match @core.to_dense_checked(empty, 0.0) {
    Ok(actual) => assert_eq(actual.length(), 0)
    Err(_) => fail("to_dense_checked rejected an empty matrix")
  }

  let empty_rows = conversion_csr([], [], [0, 0, 0])
  match @core.to_dense_checked(empty_rows, 0.0) {
    Ok(actual) => {
      assert_eq(actual.length(), 2)
      assert_eq(actual[0].length(), 0)
      assert_eq(actual[1].length(), 0)
    }
    Err(_) => fail("to_dense_checked rejected consistently empty rows")
  }
}

///|
test "conversion checked: to_dense_checked rejects malformed CSR" {
  for item in conversion_malformed_csr_cases() {
    let (label, matrix) = item
    conversion_checked_expect_err(@core.to_dense_checked(matrix, 0.0), label)
    let dense = @core.to_dense(matrix, 0.0)
    let rows = if matrix.row_ptr.length() > 0 {
      matrix.row_ptr.length() - 1
    } else {
      0
    }
    assert_eq(dense.length(), rows)
  }
  let negative = @core.to_dense(conversion_negative_column(), 0.0)
  assert_eq(negative.length(), 1)
  assert_eq(negative[0].length(), 0)
  assert_eq(@core.to_dense(conversion_tail_out_of_bounds(), 0.0), [[1.0]])
}

///|
test "conversion checked: transpose_checked matches transpose on valid shapes" {
  let rectangular = @core.from_dense([[1.0, 0.0, 2.0], [0.0, 3.0, 0.0]], 0.0)
  let expected = @core.transpose(rectangular)
  match @core.transpose_checked(rectangular) {
    Ok(actual) => {
      assert_eq(actual.values, expected.values)
      assert_eq(actual.col_indices, expected.col_indices)
      assert_eq(actual.row_ptr, expected.row_ptr)
      assert_eq(@core.to_dense(actual, 0.0), [
        [1.0, 0.0],
        [0.0, 3.0],
        [2.0, 0.0],
      ])
    }
    Err(_) => fail("transpose_checked rejected a valid rectangular matrix")
  }

  let empty = conversion_csr([], [], [0])
  match @core.transpose_checked(empty) {
    Ok(actual) => {
      assert_eq(actual.values.length(), 0)
      assert_eq(actual.col_indices.length(), 0)
      assert_eq(actual.row_ptr, [0])
    }
    Err(_) => fail("transpose_checked rejected an empty matrix")
  }

  let trailing = conversion_csr([1.0], [0], [0, 1, 1, 1])
  match @core.transpose_checked(trailing) {
    Ok(actual) => {
      assert_eq(actual.values, [1.0])
      assert_eq(actual.col_indices, [0])
      assert_eq(actual.row_ptr, [0, 1])
    }
    Err(_) => fail("transpose_checked rejected trailing empty rows")
  }
}

///|
test "conversion checked: transpose_checked rejects malformed CSR" {
  for item in conversion_malformed_csr_cases() {
    let (label, matrix) = item
    conversion_checked_expect_err(@core.transpose_checked(matrix), label)
    let transposed = @core.transpose(matrix)
    assert_eq(transposed.row_ptr[0], 0)
    assert_eq(transposed.values.length(), transposed.col_indices.length())
  }
}

///|
test "conversion checked: to_coo_checked matches to_coo on valid shapes" {
  let rectangular = @core.from_dense([[1.0, 0.0, 2.0], [0.0, 3.0, 0.0]], 0.0)
  let expected = @core.to_coo(rectangular)
  match @core.to_coo_checked(rectangular) {
    Ok(actual) => {
      assert_eq(actual.rows, 2)
      assert_eq(actual.cols, 3)
      assert_eq(actual.values, expected.values)
      assert_eq(actual.row_indices, expected.row_indices)
      assert_eq(actual.col_indices, expected.col_indices)
    }
    Err(_) => fail("to_coo_checked rejected a valid rectangular matrix")
  }

  let trailing = conversion_csr([2.0], [1], [0, 0, 1, 1])
  match @core.to_coo_checked(trailing) {
    Ok(actual) => {
      assert_eq(actual.rows, 3)
      assert_eq(actual.cols, 2)
      assert_eq(actual.values, [2.0])
      assert_eq(actual.row_indices, [1])
      assert_eq(actual.col_indices, [1])
    }
    Err(_) => fail("to_coo_checked rejected trailing empty columns")
  }

  let empty = conversion_csr([], [], [0])
  match @core.to_coo_checked(empty) {
    Ok(actual) => {
      assert_eq(actual.rows, 0)
      assert_eq(actual.cols, 0)
      assert_eq(actual.values.length(), 0)
    }
    Err(_) => fail("to_coo_checked rejected an empty matrix")
  }
}

///|
test "conversion checked: to_coo_checked rejects malformed CSR" {
  for item in conversion_malformed_csr_cases() {
    let (label, matrix) = item
    conversion_checked_expect_err(@core.to_coo_checked(matrix), label)
    let coo = @core.to_coo(matrix)
    assert_eq(coo.values.length(), coo.row_indices.length())
    assert_eq(coo.values.length(), coo.col_indices.length())
  }
}

///|
test "conversion checked: csr_to_csc_checked matches csr_to_csc on valid CSR" {
  let rectangular = @core.from_dense([[1.0, 0.0, 2.0], [0.0, 3.0, 0.0]], 0.0)
  let expected = @core.csr_to_csc(rectangular)
  match @core.csr_to_csc_checked(rectangular) {
    Ok(actual) => {
      assert_eq(actual.rows, expected.rows)
      assert_eq(actual.cols, expected.cols)
      assert_eq(actual.values, expected.values)
      assert_eq(actual.row_indices, expected.row_indices)
      assert_eq(actual.col_ptr, expected.col_ptr)
      match @core.csc_to_csr_checked(actual) {
        Ok(restored) =>
          assert_eq(@core.to_dense(restored, 0.0), [
            [1.0, 0.0, 2.0],
            [0.0, 3.0, 0.0],
          ])
        Err(_) => fail("csc_to_csr_checked rejected valid CSC output")
      }
    }
    Err(_) => fail("csr_to_csc_checked rejected a valid rectangular matrix")
  }

  let trailing = conversion_csr([2.0], [1], [0, 0, 1, 1])
  match @core.csr_to_csc_checked(trailing) {
    Ok(actual) => {
      assert_eq(actual.rows, 3)
      assert_eq(actual.cols, 2)
      assert_eq(actual.values, [2.0])
      assert_eq(actual.row_indices, [1])
      assert_eq(actual.col_ptr, [0, 0, 1])
    }
    Err(_) => fail("csr_to_csc_checked rejected trailing empty columns")
  }

  let empty = conversion_csr([], [], [0])
  match @core.csr_to_csc_checked(empty) {
    Ok(actual) => {
      assert_eq(actual.rows, 0)
      assert_eq(actual.cols, 0)
      assert_eq(actual.col_ptr, [0])
    }
    Err(_) => fail("csr_to_csc_checked rejected an empty matrix")
  }
}

///|
test "conversion checked: csr_to_csc_checked rejects malformed CSR" {
  for item in conversion_malformed_csr_cases() {
    let (label, matrix) = item
    conversion_checked_expect_err(@core.csr_to_csc_checked(matrix), label)
    let csc = @core.csr_to_csc(matrix)
    assert_eq(csc.values.length(), csc.row_indices.length())
    assert_eq(csc.col_ptr[0], 0)
  }
}

///|
test "conversion checked: csc conversions match unchecked and reject malformed CSC" {
  let csc = conversion_csc(3, 4, [0, 1, 1, 3, 3], [1.0, 2.0, 3.0], [0, 2, 1])
  let expected_csr = @core.csc_to_csr(csc)
  match @core.csc_to_csr_checked(csc) {
    Ok(actual) => {
      assert_eq(actual.values, expected_csr.values)
      assert_eq(actual.col_indices, expected_csr.col_indices)
      assert_eq(actual.row_ptr, expected_csr.row_ptr)
    }
    Err(_) => fail("csc_to_csr_checked rejected a valid CSC matrix")
  }
  let expected_coo = @core.csc_to_coo(csc)
  match @core.csc_to_coo_checked(csc) {
    Ok(actual) => {
      assert_eq(actual.rows, 3)
      assert_eq(actual.cols, 4)
      assert_eq(actual.values, expected_coo.values)
      assert_eq(actual.row_indices, expected_coo.row_indices)
      assert_eq(actual.col_indices, expected_coo.col_indices)
    }
    Err(_) => fail("csc_to_coo_checked rejected a valid CSC matrix")
  }

  let empty = conversion_csc(0, 0, [0], [], [])
  match @core.csc_to_csr_checked(empty) {
    Ok(actual) => assert_eq(actual.row_ptr, [0])
    Err(_) => fail("csc_to_csr_checked rejected an empty CSC matrix")
  }
  match @core.csc_to_coo_checked(empty) {
    Ok(actual) => {
      assert_eq(actual.rows, 0)
      assert_eq(actual.cols, 0)
      assert_eq(actual.values.length(), 0)
    }
    Err(_) => fail("csc_to_coo_checked rejected an empty CSC matrix")
  }

  let empty_columns = conversion_csc(2, 3, [0, 0, 0, 0], [], [])
  match @core.csc_to_csr_checked(empty_columns) {
    Ok(actual) => assert_eq(actual.row_ptr, [0, 0, 0])
    Err(_) => fail("csc_to_csr_checked rejected empty columns")
  }

  for item in conversion_malformed_csc_cases() {
    let (label, malformed) = item
    conversion_checked_expect_err(@core.csc_to_csr_checked(malformed), label)
    conversion_checked_expect_err(@core.csc_to_coo_checked(malformed), label)
    let csr = @core.csc_to_csr(malformed)
    assert_eq(csr.row_ptr[0], 0)
    assert_eq(csr.values.length(), csr.col_indices.length())
    let coo = @core.csc_to_coo(malformed)
    assert_eq(coo.values.length(), coo.row_indices.length())
    assert_eq(coo.values.length(), coo.col_indices.length())
  }
}

///|
test "conversion checked: coo_to_csc_checked matches coo_to_csc on valid COO" {
  let coo = conversion_coo(2, 3, [2.0, 1.0, 3.0, 4.0], [1, 0, 0, 1], [
    2, 1, 0, 2,
  ])
  let expected = @core.coo_to_csc(coo)
  match @core.coo_to_csc_checked(coo) {
    Ok(actual) => {
      assert_eq(actual.rows, 2)
      assert_eq(actual.cols, 3)
      assert_eq(actual.values, expected.values)
      assert_eq(actual.row_indices, expected.row_indices)
      assert_eq(actual.col_ptr, expected.col_ptr)
      assert_eq(actual.values, [3.0, 1.0, 6.0])
    }
    Err(_) => fail("coo_to_csc_checked rejected a valid COO matrix")
  }

  let trailing = conversion_coo(2, 4, [2.0, 3.0], [0, 1], [0, 0])
  match @core.coo_to_csc_checked(trailing) {
    Ok(actual) => {
      assert_eq(actual.rows, 2)
      assert_eq(actual.cols, 4)
      assert_eq(actual.values, [2.0, 3.0])
      assert_eq(actual.row_indices, [0, 1])
      assert_eq(actual.col_ptr, [0, 2, 2, 2, 2])
    }
    Err(_) => fail("coo_to_csc_checked rejected trailing empty columns")
  }

  let empty = conversion_coo(2, 3, [], [], [])
  match @core.coo_to_csc_checked(empty) {
    Ok(actual) => {
      assert_eq(actual.rows, 2)
      assert_eq(actual.cols, 3)
      assert_eq(actual.col_ptr, [0, 0, 0, 0])
    }
    Err(_) => fail("coo_to_csc_checked rejected an empty COO matrix")
  }
}

///|
test "conversion checked: coo_to_csc_checked rejects malformed COO" {
  for item in conversion_malformed_coo_cases() {
    let (label, coo) = item
    conversion_checked_expect_err(@core.coo_to_csc_checked(coo), label)
    let csc = @core.coo_to_csc(coo)
    assert_eq(csc.col_ptr[0], 0)
    assert_eq(csc.values.length(), csc.row_indices.length())
  }
}

///|
test "conversion checked: from_coo guards malformed COO without panic" {
  let negative_rows = conversion_coo(-1, 2, [], [], [])
  assert_eq(@core.from_coo(negative_rows).row_ptr, [0])
  conversion_checked_expect_err(
    @core.from_coo_checked(negative_rows),
    "negative_rows",
  )

  let longer_values = conversion_coo(2, 2, [1.0, 2.0], [0], [0, 1])
  let csr = @core.from_coo(longer_values)
  assert_eq(csr.values, [1.0])
  assert_eq(csr.col_indices, [0])
  assert_eq(csr.row_ptr, [0, 1, 1])
  conversion_checked_expect_err(
    @core.from_coo_checked(longer_values),
    "longer_values",
  )

  let no_col_indices = conversion_coo(2, 2, [1.0, 2.0], [0], [])
  let empty = @core.from_coo(no_col_indices)
  assert_eq(empty.values.length(), 0)
  assert_eq(empty.row_ptr, [0, 0, 0])
}

///|
test "conversion checked: to_csc_checked matches unchecked and guards malformed CSR" {
  let rectangular = @core.from_dense([[1.0, 0.0, 2.0], [0.0, 3.0, 0.0]], 0.0)
  let expected = @algebra.to_csc(rectangular)
  match @algebra.to_csc_checked(rectangular) {
    Ok(actual) => {
      assert_eq(actual.values, expected.values)
      assert_eq(actual.col_indices, expected.col_indices)
      assert_eq(actual.row_ptr, expected.row_ptr)
    }
    Err(_) => fail("to_csc_checked rejected a valid rectangular matrix")
  }
  let empty = conversion_csr([], [], [0])
  match @algebra.to_csc_checked(empty) {
    Ok(actual) => {
      assert_eq(actual.values.length(), 0)
      assert_eq(actual.row_ptr, [0])
    }
    Err(_) => fail("to_csc_checked rejected an empty matrix")
  }
  for item in conversion_malformed_csr_cases() {
    let (label, matrix) = item
    conversion_checked_expect_err(@algebra.to_csc_checked(matrix), label)
    let result = @algebra.to_csc(matrix)
    assert_eq(result.values.length(), 0)
    assert_eq(result.col_indices.length(), 0)
    assert_eq(result.row_ptr, [0])
  }
}

///|
test "conversion checked: csr_to_bsr_checked and bsr_to_csr_checked guard malformed storage" {
  let dense = [[1.0, 0.0], [0.0, 2.0]]
  let csr = @core.from_dense(dense, 0.0)
  let expected = @core.csr_to_bsr(csr, 2)
  match @core.csr_to_bsr_checked(csr, 2) {
    Ok(actual) => {
      assert_eq(actual.block_size, expected.block_size)
      assert_eq(actual.block_row_ptr, expected.block_row_ptr)
      assert_eq(actual.block_col_indices, expected.block_col_indices)
      assert_eq(actual.blocks, expected.blocks)
      match @core.bsr_to_csr_checked(actual) {
        Ok(restored) => assert_eq(@core.to_dense(restored, 0.0), dense)
        Err(_) => fail("bsr_to_csr_checked rejected a valid BSR matrix")
      }
    }
    Err(_) => fail("csr_to_bsr_checked rejected a valid CSR matrix")
  }

  let empty_csr = conversion_csr([], [], [0])
  match @core.csr_to_bsr_checked(empty_csr, 2) {
    Ok(empty_bsr) => {
      assert_eq(empty_bsr.block_row_ptr, [0])
      assert_eq(empty_bsr.blocks.length(), 0)
      match @core.bsr_to_csr_checked(empty_bsr) {
        Ok(restored) => assert_eq(restored.row_ptr, [0])
        Err(_) => fail("bsr_to_csr_checked rejected an empty BSR matrix")
      }
    }
    Err(_) => fail("csr_to_bsr_checked rejected an empty CSR matrix")
  }

  conversion_checked_expect_err(
    @core.csr_to_bsr_checked(csr, 0),
    "zero_block_size",
  )
  conversion_checked_expect_err(
    @core.csr_to_bsr_checked(csr, -1),
    "negative_block_size",
  )
  assert_eq(@core.csr_to_bsr(csr, 0).block_row_ptr, [0])
  assert_eq(@core.csr_to_bsr(csr, -1).blocks.length(), 0)

  for item in conversion_malformed_csr_cases() {
    let (label, matrix) = item
    conversion_checked_expect_err(@core.csr_to_bsr_checked(matrix, 2), label)
    let bsr = @core.csr_to_bsr(matrix, 2)
    assert_eq(bsr.block_row_ptr, [0])
    assert_eq(bsr.blocks.length(), 0)
  }

  let unit_block : Array[Double] = [1.0, 0.0, 0.0, 0.0]
  let malformed_bsr_cases : Array[(String, @core.BSRMatrix)] = [
    ("zero_block_size", conversion_bsr(0, [0], [], [])),
    ("empty_block_row_ptr", conversion_bsr(2, [], [], [])),
    ("wrong_start", conversion_bsr(2, [1, 1], [], [])),
    ("metadata_mismatch", conversion_bsr(2, [0, 1], [], [])),
    ("block_count_mismatch", conversion_bsr(2, [0, 1], [0], [])),
    (
      "non_monotonic_block_row_ptr",
      conversion_bsr(2, [0, 2, 1, 2], [0, 0], [unit_block, unit_block]),
    ),
    ("underfilled_block", conversion_bsr(2, [0, 1], [0], [[1.0]])),
    ("negative_block_col", conversion_bsr(2, [0, 1], [-1], [unit_block])),
    ("block_area_overflow", conversion_bsr(65536, [0], [], [])),
  ]
  for item in malformed_bsr_cases {
    let (label, bsr) = item
    conversion_checked_expect_err(@core.bsr_to_csr_checked(bsr), label)
    let restored = @core.bsr_to_csr(bsr)
    assert_eq(restored.values.length(), 0)
    assert_eq(restored.col_indices.length(), 0)
    assert_eq(restored.row_ptr, [0])
  }
}

///|
test "conversion checked: csr_to_sell_checked guards malformed CSR and sigma" {
  let csr = @core.from_dense([[1.0, 0.0, 2.0], [0.0, 3.0, 0.0]], 0.0)
  let expected = @core.csr_to_sell(csr, 2)
  match @core.csr_to_sell_checked(csr, 2) {
    Ok(actual) => {
      assert_eq(actual.rows, expected.rows)
      assert_eq(actual.sigma, expected.sigma)
      assert_eq(actual.values, expected.values)
      assert_eq(actual.col_indices, expected.col_indices)
      assert_eq(actual.slice_lengths, expected.slice_lengths)
      assert_eq(actual.slice_offsets, expected.slice_offsets)
      assert_eq(actual.row_lengths, expected.row_lengths)
      assert_eq(actual.row_permutation, expected.row_permutation)
      assert_eq(actual.inverse_permutation, expected.inverse_permutation)
    }
    Err(_) => fail("csr_to_sell_checked rejected a valid CSR matrix")
  }

  let empty = conversion_csr([], [], [0])
  match @core.csr_to_sell_checked(empty, 2) {
    Ok(actual) => {
      assert_eq(actual.rows, 0)
      assert_eq(actual.values.length(), 0)
    }
    Err(_) => fail("csr_to_sell_checked rejected an empty matrix")
  }

  conversion_checked_expect_err(@core.csr_to_sell_checked(csr, 0), "zero_sigma")
  conversion_checked_expect_err(
    @core.csr_to_sell_checked(csr, -1),
    "negative_sigma",
  )
  let zero_sigma = @core.csr_to_sell(csr, 0)
  assert_eq(zero_sigma.rows, 2)
  assert_eq(zero_sigma.values.length(), 0)

  for item in conversion_malformed_csr_cases() {
    let (label, matrix) = item
    conversion_checked_expect_err(@core.csr_to_sell_checked(matrix, 2), label)
    let sell = @core.csr_to_sell(matrix, 2)
    assert_eq(sell.values.length(), 0)
    assert_eq(sell.col_indices.length(), 0)
  }
}

///|
test "conversion checked: adjacency conversions guard malformed CSR" {
  let directed = @core.from_dense(
    [[0.0, 1.0, 0.0], [0.0, 0.0, 1.0], [1.0, 0.0, 0.0]],
    0.0,
  )
  match @core.to_adjacency_list_checked(directed) {
    Ok(actual) => assert_eq(actual, [[1], [2], [0]])
    Err(_) => fail("to_adjacency_list_checked rejected a valid CSR matrix")
  }
  let empty = conversion_csr([], [], [0])
  match @core.to_adjacency_list_checked(empty) {
    Ok(actual) => assert_eq(actual.length(), 0)
    Err(_) => fail("to_adjacency_list_checked rejected an empty matrix")
  }
  for item in conversion_malformed_csr_cases() {
    let (label, matrix) = item
    conversion_checked_expect_err(
      @core.to_adjacency_list_checked(matrix),
      label,
    )
    let adjacency = @core.to_adjacency_list(matrix)
    let rows = if matrix.row_ptr.length() > 0 {
      matrix.row_ptr.length() - 1
    } else {
      0
    }
    assert_eq(adjacency.length(), rows)
  }
}

///|
test "conversion checked: ordering guards malformed CSR" {
  for item in conversion_malformed_csr_cases() {
    let (label, matrix) = item
    let ordering = @core.rcm_ordering(matrix)
    assert_eq(ordering.length(), 0)
    let nodes = if matrix.row_ptr.length() > 0 {
      matrix.row_ptr.length() - 1
    } else {
      0
    }
    let perm = Array::make(nodes, 0)
    let reordered = @core.apply_ordering(matrix, perm)
    assert_eq(reordered.values.length(), 0)
    assert_eq(reordered.col_indices.length(), 0)
    assert_eq(reordered.row_ptr, [0])
    assert_eq(label.length() > 0, true)
  }
}

///|
test "conversion checked: root facade re-exports checked conversion entries" {
  let dense : Array[Array[Double]] = [[1.0, 0.0, 2.0], [0.0, 3.0, 0.0]]
  let matrix = @core.from_dense(dense, 0.0)
  match @root.to_dense_checked(matrix, 0.0) {
    Ok(value) => assert_eq(value, dense)
    Err(_) => fail("root to_dense_checked rejected valid input")
  }
  match @root.to_coo_checked(matrix) {
    Ok(coo) => {
      assert_eq(coo.rows, 2)
      assert_eq(coo.cols, 3)
      assert_eq(coo.values, [1.0, 2.0, 3.0])
    }
    Err(_) => fail("root to_coo_checked rejected valid input")
  }
  match @root.transpose_checked(matrix) {
    Ok(transposed) => {
      let expected = @core.transpose(matrix)
      assert_eq(transposed.values, expected.values)
      assert_eq(transposed.col_indices, expected.col_indices)
      assert_eq(transposed.row_ptr, expected.row_ptr)
    }
    Err(_) => fail("root transpose_checked rejected valid input")
  }
  let csc = match @root.csr_to_csc_checked(matrix) {
    Ok(value) => value
    Err(_) => fail("root csr_to_csc_checked rejected valid input")
  }
  match @root.csc_to_csr_checked(csc) {
    Ok(value) => assert_eq(@core.to_dense(value, 0.0), dense)
    Err(_) => fail("root csc_to_csr_checked rejected valid CSC")
  }
  let coo = @root.to_coo(matrix)
  match @root.coo_to_csc_checked(coo) {
    Ok(value) => assert_eq(value.values, @core.coo_to_csc(coo).values)
    Err(_) => fail("root coo_to_csc_checked rejected valid COO")
  }
  match @root.csc_to_coo_checked(csc) {
    Ok(value) => {
      assert_eq(value.rows, 2)
      assert_eq(value.cols, 3)
    }
    Err(_) => fail("root csc_to_coo_checked rejected valid CSC")
  }
  match @root.to_csc_checked(matrix) {
    Ok(value) => assert_eq(value.values, @algebra.to_csc(matrix).values)
    Err(_) => fail("root to_csc_checked rejected valid CSR")
  }
  let bsr = match @root.csr_to_bsr_checked(matrix, 2) {
    Ok(value) => value
    Err(_) => fail("root csr_to_bsr_checked rejected valid CSR")
  }
  match @root.bsr_to_csr_checked(bsr) {
    Ok(value) => assert_eq(@core.to_dense(value, 0.0), dense)
    Err(_) => fail("root bsr_to_csr_checked rejected valid BSR")
  }
  match @root.csr_to_sell_checked(matrix, 2) {
    Ok(value) => assert_eq(value.rows, 2)
    Err(_) => fail("root csr_to_sell_checked rejected valid CSR")
  }
}
