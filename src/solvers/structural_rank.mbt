///|
fn structural_rank_is_valid(
  csr : @core.SparseMatrix[Double],
) -> (Bool, Int32, Int32) {
  if csr.row_ptr.length() == 0 {
    return (false, 0, 0)
  }
  if csr.values.length() != csr.col_indices.length() {
    return (false, 0, 0)
  }
  let rows = csr.row_ptr.length() - 1
  if csr.row_ptr[0] != 0 || csr.row_ptr[rows] != csr.values.length() {
    return (false, 0, 0)
  }
  for row = 0; row < rows; row = row + 1 {
    let start = csr.row_ptr[row]
    let end = csr.row_ptr[row + 1]
    if start < 0 || end < start || end > csr.values.length() {
      return (false, 0, 0)
    }
  }
  let mut cols : Int32 = 0
  for position = 0; position < csr.col_indices.length(); position = position + 1 {
    let col = csr.col_indices[position]
    if col < 0 {
      return (false, 0, 0)
    }
    if col + 1 > cols {
      cols = col + 1
    }
  }
  (true, rows, cols)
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
/// graph edges. Malformed CSR input yields `0` instead of panicking.
pub fn structural_rank(csr : @core.SparseMatrix[Double]) -> Int32 {
  structural_rank_raw(csr)
}

///|
/// Returns whether the structural rank is smaller than the number of rows.
///
/// Solver matrices are square, for which this is equivalent to the structural
/// rank being smaller than `min(rows, columns)`.
pub fn is_structurally_singular(csr : @core.SparseMatrix[Double]) -> Bool {
  if csr.row_ptr.length() == 0 {
    return true
  }
  let rows = csr.row_ptr.length() - 1
  structural_rank_raw(csr) < rows
}
