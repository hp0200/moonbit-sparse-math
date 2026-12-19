///|
fn from_dense_checked_assert_rejected(matrix : Array[Array[Double]]) -> Unit raise {
  match @core.from_dense_checked(matrix, 0.0) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("ragged matrix must be rejected")
    Err(_) => fail("unexpected error for ragged matrix")
  }
}

///|
fn from_dense_checked_assert_matches(matrix : Array[Array[Double]]) -> Unit raise {
  let expected = @core.from_dense(matrix, 0.0)
  match @core.from_dense_checked(matrix, 0.0) {
    Ok(actual) => {
      assert_eq(actual.values, expected.values)
      assert_eq(actual.col_indices, expected.col_indices)
      assert_eq(actual.row_ptr, expected.row_ptr)
    }
    Err(_) => fail("valid dense matrix must be accepted")
  }
}

///|
test "from_dense_checked rejects ragged rows" {
  let shorter : Array[Array[Double]] = [[1.0, 2.0], [3.0]]
  from_dense_checked_assert_rejected(shorter)

  let longer : Array[Array[Double]] = [[1.0], [2.0, 3.0]]
  from_dense_checked_assert_rejected(longer)

  let empty_first : Array[Array[Double]] = [[], [1.0]]
  from_dense_checked_assert_rejected(empty_first)
}

///|
test "from_dense_checked accepts an empty matrix" {
  let matrix : Array[Array[Double]] = []
  from_dense_checked_assert_matches(matrix)
  match @core.from_dense_checked(matrix, 0.0) {
    Ok(csr) => {
      assert_eq(csr.values.length(), 0)
      assert_eq(csr.col_indices.length(), 0)
      assert_eq(csr.row_ptr, [0])
    }
    Err(_) => fail("empty matrix must be accepted")
  }
}

///|
test "from_dense_checked accepts consistently empty rows" {
  let matrix : Array[Array[Double]] = [[], [], []]
  from_dense_checked_assert_matches(matrix)
  match @core.from_dense_checked(matrix, 0.0) {
    Ok(csr) => {
      assert_eq(csr.values.length(), 0)
      assert_eq(csr.col_indices.length(), 0)
      assert_eq(csr.row_ptr, [0, 0, 0, 0])
    }
    Err(_) => fail("consistently empty rows must be accepted")
  }
}

///|
test "from_dense_checked matches from_dense for rectangular matrices" {
  let matrix : Array[Array[Double]] = [
    [1.0, 0.0, 2.0],
    [0.0, 3.0, 0.0],
  ]
  from_dense_checked_assert_matches(matrix)
  match @core.from_dense_checked(matrix, 0.0) {
    Ok(csr) => {
      assert_eq(csr.values, [1.0, 2.0, 3.0])
      assert_eq(csr.col_indices, [0, 2, 1])
      assert_eq(csr.row_ptr, [0, 2, 3])
    }
    Err(_) => fail("rectangular matrix must be accepted")
  }
}

///|
test "from_dense keeps its existing unchecked ragged behavior" {
  let matrix : Array[Array[Double]] = [[1.0, 2.0], [3.0]]
  let csr = @core.from_dense(matrix, 0.0)
  assert_eq(csr.values, [1.0, 2.0, 3.0])
  assert_eq(csr.col_indices, [0, 1, 0])
  assert_eq(csr.row_ptr, [0, 2, 3])
}
