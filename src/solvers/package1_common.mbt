///|
fn pkg1_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn pkg1_dot(a : Array[Double], b : Array[Double]) -> Double {
  let mut sum = 0.0
  for i = 0; i < a.length(); i = i + 1 {
    sum = sum + a[i] * b[i]
  }
  sum
}

///|
fn pkg1_norm_sq(a : Array[Double]) -> Double {
  pkg1_dot(a, a)
}

///|
fn pkg1_norm(a : Array[Double]) -> Double {
  pkg1_norm_sq(a).sqrt()
}

///|
fn pkg1_noop_iteration(_info : SolverIteration) -> Unit {
  ()
}

///|
fn pkg1_emit(
  callback : (SolverIteration) -> Unit,
  iteration : Int32,
  residual_norm : Double,
  b_norm : Double,
) -> Unit {
  let relative = if b_norm > 0.0 { residual_norm / b_norm } else { 0.0 }
  callback(SolverIteration::{
    iteration,
    residual_norm,
    relative_residual: relative,
  })
}

///|
/// Validates a square CSR matrix and a right-hand side for the new iterative
/// solvers. A valid `0 x 0` system is accepted and returns `Ok(0)`.
fn pkg1_validate_square(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[Int32, @core.SparseError] {
  if !pkg1_is_finite(tol) || tol <= 0.0 || max_iter <= 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if a.row_ptr.length() == 0 || a.values.length() != a.col_indices.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let n = a.row_ptr.length() - 1
  if n < 0 || b.length() != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if a.cols != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if a.row_ptr[0] != 0 || a.row_ptr[n] != a.values.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  for row = 0; row < n; row = row + 1 {
    let start = a.row_ptr[row]
    let end = a.row_ptr[row + 1]
    if start < 0 || end < start || end > a.values.length() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for position = 0; position < a.values.length(); position = position + 1 {
    let col = a.col_indices[position]
    if col < 0 || col >= n {
      return Err(@core.SparseError::DimensionMismatch)
    }
    if !pkg1_is_finite(a.values[position]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in b {
    if !pkg1_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(n)
}

///|
/// Validates a rectangular CSR matrix and right-hand side. Returns
/// `Ok((rows, cols))`; empty `0 x n`, `m x 0` and `0 x 0` systems are valid.
fn pkg1_validate_rect(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
) -> Result[(Int32, Int32), @core.SparseError] {
  if !pkg1_is_finite(tol) || tol <= 0.0 || max_iter <= 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if a.row_ptr.length() == 0 || a.values.length() != a.col_indices.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let rows = a.row_ptr.length() - 1
  if rows < 0 || a.cols < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if b.length() != rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if a.row_ptr[0] != 0 || a.row_ptr[rows] != a.values.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  for row = 0; row < rows; row = row + 1 {
    let start = a.row_ptr[row]
    let end = a.row_ptr[row + 1]
    if start < 0 || end < start || end > a.values.length() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for position = 0; position < a.values.length(); position = position + 1 {
    let col = a.col_indices[position]
    if col < 0 || col >= a.cols {
      return Err(@core.SparseError::DimensionMismatch)
    }
    if !pkg1_is_finite(a.values[position]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in b {
    if !pkg1_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok((rows, a.cols))
}

///|
/// Validates a square CSR matrix without tolerance/right-hand-side arguments.
fn pkg1_validate_matrix_square(
  a : @core.SparseMatrix[Double],
) -> Result[Int32, @core.SparseError] {
  if a.row_ptr.length() == 0 || a.values.length() != a.col_indices.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let n = a.row_ptr.length() - 1
  if n < 0 || a.cols != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if a.row_ptr[0] != 0 || a.row_ptr[n] != a.values.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  for row = 0; row < n; row = row + 1 {
    let start = a.row_ptr[row]
    let end = a.row_ptr[row + 1]
    if start < 0 || end < start || end > a.values.length() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for position = 0; position < a.values.length(); position = position + 1 {
    let col = a.col_indices[position]
    if col < 0 || col >= n {
      return Err(@core.SparseError::DimensionMismatch)
    }
    if !pkg1_is_finite(a.values[position]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(n)
}

///|
/// Sparse matrix-vector product for an already validated matrix and vector.
fn pkg1_spmv(
  a : @core.SparseMatrix[Double],
  x : Array[Double],
  rows : Int32,
) -> Array[Double] {
  let y = Array::make(rows, 0.0)
  for row = 0; row < rows; row = row + 1 {
    let mut sum = 0.0
    for position = a.row_ptr[row]
        position < a.row_ptr[row + 1]
        position = position + 1 {
      sum = sum + a.values[position] * x[a.col_indices[position]]
    }
    y[row] = sum
  }
  y
}

///|
/// Sparse transpose matrix-vector product `A^T y` for an `m x n` CSR matrix.
fn pkg1_transpose_mul(
  a : @core.SparseMatrix[Double],
  y : Array[Double],
  rows : Int32,
) -> Array[Double] {
  let result = Array::make(a.cols, 0.0)
  for row = 0; row < rows; row = row + 1 {
    let row_value = y[row]
    for position = a.row_ptr[row]
        position < a.row_ptr[row + 1]
        position = position + 1 {
      let col = a.col_indices[position]
      result[col] = result[col] + a.values[position] * row_value
    }
  }
  result
}

///|
/// Computes `||b - A x||_2` for a validated square matrix and checks finiteness.
fn pkg1_residual_norm(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x : Array[Double],
  n : Int32,
) -> Result[Double, @core.SparseError] {
  if x.length() != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let ax = pkg1_spmv(a, x, n)
  let mut squared = 0.0
  for i = 0; i < n; i = i + 1 {
    let difference = b[i] - ax[i]
    if !pkg1_is_finite(difference) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    squared = squared + difference * difference
  }
  if !pkg1_is_finite(squared) || squared < 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let value = squared.sqrt()
  if !pkg1_is_finite(value) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(value)
}

///|
/// Computes `||b - A x||_2` for a validated rectangular matrix.
fn pkg1_rect_residual_norm(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x : Array[Double],
  rows : Int32,
  cols : Int32,
) -> Result[(Double, Array[Double]), @core.SparseError] {
  if x.length() != cols {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let ax = pkg1_spmv(a, x, rows)
  let residual = Array::make(rows, 0.0)
  let mut squared = 0.0
  for i = 0; i < rows; i = i + 1 {
    let difference = b[i] - ax[i]
    if !pkg1_is_finite(difference) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    residual[i] = difference
    squared = squared + difference * difference
  }
  if !pkg1_is_finite(squared) || squared < 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let value = squared.sqrt()
  if !pkg1_is_finite(value) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok((value, residual))
}

///|
fn pkg1_validate_x0(
  x0 : Array[Double],
  n : Int32,
) -> Result[Unit, @core.SparseError] {
  if x0.length() != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in x0 {
    if !pkg1_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(())
}
