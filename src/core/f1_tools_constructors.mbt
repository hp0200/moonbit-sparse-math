///|
fn[T] f1_empty_matrix() -> SparseMatrix[T] {
  SparseMatrix::{ values: [], col_indices: [], row_ptr: [0], cols: 0, }
}

///|
fn f1_is_finite_double(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
/// Builds a rectangular identity matrix with explicit logical column count.
///
/// Ones are placed at `(i, i)` for `i < min(rows, cols)`; the remaining rows
/// or columns stay empty while the full explicit shape `rows x cols` is
/// preserved. Invalid negative dimensions return an empty matrix; use
/// `identity_matrix_checked` for `Err(DimensionMismatch)`.
pub fn[T : One] identity_matrix(rows : Int32, cols : Int32) -> SparseMatrix[T] {
  if rows < 0 || cols < 0 {
    return f1_empty_matrix()
  }
  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(rows + 1, 0)
  let diagonal_length = if rows < cols { rows } else { cols }
  for row = 0; row < rows; row = row + 1 {
    if row < diagonal_length {
      values.push(One::one())
      col_indices.push(row)
    }
    row_ptr[row + 1] = values.length()
  }
  SparseMatrix::{ values, col_indices, row_ptr, cols, }
}

///|
/// Validates dimensions before building a rectangular identity matrix.
pub fn[T : One] identity_matrix_checked(
  rows : Int32,
  cols : Int32,
) -> Result[SparseMatrix[T], SparseError] {
  if rows < 0 || cols < 0 {
    return Err(DimensionMismatch)
  }
  Ok(identity_matrix(rows, cols))
}

///|
/// Builds a rectangular diagonal matrix with explicit logical column count.
///
/// `diagonal[i]` is placed at `(i, i)` for `i < min(rows, cols)`. A shorter
/// diagonal leaves the remaining diagonal cells zero, and exact zero entries
/// are omitted from stored storage. A diagonal longer than `min(rows, cols)`
/// is invalid. Trailing empty columns, zero columns, and empty rows are
/// preserved through the explicit `cols` field.
pub fn[T : Zero + Eq] diagonal_matrix(
  rows : Int32,
  cols : Int32,
  diagonal : Array[T],
) -> SparseMatrix[T] {
  if rows < 0 || cols < 0 {
    return f1_empty_matrix()
  }
  let diagonal_length = if rows < cols { rows } else { cols }
  if diagonal.length() > diagonal_length {
    return f1_empty_matrix()
  }
  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(rows + 1, 0)
  for row = 0; row < rows; row = row + 1 {
    if row < diagonal.length() && diagonal[row] != Zero::zero() {
      values.push(diagonal[row])
      col_indices.push(row)
    }
    row_ptr[row + 1] = values.length()
  }
  SparseMatrix::{ values, col_indices, row_ptr, cols, }
}

///|
/// Validates dimensions and diagonal length before building a diagonal matrix.
pub fn[T : Zero + Eq] diagonal_matrix_checked(
  rows : Int32,
  cols : Int32,
  diagonal : Array[T],
) -> Result[SparseMatrix[T], SparseError] {
  if rows < 0 || cols < 0 {
    return Err(DimensionMismatch)
  }
  let diagonal_length = if rows < cols { rows } else { cols }
  if diagonal.length() > diagonal_length {
    return Err(DimensionMismatch)
  }
  Ok(diagonal_matrix(rows, cols, diagonal))
}

///|
/// Number of logical cells on the diagonal with `col - row == offset`.
fn f1_banded_capacity(rows : Int32, cols : Int32, offset : Int32) -> Int32 {
  let first_row = if offset < 0 { -offset } else { 0 }
  let first_col = if offset > 0 { offset } else { 0 }
  if first_row >= rows || first_col >= cols {
    return 0
  }
  let row_span = rows - first_row
  let col_span = cols - first_col
  if row_span < col_span {
    row_span
  } else {
    col_span
  }
}

///|
fn[T] f1_banded_arguments_valid(
  rows : Int32,
  cols : Int32,
  lower_bandwidth : Int32,
  upper_bandwidth : Int32,
  diagonals : Array[Array[T]],
) -> Bool {
  if rows < 0 || cols < 0 || lower_bandwidth < 0 || upper_bandwidth < 0 {
    return false
  }
  let required = lower_bandwidth.to_int64() + upper_bandwidth.to_int64() + 1L
  if required > 2147483647L || diagonals.length().to_int64() != required {
    return false
  }
  for index = 0; index < diagonals.length(); index = index + 1 {
    let offset = index - lower_bandwidth
    if diagonals[index].length() > f1_banded_capacity(rows, cols, offset) {
      return false
    }
  }
  true
}

///|
/// Builds a banded matrix from diagonals ordered by band offset.
///
/// `diagonals[offset + lower_bandwidth]` stores the diagonal whose column is
/// `row + offset` for `-lower_bandwidth <= offset <= upper_bandwidth`, in
/// increasing row order starting at the first valid row of that diagonal.
/// Diagonals may be shorter than their capacity (the missing tail is zero);
/// each stored exact zero is omitted. The result preserves `rows`, explicit
/// `cols`, rectangular shapes, trailing empty columns, and zero columns.
/// Invalid dimensions, negative bandwidths, a wrong number of diagonals, or an
/// overlong diagonal return an empty matrix; use `banded_matrix_checked` for
/// `Err(DimensionMismatch)`.
pub fn[T : Zero + Eq] banded_matrix(
  rows : Int32,
  cols : Int32,
  lower_bandwidth : Int32,
  upper_bandwidth : Int32,
  diagonals : Array[Array[T]],
) -> SparseMatrix[T] {
  if !f1_banded_arguments_valid(
      rows, cols, lower_bandwidth, upper_bandwidth, diagonals,
    ) {
    return f1_empty_matrix()
  }
  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(rows + 1, 0)
  for row = 0; row < rows; row = row + 1 {
    for index = 0; index < diagonals.length(); index = index + 1 {
      let offset = index - lower_bandwidth
      let col64 = row.to_int64() + offset.to_int64()
      if col64 < 0L || col64 >= cols.to_int64() {
        continue
      }
      let col = col64.to_int()
      let diagonal_index = if row < col { row } else { col }
      let diagonal = diagonals[index]
      if diagonal_index < diagonal.length() &&
        diagonal[diagonal_index] != Zero::zero() {
        values.push(diagonal[diagonal_index])
        col_indices.push(col)
      }
    }
    row_ptr[row + 1] = values.length()
  }
  SparseMatrix::{ values, col_indices, row_ptr, cols, }
}

///|
/// Validates banded-matrix parameters before building the matrix.
pub fn[T : Zero + Eq] banded_matrix_checked(
  rows : Int32,
  cols : Int32,
  lower_bandwidth : Int32,
  upper_bandwidth : Int32,
  diagonals : Array[Array[T]],
) -> Result[SparseMatrix[T], SparseError] {
  if !f1_banded_arguments_valid(
      rows, cols, lower_bandwidth, upper_bandwidth, diagonals,
    ) {
    return Err(DimensionMismatch)
  }
  Ok(banded_matrix(rows, cols, lower_bandwidth, upper_bandwidth, diagonals))
}

///|
fn[T : Zero + Eq + SparseMagnitude] f1_from_index_fn_checked(
  rows : Int32,
  cols : Int32,
  threshold : Double,
  value_at : (Int32, Int32) -> T,
) -> Result[SparseMatrix[T], SparseError] {
  if rows < 0 || cols < 0 {
    return Err(DimensionMismatch)
  }
  if !f1_is_finite_double(threshold) || threshold < 0.0 {
    return Err(NumericalBreakdown)
  }
  let values : Array[T] = []
  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(rows + 1, 0)
  for row = 0; row < rows; row = row + 1 {
    for col = 0; col < cols; col = col + 1 {
      let value = value_at(row, col)
      if value == Zero::zero() {
        continue
      }
      let magnitude = SparseMagnitude::magnitude(value)
      if !f1_is_finite_double(magnitude) {
        return Err(NumericalBreakdown)
      }
      if magnitude >= threshold {
        values.push(value)
        col_indices.push(col)
      }
    }
    row_ptr[row + 1] = values.length()
  }
  Ok(SparseMatrix::{ values, col_indices, row_ptr, cols, })
}

///|
/// Builds a sparse matrix by evaluating a row/column-indexed generator.
///
/// Entries are kept when the generated value is non-zero, has a finite
/// magnitude, and `|value| >= threshold`. The threshold must be finite and
/// non-negative; invalid dimensions, an invalid threshold, or a non-finite
/// generated value make the checked variant return `Err` while this unchecked
/// variant safely returns an empty matrix. Explicit `cols` preserves
/// rectangular, zero-column, and trailing empty-column shapes.
pub fn[T : Zero + Eq + SparseMagnitude] from_index_fn(
  rows : Int32,
  cols : Int32,
  threshold : Double,
  value_at : (Int32, Int32) -> T,
) -> SparseMatrix[T] {
  match f1_from_index_fn_checked(rows, cols, threshold, value_at) {
    Ok(matrix) => matrix
    Err(_) => f1_empty_matrix()
  }
}

///|
/// Validates dimensions, threshold, and generated finite values before
/// building a matrix from a row/column-indexed generator.
pub fn[T : Zero + Eq + SparseMagnitude] from_index_fn_checked(
  rows : Int32,
  cols : Int32,
  threshold : Double,
  value_at : (Int32, Int32) -> T,
) -> Result[SparseMatrix[T], SparseError] {
  f1_from_index_fn_checked(rows, cols, threshold, value_at)
}

///|
fn f1_random_next(state : Int64) -> Int64 {
  let mut x = state & 0x7FFF_FFFF_FFFF_FFFFL
  if x == 0L {
    x = 0x1234_5678_9ABC_DEF0L
  }
  x = (x ^ (x << 13)) & 0x7FFF_FFFF_FFFF_FFFFL
  x = (x ^ (x >> 7)) & 0x7FFF_FFFF_FFFF_FFFFL
  x = (x ^ (x << 17)) & 0x7FFF_FFFF_FFFF_FFFFL
  x
}

///|
fn f1_random_sparse_matrix_checked(
  rows : Int32,
  cols : Int32,
  nnz : Int32,
  seed : Int64,
) -> Result[SparseMatrix[Double], SparseError] {
  if rows < 0 || cols < 0 || nnz < 0 {
    return Err(DimensionMismatch)
  }
  let total = rows.to_int64() * cols.to_int64()
  let nnz64 = nnz.to_int64()
  if nnz64 > total {
    return Err(DimensionMismatch)
  }

  let chosen : Array[Int64] = []
  let seen : Map[Int64, Bool] = Map([])
  let mut state = seed
  for slot = total - nnz64; slot < total; slot = slot + 1L {
    state = f1_random_next(state)
    let candidate = state % (slot + 1L)
    let pick = if seen.contains(candidate) { slot } else { candidate }
    seen.set(pick, true)
    chosen.push(pick)
  }

  let coordinates : Array[(Int32, Int32)] = []
  if cols > 0 {
    let cols64 = cols.to_int64()
    for index in chosen {
      let row = (index / cols64).to_int()
      let col = (index % cols64).to_int()
      coordinates.push((row, col))
    }
  }
  coordinates.sort_by((left, right) => {
    if left.0 != right.0 {
      left.0.compare(right.0)
    } else {
      left.1.compare(right.1)
    }
  })

  let values : Array[Double] = []
  for _coordinate in coordinates {
    state = f1_random_next(state)
    let magnitude = (state % 9L).to_int() + 1
    state = f1_random_next(state)
    let sign = if state % 2L == 0L { 1 } else { -1 }
    values.push((sign * magnitude).to_double())
  }

  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(rows + 1, 0)
  let mut coordinate_index = 0
  for row = 0; row < rows; row = row + 1 {
    while coordinate_index < coordinates.length() &&
          coordinates[coordinate_index].0 == row {
      col_indices.push(coordinates[coordinate_index].1)
      coordinate_index = coordinate_index + 1
    }
    row_ptr[row + 1] = col_indices.length()
  }
  Ok(SparseMatrix::{ values, col_indices, row_ptr, cols, })
}

///|
/// Generates a deterministic sparse `Double` matrix with exactly `nnz`
/// distinct stored coordinates.
///
/// Coordinates are drawn deterministically from `seed` and emitted in
/// row-major order with sorted column indices; values are non-zero integers in
/// `[-9, -1] U [1, 9]` converted to `Double`. The same arguments and seed
/// always produce exactly the same arrays. Invalid dimensions, negative or
/// over-capacity `nnz`, and `cols == 0` with positive `nnz` return
/// `Err(DimensionMismatch)`. Explicit `cols` preserves rectangular and
/// zero-column shapes.
pub fn random_sparse_matrix(
  rows : Int32,
  cols : Int32,
  nnz : Int32,
  seed : Int64,
) -> Result[SparseMatrix[Double], SparseError] {
  f1_random_sparse_matrix_checked(rows, cols, nnz, seed)
}

///|
/// Generates a deterministic sparse `Double` matrix from a target density.
///
/// `density` must be finite and in `[0.0, 1.0]`; otherwise
/// `Err(NumericalBreakdown)` is returned. The target `nnz` is
/// `round(density * rows * cols)` (half up), then converted with
/// `random_sparse_matrix`. Invalid dimensions map to `DimensionMismatch`.
pub fn random_sparse_matrix_with_density(
  rows : Int32,
  cols : Int32,
  density : Double,
  seed : Int64,
) -> Result[SparseMatrix[Double], SparseError] {
  if rows < 0 || cols < 0 {
    return Err(DimensionMismatch)
  }
  if !f1_is_finite_double(density) || density < 0.0 || density > 1.0 {
    return Err(NumericalBreakdown)
  }
  let total = rows.to_int64() * cols.to_int64()
  let raw_target = (density * total.to_double() + 0.5).to_int64()
  let target = if raw_target < 0L {
    0L
  } else if raw_target > total {
    total
  } else {
    raw_target
  }
  if target > 2147483647L {
    return Err(DimensionMismatch)
  }
  random_sparse_matrix(rows, cols, target.to_int(), seed)
}
