///|
/// Deterministic degree-ordering result.
///
/// `permutation[new_index] = old_index` matches `apply_ordering`, and
/// `inverse_permutation[old_index] = new_index`.
pub(all) struct MinimumDegreeOrdering {
  permutation : Array[Int32]
  inverse_permutation : Array[Int32]
}

///|
fn degree_ordering_validate(
  csr : SparseMatrix[Double],
) -> Result[Int32, SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  if csr.cols != rows {
    return Err(DimensionMismatch)
  }
  for value in csr.values {
    if value.is_nan() || value.is_inf() {
      return Err(NumericalBreakdown)
    }
  }
  Ok(rows)
}

///|
/// Computes a deterministic greedy minimum-degree ordering of a square sparse
/// matrix pattern.
///
/// The sparse pattern is interpreted as an undirected graph (stored zero
/// values and self-loops are ignored, duplicate coordinates are merged through
/// the same adjacency construction used by `rcm_ordering`). At every step the
/// alive node with the smallest current degree is eliminated, with ties broken
/// by the smallest original node index. Fill edges among its alive neighbors
/// are added to the elimination graph.
///
/// Returns `Err(DimensionMismatch)` for malformed or rectangular input and
/// `Err(NumericalBreakdown)` for non-finite stored values. Empty matrices
/// return empty permutations.
pub fn minimum_degree_ordering(
  csr : SparseMatrix[Double],
) -> Result[MinimumDegreeOrdering, SparseError] {
  let n = match degree_ordering_validate(csr) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if n == 0 {
    return Ok(MinimumDegreeOrdering::{
      permutation: [],
      inverse_permutation: [],
    })
  }

  let adjacency = ordering_adjacency(csr)
  let alive = Array::make(n, true)
  let permutation : Array[Int32] = []
  let inverse_permutation = Array::make(n, -1)
  let seen : Array[Int32] = Array::make(n, -1)
  let mut stamp = 0

  for step = 0; step < n; step = step + 1 {
    let mut chosen : Int32 = -1
    let mut chosen_degree : Int32 = 0
    for node = 0; node < n; node = node + 1 {
      if alive[node] {
        let degree = adjacency[node].length()
        if chosen < 0 || degree < chosen_degree {
          chosen = node
          chosen_degree = degree
        }
      }
    }
    if chosen < 0 {
      return Err(NumericalBreakdown)
    }
    permutation.push(chosen)
    inverse_permutation[chosen] = step
    alive[chosen] = false

    let neighbors : Array[Int32] = []
    for neighbor in adjacency[chosen] {
      if alive[neighbor] {
        neighbors.push(neighbor)
      }
    }
    neighbors.sort_by((left, right) => left.compare(right))

    for u in neighbors {
      stamp = stamp + 1
      let updated : Array[Int32] = []
      for w in adjacency[u] {
        if alive[w] && w != chosen && seen[w] != stamp {
          seen[w] = stamp
          updated.push(w)
        }
      }
      for w in neighbors {
        if w != u && seen[w] != stamp {
          seen[w] = stamp
          updated.push(w)
        }
      }
      updated.sort_by((left, right) => left.compare(right))
      adjacency[u] = updated
    }
    adjacency[chosen] = []
  }

  Ok(MinimumDegreeOrdering::{ permutation, inverse_permutation, })
}

///|
/// Computes a deterministic approximate minimum-degree (AMD-style) ordering
/// using a quotient graph with element absorption.
///
/// Eliminated pivots become elements whose member lists represent the cliques
/// created by fill. The approximate external degree of a live variable is its
/// remaining direct variable-neighbour count plus `|element|-1` over adjacent
/// elements. This avoids materializing fill cliques explicitly and is intended
/// as a fill-reducing candidate heavier than RCM and cheaper than exact
/// minimum degree on larger patterns. Ties are broken by the smallest original
/// node index.
///
/// Returns `Err(DimensionMismatch)` for malformed or rectangular input and
/// `Err(NumericalBreakdown)` for non-finite stored values. Empty matrices
/// return empty permutations. The implementation is self-contained MoonBit
/// and does not depend on external graph-ordering libraries.
pub fn approximate_minimum_degree_ordering(
  csr : SparseMatrix[Double],
) -> Result[MinimumDegreeOrdering, SparseError] {
  let n = match degree_ordering_validate(csr) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if n == 0 {
    return Ok(MinimumDegreeOrdering::{
      permutation: [],
      inverse_permutation: [],
    })
  }

  let adjacency = ordering_adjacency(csr)
  let variable_adj : Array[Array[Int32]] = []
  for row in adjacency {
    variable_adj.push(row.copy())
  }
  let variable_elements : Array[Array[Int32]] = []
  let element_members : Array[Array[Int32]] = []
  for _index = 0; _index < n; _index = _index + 1 {
    variable_elements.push([])
    element_members.push([])
  }
  let element_active = Array::make(n, false)
  let eliminated = Array::make(n, false)
  let seen : Array[Int32] = Array::make(n, -1)
  let mut stamp = 0
  let permutation : Array[Int32] = []
  let inverse_permutation = Array::make(n, -1)

  for step = 0; step < n; step = step + 1 {
    let mut chosen : Int32 = -1
    let mut chosen_degree : Int32 = 0
    for node = 0; node < n; node = node + 1 {
      if !eliminated[node] {
        let mut degree = variable_adj[node].length()
        for element in variable_elements[node] {
          if element_active[element] {
            let member_count = element_members[element].length()
            if member_count > 1 {
              degree = degree + (member_count - 1)
            }
          }
        }
        if chosen < 0 || degree < chosen_degree {
          chosen = node
          chosen_degree = degree
        }
      }
    }
    if chosen < 0 {
      return Err(NumericalBreakdown)
    }
    let pivot = chosen
    permutation.push(pivot)
    inverse_permutation[pivot] = step
    eliminated[pivot] = true

    let absorbed_elements : Array[Int32] = []
    for element in variable_elements[pivot] {
      if element_active[element] {
        absorbed_elements.push(element)
      }
    }

    stamp = stamp + 1
    let new_members : Array[Int32] = []
    for neighbor in variable_adj[pivot] {
      if !eliminated[neighbor] && seen[neighbor] != stamp {
        seen[neighbor] = stamp
        new_members.push(neighbor)
      }
    }
    for element in absorbed_elements {
      for member_node in element_members[element] {
        if !eliminated[member_node] &&
          member_node != pivot &&
          seen[member_node] != stamp {
          seen[member_node] = stamp
          new_members.push(member_node)
        }
      }
    }
    new_members.sort_by((left, right) => left.compare(right))

    let has_new_element = new_members.length() > 0
    for member_node in new_members {
      let kept_elements : Array[Int32] = []
      for element in variable_elements[member_node] {
        if !element_active[element] {
          continue
        }
        if absorbed_elements.contains(element) {
          continue
        }
        if !kept_elements.contains(element) {
          kept_elements.push(element)
        }
      }
      if has_new_element {
        kept_elements.push(pivot)
      }
      variable_elements[member_node] = kept_elements

      let kept_adjacency : Array[Int32] = []
      for neighbor in variable_adj[member_node] {
        if !eliminated[neighbor] && neighbor != pivot && seen[neighbor] != stamp {
          kept_adjacency.push(neighbor)
        }
      }
      variable_adj[member_node] = kept_adjacency
    }

    for element in absorbed_elements {
      element_active[element] = false
      element_members[element] = []
    }
    if has_new_element {
      element_active[pivot] = true
      element_members[pivot] = new_members
    } else {
      element_active[pivot] = false
      element_members[pivot] = []
    }
    variable_adj[pivot] = []
    variable_elements[pivot] = []
  }

  Ok(MinimumDegreeOrdering::{ permutation, inverse_permutation, })
}
