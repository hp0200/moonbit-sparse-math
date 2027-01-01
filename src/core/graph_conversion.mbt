///|
fn graph_conversion_normalized_columns(
  csr : SparseMatrix[Double],
  row : Int32,
) -> Array[Int32] {
  let entries : Array[(Int32, Double)] = []
  let max_entries = if csr.values.length() < csr.col_indices.length() {
    csr.values.length()
  } else {
    csr.col_indices.length()
  }
  let start = if csr.row_ptr[row] > 0 { csr.row_ptr[row] } else { 0 }
  let mut end = csr.row_ptr[row + 1]
  if end > max_entries {
    end = max_entries
  }
  for k = start; k < end; k = k + 1 {
    let col = csr.col_indices[k]
    if col >= 0 {
      entries.push((col, csr.values[k]))
    }
  }
  entries.sort_by((left, right) => left.0.compare(right.0))

  let columns : Array[Int32] = []
  let mut entry_index = 0
  while entry_index < entries.length() {
    let col = entries[entry_index].0
    let mut value = entries[entry_index].1
    entry_index = entry_index + 1
    while entry_index < entries.length() && entries[entry_index].0 == col {
      value = value + entries[entry_index].1
      entry_index = entry_index + 1
    }
    if value != 0.0 {
      columns.push(col)
    }
  }
  columns
}

///|
/// Converts a CSR matrix into a directed adjacency list.
///
/// Each row contains the destination node indices for its stored non-zero
/// entries. Duplicate columns are merged, exact zero values are omitted, and
/// the resulting destination lists are sorted and unique. Malformed CSR
/// storage is tolerated defensively: out-of-range entry positions and negative
/// column indices are ignored.
pub fn to_adjacency_list(csr : SparseMatrix[Double]) -> Array[Array[Int32]] {
  if csr.row_ptr.length() == 0 {
    return []
  }

  let rows = csr.row_ptr.length() - 1
  let adjacency : Array[Array[Int32]] = []
  for row = 0; row < rows; row = row + 1 {
    adjacency.push(graph_conversion_normalized_columns(csr, row))
  }
  adjacency
}

///|
/// Validates CSR storage before converting it to an adjacency list.
///
/// Returns `Err(DimensionMismatch)` for malformed CSR storage. Valid inputs,
/// including empty and rectangular matrices, produce the same result as
/// `to_adjacency_list`.
pub fn to_adjacency_list_checked(
  csr : SparseMatrix[Double],
) -> Result[Array[Array[Int32]], SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  Ok(to_adjacency_list(csr))
}

///|
/// Builds a square CSR matrix from a directed adjacency list.
///
/// Every listed edge receives weight `1.0`. Self-loops are preserved, duplicate
/// destinations are removed, and empty rows represent isolated nodes. Every
/// source or destination must be a valid node in `0..<adj.length()`; otherwise
/// the function returns `Err` without constructing a partial matrix.
pub fn from_adjacency_list(
  adjacency : Array[Array[Int32]],
) -> Result[SparseMatrix[Double], String] {
  let nodes = adjacency.length()
  for row = 0; row < nodes; row = row + 1 {
    for col in adjacency[row] {
      if col < 0 || col >= nodes {
        return Err(
          "adjacency list contains invalid edge \{row} -> \{col} for \{nodes} nodes",
        )
      }
    }
  }

  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = Array::make(nodes + 1, 0)
  for row = 0; row < nodes; row = row + 1 {
    let sorted : Array[Int32] = []
    for col in adjacency[row] {
      sorted.push(col)
    }
    sorted.sort_by((left, right) => left.compare(right))

    let mut previous = -1
    for col in sorted {
      if col != previous {
        values.push(1.0)
        col_indices.push(col)
        previous = col
      }
    }
    row_ptr[row + 1] = values.length()
  }

  Ok(SparseMatrix::{ values, col_indices, row_ptr, cols: nodes, })
}
