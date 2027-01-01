///|
/// Computes `y = Aᵀ x` for a CSR matrix `A`.
///
/// `A` has `rows = row_ptr.length() - 1` logical rows and explicit `cols`
/// logical columns. Since `Aᵀ` has `cols` rows and `rows` columns, `x` must
/// have length `rows` and the result has length `csr.cols`. Malformed CSR
/// storage or a vector length mismatch returns `Err(DimensionMismatch)`.
/// Empty matrices, rectangular shapes, zero columns, and duplicate coordinates
/// follow the same accumulation order as `spmv`.
pub fn[T : SparseRing] transpose_mul(
  csr : SparseMatrix[T],
  x : Array[T],
) -> Result[Array[T], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  if x.length() != rows {
    return Err(DimensionMismatch)
  }
  let cols = csr.cols
  let y : Array[T] = Array::make(cols, Zero::zero())
  for row = 0; row < rows; row = row + 1 {
    let x_value = x[row]
    for position = csr.row_ptr[row]
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      let col = csr.col_indices[position]
      y[col] = y[col] + csr.values[position] * x_value
    }
  }
  Ok(y)
}

///|
/// Computes `y = Aᵀ A x` for a CSR matrix `A`.
///
/// The explicit column count defines the input length: `x` must have length
/// `csr.cols`, and the result also has length `csr.cols`. The implementation
/// reuses `spmv` for `A x` and `transpose_mul` for `Aᵀ (A x)`. Malformed CSR
/// storage or a vector length mismatch returns `Err(DimensionMismatch)`.
pub fn[T : SparseRing] transpose_ata_mul(
  csr : SparseMatrix[T],
  x : Array[T],
) -> Result[Array[T], SparseError] {
  if !csr_structure_valid(csr) || x.length() != csr.cols {
    return Err(DimensionMismatch)
  }
  let intermediate = match spmv(csr, x) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  transpose_mul(csr, intermediate)
}
