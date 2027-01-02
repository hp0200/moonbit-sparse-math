///|
/// Dual-threshold incomplete LU with fill control: ILUT(p, tau).
///
/// For each row the factorization performs sparse Gaussian elimination over
/// previously computed L/U rows, drops entries smaller than
/// `tau * ||row_i||_2`, keeps at most `p` largest multipliers below the
/// diagonal and at most `p` largest entries above the diagonal, and always
/// retains a nonzero diagonal pivot. Entries are stored sparsely by row.
pub struct ILUTPreconditioner {
  n : Int32
  p : Int32
  tau : Double
  l_rows : Array[Array[(Int32, Double)]]
  u_rows : Array[Array[(Int32, Double)]]
  u_diag : Array[Double]
}

///|
fn ilut_pair_greater(left : (Int32, Double), right : (Int32, Double)) -> Bool {
  let left_abs = left.1.abs()
  let right_abs = right.1.abs()
  if left_abs > right_abs {
    return true
  }
  if left_abs < right_abs {
    return false
  }
  left.0 < right.0
}

///|
/// Builds ILUT(p, tau). Requires `p >= 0`, finite `0 <= tau <= 1`, a square
/// finite matrix, and nonzero finite pivots after dropping. `p = 0` keeps only
/// the diagonal U part and no below-diagonal multipliers when `tau = 0`; larger
/// `p` retains fill entries created during elimination.
pub fn ILUTPreconditioner::from_matrix(
  a : @core.SparseMatrix[Double],
  p : Int32,
  tau : Double,
) -> Result[ILUTPreconditioner, @core.SparseError] {
  if p < 0 || !precond_ext_is_finite(tau) || tau < 0.0 || tau > 1.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let n = match precond_ext_validate_square(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let normalized = match precond_ext_normalize(a) {
    Ok(matrix) => matrix
    Err(error) => return Err(error)
  }
  let l_rows : Array[Array[(Int32, Double)]] = []
  let u_rows : Array[Array[(Int32, Double)]] = []
  let u_diag = Array::make(n, 0.0)
  for _i = 0; _i < n; _i = _i + 1 {
    let l_row : Array[(Int32, Double)] = []
    let u_row : Array[(Int32, Double)] = []
    l_rows.push(l_row)
    u_rows.push(u_row)
  }
  let w = Array::make(n, 0.0)
  let stamp = Array::make(n, -1)
  let mut max_scale = 0.0
  for value in normalized.values {
    let magnitude = value.abs()
    if magnitude > max_scale {
      max_scale = magnitude
    }
  }
  let pivot_tolerance = if max_scale > 0.0 {
    max_scale * 1.0e-14
  } else {
    1.0e-300
  }
  for row = 0; row < n; row = row + 1 {
    let token = row
    let touched : Array[Int32] = []
    let row_start = normalized.row_ptr[row]
    let row_end = normalized.row_ptr[row + 1]
    let mut row_norm_sq = 0.0
    for position = row_start; position < row_end; position = position + 1 {
      let col = normalized.col_indices[position]
      let value = normalized.values[position]
      row_norm_sq = row_norm_sq + value * value
      if stamp[col] != token {
        stamp[col] = token
        w[col] = 0.0
        touched.push(col)
      }
      w[col] = w[col] + value
      if !precond_ext_is_finite(w[col]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    let row_norm = row_norm_sq.sqrt()
    if !precond_ext_is_finite(row_norm) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let drop_threshold = tau * row_norm
    let lower_all : Array[(Int32, Double)] = []
    for j = 0; j < row; j = j + 1 {
      if stamp[j] != token {
        continue
      }
      let pivot_value = w[j]
      if pivot_value == 0.0 {
        continue
      }
      let diagonal_j = u_diag[j]
      if !precond_ext_is_finite(diagonal_j) ||
        diagonal_j.abs() <= pivot_tolerance {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      let factor = pivot_value / diagonal_j
      if !precond_ext_is_finite(factor) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      lower_all.push((j, factor))
      w[j] = 0.0
      for item in u_rows[j] {
        let k = item.0
        let u_value = item.1
        if stamp[k] != token {
          stamp[k] = token
          w[k] = 0.0
          touched.push(k)
        }
        w[k] = w[k] - factor * u_value
        if !precond_ext_is_finite(w[k]) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
      }
    }
    let diagonal = if stamp[row] == token { w[row] } else { 0.0 }
    if !precond_ext_is_finite(diagonal) || diagonal.abs() <= pivot_tolerance {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let lower_kept : Array[(Int32, Double)] = []
    for item in lower_all {
      if item.1.abs() >= drop_threshold {
        lower_kept.push(item)
      }
    }
    lower_kept.sort_by((left, right) => {
      if ilut_pair_greater(left, right) {
        -1
      } else if ilut_pair_greater(right, left) {
        1
      } else {
        0
      }
    })
    let lower_count = if lower_kept.length() < p {
      lower_kept.length()
    } else {
      p
    }
    let lower_selected : Array[(Int32, Double)] = []
    for idx = 0; idx < lower_count; idx = idx + 1 {
      lower_selected.push(lower_kept[idx])
    }
    lower_selected.sort_by((left, right) => left.0.compare(right.0))
    l_rows[row] = lower_selected
    let upper_kept : Array[(Int32, Double)] = []
    for item in touched {
      let col = item
      if col <= row {
        continue
      }
      let value = w[col]
      if !precond_ext_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      if value.abs() >= drop_threshold {
        upper_kept.push((col, value))
      }
    }
    upper_kept.sort_by((left, right) => {
      if ilut_pair_greater(left, right) {
        -1
      } else if ilut_pair_greater(right, left) {
        1
      } else {
        0
      }
    })
    let upper_count = if upper_kept.length() < p {
      upper_kept.length()
    } else {
      p
    }
    let upper_selected : Array[(Int32, Double)] = []
    for idx = 0; idx < upper_count; idx = idx + 1 {
      upper_selected.push(upper_kept[idx])
    }
    upper_selected.sort_by((left, right) => left.0.compare(right.0))
    u_rows[row] = upper_selected
    u_diag[row] = diagonal
  }
  Ok(ILUTPreconditioner::{ n, p, tau, l_rows, u_rows, u_diag, })
}

///|
pub fn ILUTPreconditioner::size(self : ILUTPreconditioner) -> Int32 {
  self.n
}

///|
pub fn ILUTPreconditioner::fill_limit(self : ILUTPreconditioner) -> Int32 {
  self.p
}

///|
pub fn ILUTPreconditioner::drop_tolerance(self : ILUTPreconditioner) -> Double {
  self.tau
}

///|
/// Total stored entries in L (excluding unit diagonal), U (excluding diagonal)
/// plus `n` diagonal pivots.
pub fn ILUTPreconditioner::factor_nnz(self : ILUTPreconditioner) -> Int32 {
  let mut count = self.n
  for row in self.l_rows {
    count = count + row.length()
  }
  for row in self.u_rows {
    count = count + row.length()
  }
  count
}

///|
pub impl Preconditioner for ILUTPreconditioner with fn apply(
  self : ILUTPreconditioner,
  r : Array[Double],
) -> Array[Double] {
  if r.length() != self.n {
    return []
  }
  if self.n == 0 {
    return []
  }
  let y = Array::make(self.n, 0.0)
  for row = 0; row < self.n; row = row + 1 {
    let mut sum = r[row]
    for item in self.l_rows[row] {
      sum = sum - item.1 * y[item.0]
    }
    if !precond_ext_is_finite(sum) {
      return []
    }
    y[row] = sum
  }
  let x = Array::make(self.n, 0.0)
  let mut row = self.n - 1
  while row >= 0 {
    let mut sum = y[row]
    for item in self.u_rows[row] {
      sum = sum - item.1 * x[item.0]
    }
    let diagonal = self.u_diag[row]
    if !precond_ext_is_finite(diagonal) || diagonal.abs() <= 1.0e-300 {
      return []
    }
    let value = sum / diagonal
    if !precond_ext_is_finite(value) {
      return []
    }
    x[row] = value
    row = row - 1
  }
  x
}

///|
pub impl PreconditionerInfo for ILUTPreconditioner with fn name(
  _self : ILUTPreconditioner,
) -> String {
  "ILUT"
}

///|
/// Block Jacobi preconditioner. The matrix is split into contiguous diagonal
/// blocks of size `block_size` (the final block may be smaller); each block is
/// factored with dense partial-pivoting LU of only that block, and `apply`
/// solves all blocks directly. Off-block coupling is ignored as required by
/// the block-Jacobi preconditioner definition.
pub struct BlockJacobiPreconditioner {
  n : Int32
  block_size : Int32
  block_sizes : Array[Int32]
  block_lu : Array[Array[Array[Double]]]
  block_pivots : Array[Array[Int32]]
}

///|
/// Builds a block Jacobi preconditioner. `block_size` must satisfy
/// `block_size > 0` and `block_size <= n` when `n > 0`; singular diagonal
/// blocks, non-finite values, non-square matrices and malformed CSR return
/// `Err`.
pub fn BlockJacobiPreconditioner::from_matrix(
  a : @core.SparseMatrix[Double],
  block_size : Int32,
) -> Result[BlockJacobiPreconditioner, @core.SparseError] {
  if block_size <= 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let n = match precond_ext_validate_square(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if n > 0 && block_size > n {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let normalized = match precond_ext_normalize(a) {
    Ok(matrix) => matrix
    Err(error) => return Err(error)
  }
  let block_count = if n == 0 { 0 } else { (n + block_size - 1) / block_size }
  let block_sizes = Array::make(block_count, 0)
  let block_lu : Array[Array[Array[Double]]] = []
  let block_pivots : Array[Array[Int32]] = []
  let mut max_scale = 0.0
  for value in normalized.values {
    let magnitude = value.abs()
    if magnitude > max_scale {
      max_scale = magnitude
    }
  }
  let tolerance = if max_scale > 0.0 { max_scale * 1.0e-14 } else { 1.0e-300 }
  for block_index = 0; block_index < block_count; block_index = block_index + 1 {
    let start = block_index * block_size
    let end = if start + block_size < n { start + block_size } else { n }
    let size = end - start
    block_sizes[block_index] = size
    let lu : Array[Array[Double]] = []
    for _i = 0; _i < size; _i = _i + 1 {
      lu.push(Array::make(size, 0.0))
    }
    for row = start; row < end; row = row + 1 {
      for position = normalized.row_ptr[row]
          position < normalized.row_ptr[row + 1]
          position = position + 1 {
        let col = normalized.col_indices[position]
        if col >= start && col < end {
          lu[row - start][col - start] = lu[row - start][col - start] +
            normalized.values[position]
        }
      }
    }
    let pivots = Array::make(size, 0)
    for k = 0; k < size; k = k + 1 {
      let mut pivot_row = k
      let mut pivot_abs = lu[k][k].abs()
      for row = k + 1; row < size; row = row + 1 {
        let candidate = lu[row][k].abs()
        if candidate > pivot_abs {
          pivot_abs = candidate
          pivot_row = row
        }
      }
      if !precond_ext_is_finite(pivot_abs) || pivot_abs <= tolerance {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      pivots[k] = pivot_row
      if pivot_row != k {
        let saved = lu[k]
        lu[k] = lu[pivot_row]
        lu[pivot_row] = saved
      }
      let pivot = lu[k][k]
      if !precond_ext_is_finite(pivot) || pivot.abs() <= tolerance {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      for row = k + 1; row < size; row = row + 1 {
        let factor = lu[row][k] / pivot
        if !precond_ext_is_finite(factor) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        lu[row][k] = factor
        for col = k + 1; col < size; col = col + 1 {
          lu[row][col] = lu[row][col] - factor * lu[k][col]
          if !precond_ext_is_finite(lu[row][col]) {
            return Err(@core.SparseError::NumericalBreakdown)
          }
        }
      }
    }
    block_lu.push(lu)
    block_pivots.push(pivots)
  }
  Ok(BlockJacobiPreconditioner::{
    n,
    block_size,
    block_sizes,
    block_lu,
    block_pivots,
  })
}

///|
pub fn BlockJacobiPreconditioner::size(
  self : BlockJacobiPreconditioner,
) -> Int32 {
  self.n
}

///|
pub fn BlockJacobiPreconditioner::block_size(
  self : BlockJacobiPreconditioner,
) -> Int32 {
  self.block_size
}

///|
pub impl Preconditioner for BlockJacobiPreconditioner with fn apply(
  self : BlockJacobiPreconditioner,
  r : Array[Double],
) -> Array[Double] {
  if r.length() != self.n {
    return []
  }
  if self.n == 0 {
    return []
  }
  let result = Array::make(self.n, 0.0)
  for block_index = 0
      block_index < self.block_lu.length()
      block_index = block_index + 1 {
    let size = self.block_sizes[block_index]
    let start = block_index * self.block_size
    let lu = self.block_lu[block_index]
    let pivots = self.block_pivots[block_index]
    let y = Array::make(size, 0.0)
    for i = 0; i < size; i = i + 1 {
      y[i] = r[start + i]
    }
    for k = 0; k < size; k = k + 1 {
      let pivot = pivots[k]
      if pivot != k {
        let saved = y[k]
        y[k] = y[pivot]
        y[pivot] = saved
      }
    }
    for i = 0; i < size; i = i + 1 {
      let mut sum = y[i]
      for j = 0; j < i; j = j + 1 {
        sum = sum - lu[i][j] * y[j]
      }
      y[i] = sum
      if !precond_ext_is_finite(y[i]) {
        return []
      }
    }
    let x_block = Array::make(size, 0.0)
    let mut i = size - 1
    while i >= 0 {
      let mut sum = y[i]
      for j = i + 1; j < size; j = j + 1 {
        sum = sum - lu[i][j] * x_block[j]
      }
      let diagonal = lu[i][i]
      if !precond_ext_is_finite(diagonal) || diagonal.abs() <= 1.0e-300 {
        return []
      }
      let value = sum / diagonal
      if !precond_ext_is_finite(value) {
        return []
      }
      x_block[i] = value
      i = i - 1
    }
    for i = 0; i < size; i = i + 1 {
      result[start + i] = x_block[i]
    }
  }
  result
}

///|
pub impl PreconditionerInfo for BlockJacobiPreconditioner with fn name(
  _self : BlockJacobiPreconditioner,
) -> String {
  "BlockJacobi"
}

///|
/// Neumann-polynomial preconditioner:
/// `M^{-1} r = omega * sum_{j=0}^{degree} (I - omega*A)^j r`.
/// The polynomial is applied through real sparse matrix-vector products; it
/// is not a scalar scaling unless `degree = 0` (which is rejected here).
pub struct PolynomialPreconditioner {
  n : Int32
  degree : Int32
  omega : Double
  row_ptr : Array[Int32]
  col_indices : Array[Int32]
  values : Array[Double]
}

///|
fn polynomial_build(
  a : @core.SparseMatrix[Double],
  degree : Int32,
  omega : Double,
) -> Result[PolynomialPreconditioner, @core.SparseError] {
  if degree <= 0 || !precond_ext_is_finite(omega) || omega <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let n = match precond_ext_validate_square(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let normalized = match precond_ext_normalize(a) {
    Ok(matrix) => matrix
    Err(error) => return Err(error)
  }
  Ok(PolynomialPreconditioner::{
    n,
    degree,
    omega,
    row_ptr: normalized.row_ptr,
    col_indices: normalized.col_indices,
    values: normalized.values,
  })
}

///|
/// Builds a Neumann polynomial preconditioner of degree `degree >= 1` with
/// the scaling `omega = 1 / ||A||_infinity`. A zero matrix or invalid matrix
/// returns `Err`.
pub fn PolynomialPreconditioner::from_matrix(
  a : @core.SparseMatrix[Double],
  degree : Int32,
) -> Result[PolynomialPreconditioner, @core.SparseError] {
  if degree <= 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let n = match precond_ext_validate_square(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if n == 0 {
    return polynomial_build(a, degree, 1.0)
  }
  let normalized = match precond_ext_normalize(a) {
    Ok(matrix) => matrix
    Err(error) => return Err(error)
  }
  let mut infinity_norm = 0.0
  for row = 0; row < n; row = row + 1 {
    let mut row_sum = 0.0
    for position = normalized.row_ptr[row]
        position < normalized.row_ptr[row + 1]
        position = position + 1 {
      row_sum = row_sum + normalized.values[position].abs()
    }
    if row_sum > infinity_norm {
      infinity_norm = row_sum
    }
  }
  if !precond_ext_is_finite(infinity_norm) || infinity_norm <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let omega = 1.0 / infinity_norm
  if !precond_ext_is_finite(omega) || omega <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  polynomial_build(a, degree, omega)
}

///|
/// Builds a Neumann polynomial preconditioner with an explicit scale `omega`.
pub fn PolynomialPreconditioner::from_matrix_with_scale(
  a : @core.SparseMatrix[Double],
  degree : Int32,
  omega : Double,
) -> Result[PolynomialPreconditioner, @core.SparseError] {
  polynomial_build(a, degree, omega)
}

///|
pub fn PolynomialPreconditioner::size(self : PolynomialPreconditioner) -> Int32 {
  self.n
}

///|
pub fn PolynomialPreconditioner::degree(
  self : PolynomialPreconditioner,
) -> Int32 {
  self.degree
}

///|
pub fn PolynomialPreconditioner::omega(
  self : PolynomialPreconditioner,
) -> Double {
  self.omega
}

///|
pub impl Preconditioner for PolynomialPreconditioner with fn apply(
  self : PolynomialPreconditioner,
  r : Array[Double],
) -> Array[Double] {
  if r.length() != self.n {
    return []
  }
  if self.n == 0 {
    return []
  }
  let result = Array::make(self.n, 0.0)
  let mut current = r.copy()
  for index = 0; index <= self.degree; index = index + 1 {
    for i = 0; i < self.n; i = i + 1 {
      result[i] = result[i] + self.omega * current[i]
      if !precond_ext_is_finite(result[i]) {
        return []
      }
    }
    if index == self.degree {
      break
    }
    let product = Array::make(self.n, 0.0)
    for row = 0; row < self.n; row = row + 1 {
      let mut sum = 0.0
      for position = self.row_ptr[row]
          position < self.row_ptr[row + 1]
          position = position + 1 {
        sum = sum + self.values[position] * current[self.col_indices[position]]
      }
      product[row] = sum
      if !precond_ext_is_finite(product[row]) {
        return []
      }
    }
    let next = Array::make(self.n, 0.0)
    for i = 0; i < self.n; i = i + 1 {
      next[i] = current[i] - self.omega * product[i]
      if !precond_ext_is_finite(next[i]) {
        return []
      }
    }
    current = next
  }
  result
}

///|
pub impl PreconditionerInfo for PolynomialPreconditioner with fn name(
  _self : PolynomialPreconditioner,
) -> String {
  "Polynomial"
}

///|
/// Applies ILUT(p, tau) into `out[0..n]` using `out` as substitution
/// scratch, without allocating a temporary vector.
pub fn ILUTPreconditioner::apply_into(
  self : ILUTPreconditioner,
  r : Array[Double],
  out : Array[Double],
  n : Int32,
) -> Result[Unit, @core.SparseError] {
  if n != self.n || r.length() < n || out.length() < n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for row = 0; row < n; row = row + 1 {
    let mut sum = r[row]
    for item in self.l_rows[row] {
      sum = sum - item.1 * out[item.0]
    }
    if !precond_ext_is_finite(sum) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    out[row] = sum
  }
  let mut row = n - 1
  while row >= 0 {
    let mut sum = out[row]
    for item in self.u_rows[row] {
      sum = sum - item.1 * out[item.0]
    }
    let diagonal = self.u_diag[row]
    if !precond_ext_is_finite(diagonal) || diagonal.abs() <= 1.0e-300 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let value = sum / diagonal
    if !precond_ext_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    out[row] = value
    row = row - 1
  }
  Ok(())
}

///|
/// Applies each diagonal block of block-Jacobi into `out[0..n]` in place,
/// reusing `out` for the pivoted forward/back substitution scratch.
pub fn BlockJacobiPreconditioner::apply_into(
  self : BlockJacobiPreconditioner,
  r : Array[Double],
  out : Array[Double],
  n : Int32,
) -> Result[Unit, @core.SparseError] {
  if n != self.n || r.length() < n || out.length() < n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for block_index = 0
      block_index < self.block_lu.length()
      block_index = block_index + 1 {
    let size = self.block_sizes[block_index]
    let start = block_index * self.block_size
    let lu = self.block_lu[block_index]
    let pivots = self.block_pivots[block_index]
    for i = 0; i < size; i = i + 1 {
      out[start + i] = r[start + i]
    }
    for k = 0; k < size; k = k + 1 {
      let pivot = pivots[k]
      if pivot != k {
        let saved = out[start + k]
        out[start + k] = out[start + pivot]
        out[start + pivot] = saved
      }
    }
    for i = 0; i < size; i = i + 1 {
      let mut sum = out[start + i]
      for j = 0; j < i; j = j + 1 {
        sum = sum - lu[i][j] * out[start + j]
      }
      if !precond_ext_is_finite(sum) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      out[start + i] = sum
    }
    let mut i = size - 1
    while i >= 0 {
      let mut sum = out[start + i]
      for j = i + 1; j < size; j = j + 1 {
        sum = sum - lu[i][j] * out[start + j]
      }
      let diagonal = lu[i][i]
      if !precond_ext_is_finite(diagonal) || diagonal.abs() <= 1.0e-300 {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      let value = sum / diagonal
      if !precond_ext_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      out[start + i] = value
      i = i - 1
    }
  }
  Ok(())
}

///|
/// Applies the Neumann polynomial preconditioner into `out[0..n]` using two
/// caller-provided scratch vectors (`work_current`, `work_next`), with no
/// allocation inside the polynomial loop.
pub fn PolynomialPreconditioner::apply_into(
  self : PolynomialPreconditioner,
  r : Array[Double],
  out : Array[Double],
  work_current : Array[Double],
  work_next : Array[Double],
  n : Int32,
) -> Result[Unit, @core.SparseError] {
  if n != self.n ||
    r.length() < n ||
    out.length() < n ||
    work_current.length() < n ||
    work_next.length() < n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for i = 0; i < n; i = i + 1 {
    out[i] = 0.0
    work_current[i] = r[i]
  }
  let mut current = work_current
  let mut next = work_next
  for index = 0; index <= self.degree; index = index + 1 {
    for i = 0; i < n; i = i + 1 {
      let value = out[i] + self.omega * current[i]
      if !precond_ext_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      out[i] = value
    }
    if index == self.degree {
      break
    }
    for row = 0; row < n; row = row + 1 {
      let mut sum = 0.0
      for position = self.row_ptr[row]
          position < self.row_ptr[row + 1]
          position = position + 1 {
        sum = sum + self.values[position] * current[self.col_indices[position]]
      }
      let value = current[row] - self.omega * sum
      if !precond_ext_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      next[row] = value
    }
    let saved = current
    current = next
    next = saved
  }
  Ok(())
}
