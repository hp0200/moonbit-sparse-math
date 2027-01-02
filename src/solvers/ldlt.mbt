///|
fn ldlt_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
/// Dense factors and symmetric permutation satisfying
/// `P A P^T = L D L^T`.
pub struct LDLTFactors {
  size : Int32
  permutation : Array[Int32]
  lower : Array[Array[Double]]
  diagonal : Array[Double]
  block_offdiag : Array[Double]
  block_size : Array[Int32]
  pivot_tolerance : Double
}

///|
fn ldlt_validate(
  a : @core.SparseMatrix[Double],
) -> Result[(Int32, Array[Array[Double]], Double), @core.SparseError] {
  if a.row_ptr.length() == 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if a.values.length() != a.col_indices.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let n = a.row_ptr.length() - 1
  if a.cols != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if a.row_ptr[0] != 0 || a.row_ptr[n] != a.values.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }

  let dense : Array[Array[Double]] = []
  for _row = 0; _row < n; _row = _row + 1 {
    dense.push(Array::make(n, 0.0))
  }
  let mut scale = 0.0
  for row = 0; row < n; row = row + 1 {
    let start = a.row_ptr[row]
    let end = a.row_ptr[row + 1]
    if start < 0 || end < start || end > a.values.length() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for position = start; position < end; position = position + 1 {
      let col = a.col_indices[position]
      if col < 0 || col >= n {
        return Err(@core.SparseError::DimensionMismatch)
      }
      let value = a.values[position]
      if !ldlt_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      dense[row][col] = dense[row][col] + value
      if !ldlt_is_finite(dense[row][col]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      let magnitude = value.abs()
      if magnitude > scale {
        scale = magnitude
      }
    }
  }

  let symmetry_tolerance = scale * 1.0e-12
  for row = 0; row < n; row = row + 1 {
    for col = 0; col < row; col = col + 1 {
      if (dense[row][col] - dense[col][row]).abs() > symmetry_tolerance {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      let average = 0.5 * (dense[row][col] + dense[col][row])
      if !ldlt_is_finite(average) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      dense[row][col] = average
      dense[col][row] = average
    }
  }
  Ok((n, dense, scale))
}

///|
fn ldlt_swap_symmetric(
  matrix : Array[Array[Double]],
  permutation : Array[Int32],
  lower : Array[Array[Double]],
  active_start : Int32,
  first : Int32,
  second : Int32,
) -> Unit {
  if first == second {
    return
  }
  let saved_perm = permutation[first]
  permutation[first] = permutation[second]
  permutation[second] = saved_perm
  for index = 0; index < matrix.length(); index = index + 1 {
    let row_swap = matrix[first][index]
    matrix[first][index] = matrix[second][index]
    matrix[second][index] = row_swap
  }
  for index = 0; index < matrix.length(); index = index + 1 {
    let col_swap = matrix[index][first]
    matrix[index][first] = matrix[index][second]
    matrix[index][second] = col_swap
  }
  for col = 0; col < active_start; col = col + 1 {
    let factor_swap = lower[first][col]
    lower[first][col] = lower[second][col]
    lower[second][col] = factor_swap
  }
}

///|
/// Factors a real symmetric indefinite matrix as `P A P^T = L D L^T`.
///
/// Complete symmetric pivoting selects 1x1 or 2x2 diagonal blocks for
/// numerical stability. Zero or non-finite pivots, non-symmetric matrices, and
/// malformed sparse storage return `Err`; no arithmetic panic is raised.
pub fn ldlt_factor(
  a : @core.SparseMatrix[Double],
) -> Result[LDLTFactors, @core.SparseError] {
  let (n, work, scale) = match ldlt_validate(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let permutation : Array[Int32] = Array::make(n, 0)
  for index = 0; index < n; index = index + 1 {
    permutation[index] = index
  }
  let lower : Array[Array[Double]] = []
  for _row = 0; _row < n; _row = _row + 1 {
    lower.push(Array::make(n, 0.0))
  }
  let diagonal : Array[Double] = Array::make(n, 0.0)
  let block_offdiag : Array[Double] = Array::make(n, 0.0)
  let block_size : Array[Int32] = Array::make(n, 0)
  let pivot_tolerance = scale * 1.0e-14
  if n == 0 {
    return Ok(LDLTFactors::{
      size: n,
      permutation,
      lower,
      diagonal,
      block_offdiag,
      block_size,
      pivot_tolerance,
    })
  }

  let pivot_alpha = 0.6403882032022076
  let mut step = 0
  while step < n {
    let mut max_diag = 0.0
    let mut max_diag_index = step
    for index = step; index < n; index = index + 1 {
      let magnitude = work[index][index].abs()
      if magnitude > max_diag {
        max_diag = magnitude
        max_diag_index = index
      }
    }

    let mut max_offdiag = 0.0
    let mut max_row = step
    let mut max_col = step
    for row = step + 1; row < n; row = row + 1 {
      for col = step; col < row; col = col + 1 {
        let magnitude = work[row][col].abs()
        if magnitude > max_offdiag {
          max_offdiag = magnitude
          max_row = row
          max_col = col
        }
      }
    }

    if max_diag <= pivot_tolerance && max_offdiag <= pivot_tolerance {
      return Err(@core.SparseError::NumericalBreakdown)
    }

    let use_single_pivot = max_offdiag <= pivot_tolerance ||
      (max_diag > pivot_tolerance && max_diag >= pivot_alpha * max_offdiag)
    if use_single_pivot {
      ldlt_swap_symmetric(work, permutation, lower, step, step, max_diag_index)
      let pivot = work[step][step]
      if !ldlt_is_finite(pivot) || pivot.abs() <= pivot_tolerance {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      lower[step][step] = 1.0
      diagonal[step] = pivot
      block_size[step] = 1
      block_offdiag[step] = 0.0

      for row = step + 1; row < n; row = row + 1 {
        let multiplier = work[row][step] / pivot
        if !ldlt_is_finite(multiplier) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        lower[row][step] = multiplier
      }

      for row = step + 1; row < n; row = row + 1 {
        let row_multiplier = lower[row][step]
        for col = step + 1; col <= row; col = col + 1 {
          let updated = work[row][col] -
            row_multiplier * pivot * lower[col][step]
          if !ldlt_is_finite(updated) {
            return Err(@core.SparseError::NumericalBreakdown)
          }
          work[row][col] = updated
          work[col][row] = updated
        }
      }
      step = step + 1
    } else {
      ldlt_swap_symmetric(work, permutation, lower, step, step, max_col)
      ldlt_swap_symmetric(work, permutation, lower, step, step + 1, max_row)
      let block_a = work[step][step]
      let block_b = work[step][step + 1]
      let block_c = work[step + 1][step + 1]
      let determinant = block_a * block_c - block_b * block_b
      let block_scale = block_a.abs().max(block_b.abs()).max(block_c.abs())
      if !ldlt_is_finite(determinant) ||
        !ldlt_is_finite(block_scale) ||
        block_scale <= 0.0 ||
        determinant.abs() <= block_scale * block_scale * 1.0e-14 {
        return Err(@core.SparseError::NumericalBreakdown)
      }

      lower[step][step] = 1.0
      lower[step + 1][step + 1] = 1.0
      lower[step + 1][step] = 0.0
      diagonal[step] = block_a
      diagonal[step + 1] = block_c
      block_offdiag[step] = block_b
      block_offdiag[step + 1] = 0.0
      block_size[step] = 2
      block_size[step + 1] = 0

      for row = step + 2; row < n; row = row + 1 {
        let upper_first = work[row][step]
        let upper_second = work[row][step + 1]
        let first_multiplier = (upper_first * block_c - upper_second * block_b) /
          determinant
        let second_multiplier = (
            -upper_first * block_b + upper_second * block_a
          ) /
          determinant
        if !ldlt_is_finite(first_multiplier) ||
          !ldlt_is_finite(second_multiplier) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        lower[row][step] = first_multiplier
        lower[row][step + 1] = second_multiplier
      }

      for row = step + 2; row < n; row = row + 1 {
        let row_first = lower[row][step]
        let row_second = lower[row][step + 1]
        for col = step + 2; col <= row; col = col + 1 {
          let col_first = lower[col][step]
          let col_second = lower[col][step + 1]
          let block_product = row_first *
            (block_a * col_first + block_b * col_second) +
            row_second * (block_b * col_first + block_c * col_second)
          let updated = work[row][col] - block_product
          if !ldlt_is_finite(updated) {
            return Err(@core.SparseError::NumericalBreakdown)
          }
          work[row][col] = updated
          work[col][row] = updated
        }
      }
      step = step + 2
    }
  }

  Ok(LDLTFactors::{
    size: n,
    permutation,
    lower,
    diagonal,
    block_offdiag,
    block_size,
    pivot_tolerance,
  })
}

///|
fn ldlt_solve_factors(
  factors : LDLTFactors,
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let n = factors.size
  if b.length() != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in b {
    if !ldlt_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  if n == 0 {
    return Ok([])
  }

  let y : Array[Double] = Array::make(n, 0.0)
  for row = 0; row < n; row = row + 1 {
    let mut sum = b[factors.permutation[row]]
    for col = 0; col < row; col = col + 1 {
      sum = sum - factors.lower[row][col] * y[col]
    }
    if !ldlt_is_finite(sum) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    y[row] = sum
  }

  let z : Array[Double] = Array::make(n, 0.0)
  let mut index = 0
  while index < n {
    if factors.block_size[index] == 2 {
      let block_a = factors.diagonal[index]
      let block_b = factors.block_offdiag[index]
      let block_c = factors.diagonal[index + 1]
      let determinant = block_a * block_c - block_b * block_b
      let block_scale = block_a.abs().max(block_b.abs()).max(block_c.abs())
      if !ldlt_is_finite(determinant) ||
        block_scale <= 0.0 ||
        determinant.abs() <= block_scale * block_scale * 1.0e-14 {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      let rhs_first = y[index]
      let rhs_second = y[index + 1]
      let first_solution = (block_c * rhs_first - block_b * rhs_second) /
        determinant
      let second_solution = (-block_b * rhs_first + block_a * rhs_second) /
        determinant
      if !ldlt_is_finite(first_solution) || !ldlt_is_finite(second_solution) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      z[index] = first_solution
      z[index + 1] = second_solution
      index = index + 2
    } else {
      let pivot = factors.diagonal[index]
      if !ldlt_is_finite(pivot) || pivot.abs() <= factors.pivot_tolerance {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      let solution = y[index] / pivot
      if !ldlt_is_finite(solution) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      z[index] = solution
      index = index + 1
    }
  }

  let x : Array[Double] = Array::make(n, 0.0)
  let mut row = n - 1
  while row >= 0 {
    let mut sum = z[row]
    for col = row + 1; col < n; col = col + 1 {
      sum = sum - factors.lower[col][row] * x[col]
    }
    if !ldlt_is_finite(sum) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    x[row] = sum
    row = row - 1
  }

  let solution : Array[Double] = Array::make(n, 0.0)
  for position = 0; position < n; position = position + 1 {
    solution[factors.permutation[position]] = x[position]
  }
  Ok(solution)
}

///|
/// Solves `A x = b` for a real symmetric indefinite matrix using LDL^T.
pub fn ldlt_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let factors = match ldlt_factor(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  ldlt_solve_factors(factors, b)
}

///|
/// Solves a right-hand side with a previously computed LDL^T factorization.
pub fn LDLTFactors::solve(
  self : LDLTFactors,
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  ldlt_solve_factors(self, b)
}

///|
/// LinearSolver adapter backed by symmetric indefinite LDL^T factorization.
pub struct LDLTSolver {}

///|
pub fn LDLTSolver::new() -> LDLTSolver {
  LDLTSolver::{ }
}

///|
pub fn LDLTSolver::default() -> LDLTSolver {
  LDLTSolver::new()
}

///|
pub impl LinearSolver for LDLTSolver with fn solve(
  _self : LDLTSolver,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  ldlt_solve(a, b)
}

///|
/// Cached symbolic description for symmetric indefinite LDL^T factorization.
/// Complete pivoting in the numeric phase is value-dependent, so the symbolic
/// plan captures the validated dimension, canonical row pattern and a
/// structural fingerprint used to reject stale reuse.
pub struct LDLTSymbolicPlan {
  n : Int32
  pattern_nnz : Int32
  row_ptr : Array[Int32]
  col_indices : Array[Int32]
  structural_fingerprint : Int64
}

///|
pub fn LDLTSymbolicPlan::size(self : LDLTSymbolicPlan) -> Int32 {
  self.n
}

///|
pub fn LDLTSymbolicPlan::pattern_nnz(self : LDLTSymbolicPlan) -> Int32 {
  self.pattern_nnz
}

///|
fn ldlt_structural_fingerprint(a : @core.SparseMatrix[Double]) -> Int64 {
  let mut hash = 1469598103934665603L
  if a.row_ptr.length() == 0 {
    return hash
  }
  let rows = a.row_ptr.length() - 1
  let mix = fn(hash : Int64, value : Int64) -> Int64 {
    ((hash ^ value) * 1099511628211L) & 0x3FFF_FFFF_FFFF_FFFFL
  }
  hash = mix(hash, rows.to_int64())
  hash = mix(hash, a.cols.to_int64())
  hash = mix(hash, a.row_ptr.length().to_int64())
  hash = mix(hash, a.col_indices.length().to_int64())
  for value in a.row_ptr {
    hash = mix(hash, value.to_int64())
  }
  for value in a.col_indices {
    hash = mix(hash, value.to_int64())
  }
  hash
}

///|
/// Symbolic phase for LDL^T: validates square CSR structure and canonicalizes
/// the row sparsity pattern (sorted unique column indices) without numeric
/// pivoting.
pub fn ldlt_symbolic(
  a : @core.SparseMatrix[Double],
) -> Result[LDLTSymbolicPlan, @core.SparseError] {
  if a.row_ptr.length() == 0 || a.values.length() != a.col_indices.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let n = a.row_ptr.length() - 1
  if a.cols != n || a.row_ptr[0] != 0 || a.row_ptr[n] != a.values.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if n == 0 {
    return Ok(LDLTSymbolicPlan::{
      n: 0,
      pattern_nnz: 0,
      row_ptr: [0],
      col_indices: [],
      structural_fingerprint: ldlt_structural_fingerprint(a),
    })
  }
  let row_ptr = Array::make(n + 1, 0)
  let col_indices : Array[Int32] = []
  for row = 0; row < n; row = row + 1 {
    let start = a.row_ptr[row]
    let end = a.row_ptr[row + 1]
    if start < 0 || end < start || end > a.values.length() {
      return Err(@core.SparseError::DimensionMismatch)
    }
    let entries : Array[Int32] = []
    for position = start; position < end; position = position + 1 {
      let col = a.col_indices[position]
      if col < 0 || col >= n {
        return Err(@core.SparseError::DimensionMismatch)
      }
      entries.push(col)
    }
    entries.sort_by((left, right) => left.compare(right))
    for index = 0; index < entries.length(); index = index + 1 {
      if index == 0 || entries[index] != entries[index - 1] {
        col_indices.push(entries[index])
      }
    }
    row_ptr[row + 1] = col_indices.length()
  }
  Ok(LDLTSymbolicPlan::{
    n,
    pattern_nnz: col_indices.length(),
    row_ptr,
    col_indices,
    structural_fingerprint: ldlt_structural_fingerprint(a),
  })
}

///|
/// Numeric LDL^T factorization guided by a previously computed symbolic plan.
/// The plan must match the current matrix's structure; complete pivoting then
/// runs with the current finite numeric values.
pub fn ldlt_numeric_with_symbolic(
  a : @core.SparseMatrix[Double],
  plan : LDLTSymbolicPlan,
) -> Result[LDLTFactors, @core.SparseError] {
  if a.row_ptr.length() == 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let n = a.row_ptr.length() - 1
  if n != plan.n ||
    a.cols != n ||
    ldlt_structural_fingerprint(a) != plan.structural_fingerprint ||
    plan.row_ptr.length() != n + 1 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  ldlt_factor(a)
}
