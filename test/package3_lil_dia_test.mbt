///|
fn pkg3_assert_matrix_close(
  actual : @core.SparseMatrix[Double],
  expected : @core.SparseMatrix[Double],
  tolerance : Double,
  label : String,
) -> Unit raise {
  assert_eq(actual.cols, expected.cols)
  assert_eq(actual.row_ptr, expected.row_ptr)
  assert_eq(actual.col_indices, expected.col_indices)
  pkg3_assert_close(actual.values, expected.values, tolerance, label)
}

///|
test "LIL conversions and SpMV match hand CSR with rectangular explicit cols" {
  let dense = [[1.0, 0.0, 2.0], [0.0, 3.0, 0.0]]
  let csr = @core.from_dense(dense, 0.0)
  let lil = match @core.csr_to_lil_checked(csr) {
    Ok(value) => value
    Err(_) => fail("csr_to_lil_checked failed on a valid rectangular matrix")
  }
  assert_eq(lil.rows, 2)
  assert_eq(lil.cols, 3)
  assert_eq(lil.row_col_indices, [[0, 2], [1]])
  assert_eq(lil.row_values, [[1.0, 2.0], [3.0]])
  let restored = match @core.lil_to_csr_checked(lil) {
    Ok(value) => value
    Err(_) => fail("lil_to_csr_checked failed on valid LIL")
  }
  pkg3_assert_matrix_close(restored, csr, 1.0e-12, "lil roundtrip")
  assert_eq(@core.to_dense(restored, 0.0), dense)
  let x = [2.0, 3.0, 4.0]
  let y = match @core.spmv_lil(lil, x) {
    Ok(value) => value
    Err(_) => fail("spmv_lil failed")
  }
  pkg3_assert_close(y, [10.0, 9.0], 1.0e-12, "lil spmv")
  pkg3_assert_close(y, @core.spmv(csr, x).unwrap(), 1.0e-12, "lil spmv vs csr")
  let method_lil = match @core.LILMatrix::from_csr_checked(csr) {
    Ok(value) => value
    Err(_) => fail("LILMatrix::from_csr_checked failed")
  }
  assert_eq(method_lil.row_col_indices, lil.row_col_indices)
  let method_restored = match @core.LILMatrix::to_csr_checked(method_lil) {
    Ok(value) => value
    Err(_) => fail("LILMatrix::to_csr_checked failed")
  }
  pkg3_assert_matrix_close(method_restored, csr, 1.0e-12, "method roundtrip")
  let method_y = match @core.LILMatrix::spmv(method_lil, x) {
    Ok(value) => value
    Err(_) => fail("LILMatrix::spmv failed")
  }
  pkg3_assert_close(method_y, y, 1.0e-12, "method spmv")
  let empty_lil = match @core.LILMatrix::empty(2, 4) {
    Ok(value) => value
    Err(_) => fail("LILMatrix::empty failed")
  }
  assert_eq(empty_lil.rows, 2)
  assert_eq(empty_lil.cols, 4)
  assert_eq(empty_lil.row_col_indices.length(), 2)
  assert_eq(empty_lil.row_values.length(), 2)
  let constructed = match
    @core.LILMatrix::new(2, 3, [[0, 2], [1]], [[1.0, 2.0], [3.0]]) {
    Ok(value) => value
    Err(_) => fail("LILMatrix::new rejected a valid LIL matrix")
  }
  pkg3_assert_matrix_close(
    @core.lil_to_csr(constructed),
    csr,
    1.0e-12,
    "constructed lil",
  )
}

///|
test "LIL handles empty, zero-column, trailing-column, duplicate and explicit-zero patterns" {
  let empty_dense : Array[Array[Double]] = []
  let empty = @core.from_dense(empty_dense, 0.0)
  let empty_lil = match @core.csr_to_lil_checked(empty) {
    Ok(value) => value
    Err(_) => fail("csr_to_lil_checked rejected the empty matrix")
  }
  assert_eq(empty_lil.rows, 0)
  assert_eq(empty_lil.cols, 0)
  assert_eq(empty_lil.row_col_indices, [])
  let empty_csr = match @core.lil_to_csr_checked(empty_lil) {
    Ok(value) => value
    Err(_) => fail("lil_to_csr_checked rejected the empty matrix")
  }
  assert_eq(empty_csr.row_ptr, [0])
  assert_eq(empty_csr.cols, 0)
  assert_eq(@core.spmv_lil(empty_lil, []).unwrap(), [])

  let zero_col_dense : Array[Array[Double]] = [[], []]
  let zero_col_csr = @core.from_dense(zero_col_dense, 0.0)
  let zero_col_lil = match @core.csr_to_lil_checked(zero_col_csr) {
    Ok(value) => value
    Err(_) => fail("csr_to_lil_checked rejected a zero-column matrix")
  }
  assert_eq(zero_col_lil.rows, 2)
  assert_eq(zero_col_lil.cols, 0)
  assert_eq(zero_col_lil.row_col_indices, [[], []])
  let zero_col_restored = match @core.lil_to_csr_checked(zero_col_lil) {
    Ok(value) => value
    Err(_) => fail("lil_to_csr_checked rejected zero-column LIL")
  }
  assert_eq(zero_col_restored.row_ptr, [0, 0, 0])
  assert_eq(zero_col_restored.cols, 0)
  assert_eq(@core.spmv_lil(zero_col_lil, []).unwrap(), [0.0, 0.0])
  match @core.spmv_lil(zero_col_lil, [1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("spmv_lil accepted a vector for a zero-column matrix")
  }

  let trailing = @core.from_dense(
    [[0.0, 0.0, 4.0, 0.0, 0.0], [0.0, 0.0, 0.0, 0.0, 0.0]],
    0.0,
  )
  let trailing_lil = match @core.csr_to_lil_checked(trailing) {
    Ok(value) => value
    Err(_) => fail("csr_to_lil_checked rejected trailing columns")
  }
  assert_eq(trailing_lil.cols, 5)
  let trailing_back = match @core.lil_to_csr_checked(trailing_lil) {
    Ok(value) => value
    Err(_) => fail("lil_to_csr_checked rejected trailing columns")
  }
  assert_eq(trailing_back.cols, 5)
  assert_eq(@core.to_dense(trailing_back, 0.0), [
    [0.0, 0.0, 4.0, 0.0, 0.0],
    [0.0, 0.0, 0.0, 0.0, 0.0],
  ])
  pkg3_assert_close(
    @core.spmv_lil(trailing_lil, [1.0, 2.0, 3.0, 4.0, 5.0]).unwrap(),
    @core.spmv(trailing, [1.0, 2.0, 3.0, 4.0, 5.0]).unwrap(),
    1.0e-12,
    "trailing lil spmv",
  )

  let duplicate_csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0, 0.0, 3.0],
    col_indices: [0, 0, 2, 2],
    row_ptr: [0, 4],
    cols: 3,
  }
  let duplicate_lil = match @core.csr_to_lil_checked(duplicate_csr) {
    Ok(value) => value
    Err(_) => fail("csr_to_lil_checked rejected duplicates/zeros")
  }
  assert_eq(duplicate_lil.row_col_indices, [[0, 0, 2, 2]])
  assert_eq(duplicate_lil.row_values, [[1.0, 2.0, 0.0, 3.0]])
  let duplicate_back = match @core.lil_to_csr_checked(duplicate_lil) {
    Ok(value) => value
    Err(_) => fail("lil_to_csr_checked rejected duplicates/zeros")
  }
  assert_eq(duplicate_back.values, duplicate_csr.values)
  assert_eq(duplicate_back.col_indices, duplicate_csr.col_indices)
  assert_eq(duplicate_back.row_ptr, duplicate_csr.row_ptr)
  pkg3_assert_close(
    @core.spmv_lil(duplicate_lil, [10.0, 20.0, 30.0]).unwrap(),
    @core.spmv(duplicate_csr, [10.0, 20.0, 30.0]).unwrap(),
    1.0e-12,
    "duplicate lil spmv",
  )
}

///|
test "LIL rejects malformed and non-finite input without panic" {
  match @core.LILMatrix::empty(-1, 2) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("LILMatrix::empty accepted negative rows")
  }
  match @core.LILMatrix::empty(2, -1) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("LILMatrix::empty accepted negative cols")
  }
  match @core.LILMatrix::new(2, 2, [[0]], [[1.0], [2.0]]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("LILMatrix::new accepted mismatched row array counts")
  }
  match @core.LILMatrix::new(1, 2, [[0, 1]], [[1.0]]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("LILMatrix::new accepted mismatched column/value lengths")
  }
  match @core.LILMatrix::new(1, 2, [[2]], [[1.0]]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("LILMatrix::new accepted an out-of-range column")
  }
  match @core.LILMatrix::new(1, 2, [[-1]], [[1.0]]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("LILMatrix::new accepted a negative column")
  }
  match @core.LILMatrix::new(1, 1, [[0]], [[0.0 / 0.0]]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("LILMatrix::new accepted NaN")
  }
  match @core.LILMatrix::new(1, 1, [[0]], [[1.0 / 0.0]]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("LILMatrix::new accepted infinity")
  }

  let malformed_csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [2],
    row_ptr: [0, 1],
    cols: 2,
  }
  match @core.csr_to_lil_checked(malformed_csr) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("csr_to_lil_checked accepted malformed CSR")
  }
  let unchecked = @core.csr_to_lil(malformed_csr)
  assert_eq(unchecked.rows, 0)
  assert_eq(unchecked.cols, 0)
  let non_finite_csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [0.0 / 0.0],
    col_indices: [0],
    row_ptr: [0, 1],
    cols: 1,
  }
  match @core.csr_to_lil_checked(non_finite_csr) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("csr_to_lil_checked accepted NaN CSR")
  }

  let bad_lil : @core.LILMatrix = @core.LILMatrix::{
    rows: 1,
    cols: 2,
    row_col_indices: [[2]],
    row_values: [[1.0]],
  }
  match @core.lil_to_csr_checked(bad_lil) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("lil_to_csr_checked accepted an out-of-range column")
  }
  match @core.spmv_lil(bad_lil, [1.0, 2.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("spmv_lil accepted malformed LIL")
  }
  assert_eq(@core.lil_to_csr(bad_lil).row_ptr, [0])
  let non_finite_lil : @core.LILMatrix = @core.LILMatrix::{
    rows: 1,
    cols: 1,
    row_col_indices: [[0]],
    row_values: [[1.0 / 0.0]],
  }
  match @core.lil_to_csr_checked(non_finite_lil) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("lil_to_csr_checked accepted infinity")
  }
  match @core.spmv_lil(non_finite_lil, [1.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("spmv_lil accepted infinity")
  }
  let valid_lil = match @core.LILMatrix::new(1, 2, [[0, 1]], [[1.0, 2.0]]) {
    Ok(value) => value
    Err(_) => fail("valid LIL construction failed")
  }
  match @core.spmv_lil(valid_lil, [1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("spmv_lil accepted a wrong-length x")
  }
  match @core.spmv_lil(valid_lil, [1.0, 0.0 / 0.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("spmv_lil accepted a NaN x")
  }
  let overflow_lil = match @core.LILMatrix::new(1, 1, [[0]], [[1.0e308]]) {
    Ok(value) => value
    Err(_) => fail("valid overflow LIL construction failed")
  }
  match @core.spmv_lil(overflow_lil, [10.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("spmv_lil accepted an overflowing product")
  }
}

///|
test "DIA conversions and SpMV match hand rectangular and non-aligned diagonals" {
  let dense = [[1.0, 2.0, 0.0, 0.0], [0.0, 3.0, 4.0, 0.0], [5.0, 0.0, 6.0, 7.0]]
  let csr = @core.from_dense(dense, 0.0)
  let dia = match @core.csr_to_dia_checked(csr) {
    Ok(value) => value
    Err(_) => fail("csr_to_dia_checked failed on hand matrix")
  }
  assert_eq(dia.rows, 3)
  assert_eq(dia.cols, 4)
  assert_eq(dia.offsets, [-2, 0, 1])
  assert_eq(dia.diagonals, [[5.0], [1.0, 3.0, 6.0], [2.0, 4.0, 7.0]])
  let restored = match @core.dia_to_csr_checked(dia) {
    Ok(value) => value
    Err(_) => fail("dia_to_csr_checked failed on hand DIA")
  }
  pkg3_assert_matrix_close(restored, csr, 1.0e-12, "dia roundtrip")
  assert_eq(@core.to_dense(restored, 0.0), dense)
  let x = [1.0, 2.0, 3.0, 4.0]
  pkg3_assert_close(
    @core.spmv_dia(dia, x).unwrap(),
    [5.0, 18.0, 51.0],
    1.0e-12,
    "dia spmv hand",
  )
  pkg3_assert_close(
    @core.spmv_dia(dia, x).unwrap(),
    @core.spmv(csr, x).unwrap(),
    1.0e-12,
    "dia spmv vs csr",
  )
  let method_dia = match @core.DIAMatrix::from_csr_checked(csr) {
    Ok(value) => value
    Err(_) => fail("DIAMatrix::from_csr_checked failed")
  }
  let method_csr = match @core.DIAMatrix::to_csr_checked(method_dia) {
    Ok(value) => value
    Err(_) => fail("DIAMatrix::to_csr_checked failed")
  }
  pkg3_assert_matrix_close(method_csr, csr, 1.0e-12, "method dia roundtrip")
  pkg3_assert_close(
    @core.DIAMatrix::spmv(method_dia, x).unwrap(),
    [5.0, 18.0, 51.0],
    1.0e-12,
    "method dia spmv",
  )
  let unsorted = match
    @core.DIAMatrix::new(3, 4, [1, -2, 0], [
      [2.0, 4.0, 7.0],
      [5.0],
      [1.0, 3.0, 6.0],
    ]) {
    Ok(value) => value
    Err(_) => fail("DIAMatrix::new rejected valid unsorted offsets")
  }
  assert_eq(@core.to_dense(@core.dia_to_csr(unsorted), 0.0), dense)
  let empty_dia = match @core.DIAMatrix::empty(3, 4) {
    Ok(value) => value
    Err(_) => fail("DIAMatrix::empty failed")
  }
  assert_eq(empty_dia.offsets, [])
  assert_eq(@core.to_dense(@core.dia_to_csr(empty_dia), 0.0), [
    [0.0, 0.0, 0.0, 0.0],
    [0.0, 0.0, 0.0, 0.0],
    [0.0, 0.0, 0.0, 0.0],
  ])

  let wide_dense = [[0.0, 0.0, 0.0, 0.0, 2.5], [-1.0, 0.0, 0.0, 0.0, 0.0]]
  let wide = @core.from_dense(wide_dense, 0.0)
  let wide_dia = match @core.csr_to_dia_checked(wide) {
    Ok(value) => value
    Err(_) => fail("csr_to_dia_checked failed on wide non-aligned matrix")
  }
  assert_eq(wide_dia.offsets, [-1, 4])
  assert_eq(wide_dia.diagonals, [[-1.0], [2.5]])
  assert_eq(@core.to_dense(@core.dia_to_csr(wide_dia), 0.0), wide_dense)
  let wide_x = [2.0, 0.0, 0.0, 0.0, 3.0]
  pkg3_assert_close(
    @core.spmv_dia(wide_dia, wide_x).unwrap(),
    [7.5, -2.0],
    1.0e-12,
    "wide dia spmv",
  )
  let tall_dia = match @core.DIAMatrix::new(5, 2, [-4, 1], [[8.0], [4.0]]) {
    Ok(value) => value
    Err(_) => fail("DIAMatrix::new failed on tall off-diagonals")
  }
  assert_eq(@core.to_dense(@core.dia_to_csr(tall_dia), 0.0), [
    [0.0, 4.0],
    [0.0, 0.0],
    [0.0, 0.0],
    [0.0, 0.0],
    [8.0, 0.0],
  ])
}

///|
test "DIA handles empty, zero-column, trailing-column, duplicate and explicit-zero patterns" {
  let empty_dense : Array[Array[Double]] = []
  let empty = @core.from_dense(empty_dense, 0.0)
  let empty_dia = match @core.csr_to_dia_checked(empty) {
    Ok(value) => value
    Err(_) => fail("csr_to_dia_checked rejected the empty matrix")
  }
  assert_eq(empty_dia.rows, 0)
  assert_eq(empty_dia.cols, 0)
  assert_eq(empty_dia.offsets, [])
  assert_eq(@core.dia_to_csr_checked(empty_dia).unwrap().row_ptr, [0])
  assert_eq(@core.spmv_dia(empty_dia, []).unwrap(), [])

  let zero_row_csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 3,
  }
  let zero_row_dia = match @core.csr_to_dia_checked(zero_row_csr) {
    Ok(value) => value
    Err(_) => fail("csr_to_dia_checked rejected a zero-row matrix")
  }
  assert_eq(zero_row_dia.rows, 0)
  assert_eq(zero_row_dia.cols, 3)
  assert_eq(zero_row_dia.offsets, [])
  assert_eq(@core.dia_to_csr_checked(zero_row_dia).unwrap().cols, 3)
  assert_eq(@core.spmv_dia(zero_row_dia, [1.0, 2.0, 3.0]).unwrap(), [])
  match @core.spmv_dia(zero_row_dia, [1.0, 2.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("spmv_dia accepted a short vector for a zero-row matrix")
  }

  let zero_col_dense : Array[Array[Double]] = [[], []]
  let zero_col_csr = @core.from_dense(zero_col_dense, 0.0)
  let zero_col_dia = match @core.csr_to_dia_checked(zero_col_csr) {
    Ok(value) => value
    Err(_) => fail("csr_to_dia_checked rejected a zero-column matrix")
  }
  assert_eq(zero_col_dia.rows, 2)
  assert_eq(zero_col_dia.cols, 0)
  assert_eq(zero_col_dia.offsets, [])
  assert_eq(@core.dia_to_csr_checked(zero_col_dia).unwrap().row_ptr, [0, 0, 0])
  assert_eq(@core.spmv_dia(zero_col_dia, []).unwrap(), [0.0, 0.0])

  let trailing = @core.from_dense(
    [[0.0, 5.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 0.0, 0.0]],
    0.0,
  )
  let trailing_dia = match @core.csr_to_dia_checked(trailing) {
    Ok(value) => value
    Err(_) => fail("csr_to_dia_checked rejected trailing columns")
  }
  assert_eq(trailing_dia.cols, 5)
  assert_eq(trailing_dia.offsets, [1])
  assert_eq(trailing_dia.diagonals, [[5.0, 0.0]])
  let trailing_back = match @core.dia_to_csr_checked(trailing_dia) {
    Ok(value) => value
    Err(_) => fail("dia_to_csr_checked rejected trailing columns")
  }
  assert_eq(trailing_back.cols, 5)
  assert_eq(trailing_back.row_ptr, [0, 1, 1])
  assert_eq(trailing_back.col_indices, [1])
  assert_eq(trailing_back.values, [5.0])
  assert_eq(@core.to_dense(trailing_back, 0.0), [
    [0.0, 5.0, 0.0, 0.0, 0.0],
    [0.0, 0.0, 0.0, 0.0, 0.0],
  ])
  pkg3_assert_close(
    @core.spmv_dia(trailing_dia, [1.0, 2.0, 3.0, 4.0, 5.0]).unwrap(),
    @core.spmv(trailing, [1.0, 2.0, 3.0, 4.0, 5.0]).unwrap(),
    1.0e-12,
    "trailing dia spmv",
  )

  let duplicate_csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0, 0.0, 3.0, 0.0],
    col_indices: [0, 0, 2, 2, 1],
    row_ptr: [0, 5],
    cols: 3,
  }
  let duplicate_dia = match @core.csr_to_dia_checked(duplicate_csr) {
    Ok(value) => value
    Err(_) => fail("csr_to_dia_checked rejected duplicate entries")
  }
  assert_eq(duplicate_dia.offsets, [0, 2])
  assert_eq(duplicate_dia.diagonals, [[3.0], [3.0]])
  let duplicate_back = match @core.dia_to_csr_checked(duplicate_dia) {
    Ok(value) => value
    Err(_) => fail("dia_to_csr_checked failed on merged duplicates")
  }
  assert_eq(duplicate_back.cols, 3)
  assert_eq(duplicate_back.row_ptr, [0, 2])
  assert_eq(duplicate_back.col_indices, [0, 2])
  assert_eq(duplicate_back.values, [3.0, 3.0])
  pkg3_assert_close(
    @core.spmv_dia(duplicate_dia, [1.0, 2.0, 3.0]).unwrap(),
    [12.0],
    1.0e-12,
    "duplicate dia spmv",
  )

  let cancel_csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, -1.0],
    col_indices: [0, 0],
    row_ptr: [0, 2],
    cols: 1,
  }
  let cancel_dia = match @core.csr_to_dia_checked(cancel_csr) {
    Ok(value) => value
    Err(_) => fail("csr_to_dia_checked failed on cancelling duplicates")
  }
  assert_eq(cancel_dia.offsets, [])
  assert_eq(cancel_dia.diagonals, [])
  let cancel_back = match @core.dia_to_csr_checked(cancel_dia) {
    Ok(value) => value
    Err(_) => fail("dia_to_csr_checked failed on empty DIA")
  }
  assert_eq(cancel_back.row_ptr, [0, 0])
  assert_eq(cancel_back.cols, 1)
}

///|
test "DIA rejects malformed offsets, duplicates, non-finite values and bad dimensions" {
  match @core.DIAMatrix::new(2, 2, [0, 0], [[1.0, 2.0], [3.0, 4.0]]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("DIAMatrix::new accepted duplicate offsets")
  }
  match @core.DIAMatrix::new(2, 2, [2], [[1.0]]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("DIAMatrix::new accepted an out-of-range positive offset")
  }
  match @core.DIAMatrix::new(2, 2, [-2], [[1.0]]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("DIAMatrix::new accepted an out-of-range negative offset")
  }
  match @core.DIAMatrix::new(0, 3, [0], [[]]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("DIAMatrix::new accepted a diagonal in a zero-row matrix")
  }
  match @core.DIAMatrix::new(2, 2, [0], [[1.0]]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("DIAMatrix::new accepted a short diagonal")
  }
  match @core.DIAMatrix::new(2, 2, [1], [[1.0, 2.0]]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("DIAMatrix::new accepted a long off-diagonal")
  }
  match @core.DIAMatrix::new(2, 2, [0], []) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("DIAMatrix::new accepted mismatched offset/diagonal counts")
  }
  match @core.DIAMatrix::new(-1, 2, [], []) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("DIAMatrix::new accepted negative rows")
  }
  match @core.DIAMatrix::new(1, 1, [0], [[0.0 / 0.0]]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("DIAMatrix::new accepted NaN")
  }
  match @core.DIAMatrix::new(1, 1, [0], [[1.0 / 0.0]]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("DIAMatrix::new accepted infinity")
  }
  match @core.DIAMatrix::empty(-1, 2) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("DIAMatrix::empty accepted negative rows")
  }

  let malformed_csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [2],
    row_ptr: [0, 1],
    cols: 2,
  }
  match @core.csr_to_dia_checked(malformed_csr) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("csr_to_dia_checked accepted malformed CSR")
  }
  let unchecked = @core.csr_to_dia(malformed_csr)
  assert_eq(unchecked.rows, 0)
  assert_eq(unchecked.cols, 0)
  let non_finite_csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [0.0 / 0.0],
    col_indices: [0],
    row_ptr: [0, 1],
    cols: 1,
  }
  match @core.csr_to_dia_checked(non_finite_csr) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("csr_to_dia_checked accepted NaN")
  }
  let overflow_csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0e308, 1.0e308],
    col_indices: [0, 0],
    row_ptr: [0, 2],
    cols: 1,
  }
  match @core.csr_to_dia_checked(overflow_csr) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("csr_to_dia_checked accepted overflowing duplicate sum")
  }
  let bad_dia : @core.DIAMatrix = @core.DIAMatrix::{
    rows: 2,
    cols: 2,
    offsets: [0, 0],
    diagonals: [[1.0, 2.0], [3.0, 4.0]],
  }
  match @core.dia_to_csr_checked(bad_dia) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("dia_to_csr_checked accepted duplicate offsets")
  }
  assert_eq(@core.dia_to_csr(bad_dia).row_ptr, [0])
  let non_finite_dia : @core.DIAMatrix = @core.DIAMatrix::{
    rows: 1,
    cols: 1,
    offsets: [0],
    diagonals: [[1.0 / 0.0]],
  }
  match @core.dia_to_csr_checked(non_finite_dia) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("dia_to_csr_checked accepted infinity")
  }
  match @core.spmv_dia(non_finite_dia, [1.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("spmv_dia accepted infinity")
  }
  let valid_dia = match @core.DIAMatrix::new(2, 2, [0], [[1.0, 2.0]]) {
    Ok(value) => value
    Err(_) => fail("valid DIA construction failed")
  }
  match @core.spmv_dia(valid_dia, [1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("spmv_dia accepted a wrong-length x")
  }
  match @core.spmv_dia(valid_dia, [1.0, 0.0 / 0.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("spmv_dia accepted a NaN x")
  }
  let overflow_dia = match @core.DIAMatrix::new(1, 1, [0], [[1.0e308]]) {
    Ok(value) => value
    Err(_) => fail("valid overflow DIA construction failed")
  }
  match @core.spmv_dia(overflow_dia, [10.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("spmv_dia accepted an overflowing product")
  }
}

///|
test "LIL and DIA match CSR on fixed-seed random rectangular matrices" {
  let shapes : Array[(Int32, Int32)] = [(4, 5), (3, 7), (5, 2), (2, 6), (6, 3)]
  let mut state = 31415
  for shape in shapes {
    let rows = shape.0
    let cols = shape.1
    let dense : Array[Array[Double]] = []
    for _row = 0; _row < rows; _row = _row + 1 {
      dense.push(Array::make(cols, 0.0))
    }
    for row = 0; row < rows; row = row + 1 {
      for col = 0; col < cols; col = col + 1 {
        state = (state * 1103 + 12345) % 32768
        if state % 4 == 0 {
          dense[row][col] = (state % 9 - 4).to_double() / 3.0
          if dense[row][col] == 0.0 {
            dense[row][col] = 1.5
          }
        }
      }
    }
    let csr = @core.from_dense(dense, 0.0)
    let x : Array[Double] = []
    for col = 0; col < cols; col = col + 1 {
      x.push((col + 1).to_double() * 0.5)
    }
    let expected = @core.spmv(csr, x).unwrap()
    let lil = match @core.csr_to_lil_checked(csr) {
      Ok(value) => value
      Err(_) => fail("random csr_to_lil_checked failed")
    }
    let lil_csr = match @core.lil_to_csr_checked(lil) {
      Ok(value) => value
      Err(_) => fail("random lil_to_csr_checked failed")
    }
    assert_eq(@core.to_dense(lil_csr, 0.0), dense)
    pkg3_assert_close(
      @core.spmv_lil(lil, x).unwrap(),
      expected,
      1.0e-10,
      "random lil spmv",
    )
    let dia = match @core.csr_to_dia_checked(csr) {
      Ok(value) => value
      Err(_) => fail("random csr_to_dia_checked failed")
    }
    let dia_csr = match @core.dia_to_csr_checked(dia) {
      Ok(value) => value
      Err(_) => fail("random dia_to_csr_checked failed")
    }
    assert_eq(@core.to_dense(dia_csr, 0.0), dense)
    pkg3_assert_close(
      @core.spmv_dia(dia, x).unwrap(),
      expected,
      1.0e-10,
      "random dia spmv",
    )
    for value in dia_csr.values {
      assert_true(value != 0.0)
    }
  }
}

///|
test "root facade reexports package3 ordering and storage and graph APIs" {
  let matrix = @core.from_dense([[1.0, 0.0, 2.0], [0.0, 3.0, 0.0]], 0.0)
  let lil : @root.LILMatrix = match @root.csr_to_lil_checked(matrix) {
    Ok(value) => value
    Err(_) => fail("root csr_to_lil_checked failed")
  }
  assert_eq(lil.rows, 2)
  assert_eq(lil.cols, 3)
  let lil_csr = match @root.lil_to_csr_checked(lil) {
    Ok(value) => value
    Err(_) => fail("root lil_to_csr_checked failed")
  }
  assert_eq(@root.to_dense(lil_csr, 0.0), @root.to_dense(matrix, 0.0))
  pkg3_assert_close(
    @root.spmv_lil(lil, [1.0, 2.0, 3.0]).unwrap(),
    [7.0, 6.0],
    1.0e-12,
    "root lil spmv",
  )
  let dia : @root.DIAMatrix = match @root.csr_to_dia_checked(matrix) {
    Ok(value) => value
    Err(_) => fail("root csr_to_dia_checked failed")
  }
  assert_eq(dia.rows, 2)
  assert_eq(dia.cols, 3)
  let dia_csr = match @root.dia_to_csr_checked(dia) {
    Ok(value) => value
    Err(_) => fail("root dia_to_csr_checked failed")
  }
  assert_eq(@root.to_dense(dia_csr, 0.0), @root.to_dense(matrix, 0.0))
  pkg3_assert_close(
    @root.spmv_dia(dia, [1.0, 2.0, 3.0]).unwrap(),
    [7.0, 6.0],
    1.0e-12,
    "root dia spmv",
  )

  let star = @core.from_dense(
    [[1.0, 1.0, 1.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]],
    0.0,
  )
  let options : @root.PageRankOptions = @root.PageRankOptions::new(
    0.5, 1.0e-12, 200,
  )
  let report : @root.PageRankReport = @root.pagerank_with_report(
    star,
    [],
    options,
  )
  assert_true(report.converged)
  let ranks = match @root.pagerank(star, 0.5, 1.0e-12, 200) {
    Ok(value) => value
    Err(_) => fail("root pagerank failed")
  }
  pkg3_assert_close(ranks, report.ranks, 1.0e-12, "root pagerank")
  let checked = match @root.pagerank_checked(star, [], options) {
    Ok(value) => value
    Err(_) => fail("root pagerank_checked failed")
  }
  assert_true(checked.converged)
  let initial_report = match
    @root.pagerank_with_initial(star, [], 0.5, 1.0e-12, 200) {
    Ok(value) => value
    Err(_) => fail("root pagerank_with_initial failed")
  }
  assert_true(initial_report.converged)

  let bool_a = @core.from_dense([[true, false], [false, true]], false)
  let bool_b = @core.from_dense([[true, true], [true, false]], false)
  let bool_result = match @root.bool_spgemm(bool_a, bool_b) {
    Ok(value) => value
    Err(_) => fail("root bool_spgemm failed")
  }
  assert_eq(bool_result.values.length(), 3)
  let minplus_a = pkg3_minplus_csr_from_dense([[1.0, 1.0 / 0.0]], 2)
  let minplus_b = pkg3_minplus_csr_from_dense([[1.0], [2.0]], 1)
  let minplus_result = match @root.minplus_spgemm(minplus_a, minplus_b) {
    Ok(value) => value
    Err(_) => fail("root minplus_spgemm failed")
  }
  assert_eq(minplus_result.values, [2.0])
}
