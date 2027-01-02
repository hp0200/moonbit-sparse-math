///|
/// Validates structural-rank CSR input and reads its explicit shape.
///
/// Reuses the shared core CSR validator, so malformed storage (empty
/// `row_ptr`, mismatched lengths, non-monotonic or out-of-range row bounds,
/// negative columns, or columns outside `0..<cols`) is rejected. The column
/// count is taken directly from `csr.cols`.
fn structural_rank_is_valid(
  csr : @core.SparseMatrix[Double],
) -> (Bool, Int32, Int32) {
  if !@core.csr_structure_valid(csr) {
    return (false, 0, 0)
  }
  let rows = csr.row_ptr.length() - 1
  (true, rows, csr.cols)
}

///|
fn structural_rank_bfs(
  csr : @core.SparseMatrix[Double],
  rows : Int32,
  pair_u : Array[Int32],
  pair_v : Array[Int32],
  distance : Array[Int32],
) -> Int32 {
  let queue : Array[Int32] = Array::make(rows, 0)
  let mut head : Int32 = 0
  let mut tail : Int32 = 0
  for row = 0; row < rows; row = row + 1 {
    if pair_u[row] == -1 {
      distance[row] = 0
      queue[tail] = row
      tail = tail + 1
    } else {
      distance[row] = -1
    }
  }

  let mut shortest_augmenting_length : Int32 = -1
  while head < tail {
    let row = queue[head]
    head = head + 1
    for position = csr.row_ptr[row]
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      if csr.values[position] == 0.0 {
        continue
      }
      let col = csr.col_indices[position]
      let matched_row = pair_v[col]
      if matched_row == -1 {
        if shortest_augmenting_length == -1 {
          shortest_augmenting_length = distance[row] + 1
        }
      } else if distance[matched_row] == -1 {
        distance[matched_row] = distance[row] + 1
        queue[tail] = matched_row
        tail = tail + 1
      }
    }
  }
  shortest_augmenting_length
}

///|
fn structural_rank_dfs(
  csr : @core.SparseMatrix[Double],
  row : Int32,
  pair_u : Array[Int32],
  pair_v : Array[Int32],
  distance : Array[Int32],
  shortest_augmenting_length : Int32,
) -> Bool {
  for position = csr.row_ptr[row]
      position < csr.row_ptr[row + 1]
      position = position + 1 {
    if csr.values[position] == 0.0 {
      continue
    }
    let col = csr.col_indices[position]
    let matched_row = pair_v[col]
    if matched_row == -1 {
      if distance[row] + 1 != shortest_augmenting_length {
        continue
      }
      pair_u[row] = col
      pair_v[col] = row
      return true
    } else if distance[matched_row] == distance[row] + 1 &&
      structural_rank_dfs(
        csr, matched_row, pair_u, pair_v, distance, shortest_augmenting_length,
      ) {
      pair_u[row] = col
      pair_v[col] = row
      return true
    }
  }
  distance[row] = -1
  false
}

///|
fn structural_rank_raw(csr : @core.SparseMatrix[Double]) -> Int32 {
  let (valid, rows, cols) = structural_rank_is_valid(csr)
  if !valid || rows == 0 || cols == 0 {
    return 0
  }

  let pair_u : Array[Int32] = Array::make(rows, -1)
  let pair_v : Array[Int32] = Array::make(cols, -1)
  let distance : Array[Int32] = Array::make(rows, -1)

  while true {
    let shortest_augmenting_length = structural_rank_bfs(
      csr, rows, pair_u, pair_v, distance,
    )
    if shortest_augmenting_length == -1 {
      break
    }
    for row = 0; row < rows; row = row + 1 {
      if pair_u[row] == -1 {
        let _ = structural_rank_dfs(
          csr, row, pair_u, pair_v, distance, shortest_augmenting_length,
        )
      }
    }
  }

  let mut rank : Int32 = 0
  for row = 0; row < rows; row = row + 1 {
    if pair_u[row] != -1 {
      rank = rank + 1
    }
  }
  rank
}

///|
/// Computes the structural rank of a sparse matrix as the maximum matching
/// size in its row-column bipartite graph.
///
/// Hopcroft-Karp uses BFS to layer shortest augmenting paths and DFS to
/// augment along them, giving `O(E sqrt(V))` time. Stored exact zeros are not
/// graph edges. Malformed CSR input (empty storage, mismatched value and
/// column lengths, non-monotonic or out-of-range `row_ptr`, or negative
/// columns) is not rejected by this unchecked entry: it safely yields `0`
/// instead of panicking. Use `structural_rank_checked` to validate explicitly
/// and receive `Err(SparseError)`.
pub fn structural_rank(csr : @core.SparseMatrix[Double]) -> Int32 {
  structural_rank_raw(csr)
}

///|
/// Returns whether the structural rank is smaller than the number of rows.
///
/// Solver matrices are square, for which this is equivalent to the structural
/// rank being smaller than `min(rows, columns)`. Malformed CSR input safely
/// yields `true` instead of panicking; use
/// `is_structurally_singular_checked` to validate explicitly and receive
/// `Err(SparseError)`.
pub fn is_structurally_singular(csr : @core.SparseMatrix[Double]) -> Bool {
  if !@core.csr_structure_valid(csr) {
    return true
  }
  let rows = csr.row_ptr.length() - 1
  structural_rank_raw(csr) < rows
}

///|
/// Validates CSR storage before computing the structural rank.
///
/// Returns `Err(DimensionMismatch)` for malformed CSR storage (empty
/// `row_ptr`, mismatched value and column lengths, non-monotonic or
/// out-of-range row bounds, or negative columns). Valid inputs produce the
/// same rank as `structural_rank`.
pub fn structural_rank_checked(
  csr : @core.SparseMatrix[Double],
) -> Result[Int32, @core.SparseError] {
  if !@core.csr_structure_valid(csr) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(structural_rank(csr))
}

///|
/// Validates CSR storage before checking structural singularity.
///
/// Returns `Err(DimensionMismatch)` for malformed CSR storage. Valid inputs
/// produce the same result as `is_structurally_singular`.
pub fn is_structurally_singular_checked(
  csr : @core.SparseMatrix[Double],
) -> Result[Bool, @core.SparseError] {
  if !@core.csr_structure_valid(csr) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(is_structurally_singular(csr))
}

///|
/// Computes a row permutation `perm` such that row `i` of the permuted matrix
/// is row `perm[i]` of the original square matrix and its diagonal entry
/// `(i, i)` is a stored nonzero entry. Uses the maximum bipartite matching
/// from Hopcroft-Karp; returns `StructuralSingular` when no perfect matching
/// exists and `DimensionMismatch` for malformed or non-square CSR input.
pub fn structural_row_permutation(
  csr : @core.SparseMatrix[Double],
) -> Result[Array[Int32], @core.SparseError] {
  if !@core.csr_structure_valid(csr) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  let cols = csr.cols
  if rows != cols {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if rows == 0 {
    return Ok([])
  }
  let pair_u : Array[Int32] = Array::make(rows, -1)
  let pair_v : Array[Int32] = Array::make(rows, -1)
  let distance : Array[Int32] = Array::make(rows, -1)
  while true {
    let shortest_augmenting_length = structural_rank_bfs(
      csr, rows, pair_u, pair_v, distance,
    )
    if shortest_augmenting_length == -1 {
      break
    }
    for row = 0; row < rows; row = row + 1 {
      if pair_u[row] == -1 {
        let _ = structural_rank_dfs(
          csr, row, pair_u, pair_v, distance, shortest_augmenting_length,
        )
      }
    }
  }
  for col = 0; col < cols; col = col + 1 {
    if pair_v[col] == -1 {
      return Err(@core.SparseError::StructuralSingular)
    }
  }
  Ok(pair_v)
}
