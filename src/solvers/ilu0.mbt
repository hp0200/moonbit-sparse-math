///|
fn ilu0_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
/// Zero-fill incomplete LU factorization preconditioner for a CSR matrix.
///
/// The factors `L` (unit lower triangular) and `U` (upper triangular) use the
/// exact sparsity pattern of the input matrix. `apply` performs a forward
/// substitution with `L` followed by a backward substitution with `U`.
pub struct ILU0Preconditioner {
  n : Int32
  row_ptr : Array[Int32]
  col_indices : Array[Int32]
  values : Array[Double]
  diag_pos : Array[Int32]
}

///|
fn ilu0_find_entry(
  col_indices : Array[Int32],
  start : Int32,
  end : Int32,
  target : Int32,
) -> Int32 {
  let mut low = start
  let mut high = end - 1
  while low <= high {
    let middle = low + (high - low) / 2
    let col = col_indices[middle]
    if col == target {
      return middle
    }
    if col < target {
      low = middle + 1
    } else {
      high = middle - 1
    }
  }
  -1
}

///|
/// Builds an ILU(0) preconditioner from a validated square CSR matrix.
///
/// Returns `DimensionMismatch` when the matrix is not square (including
/// out-of-range column indices), and `NumericalBreakdown` for malformed CSR
/// storage, non-finite entries, missing diagonal entries, zero pivots, or
/// non-finite intermediate factors. The construction never panics on malformed
/// CSR arrays.
pub fn ILU0Preconditioner::from_matrix(
  a : @core.SparseMatrix[Double],
) -> Result[ILU0Preconditioner, @core.SparseError] {
  if a.row_ptr.length() == 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if a.values.length() != a.col_indices.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let n = a.row_ptr.length() - 1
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
  if n > 0 && a.values.length() == 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }

  if a.cols != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let mut max_col : Int32 = -1
  for position = 0; position < a.values.length(); position = position + 1 {
    let col = a.col_indices[position]
    if col < 0 || col >= n {
      return Err(@core.SparseError::DimensionMismatch)
    }
    if col > max_col {
      max_col = col
    }
    if !ilu0_is_finite(a.values[position]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }

  let row_ptr = Array::make(n + 1, 0)
  let col_indices : Array[Int32] = []
  let values : Array[Double] = []
  let diag_pos = Array::make(n, -1)
  for row = 0; row < n; row = row + 1 {
    let start = a.row_ptr[row]
    let end = a.row_ptr[row + 1]
    let entries : Array[(Int32, Double)] = []
    for position = start; position < end; position = position + 1 {
      entries.push((a.col_indices[position], a.values[position]))
    }
    entries.sort_by((left, right) => left.0.compare(right.0))
    for index = 0; index < entries.length(); index = index + 1 {
      let entry = entries[index]
      if index > 0 && entry.0 == entries[index - 1].0 {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      if entry.0 == row {
        diag_pos[row] = col_indices.length()
      }
      col_indices.push(entry.0)
      values.push(entry.1)
    }
    row_ptr[row + 1] = col_indices.length()
    if diag_pos[row] < 0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }

  for row = 0; row < n; row = row + 1 {
    let row_start = row_ptr[row]
    let row_end = row_ptr[row + 1]
    let row_diag = diag_pos[row]
    for position = row_start; position < row_diag; position = position + 1 {
      let lower_col = col_indices[position]
      let pivot = values[diag_pos[lower_col]]
      if pivot == 0.0 || !ilu0_is_finite(pivot) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      let multiplier = values[position] / pivot
      if !ilu0_is_finite(multiplier) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      values[position] = multiplier
      let pivot_start = row_ptr[lower_col]
      let pivot_end = row_ptr[lower_col + 1]
      for target = position + 1; target < row_end; target = target + 1 {
        let target_col = col_indices[target]
        let factor_pos = ilu0_find_entry(
          col_indices, pivot_start, pivot_end, target_col,
        )
        if factor_pos >= 0 {
          let updated = values[target] - multiplier * values[factor_pos]
          if !ilu0_is_finite(updated) {
            return Err(@core.SparseError::NumericalBreakdown)
          }
          values[target] = updated
        }
      }
    }
    let diagonal = values[row_diag]
    if diagonal == 0.0 || !ilu0_is_finite(diagonal) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }

  Ok(ILU0Preconditioner::{ n, row_ptr, col_indices, values, diag_pos, })
}

///|
/// Applies the ILU(0) preconditioner by solving `L U z = r`.
///
/// The input vector is not modified. If `r` has the wrong length, an empty
/// array is returned so that callers can report a dimension error without
/// panicking.
pub impl Preconditioner for ILU0Preconditioner with fn apply(
  self : ILU0Preconditioner,
  r : Array[Double],
) -> Array[Double] {
  if r.length() != self.n {
    return []
  }
  let y = Array::make(self.n, 0.0)
  for row = 0; row < self.n; row = row + 1 {
    let mut sum = r[row]
    let row_start = self.row_ptr[row]
    let row_diag = self.diag_pos[row]
    for position = row_start; position < row_diag; position = position + 1 {
      let col = self.col_indices[position]
      sum = sum - self.values[position] * y[col]
    }
    y[row] = sum
  }

  let x = Array::make(self.n, 0.0)
  let mut row = self.n - 1
  while row >= 0 {
    let mut sum = y[row]
    let row_diag = self.diag_pos[row]
    let row_end = self.row_ptr[row + 1]
    for position = row_diag + 1; position < row_end; position = position + 1 {
      let col = self.col_indices[position]
      sum = sum - self.values[position] * x[col]
    }
    x[row] = sum / self.values[row_diag]
    row = row - 1
  }
  x
}

///|
/// Applies ILU(0) in place using `out` as forward/backward substitution
/// scratch: on return `out[0..n]` holds `M^{-1} r`. No temporary array is
/// allocated.
pub fn ILU0Preconditioner::apply_into(
  self : ILU0Preconditioner,
  r : Array[Double],
  out : Array[Double],
  n : Int32,
) -> Result[Unit, @core.SparseError] {
  if n != self.n || r.length() < n || out.length() < n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for row = 0; row < n; row = row + 1 {
    let mut sum = r[row]
    let row_start = self.row_ptr[row]
    let row_diag = self.diag_pos[row]
    for position = row_start; position < row_diag; position = position + 1 {
      let col = self.col_indices[position]
      sum = sum - self.values[position] * out[col]
    }
    if !ilu0_is_finite(sum) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    out[row] = sum
  }
  let mut row = n - 1
  while row >= 0 {
    let mut sum = out[row]
    let row_diag = self.diag_pos[row]
    let row_end = self.row_ptr[row + 1]
    for position = row_diag + 1; position < row_end; position = position + 1 {
      let col = self.col_indices[position]
      sum = sum - self.values[position] * out[col]
    }
    let diagonal = self.values[row_diag]
    if !ilu0_is_finite(diagonal) || diagonal == 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let value = sum / diagonal
    if !ilu0_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    out[row] = value
    row = row - 1
  }
  Ok(())
}
