///|
pub(all) struct CooMatrix[T] {
  values : Array[T]
  row_indices : Array[Int32]
  col_indices : Array[Int32]
  rows : Int32
  cols : Int32
}

///|
pub fn[T] to_coo(csr : SparseMatrix[T]) -> CooMatrix[T] {
  let rows = csr.row_ptr.length() - 1
  let cols = if csr.cols > 0 { csr.cols } else { 0 }

  let values : Array[T] = []
  let row_indices : Array[Int32] = []
  let col_indices : Array[Int32] = []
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
      values.push(csr.values[pos])
      row_indices.push(row)
      col_indices.push(csr.col_indices[pos])
    }
  }

  CooMatrix::{ values, row_indices, col_indices, rows, cols, }
}

///|
/// Validates CSR storage before converting it to coordinate format.
///
/// Returns `Err(DimensionMismatch)` for malformed CSR storage. Valid inputs,
/// including empty and rectangular matrices, produce the same result as
/// `to_coo`.
pub fn[T] to_coo_checked(
  csr : SparseMatrix[T],
) -> Result[CooMatrix[T], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  Ok(to_coo(csr))
}

///|
pub fn[T : SparseRing] from_coo(coo : CooMatrix[T]) -> SparseMatrix[T] {
  if coo.rows < 0 {
    return SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], cols: 0, }
  }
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
    if left.0 != right.0 {
      left.0.compare(right.0)
    } else {
      left.1.compare(right.1)
    }
  })

  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = Array::make(coo.rows + 1, 0)
  let mut entry_index = 0
  for row = 0; row < coo.rows; row = row + 1 {
    while entry_index < entries.length() && entries[entry_index].0 == row {
      let col = entries[entry_index].1
      let mut value = entries[entry_index].2
      entry_index = entry_index + 1
      while entry_index < entries.length() &&
            entries[entry_index].0 == row &&
            entries[entry_index].1 == col {
        value = value + entries[entry_index].2
        entry_index = entry_index + 1
      }
      values.push(value)
      col_indices.push(col)
    }
    row_ptr[row + 1] = values.length()
  }

  let cols = if coo.cols >= 0 { coo.cols } else { 0 }
  SparseMatrix::{ values, col_indices, row_ptr, cols, }
}

///|
fn[T] coo_structure_valid(coo : CooMatrix[T]) -> Bool {
  if coo.rows < 0 || coo.cols < 0 {
    return false
  }
  if coo.values.length() != coo.row_indices.length() ||
    coo.values.length() != coo.col_indices.length() {
    return false
  }
  for i = 0; i < coo.values.length(); i = i + 1 {
    let row = coo.row_indices[i]
    let col = coo.col_indices[i]
    if row < 0 || row >= coo.rows || col < 0 || col >= coo.cols {
      return false
    }
  }
  true
}

///|
/// Validates COO coordinates before converting them to CSR.
///
/// `CooMatrix` carries explicit `rows` and `cols`, so this entry validates
/// indices directly against those dimensions without inferring a column width.
/// If the supplied dimensions themselves are wrong, this conversion cannot
/// recover the missing logical shape. Valid inputs use the same duplicate
/// merging and ordering as `from_coo`.
pub fn[T : SparseRing] from_coo_checked(
  coo : CooMatrix[T],
) -> Result[SparseMatrix[T], SparseError] {
  if !coo_structure_valid(coo) {
    return Err(DimensionMismatch)
  }
  Ok(from_coo(coo))
}
