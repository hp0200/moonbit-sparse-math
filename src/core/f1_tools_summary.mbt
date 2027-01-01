///|
/// Structural summary of a CSR matrix with explicit logical column count.
///
/// `nnz` and `row_nnz` count stored entries whose value is not exact zero;
/// duplicate coordinates are not merged. `empty_columns` is derived from the
/// explicit `cols` field, so trailing and all-zero columns are included.
pub(all) struct MatrixSummary {
  rows : Int32
  cols : Int32
  nnz : Int32
  density : Double
  sparsity : Double
  row_nnz : Array[Int32]
  max_row_nnz : Int32
  empty_rows : Array[Int32]
  empty_columns : Array[Int32]
}

///|
fn f1_matrix_density(rows : Int32, cols : Int32, nnz : Int32) -> Double {
  let total = rows.to_double() * cols.to_double()
  if total <= 0.0 {
    0.0
  } else {
    nnz.to_double() / total
  }
}

///|
/// Returns the logical `(rows, explicit cols)` dimensions of a CSR matrix.
///
/// Malformed CSR storage or negative `cols` returns `Err(DimensionMismatch)`.
pub fn[T] matrix_dimensions(
  csr : SparseMatrix[T],
) -> Result[(Int32, Int32), SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  Ok((csr.row_ptr.length() - 1, csr.cols))
}

///|
/// Counts stored entries whose value is not exact zero.
///
/// Malformed CSR storage returns `Err(DimensionMismatch)`. Duplicate
/// coordinates are counted separately; call `normalize_sparse_matrix` first
/// for a canonical count.
pub fn[T : Zero + Eq] matrix_nnz(
  csr : SparseMatrix[T],
) -> Result[Int32, SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let mut nnz = 0
  for value in csr.values {
    if value != Zero::zero() {
      nnz = nnz + 1
    }
  }
  Ok(nnz)
}

///|
/// Fraction `nnz / (rows * explicit cols)`; empty or zero-column matrices
/// report `0.0`. Malformed CSR storage returns `Err(DimensionMismatch)`.
pub fn[T : Zero + Eq] matrix_density(
  csr : SparseMatrix[T],
) -> Result[Double, SparseError] {
  let nnz = match matrix_nnz(csr) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let rows = csr.row_ptr.length() - 1
  Ok(f1_matrix_density(rows, csr.cols, nnz))
}

///|
/// Fraction of logical cells whose stored value is exact zero:
/// `1.0 - density`; empty or zero-column matrices report `1.0`. Malformed CSR
/// storage returns `Err(DimensionMismatch)`.
pub fn[T : Zero + Eq] matrix_sparsity(
  csr : SparseMatrix[T],
) -> Result[Double, SparseError] {
  let density = match matrix_density(csr) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(1.0 - density)
}

///|
/// Per-row count of stored entries whose value is not exact zero.
///
/// Malformed CSR storage returns `Err(DimensionMismatch)`. Duplicate
/// coordinates are counted separately.
pub fn[T : Zero + Eq] row_nnz(
  csr : SparseMatrix[T],
) -> Result[Array[Int32], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  let counts = Array::make(rows, 0)
  for row = 0; row < rows; row = row + 1 {
    let mut count = 0
    for position = csr.row_ptr[row]
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      if csr.values[position] != Zero::zero() {
        count = count + 1
      }
    }
    counts[row] = count
  }
  Ok(counts)
}

///|
/// Maximum per-row count of non-exact-zero stored entries, or `0` for empty
/// matrices. Malformed CSR storage returns `Err(DimensionMismatch)`.
pub fn[T : Zero + Eq] max_row_nnz(
  csr : SparseMatrix[T],
) -> Result[Int32, SparseError] {
  let counts = match row_nnz(csr) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let mut maximum = 0
  for count in counts {
    if count > maximum {
      maximum = count
    }
  }
  Ok(maximum)
}

///|
/// Indices of rows whose stored entries are all exact zero.
///
/// Malformed CSR storage returns `Err(DimensionMismatch)`.
pub fn[T : Zero + Eq] empty_rows(
  csr : SparseMatrix[T],
) -> Result[Array[Int32], SparseError] {
  let counts = match row_nnz(csr) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let indices : Array[Int32] = []
  for row = 0; row < counts.length(); row = row + 1 {
    if counts[row] == 0 {
      indices.push(row)
    }
  }
  Ok(indices)
}

///|
/// Indices of columns in `0..<explicit cols` with no non-exact-zero stored
/// entry.
///
/// Trailing empty columns and all-zero columns are reported, and a matrix
/// with rows but zero columns reports an empty list. Malformed CSR storage
/// returns `Err(DimensionMismatch)`.
pub fn[T : Zero + Eq] empty_columns(
  csr : SparseMatrix[T],
) -> Result[Array[Int32], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  let used = Array::make(csr.cols, false)
  for row = 0; row < rows; row = row + 1 {
    for position = csr.row_ptr[row]
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      if csr.values[position] != Zero::zero() {
        let col = csr.col_indices[position]
        used[col] = true
      }
    }
  }
  let indices : Array[Int32] = []
  for col = 0; col < csr.cols; col = col + 1 {
    if !used[col] {
      indices.push(col)
    }
  }
  Ok(indices)
}

///|
/// Builds a complete F1-7 structural summary in one validated pass.
///
/// Malformed CSR storage or negative `cols` returns `Err(DimensionMismatch)`.
/// Explicit `cols`, including zero-column and trailing empty-column shapes,
/// determines density, sparsity, and empty-column indices.
pub fn[T : Zero + Eq] matrix_summary(
  csr : SparseMatrix[T],
) -> Result[MatrixSummary, SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  let cols = csr.cols
  let row_counts = Array::make(rows, 0)
  let column_used = Array::make(cols, false)
  let mut nnz = 0
  for row = 0; row < rows; row = row + 1 {
    let mut count = 0
    for position = csr.row_ptr[row]
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      if csr.values[position] != Zero::zero() {
        count = count + 1
        let col = csr.col_indices[position]
        column_used[col] = true
      }
    }
    row_counts[row] = count
    nnz = nnz + count
  }
  let mut max_count = 0
  let empty_row_indices : Array[Int32] = []
  for row = 0; row < rows; row = row + 1 {
    let count = row_counts[row]
    if count > max_count {
      max_count = count
    }
    if count == 0 {
      empty_row_indices.push(row)
    }
  }
  let empty_column_indices : Array[Int32] = []
  for col = 0; col < cols; col = col + 1 {
    if !column_used[col] {
      empty_column_indices.push(col)
    }
  }
  let density = f1_matrix_density(rows, cols, nnz)
  Ok(MatrixSummary::{
    rows,
    cols,
    nnz,
    density,
    sparsity: 1.0 - density,
    row_nnz: row_counts,
    max_row_nnz: max_count,
    empty_rows: empty_row_indices,
    empty_columns: empty_column_indices,
  })
}
