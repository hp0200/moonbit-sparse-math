///|
/// Structural statistics for a graph represented by a square sparse matrix.
///
/// Every metric is computed from the normalized directed adjacency list
/// produced by `to_adjacency_list_checked`: duplicate coordinates are summed,
/// exact zeros are dropped, and destination lists are sorted and unique.
/// `degrees` is the out-degree of this normalized adjacency list, while
/// `in_degrees` counts normalized incoming edges. Isolated nodes have neither
/// outgoing nor incoming edges. Connected components treat normalized edges as
/// undirected and are discovered in ascending node order.
pub(all) struct GraphStructureStats {
  nodes : Int32
  edges : Int32
  degrees : Array[Int32]
  in_degrees : Array[Int32]
  degree_distribution : Array[(Int32, Int32)]
  isolated_nodes : Array[Int32]
  self_loops : Array[Int32]
  self_loop_count : Int32
  component_count : Int32
  component_sizes : Array[Int32]
}

///|
/// Computes graph structure statistics for a square sparse matrix.
///
/// The input must be a structurally valid, finite, square CSR matrix with
/// explicit `cols`. Malformed or rectangular input returns
/// `Err(DimensionMismatch)`; non-finite stored values return
/// `Err(NumericalBreakdown)`. The empty `0x0` matrix returns empty arrays and
/// zero counts.
pub fn graph_structure_stats(
  csr : @core.SparseMatrix[Double],
) -> Result[GraphStructureStats, @core.SparseError] {
  if !@core.csr_structure_valid(csr) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let nodes = csr.row_ptr.length() - 1
  if csr.cols != nodes {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in csr.values {
    if value.is_nan() || value.is_inf() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  if nodes == 0 {
    return Ok(GraphStructureStats::{
      nodes: 0,
      edges: 0,
      degrees: [],
      in_degrees: [],
      degree_distribution: [],
      isolated_nodes: [],
      self_loops: [],
      self_loop_count: 0,
      component_count: 0,
      component_sizes: [],
    })
  }

  let adjacency = match @core.to_adjacency_list_checked(csr) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let incoming : Array[Array[Int32]] = []
  for _node = 0; _node < nodes; _node = _node + 1 {
    incoming.push([])
  }
  let degrees = Array::make(nodes, 0)
  let in_degrees = Array::make(nodes, 0)
  let self_loop_flags = Array::make(nodes, false)
  let mut edges = 0
  let mut max_degree = 0

  for row = 0; row < nodes; row = row + 1 {
    let destinations = adjacency[row]
    degrees[row] = destinations.length()
    edges = edges + destinations.length()
    if degrees[row] > max_degree {
      max_degree = degrees[row]
    }
    for col in destinations {
      if col >= 0 && col < nodes {
        in_degrees[col] = in_degrees[col] + 1
        incoming[col].push(row)
      }
      if col == row {
        self_loop_flags[row] = true
      }
    }
  }

  let distribution_counts = Array::make(max_degree + 1, 0)
  for degree in degrees {
    distribution_counts[degree] = distribution_counts[degree] + 1
  }
  let degree_distribution : Array[(Int32, Int32)] = []
  for degree = 0; degree <= max_degree; degree = degree + 1 {
    if distribution_counts[degree] > 0 {
      degree_distribution.push((degree, distribution_counts[degree]))
    }
  }

  let isolated_nodes : Array[Int32] = []
  let self_loops : Array[Int32] = []
  for node = 0; node < nodes; node = node + 1 {
    if degrees[node] == 0 && in_degrees[node] == 0 {
      isolated_nodes.push(node)
    }
    if self_loop_flags[node] {
      self_loops.push(node)
    }
  }

  let visited = Array::make(nodes, false)
  let component_sizes : Array[Int32] = []
  for start = 0; start < nodes; start = start + 1 {
    if visited[start] {
      continue
    }
    visited[start] = true
    let queue : Array[Int32] = [start]
    let mut head = 0
    let mut size = 0
    while head < queue.length() {
      let node = queue[head]
      head = head + 1
      size = size + 1
      for neighbor in adjacency[node] {
        if neighbor >= 0 && neighbor < nodes && !visited[neighbor] {
          visited[neighbor] = true
          queue.push(neighbor)
        }
      }
      for neighbor in incoming[node] {
        if !visited[neighbor] {
          visited[neighbor] = true
          queue.push(neighbor)
        }
      }
    }
    component_sizes.push(size)
  }

  Ok(GraphStructureStats::{
    nodes,
    edges,
    degrees,
    in_degrees,
    degree_distribution,
    isolated_nodes,
    self_loops,
    self_loop_count: self_loops.length(),
    component_count: component_sizes.length(),
    component_sizes,
  })
}
