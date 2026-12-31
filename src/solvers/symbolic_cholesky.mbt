///|
/// Computes the structural pattern of the lower-triangular Cholesky factor.
///
/// The returned matrix has the same `row_ptr` and `col_indices` as the final
/// numeric Cholesky factor `L`, including all fill-in introduced by elimination.
/// Every stored value is a `0.0` placeholder; no floating-point factorization is
/// performed.
pub fn symbolic_cholesky(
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
