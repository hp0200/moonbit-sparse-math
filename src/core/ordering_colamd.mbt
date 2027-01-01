///|
/// Computes a COLAMD-style column approximate minimum-degree ordering.
///
/// The input pattern is interpreted as the bipartite graph of rows and
/// columns. Eliminating a column creates a clique among the columns that
/// share a row with it; the implementation maintains that clique implicitly
/// with a quotient graph over columns (variables) and eliminated cliques
/// (elements), using approximate external degrees, aggressive element
/// absorption, and mass elimination of variables whose remaining adjacency is
/// entirely contained in the newly created element. It is therefore a
/// column-intersection-graph ordering rather than the symmetrized minimum
/// degree used by `minimum_degree_ordering` or a bandwidth ordering.
///
/// For a matrix with `m` rows and `n = matrix.cols` columns, the returned
/// `permutation[new_index] = old_column` has length `n` and
/// `inverse_permutation[old_column] = new_index`. Rectangular matrices are
/// ordered by their columns. Malformed CSR storage, negative `cols`, or a
/// stored column outside `0..<cols` returns `Err(DimensionMismatch)`;
/// non-finite stored values return `Err(NumericalBreakdown)`. Explicit zero
/// entries are ignored when building the column-intersection graph. Empty
/// matrices return empty permutations.
pub fn colamd_ordering(
  matrix : SparseMatrix[Double],
) -> Result[MinimumDegreeOrdering, SparseError] {
  colamd_ordering_checked(matrix)
}

///|
/// Checked entry point for `colamd_ordering`.
///
/// This performs the same validation and returns the same
/// `Result` as `colamd_ordering`, mirroring the explicit `*_checked`
/// convention used by the other sparse-matrix entry points.
pub fn colamd_ordering_checked(
  matrix : SparseMatrix[Double],
) -> Result[MinimumDegreeOrdering, SparseError] {
  if !csr_structure_valid(matrix) {
    return Err(DimensionMismatch)
  }
  let rows = matrix.row_ptr.length() - 1
  let cols = matrix.cols
  for value in matrix.values {
    if value.is_nan() || value.is_inf() {
      return Err(NumericalBreakdown)
    }
  }
  if cols == 0 {
    return Ok(MinimumDegreeOrdering::{
      permutation: [],
      inverse_permutation: [],
    })
  }

  let adjacency = colamd_column_intersection_graph(matrix, rows, cols)
  let variable_adj : Array[Array[Int32]] = []
  let variable_elements : Array[Array[Int32]] = []
  let element_members : Array[Array[Int32]] = []
  for column = 0; column < cols; column = column + 1 {
    variable_adj.push(adjacency[column].copy())
    variable_elements.push([])
    element_members.push([])
  }
  let element_active = Array::make(cols, false)
  let eliminated = Array::make(cols, false)
  let seen = Array::make(cols, -1)
  let mut stamp = 0
  let permutation : Array[Int32] = []
  let inverse_permutation = Array::make(cols, -1)

  while permutation.length() < cols {
    let mut pivot : Int32 = -1
    let mut pivot_degree : Int32 = 0
    for column = 0; column < cols; column = column + 1 {
      if eliminated[column] {
        continue
      }
      let degree = colamd_approximate_degree(
        column, variable_adj, variable_elements, element_members, element_active,
        eliminated,
      )
      if pivot < 0 || degree < pivot_degree {
        pivot = column
        pivot_degree = degree
      }
    }
    if pivot < 0 {
      return Err(NumericalBreakdown)
    }

    permutation.push(pivot)
    inverse_permutation[pivot] = permutation.length() - 1
    eliminated[pivot] = true

    stamp = stamp + 1
    let new_members : Array[Int32] = []
    for neighbor in variable_adj[pivot] {
      if !eliminated[neighbor] && seen[neighbor] != stamp {
        seen[neighbor] = stamp
        new_members.push(neighbor)
      }
    }
    let pivot_elements : Array[Int32] = []
    for element in variable_elements[pivot] {
      if element_active[element] {
        pivot_elements.push(element)
        for entry_column in element_members[element] {
          if !eliminated[entry_column] &&
            entry_column != pivot &&
            seen[entry_column] != stamp {
            seen[entry_column] = stamp
            new_members.push(entry_column)
          }
        }
      }
    }
    new_members.sort_by((left, right) => left.compare(right))

    // Aggressive absorption: any active element whose member set is a subset
    // of the new clique is redundant and is absorbed into the new element.
    let absorbed_elements : Array[Int32] = []
    for element in pivot_elements {
      if element_active[element] && !absorbed_elements.contains(element) {
        absorbed_elements.push(element)
      }
    }
    for element = 0; element < cols; element = element + 1 {
      if !element_active[element] || absorbed_elements.contains(element) {
        continue
      }
      let members = element_members[element]
      if members.length() == 0 {
        continue
      }
      let mut subset = true
      for entry_column in members {
        if eliminated[entry_column] || seen[entry_column] != stamp {
          subset = false
          break
        }
      }
      if subset {
        absorbed_elements.push(element)
      }
    }

    for element in absorbed_elements {
      element_active[element] = false
      element_members[element] = []
    }

    let has_new_element = new_members.length() > 0
    for entry_column in new_members {
      let kept_elements : Array[Int32] = []
      for element in variable_elements[entry_column] {
        if !element_active[element] || absorbed_elements.contains(element) {
          continue
        }
        if !kept_elements.contains(element) {
          kept_elements.push(element)
        }
      }
      if has_new_element {
        kept_elements.push(pivot)
      }
      variable_elements[entry_column] = kept_elements

      let kept_adjacency : Array[Int32] = []
      for neighbor in variable_adj[entry_column] {
        if eliminated[neighbor] {
          continue
        }
        if neighbor == pivot || seen[neighbor] == stamp {
          continue
        }
        if !kept_adjacency.contains(neighbor) {
          kept_adjacency.push(neighbor)
        }
      }
      kept_adjacency.sort_by((left, right) => left.compare(right))
      variable_adj[entry_column] = kept_adjacency
    }

    if has_new_element {
      element_active[pivot] = true
      element_members[pivot] = new_members.copy()
    } else {
      element_active[pivot] = false
      element_members[pivot] = []
    }
    variable_adj[pivot] = []
    variable_elements[pivot] = []

    if has_new_element {
      // Mass elimination: a remaining member whose only active element is the
      // newly created element and whose direct adjacency is empty has no
      // neighbor outside this clique. Eliminating such variables together
      // creates no fill beyond the clique already represented by `pivot`.
      let mass_candidates : Array[Int32] = []
      for entry_column in element_members[pivot] {
        if eliminated[entry_column] {
          continue
        }
        if variable_adj[entry_column].length() != 0 {
          continue
        }
        let elements = variable_elements[entry_column]
        if elements.length() == 1 && elements[0] == pivot {
          mass_candidates.push(entry_column)
        }
      }
      mass_candidates.sort_by((left, right) => left.compare(right))
      if mass_candidates.length() > 0 {
        let remaining_members : Array[Int32] = []
        for entry_column in element_members[pivot] {
          if mass_candidates.contains(entry_column) {
            continue
          }
          remaining_members.push(entry_column)
        }
        for entry_column in mass_candidates {
          if eliminated[entry_column] {
            continue
          }
          eliminated[entry_column] = true
          permutation.push(entry_column)
          inverse_permutation[entry_column] = permutation.length() - 1
          variable_adj[entry_column] = []
          variable_elements[entry_column] = []
        }
        element_members[pivot] = remaining_members
        if remaining_members.length() <= 1 {
          element_active[pivot] = false
          if remaining_members.length() == 1 {
            let survivor = remaining_members[0]
            let kept_elements : Array[Int32] = []
            for element in variable_elements[survivor] {
              if element != pivot && element_active[element] {
                kept_elements.push(element)
              }
            }
            variable_elements[survivor] = kept_elements
          }
          element_members[pivot] = []
        }
      }
    }
  }

  Ok(MinimumDegreeOrdering::{ permutation, inverse_permutation, })
}

///|
/// Builds the column-intersection graph of the nonzero pattern of `matrix`.
///
/// Two distinct columns are adjacent when they share a row containing at
/// least one nonzero entry in each column. Duplicate row coordinates and
/// explicit zeros are ignored.
fn colamd_column_intersection_graph(
  matrix : SparseMatrix[Double],
  rows : Int32,
  cols : Int32,
) -> Array[Array[Int32]] {
  let graph : Array[Array[Int32]] = []
  for _column = 0; _column < cols; _column = _column + 1 {
    graph.push([])
  }
  let seen = Array::make(cols, -1)
  for row = 0; row < rows; row = row + 1 {
    let row_columns : Array[Int32] = []
    for position = matrix.row_ptr[row]
        position < matrix.row_ptr[row + 1]
        position = position + 1 {
      if matrix.values[position] == 0.0 {
        continue
      }
      let column = matrix.col_indices[position]
      if seen[column] != row {
        seen[column] = row
        row_columns.push(column)
      }
    }
    let count = row_columns.length()
    for first = 0; first < count; first = first + 1 {
      let source = row_columns[first]
      for second = 0; second < count; second = second + 1 {
        if first != second {
          graph[source].push(row_columns[second])
        }
      }
    }
  }
  for column = 0; column < cols; column = column + 1 {
    let neighbors = graph[column]
    neighbors.sort_by((left, right) => left.compare(right))
    let unique : Array[Int32] = []
    for neighbor in neighbors {
      if unique.length() == 0 || unique[unique.length() - 1] != neighbor {
        unique.push(neighbor)
      }
    }
    graph[column] = unique
  }
  graph
}

///|
/// Approximate external variable degree in the COLAMD quotient graph.
///
/// Direct live variable neighbours are counted once, and each adjacent active
/// element contributes `|element| - 1` (the number of possible new variable
/// neighbours in that clique). Ties in pivot selection are resolved by the
/// caller in ascending original column order.
fn colamd_approximate_degree(
  column : Int32,
  variable_adj : Array[Array[Int32]],
  variable_elements : Array[Array[Int32]],
  element_members : Array[Array[Int32]],
  element_active : Array[Bool],
  eliminated : Array[Bool],
) -> Int32 {
  let mut degree = 0
  for neighbor in variable_adj[column] {
    if !eliminated[neighbor] {
      degree = degree + 1
    }
  }
  for element in variable_elements[column] {
    if element_active[element] {
      let members = element_members[element].length()
      if members > 1 {
        degree = degree + (members - 1)
      }
    }
  }
  degree
}
