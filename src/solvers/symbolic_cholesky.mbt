///|
/// Computes the structural pattern of the lower-triangular Cholesky factor.
///
/// The returned matrix has the same `row_ptr` and `col_indices` as the final
/// numeric Cholesky factor `L`, including all fill-in introduced by elimination.
/// Every stored value is a `0.0` placeholder; no floating-point factorization is
/// performed.
fn symbolic_cholesky_natural(
  a : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  let n = match symbolic_matrix_size(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }

  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = Array::make(n + 1, 0)
  if n == 0 {
    return Ok(@core.SparseMatrix::{ values, col_indices, row_ptr, cols: 0, })
  }

  let parent = build_elimination_tree(a)
  let lower_rows = symbolic_lower_entries(a, n)
  let mark : Array[Int32] = Array::make(n, -1)

  for k = 0; k < n; k = k + 1 {
    mark[k] = k
    let pattern : Array[Int32] = [k]
    for j in lower_rows[k] {
      let mut node = j
      while node >= 0 && mark[node] != k {
        mark[node] = k
        pattern.push(node)
        node = parent[node]
      }
    }
    pattern.sort_by((left, right) => left.compare(right))
    for col in pattern {
      values.push(0.0)
      col_indices.push(col)
    }
    row_ptr[k + 1] = values.length()
  }

  Ok(@core.SparseMatrix::{ values, col_indices, row_ptr, cols: n, })
}

///|
/// Computes the structural pattern of the lower-triangular Cholesky factor,
/// optionally under a permutation.
///
/// With default options the natural ordering behavior is unchanged. If a
/// non-empty `permutation` is supplied (`permutation[new_index] = old_index`,
/// matching `apply_ordering`), it is validated against the explicit square
/// shape and used to permute the matrix before computing the pattern. When
/// `ordered = true` and no explicit permutation is given, the deterministic
/// minimum-degree ordering from `cholesky_ordering` is used. Explicit
/// `permutation` takes precedence over `ordered`. Invalid permutation length,
/// duplicates/out-of-range entries, non-square explicit `cols`, or malformed
/// CSR return the corresponding `SparseError`.
pub fn symbolic_cholesky(
  a : @core.SparseMatrix[Double],
  ordered~ : Bool = false,
  permutation~ : Array[Int32] = [],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  if ordered || permutation.length() > 0 {
    let system = match cholesky_ordered_system(a, ordered, permutation) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    Ok(system.1)
  } else {
    symbolic_cholesky_natural(a)
  }
}
