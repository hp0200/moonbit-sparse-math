///|
/// Sparse LU factors with partial pivoting satisfying `P A = L U`.
///
/// The factor is built by a Gilbert-Peierls-style left-looking sparse LU
/// algorithm: the input CSR matrix is converted to compressed sparse columns,
/// each column solve uses depth-first search reachability over previously
/// computed L columns followed by a topological (increasing pivot-order)
/// triangular update, and the pivot is chosen with partial pivoting among the
/// remaining unpivoted rows. Only sparse rows/columns of L and U are stored;
/// no dense `n x n` matrix is formed. `perm[row]` is the original row placed
/// at factor row `row`, so `(P b)[row] = b[perm[row]]`.
pub struct SparseLUFactors {
  n : Int32
  perm : Array[Int32]
  inv_perm : Array[Int32]
  l_row_ptr : Array[Int32]
  l_row_col : Array[Int32]
  l_row_val : Array[Double]
  u_row_ptr : Array[Int32]
  u_row_col : Array[Int32]
  u_row_val : Array[Double]
  l_col_ptr : Array[Int32]
  l_col_row : Array[Int32]
  l_col_val : Array[Double]
  u_col_ptr : Array[Int32]
  u_col_row : Array[Int32]
  u_col_val : Array[Double]
  u_diag : Array[Double]
}

///|
fn slu_flatten(
  entries : Array[Array[(Int32, Double)]],
) -> (Array[Int32], Array[Int32], Array[Double]) {
  let ptr = Array::make(entries.length() + 1, 0)
  let cols : Array[Int32] = []
  let vals : Array[Double] = []
  for i = 0; i < entries.length(); i = i + 1 {
    for item in entries[i] {
      cols.push(item.0)
      vals.push(item.1)
    }
    ptr[i + 1] = cols.length()
  }
  (ptr, cols, vals)
}

///|
fn slu_empty_factors() -> SparseLUFactors {
  SparseLUFactors::{
    n: 0,
    perm: [],
    inv_perm: [],
    l_row_ptr: [0],
    l_row_col: [],
    l_row_val: [],
    u_row_ptr: [0],
    u_row_col: [],
    u_row_val: [],
    l_col_ptr: [0],
    l_col_row: [],
    l_col_val: [],
    u_col_ptr: [0],
    u_col_row: [],
    u_col_val: [],
    u_diag: [],
  }
}

///|
/// Factors a general real sparse matrix with Gilbert-Peierls sparse LU and
/// partial pivoting. Square finite CSR is required; malformed dimensions
/// return `DimensionMismatch` (where applicable) or `NumericalBreakdown`,
/// and zero/non-finite/singular pivots return `NumericalBreakdown`.
pub fn sparse_lu_numeric(
  a : @core.SparseMatrix[Double],
  plan : SparseLUSymbolicPlan,
) -> Result[SparseLUFactors, @core.SparseError] {
  let n = match pkg1_validate_matrix_square(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if n != plan.n ||
    plan.nnz != a.values.length() ||
    plan.col_ptr.length() != n + 1 ||
    plan.row_indices.length() != plan.nnz ||
    plan.value_positions.length() != plan.nnz ||
    slu_structural_fingerprint(a) != plan.structural_fingerprint {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if n == 0 {
    return Ok(slu_empty_factors())
  }
  let mut max_abs = 0.0
  for value in a.values {
    let magnitude = value.abs()
    if magnitude > max_abs {
      max_abs = magnitude
    }
  }
  let pivot_tolerance = if max_abs > 0.0 { max_abs * 1.0e-14 } else { 1.0e-300 }
  let col_ptr = plan.col_ptr
  let a_rows = plan.row_indices
  let l_cols_orig : Array[Array[(Int32, Double)]] = []
  let u_row_entries : Array[Array[(Int32, Double)]] = []
  let u_col_entries : Array[Array[(Int32, Double)]] = []
  for _i = 0; _i < n; _i = _i + 1 {
    let l_col : Array[(Int32, Double)] = []
    let u_row : Array[(Int32, Double)] = []
    let u_col : Array[(Int32, Double)] = []
    l_cols_orig.push(l_col)
    u_row_entries.push(u_row)
    u_col_entries.push(u_col)
  }
  let pivots = Array::make(n, -1)
  let inv_perm = Array::make(n, -1)
  let u_diag = Array::make(n, 0.0)
  let x = Array::make(n, 0.0)
  let stamp = Array::make(n, -1)
  let active_mark = Array::make(n, -1)
  let dfs_stack = Array::make(n, 0)
  for k = 0; k < n; k = k + 1 {
    let touched : Array[Int32] = []
    for position = col_ptr[k]
        position < col_ptr[k + 1]
        position = position + 1 {
      let row = a_rows[position]
      let value = a.values[plan.value_positions[position]]
      if stamp[row] != k {
        stamp[row] = k
        x[row] = 0.0
        touched.push(row)
      }
      x[row] = x[row] + value
      if !pkg1_is_finite(x[row]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    // DFS reachability over already computed L columns: rows of L columns that
    // have since become pivots define forward edges m -> pivot(m).
    let active_list : Array[Int32] = []
    let mut stack_top = 0
    for row in touched {
      let pivot_pos = inv_perm[row]
      if pivot_pos >= 0 && pivot_pos < k && stamp[row] == k && x[row] != 0.0 {
        if active_mark[pivot_pos] != k {
          active_mark[pivot_pos] = k
          active_list.push(pivot_pos)
          dfs_stack[stack_top] = pivot_pos
          stack_top = stack_top + 1
        }
      }
    }
    while stack_top > 0 {
      stack_top = stack_top - 1
      let m = dfs_stack[stack_top]
      for item in l_cols_orig[m] {
        let row = item.0
        let pivot_pos = inv_perm[row]
        if pivot_pos >= 0 && pivot_pos < k && active_mark[pivot_pos] != k {
          active_mark[pivot_pos] = k
          active_list.push(pivot_pos)
          dfs_stack[stack_top] = pivot_pos
          stack_top = stack_top + 1
        }
      }
    }
    active_list.sort_by((left, right) => left.compare(right))
    for j in active_list {
      let pivot_row_j = pivots[j]
      let u_value = if stamp[pivot_row_j] == k { x[pivot_row_j] } else { 0.0 }
      if !pkg1_is_finite(u_value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      if u_value != 0.0 {
        u_row_entries[j].push((k, u_value))
        u_col_entries[k].push((j, u_value))
      }
      for item in l_cols_orig[j] {
        let row = item.0
        let multiplier = item.1
        if stamp[row] != k {
          stamp[row] = k
          x[row] = 0.0
          touched.push(row)
        }
        x[row] = x[row] - multiplier * u_value
        if !pkg1_is_finite(x[row]) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
      }
    }
    // Partial pivoting among unpivoted rows.
    let mut pivot_row = -1
    let mut pivot_abs = 0.0
    for row in touched {
      if inv_perm[row] >= 0 {
        continue
      }
      let value = if stamp[row] == k { x[row] } else { 0.0 }
      if !pkg1_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      let magnitude = value.abs()
      if magnitude > pivot_abs {
        pivot_abs = magnitude
        pivot_row = row
      }
    }
    if pivot_row < 0 || pivot_abs <= pivot_tolerance {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let pivot = if stamp[pivot_row] == k { x[pivot_row] } else { 0.0 }
    if !pkg1_is_finite(pivot) || pivot.abs() <= pivot_tolerance {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    pivots[k] = pivot_row
    inv_perm[pivot_row] = k
    u_diag[k] = pivot
    for row in touched {
      if row == pivot_row || inv_perm[row] >= 0 {
        continue
      }
      let value = if stamp[row] == k { x[row] } else { 0.0 }
      if value != 0.0 {
        let multiplier = value / pivot
        if !pkg1_is_finite(multiplier) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        l_cols_orig[k].push((row, multiplier))
      }
    }
  }
  for k = 0; k < n; k = k + 1 {
    if pivots[k] < 0 || inv_perm[pivots[k]] != k {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  // Build L in pivot-row order (unit diagonal implicit) and its transpose view.
  let l_row_entries : Array[Array[(Int32, Double)]] = []
  let l_col_piv_entries : Array[Array[(Int32, Double)]] = []
  for _i = 0; _i < n; _i = _i + 1 {
    let row : Array[(Int32, Double)] = []
    let col : Array[(Int32, Double)] = []
    l_row_entries.push(row)
    l_col_piv_entries.push(col)
  }
  for k = 0; k < n; k = k + 1 {
    for item in l_cols_orig[k] {
      let pivot_pos = inv_perm[item.0]
      if pivot_pos <= k || pivot_pos >= n {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      l_row_entries[pivot_pos].push((k, item.1))
      l_col_piv_entries[k].push((pivot_pos, item.1))
    }
  }
  let (l_row_ptr, l_row_col, l_row_val) = slu_flatten(l_row_entries)
  let (u_row_ptr, u_row_col, u_row_val) = slu_flatten(u_row_entries)
  let (l_col_ptr, l_col_row, l_col_val) = slu_flatten(l_col_piv_entries)
  let (u_col_ptr, u_col_row, u_col_val) = slu_flatten(u_col_entries)
  Ok(SparseLUFactors::{
    n,
    perm: pivots,
    inv_perm,
    l_row_ptr,
    l_row_col,
    l_row_val,
    u_row_ptr,
    u_row_col,
    u_row_val,
    l_col_ptr,
    l_col_row,
    l_col_val,
    u_col_ptr,
    u_col_row,
    u_col_val,
    u_diag,
  })
}

///|
pub fn sparse_lu_factor_checked(
  a : @core.SparseMatrix[Double],
) -> Result[SparseLUFactors, @core.SparseError] {
  sparse_lu_factor(a)
}

///|
pub fn SparseLUFactors::size(self : SparseLUFactors) -> Int32 {
  self.n
}

///|
/// Returns the row permutation `perm[row] = original_row`.
pub fn SparseLUFactors::pivot_order(self : SparseLUFactors) -> Array[Int32] {
  self.perm.copy()
}

///|
/// Number of stored strict-lower entries in L (unit diagonal not counted).
pub fn SparseLUFactors::lower_nnz(self : SparseLUFactors) -> Int32 {
  self.l_row_val.length()
}

///|
/// Number of stored entries in U including its diagonal.
pub fn SparseLUFactors::upper_nnz(self : SparseLUFactors) -> Int32 {
  self.u_row_val.length() + self.n
}

///|
fn slu_forward_l(
  factors : SparseLUFactors,
  rhs : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let n = factors.n
  let y = Array::make(n, 0.0)
  for row = 0; row < n; row = row + 1 {
    let mut sum = rhs[row]
    for position = factors.l_row_ptr[row]
        position < factors.l_row_ptr[row + 1]
        position = position + 1 {
      let col = factors.l_row_col[position]
      sum = sum - factors.l_row_val[position] * y[col]
    }
    if !pkg1_is_finite(sum) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    y[row] = sum
  }
  Ok(y)
}

///|
fn slu_backward_u(
  factors : SparseLUFactors,
  rhs : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let n = factors.n
  let z = Array::make(n, 0.0)
  let mut row = n - 1
  while row >= 0 {
    let mut sum = rhs[row]
    for position = factors.u_row_ptr[row]
        position < factors.u_row_ptr[row + 1]
        position = position + 1 {
      let col = factors.u_row_col[position]
      sum = sum - factors.u_row_val[position] * z[col]
    }
    let diagonal = factors.u_diag[row]
    if !pkg1_is_finite(diagonal) || diagonal.abs() <= 1.0e-300 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let value = sum / diagonal
    if !pkg1_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    z[row] = value
    row = row - 1
  }
  Ok(z)
}

///|
fn slu_forward_ut(
  factors : SparseLUFactors,
  rhs : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let n = factors.n
  let z = Array::make(n, 0.0)
  for row = 0; row < n; row = row + 1 {
    let mut sum = rhs[row]
    for position = factors.u_col_ptr[row]
        position < factors.u_col_ptr[row + 1]
        position = position + 1 {
      let lower_row = factors.u_col_row[position]
      sum = sum - factors.u_col_val[position] * z[lower_row]
    }
    let diagonal = factors.u_diag[row]
    if !pkg1_is_finite(diagonal) || diagonal.abs() <= 1.0e-300 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let value = sum / diagonal
    if !pkg1_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    z[row] = value
  }
  Ok(z)
}

///|
fn slu_backward_lt(
  factors : SparseLUFactors,
  rhs : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let n = factors.n
  let y = Array::make(n, 0.0)
  let mut row = n - 1
  while row >= 0 {
    let mut sum = rhs[row]
    for position = factors.l_col_ptr[row]
        position < factors.l_col_ptr[row + 1]
        position = position + 1 {
      let upper_row = factors.l_col_row[position]
      sum = sum - factors.l_col_val[position] * y[upper_row]
    }
    if !pkg1_is_finite(sum) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    y[row] = sum
    row = row - 1
  }
  Ok(y)
}

///|
fn slu_validate_rhs(
  factors : SparseLUFactors,
  b : Array[Double],
) -> Result[Unit, @core.SparseError] {
  if b.length() != factors.n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in b {
    if !pkg1_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(())
}

///|
/// Solves `A x = b` using previously computed sparse LU factors.
pub fn SparseLUFactors::solve(
  self : SparseLUFactors,
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  match slu_validate_rhs(self, b) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let n = self.n
  if n == 0 {
    return Ok([])
  }
  let pb = Array::make(n, 0.0)
  for row = 0; row < n; row = row + 1 {
    pb[row] = b[self.perm[row]]
  }
  let y = match slu_forward_l(self, pb) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  slu_backward_u(self, y)
}

///|
/// Solves the transposed system `A^T x = b` using the same LU factors:
/// `A^T = U^T L^T P`, so forward/back substitution is reversed and the row
/// permutation is applied at the end.
pub fn SparseLUFactors::solve_transpose(
  self : SparseLUFactors,
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  match slu_validate_rhs(self, b) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let n = self.n
  if n == 0 {
    return Ok([])
  }
  let z = match slu_forward_ut(self, b) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let y = match slu_backward_lt(self, z) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let x = Array::make(n, 0.0)
  for row = 0; row < n; row = row + 1 {
    x[self.perm[row]] = y[row]
  }
  for value in x {
    if !pkg1_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(x)
}

///|
/// Solves multiple right-hand sides with one factorization, reusing the same
/// sparse permutation and L/U factors for every column of `rhs`.
pub fn SparseLUFactors::solve_many(
  self : SparseLUFactors,
  rhs : Array[Array[Double]],
) -> Result[Array[Array[Double]], @core.SparseError] {
  let results : Array[Array[Double]] = []
  for b in rhs {
    let x = match self.solve(b) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    results.push(x)
  }
  Ok(results)
}

///|
/// Factors `a` and solves `A x = b` in one checked/Result call.
pub fn sparse_lu_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let factors = match sparse_lu_factor(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  factors.solve(b)
}

///|
pub fn sparse_lu_solve_checked(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  sparse_lu_solve(a, b)
}

///|
/// Factors `a` and solves `A^T x = b` in one checked/Result call.
pub fn sparse_lu_solve_transpose(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let factors = match sparse_lu_factor(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  factors.solve_transpose(b)
}

///|
pub fn sparse_lu_solve_transpose_checked(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  sparse_lu_solve_transpose(a, b)
}

///|
/// Factors once and solves all columns of `rhs` through the same symbolic
/// permutation and sparse factors.
pub fn sparse_lu_solve_many(
  a : @core.SparseMatrix[Double],
  rhs : Array[Array[Double]],
) -> Result[Array[Array[Double]], @core.SparseError] {
  let factors = match sparse_lu_factor(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  factors.solve_many(rhs)
}

///|
pub fn sparse_lu_solve_many_checked(
  a : @core.SparseMatrix[Double],
  rhs : Array[Array[Double]],
) -> Result[Array[Array[Double]], @core.SparseError] {
  sparse_lu_solve_many(a, rhs)
}

///|
/// Iterative refinement using an existing LU factorization as the approximate
/// solver. Each step computes the true residual `r = b - A x`, solves
/// `A dx = r` with the factors, and updates `x <- x + dx` until
/// `||r||_2 <= tol * max(||b||_2, 1)`. Returns the solution and number of
/// refinement steps; exhausting `max_iter` returns `NotConverged`.
pub fn sparse_lu_refine(
  factors : SparseLUFactors,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  initial_x : Array[Double],
  max_iter : Int32,
  tol : Double,
) -> Result[(Array[Double], Int32), @core.SparseError] {
  if max_iter <= 0 || !pkg1_is_finite(tol) || tol <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let n = match pkg1_validate_square(a, b, tol, max_iter) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if factors.n != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match pkg1_validate_x0(initial_x, n) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  if n == 0 {
    return Ok(([], 0))
  }
  let b_norm = pkg1_norm(b)
  if !pkg1_is_finite(b_norm) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let scale = if b_norm > 1.0 { b_norm } else { 1.0 }
  let threshold = tol * scale
  if !pkg1_is_finite(threshold) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let x = initial_x.copy()
  let mut ax = pkg1_spmv(a, x, n)
  let residual = Array::make(n, 0.0)
  let mut residual_norm_sq = 0.0
  for i = 0; i < n; i = i + 1 {
    residual[i] = b[i] - ax[i]
    if !pkg1_is_finite(residual[i]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    residual_norm_sq = residual_norm_sq + residual[i] * residual[i]
  }
  let mut residual_norm = residual_norm_sq.sqrt()
  if !pkg1_is_finite(residual_norm) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if residual_norm <= threshold {
    return Ok((x, 0))
  }
  for step = 1; step <= max_iter; step = step + 1 {
    let correction = match factors.solve(residual) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    for i = 0; i < n; i = i + 1 {
      x[i] = x[i] + correction[i]
      if !pkg1_is_finite(x[i]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    ax = pkg1_spmv(a, x, n)
    residual_norm_sq = 0.0
    for i = 0; i < n; i = i + 1 {
      residual[i] = b[i] - ax[i]
      if !pkg1_is_finite(residual[i]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      residual_norm_sq = residual_norm_sq + residual[i] * residual[i]
    }
    residual_norm = residual_norm_sq.sqrt()
    if !pkg1_is_finite(residual_norm) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if residual_norm <= threshold {
      return Ok((x, step))
    }
  }
  Err(@core.SparseError::NotConverged)
}

///|
/// Convenience iterative refinement entry point: factor `A`, take one sparse
/// LU solve as the initial approximation, then run up to `max_iter` residual
/// correction steps to `tol`.
pub fn sparse_lu_solve_refined(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  max_iter : Int32,
  tol : Double,
) -> Result[Array[Double], @core.SparseError] {
  if max_iter <= 0 || !pkg1_is_finite(tol) || tol <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let factors = match sparse_lu_factor(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let initial = match factors.solve(b) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  match sparse_lu_refine(factors, a, b, initial, max_iter, tol) {
    Ok((solution, _)) => Ok(solution)
    Err(error) => Err(error)
  }
}

///|
/// Cached symbolic structure for sparse LU factorization: the CSR matrix
/// converted once into compressed sparse column structure plus the structural
/// fingerprint used to validate reuse against a new matrix with the same
/// pattern.
pub struct SparseLUSymbolicPlan {
  n : Int32
  nnz : Int32
  col_ptr : Array[Int32]
  row_indices : Array[Int32]
  value_positions : Array[Int32]
  structural_fingerprint : Int64
}

///|
pub fn SparseLUSymbolicPlan::size(self : SparseLUSymbolicPlan) -> Int32 {
  self.n
}

///|
pub fn SparseLUSymbolicPlan::nnz(self : SparseLUSymbolicPlan) -> Int32 {
  self.nnz
}

///|
fn slu_structural_fingerprint(a : @core.SparseMatrix[Double]) -> Int64 {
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
/// Symbolic phase of sparse LU: validates the square CSR matrix and builds the
/// CSC structure and positions once so repeated numeric factorizations with
/// updated values can reuse it.
pub fn sparse_lu_symbolic(
  a : @core.SparseMatrix[Double],
) -> Result[SparseLUSymbolicPlan, @core.SparseError] {
  let n = match pkg1_validate_matrix_square(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if n == 0 {
    return Ok(SparseLUSymbolicPlan::{
      n: 0,
      nnz: a.values.length(),
      col_ptr: [0],
      row_indices: [],
      value_positions: [],
      structural_fingerprint: slu_structural_fingerprint(a),
    })
  }
  let col_counts = Array::make(n, 0)
  for position = 0; position < a.values.length(); position = position + 1 {
    let col = a.col_indices[position]
    col_counts[col] = col_counts[col] + 1
  }
  let col_ptr = Array::make(n + 1, 0)
  for col = 0; col < n; col = col + 1 {
    col_ptr[col + 1] = col_ptr[col] + col_counts[col]
  }
  let cursor = col_ptr.copy()
  let row_indices = Array::make(a.values.length(), 0)
  let value_positions = Array::make(a.values.length(), 0)
  for row = 0; row < n; row = row + 1 {
    for position = a.row_ptr[row]
        position < a.row_ptr[row + 1]
        position = position + 1 {
      let col = a.col_indices[position]
      let destination = cursor[col]
      row_indices[destination] = row
      value_positions[destination] = position
      cursor[col] = destination + 1
    }
  }
  Ok(SparseLUSymbolicPlan::{
    n,
    nnz: a.values.length(),
    col_ptr,
    row_indices,
    value_positions,
    structural_fingerprint: slu_structural_fingerprint(a),
  })
}

///|
/// Factors a general real sparse matrix using a cached symbolic plan. Symbolic
/// conversion is skipped and the plan's structural fingerprint must match `a`.
pub fn sparse_lu_factor(
  a : @core.SparseMatrix[Double],
) -> Result[SparseLUFactors, @core.SparseError] {
  let plan = match sparse_lu_symbolic(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  sparse_lu_numeric(a, plan)
}
