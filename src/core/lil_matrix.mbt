///|
/// List-of-Lists (LIL) sparse matrix storage with explicit `rows` and `cols`.
///
/// For each row `r`, `row_col_indices[r][k]` and `row_values[r][k]` are the
/// column index and value of the `k`-th stored entry in that row. The layout
/// preserves explicit logical `cols` (including trailing empty columns),
/// rectangular shapes, empty matrices, duplicate coordinates, and explicit
/// zeros; SpMV semantics sum duplicate entries naturally when evaluated.
pub(all) struct LILMatrix {
  rows : Int32
  cols : Int32
  row_col_indices : Array[Array[Int32]]
  row_values : Array[Array[Double]]
}

///|
fn lil_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn lil_structure_valid(lil : LILMatrix) -> Bool {
  if lil.rows < 0 || lil.cols < 0 {
    return false
  }
  if lil.row_col_indices.length() != lil.rows ||
    lil.row_values.length() != lil.rows {
    return false
  }
  for row = 0; row < lil.rows; row = row + 1 {
    let columns = lil.row_col_indices[row]
    let values = lil.row_values[row]
    if columns.length() != values.length() {
      return false
    }
    for index = 0; index < columns.length(); index = index + 1 {
      let column = columns[index]
      if column < 0 || column >= lil.cols {
        return false
      }
    }
  }
  true
}

///|
fn lil_validate(lil : LILMatrix) -> Result[Unit, SparseError] {
  if !lil_structure_valid(lil) {
    return Err(DimensionMismatch)
  }
  for row = 0; row < lil.rows; row = row + 1 {
    for value in lil.row_values[row] {
      if !lil_is_finite(value) {
        return Err(NumericalBreakdown)
      }
    }
  }
  Ok(())
}

///|
/// Creates an empty LIL matrix with the requested logical shape.
///
/// Negative dimensions return `Err(DimensionMismatch)`; otherwise the matrix
/// has `rows` empty row lists and explicit logical column count `cols`.
pub fn LILMatrix::empty(
  rows : Int32,
  cols : Int32,
) -> Result[LILMatrix, SparseError] {
  if rows < 0 || cols < 0 {
    return Err(DimensionMismatch)
  }
  let row_col_indices : Array[Array[Int32]] = []
  let row_values : Array[Array[Double]] = []
  for _row = 0; _row < rows; _row = _row + 1 {
    row_col_indices.push([])
    row_values.push([])
  }
  Ok(LILMatrix::{ rows, cols, row_col_indices, row_values, })
}

///|
/// Constructs and validates a LIL matrix from per-row arrays.
///
/// Validates nonnegative dimensions, matching row-array counts, equal
/// per-row column/value lengths, column indices inside `0..<cols`, and finite
/// values (duplicate columns and explicit zeros are allowed). Structural
/// errors return `Err(DimensionMismatch)`; non-finite values return
/// `Err(NumericalBreakdown)`.
pub fn LILMatrix::new(
  rows : Int32,
  cols : Int32,
  row_col_indices : Array[Array[Int32]],
  row_values : Array[Array[Double]],
) -> Result[LILMatrix, SparseError] {
  let lil = LILMatrix::{ rows, cols, row_col_indices, row_values, }
  match lil_validate(lil) {
    Ok(_) => Ok(lil)
    Err(error) => Err(error)
  }
}

///|
/// Converts CSR storage to LIL layout.
///
/// Valid CSR input preserves rows, explicit `cols`, per-row entry order,
/// duplicate coordinates, and explicit zeros. Malformed CSR storage returns
/// an empty `0 x 0` LIL matrix; use `csr_to_lil_checked` for explicit errors.
pub fn csr_to_lil(csr : SparseMatrix[Double]) -> LILMatrix {
  if !csr_structure_valid(csr) {
    return LILMatrix::{ rows: 0, cols: 0, row_col_indices: [], row_values: [], }
  }
  let rows = csr.row_ptr.length() - 1
  let row_col_indices : Array[Array[Int32]] = []
  let row_values : Array[Array[Double]] = []
  for row = 0; row < rows; row = row + 1 {
    let columns : Array[Int32] = []
    let values : Array[Double] = []
    for position = csr.row_ptr[row]
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      columns.push(csr.col_indices[position])
      values.push(csr.values[position])
    }
    row_col_indices.push(columns)
    row_values.push(values)
  }
  LILMatrix::{ rows, cols: csr.cols, row_col_indices, row_values, }
}

///|
/// Validates CSR storage and finite values before converting to LIL.
///
/// Malformed CSR returns `Err(DimensionMismatch)`; non-finite stored values
/// return `Err(NumericalBreakdown)`. Empty, rectangular, zero-column, and
/// trailing-empty-column matrices are accepted with their explicit `cols`.
pub fn csr_to_lil_checked(
  csr : SparseMatrix[Double],
) -> Result[LILMatrix, SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  for value in csr.values {
    if !lil_is_finite(value) {
      return Err(NumericalBreakdown)
    }
  }
  Ok(csr_to_lil(csr))
}

///|
/// Converts LIL storage back to CSR.
///
/// Row order, per-row stored column/value order, duplicate coordinates,
/// explicit zeros, and explicit `cols` (including trailing empty columns) are
/// preserved. Malformed LIL storage returns an empty `0 x 0` CSR; use
/// `lil_to_csr_checked` for explicit errors.
pub fn lil_to_csr(lil : LILMatrix) -> SparseMatrix[Double] {
  if !lil_structure_valid(lil) {
    return SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], cols: 0, }
  }
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  for row = 0; row < lil.rows; row = row + 1 {
    let columns = lil.row_col_indices[row]
    let row_values = lil.row_values[row]
    for index = 0; index < columns.length(); index = index + 1 {
      col_indices.push(columns[index])
      values.push(row_values[index])
    }
    row_ptr.push(values.length())
  }
  SparseMatrix::{ values, col_indices, row_ptr, cols: lil.cols, }
}

///|
/// Validates LIL storage and finite values before converting to CSR.
///
/// Structural errors (negative dimensions, mismatched row arrays or per-row
/// lengths, column indices outside `0..<cols`) return
/// `Err(DimensionMismatch)`; non-finite stored values return
/// `Err(NumericalBreakdown)`.
pub fn lil_to_csr_checked(
  lil : LILMatrix,
) -> Result[SparseMatrix[Double], SparseError] {
  match lil_validate(lil) {
    Ok(_) => Ok(lil_to_csr(lil))
    Err(error) => Err(error)
  }
}

///|
/// Sparse matrix-vector product for LIL storage.
///
/// `x` must have length equal to explicit `lil.cols` and contain finite
/// values. Duplicate row coordinates are accumulated by summing all stored
/// entries; non-finite matrix entries, non-finite `x`, non-finite products,
/// or non-finite row sums return `Err(NumericalBreakdown)`. Dimension
/// mismatches or malformed LIL storage return `Err(DimensionMismatch)`.
pub fn spmv_lil(
  lil : LILMatrix,
  x : Array[Double],
) -> Result[Array[Double], SparseError] {
  match lil_validate(lil) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  if x.length() != lil.cols {
    return Err(DimensionMismatch)
  }
  for value in x {
    if !lil_is_finite(value) {
      return Err(NumericalBreakdown)
    }
  }
  let y = Array::make(lil.rows, 0.0)
  for row = 0; row < lil.rows; row = row + 1 {
    let columns = lil.row_col_indices[row]
    let values = lil.row_values[row]
    let mut sum = 0.0
    for index = 0; index < columns.length(); index = index + 1 {
      let product = values[index] * x[columns[index]]
      if !lil_is_finite(product) {
        return Err(NumericalBreakdown)
      }
      sum = sum + product
      if !lil_is_finite(sum) {
        return Err(NumericalBreakdown)
      }
    }
    y[row] = sum
  }
  Ok(y)
}

///|
/// Convenience method form of `csr_to_lil`.
pub fn LILMatrix::from_csr(csr : SparseMatrix[Double]) -> LILMatrix {
  csr_to_lil(csr)
}

///|
/// Convenience method form of `csr_to_lil_checked`.
pub fn LILMatrix::from_csr_checked(
  csr : SparseMatrix[Double],
) -> Result[LILMatrix, SparseError] {
  csr_to_lil_checked(csr)
}

///|
/// Convenience method form of `lil_to_csr`.
pub fn LILMatrix::to_csr(self : LILMatrix) -> SparseMatrix[Double] {
  lil_to_csr(self)
}

///|
/// Convenience method form of `lil_to_csr_checked`.
pub fn LILMatrix::to_csr_checked(
  self : LILMatrix,
) -> Result[SparseMatrix[Double], SparseError] {
  lil_to_csr_checked(self)
}

///|
/// Convenience method form of `spmv_lil`.
pub fn LILMatrix::spmv(
  self : LILMatrix,
  x : Array[Double],
) -> Result[Array[Double], SparseError] {
  spmv_lil(self, x)
}
