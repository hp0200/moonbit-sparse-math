///|
/// Common interface for linear solvers over real CSR matrices.
pub(open) trait LinearSolver {
  fn solve(self : Self, a : @core.SparseMatrix[Double], b : Array[Double]) -> Result[
    Array[Double],
    @core.SparseError,
  ]
}

///|
/// Common interface for residual preconditioners.
pub(open) trait Preconditioner {
  fn apply(self : Self, r : Array[Double]) -> Array[Double]
}

///|
fn interfaces_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
/// Identity preconditioner that leaves residual vectors unchanged.
pub struct IdentityPreconditioner {}

///|
pub fn IdentityPreconditioner::new() -> IdentityPreconditioner {
  IdentityPreconditioner::{ }
}

///|
pub impl Preconditioner for IdentityPreconditioner with fn apply(
  _self : IdentityPreconditioner,
  r : Array[Double],
) -> Array[Double] {
  r.copy()
}

///|
/// Jacobi preconditioner backed by precomputed inverse diagonal entries.
pub struct JacobiPreconditioner {
  inv_diag : Array[Double]
}

///|
pub fn JacobiPreconditioner::from_matrix(
  a : @core.SparseMatrix[Double],
) -> Result[JacobiPreconditioner, @core.SparseError] {
  if a.row_ptr.length() == 0 ||
    a.values.length() != a.col_indices.length() ||
    a.row_ptr[0] != 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let rows = a.row_ptr.length() - 1
  if a.row_ptr[rows] != a.values.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if a.cols != rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let inv_diag = Array::make(rows, 0.0)
  for row = 0; row < rows; row = row + 1 {
    let start = a.row_ptr[row]
    let end = a.row_ptr[row + 1]
    if start < 0 || end < start || end > a.values.length() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let mut diagonal_found = false
    let mut diagonal = 0.0
    for position = start; position < end; position = position + 1 {
      let col = a.col_indices[position]
      if col < 0 || col >= rows {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      let value = a.values[position]
      if !interfaces_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      if col == row {
        diagonal = value
        diagonal_found = true
      }
    }
    if !diagonal_found || diagonal == 0.0 || !interfaces_is_finite(diagonal) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    inv_diag[row] = 1.0 / diagonal
  }
  Ok(JacobiPreconditioner::{ inv_diag, })
}

///|
pub impl Preconditioner for JacobiPreconditioner with fn apply(
  self : JacobiPreconditioner,
  r : Array[Double],
) -> Array[Double] {
  let scaled = r.copy()
  let length = if r.length() < self.inv_diag.length() {
    r.length()
  } else {
    self.inv_diag.length()
  }
  for i = 0; i < length; i = i + 1 {
    scaled[i] = self.inv_diag[i] * r[i]
  }
  scaled
}

///|
/// Writes `r` into `out[0..n]` without allocating (Identity preconditioner).
pub fn IdentityPreconditioner::apply_into(
  _self : IdentityPreconditioner,
  r : Array[Double],
  out : Array[Double],
  n : Int32,
) -> Result[Unit, @core.SparseError] {
  if n < 0 || r.length() < n || out.length() < n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for index = 0; index < n; index = index + 1 {
    out[index] = r[index]
  }
  Ok(())
}

///|
/// Applies Jacobi scaling into `out[0..n]` without allocating.
pub fn JacobiPreconditioner::apply_into(
  self : JacobiPreconditioner,
  r : Array[Double],
  out : Array[Double],
  n : Int32,
) -> Result[Unit, @core.SparseError] {
  if n != self.inv_diag.length() || r.length() < n || out.length() < n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for index = 0; index < n; index = index + 1 {
    let value = self.inv_diag[index] * r[index]
    if !interfaces_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    out[index] = value
  }
  Ok(())
}
