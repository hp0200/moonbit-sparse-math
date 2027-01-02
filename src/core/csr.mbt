///|
#derive(Eq, Debug)
pub(all) enum SparseError {
  DimensionMismatch
  NumericalBreakdown
  NotConverged
  StructuralSingular
}

///|
pub extend SparseError with Eq::{equal, not_equal}

///|
pub extend SparseError with Debug::{to_repr}

///|
pub(all) struct SparseMatrix[T] {
  values : Array[T]
  col_indices : Array[Int32]
  row_ptr : Array[Int32]
  cols : Int32
}

///|
pub fn[T : Eq] from_dense(
  matrix : Array[Array[T]],
  zero_val : T,
) -> SparseMatrix[T] {
  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr = [0]
  let mut cols : Int32 = 0

  for i = 0; i < matrix.length(); i = i + 1 {
    let row = matrix[i]
    if row.length() > cols {
      cols = row.length()
    }
    for col_idx, val in row {
      if val != zero_val {
        values.push(val)
        col_indices.push(col_idx)
      }
    }
    row_ptr.push(values.length())
  }

  SparseMatrix::{ values, col_indices, row_ptr, cols, }
}

///|
/// Converts a rectangular dense matrix to CSR after validating row lengths.
///
/// Returns `Err(DimensionMismatch)` when the rows do not all have the same
/// length. Empty matrices and consistently empty rows are accepted, and valid
/// inputs produce the same result as the unchecked `from_dense` conversion.
pub fn[T : Eq] from_dense_checked(
  matrix : Array[Array[T]],
  zero_val : T,
) -> Result[SparseMatrix[T], SparseError] {
  if matrix.length() > 0 {
    let expected_cols = matrix[0].length()
    for row = 1; row < matrix.length(); row = row + 1 {
      if matrix[row].length() != expected_cols {
        return Err(DimensionMismatch)
      }
    }
  }
  Ok(from_dense(matrix, zero_val))
}

///|
/// Validates raw CSR arrays and an explicit logical column count.
///
/// Returns `Err(DimensionMismatch)` for malformed storage, negative `cols`,
/// or any stored column outside `0..<cols`. Valid inputs produce a matrix with
/// the exact supplied arrays and logical column count.
pub fn[T] from_csr_checked(
  values : Array[T],
  col_indices : Array[Int32],
  row_ptr : Array[Int32],
  cols : Int32,
) -> Result[SparseMatrix[T], SparseError] {
  let matrix = SparseMatrix::{ values, col_indices, row_ptr, cols, }
  if !csr_structure_valid(matrix) {
    return Err(DimensionMismatch)
  }
  Ok(matrix)
}

///|
pub fn[T] to_dense(csr : SparseMatrix[T], zero_val : T) -> Array[Array[T]] {
  let rows = csr.row_ptr.length() - 1
  if rows <= 0 {
    return []
  }
  let cols = if csr.cols > 0 { csr.cols } else { 0 }

  let dense : Array[Array[T]] = []
  for i = 0; i < rows; i = i + 1 {
    let row : Array[T] = []
    for j = 0; j < cols; j = j + 1 {
      row.push(zero_val)
    }
    dense.push(row)
  }

  let max_entries = if csr.values.length() < csr.col_indices.length() {
    csr.values.length()
  } else {
    csr.col_indices.length()
  }
  for i = 0; i < rows; i = i + 1 {
    let start = if csr.row_ptr[i] > 0 { csr.row_ptr[i] } else { 0 }
    let mut end = csr.row_ptr[i + 1]
    if end > max_entries {
      end = max_entries
    }
    for k = start; k < end; k = k + 1 {
      let col = csr.col_indices[k]
      if col < 0 || col >= cols {
        continue
      }
      dense[i][col] = csr.values[k]
    }
  }

  dense
}

///|
/// Validates CSR storage before expanding it to a dense matrix.
///
/// Returns `Err(DimensionMismatch)` for empty storage, mismatched value and
/// column-index lengths, invalid or non-monotonic `row_ptr` bounds, or negative
/// column indices. Valid inputs, including empty and rectangular matrices,
/// produce the same result as `to_dense`.
pub fn[T] to_dense_checked(
  csr : SparseMatrix[T],
  zero_val : T,
) -> Result[Array[Array[T]], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  Ok(to_dense(csr, zero_val))
}

///|
/// Returns the explicit logical column count stored on the matrix.
///
/// The returned value is clamped to non-negative values for defensive reads
/// of malformed literals; checked entry points reject negative `cols`.
pub fn[T] cols(csr : SparseMatrix[T]) -> Int32 {
  if csr.cols > 0 {
    csr.cols
  } else {
    0
  }
}

///|
/// Checks whether CSR storage is structurally valid.
///
/// A valid matrix has non-empty `row_ptr` starting at zero, matching
/// `values`/`col_indices` lengths, monotonic non-negative `row_ptr` bounds
/// covering all stored values, and non-negative column indices. Empty and
/// rectangular matrices are accepted, so shared validation can gate checked
/// conversion and analysis entry points.
pub fn[T] csr_structure_valid(csr : SparseMatrix[T]) -> Bool {
  if csr.row_ptr.length() == 0 || csr.cols < 0 {
    return false
  }
  if csr.values.length() != csr.col_indices.length() {
    return false
  }
  let rows = csr.row_ptr.length() - 1
  if csr.row_ptr[0] != 0 || csr.row_ptr[rows] != csr.values.length() {
    return false
  }
  for row = 0; row < rows; row = row + 1 {
    let start = csr.row_ptr[row]
    let end = csr.row_ptr[row + 1]
    if start < 0 || end < start || end > csr.values.length() {
      return false
    }
  }
  for col in csr.col_indices {
    if col < 0 || col >= csr.cols {
      return false
    }
  }
  true
}

///|
fn[T] spmv_input_valid(csr : SparseMatrix[T], x_len : Int32) -> Bool {
  if !csr_structure_valid(csr) {
    return false
  }
  x_len == csr.cols
}

///|
/// Computes `y = A x` for a CSR matrix.
///
/// `x` must have length equal to the explicit logical column count `csr.cols`.
/// Stored column indices must lie in `0..<cols`; malformed CSR storage or a
/// length mismatch returns `Err(DimensionMismatch)`.
pub fn[T : SparseRing] spmv(
  csr : SparseMatrix[T],
  x : Array[T],
) -> Result[Array[T], SparseError] {
  let rows = csr.row_ptr.length() - 1
  if !spmv_input_valid(csr, x.length()) {
    return Err(DimensionMismatch)
  }

  let y : Array[T] = Array::make(rows, Zero::zero())
  for i = 0; i < rows; i = i + 1 {
    let mut sum = Zero::zero()
    for k = csr.row_ptr[i]; k < csr.row_ptr[i + 1]; k = k + 1 {
      let col = csr.col_indices[k]
      sum = sum + csr.values[k] * x[col]
    }
    y[i] = sum
  }

  Ok(y)
}

///|
#warnings("-alert_experimental")
pub fn spmv_simd(
  csr : SparseMatrix[Double],
  x : Array[Double],
) -> Array[Double] {
  let rows = csr.row_ptr.length() - 1
  if !spmv_input_valid(csr, x.length()) {
    return []
  }

  let y : Array[Double] = Array::make(rows, 0.0)
  let zero = @simd.f64x2_const(0.0, 0.0)
  for i = 0; i < rows; i = i + 1 {
    let start = csr.row_ptr[i]
    let end = csr.row_ptr[i + 1]
    let mut acc0 = zero
    let mut acc1 = zero
    let mut k = start

    while k + 3 < end {
      let values0 = @simd.f64x2_const(csr.values[k], csr.values[k + 1])
      let values1 = @simd.f64x2_const(csr.values[k + 2], csr.values[k + 3])
      let x0 = @simd.f64x2_const(
        x[csr.col_indices[k]],
        x[csr.col_indices[k + 1]],
      )
      let x1 = @simd.f64x2_const(
        x[csr.col_indices[k + 2]],
        x[csr.col_indices[k + 3]],
      )
      acc0 = @simd.f64x2_add(acc0, @simd.f64x2_mul(values0, x0))
      acc1 = @simd.f64x2_add(acc1, @simd.f64x2_mul(values1, x1))
      k = k + 4
    }

    let mut sum = @simd.f64x2_extract_lane(acc0, 0) +
      @simd.f64x2_extract_lane(acc0, 1) +
      @simd.f64x2_extract_lane(acc1, 0) +
      @simd.f64x2_extract_lane(acc1, 1)
    while k < end {
      sum = sum + csr.values[k] * x[csr.col_indices[k]]
      k = k + 1
    }
    y[i] = sum
  }

  y
}

///|
/// Computes `y = A x` into a caller-provided vector without allocating.
///
/// Validates CSR storage, explicit column count and output length. Returns
/// `Err(DimensionMismatch)` for malformed dimensions and
/// `Err(NumericalBreakdown)` if any output entry is non-finite.
#warnings("-alert_experimental")
pub fn spmv_into(
  csr : SparseMatrix[Double],
  x : Array[Double],
  y : Array[Double],
) -> Result[Unit, SparseError] {
  let rows = csr.row_ptr.length() - 1
  if !csr_structure_valid(csr) || x.length() < csr.cols || y.length() < rows {
    return Err(DimensionMismatch)
  }
  spmv_into_validated(csr, x, y)
}

///|
/// Computes `y = A x` into `y` assuming CSR structure and vector lengths were
/// validated by the caller. Still verifies that every output entry is finite.
#warnings("-alert_experimental")
pub fn spmv_into_validated(
  csr : SparseMatrix[Double],
  x : Array[Double],
  y : Array[Double],
) -> Result[Unit, SparseError] {
  if csr.row_ptr.length() == 0 {
    return Err(DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  if x.length() < csr.cols || y.length() < rows {
    return Err(DimensionMismatch)
  }
  let zero = @simd.f64x2_const(0.0, 0.0)
  for i = 0; i < rows; i = i + 1 {
    let start = csr.row_ptr[i]
    let end = csr.row_ptr[i + 1]
    if start < 0 || end < start || end > csr.values.length() {
      return Err(DimensionMismatch)
    }
    let mut acc0 = zero
    let mut acc1 = zero
    let mut k = start
    while k + 3 < end {
      let values0 = @simd.f64x2_const(csr.values[k], csr.values[k + 1])
      let values1 = @simd.f64x2_const(csr.values[k + 2], csr.values[k + 3])
      let x0 = @simd.f64x2_const(
        x[csr.col_indices[k]],
        x[csr.col_indices[k + 1]],
      )
      let x1 = @simd.f64x2_const(
        x[csr.col_indices[k + 2]],
        x[csr.col_indices[k + 3]],
      )
      acc0 = @simd.f64x2_add(acc0, @simd.f64x2_mul(values0, x0))
      acc1 = @simd.f64x2_add(acc1, @simd.f64x2_mul(values1, x1))
      k = k + 4
    }
    let mut sum = @simd.f64x2_extract_lane(acc0, 0) +
      @simd.f64x2_extract_lane(acc0, 1) +
      @simd.f64x2_extract_lane(acc1, 0) +
      @simd.f64x2_extract_lane(acc1, 1)
    while k < end {
      sum = sum + csr.values[k] * x[csr.col_indices[k]]
      k = k + 1
    }
    if sum.is_nan() || sum.is_inf() {
      return Err(NumericalBreakdown)
    }
    y[i] = sum
  }
  Ok(())
}

///|
pub fn[T : SparseRing] transpose(csr : SparseMatrix[T]) -> SparseMatrix[T] {
  let rows = csr.row_ptr.length() - 1
  let cols = if csr.cols > 0 { csr.cols } else { 0 }

  let max_entries = if csr.values.length() < csr.col_indices.length() {
    csr.values.length()
  } else {
    csr.col_indices.length()
  }
  let counts = Array::make(cols, 0)
  for i = 0; i < max_entries; i = i + 1 {
    let col = csr.col_indices[i]
    if col >= 0 && col < cols {
      counts[col] = counts[col] + 1
    }
  }

  let t_row_ptr = Array::make(cols + 1, 0)
  for j = 0; j < cols; j = j + 1 {
    t_row_ptr[j + 1] = t_row_ptr[j] + counts[j]
  }

  let next = Array::make(cols, 0)
  let t_values = Array::make(csr.values.length(), Zero::zero())
  let t_col_indices = Array::make(csr.values.length(), 0)

  for i = 0; i < rows; i = i + 1 {
    let start = if csr.row_ptr[i] > 0 { csr.row_ptr[i] } else { 0 }
    let mut end = csr.row_ptr[i + 1]
    if end > max_entries {
      end = max_entries
    }
    for k = start; k < end; k = k + 1 {
      let col = csr.col_indices[k]
      if col < 0 || col >= cols {
        continue
      }
      let pos = t_row_ptr[col] + next[col]
      if pos >= 0 && pos < csr.values.length() {
        t_values[pos] = csr.values[k]
        t_col_indices[pos] = i
      }
      next[col] = next[col] + 1
    }
  }

  let result_cols = if rows > 0 { rows } else { 0 }
  SparseMatrix::{
    values: t_values,
    col_indices: t_col_indices,
    row_ptr: t_row_ptr,
    cols: result_cols,
  }
}

///|
/// Validates CSR storage before transposing it.
///
/// Returns `Err(DimensionMismatch)` for malformed CSR storage (empty
/// `row_ptr`, mismatched lengths, non-monotonic row bounds, or negative
/// columns). Valid inputs, including empty and rectangular matrices, produce
/// the same result as `transpose`.
pub fn[T : SparseRing] transpose_checked(
  csr : SparseMatrix[T],
) -> Result[SparseMatrix[T], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  Ok(transpose(csr))
}
