///|
fn f2_raw_double(
  values : Array[Double],
  col_indices : Array[Int32],
  row_ptr : Array[Int32],
  cols : Int32,
) -> @core.SparseMatrix[Double] {
  @core.SparseMatrix::{ values, col_indices, row_ptr, cols, }
}

///|
fn[T] f2_expect_dimension(
  result : Result[T, @core.SparseError],
  label : String,
) -> Unit raise {
  match result {
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(_) => fail("expected DimensionMismatch for \{label}")
    Ok(_) => fail("expected DimensionMismatch but succeeded for \{label}")
  }
}

///|
fn[T] f2_expect_numerical(
  result : Result[T, @core.SparseError],
  label : String,
) -> Unit raise {
  match result {
    Err(@core.SparseError::NumericalBreakdown) => ()
    Err(_) => fail("expected NumericalBreakdown for \{label}")
    Ok(_) => fail("expected NumericalBreakdown but succeeded for \{label}")
  }
}

///|
fn f2_assert_vec_close(
  actual : Array[Double],
  expected : Array[Double],
  tolerance : Double,
  label : String,
) -> Unit raise {
  assert_eq(actual.length(), expected.length())
  for index = 0; index < actual.length(); index = index + 1 {
    if (actual[index] - expected[index]).abs() > tolerance {
      fail(
        "\{label} index \{index}: expected \{expected[index]}, got \{actual[index]}",
      )
    }
  }
}

///|
fn f2_assert_dense_close(
  actual : Array[Array[Double]],
  expected : Array[Array[Double]],
  tolerance : Double,
  label : String,
) -> Unit raise {
  assert_eq(actual.length(), expected.length())
  for row = 0; row < actual.length(); row = row + 1 {
    assert_eq(actual[row].length(), expected[row].length())
    for col = 0; col < actual[row].length(); col = col + 1 {
      if (actual[row][col] - expected[row][col]).abs() > tolerance {
        fail(
          "\{label} (\{row},\{col}): expected \{expected[row][col]}, got \{actual[row][col]}",
        )
      }
    }
  }
}

///|
fn f2_dense_transpose_mul(
  dense : Array[Array[Double]],
  x : Array[Double],
) -> Array[Double] {
  let rows = dense.length()
  let cols = if rows > 0 { dense[0].length() } else { 0 }
  let y = Array::make(cols, 0.0)
  for row = 0; row < rows; row = row + 1 {
    for col = 0; col < cols; col = col + 1 {
      y[col] = y[col] + dense[row][col] * x[row]
    }
  }
  y
}

///|
fn f2_dense_spmv(
  dense : Array[Array[Double]],
  x : Array[Double],
) -> Array[Double] {
  let rows = dense.length()
  let cols = if rows > 0 { dense[0].length() } else { 0 }
  let y = Array::make(rows, 0.0)
  for row = 0; row < rows; row = row + 1 {
    let mut sum = 0.0
    for col = 0; col < cols; col = col + 1 {
      sum = sum + dense[row][col] * x[col]
    }
    y[row] = sum
  }
  y
}

///|
fn f2_dense_ata_mul(
  dense : Array[Array[Double]],
  x : Array[Double],
) -> Array[Double] {
  f2_dense_transpose_mul(dense, f2_dense_spmv(dense, x))
}

///|
fn f2_dense_kron(
  a : Array[Array[Double]],
  b : Array[Array[Double]],
) -> Array[Array[Double]] {
  let a_rows = a.length()
  let a_cols = if a_rows > 0 { a[0].length() } else { 0 }
  let b_rows = b.length()
  let b_cols = if b_rows > 0 { b[0].length() } else { 0 }
  let rows = a_rows * b_rows
  let cols = a_cols * b_cols
  let result : Array[Array[Double]] = []
  for _row = 0; _row < rows; _row = _row + 1 {
    result.push(Array::make(cols, 0.0))
  }
  for a_row = 0; a_row < a_rows; a_row = a_row + 1 {
    for b_row = 0; b_row < b_rows; b_row = b_row + 1 {
      let out_row = a_row * b_rows + b_row
      for a_col = 0; a_col < a_cols; a_col = a_col + 1 {
        for b_col = 0; b_col < b_cols; b_col = b_col + 1 {
          let out_col = a_col * b_cols + b_col
          result[out_row][out_col] = result[out_row][out_col] +
            a[a_row][a_col] * b[b_row][b_col]
        }
      }
    }
  }
  result
}

///|
fn f2_dense_elementwise_div(
  a : Array[Array[Double]],
  b : Array[Array[Double]],
) -> Array[Array[Double]] {
  let rows = a.length()
  let cols = if rows > 0 { a[0].length() } else { 0 }
  let result : Array[Array[Double]] = []
  for row = 0; row < rows; row = row + 1 {
    let output_row = Array::make(cols, 0.0)
    for col = 0; col < cols; col = col + 1 {
      if a[row][col] != 0.0 && b[row][col] != 0.0 {
        output_row[col] = a[row][col] / b[row][col]
      }
    }
    result.push(output_row)
  }
  result
}

///|
fn f2_dense_forward_solve(
  dense : Array[Array[Double]],
  b : Array[Double],
) -> Array[Double] {
  let n = dense.length()
  let x = Array::make(n, 0.0)
  for row = 0; row < n; row = row + 1 {
    let mut sum = b[row]
    for col = 0; col < row; col = col + 1 {
      sum = sum - dense[row][col] * x[col]
    }
    x[row] = sum / dense[row][row]
  }
  x
}

///|
fn f2_dense_backward_solve(
  dense : Array[Array[Double]],
  b : Array[Double],
) -> Array[Double] {
  let n = dense.length()
  let x = Array::make(n, 0.0)
  let mut row = n - 1
  while row >= 0 {
    let mut sum = b[row]
    for col = row + 1; col < n; col = col + 1 {
      sum = sum - dense[row][col] * x[col]
    }
    x[row] = sum / dense[row][row]
    row = row - 1
  }
  x
}

///|
test "f2-1 transpose_mul and transpose_ata_mul match dense oracle" {
  let dense : Array[Array[Double]] = [[1.0, 2.0, 0.0], [0.0, 3.0, 4.0]]
  let matrix = @core.from_dense(dense, 0.0)
  let x : Array[Double] = [2.0, -1.0]
  let actual = match @core.transpose_mul(matrix, x) {
    Ok(value) => value
    Err(_) => fail("transpose_mul rejected a valid rectangular matrix")
  }
  f2_assert_vec_close(
    actual,
    f2_dense_transpose_mul(dense, x),
    1.0e-12,
    "transpose_mul dense oracle",
  )
  f2_assert_vec_close(actual, [2.0, 1.0, -4.0], 1.0e-12, "transpose_mul hand")

  let x_ata : Array[Double] = [1.0, -1.0, 2.0]
  let ata = match @core.transpose_ata_mul(matrix, x_ata) {
    Ok(value) => value
    Err(_) => fail("transpose_ata_mul rejected a valid rectangular matrix")
  }
  f2_assert_vec_close(
    ata,
    f2_dense_ata_mul(dense, x_ata),
    1.0e-12,
    "transpose_ata_mul dense oracle",
  )
  f2_assert_vec_close(
    ata,
    [-1.0, 13.0, 20.0],
    1.0e-12,
    "transpose_ata_mul hand",
  )

  let trailing = f2_raw_double([1.0, 2.0], [0, 2], [0, 2, 2], 4)
  let trailing_result = match @core.transpose_mul(trailing, [3.0, -1.0]) {
    Ok(value) => value
    Err(_) => fail("transpose_mul rejected explicit trailing columns")
  }
  f2_assert_vec_close(
    trailing_result,
    [3.0, 0.0, 6.0, 0.0],
    1.0e-12,
    "transpose_mul trailing columns",
  )

  let int_matrix : @core.SparseMatrix[Int32] = @core.from_dense(
    [[1, 2, 3], [4, 5, 6]],
    0,
  )
  let int_result = match @core.transpose_mul(int_matrix, [1, 2]) {
    Ok(value) => value
    Err(_) => fail("Int32 transpose_mul rejected a valid matrix")
  }
  assert_eq(int_result, [9, 12, 15])
}

///|
test "f2-1 transpose multiplication handles empty shapes and errors" {
  let empty_rows = f2_raw_double([], [], [0], 3)
  let empty_x : Array[Double] = []
  let from_empty_rows = match @core.transpose_mul(empty_rows, empty_x) {
    Ok(value) => value
    Err(_) => fail("transpose_mul rejected a 0x3 matrix with empty vector")
  }
  f2_assert_vec_close(from_empty_rows, [0.0, 0.0, 0.0], 1.0e-12, "0x3")
  let ata_empty_rows = match
    @core.transpose_ata_mul(empty_rows, [1.0, 2.0, 3.0]) {
    Ok(value) => value
    Err(_) => fail("transpose_ata_mul rejected a 0x3 matrix")
  }
  f2_assert_vec_close(ata_empty_rows, [0.0, 0.0, 0.0], 1.0e-12, "0x3 ata")

  let zero_columns = f2_raw_double([], [], [0, 0, 0], 0)
  let from_zero_columns = match @core.transpose_mul(zero_columns, [1.0, 2.0]) {
    Ok(value) => value
    Err(_) => fail("transpose_mul rejected a 2x0 matrix")
  }
  assert_eq(from_zero_columns.length(), 0)
  let zero_x : Array[Double] = []
  let ata_zero_columns = match @core.transpose_ata_mul(zero_columns, zero_x) {
    Ok(value) => value
    Err(_) => fail("transpose_ata_mul rejected a 2x0 matrix")
  }
  assert_eq(ata_zero_columns.length(), 0)

  f2_expect_dimension(
    @core.transpose_mul(empty_rows, [1.0, 2.0]),
    "transpose_mul x length equals cols instead of rows",
  )
  f2_expect_dimension(
    @core.transpose_ata_mul(empty_rows, [1.0]),
    "transpose_ata_mul x length mismatch",
  )
  f2_expect_dimension(
    @core.transpose_ata_mul(zero_columns, [1.0]),
    "transpose_ata_mul zero columns x mismatch",
  )
  let malformed = f2_raw_double([1.0], [2], [0, 1], 2)
  f2_expect_dimension(
    @core.transpose_mul(malformed, [1.0]),
    "transpose_mul malformed CSR",
  )
  f2_expect_dimension(
    @core.transpose_ata_mul(malformed, [1.0, 2.0]),
    "transpose_ata_mul malformed CSR",
  )
}

///|
test "f2-2 kronecker_product matches dense oracle on rectangles" {
  let a_dense : Array[Array[Double]] = [[1.0, 2.0], [0.0, 3.0]]
  let b_dense : Array[Array[Double]] = [[0.0, 4.0, 5.0], [6.0, 0.0, 7.0]]
  let a = @core.from_dense(a_dense, 0.0)
  let b = @core.from_dense(b_dense, 0.0)
  let product = match @core.kronecker_product(a, b) {
    Ok(matrix) => matrix
    Err(_) => fail("kronecker_product rejected valid inputs")
  }
  assert_eq(product.cols, 6)
  let expected = f2_dense_kron(a_dense, b_dense)
  f2_assert_dense_close(
    @core.to_dense(product, 0.0),
    expected,
    1.0e-12,
    "kronecker dense oracle",
  )
  assert_eq(@core.to_dense(product, 0.0), [
    [0.0, 4.0, 5.0, 0.0, 8.0, 10.0],
    [6.0, 0.0, 7.0, 12.0, 0.0, 14.0],
    [0.0, 0.0, 0.0, 0.0, 12.0, 15.0],
    [0.0, 0.0, 0.0, 18.0, 0.0, 21.0],
  ])
  assert_eq(product.values.length(), 12)
  assert_eq(product.row_ptr.length(), 5)

  let rect_a_dense : Array[Array[Double]] = [
    [1.0, 0.0, 0.0, 0.0],
    [0.0, 2.0, 0.0, 0.0],
  ]
  let rect_b_dense : Array[Array[Double]] = [[0.0, 3.0], [4.0, 0.0], [0.0, 0.0]]
  let rect_a = @core.from_dense(rect_a_dense, 0.0)
  let rect_b = @core.from_dense(rect_b_dense, 0.0)
  let rect_product = match @core.kronecker_product(rect_a, rect_b) {
    Ok(matrix) => matrix
    Err(_) => fail("kronecker_product rejected rectangular inputs")
  }
  assert_eq(rect_product.cols, 8)
  assert_eq(rect_product.row_ptr.length(), 7)
  f2_assert_dense_close(
    @core.to_dense(rect_product, 0.0),
    f2_dense_kron(rect_a_dense, rect_b_dense),
    1.0e-12,
    "rectangular kronecker oracle",
  )

  let int_a : @core.SparseMatrix[Int32] = @core.from_dense([[1, 2]], 0)
  let int_b : @core.SparseMatrix[Int32] = @core.from_dense([[3], [4]], 0)
  let int_product = match @core.kronecker_product(int_a, int_b) {
    Ok(matrix) => matrix
    Err(_) => fail("Int32 kronecker_product rejected valid inputs")
  }
  assert_eq(@core.to_dense(int_product, 0), [[3, 6], [4, 8]])
}

///|
test "f2-2 kronecker_product handles empties, normalization, and errors" {
  let empty_a = f2_raw_double([], [], [0], 2)
  let b_rows3 = f2_raw_double([], [], [0, 0, 0, 0], 4)
  let zero_rows = match @core.kronecker_product(empty_a, b_rows3) {
    Ok(matrix) => matrix
    Err(_) => fail("kronecker_product rejected 0x2 by 3x4")
  }
  assert_eq(@core.cols(zero_rows), 8)
  assert_eq(zero_rows.row_ptr, [0])

  let zero_col_a = f2_raw_double([], [], [0, 0, 0], 0)
  let zero_col_result = match @core.kronecker_product(zero_col_a, b_rows3) {
    Ok(matrix) => matrix
    Err(_) => fail("kronecker_product rejected 2x0 by 3x4")
  }
  assert_eq(zero_col_result.cols, 0)
  assert_eq(zero_col_result.row_ptr, [0, 0, 0, 0, 0, 0, 0])

  let rows2_cols3 = f2_raw_double([], [], [0, 0, 0], 3)
  let empty_b_rows = f2_raw_double([], [], [0], 4)
  let zero_result_rows = match
    @core.kronecker_product(rows2_cols3, empty_b_rows) {
    Ok(matrix) => matrix
    Err(_) => fail("kronecker_product rejected 2x3 by 0x4")
  }
  assert_eq(zero_result_rows.cols, 12)
  assert_eq(zero_result_rows.row_ptr, [0])

  let zero_col_b = f2_raw_double([], [], [0, 0, 0, 0, 0], 0)
  let zero_result_cols = match
    @core.kronecker_product(rows2_cols3, zero_col_b) {
    Ok(matrix) => matrix
    Err(_) => fail("kronecker_product rejected 2x3 by 4x0")
  }
  assert_eq(zero_result_cols.cols, 0)
  assert_eq(zero_result_cols.row_ptr.length(), 9)

  let duplicate_a = f2_raw_double([1.0, 1.0, 0.0], [0, 0, 1], [0, 3], 2)
  let duplicate_b = f2_raw_double([3.0, 0.0, 4.0], [0, 1, 1], [0, 3], 2)
  let normalized = match @core.kronecker_product(duplicate_a, duplicate_b) {
    Ok(matrix) => matrix
    Err(_) => fail("kronecker_product rejected duplicate/zero inputs")
  }
  assert_eq(normalized.cols, 4)
  f2_assert_dense_close(
    @core.to_dense(normalized, 0.0),
    [[6.0, 8.0, 0.0, 0.0]],
    1.0e-12,
    "kronecker normalization",
  )

  let malformed = f2_raw_double([1.0], [0], [0], 1)
  f2_expect_dimension(
    @core.kronecker_product(malformed, b_rows3),
    "kronecker malformed left",
  )
  f2_expect_dimension(
    @core.kronecker_product(b_rows3, malformed),
    "kronecker malformed right",
  )
  let huge_cols = f2_raw_double([], [], [0], 2147483647)
  let two_cols = f2_raw_double([], [], [0], 2)
  f2_expect_dimension(
    @core.kronecker_product(huge_cols, two_cols),
    "kronecker dimension overflow",
  )
}

///|
test "f2-3 block_diagonal assembles blocks with metadata and explicit cols" {
  let block_a = @core.from_dense([[1.0, 0.0, 2.0], [0.0, 3.0, 0.0]], 0.0)
  let block_b = @core.from_dense([[4.0, 5.0]], 0.0)
  let block_c = f2_raw_double([], [], [0, 0, 0], 0)
  let block_d = f2_raw_double([], [], [0], 2)
  let blocks : Array[@core.SparseMatrix[Double]] = [
    block_a, block_b, block_c, block_d,
  ]
  let result = match @core.block_diagonal(blocks) {
    Ok(value) => value
    Err(_) => fail("block_diagonal rejected valid blocks")
  }
  let assembled = result.0
  let entries = result.1
  assert_eq(entries.length(), 4)
  assert_eq(entries[0].row_offset, 0)
  assert_eq(entries[0].col_offset, 0)
  assert_eq(entries[0].rows, 2)
  assert_eq(entries[0].cols, 3)
  assert_eq(entries[1].row_offset, 2)
  assert_eq(entries[1].col_offset, 3)
  assert_eq(entries[1].rows, 1)
  assert_eq(entries[1].cols, 2)
  assert_eq(entries[2].row_offset, 3)
  assert_eq(entries[2].col_offset, 5)
  assert_eq(entries[2].rows, 2)
  assert_eq(entries[2].cols, 0)
  assert_eq(entries[3].row_offset, 5)
  assert_eq(entries[3].col_offset, 5)
  assert_eq(entries[3].rows, 0)
  assert_eq(entries[3].cols, 2)

  assert_eq(assembled.cols, 7)
  assert_eq(assembled.row_ptr, [0, 2, 3, 5, 5, 5])
  assert_eq(assembled.col_indices, [0, 2, 1, 3, 4])
  assert_eq(assembled.values, [1.0, 2.0, 3.0, 4.0, 5.0])
  assert_eq(@core.to_dense(assembled, 0.0), [
    [1.0, 0.0, 2.0, 0.0, 0.0, 0.0, 0.0],
    [0.0, 3.0, 0.0, 0.0, 0.0, 0.0, 0.0],
    [0.0, 0.0, 0.0, 4.0, 5.0, 0.0, 0.0],
    [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
    [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
  ])

  let empty_blocks : Array[@core.SparseMatrix[Double]] = []
  let empty_result = match @core.block_diagonal(empty_blocks) {
    Ok(value) => value
    Err(_) => fail("block_diagonal rejected an empty block list")
  }
  assert_eq(empty_result.0.row_ptr, [0])
  assert_eq(empty_result.0.cols, 0)
  assert_eq(empty_result.0.values, [])
  assert_eq(empty_result.1.length(), 0)

  let malformed = f2_raw_double([1.0], [0], [0], 1)
  f2_expect_dimension(
    @core.block_diagonal([malformed]),
    "block_diagonal malformed block",
  )
  let huge = f2_raw_double([], [], [0], 2147483647)
  let one_col = f2_raw_double([], [], [0], 1)
  f2_expect_dimension(
    @core.block_diagonal([huge, one_col]),
    "block_diagonal column overflow",
  )

  let int_blocks : Array[@core.SparseMatrix[Int32]] = [
    @core.from_dense([[1, 2]], 0),
    @core.from_dense([[3], [4]], 0),
  ]
  let int_result = match @core.block_diagonal(int_blocks) {
    Ok(value) => value
    Err(_) => fail("Int32 block_diagonal rejected valid blocks")
  }
  assert_eq(@core.to_dense(int_result.0, 0), [[1, 2, 0], [0, 0, 3], [0, 0, 4]])
  assert_eq(int_result.0.cols, 3)
  assert_eq(int_result.1.length(), 2)
  assert_eq(int_result.1[1].row_offset, 1)
  assert_eq(int_result.1[1].col_offset, 2)
}

///|
test "f2-4 elementwise_div matches dense oracle and filters protected positions" {
  let a_dense : Array[Array[Double]] = [[2.0, 0.0, 4.0], [0.0, 6.0, 0.0]]
  let b_dense : Array[Array[Double]] = [[1.0, 0.0, 2.0], [0.0, 3.0, 1.0]]
  let a = @core.from_dense(a_dense, 0.0)
  let b = @core.from_dense(b_dense, 0.0)
  let divided = match @core.elementwise_div(a, b) {
    Ok(matrix) => matrix
    Err(_) => fail("elementwise_div rejected valid inputs")
  }
  assert_eq(divided.cols, 3)
  f2_assert_dense_close(
    @core.to_dense(divided, 0.0),
    f2_dense_elementwise_div(a_dense, b_dense),
    1.0e-12,
    "elementwise_div dense oracle",
  )
  assert_eq(@core.to_dense(divided, 0.0), [[2.0, 0.0, 2.0], [0.0, 2.0, 0.0]])

  let trailing_a = @core.from_dense(
    [[2.0, 0.0, 0.0, 0.0, 8.0], [0.0, 6.0, 0.0, 0.0, 0.0]],
    0.0,
  )
  let trailing_b = @core.from_dense(
    [[1.0, 0.0, 0.0, 0.0, 4.0], [0.0, 3.0, 0.0, 0.0, 0.0]],
    0.0,
  )
  let trailing_result = match @core.elementwise_div(trailing_a, trailing_b) {
    Ok(matrix) => matrix
    Err(_) => fail("elementwise_div rejected trailing columns")
  }
  assert_eq(trailing_result.cols, 5)
  assert_eq(@core.to_dense(trailing_result, 0.0), [
    [2.0, 0.0, 0.0, 0.0, 2.0],
    [0.0, 2.0, 0.0, 0.0, 0.0],
  ])

  let zero_denominator = f2_raw_double([0.0, 2.0], [0, 2], [0, 2, 2], 3)
  let filtered_zero = match @core.elementwise_div(a, zero_denominator) {
    Ok(matrix) => matrix
    Err(_) => fail("elementwise_div rejected explicit zero denominator")
  }
  assert_eq(filtered_zero.cols, 3)
  assert_eq(@core.to_dense(filtered_zero, 0.0), [
    [0.0, 0.0, 2.0],
    [0.0, 0.0, 0.0],
  ])

  let cancelling_denominator = f2_raw_double(
    [1.0, -1.0, 4.0],
    [0, 0, 1],
    [0, 3],
    2,
  )
  let cancelling = match
    @core.elementwise_div(
      @core.from_dense([[2.0, 6.0]], 0.0),
      cancelling_denominator,
    ) {
    Ok(matrix) => matrix
    Err(_) => fail("elementwise_div rejected cancelling denominator entries")
  }
  assert_eq(@core.to_dense(cancelling, 0.0), [[0.0, 1.5]])

  let duplicate_numerator = f2_raw_double([1.0, 1.0, 6.0], [0, 0, 1], [0, 3], 2)
  let merged = match
    @core.elementwise_div(
      duplicate_numerator,
      @core.from_dense([[2.0, 3.0]], 0.0),
    ) {
    Ok(matrix) => matrix
    Err(_) => fail("elementwise_div rejected duplicate numerator entries")
  }
  assert_eq(@core.to_dense(merged, 0.0), [[1.0, 2.0]])

  let empty = f2_raw_double([], [], [0], 0)
  let empty_result = match @core.elementwise_div(empty, empty) {
    Ok(matrix) => matrix
    Err(_) => fail("elementwise_div rejected 0x0 matrices")
  }
  assert_eq(empty_result.row_ptr, [0])
  assert_eq(empty_result.cols, 0)
  let zero_cols = f2_raw_double([], [], [0, 0, 0], 0)
  let zero_cols_result = match @core.elementwise_div(zero_cols, zero_cols) {
    Ok(matrix) => matrix
    Err(_) => fail("elementwise_div rejected 2x0 matrices")
  }
  assert_eq(zero_cols_result.row_ptr, [0, 0, 0])
  assert_eq(zero_cols_result.cols, 0)
  let rows0_cols3 = f2_raw_double([], [], [0], 3)
  let rows0_result = match @core.elementwise_div(rows0_cols3, rows0_cols3) {
    Ok(matrix) => matrix
    Err(_) => fail("elementwise_div rejected 0x3 matrices")
  }
  assert_eq(rows0_result.row_ptr, [0])
  assert_eq(rows0_result.cols, 3)

  f2_expect_dimension(
    @core.elementwise_div(a, @core.from_dense([[1.0, 2.0, 3.0]], 0.0)),
    "elementwise_div row mismatch",
  )
  f2_expect_dimension(
    @core.elementwise_div(
      a,
      @core.from_dense([[1.0, 2.0, 3.0, 4.0], [1.0, 2.0, 3.0, 4.0]], 0.0),
    ),
    "elementwise_div column mismatch",
  )
  let malformed = f2_raw_double([1.0], [0], [0], 1)
  f2_expect_dimension(
    @core.elementwise_div(malformed, b),
    "elementwise_div malformed left",
  )
  f2_expect_dimension(
    @core.elementwise_div(a, malformed),
    "elementwise_div malformed right",
  )
}

///|
test "f2-4 elementwise_div supports local field types" {
  let float_a : @core.SparseMatrix[Float] = @core.from_dense(
    [[4.0, 0.0], [0.0, 9.0]],
    0.0,
  )
  let float_b : @core.SparseMatrix[Float] = @core.from_dense(
    [[2.0, 0.0], [0.0, 3.0]],
    0.0,
  )
  let float_result = match @core.elementwise_div(float_a, float_b) {
    Ok(matrix) => matrix
    Err(_) => fail("Float elementwise_div rejected valid input")
  }
  assert_eq(float_result.cols, 2)
  assert_eq(float_result.values, [(2.0 : Float), (3.0 : Float)])
  assert_eq(float_result.col_indices, [0, 1])

  let complex_zero = @algebra.Complex::new(0.0, 0.0)
  let complex_a = @core.from_dense(
    [[@algebra.Complex::new(4.0, 2.0), complex_zero]],
    complex_zero,
  )
  let complex_b = @core.from_dense(
    [[@algebra.Complex::new(2.0, 1.0), complex_zero]],
    complex_zero,
  )
  let complex_result = match @core.elementwise_div(complex_a, complex_b) {
    Ok(matrix) => matrix
    Err(_) => fail("Complex elementwise_div rejected valid input")
  }
  assert_eq(complex_result.values.length(), 1)
  assert_true((complex_result.values[0].real - 2.0).abs() < 1.0e-12)
  assert_true(complex_result.values[0].imag.abs() < 1.0e-12)
}

///|
test "f2-5 triangular solve matches dense oracle and hand values" {
  let lower_dense : Array[Array[Double]] = [
    [2.0, 0.0, 0.0],
    [-1.0, 3.0, 0.0],
    [4.0, -2.0, 5.0],
  ]
  let lower = @core.from_dense(lower_dense, 0.0)
  let b : Array[Double] = [4.0, 7.0, 9.0]
  let lower_x = match @solvers.sparse_lower_triangular_solve(lower, b) {
    Ok(value) => value
    Err(_) => fail("lower triangular solve rejected a valid system")
  }
  f2_assert_vec_close(
    lower_x,
    f2_dense_forward_solve(lower_dense, b),
    1.0e-12,
    "lower dense oracle",
  )
  f2_assert_vec_close(lower_x, [2.0, 3.0, 1.4], 1.0e-12, "lower hand")
  f2_assert_vec_close(
    @core.spmv(lower, lower_x).unwrap(),
    b,
    1.0e-10,
    "lower residual",
  )

  let upper_dense : Array[Array[Double]] = [
    [2.0, -1.0, 4.0],
    [0.0, 3.0, -2.0],
    [0.0, 0.0, 5.0],
  ]
  let upper = @core.from_dense(upper_dense, 0.0)
  let upper_x = match @solvers.sparse_upper_triangular_solve(upper, b) {
    Ok(value) => value
    Err(_) => fail("upper triangular solve rejected a valid system")
  }
  f2_assert_vec_close(
    upper_x,
    f2_dense_backward_solve(upper_dense, b),
    1.0e-12,
    "upper dense oracle",
  )
  f2_assert_vec_close(
    upper_x,
    [1.0 / 6.0, 53.0 / 15.0, 9.0 / 5.0],
    1.0e-12,
    "upper hand",
  )
  f2_assert_vec_close(
    @core.spmv(upper, upper_x).unwrap(),
    b,
    1.0e-10,
    "upper residual",
  )

  let negative_pivot_dense : Array[Array[Double]] = [[-2.0, 0.0], [1.0, 4.0]]
  let negative_pivot = @core.from_dense(negative_pivot_dense, 0.0)
  let negative_x = match
    @solvers.sparse_lower_triangular_solve(negative_pivot, [4.0, 10.0]) {
    Ok(value) => value
    Err(_) => fail("lower solve rejected a negative nonzero pivot")
  }
  f2_assert_vec_close(negative_x, [-2.0, 3.0], 1.0e-12, "negative pivot")

  let duplicate_lower = f2_raw_double(
    [2.0, 1.0, 1.0, 1.0],
    [0, 0, 0, 1],
    [0, 1, 4],
    2,
  )
  let duplicate_x = match
    @solvers.sparse_lower_triangular_solve(duplicate_lower, [2.0, 5.0]) {
    Ok(value) => value
    Err(_) => fail("lower solve rejected duplicate coordinates")
  }
  f2_assert_vec_close(duplicate_x, [1.0, 3.0], 1.0e-12, "duplicate lower")

  let explicit_zero_upper = f2_raw_double(
    [2.0, 0.0, 1.0, 1.0],
    [0, 1, 0, 1],
    [0, 2, 4],
    2,
  )
  let explicit_zero_x = match
    @solvers.sparse_lower_triangular_solve(explicit_zero_upper, [2.0, 5.0]) {
    Ok(value) => value
    Err(_) => fail("lower solve rejected explicit zero above diagonal")
  }
  f2_assert_vec_close(explicit_zero_x, [1.0, 4.0], 1.0e-12, "explicit zero")

  let empty = f2_raw_double([], [], [0], 0)
  let empty_rhs : Array[Double] = []
  let empty_lower = match
    @solvers.sparse_lower_triangular_solve(empty, empty_rhs) {
    Ok(value) => value
    Err(_) => fail("lower solve rejected 0x0 system")
  }
  assert_eq(empty_lower.length(), 0)
  let empty_upper = match
    @solvers.sparse_upper_triangular_solve(empty, empty_rhs) {
    Ok(value) => value
    Err(_) => fail("upper solve rejected 0x0 system")
  }
  assert_eq(empty_upper.length(), 0)
}

///|
test "f2-5 triangular solve validates structure, pivots, and shapes" {
  let lower = @core.from_dense([[2.0, 0.0], [1.0, 3.0]], 0.0)
  let upper = @core.from_dense([[2.0, 1.0], [0.0, 3.0]], 0.0)
  f2_expect_dimension(
    @solvers.sparse_lower_triangular_solve(lower, [1.0]),
    "lower rhs length mismatch",
  )
  f2_expect_dimension(
    @solvers.sparse_upper_triangular_solve(upper, [1.0, 2.0, 3.0]),
    "upper rhs length mismatch",
  )
  f2_expect_dimension(
    @solvers.sparse_lower_triangular_solve(upper, [1.0, 2.0]),
    "upper entry in lower solve",
  )
  f2_expect_dimension(
    @solvers.sparse_upper_triangular_solve(lower, [1.0, 2.0]),
    "lower entry in upper solve",
  )
  let non_square = @core.from_dense([[1.0, 2.0, 3.0], [0.0, 1.0, 0.0]], 0.0)
  f2_expect_dimension(
    @solvers.sparse_lower_triangular_solve(non_square, [1.0, 2.0]),
    "non-square lower system",
  )
  f2_expect_dimension(
    @solvers.sparse_upper_triangular_solve(non_square, [1.0, 2.0]),
    "non-square upper system",
  )
  let explicit_cols_mismatch = f2_raw_double([1.0, 1.0], [0, 1], [0, 1, 2], 3)
  f2_expect_dimension(
    @solvers.sparse_lower_triangular_solve(explicit_cols_mismatch, [1.0, 2.0]),
    "explicit cols mismatch",
  )
  let zero_cols = f2_raw_double([], [], [0, 0, 0], 0)
  f2_expect_dimension(
    @solvers.sparse_lower_triangular_solve(zero_cols, []),
    "two rows zero cols",
  )

  let missing_pivot = @core.from_dense([[1.0, 0.0], [2.0, 0.0]], 0.0)
  f2_expect_numerical(
    @solvers.sparse_lower_triangular_solve(missing_pivot, [1.0, 2.0]),
    "missing lower pivot",
  )
  let missing_upper_pivot = @core.from_dense([[1.0, 2.0], [0.0, 0.0]], 0.0)
  f2_expect_numerical(
    @solvers.sparse_upper_triangular_solve(missing_upper_pivot, [1.0, 2.0]),
    "missing upper pivot",
  )
  let cancelling_pivot = f2_raw_double([2.0, -2.0], [0, 0], [0, 2], 1)
  f2_expect_numerical(
    @solvers.sparse_lower_triangular_solve(cancelling_pivot, [1.0]),
    "cancelling duplicate pivot",
  )
  let nan_rhs = @core.from_dense([[1.0, 0.0], [0.0, 1.0]], 0.0)
  f2_expect_numerical(
    @solvers.sparse_lower_triangular_solve(nan_rhs, [1.0, 0.0 / 0.0]),
    "non-finite rhs",
  )
  let nan_matrix = f2_raw_double([0.0 / 0.0], [0], [0, 1], 1)
  f2_expect_numerical(
    @solvers.sparse_lower_triangular_solve(nan_matrix, [1.0]),
    "non-finite matrix value",
  )
  let overflow_matrix = @core.from_dense([[1.0e-308]], 0.0)
  f2_expect_numerical(
    @solvers.sparse_lower_triangular_solve(overflow_matrix, [1.0e308]),
    "non-finite solve result",
  )
  let malformed = f2_raw_double([1.0], [0], [0], 1)
  f2_expect_dimension(
    @solvers.sparse_lower_triangular_solve(malformed, [1.0]),
    "triangular malformed CSR",
  )
} ///|

///|
test "f2-6 range slicing preserves explicit cols and maps" {
  let source_dense : Array[Array[Double]] = [
    [1.0, 2.0, 0.0, 4.0],
    [0.0, 5.0, 6.0, 0.0],
    [7.0, 0.0, 8.0, 9.0],
  ]
  let source = @core.from_dense(source_dense, 0.0)
  let sliced = match @core.slice_matrix(source, 1, 3, 1, 4) {
    Ok(matrix) => matrix
    Err(_) => fail("slice_matrix rejected a valid range")
  }
  assert_eq(sliced.cols, 3)
  assert_eq(sliced.row_ptr, [0, 2, 4])
  assert_eq(sliced.col_indices, [0, 1, 1, 2])
  assert_eq(sliced.values, [5.0, 6.0, 8.0, 9.0])
  assert_eq(@core.to_dense(sliced, 0.0), [[5.0, 6.0, 0.0], [0.0, 8.0, 9.0]])

  let mapped = match @core.slice_matrix_with_map(source, 1, 3, 1, 4) {
    Ok(value) => value
    Err(_) => fail("slice_matrix_with_map rejected a valid range")
  }
  assert_eq(mapped.matrix.cols, 3)
  assert_eq(mapped.row_indices, [1, 2])
  assert_eq(mapped.col_indices, [1, 2, 3])
  assert_eq(@core.to_dense(mapped.matrix, 0.0), [
    [5.0, 6.0, 0.0],
    [0.0, 8.0, 9.0],
  ])

  let empty_rows = match @core.slice_matrix(source, 2, 2, 0, 4) {
    Ok(matrix) => matrix
    Err(_) => fail("slice_matrix rejected an empty row range")
  }
  assert_eq(empty_rows.cols, 4)
  assert_eq(empty_rows.row_ptr, [0])
  let empty_rows_map = match @core.slice_matrix_with_map(source, 2, 2, 0, 4) {
    Ok(value) => value
    Err(_) => fail("slice_matrix_with_map rejected an empty row range")
  }
  assert_eq(empty_rows_map.row_indices, [])
  assert_eq(empty_rows_map.col_indices, [0, 1, 2, 3])

  let empty_cols = match @core.slice_matrix(source, 1, 2, 2, 2) {
    Ok(matrix) => matrix
    Err(_) => fail("slice_matrix rejected an empty column range")
  }
  assert_eq(empty_cols.cols, 0)
  assert_eq(empty_cols.row_ptr, [0, 0])

  let source5 = f2_raw_double([7.0], [1], [0, 1], 5)
  let trailing = match @core.slice_matrix(source5, 0, 1, 3, 5) {
    Ok(matrix) => matrix
    Err(_) => fail("slice_matrix rejected explicit trailing columns")
  }
  assert_eq(trailing.cols, 2)
  assert_eq(trailing.row_ptr, [0, 0])
  assert_eq(trailing.values, [])
  let full_width = match @core.slice_matrix(source5, 0, 1, 0, 5) {
    Ok(matrix) => matrix
    Err(_) => fail("slice_matrix rejected full explicit columns")
  }
  assert_eq(full_width.cols, 5)
  assert_eq(full_width.values, [7.0])
  assert_eq(full_width.col_indices, [1])

  f2_expect_dimension(
    @core.slice_matrix(source, -1, 2, 0, 4),
    "slice negative row start",
  )
  f2_expect_dimension(
    @core.slice_matrix(source, 0, 4, 0, 4),
    "slice row end past rows",
  )
  f2_expect_dimension(
    @core.slice_matrix(source, 2, 1, 0, 4),
    "slice reversed row range",
  )
  f2_expect_dimension(
    @core.slice_matrix(source, 0, 3, -1, 4),
    "slice negative col start",
  )
  f2_expect_dimension(
    @core.slice_matrix(source, 0, 3, 0, 5),
    "slice col end past explicit cols",
  )
  f2_expect_dimension(
    @core.slice_matrix(source, 0, 3, 3, 2),
    "slice reversed col range",
  )
  let malformed = f2_raw_double([1.0], [0], [0], 1)
  f2_expect_dimension(
    @core.slice_matrix(malformed, 0, 0, 0, 0),
    "slice malformed CSR",
  )
  f2_expect_dimension(
    @core.slice_matrix_with_map(source, 0, 4, 0, 4),
    "slice_with_map invalid range",
  )
}

///|
test "f2-6 index slicing handles order, duplicates, zeros, and errors" {
  let source_dense : Array[Array[Double]] = [
    [1.0, 2.0, 0.0, 4.0],
    [0.0, 5.0, 6.0, 0.0],
    [7.0, 0.0, 8.0, 9.0],
  ]
  let source = @core.from_dense(source_dense, 0.0)
  let indexed = match @core.submatrix_by_indices(source, [2, 0], [3, 1]) {
    Ok(matrix) => matrix
    Err(_) => fail("submatrix_by_indices rejected valid indices")
  }
  assert_eq(indexed.cols, 2)
  assert_eq(indexed.row_ptr, [0, 1, 3])
  assert_eq(indexed.col_indices, [0, 0, 1])
  assert_eq(indexed.values, [9.0, 4.0, 2.0])
  assert_eq(@core.to_dense(indexed, 0.0), [[9.0, 0.0], [4.0, 2.0]])

  let indexed_map = match
    @core.submatrix_by_indices_with_map(source, [2, 0], [3, 1]) {
    Ok(value) => value
    Err(_) => fail("submatrix_by_indices_with_map rejected valid indices")
  }
  assert_eq(indexed_map.matrix.cols, 2)
  assert_eq(indexed_map.row_indices, [2, 0])
  assert_eq(indexed_map.col_indices, [3, 1])
  assert_eq(@core.to_dense(indexed_map.matrix, 0.0), [[9.0, 0.0], [4.0, 2.0]])

  let duplicate_indices = match
    @core.submatrix_by_indices(source, [0, 0], [1, 1]) {
    Ok(matrix) => matrix
    Err(_) => fail("submatrix_by_indices rejected repeated indices")
  }
  assert_eq(duplicate_indices.cols, 2)
  assert_eq(@core.to_dense(duplicate_indices, 0.0), [[2.0, 2.0], [2.0, 2.0]])
  let duplicate_map = match
    @core.submatrix_by_indices_with_map(source, [0, 0], [1, 1]) {
    Ok(value) => value
    Err(_) => fail("submatrix_by_indices_with_map rejected repeated indices")
  }
  assert_eq(duplicate_map.row_indices, [0, 0])
  assert_eq(duplicate_map.col_indices, [1, 1])

  let raw_source = f2_raw_double([1.0, 2.0, 0.0, 4.0], [1, 1, 2, 0], [0, 4], 3)
  let raw_sliced = match @core.submatrix_by_indices(raw_source, [0], [1, 2]) {
    Ok(matrix) => matrix
    Err(_) => fail("submatrix_by_indices rejected raw duplicate/zero input")
  }
  assert_eq(raw_sliced.cols, 2)
  assert_eq(raw_sliced.cols, 2)
  assert_eq(raw_sliced.row_ptr, [0, 3])
  assert_eq(raw_sliced.col_indices, [0, 0, 1])
  assert_eq(raw_sliced.values, [1.0, 2.0, 0.0])

  let source5 = f2_raw_double([7.0], [1], [0, 1], 5)
  let trailing_selected = match @core.submatrix_by_indices(source5, [0], [4]) {
    Ok(matrix) => matrix
    Err(_) => fail("submatrix_by_indices rejected valid explicit column")
  }
  assert_eq(trailing_selected.cols, 1)
  assert_eq(trailing_selected.row_ptr, [0, 0])
  f2_expect_dimension(
    @core.submatrix_by_indices(source5, [0], [5]),
    "submatrix col index equals explicit cols",
  )

  let empty = f2_raw_double([], [], [0], 0)
  let empty_result = match @core.submatrix_by_indices(empty, [], []) {
    Ok(matrix) => matrix
    Err(_) => fail("submatrix_by_indices rejected 0x0 empty selection")
  }
  assert_eq(empty_result.row_ptr, [0])
  assert_eq(empty_result.cols, 0)
  let zero_rows = f2_raw_double([], [], [0], 3)
  let zero_rows_result = match
    @core.submatrix_by_indices(zero_rows, [], [0, 2]) {
    Ok(matrix) => matrix
    Err(_) => fail("submatrix_by_indices rejected 0x3 empty row selection")
  }
  assert_eq(zero_rows_result.row_ptr, [0])
  assert_eq(zero_rows_result.cols, 2)
  let zero_cols = f2_raw_double([], [], [0, 0, 0], 0)
  let zero_cols_result = match
    @core.submatrix_by_indices(zero_cols, [0, 1], []) {
    Ok(matrix) => matrix
    Err(_) => fail("submatrix_by_indices rejected 2x0 selection")
  }
  assert_eq(zero_cols_result.row_ptr, [0, 0, 0])
  assert_eq(zero_cols_result.cols, 0)

  f2_expect_dimension(
    @core.submatrix_by_indices(source, [-1], [0]),
    "submatrix negative row index",
  )
  f2_expect_dimension(
    @core.submatrix_by_indices(source, [3], [0]),
    "submatrix row index out of range",
  )
  f2_expect_dimension(
    @core.submatrix_by_indices(source, [0], [-1]),
    "submatrix negative col index",
  )
  f2_expect_dimension(
    @core.submatrix_by_indices(source, [0], [4]),
    "submatrix col index out of range",
  )
  let malformed = f2_raw_double([1.0], [0], [0], 1)
  f2_expect_dimension(
    @core.submatrix_by_indices(malformed, [], []),
    "submatrix malformed CSR",
  )
  f2_expect_dimension(
    @core.submatrix_by_indices_with_map(source, [0], [5]),
    "submatrix_with_map invalid index",
  )
}

///|
test "f2 root facade reexports sparse operators" {
  let a : @root.SparseMatrix[Double] = @root.from_dense(
    [[1.0, 2.0, 0.0], [0.0, 3.0, 4.0]],
    0.0,
  )
  let tx = @root.transpose_mul(a, [2.0, -1.0]).unwrap()
  assert_eq(tx, [2.0, 1.0, -4.0])
  let ata = @root.transpose_ata_mul(a, [1.0, -1.0, 2.0]).unwrap()
  assert_eq(ata, [-1.0, 13.0, 20.0])

  let kron = @root.kronecker_product(
    @root.from_dense([[1.0, 0.0], [0.0, 2.0]], 0.0),
    @root.from_dense([[3.0, 4.0], [5.0, 0.0]], 0.0),
  ).unwrap()
  assert_eq(@root.to_dense(kron, 0.0), [
    [3.0, 4.0, 0.0, 0.0],
    [5.0, 0.0, 0.0, 0.0],
    [0.0, 0.0, 6.0, 8.0],
    [0.0, 0.0, 10.0, 0.0],
  ])

  let blocks : Array[@root.SparseMatrix[Double]] = [
    @root.from_dense([[1.0, 2.0]], 0.0),
    @root.from_dense([[3.0], [4.0]], 0.0),
  ]
  let block_result = @root.block_diagonal(blocks).unwrap()
  let entries : Array[@root.BlockDiagonalEntry] = block_result.1
  assert_eq(entries.length(), 2)
  assert_eq(entries[1].row_offset, 1)
  assert_eq(entries[1].col_offset, 2)
  assert_eq(@root.to_dense(block_result.0, 0.0), [
    [1.0, 2.0, 0.0],
    [0.0, 0.0, 3.0],
    [0.0, 0.0, 4.0],
  ])

  let divided = @root.elementwise_div(
    @root.from_dense([[2.0, 0.0, 4.0]], 0.0),
    @root.from_dense([[1.0, 0.0, 2.0]], 0.0),
  ).unwrap()
  assert_eq(@root.to_dense(divided, 0.0), [[2.0, 0.0, 2.0]])

  let lower_x = @root.sparse_lower_triangular_solve(
    @root.from_dense([[2.0, 0.0], [-1.0, 3.0]], 0.0),
    [4.0, 7.0],
  ).unwrap()
  assert_eq(lower_x, [2.0, 3.0])
  let upper_x = @root.sparse_upper_triangular_solve(
    @root.from_dense([[2.0, -1.0], [0.0, 3.0]], 0.0),
    [4.0, 7.0],
  ).unwrap()
  f2_assert_vec_close(
    upper_x,
    [19.0 / 6.0, 7.0 / 3.0],
    1.0e-12,
    "root upper triangular solve",
  )

  let source = @root.from_dense(
    [[1.0, 2.0, 0.0, 4.0], [0.0, 5.0, 6.0, 0.0], [7.0, 0.0, 8.0, 9.0]],
    0.0,
  )
  let sliced = @root.slice_matrix(source, 1, 3, 1, 4).unwrap()
  assert_eq(@root.to_dense(sliced, 0.0), [[5.0, 6.0, 0.0], [0.0, 8.0, 9.0]])
  let mapped : @root.SparseSubmatrix[Double] = @root.slice_matrix_with_map(
    source, 1, 3, 1, 4,
  ).unwrap()
  assert_eq(mapped.row_indices, [1, 2])
  assert_eq(mapped.col_indices, [1, 2, 3])
  assert_eq(mapped.matrix.cols, 3)
  let indexed = @root.submatrix_by_indices(source, [2, 0], [3, 1]).unwrap()
  assert_eq(@root.to_dense(indexed, 0.0), [[9.0, 0.0], [4.0, 2.0]])
  let indexed_map : @root.SparseSubmatrix[Double] = @root.submatrix_by_indices_with_map(
    source,
    [2, 0],
    [3, 1],
  ).unwrap()
  assert_eq(indexed_map.row_indices, [2, 0])
  assert_eq(indexed_map.col_indices, [3, 1])
  assert_eq(indexed_map.matrix.cols, 2)
}
