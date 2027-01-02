///|
fn numeric_cholesky_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
/// Computes the numeric lower-triangular Cholesky factor of an SPD matrix.
///
/// The symbolic pattern is computed first and reused as the exact storage
/// layout for the numeric factor. Rows of `L` are then filled from left to
/// right using previously computed rows. The function returns
/// `NumericalBreakdown` before taking a square root of a non-positive pivot or
/// propagating a non-finite intermediate value.
/// `ordered = true` uses the deterministic minimum-degree ordering exposed by
/// `cholesky_ordering`; explicit non-empty `permutation` takes precedence.
pub fn numeric_cholesky(
  a : @core.SparseMatrix[Double],
  ordered~ : Bool = false,
  permutation~ : Array[Int32] = [],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  numeric_cholesky_with_options(a, ordered, permutation)
}

///|
fn numeric_cholesky_from_pattern(
  a : @core.SparseMatrix[Double],
  pattern : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  let n = pattern.row_ptr.length() - 1
  let values : Array[Double] = Array::make(pattern.values.length(), 0.0)
  let factor = @core.SparseMatrix::{
    values,
    col_indices: pattern.col_indices,
    row_ptr: pattern.row_ptr,
    cols: n,
  }
  if n == 0 {
    return Ok(factor)
  }

  let row_slot : Array[Int32] = Array::make(n, -1)
  let row_stamp : Array[Int32] = Array::make(n, -1)
  let input_row_values : Array[Double] = Array::make(n, 0.0)
  let input_row_stamp : Array[Int32] = Array::make(n, -1)

  for row = 0; row < n; row = row + 1 {
    for position = a.row_ptr[row]
        position < a.row_ptr[row + 1]
        position = position + 1 {
      let col = a.col_indices[position]
      if input_row_stamp[col] != row {
        input_row_stamp[col] = row
        input_row_values[col] = 0.0
      }
      input_row_values[col] = input_row_values[col] + a.values[position]
    }

    let start = factor.row_ptr[row]
    let end = factor.row_ptr[row + 1]
    let diagonal_position = end - 1
    for position = start; position < end; position = position + 1 {
      let col = factor.col_indices[position]
      row_stamp[col] = row
      row_slot[col] = position
    }

    for position = start; position < diagonal_position; position = position + 1 {
      let col = factor.col_indices[position]
      let mut sum = if input_row_stamp[col] == row {
        input_row_values[col]
      } else {
        0.0
      }
      let pivot_position = factor.row_ptr[col + 1] - 1
      for entry = factor.row_ptr[col]; entry < pivot_position; entry = entry + 1 {
        let previous = factor.col_indices[entry]
        if row_stamp[previous] == row {
          sum = sum - values[row_slot[previous]] * values[entry]
        }
      }

      let pivot = values[pivot_position]
      if !numeric_cholesky_is_finite(pivot) || pivot <= 0.0 {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      values[position] = sum / pivot
      if !numeric_cholesky_is_finite(values[position]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }

    let mut diagonal = if input_row_stamp[row] == row {
      input_row_values[row]
    } else {
      0.0
    }
    for position = start; position < diagonal_position; position = position + 1 {
      diagonal = diagonal - values[position] * values[position]
    }
    if !numeric_cholesky_is_finite(diagonal) || diagonal <= 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let root = diagonal.sqrt()
    if !numeric_cholesky_is_finite(root) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    values[diagonal_position] = root
  }

  Ok(factor)
}

///|
/// Solves `A x = b` by sparse Cholesky factorization and triangular solves.
///
/// The forward solve traverses the lower-triangular factor row by row. The
/// backward solve uses the transpose of `L`, whose rows expose the upper
/// triangular system `L^T x = y` directly. A structurally singular sparsity
/// pattern is rejected before numeric factorization begins.
pub fn cholesky_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  if a.row_ptr.length() == 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let n = a.row_ptr.length() - 1
  if b.length() != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in b {
    if !numeric_cholesky_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  if is_structurally_singular(a) {
    return Err(@core.SparseError::StructuralSingular)
  }

  match cholesky_solve_ordered(a, b, n) {
    Ok(solution) => Ok(solution)
    Err(@core.SparseError::NumericalBreakdown) =>
      cholesky_solve_natural(a, b, n)
    Err(error) => Err(error)
  }
}

///|
/// Numeric Cholesky factorization using a caller-supplied symbolic factor
/// pattern (for example from `SymbolicPlan::cholesky_pattern`). The symbolic
/// phase is not recomputed; `pattern` must be a valid lower-triangular factor
/// layout with the same dimension and value count as its column pattern.
pub fn numeric_cholesky_with_pattern(
  a : @core.SparseMatrix[Double],
  pattern : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  if a.row_ptr.length() == 0 || pattern.row_ptr.length() != a.row_ptr.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let n = a.row_ptr.length() - 1
  if pattern.cols != n ||
    a.cols != n ||
    pattern.values.length() != pattern.col_indices.length() ||
    pattern.row_ptr[0] != 0 ||
    pattern.row_ptr[n] != pattern.col_indices.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for index = 0; index < pattern.values.length(); index = index + 1 {
    if pattern.values[index] != 0.0 {
      return Err(@core.SparseError::DimensionMismatch)
    }
  }
  numeric_cholesky_from_pattern(a, pattern)
}

///|
fn cholesky_solve_with_factor_sized(
  n : Int32,
  factor : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let y : Array[Double] = Array::make(n, 0.0)
  for row = 0; row < n; row = row + 1 {
    let start = factor.row_ptr[row]
    let diagonal_position = factor.row_ptr[row + 1] - 1
    let mut sum = b[row]
    for position = start; position < diagonal_position; position = position + 1 {
      sum = sum - factor.values[position] * y[factor.col_indices[position]]
    }
    let diagonal = factor.values[diagonal_position]
    if !numeric_cholesky_is_finite(diagonal) || diagonal <= 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    y[row] = sum / diagonal
    if !numeric_cholesky_is_finite(y[row]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }

  let upper = @core.transpose(factor)
  let x : Array[Double] = Array::make(n, 0.0)
  let mut row = n - 1
  while row >= 0 {
    let start = upper.row_ptr[row]
    let end = upper.row_ptr[row + 1]
    let diagonal = upper.values[start]
    if !numeric_cholesky_is_finite(diagonal) || diagonal <= 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let mut sum = y[row]
    for position = start + 1; position < end; position = position + 1 {
      sum = sum - upper.values[position] * x[upper.col_indices[position]]
    }
    x[row] = sum / diagonal
    if !numeric_cholesky_is_finite(x[row]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    row = row - 1
  }
  Ok(x)
}

///|
/// Solves `L L^T x = b` using a previously computed sparse Cholesky factor.
pub fn cholesky_solve_with_factor(
  factor : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  if factor.row_ptr.length() == 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let n = factor.row_ptr.length() - 1
  if factor.cols != n ||
    factor.values.length() != factor.col_indices.length() ||
    b.length() != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  cholesky_solve_with_factor_sized(n, factor, b)
}

///|
/// Solves multiple right-hand sides with one sparse Cholesky factor.
pub fn cholesky_solve_many_with_factor(
  factor : @core.SparseMatrix[Double],
  rhs : Array[Array[Double]],
) -> Result[Array[Array[Double]], @core.SparseError] {
  let solutions : Array[Array[Double]] = []
  for column in rhs {
    match cholesky_solve_with_factor(factor, column) {
      Ok(value) => solutions.push(value)
      Err(error) => return Err(error)
    }
  }
  Ok(solutions)
}
