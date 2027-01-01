///|
/// Boolean semiring sparse matrix multiplication (`AND` for multiplication,
/// `OR` for addition) over CSR inputs.
///
/// The result is a CSR matrix of `Bool` values whose stored entries are
/// exactly the `true` positions of the Boolean product; `false` entries are
/// never stored. Duplicate input coordinates are combined by `OR`, so
/// repeated coordinates cannot create duplicate output columns. Explicit
/// logical column counts are preserved: the result has `b.cols` columns and
/// empty rows/trailing empty columns are retained through `row_ptr`. Empty
/// A matrices (zero rows) produce a zero-row result, matching the existing
/// `matmul` dimension convention; non-empty A requires `a.cols == rows(B)`.
/// Malformed or dimension-incompatible CSR inputs return
/// `Err(DimensionMismatch)`.
pub fn bool_spgemm(
  a : @core.SparseMatrix[Bool],
  b : @core.SparseMatrix[Bool],
) -> Result[@core.SparseMatrix[Bool], @core.SparseError] {
  if !@core.csr_structure_valid(a) || !@core.csr_structure_valid(b) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let a_rows = a.row_ptr.length() - 1
  let b_rows = b.row_ptr.length() - 1
  if a_rows > 0 && a.cols != b_rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let b_cols = b.cols
  let values : Array[Bool] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  let accumulator = Array::make(b_cols, false)
  let touched : Array[UInt64] = Array::make((b_cols + 63) / 64, 0UL)
  for a_row = 0; a_row < a_rows; a_row = a_row + 1 {
    for a_pos = a.row_ptr[a_row]
        a_pos < a.row_ptr[a_row + 1]
        a_pos = a_pos + 1 {
      if !a.values[a_pos] {
        continue
      }
      let b_row = a.col_indices[a_pos]
      for b_pos = b.row_ptr[b_row]
          b_pos < b.row_ptr[b_row + 1]
          b_pos = b_pos + 1 {
        if !b.values[b_pos] {
          continue
        }
        let b_col = b.col_indices[b_pos]
        let word = b_col >> 6
        let bit = 1UL << (b_col & 63)
        if (touched[word] & bit) == 0UL {
          touched[word] = touched[word] | bit
          accumulator[b_col] = true
        }
      }
    }
    for word = 0; word < touched.length(); word = word + 1 {
      let mut bits = touched[word]
      if bits != 0UL {
        while bits != 0UL {
          let b_col = word * 64 + bits.ctz()
          if accumulator[b_col] {
            values.push(true)
            col_indices.push(b_col)
            accumulator[b_col] = false
          }
          bits = bits & (bits - 1UL)
        }
        touched[word] = 0UL
      }
    }
    row_ptr.push(values.length())
  }
  Ok(@core.SparseMatrix::{ values, col_indices, row_ptr, cols: b_cols, })
}

///|
/// Checked entry point for Boolean semiring sparse multiplication.
pub fn bool_spgemm_checked(
  a : @core.SparseMatrix[Bool],
  b : @core.SparseMatrix[Bool],
) -> Result[@core.SparseMatrix[Bool], @core.SparseError] {
  bool_spgemm(a, b)
}

///|
fn minplus_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
/// Min-plus semiring sparse matrix multiplication (`+` for multiplication,
/// `min` for addition) over CSR inputs.
///
/// The additive identity is `+infinity`, represented implicitly by the
/// absence of a stored CSR entry (unreachable pairs are omitted). Input
/// stored values must be finite; `NaN` and `+/-infinity` return
/// `Err(NumericalBreakdown)`. Every finite candidate path sum is combined by
/// `min`; finite results are stored even when the value is exactly `0.0`
/// (zero is an ordinary finite weight in the min-plus semiring and is never
/// dropped). If a sum of finite inputs overflows to a non-finite value, that
/// candidate is treated as unreachable and is not stored; the output never
/// contains `NaN` or infinite values. Duplicate input coordinates contribute
/// parallel paths and are merged by `min` in the output. Explicit `cols`,
/// rectangular/empty matrices, empty rows, and trailing empty columns are
/// preserved. Malformed inputs or incompatible inner dimensions return
/// `Err(DimensionMismatch)`.
pub fn minplus_spgemm(
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  if !@core.csr_structure_valid(a) || !@core.csr_structure_valid(b) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let a_rows = a.row_ptr.length() - 1
  let b_rows = b.row_ptr.length() - 1
  if a_rows > 0 && a.cols != b_rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in a.values {
    if !minplus_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in b.values {
    if !minplus_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  let b_cols = b.cols
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  let infinity = 1.0 / 0.0
  let accumulator = Array::make(b_cols, infinity)
  let touched : Array[UInt64] = Array::make((b_cols + 63) / 64, 0UL)
  for a_row = 0; a_row < a_rows; a_row = a_row + 1 {
    for a_pos = a.row_ptr[a_row]
        a_pos < a.row_ptr[a_row + 1]
        a_pos = a_pos + 1 {
      let a_value = a.values[a_pos]
      let b_row = a.col_indices[a_pos]
      for b_pos = b.row_ptr[b_row]
          b_pos < b.row_ptr[b_row + 1]
          b_pos = b_pos + 1 {
        let candidate = a_value + b.values[b_pos]
        if !minplus_is_finite(candidate) {
          continue
        }
        let b_col = b.col_indices[b_pos]
        let word = b_col >> 6
        let bit = 1UL << (b_col & 63)
        if (touched[word] & bit) == 0UL {
          touched[word] = touched[word] | bit
          accumulator[b_col] = candidate
        } else if candidate < accumulator[b_col] {
          accumulator[b_col] = candidate
        }
      }
    }
    for word = 0; word < touched.length(); word = word + 1 {
      let mut bits = touched[word]
      if bits != 0UL {
        while bits != 0UL {
          let b_col = word * 64 + bits.ctz()
          let value = accumulator[b_col]
          if minplus_is_finite(value) {
            values.push(value)
            col_indices.push(b_col)
          }
          accumulator[b_col] = infinity
          bits = bits & (bits - 1UL)
        }
        touched[word] = 0UL
      }
    }
    row_ptr.push(values.length())
  }
  Ok(@core.SparseMatrix::{ values, col_indices, row_ptr, cols: b_cols, })
}

///|
/// Checked entry point for MinPlus semiring sparse multiplication.
pub fn minplus_spgemm_checked(
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  minplus_spgemm(a, b)
}
