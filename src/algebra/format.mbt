///|
fn[T] format_csr_valid(csr : @core.SparseMatrix[T]) -> Bool {
  if csr.row_ptr.length() == 0 {
    return false
  }
  if csr.values.length() != csr.col_indices.length() {
    return false
  }
  let rows = csr.row_ptr.length() - 1
  if csr.row_ptr[0] != 0 || csr.row_ptr[rows] != csr.values.length() {
    return false
  }
  for row = 0; row < rows; row = row + 1 {
    let start = csr.row_ptr[row]
    let end = csr.row_ptr[row + 1]
    if start < 0 || end < start || end > csr.values.length() {
      return false
    }
  }
  for col in csr.col_indices {
    if col < 0 {
      return false
    }
  }
  true
}

///|
/// Converts CSR storage into CSC-style storage (columns as rows).
///
/// Malformed CSR storage returns an empty matrix; use `to_csc_checked` to
/// reject malformed input explicitly.
pub fn[T : @core.SparseRing] to_csc(
  csr : @core.SparseMatrix[T],
) -> @core.SparseMatrix[T] {
  if !format_csr_valid(csr) {
    return @core.SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], }
  }
  let rows = csr.row_ptr.length() - 1
  let mut cols = 0
  // 找最大列索引，确定列数
  for c in csr.col_indices {
    if c + 1 > cols {
      cols = c + 1
    }
  }

  // 统计每列非零元个数
  let counts = Array::make(cols, 0)
  for i = 0; i < csr.values.length(); i = i + 1 {
    let col = csr.col_indices[i]
    counts[col] = counts[col] + 1
  }

  // 计算每列的偏移量（即新的 row_ptr）
  let csc_row_ptr = Array::make(cols + 1, 0)
  for j = 0; j < cols; j = j + 1 {
    csc_row_ptr[j + 1] = csc_row_ptr[j] + counts[j]
  }

  let next = Array::make(cols, 0)
  let csc_values = Array::make(csr.values.length(), @core.Zero::zero())
  let csc_row_indices = Array::make(csr.values.length(), 0)

  // 遍历原矩阵，把行号和值填入对应位置
  for i = 0; i < rows; i = i + 1 {
    for k = csr.row_ptr[i]; k < csr.row_ptr[i + 1]; k = k + 1 {
      let col = csr.col_indices[k]
      let pos = csc_row_ptr[col] + next[col]
      csc_values[pos] = csr.values[k]
      csc_row_indices[pos] = i
      next[col] = next[col] + 1
    }
  }

  @core.SparseMatrix::{
    values: csc_values,
    col_indices: csc_row_indices,
    row_ptr: csc_row_ptr,
  }
}

///|
/// Validates CSR storage before converting it to CSC-style storage.
///
/// Returns `Err(DimensionMismatch)` for malformed CSR storage. Valid inputs,
/// including empty and rectangular matrices, produce the same result as
/// `to_csc`.
pub fn[T : @core.SparseRing] to_csc_checked(
  csr : @core.SparseMatrix[T],
) -> Result[@core.SparseMatrix[T], @core.SparseError] {
  if !format_csr_valid(csr) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(to_csc(csr))
}
