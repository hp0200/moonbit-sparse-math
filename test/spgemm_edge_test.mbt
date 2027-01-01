///|
fn spgemm_edge_assert_valid(csr : @core.SparseMatrix[Double]) -> Unit raise {
  assert_true(csr.row_ptr.length() > 0)
  assert_true(csr.values.length() == csr.col_indices.length())
  assert_eq(csr.row_ptr[0], 0)
  assert_eq(csr.row_ptr[csr.row_ptr.length() - 1], csr.values.length())
  let rows = csr.row_ptr.length() - 1
  for row = 0; row < rows; row = row + 1 {
    let start = csr.row_ptr[row]
    let end = csr.row_ptr[row + 1]
    assert_true(start >= 0 && end >= start && end <= csr.values.length())
    let mut previous_col = -1
    for pos = start; pos < end; pos = pos + 1 {
      let col = csr.col_indices[pos]
      assert_true(col > previous_col)
      assert_true(csr.values[pos] != 0.0)
      previous_col = col
    }
  }
}

///|
fn spgemm_edge_assert_close(
  actual : @core.SparseMatrix[Double],
  expected : @core.SparseMatrix[Double],
) -> Unit raise {
  assert_eq(actual.values, expected.values)
  assert_eq(actual.col_indices, expected.col_indices)
  assert_eq(actual.row_ptr, expected.row_ptr)
}

///|
test "spgemm handles empty A, empty B, and zero-nonzero matrices" {
  let b = @core.from_dense([[1.0, 2.0], [3.0, 4.0]], 0.0)
  let empty_a : Array[Array[Double]] = []
  let result_a = @ops.matmul(@core.from_dense(empty_a, 0.0), b).unwrap()
  assert_eq(result_a.row_ptr, [0])
  assert_true(result_a.values.length() == 0)
  assert_true(result_a.col_indices.length() == 0)
  spgemm_edge_assert_valid(result_a)

  let two_by_two = @core.from_dense([[1.0, 2.0], [3.0, 4.0]], 0.0)
  let zero_a = @core.from_dense([[0.0, 0.0], [0.0, 0.0]], 0.0)
  let result_zero_a = @ops.matmul(zero_a, b).unwrap()
  assert_eq(result_zero_a.row_ptr, [0, 0, 0])
  assert_true(result_zero_a.values.length() == 0)
  spgemm_edge_assert_valid(result_zero_a)

  let zero_b = @core.from_dense([[0.0, 0.0], [0.0, 0.0]], 0.0)
  let result_zero_b = @ops.matmul(two_by_two, zero_b).unwrap()
  assert_eq(result_zero_b.row_ptr, [0, 0, 0])
  assert_true(result_zero_b.values.length() == 0)
  spgemm_edge_assert_valid(result_zero_b)

  let zero_col_a : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0, 0, 0],
    cols: 0,
  }
  let empty_b_rows : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 0,
  }
  let result_zero_inner = @ops.matmul(zero_col_a, empty_b_rows).unwrap()
  assert_eq(result_zero_inner.row_ptr, [0, 0, 0])
  spgemm_edge_assert_valid(result_zero_inner)

  match @ops.matmul(two_by_two, empty_b_rows) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(_) => fail("unexpected error for incompatible empty B")
    Ok(_) => fail("incompatible empty B must be rejected")
  }
}

///|
test "spgemm preserves empty rows in the result" {
  let a = @core.from_dense(
    [[1.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 2.0, 0.0]],
    0.0,
  )
  let b = @core.from_dense([[1.0, 0.0], [0.0, 1.0], [1.0, 1.0]], 0.0)
  let result = @ops.matmul(a, b).unwrap()
  spgemm_edge_assert_valid(result)
  assert_eq(result.row_ptr, [0, 1, 1, 2])
  assert_eq(result.col_indices, [0, 1])
  assert_eq(result.values, [1.0, 2.0])
}

///|
test "spgemm merges duplicate coordinates from both operands" {
  let a : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0, 0],
    row_ptr: [0, 2, 2],
    cols: 1,
  }
  let b : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [4.0, 5.0, 6.0],
    col_indices: [0, 0, 1],
    row_ptr: [0, 3],
    cols: 2,
  }
  let result = @ops.matmul(a, b).unwrap()
  spgemm_edge_assert_valid(result)
  assert_eq(result.row_ptr, [0, 2, 2])
  assert_eq(result.col_indices, [0, 1])
  assert_eq(result.values, [27.0, 18.0])
}

///|
test "spgemm drops exact cancellation zeros" {
  let a = @core.from_dense([[1.0, 1.0]], 0.0)
  let b = @core.from_dense([[1.0], [-1.0]], 0.0)
  let result = @ops.matmul(a, b).unwrap()
  spgemm_edge_assert_valid(result)
  assert_eq(result.row_ptr, [0, 0])
  assert_true(result.values.length() == 0)
  assert_true(result.col_indices.length() == 0)
}

///|
test "spgemm preserves nonzero tiny Double values" {
  let a = @core.from_dense([[1.0]], 0.0)
  let b = @core.from_dense([[1.0e-300]], 0.0)
  let result = @ops.matmul(a, b).unwrap()
  spgemm_edge_assert_valid(result)
  assert_eq(result.row_ptr, [0, 1])
  assert_eq(result.col_indices, [0])
  assert_eq(result.values, [1.0e-300])
}

///|
test "spgemm resets touched and accumulators between consecutive calls" {
  let a_first = @core.from_dense([[1.0, 0.0]], 0.0)
  let a_second = @core.from_dense([[0.0, 1.0]], 0.0)
  let b = @core.from_dense([[2.0, 0.0], [0.0, 3.0]], 0.0)

  let first = @ops.matmul(a_first, b).unwrap()
  spgemm_edge_assert_valid(first)
  assert_eq(first.row_ptr, [0, 1])
  assert_eq(first.col_indices, [0])
  assert_eq(first.values, [2.0])

  let second = @ops.matmul(a_second, b).unwrap()
  spgemm_edge_assert_valid(second)
  assert_eq(second.row_ptr, [0, 1])
  assert_eq(second.col_indices, [1])
  assert_eq(second.values, [3.0])
  assert_true(second.col_indices != first.col_indices)
}

///|
test "spgemm normal dense result remains unchanged" {
  let a = @core.from_dense([[1.0, 2.0], [0.0, 3.0]], 0.0)
  let b = @core.from_dense([[4.0, 0.0], [5.0, 6.0]], 0.0)
  let result = @ops.matmul(a, b).unwrap()
  spgemm_edge_assert_valid(result)
  let expected = @core.from_dense([[14.0, 12.0], [15.0, 18.0]], 0.0)
  spgemm_edge_assert_close(result, expected)
}
