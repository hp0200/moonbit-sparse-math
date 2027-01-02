///|
/// Matrix storage formats supported by zero-copy / lazy `SparseMatrixView`.
pub(all) enum MatrixStorageFormat {
  Csr
  Csc
  Coo
  Bsr
  Sell
  Lil
  Dia
}

///|
/// Borrowed source storage carried by a view.  Views never copy these arrays
/// when constructed or transformed; transformations only update lightweight
/// index mappings.
pub(all) enum ViewStorage {
  CsrStorage(@core.SparseMatrix[Double])
  CscStorage(@core.CscMatrix[Double])
  CooStorage(@core.CooMatrix[Double])
  BsrStorage(@core.BSRMatrix)
  SellStorage(@core.SellMatrix)
  LilStorage(@core.LILMatrix)
  DiaStorage(@core.DIAMatrix)
}

///|
/// Borrowed zero-copy/lazy view over a sparse matrix storage format.
///
/// Ownership / lifetime contract:
/// - The view borrows the source format struct and its arrays.  The caller
///   must keep the source alive and must not mutate its structural arrays
///   while the view is in use (single-threaded contract).
/// - Constructors perform no matrix-data copy (`is_zero_copy() == true` and
///   `is_borrowed() == true`).  Row slices, transposition and row/column
///   permutations share the same source arrays and only allocate small index
///   maps when a non-identity mapping is required.
/// - `validate` / `spmv` / materialization reject malformed storage or
///   out-of-range indices with `DimensionMismatch` and non-finite stored
///   values with `NumericalBreakdown`.
/// - Mapping composition order is: base storage -> current row/column maps ->
///   transpose toggle -> subsequent slices/permutations.  All transformations
///   are lazy; no matrix entries are copied until `to_csr_with_workspace`.
pub struct SparseMatrixView {
  format : MatrixStorageFormat
  storage : ViewStorage
  base_rows : Int32
  base_cols : Int32
  logical_rows : Int32
  logical_cols : Int32
  transposed : Bool
  primary_kind : Int32
  primary_start : Int32
  primary_forward : Array[Int32]
  primary_inverse : Array[Int32]
  primary_target_len : Int32
  secondary_kind : Int32
  secondary_start : Int32
  secondary_forward : Array[Int32]
  secondary_inverse : Array[Int32]
  secondary_target_len : Int32
}

///|
fn view_bsr_effective_rows(bsr : @core.BSRMatrix) -> Int32 {
  if bsr.block_size <= 0 || bsr.block_row_ptr.length() == 0 {
    return 0
  }
  let block_size = bsr.block_size
  let block_area = block_size * block_size
  let block_rows = bsr.block_row_ptr.length() - 1
  let padded_rows = block_rows * block_size
  if padded_rows < 0 {
    return 0
  }
  let mut last_nonempty_row = -1
  for block_row = 0; block_row < block_rows; block_row = block_row + 1 {
    let start = bsr.block_row_ptr[block_row]
    let end = bsr.block_row_ptr[block_row + 1]
    if start < 0 || end < start || end > bsr.blocks.length() {
      return 0
    }
    for block_position = start
        block_position < end
        block_position = block_position + 1 {
      if block_position >= bsr.blocks.length() ||
        block_position >= bsr.block_col_indices.length() {
        return 0
      }
      let block = bsr.blocks[block_position]
      if block.length() < block_area {
        return 0
      }
      if block_col_has_nonzero(
          block,
          block_size,
          block_row * block_size,
          padded_rows,
        ) {
        let mut highest = block_row * block_size
        for local_row = 0; local_row < block_size; local_row = local_row + 1 {
          let mut row_nonzero = false
          for local_col = 0; local_col < block_size; local_col = local_col + 1 {
            if block[local_row * block_size + local_col] != 0.0 {
              row_nonzero = true
            }
          }
          if row_nonzero && block_row * block_size + local_row > highest {
            highest = block_row * block_size + local_row
          }
        }
        if highest > last_nonempty_row {
          last_nonempty_row = highest
        }
      }
    }
  }
  if last_nonempty_row >= 0 && last_nonempty_row + 1 < padded_rows {
    last_nonempty_row + 1
  } else {
    padded_rows
  }
}

///|
fn block_col_has_nonzero(
  block : Array[Double],
  block_size : Int32,
  first_row : Int32,
  padded_rows : Int32,
) -> Bool {
  let area = block_size * block_size
  for local_row = 0; local_row < block_size; local_row = local_row + 1 {
    if first_row + local_row < padded_rows {
      for local_col = 0; local_col < block_size; local_col = local_col + 1 {
        if block[local_row * block_size + local_col] != 0.0 {
          return true
        }
      }
    }
  }
  let _ = area
  false
}

///|
fn view_from_storage(
  format : MatrixStorageFormat,
  storage : ViewStorage,
  rows : Int32,
  cols : Int32,
) -> SparseMatrixView {
  SparseMatrixView::{
    format,
    storage,
    base_rows: rows,
    base_cols: cols,
    logical_rows: rows,
    logical_cols: cols,
    transposed: false,
    primary_kind: 0,
    primary_start: 0,
    primary_forward: [],
    primary_inverse: [],
    primary_target_len: rows,
    secondary_kind: 0,
    secondary_start: 0,
    secondary_forward: [],
    secondary_inverse: [],
    secondary_target_len: cols,
  }
}

///|
/// Zero-copy borrowed view over CSR storage.
pub fn SparseMatrixView::from_csr(
  csr : @core.SparseMatrix[Double],
) -> SparseMatrixView {
  let rows = if csr.row_ptr.length() > 0 { csr.row_ptr.length() - 1 } else { 0 }
  view_from_storage(Csr, CsrStorage(csr), rows, csr.cols)
}

///|
/// Zero-copy borrowed view over CSC storage.
pub fn SparseMatrixView::from_csc(
  csc : @core.CscMatrix[Double],
) -> SparseMatrixView {
  view_from_storage(Csc, CscStorage(csc), csc.rows, csc.cols)
}

///|
/// Zero-copy borrowed view over COO storage.
pub fn SparseMatrixView::from_coo(
  coo : @core.CooMatrix[Double],
) -> SparseMatrixView {
  view_from_storage(Coo, CooStorage(coo), coo.rows, coo.cols)
}

///|
/// Zero-copy borrowed view over BSR storage.
pub fn SparseMatrixView::from_bsr(bsr : @core.BSRMatrix) -> SparseMatrixView {
  view_from_storage(
    Bsr,
    BsrStorage(bsr),
    view_bsr_effective_rows(bsr),
    bsr.cols,
  )
}

///|
/// Zero-copy borrowed view over SELL-C-sigma storage.
pub fn SparseMatrixView::from_sell(sell : @core.SellMatrix) -> SparseMatrixView {
  view_from_storage(Sell, SellStorage(sell), sell.rows, sell.cols)
}

///|
/// Zero-copy borrowed view over LIL storage.
pub fn SparseMatrixView::from_lil(lil : @core.LILMatrix) -> SparseMatrixView {
  view_from_storage(Lil, LilStorage(lil), lil.rows, lil.cols)
}

///|
/// Zero-copy borrowed view over DIA storage.
pub fn SparseMatrixView::from_dia(dia : @core.DIAMatrix) -> SparseMatrixView {
  view_from_storage(Dia, DiaStorage(dia), dia.rows, dia.cols)
}

///|
pub fn SparseMatrixView::format(self : SparseMatrixView) -> MatrixStorageFormat {
  self.format
}

///|
pub fn SparseMatrixView::rows(self : SparseMatrixView) -> Int32 {
  self.logical_rows
}

///|
pub fn SparseMatrixView::cols(self : SparseMatrixView) -> Int32 {
  self.logical_cols
}

///|
pub fn SparseMatrixView::base_rows(self : SparseMatrixView) -> Int32 {
  self.base_rows
}

///|
pub fn SparseMatrixView::base_cols(self : SparseMatrixView) -> Int32 {
  self.base_cols
}

///|
pub fn SparseMatrixView::is_transposed(self : SparseMatrixView) -> Bool {
  self.transposed
}

///|
/// Views always borrow source matrix storage without copying entries.
pub fn SparseMatrixView::is_zero_copy(_self : SparseMatrixView) -> Bool {
  true
}

///|
pub fn SparseMatrixView::is_borrowed(_self : SparseMatrixView) -> Bool {
  true
}

///|
/// Whether any lazy row slice / transpose / permutation mapping is active.
pub fn SparseMatrixView::is_transformed(self : SparseMatrixView) -> Bool {
  self.transposed ||
  self.primary_kind != 0 ||
  self.secondary_kind != 0 ||
  self.primary_start != 0 ||
  self.secondary_start != 0
}

///|
fn view_is_permutation(perm : Array[Int32], length : Int32) -> Bool {
  if perm.length() != length {
    return false
  }
  let seen = Array::make(length, false)
  for value in perm {
    if value < 0 || value >= length || seen[value] {
      return false
    }
    seen[value] = true
  }
  true
}

///|
fn view_map_forward(
  kind : Int32,
  start : Int32,
  forward : Array[Int32],
  index : Int32,
) -> Int32 {
  if kind == 0 {
    index
  } else if kind == 1 {
    start + index
  } else {
    forward[index]
  }
}

///|
fn view_map_inverse(
  kind : Int32,
  start : Int32,
  length : Int32,
  inverse : Array[Int32],
  target_index : Int32,
) -> Int32 {
  if target_index < 0 {
    return -1
  }
  if kind == 0 {
    if target_index < length {
      target_index
    } else {
      -1
    }
  } else if kind == 1 {
    if target_index >= start && target_index < start + length {
      target_index - start
    } else {
      -1
    }
  } else if target_index < inverse.length() {
    inverse[target_index]
  } else {
    -1
  }
}

///|
fn view_validate_csc(
  csc : @core.CscMatrix[Double],
) -> Result[Unit, @core.SparseError] {
  if csc.rows < 0 || csc.cols < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if csc.col_ptr.length() != csc.cols + 1 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if csc.values.length() != csc.row_indices.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if csc.col_ptr[0] != 0 || csc.col_ptr[csc.cols] != csc.values.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for col = 0; col < csc.cols; col = col + 1 {
    let start = csc.col_ptr[col]
    let end = csc.col_ptr[col + 1]
    if start < 0 || end < start || end > csc.values.length() {
      return Err(@core.SparseError::DimensionMismatch)
    }
  }
  for row in csc.row_indices {
    if row < 0 || row >= csc.rows {
      return Err(@core.SparseError::DimensionMismatch)
    }
  }
  for value in csc.values {
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(())
}

///|
fn view_validate_coo(
  coo : @core.CooMatrix[Double],
) -> Result[Unit, @core.SparseError] {
  if coo.rows < 0 || coo.cols < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if coo.values.length() != coo.row_indices.length() ||
    coo.values.length() != coo.col_indices.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for index = 0; index < coo.values.length(); index = index + 1 {
    let row = coo.row_indices[index]
    let col = coo.col_indices[index]
    if row < 0 || row >= coo.rows || col < 0 || col >= coo.cols {
      return Err(@core.SparseError::DimensionMismatch)
    }
    if !runtime_is_finite(coo.values[index]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(())
}

///|
fn view_validate_bsr(bsr : @core.BSRMatrix) -> Result[Unit, @core.SparseError] {
  if bsr.block_size <= 0 || bsr.block_row_ptr.length() == 0 || bsr.cols < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let block_area = bsr.block_size * bsr.block_size
  if block_area <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let block_rows = bsr.block_row_ptr.length() - 1
  if bsr.block_row_ptr[0] != 0 ||
    bsr.block_row_ptr[block_rows] != bsr.block_col_indices.length() ||
    bsr.block_col_indices.length() != bsr.blocks.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for block_row = 0; block_row < block_rows; block_row = block_row + 1 {
    let start = bsr.block_row_ptr[block_row]
    let end = bsr.block_row_ptr[block_row + 1]
    if start < 0 || end < start || end > bsr.blocks.length() {
      return Err(@core.SparseError::DimensionMismatch)
    }
    for position = start; position < end; position = position + 1 {
      let block = bsr.blocks[position]
      if block.length() < block_area {
        return Err(@core.SparseError::DimensionMismatch)
      }
      let block_col = bsr.block_col_indices[position]
      if block_col < 0 || block_col * bsr.block_size >= bsr.cols {
        return Err(@core.SparseError::DimensionMismatch)
      }
      for index = 0; index < block_area; index = index + 1 {
        if !runtime_is_finite(block[index]) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
      }
    }
  }
  Ok(())
}

///|
fn view_validate_sell(
  sell : @core.SellMatrix,
) -> Result[Unit, @core.SparseError] {
  if sell.sigma <= 0 || sell.rows < 0 || sell.cols < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if sell.row_lengths.length() != sell.rows ||
    sell.row_permutation.length() != sell.rows ||
    sell.inverse_permutation.length() != sell.rows ||
    sell.slice_offsets.length() != sell.slice_lengths.length() + 1 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if sell.values.length() != sell.col_indices.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if sell.slice_offsets.length() > 0 && sell.slice_offsets[0] != 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for block = 0; block < sell.slice_lengths.length(); block = block + 1 {
    let start = sell.slice_offsets[block]
    let end = sell.slice_offsets[block + 1]
    if start < 0 ||
      end < start ||
      end > sell.values.length() ||
      sell.slice_lengths[block] < 0 {
      return Err(@core.SparseError::DimensionMismatch)
    }
  }
  if !view_is_permutation(sell.row_permutation, sell.rows) ||
    !view_is_permutation(sell.inverse_permutation, sell.rows) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for sorted_row = 0; sorted_row < sell.rows; sorted_row = sorted_row + 1 {
    let old_row = sell.row_permutation[sorted_row]
    if sell.inverse_permutation[old_row] != sorted_row {
      return Err(@core.SparseError::DimensionMismatch)
    }
    let block = sorted_row / sell.sigma
    if block < 0 ||
      block >= sell.slice_lengths.length() ||
      sell.row_lengths[sorted_row] < 0 ||
      sell.row_lengths[sorted_row] > sell.slice_lengths[block] {
      return Err(@core.SparseError::DimensionMismatch)
    }
    let block_start = sell.slice_offsets[block]
    for slice = 0; slice < sell.row_lengths[sorted_row]; slice = slice + 1 {
      let position = block_start + slice * sell.sigma + sorted_row % sell.sigma
      if position < 0 || position >= sell.values.length() {
        return Err(@core.SparseError::DimensionMismatch)
      }
      let col = sell.col_indices[position]
      if col < 0 || col >= sell.cols {
        return Err(@core.SparseError::DimensionMismatch)
      }
    }
  }
  for value in sell.values {
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(())
}

///|
fn view_validate_lil(lil : @core.LILMatrix) -> Result[Unit, @core.SparseError] {
  if lil.rows < 0 || lil.cols < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if lil.row_col_indices.length() != lil.rows ||
    lil.row_values.length() != lil.rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for row = 0; row < lil.rows; row = row + 1 {
    let columns = lil.row_col_indices[row]
    let values = lil.row_values[row]
    if columns.length() != values.length() {
      return Err(@core.SparseError::DimensionMismatch)
    }
    for index = 0; index < columns.length(); index = index + 1 {
      let column = columns[index]
      if column < 0 || column >= lil.cols {
        return Err(@core.SparseError::DimensionMismatch)
      }
      if !runtime_is_finite(values[index]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
  }
  Ok(())
}

///|
fn view_dia_length(rows : Int32, cols : Int32, offset : Int32) -> Int32 {
  let row_start = if offset < 0 { -offset } else { 0 }
  let col_start = if offset > 0 { offset } else { 0 }
  let row_remaining = rows - row_start
  let col_remaining = cols - col_start
  if row_remaining < col_remaining {
    row_remaining
  } else {
    col_remaining
  }
}

///|
fn view_validate_dia(dia : @core.DIAMatrix) -> Result[Unit, @core.SparseError] {
  if dia.rows < 0 || dia.cols < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if dia.offsets.length() != dia.diagonals.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for index = 0; index < dia.offsets.length(); index = index + 1 {
    let offset = dia.offsets[index]
    if dia.rows == 0 || dia.cols == 0 {
      return Err(@core.SparseError::DimensionMismatch)
    }
    if offset < 1 - dia.rows || offset > dia.cols - 1 {
      return Err(@core.SparseError::DimensionMismatch)
    }
    for previous = 0; previous < index; previous = previous + 1 {
      if dia.offsets[previous] == offset {
        return Err(@core.SparseError::DimensionMismatch)
      }
    }
    let expected = view_dia_length(dia.rows, dia.cols, offset)
    let diagonal = dia.diagonals[index]
    if diagonal.length() != expected {
      return Err(@core.SparseError::DimensionMismatch)
    }
    for value in diagonal {
      if !runtime_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
  }
  Ok(())
}

///|
fn view_validate_storage(
  storage : ViewStorage,
) -> Result[Unit, @core.SparseError] {
  match storage {
    CsrStorage(csr) => runtime_validate_csr(csr)
    CscStorage(csc) => view_validate_csc(csc)
    CooStorage(coo) => view_validate_coo(coo)
    BsrStorage(bsr) => view_validate_bsr(bsr)
    SellStorage(sell) => view_validate_sell(sell)
    LilStorage(lil) => view_validate_lil(lil)
    DiaStorage(dia) => view_validate_dia(dia)
  }
}

///|
/// Validates both the borrowed storage structure/finiteness and view shape
/// invariants.
pub fn SparseMatrixView::validate(
  self : SparseMatrixView,
) -> Result[Unit, @core.SparseError] {
  match view_validate_storage(self.storage) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  if self.base_rows < 0 ||
    self.base_cols < 0 ||
    self.logical_rows < 0 ||
    self.logical_cols < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match self.format {
    Csr =>
      if self.base_cols < 0 {
        return Err(@core.SparseError::DimensionMismatch)
      }
    _ => ()
  }
  Ok(())
}

///|
fn view_emit_storage_entries(
  storage : ViewStorage,
  emit : (Int32, Int32, Double) -> Unit,
) -> Unit {
  match storage {
    CsrStorage(csr) => {
      let rows = csr.row_ptr.length() - 1
      for row = 0; row < rows; row = row + 1 {
        for position = csr.row_ptr[row]
            position < csr.row_ptr[row + 1]
            position = position + 1 {
          emit(row, csr.col_indices[position], csr.values[position])
        }
      }
    }
    CscStorage(csc) =>
      for col = 0; col < csc.cols; col = col + 1 {
        for position = csc.col_ptr[col]
            position < csc.col_ptr[col + 1]
            position = position + 1 {
          emit(csc.row_indices[position], col, csc.values[position])
        }
      }
    CooStorage(coo) =>
      for index = 0; index < coo.values.length(); index = index + 1 {
        emit(coo.row_indices[index], coo.col_indices[index], coo.values[index])
      }
    BsrStorage(bsr) => {
      let block_rows = bsr.block_row_ptr.length() - 1
      let block_size = bsr.block_size
      for block_row = 0; block_row < block_rows; block_row = block_row + 1 {
        for block_position = bsr.block_row_ptr[block_row]
            block_position < bsr.block_row_ptr[block_row + 1]
            block_position = block_position + 1 {
          let block = bsr.blocks[block_position]
          let block_col = bsr.block_col_indices[block_position]
          for local_row = 0; local_row < block_size; local_row = local_row + 1 {
            let row = block_row * block_size + local_row
            for local_col = 0; local_col < block_size; local_col = local_col + 1 {
              let value = block[local_row * block_size + local_col]
              if value != 0.0 {
                emit(row, block_col * block_size + local_col, value)
              }
            }
          }
        }
      }
    }
    SellStorage(sell) =>
      for old_row = 0; old_row < sell.rows; old_row = old_row + 1 {
        let sorted_row = sell.inverse_permutation[old_row]
        let block = sorted_row / sell.sigma
        let lane = sorted_row % sell.sigma
        let block_start = sell.slice_offsets[block]
        for slice = 0; slice < sell.row_lengths[sorted_row]; slice = slice + 1 {
          let position = block_start + slice * sell.sigma + lane
          emit(old_row, sell.col_indices[position], sell.values[position])
        }
      }
    LilStorage(lil) =>
      for row = 0; row < lil.rows; row = row + 1 {
        let columns = lil.row_col_indices[row]
        let values = lil.row_values[row]
        for index = 0; index < columns.length(); index = index + 1 {
          emit(row, columns[index], values[index])
        }
      }
    DiaStorage(dia) =>
      for diagonal_index = 0
          diagonal_index < dia.offsets.length()
          diagonal_index = diagonal_index + 1 {
        let offset = dia.offsets[diagonal_index]
        let diagonal = dia.diagonals[diagonal_index]
        let row_start = if offset < 0 { -offset } else { 0 }
        let col_start = if offset > 0 { offset } else { 0 }
        for index = 0; index < diagonal.length(); index = index + 1 {
          emit(row_start + index, col_start + index, diagonal[index])
        }
      }
  }
}

///|
/// Performs `y = A_view x` directly over the borrowed storage and lazy index
/// maps without materializing a converted matrix.  Malformed/non-finite views
/// or vectors are rejected explicitly.
pub fn SparseMatrixView::spmv(
  self : SparseMatrixView,
  x : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  match self.validate() {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  if x.length() != self.logical_cols {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !runtime_vector_is_finite(x) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let y = Array::make(self.logical_rows, 0.0)
  let failed = [false]
  let sink = [0.0]
  view_emit_storage_entries(self.storage, (base_row, base_col, value) => {
    if failed[0] {
      return
    }
    let logical_row = if self.transposed {
      view_map_inverse(
        self.primary_kind,
        self.primary_start,
        self.logical_rows,
        self.primary_inverse,
        base_col,
      )
    } else {
      view_map_inverse(
        self.primary_kind,
        self.primary_start,
        self.logical_rows,
        self.primary_inverse,
        base_row,
      )
    }
    let logical_col = if self.transposed {
      view_map_inverse(
        self.secondary_kind,
        self.secondary_start,
        self.logical_cols,
        self.secondary_inverse,
        base_row,
      )
    } else {
      view_map_inverse(
        self.secondary_kind,
        self.secondary_start,
        self.logical_cols,
        self.secondary_inverse,
        base_col,
      )
    }
    if logical_row >= 0 &&
      logical_col >= 0 &&
      logical_row < self.logical_rows &&
      logical_col < self.logical_cols {
      let updated = y[logical_row] + value * x[logical_col]
      if !runtime_is_finite(updated) {
        failed[0] = true
      } else {
        y[logical_row] = updated
        sink[0] = sink[0] + updated
      }
    }
  })
  let _ = sink[0]
  if failed[0] {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(y)
}

///|
/// Returns the number of logical stored entries visible through the view
/// (after slicing/transpose/permutation mapping).
pub fn SparseMatrixView::logical_nnz(
  self : SparseMatrixView,
) -> Result[Int32, @core.SparseError] {
  match self.validate() {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let count = [0]
  view_emit_storage_entries(self.storage, (base_row, base_col, _value) => {
    let logical_row = if self.transposed {
      view_map_inverse(
        self.primary_kind,
        self.primary_start,
        self.logical_rows,
        self.primary_inverse,
        base_col,
      )
    } else {
      view_map_inverse(
        self.primary_kind,
        self.primary_start,
        self.logical_rows,
        self.primary_inverse,
        base_row,
      )
    }
    let logical_col = if self.transposed {
      view_map_inverse(
        self.secondary_kind,
        self.secondary_start,
        self.logical_cols,
        self.secondary_inverse,
        base_row,
      )
    } else {
      view_map_inverse(
        self.secondary_kind,
        self.secondary_start,
        self.logical_cols,
        self.secondary_inverse,
        base_col,
      )
    }
    if logical_row >= 0 &&
      logical_col >= 0 &&
      logical_row < self.logical_rows &&
      logical_col < self.logical_cols {
      count[0] = count[0] + 1
    }
  })
  Ok(count[0])
}

///|
fn view_slice_map(
  old_kind : Int32,
  old_start : Int32,
  old_forward : Array[Int32],
  old_target_len : Int32,
  start : Int32,
  end : Int32,
) -> (Array[Int32], Array[Int32]) {
  let length = end - start
  let forward = Array::make(length, 0)
  let inverse = Array::make(old_target_len, -1)
  for index = 0; index < length; index = index + 1 {
    let mapped = view_map_forward(
      old_kind,
      old_start,
      old_forward,
      start + index,
    )
    forward[index] = mapped
    if mapped >= 0 && mapped < old_target_len {
      inverse[mapped] = index
    }
  }
  (forward, inverse)
}

///|
/// Lazy zero-copy row slice `[start, end)` of the current logical view.
pub fn SparseMatrixView::row_slice(
  self : SparseMatrixView,
  start : Int32,
  end : Int32,
) -> Result[SparseMatrixView, @core.SparseError] {
  match self.validate() {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  if start < 0 || end < start || end > self.logical_rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let (forward, inverse) = view_slice_map(
    self.primary_kind,
    self.primary_start,
    self.primary_forward,
    self.primary_target_len,
    start,
    end,
  )
  Ok(SparseMatrixView::{
    format: self.format,
    storage: self.storage,
    base_rows: self.base_rows,
    base_cols: self.base_cols,
    logical_rows: end - start,
    logical_cols: self.logical_cols,
    transposed: self.transposed,
    primary_kind: 2,
    primary_start: 0,
    primary_forward: forward,
    primary_inverse: inverse,
    primary_target_len: self.primary_target_len,
    secondary_kind: self.secondary_kind,
    secondary_start: self.secondary_start,
    secondary_forward: self.secondary_forward,
    secondary_inverse: self.secondary_inverse,
    secondary_target_len: self.secondary_target_len,
  })
}

///|
/// Lazy zero-copy transpose view (swaps primary/secondary mappings).
pub fn SparseMatrixView::transpose(self : SparseMatrixView) -> SparseMatrixView {
  SparseMatrixView::{
    format: self.format,
    storage: self.storage,
    base_rows: self.base_rows,
    base_cols: self.base_cols,
    logical_rows: self.logical_cols,
    logical_cols: self.logical_rows,
    transposed: !self.transposed,
    primary_kind: self.secondary_kind,
    primary_start: self.secondary_start,
    primary_forward: self.secondary_forward,
    primary_inverse: self.secondary_inverse,
    primary_target_len: self.secondary_target_len,
    secondary_kind: self.primary_kind,
    secondary_start: self.primary_start,
    secondary_forward: self.primary_forward,
    secondary_inverse: self.primary_inverse,
    secondary_target_len: self.primary_target_len,
  }
}

///|
fn view_compose_map(
  old_kind : Int32,
  old_start : Int32,
  old_forward : Array[Int32],
  old_target_len : Int32,
  permutation : Array[Int32],
) -> (Array[Int32], Array[Int32]) {
  let length = permutation.length()
  let forward = Array::make(length, 0)
  let inverse = Array::make(old_target_len, -1)
  for index = 0; index < length; index = index + 1 {
    let mapped = view_map_forward(
      old_kind,
      old_start,
      old_forward,
      permutation[index],
    )
    forward[index] = mapped
    if mapped >= 0 && mapped < old_target_len {
      inverse[mapped] = index
    }
  }
  (forward, inverse)
}

///|
/// Lazy zero-copy row/column permutation view.
///
/// Permutations follow the library convention `perm[new_index] = old_index`;
/// the arrays must be valid permutations of the current logical rows and
/// columns respectively.
pub fn SparseMatrixView::permute(
  self : SparseMatrixView,
  row_perm : Array[Int32],
  col_perm : Array[Int32],
) -> Result[SparseMatrixView, @core.SparseError] {
  match self.validate() {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  if !view_is_permutation(row_perm, self.logical_rows) ||
    !view_is_permutation(col_perm, self.logical_cols) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let (primary_forward, primary_inverse) = view_compose_map(
    self.primary_kind,
    self.primary_start,
    self.primary_forward,
    self.primary_target_len,
    row_perm,
  )
  let (secondary_forward, secondary_inverse) = view_compose_map(
    self.secondary_kind,
    self.secondary_start,
    self.secondary_forward,
    self.secondary_target_len,
    col_perm,
  )
  Ok(SparseMatrixView::{
    format: self.format,
    storage: self.storage,
    base_rows: self.base_rows,
    base_cols: self.base_cols,
    logical_rows: self.logical_rows,
    logical_cols: self.logical_cols,
    transposed: self.transposed,
    primary_kind: 2,
    primary_start: 0,
    primary_forward,
    primary_inverse,
    primary_target_len: self.primary_target_len,
    secondary_kind: 2,
    secondary_start: 0,
    secondary_forward,
    secondary_inverse,
    secondary_target_len: self.secondary_target_len,
  })
}

///|
fn view_sorted_segment_insertion_sort(
  cols : Array[Int32],
  values : Array[Double],
  start : Int32,
  end : Int32,
) -> Unit {
  for current = start + 1; current < end; current = current + 1 {
    let key_col = cols[current]
    let key_value = values[current]
    let mut cursor = current
    while cursor > start && cols[cursor - 1] > key_col {
      cols[cursor] = cols[cursor - 1]
      values[cursor] = values[cursor - 1]
      cursor = cursor - 1
    }
    cols[cursor] = key_col
    values[cursor] = key_value
  }
}

///|
/// Materializes the logical view into CSR storage without creating a full
/// intermediate duplicate.
///
/// When the view is an untransformed CSR view the underlying CSR struct is
/// returned directly (zero-copy).  Otherwise logical rows are converted in
/// `chunk_rows` chunks using reusable `Workspace` double/Int32 scratch slots;
/// only one bounded chunk scratch is live at a time in addition to the output
/// arrays.  Duplicated coordinates are preserved in base order within equal
/// columns, and each row is ordered by ascending logical column.
pub fn SparseMatrixView::to_csr_with_workspace(
  self : SparseMatrixView,
  workspace : Workspace,
  chunk_rows~ : Int32 = 64,
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  match self.validate() {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  if chunk_rows <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !self.is_transformed() {
    match self.storage {
      CsrStorage(csr) => return Ok(csr)
      _ => ()
    }
  }
  if self.logical_rows == 0 {
    return Ok(@core.SparseMatrix::{
      values: [],
      col_indices: [],
      row_ptr: [0],
      cols: self.logical_cols,
    })
  }
  let total_rows = self.logical_rows
  let row_ptr = Array::make(total_rows + 1, 0)
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let mut chunk_start = 0
  while chunk_start < total_rows {
    let remaining = total_rows - chunk_start
    let chunk_len = if remaining < chunk_rows { remaining } else { chunk_rows }
    let row_counts = match
      workspace.temp_ints("view.convert.row_counts", chunk_len) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    for index = 0; index < chunk_len; index = index + 1 {
      row_counts[index] = 0
    }
    let mut chunk_nnz = 0
    let failed = [false]
    let scan = (base_row : Int32, base_col : Int32, _value : Double) => {
      let logical_row = if self.transposed {
        view_map_inverse(
          self.primary_kind,
          self.primary_start,
          self.logical_rows,
          self.primary_inverse,
          base_col,
        )
      } else {
        view_map_inverse(
          self.primary_kind,
          self.primary_start,
          self.logical_rows,
          self.primary_inverse,
          base_row,
        )
      }
      let logical_col = if self.transposed {
        view_map_inverse(
          self.secondary_kind,
          self.secondary_start,
          self.logical_cols,
          self.secondary_inverse,
          base_row,
        )
      } else {
        view_map_inverse(
          self.secondary_kind,
          self.secondary_start,
          self.logical_cols,
          self.secondary_inverse,
          base_col,
        )
      }
      if logical_row >= chunk_start &&
        logical_row < chunk_start + chunk_len &&
        logical_col >= 0 &&
        logical_col < self.logical_cols {
        row_counts[logical_row - chunk_start] = row_counts[logical_row -
          chunk_start] +
          1
        chunk_nnz = chunk_nnz + 1
      }
    }
    view_emit_storage_entries(self.storage, scan)
    if failed[0] {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if chunk_nnz == 0 {
      for index = 0; index < chunk_len; index = index + 1 {
        row_ptr[chunk_start + index + 1] = values.length()
      }
    } else {
      let offsets = match
        workspace.temp_ints("view.convert.offsets", chunk_len) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let mut running = 0
      for index = 0; index < chunk_len; index = index + 1 {
        offsets[index] = running
        running = running + row_counts[index]
      }
      let cursor = match workspace.temp_ints("view.convert.cursor", chunk_len) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      for index = 0; index < chunk_len; index = index + 1 {
        cursor[index] = offsets[index]
      }
      let chunk_cols = match
        workspace.temp_ints("view.convert.cols", chunk_nnz) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let chunk_values = match
        workspace.temp_doubles("view.convert.values", chunk_nnz) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let fill = (base_row : Int32, base_col : Int32, value : Double) => {
        let logical_row = if self.transposed {
          view_map_inverse(
            self.primary_kind,
            self.primary_start,
            self.logical_rows,
            self.primary_inverse,
            base_col,
          )
        } else {
          view_map_inverse(
            self.primary_kind,
            self.primary_start,
            self.logical_rows,
            self.primary_inverse,
            base_row,
          )
        }
        let logical_col = if self.transposed {
          view_map_inverse(
            self.secondary_kind,
            self.secondary_start,
            self.logical_cols,
            self.secondary_inverse,
            base_row,
          )
        } else {
          view_map_inverse(
            self.secondary_kind,
            self.secondary_start,
            self.logical_cols,
            self.secondary_inverse,
            base_col,
          )
        }
        if logical_row >= chunk_start &&
          logical_row < chunk_start + chunk_len &&
          logical_col >= 0 &&
          logical_col < self.logical_cols {
          let local_row = logical_row - chunk_start
          let destination = cursor[local_row]
          chunk_cols[destination] = logical_col
          chunk_values[destination] = value
          cursor[local_row] = destination + 1
        }
      }
      view_emit_storage_entries(self.storage, fill)
      for index = 0; index < chunk_len; index = index + 1 {
        let row_begin = offsets[index]
        let row_end = row_begin + row_counts[index]
        if row_end > row_begin {
          view_sorted_segment_insertion_sort(
            chunk_cols, chunk_values, row_begin, row_end,
          )
          for position = row_begin; position < row_end; position = position + 1 {
            col_indices.push(chunk_cols[position])
            values.push(chunk_values[position])
          }
        }
        row_ptr[chunk_start + index + 1] = values.length()
      }
    }
    chunk_start = chunk_start + chunk_len
  }
  Ok(@core.SparseMatrix::{
    values,
    col_indices,
    row_ptr,
    cols: self.logical_cols,
  })
}
