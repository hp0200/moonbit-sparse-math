///|
/// Metadata for preconditioners used by diagnostics reports and unified
/// preconditioner configuration.
pub(open) trait PreconditionerInfo {
  fn name(Self) -> String
}

///|
pub fn[T : PreconditionerInfo] preconditioner_name(
  preconditioner : T,
) -> String {
  PreconditionerInfo::name(preconditioner)
}

///|
pub impl PreconditionerInfo for IdentityPreconditioner with fn name(
  _self : IdentityPreconditioner,
) -> String {
  "Identity"
}

///|
pub impl PreconditionerInfo for JacobiPreconditioner with fn name(
  _self : JacobiPreconditioner,
) -> String {
  "Jacobi"
}

///|
pub impl PreconditionerInfo for ILU0Preconditioner with fn name(
  _self : ILU0Preconditioner,
) -> String {
  "ILU(0)"
}

///|
fn precond_ext_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn precond_ext_validate_square(
  a : @core.SparseMatrix[Double],
) -> Result[Int32, @core.SparseError] {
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
  if a.cols != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for position = 0; position < a.values.length(); position = position + 1 {
    let col = a.col_indices[position]
    if col < 0 || col >= n {
      return Err(@core.SparseError::DimensionMismatch)
    }
    if !precond_ext_is_finite(a.values[position]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(n)
}

///|
fn precond_ext_normalize(
  a : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  let normalized = match @core.normalize_sparse_matrix(a) {
    Ok(matrix) => matrix
    Err(error) => return Err(error)
  }
  for value in normalized.values {
    if !precond_ext_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(normalized)
}

///|
fn precond_ext_find_col(
  row_ptr : Array[Int32],
  col_indices : Array[Int32],
  row : Int32,
  col : Int32,
) -> Int32 {
  let mut low = row_ptr[row]
  let mut high = row_ptr[row + 1] - 1
  while low <= high {
    let middle = low + (high - low) / 2
    let candidate = col_indices[middle]
    if candidate == col {
      return middle
    }
    if candidate < col {
      low = middle + 1
    } else {
      high = middle - 1
    }
  }
  -1
}

///|
/// Symmetric successive over-relaxation (SSOR) preconditioner.
///
/// For `A` split as `D + L + U`, applying the preconditioner solves
/// `(D + omega L) y = r`, computes `D y`, solves `(D + omega U) x = D y`, and
/// scales by `omega * (2 - omega)`. The matrix must be square with finite
/// entries and non-zero finite diagonal entries; `omega` must satisfy
/// `0 < omega < 2`. The preconditioner accepts non-symmetric square matrices
/// as well, but PCG usage still requires an SPD system.
pub struct SSORPreconditioner {
  n : Int32
  row_ptr : Array[Int32]
  col_indices : Array[Int32]
  values : Array[Double]
  diag_pos : Array[Int32]
  omega : Double
}

///|
/// Builds an SSOR preconditioner with relaxation parameter `omega`.
///
/// Returns `NumericalBreakdown` for invalid `omega` (non-finite or not in
/// `(0, 2)`), malformed CSR storage, non-finite values, or missing/zero
/// diagonal entries; non-square matrices or out-of-range column indices return
/// `DimensionMismatch`. The construction never constructs a dense matrix.
pub fn SSORPreconditioner::from_matrix(
  a : @core.SparseMatrix[Double],
  omega : Double,
) -> Result[SSORPreconditioner, @core.SparseError] {
  if !precond_ext_is_finite(omega) || omega <= 0.0 || omega >= 2.0 {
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
  let row_ptr = normalized.row_ptr
  let col_indices = normalized.col_indices
  let values = normalized.values
  let diag_pos = Array::make(n, -1)
  for row = 0; row < n; row = row + 1 {
    for position = row_ptr[row]
        position < row_ptr[row + 1]
        position = position + 1 {
      if col_indices[position] == row {
        diag_pos[row] = position
      }
    }
    if diag_pos[row] < 0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let diagonal = values[diag_pos[row]]
    if diagonal == 0.0 || !precond_ext_is_finite(diagonal) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(SSORPreconditioner::{ n, row_ptr, col_indices, values, diag_pos, omega, })
}

///|
/// Returns the SSOR relaxation parameter `omega`.
pub fn SSORPreconditioner::omega(self : SSORPreconditioner) -> Double {
  self.omega
}

///|
/// Returns the preconditioner dimension.
pub fn SSORPreconditioner::size(self : SSORPreconditioner) -> Int32 {
  self.n
}

///|
/// Applies the SSOR preconditioner to a residual vector. A length mismatch
/// returns an empty array, matching the other preconditioner implementations.
pub impl Preconditioner for SSORPreconditioner with fn apply(
  self : SSORPreconditioner,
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
    for position = self.row_ptr[row]
        position < self.diag_pos[row]
        position = position + 1 {
      let col = self.col_indices[position]
      sum = sum - self.omega * self.values[position] * y[col]
    }
    y[row] = sum / self.values[self.diag_pos[row]]
  }
  let z = Array::make(self.n, 0.0)
  for row = 0; row < self.n; row = row + 1 {
    z[row] = self.values[self.diag_pos[row]] * y[row]
  }
  let x = Array::make(self.n, 0.0)
  let mut row = self.n - 1
  while row >= 0 {
    let mut sum = z[row]
    for position = self.diag_pos[row] + 1
        position < self.row_ptr[row + 1]
        position = position + 1 {
      let col = self.col_indices[position]
      sum = sum - self.omega * self.values[position] * x[col]
    }
    x[row] = sum / self.values[self.diag_pos[row]]
    row = row - 1
  }
  let scale = self.omega * (2.0 - self.omega)
  for index = 0; index < self.n; index = index + 1 {
    x[index] = x[index] * scale
  }
  x
}

///|
pub impl PreconditionerInfo for SSORPreconditioner with fn name(
  _self : SSORPreconditioner,
) -> String {
  "SSOR"
}

///|
/// Zero-fill incomplete Cholesky preconditioner (IC(0)) for SPD matrices.
///
/// The lower-triangular factor `L` keeps exactly the lower-triangular sparsity
/// pattern already present in the input matrix (plus the diagonal) without
/// introducing fill-in. No dense factorization is constructed. `apply` solves
/// `L L^T z = r` by sparse forward/backward substitution.
pub struct IC0Preconditioner {
  n : Int32
  lower_row_ptr : Array[Int32]
  lower_col_indices : Array[Int32]
  lower_values : Array[Double]
  lower_diag_pos : Array[Int32]
  upper_row_ptr : Array[Int32]
  upper_col_indices : Array[Int32]
  upper_values : Array[Double]
}

///|
/// Builds an IC(0) preconditioner from a symmetric positive-definite CSR
/// matrix.
///
/// Returns `DimensionMismatch` for non-square matrices or out-of-range column
/// indices; malformed CSR storage, non-finite values, missing diagonal
/// entries, asymmetry outside a relative scale tolerance, or zero/negative
/// pivots return `NumericalBreakdown`. Duplicate coordinates are canonicalized
/// before the sparse factorization. The factor preserves the input lower
/// sparsity pattern without fill-in.
pub fn IC0Preconditioner::from_matrix(
  a : @core.SparseMatrix[Double],
) -> Result[IC0Preconditioner, @core.SparseError] {
  let n = match precond_ext_validate_square(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let normalized = match precond_ext_normalize(a) {
    Ok(matrix) => matrix
    Err(error) => return Err(error)
  }
  let row_ptr = normalized.row_ptr
  let col_indices = normalized.col_indices
  let values = normalized.values
  let mut scale = 0.0
  for value in values {
    let magnitude = value.abs()
    if magnitude > scale {
      scale = magnitude
    }
  }
  let symmetry_tolerance = if scale > 0.0 { scale * 1.0e-12 } else { 1.0e-15 }
  for row = 0; row < n; row = row + 1 {
    let mut diagonal_found = false
    for position = row_ptr[row]
        position < row_ptr[row + 1]
        position = position + 1 {
      let col = col_indices[position]
      if col == row {
        diagonal_found = true
      }
      let mirror = precond_ext_find_col(row_ptr, col_indices, col, row)
      if mirror < 0 {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      if (values[position] - values[mirror]).abs() > symmetry_tolerance {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    if !diagonal_found {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }

  let lower_row_ptr = Array::make(n + 1, 0)
  let lower_col_indices : Array[Int32] = []
  let lower_values : Array[Double] = []
  let lower_diag_pos = Array::make(n, -1)
  for row = 0; row < n; row = row + 1 {
    let row_start = lower_row_ptr[row]
    for position = row_ptr[row]
        position < row_ptr[row + 1]
        position = position + 1 {
      let col = col_indices[position]
      if col > row {
        continue
      }
      let a_value = values[position]
      if col < row {
        let mut sum = a_value
        let current_end = lower_col_indices.length()
        for previous = row_start
            previous < current_end
            previous = previous + 1 {
          let k = lower_col_indices[previous]
          let entry = precond_ext_find_col(
            lower_row_ptr, lower_col_indices, col, k,
          )
          if entry >= 0 {
            sum = sum - lower_values[previous] * lower_values[entry]
          }
        }
        let pivot = lower_values[lower_diag_pos[col]]
        if pivot <= 0.0 || !precond_ext_is_finite(pivot) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        let factor_value = sum / pivot
        if !precond_ext_is_finite(factor_value) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        lower_col_indices.push(col)
        lower_values.push(factor_value)
      } else {
        if lower_diag_pos[row] >= 0 {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        let mut diagonal = a_value
        let current_end = lower_col_indices.length()
        for previous = row_start
            previous < current_end
            previous = previous + 1 {
          let factor_value = lower_values[previous]
          diagonal = diagonal - factor_value * factor_value
        }
        if !precond_ext_is_finite(diagonal) || diagonal <= 0.0 {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        let root = diagonal.sqrt()
        if !precond_ext_is_finite(root) || root <= 0.0 {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        lower_col_indices.push(row)
        lower_values.push(root)
        lower_diag_pos[row] = lower_col_indices.length() - 1
      }
    }
    if lower_diag_pos[row] < 0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    lower_row_ptr[row + 1] = lower_col_indices.length()
  }

  let factor_matrix = @core.SparseMatrix::{
    values: lower_values,
    col_indices: lower_col_indices,
    row_ptr: lower_row_ptr,
    cols: n,
  }
  let upper = @core.transpose(factor_matrix)
  Ok(IC0Preconditioner::{
    n,
    lower_row_ptr: factor_matrix.row_ptr,
    lower_col_indices: factor_matrix.col_indices,
    lower_values: factor_matrix.values,
    lower_diag_pos,
    upper_row_ptr: upper.row_ptr,
    upper_col_indices: upper.col_indices,
    upper_values: upper.values,
  })
}

///|
/// Number of stored entries in the sparse IC(0) lower factor (including
/// diagonal entries), useful for verifying that no fill-in was introduced.
pub fn IC0Preconditioner::factor_nnz(self : IC0Preconditioner) -> Int32 {
  self.lower_values.length()
}

///|
/// Returns the preconditioner dimension.
pub fn IC0Preconditioner::size(self : IC0Preconditioner) -> Int32 {
  self.n
}

///|
/// Applies the IC(0) preconditioner by solving `L L^T z = r` with sparse
/// forward and backward substitution. A length mismatch returns an empty
/// array.
pub impl Preconditioner for IC0Preconditioner with fn apply(
  self : IC0Preconditioner,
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
    for position = self.lower_row_ptr[row]
        position < self.lower_diag_pos[row]
        position = position + 1 {
      let col = self.lower_col_indices[position]
      sum = sum - self.lower_values[position] * y[col]
    }
    y[row] = sum / self.lower_values[self.lower_diag_pos[row]]
  }
  let x = Array::make(self.n, 0.0)
  let mut row = self.n - 1
  while row >= 0 {
    let start = self.upper_row_ptr[row]
    let end = self.upper_row_ptr[row + 1]
    let mut sum = y[row]
    for position = start + 1; position < end; position = position + 1 {
      let col = self.upper_col_indices[position]
      sum = sum - self.upper_values[position] * x[col]
    }
    x[row] = sum / self.upper_values[start]
    row = row - 1
  }
  x
}

///|
pub impl PreconditionerInfo for IC0Preconditioner with fn name(
  _self : IC0Preconditioner,
) -> String {
  "IC(0)"
}

///|
/// Applies SSOR into `out[0..n]` reusing `out` as forward/backward
/// substitution scratch, without allocating temporary vectors.
pub fn SSORPreconditioner::apply_into(
  self : SSORPreconditioner,
  r : Array[Double],
  out : Array[Double],
  n : Int32,
) -> Result[Unit, @core.SparseError] {
  if n != self.n || r.length() < n || out.length() < n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for row = 0; row < n; row = row + 1 {
    let mut sum = r[row]
    for position = self.row_ptr[row]
        position < self.diag_pos[row]
        position = position + 1 {
      let col = self.col_indices[position]
      sum = sum - self.omega * self.values[position] * out[col]
    }
    let diagonal = self.values[self.diag_pos[row]]
    if !precond_ext_is_finite(diagonal) || diagonal == 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let value = sum / diagonal
    if !precond_ext_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    out[row] = value
  }
  let mut row = n - 1
  while row >= 0 {
    let diagonal = self.values[self.diag_pos[row]]
    let mut sum = diagonal * out[row]
    for position = self.diag_pos[row] + 1
        position < self.row_ptr[row + 1]
        position = position + 1 {
      let col = self.col_indices[position]
      sum = sum - self.omega * self.values[position] * out[col]
    }
    let value = sum / diagonal
    if !precond_ext_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    out[row] = value
    row = row - 1
  }
  let scale = self.omega * (2.0 - self.omega)
  for index = 0; index < n; index = index + 1 {
    let value = out[index] * scale
    if !precond_ext_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    out[index] = value
  }
  Ok(())
}

///|
/// Applies IC(0) into `out[0..n]` reusing `out` for forward/backward
/// substitution scratch, without allocating temporary vectors.
pub fn IC0Preconditioner::apply_into(
  self : IC0Preconditioner,
  r : Array[Double],
  out : Array[Double],
  n : Int32,
) -> Result[Unit, @core.SparseError] {
  if n != self.n || r.length() < n || out.length() < n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for row = 0; row < n; row = row + 1 {
    let mut sum = r[row]
    for position = self.lower_row_ptr[row]
        position < self.lower_diag_pos[row]
        position = position + 1 {
      let col = self.lower_col_indices[position]
      sum = sum - self.lower_values[position] * out[col]
    }
    let diagonal = self.lower_values[self.lower_diag_pos[row]]
    if !precond_ext_is_finite(diagonal) || diagonal == 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let value = sum / diagonal
    if !precond_ext_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    out[row] = value
  }
  let mut row = n - 1
  while row >= 0 {
    let start = self.upper_row_ptr[row]
    let end = self.upper_row_ptr[row + 1]
    let diagonal = self.upper_values[start]
    if !precond_ext_is_finite(diagonal) || diagonal == 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let mut sum = out[row]
    for position = start + 1; position < end; position = position + 1 {
      let col = self.upper_col_indices[position]
      sum = sum - self.upper_values[position] * out[col]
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
