///|
fn spgemm_simd_test_matrix(seed : Int32) -> @core.SparseMatrix[Double] {
  let dense : Array[Array[Double]] = []
  for row = 0; row < 10; row = row + 1 {
    let values : Array[Double] = []
    for col = 0; col < 10; col = col + 1 {
      let raw = (row * 17 + col * 13 + seed) % 19
      values.push((raw - 9).to_double() / 7.0 + 0.25)
    }
    dense.push(values)
  }
  @core.from_dense(dense, 0.0)
}

///|
fn spgemm_simd_assert_matches(
  actual : @core.SparseMatrix[Double],
  expected : @core.SparseMatrix[Double],
) -> Unit raise {
  assert_eq(actual.row_ptr, expected.row_ptr)
  assert_eq(actual.col_indices, expected.col_indices)
  assert_eq(actual.values.length(), expected.values.length())
  for i = 0; i < actual.values.length(); i = i + 1 {
    assert_true((actual.values[i] - expected.values[i]).abs() < 1.0e-12)
  }
}

///|
test "spgemm simd matches scalar on a 10x10 nonzero matrix" {
  let a = spgemm_simd_test_matrix(3)
  let b = spgemm_simd_test_matrix(11)
  let scalar = @ops.matmul(a, b).unwrap()
  let simd = @ops.spgemm_simd(a, b).unwrap()

  spgemm_simd_assert_matches(simd, scalar)
  assert_eq(simd.row_ptr.length(), 11)
}

///|
test "spgemm simd matches scalar with odd B row tails" {
  let a = @core.from_dense(
    [
      [1.0, 2.0, 0.0, 0.0],
      [0.0, 3.0, 1.0, 0.0],
      [2.0, 0.0, 0.0, 4.0],
      [0.0, 0.0, 5.0, 6.0],
    ],
    0.0,
  )
  let b = @core.from_dense(
    [
      [1.0, 0.0, 2.0, 0.0, 3.0],
      [0.0, 4.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 5.0, 6.0, 0.0],
      [7.0, 0.0, 0.0, 0.0, 8.0],
    ],
    0.0,
  )

  spgemm_simd_assert_matches(
    @ops.spgemm_simd(a, b).unwrap(),
    @ops.matmul(a, b).unwrap(),
  )
}

///|
test "spgemm simd rejects incompatible inner dimensions" {
  let a = @core.from_dense([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], 0.0)
  let b = @core.from_dense([[1.0, 2.0], [3.0, 4.0]], 0.0)

  match @ops.spgemm_simd(a, b) {
    Ok(_) => fail("incompatible dimensions should be rejected")
    Err(@core.DimensionMismatch) => ()
    Err(_) => fail("unexpected sparse error")
  }
}
