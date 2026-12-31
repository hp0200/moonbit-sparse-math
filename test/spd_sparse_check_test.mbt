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
  @core.SparseMatrix::{ values, col_indices, row_ptr, cols: n, }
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
  @core.SparseMatrix::{ values, col_indices, row_ptr, cols: n, }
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

///|
test "is_positive_definite_checked classifies small SPD, non-SPD, and tolerance boundary" {
  let spd = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  match @algebra.is_positive_definite_checked(spd) {
    Ok(@algebra.PositiveDefiniteStatus::PositiveDefinite) => ()
    _ => fail("expected PositiveDefinite for small SPD")
  }
  assert_true(@algebra.is_positive_definite(spd))

  let psd = @core.from_dense([[1.0, 1.0], [1.0, 1.0]], 0.0)
  match @algebra.is_positive_definite_checked(psd) {
    Ok(@algebra.PositiveDefiniteStatus::NotPositiveDefinite) => ()
    _ => fail("expected NotPositiveDefinite for singular PSD")
  }
  assert_false(@algebra.is_positive_definite(psd))

  let near_tolerance = @core.from_dense([[1.0, 1.0], [1.0, 1.0 + 1.0e-14]], 0.0)
  match @algebra.is_positive_definite_checked(near_tolerance) {
    Ok(@algebra.PositiveDefiniteStatus::Undecidable) => ()
    _ => fail("expected Undecidable near tolerance boundary")
  }
  assert_false(@algebra.is_positive_definite(near_tolerance))

  let above_tolerance = @core.from_dense([[1.0, 1.0], [1.0, 1.0 + 1.0e-6]], 0.0)
  match @algebra.is_positive_definite_checked(above_tolerance) {
    Ok(@algebra.PositiveDefiniteStatus::PositiveDefinite) => ()
    _ => fail("expected PositiveDefinite above tolerance")
  }
  assert_true(@algebra.is_positive_definite(above_tolerance))
}

///|
test "is_positive_definite_checked covers empty, singleton, asymmetric, rectangular, and invalid inputs" {
  let empty : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 0,
  }
  match @algebra.is_positive_definite_checked(empty) {
    Ok(@algebra.PositiveDefiniteStatus::NotPositiveDefinite) => ()
    _ => fail("expected NotPositiveDefinite for empty matrix")
  }
  assert_false(@algebra.is_positive_definite(empty))

  let single = @core.from_dense([[5.0]], 0.0)
  match @algebra.is_positive_definite_checked(single) {
    Ok(@algebra.PositiveDefiniteStatus::PositiveDefinite) => ()
    _ => fail("expected PositiveDefinite for 1x1 positive matrix")
  }
  assert_true(@algebra.is_positive_definite(single))

  let single_negative = @core.from_dense([[-1.0]], 0.0)
  match @algebra.is_positive_definite_checked(single_negative) {
    Ok(@algebra.PositiveDefiniteStatus::NotPositiveDefinite) => ()
    _ => fail("expected NotPositiveDefinite for negative 1x1 matrix")
  }
  assert_false(@algebra.is_positive_definite(single_negative))

  let asymmetric = @core.from_dense([[2.0, 1.0], [0.0, 2.0]], 0.0)
  match @algebra.is_positive_definite_checked(asymmetric) {
    Ok(@algebra.PositiveDefiniteStatus::NotPositiveDefinite) => ()
    _ => fail("expected NotPositiveDefinite for asymmetric matrix")
  }
  assert_false(@algebra.is_positive_definite(asymmetric))

  let rectangular = @core.from_dense([[2.0, 0.0, 1.0], [0.0, 2.0, 0.0]], 0.0)
  match @algebra.is_positive_definite_checked(rectangular) {
    Ok(@algebra.PositiveDefiniteStatus::NotPositiveDefinite) => ()
    _ => fail("expected NotPositiveDefinite for rectangular matrix")
  }
  assert_false(@algebra.is_positive_definite(rectangular))

  let non_finite = @core.from_dense([[1.0, 0.0 / 0.0], [0.0, 1.0]], 0.0)
  match @algebra.is_positive_definite_checked(non_finite) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite input")
  }
  assert_false(@algebra.is_positive_definite(non_finite))

  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  match @algebra.is_positive_definite_checked(malformed) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for malformed CSR storage")
  }
  assert_false(@algebra.is_positive_definite(malformed))
}

///|
test "is_positive_definite_checked classifies large certified, undecidable, and negative inputs" {
  let certified = spd_sparse_large_diagonal(8192, 2.0)
  match @algebra.is_positive_definite_checked(certified) {
    Ok(@algebra.PositiveDefiniteStatus::PositiveDefinite) => ()
    _ => fail("expected PositiveDefinite for large diagonally dominant matrix")
  }
  assert_true(@algebra.is_positive_definite(certified))

  let not_dominant = spd_sparse_tridiagonal(200)
  match @algebra.is_positive_definite_checked(not_dominant) {
    Ok(@algebra.PositiveDefiniteStatus::Undecidable) => ()
    _ => fail("expected Undecidable for large non-diagonally-dominant SPD")
  }
  assert_false(@algebra.is_positive_definite(not_dominant))

  let negative = spd_sparse_large_diagonal(256, -1.0)
  match @algebra.is_positive_definite_checked(negative) {
    Ok(@algebra.PositiveDefiniteStatus::NotPositiveDefinite) => ()
    _ => fail("expected NotPositiveDefinite for large negative diagonal")
  }
  assert_false(@algebra.is_positive_definite(negative))

  let non_finite = spd_sparse_large_diagonal(256, 2.0)
  non_finite.values[10] = 0.0 / 0.0
  match @algebra.is_positive_definite_checked(non_finite) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for large non-finite input")
  }
  assert_false(@algebra.is_positive_definite(non_finite))
}
