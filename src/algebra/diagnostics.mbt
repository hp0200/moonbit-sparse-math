///|
fn diagnostics_column_count(csr : @core.SparseMatrix[Double]) -> Int32 {
  let rows = csr.row_ptr.length() - 1
  let mut max_col : Int32 = -1
  for col in csr.col_indices {
    if col > max_col {
      max_col = col
    }
  }
  if max_col < 0 {
    // CSR does not store an explicit column count. An all-zero matrix is
    // treated as square; otherwise the width is inferred from the pattern.
    rows
  } else {
    max_col + 1
  }
}

///|
fn diagnostics_scale(csr : @core.SparseMatrix[Double]) -> Double {
  let mut scale = 0.0
  for value in csr.values {
    if value.is_nan() || value.is_inf() {
      return -1.0
    }
    let magnitude = value.abs()
    if magnitude > scale {
      scale = magnitude
    }
  }
  scale
}

///|
/// Checks whether a matrix is square and structurally symmetric.
///
/// Values are compared with a relative tolerance of `1e-12` based on the
/// largest stored magnitude. Explicitly stored zeros are treated as absent.
/// Duplicate coordinates are summed in row order, matching the original
/// mirror-lookup semantics. Runs in O(rows + nnz) time and O(rows + nnz)
/// temporary space.
pub fn is_symmetric(csr : @core.SparseMatrix[Double]) -> Bool {
  let rows = csr.row_ptr.length() - 1
  if diagnostics_column_count(csr) != rows {
    return false
  }

  let scale = diagnostics_scale(csr)
  if scale < 0.0 {
    return false
  }
  let tolerance = scale * 1.0e-12
  if rows <= 0 {
    return true
  }

  // First pass: validate column indices and count entries per column for a
  // column-major view of the stored entries.
  let column_counts = Array::make(rows, 0)
  let mut covered_entries = 0
  for row = 0; row < rows; row = row + 1 {
    let start = csr.row_ptr[row]
    let end = csr.row_ptr[row + 1]
    for pos = start; pos < end; pos = pos + 1 {
      let col = csr.col_indices[pos]
      if col < 0 || col >= rows {
        return false
      }
      column_counts[col] = column_counts[col] + 1
      covered_entries += 1
    }
  }
  if covered_entries == 0 {
    return true
  }

  // Build the column-major list of original entry positions once. Rows are
  // visited in ascending order, so each column preserves the same accumulation
  // order that the old per-row mirror lookup used for duplicate coordinates.
  let column_offsets = Array::make(rows + 1, 0)
  let mut total = 0
  for col = 0; col < rows; col = col + 1 {
    column_offsets[col] = total
    let count = column_counts[col]
    column_counts[col] = total
    total += count
  }
  column_offsets[rows] = total

  let column_rows = Array::make(total, 0)
  let column_positions = Array::make(total, 0)
  for row = 0; row < rows; row = row + 1 {
    let start = csr.row_ptr[row]
    let end = csr.row_ptr[row + 1]
    for pos = start; pos < end; pos = pos + 1 {
      let col = csr.col_indices[pos]
      let destination = column_counts[col]
      column_rows[destination] = row
      column_positions[destination] = pos
      column_counts[col] = destination + 1
    }
  }

  // Aggregate column i by source row into mirror_by_row, then check every
  // stored entry of row i against its mirror sum.
  let mirror_by_row = Array::make(rows, 0.0)
  for row = 0; row < rows; row = row + 1 {
    let column_start = column_offsets[row]
    let column_end = column_offsets[row + 1]
    for index = column_start; index < column_end; index = index + 1 {
      let source_row = column_rows[index]
      let source_value = csr.values[column_positions[index]]
      mirror_by_row[source_row] = mirror_by_row[source_row] + source_value
    }

    let start = csr.row_ptr[row]
    let end = csr.row_ptr[row + 1]
    for pos = start; pos < end; pos = pos + 1 {
      let value = csr.values[pos]
      if value.abs() <= tolerance {
        continue
      }
      let mirror = mirror_by_row[csr.col_indices[pos]]
      if (value - mirror).abs() > tolerance {
        return false
      }
    }

    for index = column_start; index < column_end; index = index + 1 {
      mirror_by_row[column_rows[index]] = 0.0
    }
  }
  true
}

///|
/// Three-valued result for symmetric positive-definite classification.
///
/// `PositiveDefinite` means SPD was certified by the bounded diagnostic;
/// `NotPositiveDefinite` means a symmetry/shape/non-positive-pivot condition
/// proved that the matrix is not SPD; `Undecidable` means the diagnostic could
/// not certify or disprove SPD within its tolerance/sparse-check limits.
#derive(Eq, Debug)
pub(all) enum PositiveDefiniteStatus {
  PositiveDefinite
  NotPositiveDefinite
  Undecidable
}

///|
const SPD_DENSE_CHECK_LIMIT : Int32 = 128

///|
fn is_positive_definite_dense_status(
  csr : @core.SparseMatrix[Double],
) -> PositiveDefiniteStatus {
  if !is_symmetric(csr) {
    return NotPositiveDefinite
  }

  let n = csr.row_ptr.length() - 1
  if n == 0 {
    return NotPositiveDefinite
  }

  let scale = diagnostics_scale(csr)
  let tolerance = scale * 1.0e-12
  let matrix : Array[Array[Double]] = []
  for i = 0; i < n; i = i + 1 {
    matrix.push(Array::make(n, 0.0))
  }
  for i = 0; i < n; i = i + 1 {
    for k = csr.row_ptr[i]; k < csr.row_ptr[i + 1]; k = k + 1 {
      let j = csr.col_indices[k]
      matrix[i][j] = matrix[i][j] + csr.values[k]
    }
  }

  for i = 0; i < n; i = i + 1 {
    for j = 0; j <= i; j = j + 1 {
      let mut sum = matrix[i][j]
      for k = 0; k < j; k = k + 1 {
        sum = sum - matrix[i][k] * matrix[j][k]
      }
      if i == j {
        if sum.is_nan() || sum.is_inf() {
          return Undecidable
        }
        if sum <= 0.0 {
          return NotPositiveDefinite
        }
        if sum <= tolerance {
          return Undecidable
        }
        matrix[i][j] = sum.sqrt()
      } else {
        let pivot = matrix[j][j]
        if pivot.is_nan() || pivot.is_inf() {
          return Undecidable
        }
        if pivot.abs() <= tolerance {
          return Undecidable
        }
        matrix[i][j] = sum / pivot
      }
    }
  }
  PositiveDefinite
}

///|
/// Sparse sufficient SPD certification for large matrices.
///
/// A symmetric matrix with strictly positive diagonal entries that is strictly
/// row diagonally dominant is positive definite by Gershgorin's theorem.
/// This check is O(nnz + n) and allocates no n-by-n storage. A failure to pass
/// this sufficient condition is conservative and reported as `Undecidable`
/// (unless a non-positive diagonal proves non-SPD).
fn is_positive_definite_sparse_status(
  csr : @core.SparseMatrix[Double],
) -> PositiveDefiniteStatus {
  let n = csr.row_ptr.length() - 1
  let scale = diagnostics_scale(csr)
  let tolerance = scale * 1.0e-12
  let mut undecidable = false
  for row = 0; row < n; row = row + 1 {
    let mut diagonal = 0.0
    let mut off_diagonal = 0.0
    for position = csr.row_ptr[row]
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      let col = csr.col_indices[position]
      let value = csr.values[position]
      if col == row {
        diagonal = diagonal + value
      } else {
        off_diagonal = off_diagonal + value.abs()
      }
    }
    if !diagonal.is_nan() && !diagonal.is_inf() && diagonal <= 0.0 {
      return NotPositiveDefinite
    }
    if diagonal.is_nan() ||
      diagonal.is_inf() ||
      off_diagonal.is_nan() ||
      off_diagonal.is_inf() ||
      diagonal <= tolerance ||
      diagonal <= off_diagonal {
      undecidable = true
    }
  }
  if undecidable {
    Undecidable
  } else {
    PositiveDefinite
  }
}

///|
/// Checks whether a matrix is symmetric positive definite (compatibility
/// predicate).
///
/// Returns `true` only when `is_positive_definite_checked` returns
/// `Ok(PositiveDefinite)`. A `false` result is conservative: it covers both a
/// matrix determined not to be SPD and a matrix whose SPD status is undecidable
/// by the bounded diagnostic (for example, a symmetric finite matrix larger
/// than `128` that is not strictly diagonally dominant). Use
/// `is_positive_definite_checked` when those cases must be distinguished.
///
/// For `n <= 128`, this preserves the existing dense Cholesky diagnostic using
/// the same relative tolerance (`scale * 1e-12`). For larger matrices it avoids
/// the O(n^2) dense allocation and uses an O(nnz + n) conservative sparse check:
/// symmetry, finite positive diagonal and strict row diagonal dominance are
/// required to certify SPD. Empty matrices and failed symmetry/shape checks
/// remain `false`, matching the previous API behavior.
pub fn is_positive_definite(csr : @core.SparseMatrix[Double]) -> Bool {
  match is_positive_definite_checked(csr) {
    Ok(PositiveDefinite) => true
    Ok(_) | Err(_) => false
  }
}

///|
/// Classifies symmetric positive definiteness with an explicit undecidable
/// state while preserving the conservative `is_positive_definite` predicate.
///
/// Validates CSR storage and stored values before classifying:
/// - malformed CSR storage returns `Err(DimensionMismatch)`;
/// - NaN or infinite stored values return `Err(NumericalBreakdown)`.
///
/// For validated finite matrices:
/// - `Ok(PositiveDefinite)`: dense Cholesky (for `n <= 128`) exceeds the
///   relative tolerance at every pivot, or a large matrix passes the sparse
///   diagonal-dominance SPD certificate;
/// - `Ok(NotPositiveDefinite)`: the matrix is empty, is not square/symmetric,
///   or dense Cholesky finds a non-positive pivot;
/// - `Ok(Undecidable)`: a positive dense pivot lies within the tolerance band,
///   a finite intermediate overflows, or a large symmetric finite matrix fails
///   the sparse sufficient certificate without a non-positive diagonal proof.
///
/// `is_positive_definite` remains compatible and maps `NotPositiveDefinite`,
/// `Undecidable`, and validation errors to `false`.
pub fn is_positive_definite_checked(
  csr : @core.SparseMatrix[Double],
) -> Result[PositiveDefiniteStatus, @core.SparseError] {
  if !@core.csr_structure_valid(csr) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in csr.values {
    if value.is_nan() || value.is_inf() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  let n = csr.row_ptr.length() - 1
  if n <= SPD_DENSE_CHECK_LIMIT {
    return Ok(is_positive_definite_dense_status(csr))
  }
  if !is_symmetric(csr) {
    return Ok(NotPositiveDefinite)
  }
  Ok(is_positive_definite_sparse_status(csr))
}

///|
/// Returns the connected-component ID for every row of the matrix.
///
/// The matrix pattern is interpreted as an undirected graph: every stored
/// non-zero entry `(i, j)` creates an edge in both directions. Component IDs
/// start at zero and are assigned by the smallest unvisited row index. Explicit
/// zero entries do not create graph edges.
pub fn get_connected_components(
  csr : @core.SparseMatrix[Double],
) -> Array[Int32] {
  let nodes = csr.row_ptr.length() - 1
  let adjacency : Array[Array[Int32]] = []
  for i = 0; i < nodes; i = i + 1 {
    adjacency.push([])
  }
  for i = 0; i < nodes; i = i + 1 {
    for k = csr.row_ptr[i]; k < csr.row_ptr[i + 1]; k = k + 1 {
      let j = csr.col_indices[k]
      if j < 0 || j >= nodes || csr.values[k] == 0.0 {
        continue
      }
      adjacency[i].push(j)
      if j != i {
        adjacency[j].push(i)
      }
    }
  }

  let components : Array[Int32] = Array::make(nodes, -1)
  let mut component_id = 0
  for start = 0; start < nodes; start = start + 1 {
    if components[start] != -1 {
      continue
    }
    let queue : Array[Int32] = []
    queue.push(start)
    components[start] = component_id
    let mut head = 0
    while head < queue.length() {
      let node = queue[head]
      head = head + 1
      for neighbor in adjacency[node] {
        if components[neighbor] == -1 {
          components[neighbor] = component_id
          queue.push(neighbor)
        }
      }
    }
    component_id = component_id + 1
  }
  components
}
