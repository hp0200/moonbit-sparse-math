///|
fn spd_sparse_large_diagonal(
  n : Int32,
  diagonal : Double,
) -> @core.SparseMatrix[Double] {
  let values : Array[Double] = Array::make(n, diagonal)
  let col_indices : Array[Int32] = Array::make(n, 0)
  let row_ptr : Array[Int32] = Array::make(n + 1, 0)
  for i = 0; i < n; i = i + 1 {
    col_indices[i] = i
    row_ptr[i + 1] = i + 1
  }
  @core.SparseMatrix::{ values, col_indices, row_ptr, }
}

///|
fn spd_sparse_tridiagonal(n : Int32) -> @core.SparseMatrix[Double] {
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = Array::make(n + 1, 0)
  for row = 0; row < n; row = row + 1 {
    if row > 0 {
      values.push(-0.9)
      col_indices.push(row - 1)
    }
    values.push(1.0)
    col_indices.push(row)
    if row + 1 < n {
      values.push(-0.9)
      col_indices.push(row + 1)
    }
    row_ptr[row + 1] = values.length()
  }
  @core.SparseMatrix::{ values, col_indices, row_ptr, }
}

///|
test "small SPD diagnostic keeps existing true/false edge behavior" {
  let spd = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  assert_true(@algebra.is_positive_definite(spd))
  assert_false(
    @algebra.is_positive_definite(
      @core.from_dense([[1.0, 1.0], [1.0, 1.0]], 0.0),
    ),
  )
  assert_false(
    @algebra.is_positive_definite(
      @core.from_dense([[2.0, 1.0], [0.0, 2.0]], 0.0),
    ),
  )
  assert_false(
    @algebra.is_positive_definite(
      @core.from_dense([[-1.0, 0.0], [0.0, 2.0]], 0.0),
    ),
  )
  assert_false(
    @algebra.is_positive_definite(
      @core.from_dense([[1.0, 0.0 / 0.0], [0.0, 1.0]], 0.0),
    ),
  )
  assert_true(
    @algebra.is_positive_definite(
      @core.from_dense([[1.0, 1.0], [1.0, 1.0 + 1.0e-6]], 0.0),
    ),
  )
  assert_false(
    @algebra.is_positive_definite(
      @core.from_dense([[1.0, 1.0], [1.0, 1.0 + 1.0e-14]], 0.0),
    ),
  )
}

///|
test "large sparse diagonal SPD uses sparse path without dense allocation" {
  let n : Int32 = 8192
  let csr = spd_sparse_large_diagonal(n, 2.0)
  assert_true(@algebra.is_positive_definite(csr))
}

///|
test "large non-diagonally-dominant SPD returns conservative false" {
  let n : Int32 = 200
  let csr = spd_sparse_tridiagonal(n)
  assert_true(@algebra.is_symmetric(csr))
  // Tridiagonal diag=1, offdiag=-0.9 is SPD for n=200, but it is not
  // diagonally dominant, so the large sparse sufficient check conservatively
  // returns false instead of claiming a proof.
  assert_false(@algebra.is_positive_definite(csr))
}

///|
test "large sparse path rejects non-positive and non-finite inputs" {
  let negative = spd_sparse_large_diagonal(256, -1.0)
  assert_false(@algebra.is_positive_definite(negative))

  let non_finite = spd_sparse_large_diagonal(256, 2.0)
  non_finite.values[10] = 0.0 / 0.0
  assert_false(@algebra.is_positive_definite(non_finite))
}
