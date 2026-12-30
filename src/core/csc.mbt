///|
pub(all) struct CscMatrix[T] {
  values : Array[T]
  row_indices : Array[Int32]
  col_ptr : Array[Int32]
  rows : Int32
  cols : Int32
}

///|
fn[T] csc_structure_valid(csc : CscMatrix[T]) -> Bool {
  if csc.rows < 0 || csc.cols < 0 {
    return false
  }
  if csc.col_ptr.length() != csc.cols + 1 {
    return false
  }
  if csc.values.length() != csc.row_indices.length() {
    return false
  }
  if csc.col_ptr[0] != 0 || csc.col_ptr[csc.cols] != csc.values.length() {
    return false
  }
  for col = 0; col < csc.cols; col = col + 1 {
    let start = csc.col_ptr[col]
    let end = csc.col_ptr[col + 1]
    if start < 0 || end < start || end > csc.values.length() {
      return false
    }
  }
  for row in csc.row_indices {
    if row < 0 || row >= csc.rows {
      return false
    }
  }
  true
}

///|
pub fn[T] csr_to_csc(csr : SparseMatrix[T]) -> CscMatrix[T] {
  let rows = csr.row_ptr.length() - 1
  let mut cols = 0
  for col in csr.col_indices {
    if col >= 0 && col + 1 > cols {
      cols = col + 1
    }
  }

  let col_values : Array[Array[T]] = []
  let col_rows : Array[Array[Int32]] = []
  for col = 0; col < cols; col = col + 1 {
    col_values.push([])
    col_rows.push([])
  }
  let max_entries = if csr.values.length() < csr.col_indices.length() {
    csr.values.length()
  } else {
    csr.col_indices.length()
  }
  for row = 0; row < rows; row = row + 1 {
    let start = if csr.row_ptr[row] > 0 { csr.row_ptr[row] } else { 0 }
    let mut end = csr.row_ptr[row + 1]
    if end > max_entries {
      end = max_entries
    }
    for pos = start; pos < end; pos = pos + 1 {
      let col = csr.col_indices[pos]
      if col < 0 || col >= cols {
        continue
      }
      col_values[col].push(csr.values[pos])
      col_rows[col].push(row)
    }
  }

  let values : Array[T] = []
  let row_indices : Array[Int32] = []
  let col_ptr : Array[Int32] = [0]
  for col = 0; col < cols; col = col + 1 {
    for i = 0; i < col_values[col].length(); i = i + 1 {
      values.push(col_values[col][i])
      row_indices.push(col_rows[col][i])
    }
    col_ptr.push(values.length())
  }

  CscMatrix::{ values, row_indices, col_ptr, rows, cols, }
}

///|
/// Validates CSR storage before converting it to CSC format.
///
/// Returns `Err(DimensionMismatch)` for malformed CSR storage. Valid inputs,
/// including empty and rectangular matrices, produce the same result as
/// `csr_to_csc`.
pub fn[T] csr_to_csc_checked(
  csr : SparseMatrix[T],
) -> Result[CscMatrix[T], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  Ok(csr_to_csc(csr))
}

///|
pub fn[T] csc_to_csr(csc : CscMatrix[T]) -> SparseMatrix[T] {
  let rows = if csc.rows > 0 { csc.rows } else { 0 }
  let row_values : Array[Array[T]] = []
  let row_cols : Array[Array[Int32]] = []
  for row = 0; row < rows; row = row + 1 {
    row_values.push([])
    row_cols.push([])
  }
  let cols = if csc.cols > 0 { csc.cols } else { 0 }
  let max_entries = if csc.values.length() < csc.row_indices.length() {
    csc.values.length()
  } else {
    csc.row_indices.length()
  }
  for col = 0; col < cols; col = col + 1 {
    if col + 1 >= csc.col_ptr.length() {
      break
    }
    let start = if csc.col_ptr[col] > 0 { csc.col_ptr[col] } else { 0 }
    let mut end = csc.col_ptr[col + 1]
    if end > max_entries {
      end = max_entries
    }
    for pos = start; pos < end; pos = pos + 1 {
      let row = csc.row_indices[pos]
      if row < 0 || row >= rows {
        continue
      }
      row_values[row].push(csc.values[pos])
      row_cols[row].push(col)
    }
  }

  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  for row = 0; row < rows; row = row + 1 {
    for i = 0; i < row_values[row].length(); i = i + 1 {
      values.push(row_values[row][i])
      col_indices.push(row_cols[row][i])
    }
    row_ptr.push(values.length())
  }

  SparseMatrix::{ values, col_indices, row_ptr, }
}

///|
/// Validates CSC storage before converting it to CSR format.
///
/// Returns `Err(DimensionMismatch)` for negative dimensions, mismatched
/// `col_ptr` length, non-monotonic or out-of-range column bounds, mismatched
/// value and row-index lengths, or row indices outside `0..<rows`. Valid inputs
/// produce the same result as `csc_to_csr`.
pub fn[T] csc_to_csr_checked(
  csc : CscMatrix[T],
) -> Result[SparseMatrix[T], SparseError] {
  if !csc_structure_valid(csc) {
    return Err(DimensionMismatch)
  }
  Ok(csc_to_csr(csc))
}

///|
pub fn[T : SparseRing] coo_to_csc(coo : CooMatrix[T]) -> CscMatrix[T] {
  let entries : Array[(Int32, Int32, T)] = []
  let mut entry_count = if coo.values.length() < coo.row_indices.length() {
    coo.values.length()
  } else {
    coo.row_indices.length()
  }
  if coo.col_indices.length() < entry_count {
    entry_count = coo.col_indices.length()
  }
  for i = 0; i < entry_count; i = i + 1 {
    entries.push((coo.row_indices[i], coo.col_indices[i], coo.values[i]))
  }
  entries.sort_by((left, right) => {
    if left.1 != right.1 {
      left.1.compare(right.1)
    } else {
      left.0.compare(right.0)
    }
  })

  let values : Array[T] = []
  let row_indices : Array[Int32] = []
  let cols = if coo.cols > 0 { coo.cols } else { 0 }
  let col_ptr : Array[Int32] = Array::make(cols + 1, 0)
  let mut entry_index = 0
  for col = 0; col < cols; col = col + 1 {
    while entry_index < entries.length() && entries[entry_index].1 == col {
      let row = entries[entry_index].0
      let mut value = entries[entry_index].2
      entry_index = entry_index + 1
      while entry_index < entries.length() &&
            entries[entry_index].1 == col &&
            entries[entry_index].0 == row {
        value = value + entries[entry_index].2
        entry_index = entry_index + 1
      }
      values.push(value)
      row_indices.push(row)
    }
    col_ptr[col + 1] = values.length()
  }

  CscMatrix::{ values, row_indices, col_ptr, rows: coo.rows, cols: coo.cols, }
}

///|
/// Validates COO coordinates before converting them to CSC format.
///
/// Returns `Err(DimensionMismatch)` for negative dimensions, mismatched array
/// lengths, or row/column indices outside the declared dimensions. Valid
/// inputs use the same duplicate merging and ordering as `coo_to_csc`.
pub fn[T : SparseRing] coo_to_csc_checked(
  coo : CooMatrix[T],
) -> Result[CscMatrix[T], SparseError] {
  if !coo_structure_valid(coo) {
    return Err(DimensionMismatch)
  }
  Ok(coo_to_csc(coo))
}

///|
pub fn[T] csc_to_coo(csc : CscMatrix[T]) -> CooMatrix[T] {
  let values : Array[T] = []
  let row_indices : Array[Int32] = []
  let col_indices : Array[Int32] = []
  let cols = if csc.cols > 0 { csc.cols } else { 0 }
  let max_entries = if csc.values.length() < csc.row_indices.length() {
    csc.values.length()
  } else {
    csc.row_indices.length()
  }
  for col = 0; col < cols; col = col + 1 {
    if col + 1 >= csc.col_ptr.length() {
      break
    }
    let start = if csc.col_ptr[col] > 0 { csc.col_ptr[col] } else { 0 }
    let mut end = csc.col_ptr[col + 1]
    if end > max_entries {
      end = max_entries
    }
    for pos = start; pos < end; pos = pos + 1 {
      values.push(csc.values[pos])
      row_indices.push(csc.row_indices[pos])
      col_indices.push(col)
    }
  }

  CooMatrix::{
    values,
    row_indices,
    col_indices,
    rows: csc.rows,
    cols: csc.cols,
  }
}

///|
/// Validates CSC storage before converting it to coordinate format.
///
/// Returns `Err(DimensionMismatch)` for negative dimensions, mismatched
/// `col_ptr` length, non-monotonic or out-of-range column bounds, mismatched
/// value and row-index lengths, or row indices outside `0..<rows`. Valid inputs
/// produce the same result as `csc_to_coo`.
pub fn[T] csc_to_coo_checked(
  csc : CscMatrix[T],
) -> Result[CooMatrix[T], SparseError] {
  if !csc_structure_valid(csc) {
    return Err(DimensionMismatch)
  }
  Ok(csc_to_coo(csc))
}
