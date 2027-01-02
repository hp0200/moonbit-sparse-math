///|
/// Internal deterministic minimum-degree ordering for sparse Cholesky.
priv struct CholeskyOrdering {
  permutation : Array[Int32]
  inverse_permutation : Array[Int32]
}

///|
fn cholesky_minimum_degree_ordering(
  a : @core.SparseMatrix[Double],
) -> Result[CholeskyOrdering, @core.SparseError] {
  let n = match symbolic_matrix_size(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let adjacency : Array[Array[Int32]] = []
  for _i = 0; _i < n; _i = _i + 1 {
    adjacency.push([])
  }
  for row = 0; row < n; row = row + 1 {
    for pos = a.row_ptr[row]; pos < a.row_ptr[row + 1]; pos = pos + 1 {
      let col = a.col_indices[pos]
      if col != row && a.values[pos] != 0.0 {
        if !adjacency[row].contains(col) {
          adjacency[row].push(col)
        }
        if !adjacency[col].contains(row) {
          adjacency[col].push(row)
        }
      }
    }
  }

  let alive : Array[Bool] = Array::make(n, true)
  let permutation : Array[Int32] = []
  let inverse_permutation : Array[Int32] = Array::make(n, -1)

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
      return Err(@core.SparseError::NumericalBreakdown)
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
      let updated : Array[Int32] = []
      for w in adjacency[u] {
        if alive[w] && !updated.contains(w) {
          updated.push(w)
        }
      }
      for w in neighbors {
        if w != u && !updated.contains(w) {
          updated.push(w)
        }
      }
      updated.sort_by((left, right) => left.compare(right))
      adjacency[u] = updated
    }
    adjacency[chosen] = []
  }

  Ok(CholeskyOrdering::{ permutation, inverse_permutation, })
}

///|
priv struct OrderedSymbolicCholesky {
  pattern : @core.SparseMatrix[Double]
  permuted : @core.SparseMatrix[Double]
  permutation : Array[Int32]
  inverse_permutation : Array[Int32]
}

///|
fn symbolic_cholesky_ordered(
  a : @core.SparseMatrix[Double],
) -> Result[OrderedSymbolicCholesky, @core.SparseError] {
  let ordering = match cholesky_minimum_degree_ordering(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let n = a.row_ptr.length() - 1
  let permuted = @core.apply_ordering(a, ordering.permutation)
  if permuted.row_ptr.length() != n + 1 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let pattern = match symbolic_cholesky(permuted) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(OrderedSymbolicCholesky::{
    pattern,
    permuted,
    permutation: ordering.permutation,
    inverse_permutation: ordering.inverse_permutation,
  })
}

///|
priv struct OrderedNumericCholesky {
  factor : @core.SparseMatrix[Double]
  permutation : Array[Int32]
  inverse_permutation : Array[Int32]
}

///|
fn numeric_cholesky_ordered(
  a : @core.SparseMatrix[Double],
) -> Result[OrderedNumericCholesky, @core.SparseError] {
  let ordered = match symbolic_cholesky_ordered(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let factor = match
    numeric_cholesky_from_pattern(ordered.permuted, ordered.pattern) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(OrderedNumericCholesky::{
    factor,
    permutation: ordered.permutation,
    inverse_permutation: ordered.inverse_permutation,
  })
}

///|
fn cholesky_solve_ordered(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  n : Int32,
) -> Result[Array[Double], @core.SparseError] {
  let ordered = match numeric_cholesky_ordered(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let permuted_rhs : Array[Double] = Array::make(n, 0.0)
  for new_index = 0; new_index < n; new_index = new_index + 1 {
    permuted_rhs[new_index] = b[ordered.permutation[new_index]]
  }
  let permuted_solution = match
    cholesky_solve_with_factor_sized(n, ordered.factor, permuted_rhs) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let solution : Array[Double] = Array::make(n, 0.0)
  for old_index = 0; old_index < n; old_index = old_index + 1 {
    solution[old_index] = permuted_solution[ordered.inverse_permutation[old_index]]
  }
  Ok(solution)
}

///|
fn cholesky_solve_natural(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  n : Int32,
) -> Result[Array[Double], @core.SparseError] {
  let factor = match numeric_cholesky(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  cholesky_solve_with_factor_sized(n, factor, b)
}

///|
/// Deterministic minimum-degree ordering result for sparse Cholesky.
///
/// `permutation[new_index] = old_index` matches `apply_ordering`, and
/// `inverse_permutation[old_index] = new_index`.
pub(all) struct CholeskyOrderingInfo {
  permutation : Array[Int32]
  inverse_permutation : Array[Int32]
}

///|
/// Computes the deterministic minimum-degree ordering for a square CSR matrix.
///
/// The input is validated with the same explicit-column/square/finite rules as
/// `symbolic_cholesky`; malformed matrices return the corresponding
/// `SparseError`.
pub fn cholesky_ordering(
  a : @core.SparseMatrix[Double],
) -> Result[CholeskyOrderingInfo, @core.SparseError] {
  let ordering = match cholesky_minimum_degree_ordering(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(CholeskyOrderingInfo::{
    permutation: ordering.permutation,
    inverse_permutation: ordering.inverse_permutation,
  })
}
