///|
fn f1_close(actual : Double, expected : Double, tolerance : Double) -> Bool {
  (actual - expected).abs() <= tolerance
}

///|
fn f1_assert_close(
  actual : Double,
  expected : Double,
  tolerance : Double,
  label : String,
) -> Unit raise {
  if !f1_close(actual, expected, tolerance) {
    fail("\{label}: expected \{expected}, got \{actual}")
  }
}

///|
fn[T] f1_expect_dimension(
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
fn[T] f1_expect_numerical(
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
fn f1_raw_double(
  values : Array[Double],
  col_indices : Array[Int32],
  row_ptr : Array[Int32],
  cols : Int32,
) -> @core.SparseMatrix[Double] {
  @core.SparseMatrix::{ values, col_indices, row_ptr, cols, }
}

///|
fn f1_assert_same_double_csr(
  actual : @core.SparseMatrix[Double],
  expected : @core.SparseMatrix[Double],
  label : String,
) -> Unit raise {
  assert_eq(actual.row_ptr, expected.row_ptr)
  assert_eq(actual.col_indices, expected.col_indices)
  assert_eq(actual.values, expected.values)
  assert_eq(actual.cols, expected.cols)
  assert_eq(@core.cols(actual), @core.cols(expected))
  let rows_a = actual.row_ptr.length() - 1
  assert_eq(rows_a, expected.row_ptr.length() - 1)
  assert_eq(@core.to_dense(actual, 0.0), @core.to_dense(expected, 0.0))
  let _ = label
}

///|
fn f1_dense_frobenius(dense : Array[Array[Double]]) -> Double {
  let mut sum = 0.0
  for row in dense {
    for value in row {
      sum = sum + value * value
    }
  }
  sum.sqrt()
}

///|
fn f1_dense_infinity_norm(dense : Array[Array[Double]]) -> Double {
  let mut maximum = 0.0
  for row in dense {
    let mut row_sum = 0.0
    for value in row {
      row_sum = row_sum + value.abs()
    }
    if row_sum > maximum {
      maximum = row_sum
    }
  }
  maximum
}

///|
fn f1_dense_max_abs(dense : Array[Array[Double]]) -> Double {
  let mut maximum = 0.0
  for row in dense {
    for value in row {
      if value.abs() > maximum {
        maximum = value.abs()
      }
    }
  }
  maximum
}

///|
fn f1_dense_l1(vector : Array[Double]) -> Double {
  let mut sum = 0.0
  for value in vector {
    sum = sum + value.abs()
  }
  sum
}

///|
fn f1_dense_l2(vector : Array[Double]) -> Double {
  let mut sum = 0.0
  for value in vector {
    sum = sum + value * value
  }
  sum.sqrt()
}

///|
fn f1_dense_linf(vector : Array[Double]) -> Double {
  let mut maximum = 0.0
  for value in vector {
    if value.abs() > maximum {
      maximum = value.abs()
    }
  }
  maximum
}

///|
fn f1_pattern_dense_oracle(
  a : Array[Array[Double]],
  b : Array[Array[Double]],
  operation : Int32,
  keep_values : Bool,
) -> Array[Array[Double]] {
  let rows = a.length()
  let cols = if rows > 0 { a[0].length() } else { 0 }
  let result : Array[Array[Double]] = []
  for row = 0; row < rows; row = row + 1 {
    let output_row = Array::make(cols, 0.0)
    for col = 0; col < cols; col = col + 1 {
      let left = a[row][col]
      let right = b[row][col]
      let in_left = left != 0.0
      let in_right = right != 0.0
      let selected = if operation == 0 {
        in_left || in_right
      } else if operation == 1 {
        in_left && in_right
      } else {
        in_left && !in_right
      }
      if selected {
        if keep_values {
          if operation == 0 {
            output_row[col] = if in_left { left } else { right }
          } else {
            output_row[col] = left
          }
        } else {
          output_row[col] = 1.0
        }
      }
    }
    result.push(output_row)
  }
  result
}

///|
test "f1-1 identity and diagonal constructors preserve explicit cols" {
  let identity : @core.SparseMatrix[Double] = @core.identity_matrix(2, 4)
  assert_eq(identity.cols, 4)
  assert_eq(identity.row_ptr, [0, 1, 2])
  assert_eq(identity.col_indices, [0, 1])
  assert_eq(identity.values, [1.0, 1.0])
  assert_eq(@core.to_dense(identity, 0.0), [
    [1.0, 0.0, 0.0, 0.0],
    [0.0, 1.0, 0.0, 0.0],
  ])

  let tall : @core.SparseMatrix[Int32] = @core.identity_matrix(4, 2)
  assert_eq(tall.cols, 2)
  assert_eq(@core.to_dense(tall, 0), [[1, 0], [0, 1], [0, 0], [0, 0]])

  let zero_columns : @core.SparseMatrix[Double] = @core.identity_matrix(3, 0)
  assert_eq(zero_columns.cols, 0)
  assert_eq(zero_columns.row_ptr, [0, 0, 0, 0])
  assert_eq(@core.to_dense(zero_columns, 0.0), [[], [], []])

  let zero_rows : @core.SparseMatrix[Double] = @core.identity_matrix(0, 3)
  assert_eq(zero_rows.cols, 3)
  assert_eq(zero_rows.row_ptr, [0])
  assert_eq(@core.to_dense(zero_rows, 0.0), [])

  let negative_rows_result : Result[
    @core.SparseMatrix[Double],
    @core.SparseError,
  ] = @core.identity_matrix_checked(-1, 2)
  f1_expect_dimension(negative_rows_result, "identity negative rows")
  let negative_cols_result : Result[
    @core.SparseMatrix[Double],
    @core.SparseError,
  ] = @core.identity_matrix_checked(2, -1)
  f1_expect_dimension(negative_cols_result, "identity negative cols")
  let invalid_identity : @core.SparseMatrix[Double] = @core.identity_matrix(
    -1, 2,
  )
  assert_eq(invalid_identity.row_ptr, [0])
  assert_eq(invalid_identity.cols, 0)

  let diagonal : @core.SparseMatrix[Double] = @core.diagonal_matrix(3, 4, [
    2.0, 0.0, -5.0,
  ])
  assert_eq(diagonal.cols, 4)
  assert_eq(diagonal.row_ptr, [0, 1, 1, 2])
  assert_eq(diagonal.col_indices, [0, 2])
  assert_eq(diagonal.values, [2.0, -5.0])
  assert_eq(@core.to_dense(diagonal, 0.0), [
    [2.0, 0.0, 0.0, 0.0],
    [0.0, 0.0, 0.0, 0.0],
    [0.0, 0.0, -5.0, 0.0],
  ])

  let short_diagonal : @core.SparseMatrix[Double] = @core.diagonal_matrix(
    2,
    5,
    [7.0],
  )
  assert_eq(short_diagonal.cols, 5)
  assert_eq(@core.to_dense(short_diagonal, 0.0), [
    [7.0, 0.0, 0.0, 0.0, 0.0],
    [0.0, 0.0, 0.0, 0.0, 0.0],
  ])

  let empty_diagonal : @core.SparseMatrix[Int32] = @core.diagonal_matrix(2, 0, [])
  assert_eq(empty_diagonal.cols, 0)
  assert_eq(empty_diagonal.row_ptr, [0, 0, 0])

  let int_diagonal : @core.SparseMatrix[Int32] = @core.diagonal_matrix(2, 2, [
    0, 9,
  ])
  assert_eq(int_diagonal.values, [9])
  assert_eq(int_diagonal.col_indices, [1])
  assert_eq(int_diagonal.row_ptr, [0, 0, 1])

  let overlong_result : Result[@core.SparseMatrix[Double], @core.SparseError] = @core.diagonal_matrix_checked(
    2,
    3,
    [1.0, 2.0, 3.0],
  )
  f1_expect_dimension(overlong_result, "diagonal overlong")
  let negative_result : Result[@core.SparseMatrix[Double], @core.SparseError] = @core.diagonal_matrix_checked(
    -1,
    3,
    [],
  )
  f1_expect_dimension(negative_result, "diagonal negative rows")
  let invalid_diagonal : @core.SparseMatrix[Double] = @core.diagonal_matrix(
    2,
    3,
    [1.0, 2.0, 3.0],
  )
  assert_eq(invalid_diagonal.row_ptr, [0])
  assert_eq(invalid_diagonal.cols, 0)
}

///|
test "f1-1 banded constructor matches dense oracle and validates bounds" {
  let bands : Array[Array[Double]] = [
    [2.0, 3.0],
    [1.0, 4.0, 5.0],
    [6.0, 7.0, 8.0],
    [9.0],
  ]
  let banded : @core.SparseMatrix[Double] = @core.banded_matrix(
    3, 4, 1, 2, bands,
  )
  let expected : Array[Array[Double]] = [
    [1.0, 6.0, 9.0, 0.0],
    [2.0, 4.0, 7.0, 0.0],
    [0.0, 3.0, 5.0, 8.0],
  ]
  assert_eq(banded.cols, 4)
  assert_eq(banded.row_ptr, [0, 3, 6, 9])
  assert_eq(banded.col_indices, [0, 1, 2, 0, 1, 2, 1, 2, 3])
  assert_eq(banded.values, [1.0, 6.0, 9.0, 2.0, 4.0, 7.0, 3.0, 5.0, 8.0])
  assert_eq(@core.to_dense(banded, 0.0), expected)

  let trailing : @core.SparseMatrix[Double] = @core.banded_matrix(2, 5, 0, 0, [
    [1.0, 2.0],
  ])
  assert_eq(trailing.cols, 5)
  assert_eq(@core.to_dense(trailing, 0.0), [
    [1.0, 0.0, 0.0, 0.0, 0.0],
    [0.0, 2.0, 0.0, 0.0, 0.0],
  ])

  let zero_columns : @core.SparseMatrix[Double] = @core.banded_matrix(
    2,
    0,
    0,
    0,
    [[]],
  )
  assert_eq(zero_columns.cols, 0)
  assert_eq(zero_columns.row_ptr, [0, 0, 0])

  let zero_rows : @core.SparseMatrix[Double] = @core.banded_matrix(0, 3, 1, 1, [
    [],
    [],
    [],
  ])
  assert_eq(zero_rows.cols, 3)
  assert_eq(zero_rows.row_ptr, [0])

  let int_banded : @core.SparseMatrix[Int32] = @core.banded_matrix(2, 2, 0, 1, [
    [0, 2],
    [3],
  ])
  assert_eq(@core.to_dense(int_banded, 0), [[0, 3], [0, 2]])

  let negative_lower_bands : Array[Array[Double]] = [[], [], []]
  let negative_lower_result : Result[
    @core.SparseMatrix[Double],
    @core.SparseError,
  ] = @core.banded_matrix_checked(2, 2, -1, 1, negative_lower_bands)
  f1_expect_dimension(negative_lower_result, "banded negative lower")
  let wrong_count_result : Result[@core.SparseMatrix[Double], @core.SparseError] = @core.banded_matrix_checked(
    2,
    2,
    0,
    1,
    [[1.0]],
  )
  f1_expect_dimension(wrong_count_result, "banded wrong diagonal count")
  let overlong_result : Result[@core.SparseMatrix[Double], @core.SparseError] = @core.banded_matrix_checked(
    2,
    2,
    0,
    0,
    [[1.0, 2.0, 3.0]],
  )
  f1_expect_dimension(overlong_result, "banded overlong diagonal")
  let negative_rows_bands : Array[Array[Double]] = [[]]
  let negative_rows_result : Result[
    @core.SparseMatrix[Double],
    @core.SparseError,
  ] = @core.banded_matrix_checked(-1, 2, 0, 0, negative_rows_bands)
  f1_expect_dimension(negative_rows_result, "banded negative rows")
  let invalid : @core.SparseMatrix[Double] = @core.banded_matrix(2, 2, 0, 1, [
    [1.0],
  ])
  assert_eq(invalid.row_ptr, [0])
  assert_eq(invalid.cols, 0)
}

///|
test "f1-1 from_index_fn supports thresholds and nonfinite validation" {
  let generated : @core.SparseMatrix[Double] = @core.from_index_fn(3, 4, 1.0, (
    row,
    col,
  ) => {
    if row == col {
      2.5
    } else if row + 1 == col {
      -1.5
    } else if row == col + 1 {
      0.75
    } else {
      0.0
    }
  })
  assert_eq(generated.cols, 4)
  assert_eq(generated.row_ptr, [0, 2, 4, 6])
  assert_eq(generated.col_indices, [0, 1, 1, 2, 2, 3])
  assert_eq(generated.values, [2.5, -1.5, 2.5, -1.5, 2.5, -1.5])
  assert_eq(@core.to_dense(generated, 0.0), [
    [2.5, -1.5, 0.0, 0.0],
    [0.0, 2.5, -1.5, 0.0],
    [0.0, 0.0, 2.5, -1.5],
  ])

  let boundary : @core.SparseMatrix[Double] = @core.from_index_fn(1, 3, 1.0, (
    _row,
    col,
  ) => if col == 0 { 1.0 } else if col == 1 { -1.0 } else { 0.5 })
  assert_eq(boundary.values, [1.0, -1.0])
  assert_eq(boundary.col_indices, [0, 1])

  let zero_columns : @core.SparseMatrix[Double] = @core.from_index_fn(
    2,
    0,
    0.0,
    (_row, _col) => 1.0,
  )
  assert_eq(zero_columns.cols, 0)
  assert_eq(zero_columns.row_ptr, [0, 0, 0])

  let zero_rows : @core.SparseMatrix[Double] = @core.from_index_fn(0, 3, 0.0, (
    _row,
    _col,
  ) => 1.0)
  assert_eq(zero_rows.cols, 3)
  assert_eq(zero_rows.row_ptr, [0])

  let int_generated : @core.SparseMatrix[Int32] = @core.from_index_fn(
    2,
    2,
    2.0,
    (row, col) => {
      if row == col {
        3
      } else if row == 0 && col == 1 {
        1
      } else {
        0
      }
    },
  )
  assert_eq(int_generated.cols, 2)
  assert_eq(int_generated.values, [3, 3])
  assert_eq(int_generated.col_indices, [0, 1])
  assert_eq(int_generated.row_ptr, [0, 1, 2])

  let negative_rows_result : Result[
    @core.SparseMatrix[Double],
    @core.SparseError,
  ] = @core.from_index_fn_checked(-1, 2, 0.0, (_r, _c) => 1.0)
  f1_expect_dimension(negative_rows_result, "from_index_fn negative rows")
  let negative_threshold_result : Result[
    @core.SparseMatrix[Double],
    @core.SparseError,
  ] = @core.from_index_fn_checked(2, 2, -0.5, (_r, _c) => 1.0)
  f1_expect_numerical(negative_threshold_result, "negative threshold")
  let nan_threshold_result : Result[
    @core.SparseMatrix[Double],
    @core.SparseError,
  ] = @core.from_index_fn_checked(2, 2, 0.0 / 0.0, (_r, _c) => 1.0)
  f1_expect_numerical(nan_threshold_result, "NaN threshold")
  let inf_threshold_result : Result[
    @core.SparseMatrix[Double],
    @core.SparseError,
  ] = @core.from_index_fn_checked(2, 2, 1.0 / 0.0, (_r, _c) => 1.0)
  f1_expect_numerical(inf_threshold_result, "infinite threshold")
  let nan_value_result : Result[@core.SparseMatrix[Double], @core.SparseError] = @core.from_index_fn_checked(
    2,
    2,
    0.0,
    (row, col) => if row == 0 && col == 0 { 0.0 / 0.0 } else { 1.0 },
  )
  f1_expect_numerical(nan_value_result, "non-finite generated value")
  let invalid : @core.SparseMatrix[Double] = @core.from_index_fn(2, 2, 0.0, (
    row,
    col,
  ) => if row == 0 && col == 0 { 1.0 / 0.0 } else { 1.0 })
  assert_eq(invalid.row_ptr, [0])
  assert_eq(invalid.cols, 0)
}

///|
test "f1-2 random sparse matrix is deterministic and validates parameters" {
  let first = match @core.random_sparse_matrix(3, 4, 5, 42L) {
    Ok(matrix) => matrix
    Err(_) => fail("random_sparse_matrix rejected valid parameters")
  }
  assert_eq(first.cols, 4)
  assert_eq(first.values.length(), 5)
  assert_eq(first.col_indices.length(), 5)
  assert_eq(first.row_ptr.length(), 4)
  assert_eq(@core.matrix_nnz(first).unwrap(), 5)
  assert_eq(@core.is_columns_sorted(first).unwrap(), true)

  let dense = @core.to_dense(first, 0.0)
  assert_eq(dense.length(), 3)
  let mut distinct = 0
  for row = 0; row < 3; row = row + 1 {
    assert_eq(dense[row].length(), 4)
    for col = 0; col < 4; col = col + 1 {
      let value = dense[row][col]
      if value != 0.0 {
        distinct = distinct + 1
        assert_true(value.abs() >= 1.0)
        assert_true(value.abs() <= 9.0)
        assert_eq(value.to_int64().to_double(), value)
      }
    }
  }
  assert_eq(distinct, 5)

  let repeated = match @core.random_sparse_matrix(3, 4, 5, 42L) {
    Ok(matrix) => matrix
    Err(_) => fail("random_sparse_matrix failed on repeat")
  }
  assert_eq(repeated.values, first.values)
  assert_eq(repeated.col_indices, first.col_indices)
  assert_eq(repeated.row_ptr, first.row_ptr)
  assert_eq(repeated.cols, first.cols)

  let different = match @core.random_sparse_matrix(3, 4, 5, 43L) {
    Ok(matrix) => matrix
    Err(_) => fail("random_sparse_matrix failed on another seed")
  }
  assert_true(
    different.values != first.values ||
    different.col_indices != first.col_indices,
  )

  let full = match @core.random_sparse_matrix(3, 4, 12, 1L) {
    Ok(matrix) => matrix
    Err(_) => fail("random_sparse_matrix rejected full density")
  }
  assert_eq(full.values.length(), 12)
  let empty = match @core.random_sparse_matrix(3, 4, 0, 1L) {
    Ok(matrix) => matrix
    Err(_) => fail("random_sparse_matrix rejected zero nnz")
  }
  assert_eq(empty.values.length(), 0)
  assert_eq(empty.cols, 4)
  assert_eq(empty.row_ptr, [0, 0, 0, 0])

  let zero_columns = match @core.random_sparse_matrix(3, 0, 0, 9L) {
    Ok(matrix) => matrix
    Err(_) => fail("random_sparse_matrix rejected zero columns")
  }
  assert_eq(zero_columns.cols, 0)
  assert_eq(zero_columns.row_ptr, [0, 0, 0, 0])
  let zero_rows = match @core.random_sparse_matrix(0, 4, 0, 9L) {
    Ok(matrix) => matrix
    Err(_) => fail("random_sparse_matrix rejected zero rows")
  }
  assert_eq(zero_rows.cols, 4)
  assert_eq(zero_rows.row_ptr, [0])

  f1_expect_dimension(
    @core.random_sparse_matrix(-1, 3, 0, 1L),
    "negative random rows",
  )
  f1_expect_dimension(
    @core.random_sparse_matrix(3, -1, 0, 1L),
    "negative random cols",
  )
  f1_expect_dimension(
    @core.random_sparse_matrix(3, 4, -1, 1L),
    "negative random nnz",
  )
  f1_expect_dimension(
    @core.random_sparse_matrix(3, 4, 13, 1L),
    "random nnz larger than capacity",
  )
  f1_expect_dimension(
    @core.random_sparse_matrix(3, 0, 1, 1L),
    "random nnz with zero columns",
  )
  f1_expect_dimension(
    @core.random_sparse_matrix(0, 4, 1, 1L),
    "random nnz with zero rows",
  )

  let half = match @core.random_sparse_matrix_with_density(3, 4, 0.5, 7L) {
    Ok(matrix) => matrix
    Err(_) => fail("random density constructor rejected 0.5")
  }
  assert_eq(half.values.length(), 6)
  assert_eq(half.cols, 4)
  let full_density = match
    @core.random_sparse_matrix_with_density(3, 4, 1.0, 7L) {
    Ok(matrix) => matrix
    Err(_) => fail("random density constructor rejected 1.0")
  }
  assert_eq(full_density.values.length(), 12)
  let zero_density = match
    @core.random_sparse_matrix_with_density(3, 4, 0.0, 7L) {
    Ok(matrix) => matrix
    Err(_) => fail("random density constructor rejected 0.0")
  }
  assert_eq(zero_density.values.length(), 0)
  let zero_column_density = match
    @core.random_sparse_matrix_with_density(3, 0, 1.0, 7L) {
    Ok(matrix) => matrix
    Err(_) => fail("random density constructor rejected zero columns")
  }
  assert_eq(zero_column_density.cols, 0)
  assert_eq(zero_column_density.row_ptr, [0, 0, 0, 0])

  f1_expect_dimension(
    @core.random_sparse_matrix_with_density(-1, 3, 0.5, 1L),
    "negative density rows",
  )
  f1_expect_numerical(
    @core.random_sparse_matrix_with_density(3, 4, -0.1, 1L),
    "negative density",
  )
  f1_expect_numerical(
    @core.random_sparse_matrix_with_density(3, 4, 1.1, 1L),
    "density above one",
  )
  f1_expect_numerical(
    @core.random_sparse_matrix_with_density(3, 4, 0.0 / 0.0, 1L),
    "NaN density",
  )
  f1_expect_numerical(
    @core.random_sparse_matrix_with_density(3, 4, 1.0 / 0.0, 1L),
    "infinite density",
  )
}

///|
test "f1-3 format conversion roundtrips preserve explicit cols" {
  let trailing_dense : Array[Array[Double]] = [
    [1.0, 0.0, -2.0, 0.0],
    [0.0, 0.0, 0.0, 0.0],
  ]
  let trailing = @core.from_dense(trailing_dense, 0.0)
  assert_eq(trailing.cols, 4)

  let coo = @core.to_coo(trailing)
  assert_eq(coo.rows, 2)
  assert_eq(coo.cols, 4)
  match @core.to_coo_checked(trailing) {
    Ok(checked) => assert_eq(checked.cols, 4)
    Err(_) => fail("to_coo_checked rejected valid CSR")
  }
  let from_coo = match @core.from_coo_checked(coo) {
    Ok(matrix) => matrix
    Err(_) => fail("from_coo_checked rejected valid COO")
  }
  f1_assert_same_double_csr(from_coo, trailing, "CSR-COO roundtrip")

  let csc = @core.csr_to_csc(trailing)
  assert_eq(csc.rows, 2)
  assert_eq(csc.cols, 4)
  let from_csc = match @core.csc_to_csr_checked(csc) {
    Ok(matrix) => matrix
    Err(_) => fail("csc_to_csr_checked rejected valid CSC")
  }
  f1_assert_same_double_csr(from_csc, trailing, "CSR-CSC roundtrip")
  let csc_from_csc = match @core.csr_to_csc_checked(trailing) {
    Ok(matrix) => matrix
    Err(_) => fail("csr_to_csc_checked rejected valid CSR")
  }
  assert_eq(csc_from_csc.cols, 4)
  let coo_from_csc = match @core.csc_to_coo_checked(csc) {
    Ok(matrix) => matrix
    Err(_) => fail("csc_to_coo_checked rejected valid CSC")
  }
  assert_eq(coo_from_csc.rows, 2)
  assert_eq(coo_from_csc.cols, 4)
  let csc_again = match @core.coo_to_csc_checked(coo_from_csc) {
    Ok(matrix) => matrix
    Err(_) => fail("coo_to_csc_checked rejected valid COO")
  }
  assert_eq(csc_again.rows, 2)
  assert_eq(csc_again.cols, 4)
  let trailing_again = match @core.csc_to_csr_checked(csc_again) {
    Ok(matrix) => matrix
    Err(_) => fail("csc_to_csr_checked rejected valid CSC roundtrip")
  }
  f1_assert_same_double_csr(trailing_again, trailing, "CSC-COO roundtrip")

  let reordered = @core.from_dense(
    [[0.0, 0.0, 0.0, 0.0], [1.0, 0.0, -2.0, 0.0], [0.0, 3.0, 0.0, 0.0]],
    0.0,
  )
  let sell = @core.csr_to_sell(reordered, 2)
  assert_eq(sell.rows, 3)
  assert_eq(sell.cols, 4)
  let sell_checked = match @core.csr_to_sell_checked(reordered, 2) {
    Ok(matrix) => matrix
    Err(_) => fail("csr_to_sell_checked rejected valid CSR")
  }
  assert_eq(sell_checked.cols, 4)
  let sell_back = @core.sell_to_csr(sell)
  assert_eq(sell_back.cols, 4)
  assert_eq(@core.to_dense(sell_back, 0.0), @core.to_dense(reordered, 0.0))
  let sell_back_checked = match @core.sell_to_csr_checked(sell) {
    Ok(matrix) => matrix
    Err(_) => fail("sell_to_csr_checked rejected valid SELL")
  }
  f1_assert_same_double_csr(sell_back_checked, reordered, "CSR-SELL roundtrip")

  let bsr_source_dense : Array[Array[Double]] = [
    [1.0, 0.0, 2.0, 0.0, 0.0],
    [0.0, 0.0, 0.0, 0.0, 0.0],
    [0.0, 3.0, 0.0, 0.0, 0.0],
  ]
  let bsr_source = @core.from_dense(bsr_source_dense, 0.0)
  let bsr_checked = match @core.csr_to_bsr_checked(bsr_source, 2) {
    Ok(matrix) => matrix
    Err(_) => fail("csr_to_bsr_checked rejected valid CSR")
  }
  assert_eq(bsr_checked.cols, 5)
  let bsr_back = match @core.bsr_to_csr_checked(bsr_checked) {
    Ok(matrix) => matrix
    Err(_) => fail("bsr_to_csr_checked rejected valid BSR")
  }
  f1_assert_same_double_csr(bsr_back, bsr_source, "CSR-BSR roundtrip")

  let zero_columns = f1_raw_double([], [], [0, 0, 0], 0)
  let zero_coo = @core.to_coo(zero_columns)
  let zero_from_coo = match @core.from_coo_checked(zero_coo) {
    Ok(matrix) => matrix
    Err(_) => fail("from_coo_checked rejected zero-column COO")
  }
  assert_eq(zero_from_coo.cols, 0)
  assert_eq(zero_from_coo.row_ptr, [0, 0, 0])
  let zero_csc = @core.csr_to_csc(zero_columns)
  assert_eq(zero_csc.rows, 2)
  assert_eq(zero_csc.cols, 0)
  let zero_from_csc = match @core.csc_to_csr_checked(zero_csc) {
    Ok(matrix) => matrix
    Err(_) => fail("csc_to_csr_checked rejected zero-column CSC")
  }
  assert_eq(zero_from_csc.cols, 0)
  assert_eq(zero_from_csc.row_ptr, [0, 0, 0])
  let zero_sell = @core.csr_to_sell(zero_columns, 2)
  assert_eq(zero_sell.rows, 2)
  assert_eq(zero_sell.cols, 0)
  let zero_from_sell = match @core.sell_to_csr_checked(zero_sell) {
    Ok(matrix) => matrix
    Err(_) => fail("sell_to_csr_checked rejected zero-column SELL")
  }
  assert_eq(zero_from_sell.cols, 0)
  assert_eq(zero_from_sell.row_ptr, [0, 0, 0])
  let zero_bsr = match @core.csr_to_bsr_checked(zero_columns, 2) {
    Ok(matrix) => matrix
    Err(_) => fail("csr_to_bsr_checked rejected zero-column CSR")
  }
  assert_eq(zero_bsr.cols, 0)
  let zero_from_bsr = match @core.bsr_to_csr_checked(zero_bsr) {
    Ok(matrix) => matrix
    Err(_) => fail("bsr_to_csr_checked rejected zero-column BSR")
  }
  assert_eq(zero_from_bsr.cols, 0)
  assert_eq(zero_from_bsr.row_ptr, [0, 0, 0])

  let zero_rows = f1_raw_double([], [], [0], 3)
  let zero_rows_coo = @core.to_coo(zero_rows)
  assert_eq(zero_rows_coo.rows, 0)
  assert_eq(zero_rows_coo.cols, 3)
  let zero_rows_from_coo = match @core.from_coo_checked(zero_rows_coo) {
    Ok(matrix) => matrix
    Err(_) => fail("from_coo_checked rejected zero-row COO")
  }
  assert_eq(zero_rows_from_coo.cols, 3)
  assert_eq(zero_rows_from_coo.row_ptr, [0])
  let zero_rows_csc = @core.csr_to_csc(zero_rows)
  assert_eq(zero_rows_csc.rows, 0)
  assert_eq(zero_rows_csc.cols, 3)
  let zero_rows_from_csc = match @core.csc_to_csr_checked(zero_rows_csc) {
    Ok(matrix) => matrix
    Err(_) => fail("csc_to_csr_checked rejected zero-row CSC")
  }
  assert_eq(zero_rows_from_csc.cols, 3)
  assert_eq(zero_rows_from_csc.row_ptr, [0])
  let zero_rows_sell = @core.csr_to_sell(zero_rows, 2)
  let zero_rows_from_sell = match @core.sell_to_csr_checked(zero_rows_sell) {
    Ok(matrix) => matrix
    Err(_) => fail("sell_to_csr_checked rejected zero-row SELL")
  }
  assert_eq(zero_rows_from_sell.cols, 3)
  assert_eq(zero_rows_from_sell.row_ptr, [0])
  let zero_rows_bsr = match @core.csr_to_bsr_checked(zero_rows, 2) {
    Ok(matrix) => matrix
    Err(_) => fail("csr_to_bsr_checked rejected zero-row CSR")
  }
  let zero_rows_from_bsr = match @core.bsr_to_csr_checked(zero_rows_bsr) {
    Ok(matrix) => matrix
    Err(_) => fail("bsr_to_csr_checked rejected zero-row BSR")
  }
  assert_eq(zero_rows_from_bsr.cols, 3)
  assert_eq(zero_rows_from_bsr.row_ptr, [0])
}

///|
test "f1-3 sell_to_csr checked rejects malformed layout" {
  let source = @core.from_dense([[1.0, 2.0, 0.0], [0.0, 3.0, 0.0]], 0.0)
  let valid = @core.csr_to_sell(source, 2)
  assert_eq(valid.rows, 2)
  assert_eq(valid.cols, 3)
  let valid_checked = match @core.sell_to_csr_checked(valid) {
    Ok(matrix) => matrix
    Err(_) => fail("sell_to_csr_checked rejected the reference SELL matrix")
  }
  let valid_unchecked = @core.sell_to_csr(valid)
  assert_eq(valid_checked.values, valid_unchecked.values)
  assert_eq(valid_checked.col_indices, valid_unchecked.col_indices)
  assert_eq(valid_checked.row_ptr, valid_unchecked.row_ptr)
  assert_eq(valid_checked.cols, 3)

  let bad_sigma = @core.SellMatrix::{
    values: valid.values,
    col_indices: valid.col_indices,
    slice_lengths: valid.slice_lengths,
    slice_offsets: valid.slice_offsets,
    row_lengths: valid.row_lengths,
    row_permutation: valid.row_permutation,
    inverse_permutation: valid.inverse_permutation,
    rows: valid.rows,
    cols: valid.cols,
    sigma: 0,
  }
  f1_expect_dimension(@core.sell_to_csr_checked(bad_sigma), "SELL sigma zero")
  let bad_sigma_out = @core.sell_to_csr(bad_sigma)
  assert_eq(bad_sigma_out.row_ptr, [0])
  assert_eq(bad_sigma_out.cols, 0)

  let bad_cols = @core.SellMatrix::{
    values: valid.values,
    col_indices: valid.col_indices,
    slice_lengths: valid.slice_lengths,
    slice_offsets: valid.slice_offsets,
    row_lengths: valid.row_lengths,
    row_permutation: valid.row_permutation,
    inverse_permutation: valid.inverse_permutation,
    rows: valid.rows,
    cols: -1,
    sigma: valid.sigma,
  }
  f1_expect_dimension(@core.sell_to_csr_checked(bad_cols), "SELL negative cols")

  let bad_row_lengths = @core.SellMatrix::{
    values: valid.values,
    col_indices: valid.col_indices,
    slice_lengths: valid.slice_lengths,
    slice_offsets: valid.slice_offsets,
    row_lengths: [2],
    row_permutation: valid.row_permutation,
    inverse_permutation: valid.inverse_permutation,
    rows: 2,
    cols: valid.cols,
    sigma: valid.sigma,
  }
  f1_expect_dimension(
    @core.sell_to_csr_checked(bad_row_lengths),
    "SELL row_lengths length",
  )

  let bad_inverse = @core.SellMatrix::{
    values: valid.values,
    col_indices: valid.col_indices,
    slice_lengths: valid.slice_lengths,
    slice_offsets: valid.slice_offsets,
    row_lengths: valid.row_lengths,
    row_permutation: [0, 1],
    inverse_permutation: [1, 1],
    rows: 2,
    cols: valid.cols,
    sigma: valid.sigma,
  }
  f1_expect_dimension(
    @core.sell_to_csr_checked(bad_inverse),
    "SELL inverse permutation",
  )

  let bad_offsets = @core.SellMatrix::{
    values: valid.values,
    col_indices: valid.col_indices,
    slice_lengths: valid.slice_lengths,
    slice_offsets: [0, 3],
    row_lengths: valid.row_lengths,
    row_permutation: valid.row_permutation,
    inverse_permutation: valid.inverse_permutation,
    rows: 2,
    cols: valid.cols,
    sigma: valid.sigma,
  }
  f1_expect_dimension(
    @core.sell_to_csr_checked(bad_offsets),
    "SELL slice offsets",
  )

  let bad_values = @core.SellMatrix::{
    values: [1.0, 3.0, 2.0],
    col_indices: valid.col_indices,
    slice_lengths: valid.slice_lengths,
    slice_offsets: valid.slice_offsets,
    row_lengths: valid.row_lengths,
    row_permutation: valid.row_permutation,
    inverse_permutation: valid.inverse_permutation,
    rows: 2,
    cols: valid.cols,
    sigma: valid.sigma,
  }
  f1_expect_dimension(
    @core.sell_to_csr_checked(bad_values),
    "SELL values length",
  )

  let bad_column = @core.SellMatrix::{
    values: valid.values,
    col_indices: [0, 5, 2, 0],
    slice_lengths: valid.slice_lengths,
    slice_offsets: valid.slice_offsets,
    row_lengths: valid.row_lengths,
    row_permutation: valid.row_permutation,
    inverse_permutation: valid.inverse_permutation,
    rows: 2,
    cols: valid.cols,
    sigma: valid.sigma,
  }
  f1_expect_dimension(
    @core.sell_to_csr_checked(bad_column),
    "SELL out-of-range column",
  )

  let bad_row_length = @core.SellMatrix::{
    values: valid.values,
    col_indices: valid.col_indices,
    slice_lengths: valid.slice_lengths,
    slice_offsets: valid.slice_offsets,
    row_lengths: [2, 3],
    row_permutation: valid.row_permutation,
    inverse_permutation: valid.inverse_permutation,
    rows: 2,
    cols: valid.cols,
    sigma: valid.sigma,
  }
  f1_expect_dimension(
    @core.sell_to_csr_checked(bad_row_length),
    "SELL row length beyond slice",
  )

  let bad_permutation = @core.SellMatrix::{
    values: valid.values,
    col_indices: valid.col_indices,
    slice_lengths: valid.slice_lengths,
    slice_offsets: valid.slice_offsets,
    row_lengths: valid.row_lengths,
    row_permutation: [0, 0],
    inverse_permutation: valid.inverse_permutation,
    rows: 2,
    cols: valid.cols,
    sigma: valid.sigma,
  }
  f1_expect_dimension(
    @core.sell_to_csr_checked(bad_permutation),
    "SELL duplicate permutation",
  )
}

///|
test "f1-4 matrix and vector norms match dense oracle" {
  let dense : Array[Array[Double]] = [[1.0, -2.0, 0.0], [3.0, 0.0, -4.0]]
  let csr = @core.from_dense(dense, 0.0)
  f1_assert_close(
    @core.matrix_frobenius_norm(csr).unwrap(),
    f1_dense_frobenius(dense),
    1.0e-12,
    "matrix Frobenius norm",
  )
  f1_assert_close(
    @core.matrix_frobenius_norm(csr).unwrap(),
    30.0.sqrt(),
    1.0e-12,
    "matrix Frobenius hand value",
  )
  f1_assert_close(
    @core.matrix_infinity_norm(csr).unwrap(),
    f1_dense_infinity_norm(dense),
    1.0e-12,
    "matrix infinity norm",
  )
  f1_assert_close(
    @core.matrix_infinity_norm(csr).unwrap(),
    7.0,
    1.0e-12,
    "matrix infinity hand value",
  )
  f1_assert_close(
    @core.matrix_max_abs_element(csr).unwrap(),
    f1_dense_max_abs(dense),
    1.0e-12,
    "matrix max abs",
  )
  f1_assert_close(
    @core.matrix_max_abs_element(csr).unwrap(),
    4.0,
    1.0e-12,
    "matrix max abs hand value",
  )

  let trailing = @core.from_dense([[1.0, 0.0, -2.0, 0.0]], 0.0)
  assert_eq(trailing.cols, 4)
  f1_assert_close(
    @core.matrix_frobenius_norm(trailing).unwrap(),
    5.0.sqrt(),
    1.0e-12,
    "trailing-column Frobenius norm",
  )
  f1_assert_close(
    @core.matrix_infinity_norm(trailing).unwrap(),
    3.0,
    1.0e-12,
    "trailing-column infinity norm",
  )
  f1_assert_close(
    @core.matrix_max_abs_element(trailing).unwrap(),
    2.0,
    1.0e-12,
    "trailing-column max abs",
  )

  let empty = f1_raw_double([], [], [0], 0)
  assert_eq(@core.matrix_frobenius_norm(empty).unwrap(), 0.0)
  assert_eq(@core.matrix_infinity_norm(empty).unwrap(), 0.0)
  assert_eq(@core.matrix_max_abs_element(empty).unwrap(), 0.0)
  let zero_columns = f1_raw_double([], [], [0, 0, 0], 0)
  assert_eq(@core.matrix_frobenius_norm(zero_columns).unwrap(), 0.0)
  assert_eq(@core.matrix_infinity_norm(zero_columns).unwrap(), 0.0)
  assert_eq(@core.matrix_max_abs_element(zero_columns).unwrap(), 0.0)

  let vector : Array[Double] = [3.0, -4.0, 0.0]
  f1_assert_close(
    @core.vector_l1_norm(vector).unwrap(),
    f1_dense_l1(vector),
    1.0e-12,
    "vector L1 norm",
  )
  f1_assert_close(
    @core.vector_l1_norm(vector).unwrap(),
    7.0,
    1.0e-12,
    "vector L1 hand value",
  )
  f1_assert_close(
    @core.vector_l2_norm(vector).unwrap(),
    f1_dense_l2(vector),
    1.0e-12,
    "vector L2 norm",
  )
  f1_assert_close(
    @core.vector_l2_norm(vector).unwrap(),
    5.0,
    1.0e-12,
    "vector L2 hand value",
  )
  f1_assert_close(
    @core.vector_infinity_norm(vector).unwrap(),
    f1_dense_linf(vector),
    1.0e-12,
    "vector infinity norm",
  )
  f1_assert_close(
    @core.vector_infinity_norm(vector).unwrap(),
    4.0,
    1.0e-12,
    "vector infinity hand value",
  )
  let empty_vector : Array[Double] = []
  assert_eq(@core.vector_l1_norm(empty_vector).unwrap(), 0.0)
  assert_eq(@core.vector_l2_norm(empty_vector).unwrap(), 0.0)
  assert_eq(@core.vector_infinity_norm(empty_vector).unwrap(), 0.0)

  let int_vector : Array[Int32] = [3, -4]
  f1_assert_close(
    @core.vector_l1_norm(int_vector).unwrap(),
    7.0,
    1.0e-12,
    "Int32 L1",
  )
  f1_assert_close(
    @core.vector_l2_norm(int_vector).unwrap(),
    5.0,
    1.0e-12,
    "Int32 L2",
  )
  f1_assert_close(
    @core.vector_infinity_norm(int_vector).unwrap(),
    4.0,
    1.0e-12,
    "Int32 infinity",
  )
  let float_vector : Array[Float] = [3.0, -4.0]
  f1_assert_close(
    @core.vector_l1_norm(float_vector).unwrap(),
    7.0,
    1.0e-6,
    "Float L1",
  )
  f1_assert_close(
    @core.vector_l2_norm(float_vector).unwrap(),
    5.0,
    1.0e-6,
    "Float L2",
  )
  f1_assert_close(
    @core.vector_infinity_norm(float_vector).unwrap(),
    4.0,
    1.0e-6,
    "Float infinity",
  )
}

///|
test "f1-4 norm errors cover malformed and nonfinite inputs" {
  let malformed = f1_raw_double([1.0], [-1], [0, 1], 1)
  f1_expect_dimension(
    @core.matrix_frobenius_norm(malformed),
    "Frobenius malformed CSR",
  )
  f1_expect_dimension(
    @core.matrix_infinity_norm(malformed),
    "infinity norm malformed CSR",
  )
  f1_expect_dimension(
    @core.matrix_max_abs_element(malformed),
    "max abs malformed CSR",
  )

  let nan_matrix = f1_raw_double([1.0, 0.0 / 0.0], [0, 1], [0, 2], 2)
  f1_expect_numerical(@core.matrix_frobenius_norm(nan_matrix), "Frobenius NaN")
  f1_expect_numerical(
    @core.matrix_infinity_norm(nan_matrix),
    "infinity norm NaN",
  )
  f1_expect_numerical(@core.matrix_max_abs_element(nan_matrix), "max abs NaN")

  let inf_matrix = f1_raw_double([1.0, 1.0 / 0.0], [0, 1], [0, 2], 2)
  f1_expect_numerical(@core.matrix_frobenius_norm(inf_matrix), "Frobenius Inf")
  f1_expect_numerical(
    @core.matrix_infinity_norm(inf_matrix),
    "infinity norm Inf",
  )
  f1_expect_numerical(@core.matrix_max_abs_element(inf_matrix), "max abs Inf")

  let overflow = f1_raw_double([1.0e308, 1.0e308], [0, 1], [0, 2], 2)
  f1_expect_numerical(
    @core.matrix_frobenius_norm(overflow),
    "Frobenius overflow",
  )
  f1_expect_numerical(
    @core.matrix_infinity_norm(overflow),
    "infinity norm overflow",
  )
  f1_assert_close(
    @core.matrix_max_abs_element(overflow).unwrap(),
    1.0e308,
    1.0e292,
    "max abs finite large value",
  )

  let nan_vector : Array[Double] = [1.0, 0.0 / 0.0]
  f1_expect_numerical(@core.vector_l1_norm(nan_vector), "vector L1 NaN")
  f1_expect_numerical(@core.vector_l2_norm(nan_vector), "vector L2 NaN")
  f1_expect_numerical(
    @core.vector_infinity_norm(nan_vector),
    "vector infinity NaN",
  )
  let inf_vector : Array[Double] = [1.0, 1.0 / 0.0]
  f1_expect_numerical(@core.vector_l1_norm(inf_vector), "vector L1 Inf")
  f1_expect_numerical(@core.vector_l2_norm(inf_vector), "vector L2 Inf")
  f1_expect_numerical(
    @core.vector_infinity_norm(inf_vector),
    "vector infinity Inf",
  )
  let overflow_vector : Array[Double] = [1.0e308, 1.0e308]
  f1_expect_numerical(
    @core.vector_l1_norm(overflow_vector),
    "vector L1 overflow",
  )
  f1_expect_numerical(
    @core.vector_l2_norm(overflow_vector),
    "vector L2 overflow",
  )
  f1_assert_close(
    @core.vector_infinity_norm(overflow_vector).unwrap(),
    1.0e308,
    1.0e292,
    "vector infinity large finite",
  )
}

///|
test "f1-5 threshold and zero filters preserve shape and order" {
  let raw = f1_raw_double(
    [1.0, -2.0, 0.5, -0.25, 0.0, 3.0],
    [0, 2, 1, 3, 4, 0],
    [0, 4, 6],
    5,
  )
  let filtered = match @core.remove_below_threshold(raw, 1.0) {
    Ok(matrix) => matrix
    Err(_) => fail("remove_below_threshold rejected valid input")
  }
  assert_eq(filtered.cols, 5)
  assert_eq(filtered.row_ptr, [0, 2, 3])
  assert_eq(filtered.col_indices, [0, 2, 0])
  assert_eq(filtered.values, [1.0, -2.0, 3.0])

  let boundary = match @core.remove_below_threshold(raw, 0.5) {
    Ok(matrix) => matrix
    Err(_) => fail("remove_below_threshold rejected boundary threshold")
  }
  assert_eq(boundary.row_ptr, [0, 3, 4])
  assert_eq(boundary.col_indices, [0, 2, 1, 0])
  assert_eq(boundary.values, [1.0, -2.0, 0.5, 3.0])

  let zero_threshold = match @core.remove_below_threshold(raw, 0.0) {
    Ok(matrix) => matrix
    Err(_) => fail("remove_below_threshold rejected zero threshold")
  }
  assert_eq(zero_threshold.row_ptr, [0, 4, 6])
  assert_eq(zero_threshold.col_indices, [0, 2, 1, 3, 4, 0])
  assert_eq(zero_threshold.values, [1.0, -2.0, 0.5, -0.25, 0.0, 3.0])
  assert_eq(zero_threshold.cols, 5)

  f1_expect_numerical(
    @core.remove_below_threshold(raw, -1.0),
    "negative threshold",
  )
  f1_expect_numerical(
    @core.remove_below_threshold(raw, 0.0 / 0.0),
    "NaN threshold",
  )
  f1_expect_numerical(
    @core.remove_below_threshold(raw, 1.0 / 0.0),
    "infinite threshold",
  )
  let malformed = f1_raw_double([1.0], [0], [0], 1)
  f1_expect_dimension(
    @core.remove_below_threshold(malformed, 1.0),
    "filter malformed CSR",
  )
  let nonfinite = f1_raw_double([0.0 / 0.0], [0], [0, 1], 1)
  f1_expect_numerical(
    @core.remove_below_threshold(nonfinite, 0.0),
    "filter nonfinite value",
  )

  let dense_source = @core.from_dense([[3.0, 0.0, -1.0], [0.0, 0.25, 0.0]], 0.0)
  let dense_filtered = match @core.remove_below_threshold(dense_source, 1.0) {
    Ok(matrix) => matrix
    Err(_) => fail("threshold dense oracle failed")
  }
  assert_eq(@core.to_dense(dense_filtered, 0.0), [
    [3.0, 0.0, -1.0],
    [0.0, 0.0, 0.0],
  ])

  let zero_raw = f1_raw_double(
    [1.0, 0.0, -2.0, 0.0, 3.0],
    [2, 0, 1, 3, 1],
    [0, 3, 5],
    4,
  )
  let nonzeros = match @core.drop_exact_zeros(zero_raw) {
    Ok(matrix) => matrix
    Err(_) => fail("drop_exact_zeros rejected valid input")
  }
  assert_eq(nonzeros.cols, 4)
  assert_eq(nonzeros.row_ptr, [0, 2, 3])
  assert_eq(nonzeros.col_indices, [2, 1, 1])
  assert_eq(nonzeros.values, [1.0, -2.0, 3.0])
  let int_raw : @core.SparseMatrix[Int32] = @core.SparseMatrix::{
    values: [0, 5, 0, -7],
    col_indices: [0, 1, 2, 0],
    row_ptr: [0, 3, 4],
    cols: 3,
  }
  let int_nonzeros = match @core.drop_exact_zeros(int_raw) {
    Ok(matrix) => matrix
    Err(_) => fail("drop_exact_zeros rejected Int32 input")
  }
  assert_eq(int_nonzeros.values, [5, -7])
  assert_eq(int_nonzeros.col_indices, [1, 0])
  assert_eq(int_nonzeros.row_ptr, [0, 1, 2])
  assert_eq(int_nonzeros.cols, 3)

  f1_expect_dimension(
    @core.drop_exact_zeros(malformed),
    "drop_exact_zeros malformed CSR",
  )
  let empty_columns = f1_raw_double([], [], [0, 0, 0], 0)
  let empty_nonzeros = match @core.drop_exact_zeros(empty_columns) {
    Ok(matrix) => matrix
    Err(_) => fail("drop_exact_zeros rejected zero-column input")
  }
  assert_eq(empty_nonzeros.row_ptr, [0, 0, 0])
  assert_eq(empty_nonzeros.cols, 0)
}

///|
test "f1-5 duplicate merge, column normalization, and sorting checks" {
  let raw = f1_raw_double(
    [1.0, 2.0, 0.0, 4.0, 2.0, -1.0, 1.0],
    [0, 0, 1, 2, 2, 3, 3],
    [0, 5, 7],
    4,
  )
  let merged = match @core.merge_duplicate_coordinates(raw) {
    Ok(matrix) => matrix
    Err(_) => fail("merge_duplicate_coordinates rejected valid input")
  }
  assert_eq(merged.cols, 4)
  assert_eq(merged.row_ptr, [0, 3, 4])
  assert_eq(merged.col_indices, [0, 1, 2, 3])
  assert_eq(merged.values, [3.0, 0.0, 6.0, 0.0])

  let dropped = match @core.drop_exact_zeros(merged) {
    Ok(matrix) => matrix
    Err(_) => fail("drop_exact_zeros rejected merged matrix")
  }
  assert_eq(dropped.row_ptr, [0, 2, 2])
  assert_eq(dropped.col_indices, [0, 2])
  assert_eq(dropped.values, [3.0, 6.0])
  assert_eq(dropped.cols, 4)

  let normalized = match @core.normalize_sparse_matrix(raw) {
    Ok(matrix) => matrix
    Err(_) => fail("normalize_sparse_matrix rejected valid input")
  }
  assert_eq(normalized.row_ptr, [0, 2, 2])
  assert_eq(normalized.col_indices, [0, 2])
  assert_eq(normalized.values, [3.0, 6.0])
  assert_eq(normalized.cols, 4)
  assert_eq(@core.is_columns_sorted(normalized).unwrap(), true)

  let reordered = match @core.normalize_column_order(raw) {
    Ok(matrix) => matrix
    Err(_) => fail("normalize_column_order rejected valid input")
  }
  assert_eq(reordered.row_ptr, [0, 5, 7])
  assert_eq(reordered.col_indices, [0, 0, 1, 2, 2, 3, 3])
  assert_eq(reordered.values, [1.0, 2.0, 0.0, 4.0, 2.0, -1.0, 1.0])
  assert_eq(reordered.cols, 4)
  assert_eq(@core.is_columns_sorted(reordered).unwrap(), false)
  assert_eq(@core.is_columns_sorted(raw).unwrap(), false)
  assert_eq(@core.is_columns_sorted(merged).unwrap(), true)
  assert_eq(@core.is_columns_sorted(dropped).unwrap(), true)

  let sorted = f1_raw_double([1.0, 2.0], [0, 2], [0, 2], 3)
  assert_eq(@core.is_columns_sorted(sorted).unwrap(), true)
  let duplicate_sorted = f1_raw_double([1.0, 2.0], [0, 0], [0, 2], 2)
  assert_eq(@core.is_columns_sorted(duplicate_sorted).unwrap(), false)
  let unsorted = f1_raw_double([1.0, 2.0], [2, 0], [0, 2], 3)
  assert_eq(@core.is_columns_sorted(unsorted).unwrap(), false)
  let empty = f1_raw_double([], [], [0, 0], 2)
  assert_eq(@core.is_columns_sorted(empty).unwrap(), true)

  let int_raw : @core.SparseMatrix[Int32] = @core.SparseMatrix::{
    values: [1, 2, 3],
    col_indices: [1, 0, 1],
    row_ptr: [0, 3],
    cols: 2,
  }
  let int_merged = match @core.merge_duplicate_coordinates(int_raw) {
    Ok(matrix) => matrix
    Err(_) => fail("merge_duplicate_coordinates rejected Int32 input")
  }
  assert_eq(int_merged.values, [2, 4])
  assert_eq(int_merged.col_indices, [0, 1])
  assert_eq(int_merged.row_ptr, [0, 2])

  let malformed = f1_raw_double([1.0], [0], [0], 1)
  f1_expect_dimension(
    @core.merge_duplicate_coordinates(malformed),
    "merge malformed CSR",
  )
  f1_expect_dimension(
    @core.normalize_sparse_matrix(malformed),
    "normalize malformed CSR",
  )
  f1_expect_dimension(
    @core.normalize_column_order(malformed),
    "normalize_column_order malformed CSR",
  )
  f1_expect_dimension(
    @core.is_columns_sorted(malformed),
    "is_columns_sorted malformed CSR",
  )
}

///|
test "f1-5 sparsity statistics handle empty and explicit-zero shapes" {
  let source = @core.from_dense(
    [
      [1.0, 0.0, 0.0, 2.0, 0.0],
      [0.0, 0.0, 0.0, 0.0, 0.0],
      [0.0, 3.0, 0.0, 0.0, 0.0],
    ],
    0.0,
  )
  assert_eq(@core.matrix_nnz(source).unwrap(), 3)
  f1_assert_close(
    @core.matrix_density(source).unwrap(),
    0.2,
    1.0e-12,
    "density of 3 nonzeros in 3x5",
  )
  f1_assert_close(
    @core.matrix_sparsity(source).unwrap(),
    0.8,
    1.0e-12,
    "sparsity of 3 nonzeros in 3x5",
  )

  let explicit_zero = f1_raw_double([1.0, 0.0, 2.0], [0, 1, 2], [0, 3], 4)
  assert_eq(@core.matrix_nnz(explicit_zero).unwrap(), 2)
  f1_assert_close(
    @core.matrix_density(explicit_zero).unwrap(),
    0.5,
    1.0e-12,
    "density ignores exact zeros",
  )
  f1_assert_close(
    @core.matrix_sparsity(explicit_zero).unwrap(),
    0.5,
    1.0e-12,
    "sparsity ignores exact zeros",
  )

  let empty = f1_raw_double([], [], [0], 0)
  assert_eq(@core.matrix_nnz(empty).unwrap(), 0)
  assert_eq(@core.matrix_density(empty).unwrap(), 0.0)
  assert_eq(@core.matrix_sparsity(empty).unwrap(), 1.0)
  let zero_columns = f1_raw_double([], [], [0, 0, 0], 0)
  assert_eq(@core.matrix_nnz(zero_columns).unwrap(), 0)
  assert_eq(@core.matrix_density(zero_columns).unwrap(), 0.0)
  assert_eq(@core.matrix_sparsity(zero_columns).unwrap(), 1.0)

  let malformed = f1_raw_double([1.0], [0], [0, 2], 1)
  f1_expect_dimension(@core.matrix_nnz(malformed), "nnz malformed CSR")
  f1_expect_dimension(@core.matrix_density(malformed), "density malformed CSR")
  f1_expect_dimension(
    @core.matrix_sparsity(malformed),
    "sparsity malformed CSR",
  )
  let negative_cols = f1_raw_double([], [], [0], -1)
  f1_expect_dimension(@core.matrix_nnz(negative_cols), "nnz negative cols")
  f1_expect_dimension(
    @core.matrix_sparsity(negative_cols),
    "sparsity negative cols",
  )
}

///|
test "f1-6 pattern set operations match dense support oracle" {
  let a_dense : Array[Array[Double]] = [
    [1.0, 0.0, 2.0, 0.0],
    [0.0, 3.0, 0.0, 0.0],
  ]
  let b_dense : Array[Array[Double]] = [
    [0.0, 4.0, 2.0, 0.0],
    [5.0, 0.0, 0.0, 0.0],
  ]
  let a = @core.from_dense(a_dense, 0.0)
  let b = @core.from_dense(b_dense, 0.0)

  let union_keep = match @core.pattern_union(a, b, true) {
    Ok(matrix) => matrix
    Err(_) => fail("pattern_union keep rejected valid inputs")
  }
  assert_eq(union_keep.cols, 4)
  assert_eq(
    @core.to_dense(union_keep, 0.0),
    f1_pattern_dense_oracle(a_dense, b_dense, 0, true),
  )
  assert_eq(@core.to_dense(union_keep, 0.0), [
    [1.0, 4.0, 2.0, 0.0],
    [5.0, 3.0, 0.0, 0.0],
  ])
  let union_struct = match @core.pattern_union(a, b, false) {
    Ok(matrix) => matrix
    Err(_) => fail("pattern_union structure rejected valid inputs")
  }
  assert_eq(
    @core.to_dense(union_struct, 0.0),
    f1_pattern_dense_oracle(a_dense, b_dense, 0, false),
  )
  assert_eq(@core.to_dense(union_struct, 0.0), [
    [1.0, 1.0, 1.0, 0.0],
    [1.0, 1.0, 0.0, 0.0],
  ])

  let intersection_keep = match @core.pattern_intersection(a, b, true) {
    Ok(matrix) => matrix
    Err(_) => fail("pattern_intersection keep rejected valid inputs")
  }
  assert_eq(intersection_keep.cols, 4)
  assert_eq(
    @core.to_dense(intersection_keep, 0.0),
    f1_pattern_dense_oracle(a_dense, b_dense, 1, true),
  )
  assert_eq(@core.to_dense(intersection_keep, 0.0), [
    [0.0, 0.0, 2.0, 0.0],
    [0.0, 0.0, 0.0, 0.0],
  ])
  let intersection_struct = match @core.pattern_intersection(a, b, false) {
    Ok(matrix) => matrix
    Err(_) => fail("pattern_intersection structure rejected valid inputs")
  }
  assert_eq(
    @core.to_dense(intersection_struct, 0.0),
    f1_pattern_dense_oracle(a_dense, b_dense, 1, false),
  )

  let difference_keep = match @core.pattern_difference(a, b, true) {
    Ok(matrix) => matrix
    Err(_) => fail("pattern_difference keep rejected valid inputs")
  }
  assert_eq(difference_keep.cols, 4)
  assert_eq(
    @core.to_dense(difference_keep, 0.0),
    f1_pattern_dense_oracle(a_dense, b_dense, 2, true),
  )
  assert_eq(@core.to_dense(difference_keep, 0.0), [
    [1.0, 0.0, 0.0, 0.0],
    [0.0, 3.0, 0.0, 0.0],
  ])
  let difference_struct = match @core.pattern_difference(a, b, false) {
    Ok(matrix) => matrix
    Err(_) => fail("pattern_difference structure rejected valid inputs")
  }
  assert_eq(
    @core.to_dense(difference_struct, 0.0),
    f1_pattern_dense_oracle(a_dense, b_dense, 2, false),
  )

  let int_a : @core.SparseMatrix[Int32] = @core.from_dense([[2, 0], [0, 3]], 0)
  let int_b : @core.SparseMatrix[Int32] = @core.from_dense([[0, 4], [1, 0]], 0)
  let int_union = match @core.pattern_union(int_a, int_b, true) {
    Ok(matrix) => matrix
    Err(_) => fail("Int32 pattern_union rejected valid inputs")
  }
  assert_eq(@core.to_dense(int_union, 0), [[2, 4], [1, 3]])
  let int_struct = match @core.pattern_union(int_a, int_b, false) {
    Ok(matrix) => matrix
    Err(_) => fail("Int32 structure pattern_union rejected valid inputs")
  }
  assert_eq(@core.to_dense(int_struct, 0), [[1, 1], [1, 1]])
  let int_intersection = match @core.pattern_intersection(int_a, int_b, true) {
    Ok(matrix) => matrix
    Err(_) => fail("Int32 pattern_intersection rejected valid inputs")
  }
  assert_eq(@core.to_dense(int_intersection, 0), [[0, 0], [0, 0]])
  let int_difference = match @core.pattern_difference(int_a, int_b, true) {
    Ok(matrix) => matrix
    Err(_) => fail("Int32 pattern_difference rejected valid inputs")
  }
  assert_eq(@core.to_dense(int_difference, 0), [[2, 0], [0, 3]])
}

///|
test "f1-6 pattern operations handle duplicates, zeros, shapes, and structure mode" {
  let duplicate_a = f1_raw_double(
    [1.0, -1.0, 2.0, 0.0],
    [0, 0, 1, 2],
    [0, 4],
    3,
  )
  let duplicate_b = f1_raw_double([5.0, 0.0, 4.0], [1, 2, 2], [0, 3], 3)
  let union_keep = match @core.pattern_union(duplicate_a, duplicate_b, true) {
    Ok(matrix) => matrix
    Err(_) => fail("pattern_union rejected duplicate/zero inputs")
  }
  assert_eq(union_keep.cols, 3)
  assert_eq(@core.to_dense(union_keep, 0.0), [[0.0, 2.0, 4.0]])
  let union_struct = match
    @core.pattern_union(duplicate_a, duplicate_b, false) {
    Ok(matrix) => matrix
    Err(_) => fail("structure pattern_union rejected duplicate/zero inputs")
  }
  assert_eq(@core.to_dense(union_struct, 0.0), [[0.0, 1.0, 1.0]])
  let intersection = match
    @core.pattern_intersection(duplicate_a, duplicate_b, true) {
    Ok(matrix) => matrix
    Err(_) => fail("pattern_intersection rejected duplicate/zero inputs")
  }
  assert_eq(@core.to_dense(intersection, 0.0), [[0.0, 2.0, 0.0]])
  let difference = match
    @core.pattern_difference(duplicate_a, duplicate_b, true) {
    Ok(matrix) => matrix
    Err(_) => fail("pattern_difference rejected duplicate/zero inputs")
  }
  assert_eq(@core.to_dense(difference, 0.0), [[0.0, 0.0, 0.0]])

  let rectangular_a = @core.from_dense(
    [[1.0, 0.0], [0.0, 2.0], [3.0, 0.0]],
    0.0,
  )
  let rectangular_b = @core.from_dense(
    [[0.0, 4.0], [0.0, 2.0], [0.0, 0.0]],
    0.0,
  )
  let rectangular_union = match
    @core.pattern_union(rectangular_a, rectangular_b, true) {
    Ok(matrix) => matrix
    Err(_) => fail("pattern_union rejected rectangular inputs")
  }
  assert_eq(@core.to_dense(rectangular_union, 0.0), [
    [1.0, 4.0],
    [0.0, 2.0],
    [3.0, 0.0],
  ])

  let zero_col_a = f1_raw_double([], [], [0, 0, 0], 0)
  let zero_col_b = f1_raw_double([], [], [0, 0, 0], 0)
  let zero_results : Array[
    Result[@core.SparseMatrix[Double], @core.SparseError],
  ] = [
    @core.pattern_union(zero_col_a, zero_col_b, true),
    @core.pattern_intersection(zero_col_a, zero_col_b, false),
    @core.pattern_difference(zero_col_a, zero_col_b, true),
  ]
  for item in zero_results {
    match item {
      Ok(matrix) => {
        assert_eq(matrix.cols, 0)
        assert_eq(matrix.row_ptr, [0, 0, 0])
        assert_eq(matrix.values, [])
      }
      Err(_) => fail("pattern operation rejected zero-column matrices")
    }
  }

  let mismatch_cols = @core.from_dense([[1.0, 0.0], [0.0, 2.0]], 0.0)
  let mismatch_a = @core.from_dense([[1.0, 0.0, 0.0]], 0.0)
  f1_expect_dimension(
    @core.pattern_union(mismatch_cols, mismatch_a, true),
    "pattern cols mismatch",
  )
  f1_expect_dimension(
    @core.pattern_intersection(mismatch_cols, mismatch_a, true),
    "pattern intersection cols mismatch",
  )
  f1_expect_dimension(
    @core.pattern_difference(mismatch_cols, mismatch_a, true),
    "pattern difference cols mismatch",
  )
  let mismatch_rows = @core.from_dense(
    [[1.0, 0.0], [0.0, 2.0], [1.0, 1.0]],
    0.0,
  )
  f1_expect_dimension(
    @core.pattern_union(mismatch_cols, mismatch_rows, true),
    "pattern rows mismatch",
  )
  let zero_rows_two_cols = f1_raw_double([], [], [0], 2)
  let zero_rows_three_cols = f1_raw_double([], [], [0], 3)
  f1_expect_dimension(
    @core.pattern_union(zero_rows_two_cols, zero_rows_three_cols, true),
    "zero-row explicit cols mismatch",
  )
  let malformed = f1_raw_double([1.0], [0], [0], 1)
  f1_expect_dimension(
    @core.pattern_union(malformed, zero_col_a, true),
    "pattern malformed CSR",
  )
  f1_expect_dimension(
    @core.pattern_difference(duplicate_a, malformed, true),
    "pattern malformed right CSR",
  )
}

///|
test "f1-7 structure summary matches direct rows and explicit columns" {
  let dense : Array[Array[Double]] = [
    [1.0, 0.0, 0.0, 2.0, 0.0],
    [0.0, 0.0, 0.0, 0.0, 0.0],
    [0.0, 3.0, 0.0, 0.0, 0.0],
  ]
  let csr = @core.from_dense(dense, 0.0)
  assert_eq(csr.cols, 5)
  assert_eq(@core.matrix_dimensions(csr).unwrap(), (3, 5))
  assert_eq(@core.matrix_nnz(csr).unwrap(), 3)
  f1_assert_close(
    @core.matrix_density(csr).unwrap(),
    0.2,
    1.0e-12,
    "summary density",
  )
  f1_assert_close(
    @core.matrix_sparsity(csr).unwrap(),
    0.8,
    1.0e-12,
    "summary sparsity",
  )
  assert_eq(@core.row_nnz(csr).unwrap(), [2, 0, 1])
  assert_eq(@core.max_row_nnz(csr).unwrap(), 2)
  assert_eq(@core.empty_rows(csr).unwrap(), [1])
  assert_eq(@core.empty_columns(csr).unwrap(), [2, 4])

  let summary = match @core.matrix_summary(csr) {
    Ok(value) => value
    Err(_) => fail("matrix_summary rejected valid CSR")
  }
  assert_eq(summary.rows, 3)
  assert_eq(summary.cols, 5)
  assert_eq(summary.nnz, 3)
  f1_assert_close(summary.density, 0.2, 1.0e-12, "summary struct density")
  f1_assert_close(summary.sparsity, 0.8, 1.0e-12, "summary struct sparsity")
  assert_eq(summary.row_nnz, [2, 0, 1])
  assert_eq(summary.max_row_nnz, 2)
  assert_eq(summary.empty_rows, [1])
  assert_eq(summary.empty_columns, [2, 4])

  let trailing = @core.from_dense([[0.0, 5.0, 0.0, 0.0, 0.0, 0.0]], 0.0)
  assert_eq(@core.matrix_dimensions(trailing).unwrap(), (1, 6))
  assert_eq(@core.empty_columns(trailing).unwrap(), [0, 2, 3, 4, 5])
  f1_assert_close(
    @core.matrix_density(trailing).unwrap(),
    1.0 / 6.0,
    1.0e-12,
    "single nonzero density",
  )

  let explicit_zero = f1_raw_double([1.0, 0.0, 4.0], [0, 1, 2], [0, 3], 3)
  assert_eq(@core.matrix_nnz(explicit_zero).unwrap(), 2)
  assert_eq(@core.row_nnz(explicit_zero).unwrap(), [2])
  assert_eq(@core.empty_rows(explicit_zero).unwrap(), [])
  assert_eq(@core.empty_columns(explicit_zero).unwrap(), [1])
  let explicit_summary = match @core.matrix_summary(explicit_zero) {
    Ok(value) => value
    Err(_) => fail("matrix_summary rejected explicit-zero CSR")
  }
  assert_eq(explicit_summary.nnz, 2)
  assert_eq(explicit_summary.row_nnz, [2])
  assert_eq(explicit_summary.empty_columns, [1])
  f1_assert_close(
    explicit_summary.density,
    2.0 / 3.0,
    1.0e-12,
    "explicit-zero summary density",
  )
}

///|
test "f1-7 summary rejects malformed CSR and handles 0-column shapes" {
  let malformed_empty_storage : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [],
    cols: 0,
  }
  let malformed_cases : Array[@core.SparseMatrix[Double]] = [
    f1_raw_double([1.0], [0], [0, 2], 1),
    f1_raw_double([], [], [0], -1),
    f1_raw_double([1.0], [], [0, 1], 1),
    malformed_empty_storage,
  ]
  for index = 0; index < malformed_cases.length(); index = index + 1 {
    let malformed = malformed_cases[index]
    let label = "malformed summary case \{index}"
    f1_expect_dimension(@core.matrix_dimensions(malformed), label)
    f1_expect_dimension(@core.matrix_nnz(malformed), label)
    f1_expect_dimension(@core.matrix_density(malformed), label)
    f1_expect_dimension(@core.matrix_sparsity(malformed), label)
    f1_expect_dimension(@core.row_nnz(malformed), label)
    f1_expect_dimension(@core.max_row_nnz(malformed), label)
    f1_expect_dimension(@core.empty_rows(malformed), label)
    f1_expect_dimension(@core.empty_columns(malformed), label)
    f1_expect_dimension(@core.matrix_summary(malformed), label)
  }

  let empty = f1_raw_double([], [], [0], 0)
  assert_eq(@core.matrix_dimensions(empty).unwrap(), (0, 0))
  assert_eq(@core.matrix_nnz(empty).unwrap(), 0)
  assert_eq(@core.matrix_density(empty).unwrap(), 0.0)
  assert_eq(@core.matrix_sparsity(empty).unwrap(), 1.0)
  assert_eq(@core.row_nnz(empty).unwrap(), [])
  assert_eq(@core.max_row_nnz(empty).unwrap(), 0)
  assert_eq(@core.empty_rows(empty).unwrap(), [])
  assert_eq(@core.empty_columns(empty).unwrap(), [])
  let empty_summary = @core.matrix_summary(empty).unwrap()
  assert_eq(empty_summary.rows, 0)
  assert_eq(empty_summary.cols, 0)
  assert_eq(empty_summary.nnz, 0)
  assert_eq(empty_summary.row_nnz, [])
  assert_eq(empty_summary.max_row_nnz, 0)
  assert_eq(empty_summary.empty_rows, [])
  assert_eq(empty_summary.empty_columns, [])

  let zero_columns = f1_raw_double([], [], [0, 0, 0], 0)
  assert_eq(@core.matrix_dimensions(zero_columns).unwrap(), (2, 0))
  assert_eq(@core.row_nnz(zero_columns).unwrap(), [0, 0])
  assert_eq(@core.max_row_nnz(zero_columns).unwrap(), 0)
  assert_eq(@core.empty_rows(zero_columns).unwrap(), [0, 1])
  assert_eq(@core.empty_columns(zero_columns).unwrap(), [])
  assert_eq(@core.matrix_density(zero_columns).unwrap(), 0.0)
  assert_eq(@core.matrix_sparsity(zero_columns).unwrap(), 1.0)
  let zero_column_summary = @core.matrix_summary(zero_columns).unwrap()
  assert_eq(zero_column_summary.rows, 2)
  assert_eq(zero_column_summary.cols, 0)
  assert_eq(zero_column_summary.empty_rows, [0, 1])
  assert_eq(zero_column_summary.empty_columns, [])

  let zero_rows = f1_raw_double([], [], [0], 3)
  assert_eq(@core.matrix_dimensions(zero_rows).unwrap(), (0, 3))
  assert_eq(@core.row_nnz(zero_rows).unwrap(), [])
  assert_eq(@core.empty_rows(zero_rows).unwrap(), [])
  assert_eq(@core.empty_columns(zero_rows).unwrap(), [0, 1, 2])
  let zero_row_summary = @core.matrix_summary(zero_rows).unwrap()
  assert_eq(zero_row_summary.rows, 0)
  assert_eq(zero_row_summary.cols, 3)
  assert_eq(zero_row_summary.empty_rows, [])
  assert_eq(zero_row_summary.empty_columns, [0, 1, 2])
  assert_eq(zero_row_summary.density, 0.0)
  assert_eq(zero_row_summary.sparsity, 1.0)
}

///|
test "f1 root facade reexports constructors, norms, filters, patterns, summary" {
  let identity : @root.SparseMatrix[Double] = @root.identity_matrix(2, 3)
  assert_eq(@root.cols(identity), 3)
  assert_eq(@root.to_dense(identity, 0.0), [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0]])
  let diagonal : @root.SparseMatrix[Int32] = @root.diagonal_matrix(2, 2, [5, 6])
  assert_eq(@root.to_dense(diagonal, 0), [[5, 0], [0, 6]])
  let banded : @root.SparseMatrix[Double] = @root.banded_matrix(2, 2, 0, 1, [
    [1.0, 2.0],
    [3.0],
  ])
  assert_eq(@root.to_dense(banded, 0.0), [[1.0, 3.0], [0.0, 2.0]])
  let generated : @root.SparseMatrix[Double] = @root.from_index_fn(2, 2, 1.0, (
    row,
    col,
  ) => if row == col { 2.0 } else { 0.5 })
  assert_eq(@root.to_dense(generated, 0.0), [[2.0, 0.0], [0.0, 2.0]])
  let identity_checked : Result[@root.SparseMatrix[Double], @root.SparseError] = @root.identity_matrix_checked(
    2, 2,
  )
  match identity_checked {
    Ok(matrix) => assert_eq(matrix.cols, 2)
    Err(_) => fail("root identity_matrix_checked rejected valid dimensions")
  }
  let diagonal_checked : Result[@root.SparseMatrix[Double], @root.SparseError] = @root.diagonal_matrix_checked(
    2,
    2,
    [1.0, 2.0],
  )
  match diagonal_checked {
    Ok(matrix) => assert_eq(matrix.cols, 2)
    Err(_) => fail("root diagonal_matrix_checked rejected valid diagonal")
  }
  let banded_checked : Result[@root.SparseMatrix[Double], @root.SparseError] = @root.banded_matrix_checked(
    2,
    2,
    0,
    0,
    [[1.0, 2.0]],
  )
  match banded_checked {
    Ok(matrix) => assert_eq(matrix.cols, 2)
    Err(_) => fail("root banded_matrix_checked rejected valid banded matrix")
  }
  let generated_checked : Result[@root.SparseMatrix[Double], @root.SparseError] = @root.from_index_fn_checked(
    2,
    2,
    0.0,
    (_r, _c) => 1.0,
  )
  match generated_checked {
    Ok(matrix) => assert_eq(matrix.cols, 2)
    Err(_) => fail("root from_index_fn_checked rejected valid input")
  }

  let random_matrix = match @root.random_sparse_matrix(2, 3, 2, 5L) {
    Ok(matrix) => matrix
    Err(_) => fail("root random_sparse_matrix rejected valid input")
  }
  assert_eq(random_matrix.cols, 3)
  let random_density = match
    @root.random_sparse_matrix_with_density(2, 3, 0.5, 5L) {
    Ok(matrix) => matrix
    Err(_) =>
      fail("root random_sparse_matrix_with_density rejected valid input")
  }
  assert_eq(random_density.values.length(), 3)

  let base = @root.from_dense([[1.0, 0.0, -2.0], [0.0, 0.0, 0.0]], 0.0)
  let sell : @root.SellMatrix = @root.csr_to_sell(base, 2)
  let restored = @root.sell_to_csr(sell)
  assert_eq(@root.cols(restored), 3)
  assert_eq(@root.to_dense(restored, 0.0), @root.to_dense(base, 0.0))
  match @root.sell_to_csr_checked(sell) {
    Ok(matrix) => assert_eq(matrix.cols, 3)
    Err(_) => fail("root sell_to_csr_checked rejected valid SELL")
  }

  f1_assert_close(
    @root.matrix_frobenius_norm(identity).unwrap(),
    2.0.sqrt(),
    1.0e-12,
    "root Frobenius norm",
  )
  f1_assert_close(
    @root.matrix_infinity_norm(base).unwrap(),
    3.0,
    1.0e-12,
    "root infinity norm",
  )
  f1_assert_close(
    @root.matrix_max_abs_element(base).unwrap(),
    2.0,
    1.0e-12,
    "root max abs",
  )
  f1_assert_close(
    @root.vector_l1_norm([3.0, -4.0]).unwrap(),
    7.0,
    1.0e-12,
    "root vector L1",
  )
  f1_assert_close(
    @root.vector_l2_norm([3.0, -4.0]).unwrap(),
    5.0,
    1.0e-12,
    "root vector L2",
  )
  f1_assert_close(
    @root.vector_infinity_norm([3.0, -4.0]).unwrap(),
    4.0,
    1.0e-12,
    "root vector infinity",
  )

  let duplicate = f1_raw_double([1.0, 2.0, 0.0], [0, 0, 1], [0, 3], 3)
  let filtered = @root.remove_below_threshold(duplicate, 0.5).unwrap()
  assert_eq(filtered.values, [1.0, 2.0])
  let merged = @root.merge_duplicate_coordinates(duplicate).unwrap()
  assert_eq(merged.values, [3.0, 0.0])
  let dropped = @root.drop_exact_zeros(merged).unwrap()
  assert_eq(dropped.values, [3.0])
  let normalized_order = @root.normalize_column_order(duplicate).unwrap()
  assert_eq(normalized_order.col_indices, [0, 0, 1])
  let normalized = @root.normalize_sparse_matrix(duplicate).unwrap()
  assert_eq(normalized.values, [3.0])
  assert_eq(@root.is_columns_sorted(normalized).unwrap(), true)

  let left = @root.from_dense([[1.0, 0.0], [0.0, 2.0]], 0.0)
  let right = @root.from_dense([[0.0, 3.0], [0.0, 2.0]], 0.0)
  let union = @root.pattern_union(left, right, true).unwrap()
  assert_eq(@root.to_dense(union, 0.0), [[1.0, 3.0], [0.0, 2.0]])
  let intersection = @root.pattern_intersection(left, right, true).unwrap()
  assert_eq(@root.to_dense(intersection, 0.0), [[0.0, 0.0], [0.0, 2.0]])
  let difference = @root.pattern_difference(left, right, true).unwrap()
  assert_eq(@root.to_dense(difference, 0.0), [[1.0, 0.0], [0.0, 0.0]])

  assert_eq(@root.matrix_dimensions(base).unwrap(), (2, 3))
  assert_eq(@root.matrix_nnz(base).unwrap(), 2)
  f1_assert_close(
    @root.matrix_density(base).unwrap(),
    1.0 / 3.0,
    1.0e-12,
    "root density",
  )
  f1_assert_close(
    @root.matrix_sparsity(base).unwrap(),
    2.0 / 3.0,
    1.0e-12,
    "root sparsity",
  )
  assert_eq(@root.row_nnz(base).unwrap(), [2, 0])
  assert_eq(@root.max_row_nnz(base).unwrap(), 2)
  assert_eq(@root.empty_rows(base).unwrap(), [1])
  assert_eq(@root.empty_columns(base).unwrap(), [1])
  let summary : @root.MatrixSummary = @root.matrix_summary(base).unwrap()
  assert_eq(summary.rows, 2)
  assert_eq(summary.cols, 3)
  assert_eq(summary.nnz, 2)
  assert_eq(summary.row_nnz, [2, 0])
  assert_eq(summary.empty_columns, [1])
}

///|
test "f1 generic tools support local numeric types" {
  let big_zero = @bigint.BigInt::from_int(0)
  let big_one = @bigint.BigInt::from_int(1)
  let big_identity : @core.SparseMatrix[@bigint.BigInt] = @core.identity_matrix(
    2, 2,
  )
  assert_eq(big_identity.values.length(), 2)
  assert_true(big_identity.values[0] == big_one)
  let big_diagonal : @core.SparseMatrix[@bigint.BigInt] = @core.diagonal_matrix(
    2,
    2,
    [@bigint.BigInt::from_int(3), big_zero],
  )
  assert_eq(big_diagonal.values.length(), 1)
  let big_vector : Array[@bigint.BigInt] = [
    @bigint.BigInt::from_int(3),
    @bigint.BigInt::from_int(-4),
  ]
  f1_assert_close(
    @core.vector_l1_norm(big_vector).unwrap(),
    7.0,
    1.0e-12,
    "BigInt L1",
  )
  f1_assert_close(
    @core.vector_l2_norm(big_vector).unwrap(),
    5.0,
    1.0e-12,
    "BigInt L2",
  )
  f1_assert_close(
    @core.vector_infinity_norm(big_vector).unwrap(),
    4.0,
    1.0e-12,
    "BigInt infinity",
  )
  let big_generated : @core.SparseMatrix[@bigint.BigInt] = @core.from_index_fn(
    2,
    2,
    1.0,
    (row, col) => {
      if row == col {
        @bigint.BigInt::from_int(2)
      } else {
        big_zero
      }
    },
  )
  assert_eq(big_generated.values.length(), 2)

  let float_identity : @core.SparseMatrix[Float] = @core.identity_matrix(2, 3)
  assert_true(float_identity.values[0] == (1.0 : Float))
  assert_eq(@core.to_dense(float_identity, (0.0 : Float))[0].length(), 3)
  let uint_vector : Array[UInt32] = [3U, 4U]
  f1_assert_close(
    @core.vector_l1_norm(uint_vector).unwrap(),
    7.0,
    1.0e-12,
    "UInt32 L1",
  )
  f1_assert_close(
    @core.vector_l2_norm(uint_vector).unwrap(),
    5.0,
    1.0e-12,
    "UInt32 L2",
  )
  f1_assert_close(
    @core.vector_infinity_norm(uint_vector).unwrap(),
    4.0,
    1.0e-12,
    "UInt32 infinity",
  )

  let complex_zero = @algebra.Complex::new(0.0, 0.0)
  let complex_dense : Array[Array[@algebra.Complex]] = [
    [@algebra.Complex::new(3.0, 4.0), complex_zero],
    [complex_zero, @algebra.Complex::new(0.0, 2.0)],
  ]
  let complex_csr = @core.from_dense(complex_dense, complex_zero)
  f1_assert_close(
    @core.matrix_frobenius_norm(complex_csr).unwrap(),
    29.0.sqrt(),
    1.0e-12,
    "Complex Frobenius norm",
  )
  f1_assert_close(
    @core.matrix_infinity_norm(complex_csr).unwrap(),
    5.0,
    1.0e-12,
    "Complex infinity norm",
  )
  f1_assert_close(
    @core.matrix_max_abs_element(complex_csr).unwrap(),
    5.0,
    1.0e-12,
    "Complex max abs",
  )
}
