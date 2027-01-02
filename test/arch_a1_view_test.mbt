///|
fn a1_expected_dense_spmv(
  dense : Array[Array[Double]],
  x : Array[Double],
) -> Array[Double] {
  let y = Array::make(dense.length(), 0.0)
  for row = 0; row < dense.length(); row = row + 1 {
    let mut sum = 0.0
    for col = 0; col < x.length(); col = col + 1 {
      sum = sum + dense[row][col] * x[col]
    }
    y[row] = sum
  }
  y
}

///|
fn a1_mutate_dia_zero_zero(dia : @core.DIAMatrix) -> Unit raise {
  let mut found = false
  for index = 0; index < dia.offsets.length(); index = index + 1 {
    if dia.offsets[index] == 0 {
      dia.diagonals[index][0] = dia.diagonals[index][0] + 10.0
      found = true
    }
  }
  if !found {
    fail("DIA offset 0 not found")
  }
}

///|
test "A1 SparseMatrixView seven formats are zero-copy and reflect source mutation" {
  let dense = [[2.0, 0.0, 1.0], [0.0, 3.0, 0.0], [1.0, 0.0, 4.0]]
  let x : Array[Double] = [2.0, -1.0, 3.0]
  let expected = a1_expected_dense_spmv(dense, x)
  let expected_updated = [expected[0] + 20.0, expected[1], expected[2]]
  let base_csr = @core.from_dense(dense, 0.0)
  // CSR
  let csr = @core.from_dense(dense, 0.0)
  let csr_view = @a1rt.SparseMatrixView::from_csr(csr)
  assert_true(csr_view.is_zero_copy())
  assert_true(csr_view.is_borrowed())
  assert_eq(csr_view.rows(), 3)
  assert_eq(csr_view.cols(), 3)
  match csr_view.format() {
    @a1rt.Csr => ()
    _ => fail("wrong format for CSR view")
  }
  csr_view.validate().unwrap()
  assert_eq(csr_view.logical_nnz().unwrap(), 5)
  a1_assert_close_vec(csr_view.spmv(x).unwrap(), expected, 1.0e-12, "CSR view")
  csr.values[0] = csr.values[0] + 10.0
  a1_assert_close_vec(
    csr_view.spmv(x).unwrap(),
    expected_updated,
    1.0e-12,
    "CSR view mutation",
  )
  // CSC
  let csc = @core.csr_to_csc_checked(base_csr).unwrap()
  let csc_view = @a1rt.SparseMatrixView::from_csc(csc)
  csc_view.validate().unwrap()
  assert_eq(csc_view.logical_nnz().unwrap(), 5)
  a1_assert_close_vec(csc_view.spmv(x).unwrap(), expected, 1.0e-12, "CSC view")
  csc.values[0] = csc.values[0] + 10.0
  a1_assert_close_vec(
    csc_view.spmv(x).unwrap(),
    expected_updated,
    1.0e-12,
    "CSC view mutation",
  )
  // COO
  let coo = @core.to_coo_checked(base_csr).unwrap()
  let coo_view = @a1rt.SparseMatrixView::from_coo(coo)
  coo_view.validate().unwrap()
  a1_assert_close_vec(coo_view.spmv(x).unwrap(), expected, 1.0e-12, "COO view")
  coo.values[0] = coo.values[0] + 10.0
  a1_assert_close_vec(
    coo_view.spmv(x).unwrap(),
    expected_updated,
    1.0e-12,
    "COO mutation",
  )
  // BSR
  let bsr = @core.csr_to_bsr_checked(base_csr, 2).unwrap()
  let bsr_view = @a1rt.SparseMatrixView::from_bsr(bsr)
  bsr_view.validate().unwrap()
  assert_eq(bsr_view.rows(), 3)
  assert_eq(bsr_view.logical_nnz().unwrap(), 5)
  a1_assert_close_vec(bsr_view.spmv(x).unwrap(), expected, 1.0e-12, "BSR view")
  bsr.blocks[0][0] = bsr.blocks[0][0] + 10.0
  a1_assert_close_vec(
    bsr_view.spmv(x).unwrap(),
    expected_updated,
    1.0e-12,
    "BSR mutation",
  )
  // SELL
  let sell = @core.csr_to_sell_checked(base_csr, 2).unwrap()
  let sell_view = @a1rt.SparseMatrixView::from_sell(sell)
  sell_view.validate().unwrap()
  assert_eq(sell_view.logical_nnz().unwrap(), 5)
  a1_assert_close_vec(
    sell_view.spmv(x).unwrap(),
    expected,
    1.0e-12,
    "SELL view",
  )
  sell.values[0] = sell.values[0] + 10.0
  a1_assert_close_vec(
    sell_view.spmv(x).unwrap(),
    expected_updated,
    1.0e-12,
    "SELL mutation",
  )
  // LIL
  let lil = @core.csr_to_lil_checked(base_csr).unwrap()
  let lil_view = @a1rt.SparseMatrixView::from_lil(lil)
  lil_view.validate().unwrap()
  assert_eq(lil_view.logical_nnz().unwrap(), 5)
  a1_assert_close_vec(lil_view.spmv(x).unwrap(), expected, 1.0e-12, "LIL view")
  lil.row_values[0][0] = lil.row_values[0][0] + 10.0
  a1_assert_close_vec(
    lil_view.spmv(x).unwrap(),
    expected_updated,
    1.0e-12,
    "LIL mutation",
  )
  // DIA
  let dia = @core.csr_to_dia_checked(base_csr).unwrap()
  let dia_view = @a1rt.SparseMatrixView::from_dia(dia)
  dia_view.validate().unwrap()
  assert_eq(dia_view.logical_nnz().unwrap(), 5)
  a1_assert_close_vec(dia_view.spmv(x).unwrap(), expected, 1.0e-12, "DIA view")
  a1_mutate_dia_zero_zero(dia)
  a1_assert_close_vec(
    dia_view.spmv(x).unwrap(),
    expected_updated,
    1.0e-12,
    "DIA mutation",
  )
}

///|
test "A1 SparseMatrixView lazy row slice, transpose and permutation are zero-copy" {
  let dense = [
    [1.0, 0.0, 2.0],
    [0.0, 3.0, 0.0],
    [4.0, 0.0, 5.0],
    [0.0, 6.0, 0.0],
  ]
  let csr = @core.from_dense(dense, 0.0)
  let base = @a1rt.SparseMatrixView::from_csr(csr)
  let sliced = base.row_slice(1, 3).unwrap()
  assert_true(sliced.is_zero_copy())
  assert_true(sliced.is_transformed())
  assert_eq(sliced.rows(), 2)
  assert_eq(sliced.cols(), 3)
  let x3 : Array[Double] = [2.0, -1.0, 3.0]
  let expected_slice = a1_expected_dense_spmv([dense[1], dense[2]], x3)
  a1_assert_close_vec(
    sliced.spmv(x3).unwrap(),
    expected_slice,
    1.0e-12,
    "row slice",
  )
  assert_eq(sliced.logical_nnz().unwrap(), 3)
  csr.values[csr.row_ptr[2]] = csr.values[csr.row_ptr[2]] + 1.0
  let expected_slice_updated = a1_expected_dense_spmv(
    [dense[1], [dense[2][0] + 1.0, dense[2][1], dense[2][2]]],
    x3,
  )
  a1_assert_close_vec(
    sliced.spmv(x3).unwrap(),
    expected_slice_updated,
    1.0e-12,
    "row slice mutation reflection",
  )
  // Transpose view
  let csr2 = @core.from_dense(dense, 0.0)
  let base2 = @a1rt.SparseMatrixView::from_csr(csr2)
  let transposed = base2.transpose()
  assert_true(transposed.is_transposed())
  assert_true(transposed.is_zero_copy())
  assert_eq(transposed.rows(), 3)
  assert_eq(transposed.cols(), 4)
  let x4 : Array[Double] = [1.0, 2.0, -1.0, 0.5]
  let dense_t : Array[Array[Double]] = [
    [1.0, 0.0, 4.0, 0.0],
    [0.0, 3.0, 0.0, 6.0],
    [2.0, 0.0, 5.0, 0.0],
  ]
  let expected_t = a1_expected_dense_spmv(dense_t, x4)
  a1_assert_close_vec(
    transposed.spmv(x4).unwrap(),
    expected_t,
    1.0e-12,
    "transpose",
  )
  // Slice + transpose combined
  let sliced_t = base2.row_slice(1, 4).unwrap().transpose()
  assert_eq(sliced_t.rows(), 3)
  assert_eq(sliced_t.cols(), 3)
  let dense_st : Array[Array[Double]] = [
    [0.0, 4.0, 0.0],
    [3.0, 0.0, 6.0],
    [0.0, 5.0, 0.0],
  ]
  let expected_st = a1_expected_dense_spmv(dense_st, x3)
  a1_assert_close_vec(
    sliced_t.spmv(x3).unwrap(),
    expected_st,
    1.0e-12,
    "row slice + transpose",
  )
  // Permutation view on 3x3
  let square = [[1.0, 2.0, 0.0], [0.0, 3.0, 4.0], [5.0, 0.0, 6.0]]
  let square_csr = @core.from_dense(square, 0.0)
  let square_view = @a1rt.SparseMatrixView::from_csr(square_csr)
  let row_perm : Array[Int32] = [2, 0, 1]
  let col_perm : Array[Int32] = [1, 2, 0]
  let permuted = square_view.permute(row_perm, col_perm).unwrap()
  assert_true(permuted.is_zero_copy())
  assert_eq(permuted.logical_nnz().unwrap(), 6)
  let xp : Array[Double] = [1.5, -2.0, 0.5]
  let expected_p = Array::make(3, 0.0)
  for new_row = 0; new_row < 3; new_row = new_row + 1 {
    let old_row = row_perm[new_row]
    let mut sum = 0.0
    for new_col = 0; new_col < 3; new_col = new_col + 1 {
      sum = sum + square[old_row][col_perm[new_col]] * xp[new_col]
    }
    expected_p[new_row] = sum
  }
  a1_assert_close_vec(
    permuted.spmv(xp).unwrap(),
    expected_p,
    1.0e-12,
    "permute view",
  )
  // Combined slice + permute + transpose
  let chained = square_view
    .row_slice(0, 2)
    .unwrap()
    .permute([1, 0], [2, 1, 0])
    .unwrap()
    .transpose()
  assert_eq(chained.rows(), 3)
  assert_eq(chained.cols(), 2)
  chained.validate().unwrap()
  // Invalid slice/permutation errors
  match square_view.row_slice(-1, 2) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("negative slice accepted")
  }
  match square_view.row_slice(1, 4) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("out-of-bounds slice accepted")
  }
  match square_view.permute([0, 0, 1], [0, 1, 2]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("duplicate permutation accepted")
  }
  match square_view.permute([0, 1], [0, 1, 2]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("short permutation accepted")
  }
}

///|
test "A1 SparseMatrixView workspace chunked conversion zero-copy identity and reuse" {
  let dense = [
    [1.0, 0.0, 2.0, 0.0],
    [0.0, 3.0, 0.0, 0.0],
    [4.0, 0.0, 5.0, 6.0],
    [0.0, 0.0, 0.0, 7.0],
    [0.0, 8.0, 0.0, 0.0],
  ]
  let csr = @core.from_dense(dense, 0.0)
  let workspace = @a1rt.Workspace::new()
  let base = @a1rt.SparseMatrixView::from_csr(csr)
  let identity = base.to_csr_with_workspace(workspace, chunk_rows=2).unwrap()
  assert_eq(identity.values.length(), csr.values.length())
  let x4 : Array[Double] = [1.0, 2.0, -1.0, 3.0]
  assert_eq(@core.spmv(identity, x4).unwrap(), @core.spmv(csr, x4).unwrap())
  csr.values[0] = csr.values[0] + 5.0
  let updated_after_mutation = @core.spmv(csr, x4).unwrap()
  assert_eq(@core.spmv(identity, x4).unwrap(), updated_after_mutation)
  // Transformed / sliced conversion uses workspace chunks and matches view.
  let csr2 = @core.from_dense(dense, 0.0)
  let view2 = @a1rt.SparseMatrixView::from_csr(csr2)
  let transformed = view2
    .row_slice(1, 5)
    .unwrap()
    .transpose()
    .permute([2, 0, 3, 1], [3, 1, 2, 0])
    .unwrap()
  assert_eq(transformed.rows(), 4)
  assert_eq(transformed.cols(), 4)
  let x_t : Array[Double] = [0.5, -1.5, 2.0, 1.0]
  let expected = transformed.spmv(x_t).unwrap()
  let converted = transformed
    .to_csr_with_workspace(workspace, chunk_rows=2)
    .unwrap()
  assert_eq(converted.cols, 4)
  assert_eq(converted.row_ptr.length(), 5)
  assert_eq(converted.values.length(), transformed.logical_nnz().unwrap())
  a1_assert_close_vec(
    @core.spmv(converted, x_t).unwrap(),
    expected,
    1.0e-12,
    "chunked converted transformed view spmv",
  )
  let allocs_after_first = workspace.stats().pool.allocations
  let reuse_after_first = workspace.stats().reuse_hits
  let converted2 = transformed
    .to_csr_with_workspace(workspace, chunk_rows=2)
    .unwrap()
  assert_eq(converted2.values.length(), converted.values.length())
  let stats_second = workspace.stats()
  assert_eq(stats_second.pool.allocations, allocs_after_first)
  assert_true(stats_second.reuse_hits > reuse_after_first)
  // Format conversion from non-CSR (LIL) also matches and returns new arrays.
  let lil = @core.csr_to_lil_checked(csr2).unwrap()
  let lil_view = @a1rt.SparseMatrixView::from_lil(lil)
  let lil_csr = lil_view.to_csr_with_workspace(workspace, chunk_rows=3).unwrap()
  a1_assert_close_vec(
    @core.spmv(lil_csr, x4).unwrap(),
    @core.spmv(csr2, x4).unwrap(),
    1.0e-12,
    "LIL chunked conversion",
  )
  match transformed.to_csr_with_workspace(workspace, chunk_rows=0) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("zero chunk_rows accepted")
  }
  // Rectangular, zero-column and empty views
  let rect_dense = [[1.0, 2.0, 3.0], [0.0, 4.0, 0.0]]
  let rect_csr = @core.from_dense(rect_dense, 0.0)
  let rect_view = @a1rt.SparseMatrixView::from_csr(rect_csr)
  let rect_t = rect_view.transpose()
  assert_eq(rect_t.rows(), 3)
  assert_eq(rect_t.cols(), 2)
  let rect_converted = rect_t
    .to_csr_with_workspace(workspace, chunk_rows=1)
    .unwrap()
  assert_eq(rect_converted.cols, 2)
  let xr : Array[Double] = [2.0, -1.0]
  a1_assert_close_vec(
    @core.spmv(rect_converted, xr).unwrap(),
    rect_t.spmv(xr).unwrap(),
    1.0e-12,
    "rect transpose conversion",
  )
  let zero_col : Array[Array[Double]] = [[], []]
  let zero_col_csr = @core.from_dense(zero_col, 0.0)
  let zero_view = @a1rt.SparseMatrixView::from_csr(zero_col_csr)
  assert_eq(zero_view.rows(), 2)
  assert_eq(zero_view.cols(), 0)
  assert_eq(zero_view.spmv([]).unwrap(), [0.0, 0.0])
  let zero_csr = zero_view
    .to_csr_with_workspace(workspace, chunk_rows=1)
    .unwrap()
  assert_eq(zero_csr.cols, 0)
  assert_eq(zero_csr.row_ptr, [0, 0, 0])
  let empty_dense : Array[Array[Double]] = []
  let empty_csr = @core.from_dense(empty_dense, 0.0)
  let empty_view = @a1rt.SparseMatrixView::from_csr(empty_csr)
  assert_eq(empty_view.rows(), 0)
  assert_eq(empty_view.cols(), 0)
  assert_eq(empty_view.spmv([]).unwrap(), [])
  let empty_result = empty_view.to_csr_with_workspace(workspace).unwrap()
  assert_eq(empty_result.row_ptr, [0])
}

///|
test "A1 SparseMatrixView rejects malformed, out-of-range and non-finite inputs" {
  // Malformed CSR
  let bad_csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [0],
    row_ptr: [0, 2],
    cols: 2,
  }
  let bad_csr_view = @a1rt.SparseMatrixView::from_csr(bad_csr)
  match bad_csr_view.validate() {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("malformed CSR view validated")
  }
  match bad_csr_view.spmv([1.0, 2.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("malformed CSR view spmv accepted")
  }
  // Non-finite CSR
  let nan_csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [0.0 / 0.0],
    col_indices: [0],
    row_ptr: [0, 1],
    cols: 1,
  }
  let nan_view = @a1rt.SparseMatrixView::from_csr(nan_csr)
  match nan_view.validate() {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("non-finite CSR view validated")
  }
  // Malformed CSC
  let bad_csc : @core.CscMatrix[Double] = @core.CscMatrix::{
    values: [1.0],
    row_indices: [0],
    col_ptr: [0],
    rows: 1,
    cols: 1,
  }
  match @a1rt.SparseMatrixView::from_csc(bad_csc).validate() {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("malformed CSC view validated")
  }
  // COO out of range and non-finite
  let bad_coo : @core.CooMatrix[Double] = @core.CooMatrix::{
    values: [1.0],
    row_indices: [2],
    col_indices: [0],
    rows: 2,
    cols: 2,
  }
  match @a1rt.SparseMatrixView::from_coo(bad_coo).validate() {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("out-of-range COO view validated")
  }
  let nan_coo : @core.CooMatrix[Double] = @core.CooMatrix::{
    values: [0.0 / 0.0],
    row_indices: [0],
    col_indices: [0],
    rows: 1,
    cols: 1,
  }
  match @a1rt.SparseMatrixView::from_coo(nan_coo).validate() {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("non-finite COO view validated")
  }
  // Malformed BSR
  let bad_bsr : @core.BSRMatrix = @core.BSRMatrix::{
    block_size: 2,
    block_row_ptr: [0, 1],
    block_col_indices: [0],
    blocks: [[1.0]],
    cols: 2,
  }
  match @a1rt.SparseMatrixView::from_bsr(bad_bsr).validate() {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("undersized BSR block validated")
  }
  let zero_bsr : @core.BSRMatrix = @core.BSRMatrix::{
    block_size: 0,
    block_row_ptr: [0],
    block_col_indices: [],
    blocks: [],
    cols: 2,
  }
  match @a1rt.SparseMatrixView::from_bsr(zero_bsr).validate() {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("zero block size BSR validated")
  }
  // Malformed SELL
  let bad_sell : @core.SellMatrix = @core.SellMatrix::{
    values: [1.0],
    col_indices: [0],
    slice_lengths: [1],
    slice_offsets: [0, 1],
    row_lengths: [1, 1],
    row_permutation: [0],
    inverse_permutation: [0],
    rows: 1,
    cols: 1,
    sigma: 1,
  }
  match @a1rt.SparseMatrixView::from_sell(bad_sell).validate() {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("mismatched SELL row lengths validated")
  }
  // Malformed LIL
  let bad_lil : @core.LILMatrix = @core.LILMatrix::{
    rows: 1,
    cols: 2,
    row_col_indices: [[0, 1]],
    row_values: [[1.0]],
  }
  match @a1rt.SparseMatrixView::from_lil(bad_lil).validate() {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("mismatched LIL row arrays validated")
  }
  // Malformed DIA duplicate offsets / bad length / non-finite
  let dup_dia : @core.DIAMatrix = @core.DIAMatrix::{
    rows: 2,
    cols: 2,
    offsets: [0, 0],
    diagonals: [[1.0, 2.0], [3.0, 4.0]],
  }
  match @a1rt.SparseMatrixView::from_dia(dup_dia).validate() {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("duplicate DIA offsets validated")
  }
  let short_dia : @core.DIAMatrix = @core.DIAMatrix::{
    rows: 2,
    cols: 2,
    offsets: [0],
    diagonals: [[1.0]],
  }
  match @a1rt.SparseMatrixView::from_dia(short_dia).validate() {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("short DIA diagonal validated")
  }
  let nan_dia : @core.DIAMatrix = @core.DIAMatrix::{
    rows: 1,
    cols: 1,
    offsets: [0],
    diagonals: [[0.0 / 0.0]],
  }
  match @a1rt.SparseMatrixView::from_dia(nan_dia).validate() {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("non-finite DIA validated")
  }
  // Valid view input checks
  let ok_csr = @core.from_dense([[2.0, 1.0], [0.0, 3.0]], 0.0)
  let ok_view = @a1rt.SparseMatrixView::from_csr(ok_csr)
  match ok_view.spmv([1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("wrong x length accepted")
  }
  match ok_view.spmv([1.0, 0.0 / 0.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("non-finite x accepted")
  }
  assert_true(ok_view.is_zero_copy())
  assert_true(ok_view.is_borrowed())
  assert_true(!ok_view.is_transformed())
}

///|
test "A1 SparseMatrixView fixed-seed random formats and transforms match CSR" {
  let mut state = 123456789L
  let rows = 11
  let cols = 7
  let x = Array::make(cols, 0.0)
  for col = 0; col < cols; col = col + 1 {
    state = (state * 1103515245L + 12345L) & 0x7FFF_FFFFL
    x[col] = ((state % 17L).to_int().to_double() - 8.0) * 0.25
  }
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  for row = 0; row < rows; row = row + 1 {
    for col = 0; col < cols; col = col + 1 {
      state = (state * 1103515245L + 12345L) & 0x7FFF_FFFFL
      if state % 5L == 0L {
        col_indices.push(col)
        values.push(((state % 13L).to_int().to_double() - 6.0) * 0.5)
      }
    }
    row_ptr.push(values.length())
  }
  let csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values,
    col_indices,
    row_ptr,
    cols,
  }
  @a1rt.runtime_validate_csr(csr).unwrap()
  let expected = @a1rt.adapter_spmv_csr(csr, x).unwrap()
  let csc = @core.csr_to_csc_checked(csr).unwrap()
  let coo = @core.to_coo_checked(csr).unwrap()
  let bsr = @core.csr_to_bsr_checked(csr, 2).unwrap()
  let sell = @core.csr_to_sell_checked(csr, 2).unwrap()
  let lil = @core.csr_to_lil_checked(csr).unwrap()
  let dia = @core.csr_to_dia_checked(csr).unwrap()
  let views = [
    @a1rt.SparseMatrixView::from_csr(csr),
    @a1rt.SparseMatrixView::from_csc(csc),
    @a1rt.SparseMatrixView::from_coo(coo),
    @a1rt.SparseMatrixView::from_bsr(bsr),
    @a1rt.SparseMatrixView::from_sell(sell),
    @a1rt.SparseMatrixView::from_lil(lil),
    @a1rt.SparseMatrixView::from_dia(dia),
  ]
  for view in views {
    view.validate().unwrap()
    assert_true(view.is_zero_copy())
    let y = view.spmv(x).unwrap()
    a1_assert_close_vec(y, expected, 1.0e-10, "random format spmv")
  }
  let base = @a1rt.SparseMatrixView::from_csr(csr)
  let workspace = @a1rt.Workspace::new()
  let slice = base.row_slice(2, 9).unwrap()
  let slice_expected = Array::make(7, 0.0)
  for row = 0; row < 7; row = row + 1 {
    slice_expected[row] = expected[row + 2]
  }
  a1_assert_close_vec(
    slice.spmv(x).unwrap(),
    slice_expected,
    1.0e-10,
    "random row slice",
  )
  let transposed = base.transpose()
  let xt = Array::make(rows, 0.0)
  for index = 0; index < rows; index = index + 1 {
    xt[index] = (index % 5).to_double() - 2.0
  }
  let transposed_y = transposed.spmv(xt).unwrap()
  for col = 0; col < cols; col = col + 1 {
    let mut sum = 0.0
    for row = 0; row < rows; row = row + 1 {
      let mut value = 0.0
      for pos = csr.row_ptr[row]; pos < csr.row_ptr[row + 1]; pos = pos + 1 {
        if csr.col_indices[pos] == col {
          value = value + csr.values[pos]
        }
      }
      sum = sum + value * xt[row]
    }
    assert_true((transposed_y[col] - sum).abs() < 1.0e-10)
  }
  let row_perm = Array::make(rows, 0)
  let col_perm = Array::make(cols, 0)
  for index = 0; index < rows; index = index + 1 {
    row_perm[index] = rows - 1 - index
  }
  for index = 0; index < cols; index = index + 1 {
    col_perm[index] = cols - 1 - index
  }
  let permuted = base.permute(row_perm, col_perm).unwrap()
  let converted = permuted
    .to_csr_with_workspace(workspace, chunk_rows=3)
    .unwrap()
  let permuted_y = permuted.spmv(x).unwrap()
  let converted_y = @a1rt.adapter_spmv_csr(converted, x).unwrap()
  a1_assert_close_vec(
    converted_y, permuted_y, 1.0e-10, "random permuted conversion",
  )
  permuted.validate().unwrap()
}
