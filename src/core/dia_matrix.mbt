///|
/// Diagonal (DIA) sparse matrix storage with explicit `rows` and `cols`.
///
/// `offsets[d]` is the diagonal offset `col - row` (negative values are
/// below the main diagonal, positive values above it). `diagonals[d]` stores
/// the values along that diagonal compactly in increasing row order:
/// `row_start = max(0, -offset)`, `col_start = max(0, offset)`, and entry
/// `t` represents `(row_start + t, col_start + t)`. The diagonal array length
/// must equal the number of valid cells on that diagonal, namely
/// `min(rows - row_start, cols - col_start)`.
///
/// Valid offsets satisfy `-(rows - 1) <= offset <= cols - 1` for non-empty
/// shapes and must be unique. Rectangular matrices, explicit logical `cols`,
/// empty shapes, and trailing empty columns are supported. Explicit zeros
/// inside stored diagonals and gaps between entries are tolerated in memory;
/// conversions from CSR treat duplicate coordinates as summing, omit exact
/// zero results, and only store diagonals containing at least one nonzero.
pub(all) struct DIAMatrix {
  rows : Int32
  cols : Int32
  offsets : Array[Int32]
  diagonals : Array[Array[Double]]
}

///|
fn dia_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn dia_diagonal_length(rows : Int32, cols : Int32, offset : Int32) -> Int32 {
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
fn dia_structure_valid(dia : DIAMatrix) -> Bool {
  if dia.rows < 0 || dia.cols < 0 {
    return false
  }
  if dia.offsets.length() != dia.diagonals.length() {
    return false
  }
  for index = 0; index < dia.offsets.length(); index = index + 1 {
    let offset = dia.offsets[index]
    if dia.rows == 0 || dia.cols == 0 {
      return false
    }
    if offset < 1 - dia.rows || offset > dia.cols - 1 {
      return false
    }
    for previous = 0; previous < index; previous = previous + 1 {
      if dia.offsets[previous] == offset {
        return false
      }
    }
    let expected = dia_diagonal_length(dia.rows, dia.cols, offset)
    if dia.diagonals[index].length() != expected {
      return false
    }
  }
  true
}

///|
fn dia_validate(dia : DIAMatrix) -> Result[Unit, SparseError] {
  if !dia_structure_valid(dia) {
    return Err(DimensionMismatch)
  }
  for diagonal in dia.diagonals {
    for value in diagonal {
      if !dia_is_finite(value) {
        return Err(NumericalBreakdown)
      }
    }
  }
  Ok(())
}

///|
/// Creates an empty DIA matrix with the requested logical shape.
///
/// Negative dimensions return `Err(DimensionMismatch)`; otherwise the matrix
/// has no stored diagonals and explicit logical `rows`/`cols`.
pub fn DIAMatrix::empty(
  rows : Int32,
  cols : Int32,
) -> Result[DIAMatrix, SparseError] {
  if rows < 0 || cols < 0 {
    return Err(DimensionMismatch)
  }
  Ok(DIAMatrix::{ rows, cols, offsets: [], diagonals: [], })
}

///|
/// Constructs and validates a DIA matrix from offsets and diagonal arrays.
///
/// Validates nonnegative dimensions, matching offset/diagonal counts, offset
/// range `-(rows-1)..<=cols-1`, uniqueness of offsets, exact compact diagonal
/// lengths, and finite values. Structural errors return
/// `Err(DimensionMismatch)`; non-finite diagonal values return
/// `Err(NumericalBreakdown)`.
pub fn DIAMatrix::new(
  rows : Int32,
  cols : Int32,
  offsets : Array[Int32],
  diagonals : Array[Array[Double]],
) -> Result[DIAMatrix, SparseError] {
  let dia = DIAMatrix::{ rows, cols, offsets, diagonals, }
  match dia_validate(dia) {
    Ok(_) => Ok(dia)
    Err(error) => Err(error)
  }
}

///|
/// Converts CSR storage to compact DIA storage.
///
/// Rows and explicit `cols` are preserved. Duplicate CSR coordinates are
/// summed; exact zero values are omitted; only offsets with at least one
/// nonzero resulting entry are stored, with offsets sorted ascending and each
/// diagonal array in compact row order (gap cells inside a stored diagonal
/// contain zero). Malformed CSR returns an empty `0 x 0` DIA matrix; use
/// `csr_to_dia_checked` for explicit errors.
pub fn csr_to_dia(csr : SparseMatrix[Double]) -> DIAMatrix {
  if !csr_structure_valid(csr) {
    return DIAMatrix::{ rows: 0, cols: 0, offsets: [], diagonals: [], }
  }
  let rows = csr.row_ptr.length() - 1
  let cols = csr.cols
  if rows == 0 || cols == 0 {
    return DIAMatrix::{ rows, cols, offsets: [], diagonals: [], }
  }
  let entries : Array[(Int32, Int32, Double)] = []
  for row = 0; row < rows; row = row + 1 {
    for position = csr.row_ptr[row]
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      let column = csr.col_indices[position]
      entries.push((column - row, row, csr.values[position]))
    }
  }
  entries.sort_by((left, right) => {
    if left.0 != right.0 {
      left.0.compare(right.0)
    } else {
      left.1.compare(right.1)
    }
  })
  let offsets : Array[Int32] = []
  let diagonals : Array[Array[Double]] = []
  let mut index = 0
  while index < entries.length() {
    let offset = entries[index].0
    let row_start = if offset < 0 { -offset } else { 0 }
    let diagonal_length = dia_diagonal_length(rows, cols, offset)
    let diagonal = Array::make(diagonal_length, 0.0)
    let mut has_nonzero = false
    while index < entries.length() && entries[index].0 == offset {
      let row = entries[index].1
      let mut value = entries[index].2
      index = index + 1
      while index < entries.length() &&
            entries[index].0 == offset &&
            entries[index].1 == row {
        value = value + entries[index].2
        index = index + 1
      }
      if value != 0.0 {
        diagonal[row - row_start] = value
        has_nonzero = true
      }
    }
    if has_nonzero {
      offsets.push(offset)
      diagonals.push(diagonal)
    }
  }
  DIAMatrix::{ rows, cols, offsets, diagonals, }
}

///|
/// Validates CSR storage and finite values before converting to DIA.
///
/// Malformed CSR returns `Err(DimensionMismatch)`; non-finite stored values
/// (or duplicate sums that overflow to non-finite) return
/// `Err(NumericalBreakdown)`. Empty, rectangular, zero-column, and
/// trailing-empty-column matrices are accepted with their explicit `cols`.
pub fn csr_to_dia_checked(
  csr : SparseMatrix[Double],
) -> Result[DIAMatrix, SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  for value in csr.values {
    if !dia_is_finite(value) {
      return Err(NumericalBreakdown)
    }
  }
  let dia = csr_to_dia(csr)
  match dia_validate(dia) {
    Ok(_) => Ok(dia)
    Err(error) => Err(error)
  }
}

///|
/// Converts DIA storage back to CSR.
///
/// Output rows are in ascending row order with columns sorted ascending;
/// exact zeros (including gap cells inside stored diagonals) are omitted.
/// Explicit `cols` is preserved, including zero-column and trailing empty
/// columns. Malformed DIA returns an empty `0 x 0` CSR; use
/// `dia_to_csr_checked` for explicit errors.
pub fn dia_to_csr(dia : DIAMatrix) -> SparseMatrix[Double] {
  if !dia_structure_valid(dia) {
    return SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], cols: 0, }
  }
  let rows = dia.rows
  let row_entries : Array[Array[(Int32, Double)]] = []
  for _row = 0; _row < rows; _row = _row + 1 {
    row_entries.push([])
  }
  for diagonal_index = 0
      diagonal_index < dia.offsets.length()
      diagonal_index = diagonal_index + 1 {
    let offset = dia.offsets[diagonal_index]
    let diagonal = dia.diagonals[diagonal_index]
    let row_start = if offset < 0 { -offset } else { 0 }
    let col_start = if offset > 0 { offset } else { 0 }
    for index = 0; index < diagonal.length(); index = index + 1 {
      let value = diagonal[index]
      if value != 0.0 {
        let row = row_start + index
        let col = col_start + index
        row_entries[row].push((col, value))
      }
    }
  }
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  for row = 0; row < rows; row = row + 1 {
    let entries = row_entries[row]
    entries.sort_by((left, right) => left.0.compare(right.0))
    for entry in entries {
      col_indices.push(entry.0)
      values.push(entry.1)
    }
    row_ptr.push(values.length())
  }
  SparseMatrix::{ values, col_indices, row_ptr, cols: dia.cols, }
}

///|
/// Validates DIA storage and finite values before converting to CSR.
///
/// Structural errors (negative dimensions, offset out of range, duplicate
/// offsets, mismatched offset/diagonal counts, or diagonal length mismatch)
/// return `Err(DimensionMismatch)`; non-finite diagonal values return
/// `Err(NumericalBreakdown)`.
pub fn dia_to_csr_checked(
  dia : DIAMatrix,
) -> Result[SparseMatrix[Double], SparseError] {
  match dia_validate(dia) {
    Ok(_) => Ok(dia_to_csr(dia))
    Err(error) => Err(error)
  }
}

///|
/// Sparse matrix-vector product for DIA storage.
///
/// `x` must have length equal to explicit `dia.cols` and contain finite
/// values. Products and row accumulations are checked for finiteness;
/// non-finite matrix entries, `x`, products, or sums return
/// `Err(NumericalBreakdown)`. Dimension mismatches or malformed DIA storage
/// return `Err(DimensionMismatch)`.
pub fn spmv_dia(
  dia : DIAMatrix,
  x : Array[Double],
) -> Result[Array[Double], SparseError] {
  match dia_validate(dia) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  if x.length() != dia.cols {
    return Err(DimensionMismatch)
  }
  for value in x {
    if !dia_is_finite(value) {
      return Err(NumericalBreakdown)
    }
  }
  let y = Array::make(dia.rows, 0.0)
  for diagonal_index = 0
      diagonal_index < dia.offsets.length()
      diagonal_index = diagonal_index + 1 {
    let offset = dia.offsets[diagonal_index]
    let diagonal = dia.diagonals[diagonal_index]
    let row_start = if offset < 0 { -offset } else { 0 }
    let col_start = if offset > 0 { offset } else { 0 }
    for index = 0; index < diagonal.length(); index = index + 1 {
      let row = row_start + index
      let col = col_start + index
      let product = diagonal[index] * x[col]
      if !dia_is_finite(product) {
        return Err(NumericalBreakdown)
      }
      y[row] = y[row] + product
      if !dia_is_finite(y[row]) {
        return Err(NumericalBreakdown)
      }
    }
  }
  Ok(y)
}

///|
/// Convenience method form of `csr_to_dia`.
pub fn DIAMatrix::from_csr(csr : SparseMatrix[Double]) -> DIAMatrix {
  csr_to_dia(csr)
}

///|
/// Convenience method form of `csr_to_dia_checked`.
pub fn DIAMatrix::from_csr_checked(
  csr : SparseMatrix[Double],
) -> Result[DIAMatrix, SparseError] {
  csr_to_dia_checked(csr)
}

///|
/// Convenience method form of `dia_to_csr`.
pub fn DIAMatrix::to_csr(self : DIAMatrix) -> SparseMatrix[Double] {
  dia_to_csr(self)
}

///|
/// Convenience method form of `dia_to_csr_checked`.
pub fn DIAMatrix::to_csr_checked(
  self : DIAMatrix,
) -> Result[SparseMatrix[Double], SparseError] {
  dia_to_csr_checked(self)
}

///|
/// Convenience method form of `spmv_dia`.
pub fn DIAMatrix::spmv(
  self : DIAMatrix,
  x : Array[Double],
) -> Result[Array[Double], SparseError] {
  spmv_dia(self, x)
}
