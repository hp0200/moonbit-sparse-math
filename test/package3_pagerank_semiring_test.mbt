///|
fn pkg3_assert_close(
  actual : Array[Double],
  expected : Array[Double],
  tolerance : Double,
  label : String,
) -> Unit raise {
  assert_eq(actual.length(), expected.length())
  for index = 0; index < actual.length(); index = index + 1 {
    if (actual[index] - expected[index]).abs() > tolerance {
      fail("\{label}: mismatch at index \{index}")
    }
  }
}

///|
fn pkg3_dense_pagerank_reference(
  dense : Array[Array[Double]],
  damping : Double,
) -> Array[Double] {
  let n = dense.length()
  if n == 0 {
    return []
  }
  let col_sums = Array::make(n, 0.0)
  for row = 0; row < n; row = row + 1 {
    for col = 0; col < n; col = col + 1 {
      col_sums[col] = col_sums[col] + dense[row][col]
    }
  }
  let mut rank = Array::make(n, 1.0 / n.to_double())
  for _iteration = 0; _iteration < 5000; _iteration = _iteration + 1 {
    let mut dangling_mass = 0.0
    for col = 0; col < n; col = col + 1 {
      if col_sums[col] == 0.0 {
        dangling_mass = dangling_mass + rank[col]
      }
    }
    let next = Array::make(n, 0.0)
    for row = 0; row < n; row = row + 1 {
      let mut sum = 0.0
      for col = 0; col < n; col = col + 1 {
        if col_sums[col] > 0.0 {
          sum = sum + dense[row][col] / col_sums[col] * rank[col]
        }
      }
      next[row] = (1.0 - damping) / n.to_double() +
        damping * (sum + dangling_mass / n.to_double())
    }
    let mut difference = 0.0
    for index = 0; index < n; index = index + 1 {
      difference = difference + (next[index] - rank[index]).abs()
    }
    rank = next
    if difference < 1.0e-14 {
      break
    }
  }
  rank
}

///|
fn pkg3_bool_csr_from_dense(
  dense : Array[Array[Bool]],
  cols : Int32,
) -> @core.SparseMatrix[Bool] {
  let values : Array[Bool] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  for row in dense {
    for col = 0; col < row.length(); col = col + 1 {
      if row[col] {
        values.push(true)
        col_indices.push(col)
      }
    }
    row_ptr.push(values.length())
  }
  @core.SparseMatrix::{ values, col_indices, row_ptr, cols, }
}

///|
fn pkg3_bool_csr_to_dense(
  matrix : @core.SparseMatrix[Bool],
) -> Array[Array[Bool]] {
  let rows = matrix.row_ptr.length() - 1
  let dense : Array[Array[Bool]] = []
  for _row = 0; _row < rows; _row = _row + 1 {
    dense.push(Array::make(matrix.cols, false))
  }
  for row = 0; row < rows; row = row + 1 {
    for position = matrix.row_ptr[row]
        position < matrix.row_ptr[row + 1]
        position = position + 1 {
      dense[row][matrix.col_indices[position]] = dense[row][matrix.col_indices[position]] ||
        matrix.values[position]
    }
  }
  dense
}

///|
fn pkg3_bool_dense_mul(
  a : Array[Array[Bool]],
  b : Array[Array[Bool]],
) -> Array[Array[Bool]] {
  let rows = a.length()
  if rows == 0 {
    return []
  }
  let inner = a[0].length()
  let cols = if b.length() > 0 { b[0].length() } else { 0 }
  let result : Array[Array[Bool]] = []
  for row = 0; row < rows; row = row + 1 {
    result.push(Array::make(cols, false))
  }
  for row = 0; row < rows; row = row + 1 {
    for col = 0; col < cols; col = col + 1 {
      let mut value = false
      for k = 0; k < inner; k = k + 1 {
        if a[row][k] && b[k][col] {
          value = true
        }
      }
      result[row][col] = value
    }
  }
  result
}

///|
fn pkg3_minplus_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn pkg3_minplus_csr_from_dense(
  dense : Array[Array[Double]],
  cols : Int32,
) -> @core.SparseMatrix[Double] {
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  for row in dense {
    for col = 0; col < row.length(); col = col + 1 {
      let value = row[col]
      if pkg3_minplus_is_finite(value) {
        values.push(value)
        col_indices.push(col)
      }
    }
    row_ptr.push(values.length())
  }
  @core.SparseMatrix::{ values, col_indices, row_ptr, cols, }
}

///|
fn pkg3_minplus_csr_to_dense(
  matrix : @core.SparseMatrix[Double],
) -> Array[Array[Double]] {
  let infinity = 1.0 / 0.0
  let rows = matrix.row_ptr.length() - 1
  let dense : Array[Array[Double]] = []
  for _row = 0; _row < rows; _row = _row + 1 {
    dense.push(Array::make(matrix.cols, infinity))
  }
  for row = 0; row < rows; row = row + 1 {
    for position = matrix.row_ptr[row]
        position < matrix.row_ptr[row + 1]
        position = position + 1 {
      let col = matrix.col_indices[position]
      let value = matrix.values[position]
      if value < dense[row][col] {
        dense[row][col] = value
      }
    }
  }
  dense
}

///|
fn pkg3_minplus_dense_mul(
  a : Array[Array[Double]],
  b : Array[Array[Double]],
) -> Array[Array[Double]] {
  let infinity = 1.0 / 0.0
  let rows = a.length()
  if rows == 0 {
    return []
  }
  let inner = a[0].length()
  let cols = if b.length() > 0 { b[0].length() } else { 0 }
  let result : Array[Array[Double]] = []
  for _row = 0; _row < rows; _row = _row + 1 {
    result.push(Array::make(cols, infinity))
  }
  for row = 0; row < rows; row = row + 1 {
    for col = 0; col < cols; col = col + 1 {
      let mut minimum = infinity
      for k = 0; k < inner; k = k + 1 {
        let left = a[row][k]
        let right = b[k][col]
        if pkg3_minplus_is_finite(left) && pkg3_minplus_is_finite(right) {
          let candidate = left + right
          if pkg3_minplus_is_finite(candidate) && candidate < minimum {
            minimum = candidate
          }
        }
      }
      result[row][col] = minimum
    }
  }
  result
}

///|
test "PageRank matches hand-computed star and dangling-node stationary vectors" {
  let star = @core.from_dense(
    [[1.0, 1.0, 1.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]],
    0.0,
  )
  let star_report = match
    @algebra.pagerank_checked(
      star,
      [],
      @algebra.PageRankOptions::new(0.5, 1.0e-12, 200),
    ) {
    Ok(value) => value
    Err(_) => fail("pagerank_checked failed on the star graph")
  }
  assert_true(star_report.converged)
  assert_eq(star_report.failure_reason, "converged")
  assert_true(star_report.error is None)
  pkg3_assert_close(
    star_report.ranks,
    [2.0 / 3.0, 1.0 / 6.0, 1.0 / 6.0],
    1.0e-10,
    "star pagerank",
  )
  assert_true(star_report.iterations >= 1)
  assert_eq(star_report.residual_history.length(), star_report.iterations)
  assert_true(star_report.final_residual_norm <= 1.0e-12)
  let star_ranks = match @algebra.pagerank(star, 0.5, 1.0e-12, 200) {
    Ok(value) => value
    Err(_) => fail("pagerank failed on the star graph")
  }
  pkg3_assert_close(star_ranks, star_report.ranks, 1.0e-12, "star wrapper")

  let dangling_graph = @core.from_dense([[0.0, 0.0], [1.0, 0.0]], 0.0)
  let dangling_ranks = match
    @algebra.pagerank(dangling_graph, 0.5, 1.0e-12, 200) {
    Ok(value) => value
    Err(_) => fail("pagerank failed on a graph with a dangling node")
  }
  pkg3_assert_close(dangling_ranks, [0.4, 0.6], 1.0e-10, "dangling pagerank")
}

///|
test "PageRank supports initial vectors, report fields, duplicate weights and dense reference" {
  let graph = @core.from_dense([[0.0, 0.0], [1.0, 0.0]], 0.0)
  let skewed = match
    @algebra.pagerank_with_initial(graph, [10.0, 0.0], 0.5, 1.0e-12, 300) {
    Ok(value) => value
    Err(_) => fail("pagerank_with_initial failed")
  }
  assert_true(skewed.converged)
  assert_true(skewed.iterations >= 1)
  pkg3_assert_close(skewed.ranks, [0.4, 0.6], 1.0e-10, "skewed initial")
  let report = @algebra.pagerank_with_report(
    graph,
    [1.0, 0.0],
    @algebra.PageRankOptions::new(0.5, 1.0e-12, 300),
  )
  assert_true(report.converged)
  assert_true(report.residual_history.length() == report.iterations)
  assert_true(report.final_residual_norm <= 1.0e-12)
  pkg3_assert_close(report.ranks, [0.4, 0.6], 1.0e-10, "report initial")

  let duplicate_graph : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 0.5, 0.5],
    col_indices: [1, 0, 0],
    row_ptr: [0, 1, 3],
    cols: 2,
  }
  let merged_graph = @core.from_dense([[0.0, 1.0], [1.0, 0.0]], 0.0)
  let duplicate_ranks = match
    @algebra.pagerank(duplicate_graph, 0.5, 1.0e-12, 300) {
    Ok(value) => value
    Err(_) => fail("pagerank failed on duplicate coordinates")
  }
  let merged_ranks = match @algebra.pagerank(merged_graph, 0.5, 1.0e-12, 300) {
    Ok(value) => value
    Err(_) => fail("pagerank failed on merged graph")
  }
  pkg3_assert_close(duplicate_ranks, merged_ranks, 1.0e-10, "duplicate graph")

  let n = 7
  let dense : Array[Array[Double]] = []
  for row = 0; row < n; row = row + 1 {
    dense.push(Array::make(n, 0.0))
  }
  let mut state = 2027
  for row = 0; row < n; row = row + 1 {
    for col = 0; col < n; col = col + 1 {
      state = (state * 1103 + 12345) % 32768
      if state % 5 != 0 {
        dense[row][col] = (state % 7 + 1).to_double() / 3.0
      }
    }
  }
  for row = 0; row < n; row = row + 1 {
    dense[row][2] = 0.0
    dense[row][5] = 0.0
  }
  let sparse = @core.from_dense(dense, 0.0)
  let reference = pkg3_dense_pagerank_reference(dense, 0.85)
  let random_ranks = match @algebra.pagerank(sparse, 0.85, 1.0e-12, 1000) {
    Ok(value) => value
    Err(_) => fail("pagerank failed on random dense reference graph")
  }
  pkg3_assert_close(
    random_ranks, reference, 1.0e-8, "random pagerank reference",
  )
  let mut total = 0.0
  for value in random_ranks {
    total = total + value
  }
  assert_true((total - 1.0).abs() < 1.0e-10)
}

///|
test "PageRank reports non-convergence and validation errors explicitly" {
  let star = @core.from_dense(
    [[1.0, 1.0, 1.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]],
    0.0,
  )
  match @algebra.pagerank(star, 0.99, 1.0e-15, 1) {
    Err(@core.SparseError::NotConverged) => ()
    _ => fail("pagerank did not report NotConverged for a one-step budget")
  }
  let report = match
    @algebra.pagerank_checked(
      star,
      [],
      @algebra.PageRankOptions::new(0.99, 1.0e-15, 1),
    ) {
    Ok(value) => value
    Err(_) => fail("pagerank_checked returned an unexpected validation error")
  }
  assert_false(report.converged)
  assert_eq(report.failure_reason, "not_converged")
  assert_eq(report.iterations, 1)
  assert_eq(report.residual_history.length(), 1)
  match report.error {
    Some(@core.SparseError::NotConverged) => ()
    _ => fail("non-converged report did not carry NotConverged")
  }
  let failing_report = @algebra.pagerank_with_report(
    star,
    [],
    @algebra.PageRankOptions::new(0.99, 1.0e-15, 1),
  )
  assert_false(failing_report.converged)
  assert_eq(failing_report.failure_reason, "not_converged")

  let empty_dense : Array[Array[Double]] = []
  let empty = @core.from_dense(empty_dense, 0.0)
  let empty_ranks = match @algebra.pagerank(empty, 0.85, 1.0e-10, 10) {
    Ok(value) => value
    Err(_) => fail("pagerank rejected the empty 0x0 graph")
  }
  assert_eq(empty_ranks, [])
  let empty_report = @algebra.pagerank_with_report(
    empty,
    [],
    @algebra.PageRankOptions::default(),
  )
  assert_true(empty_report.converged)
  assert_eq(empty_report.iterations, 0)
  assert_eq(empty_report.residual_history, [0.0])

  let rectangular = @core.from_dense([[1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], 0.0)
  match @algebra.pagerank(rectangular, 0.85, 1.0e-10, 10) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("pagerank accepted a rectangular graph")
  }
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [2],
    row_ptr: [0, 1],
    cols: 2,
  }
  match @algebra.pagerank(malformed, 0.85, 1.0e-10, 10) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("pagerank accepted malformed CSR")
  }
  let negative = @core.from_dense([[0.0, -1.0], [1.0, 0.0]], 0.0)
  match @algebra.pagerank(negative, 0.85, 1.0e-10, 10) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("pagerank accepted a negative edge weight")
  }
  let non_finite = @core.from_dense([[0.0, 1.0], [1.0, 0.0]], 0.0)
  non_finite.values[0] = 0.0 / 0.0
  match @algebra.pagerank(non_finite, 0.85, 1.0e-10, 10) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("pagerank accepted a NaN edge weight")
  }
  let graph = @core.from_dense([[0.0, 1.0], [1.0, 0.0]], 0.0)
  for damping in [0.0, 1.0, -0.25, 1.25, 0.0 / 0.0] {
    match @algebra.pagerank(graph, damping, 1.0e-10, 10) {
      Err(@core.SparseError::NumericalBreakdown) => ()
      _ => fail("pagerank accepted an invalid damping coefficient")
    }
  }
  for tol in [0.0, -1.0e-8, 0.0 / 0.0] {
    match @algebra.pagerank(graph, 0.85, tol, 10) {
      Err(@core.SparseError::NumericalBreakdown) => ()
      _ => fail("pagerank accepted an invalid tolerance")
    }
  }
  match @algebra.pagerank(graph, 0.85, 1.0e-10, 0) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("pagerank accepted max_iter = 0")
  }
  match @algebra.pagerank_with_initial(graph, [1.0, 0.0], 0.85, 1.0e-10, 10) {
    Ok(_) => ()
    Err(_) => fail("pagerank_with_initial rejected a valid initial vector")
  }
  for bad_initial in [[0.0, 0.0], [1.0, -1.0], [1.0, 0.0 / 0.0]] {
    match
      @algebra.pagerank_with_initial(graph, bad_initial, 0.85, 1.0e-10, 10) {
      Err(@core.SparseError::NumericalBreakdown) => ()
      _ => fail("pagerank accepted an invalid initial vector")
    }
  }
  match @algebra.pagerank_with_initial(graph, [1.0], 0.85, 1.0e-10, 10) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("pagerank accepted an initial vector with wrong length")
  }
  let error_report = @algebra.pagerank_with_report(
    rectangular,
    [],
    @algebra.PageRankOptions::default(),
  )
  assert_false(error_report.converged)
  assert_eq(error_report.failure_reason, "dimension_mismatch")
  match error_report.error {
    Some(@core.SparseError::DimensionMismatch) => ()
    _ => fail("validation error report did not carry DimensionMismatch")
  }
}

///|
test "Bool semiring sparse product matches hand and dense references" {
  let a_dense : Array[Array[Bool]] = [[true, false, true], [false, true, false]]
  let b_dense : Array[Array[Bool]] = [
    [true, true],
    [false, true],
    [true, false],
  ]
  let a = pkg3_bool_csr_from_dense(a_dense, 3)
  let b = pkg3_bool_csr_from_dense(b_dense, 2)
  let result = match @ops.bool_spgemm(a, b) {
    Ok(value) => value
    Err(_) => fail("bool_spgemm failed on the hand case")
  }
  assert_eq(result.cols, 2)
  assert_eq(result.row_ptr, [0, 2, 3])
  assert_eq(result.col_indices, [0, 1, 1])
  assert_eq(result.values, [true, true, true])
  let checked = match @ops.bool_spgemm_checked(a, b) {
    Ok(value) => value
    Err(_) => fail("bool_spgemm_checked failed on the hand case")
  }
  assert_eq(checked.row_ptr, result.row_ptr)
  assert_eq(checked.col_indices, result.col_indices)
  assert_eq(checked.values, result.values)
  assert_eq(pkg3_bool_csr_to_dense(result), [[true, true], [false, true]])

  let duplicate_a : @core.SparseMatrix[Bool] = @core.SparseMatrix::{
    values: [false, true, true],
    col_indices: [0, 0, 1],
    row_ptr: [0, 3],
    cols: 2,
  }
  let duplicate_b : @core.SparseMatrix[Bool] = @core.SparseMatrix::{
    values: [true, false, true, true],
    col_indices: [0, 1, 0, 1],
    row_ptr: [0, 2, 4],
    cols: 2,
  }
  let duplicate_result = match @ops.bool_spgemm(duplicate_a, duplicate_b) {
    Ok(value) => value
    Err(_) => fail("bool_spgemm failed on duplicate coordinates")
  }
  assert_eq(duplicate_result.row_ptr, [0, 2])
  assert_eq(duplicate_result.col_indices, [0, 1])
  assert_eq(duplicate_result.values, [true, true])

  let mut state = 77
  for trial = 0; trial < 5; trial = trial + 1 {
    let rows = 3 + trial % 2
    let inner = 3 + trial % 3
    let cols = 2 + trial % 3
    let da : Array[Array[Bool]] = []
    let db : Array[Array[Bool]] = []
    for _row = 0; _row < rows; _row = _row + 1 {
      da.push(Array::make(inner, false))
    }
    for _row = 0; _row < inner; _row = _row + 1 {
      db.push(Array::make(cols, false))
    }
    for row = 0; row < rows; row = row + 1 {
      for k = 0; k < inner; k = k + 1 {
        state = (state * 1103 + 12345) % 32768
        da[row][k] = state % 3 == 0
      }
    }
    for k = 0; k < inner; k = k + 1 {
      for col = 0; col < cols; col = col + 1 {
        state = (state * 1103 + 12345) % 32768
        db[k][col] = state % 4 == 0
      }
    }
    let sparse_a = pkg3_bool_csr_from_dense(da, inner)
    let sparse_b = pkg3_bool_csr_from_dense(db, cols)
    let sparse_result = match @ops.bool_spgemm(sparse_a, sparse_b) {
      Ok(value) => value
      Err(_) => fail("bool_spgemm failed on random boolean inputs")
    }
    assert_eq(sparse_result.cols, cols)
    assert_eq(
      pkg3_bool_csr_to_dense(sparse_result),
      pkg3_bool_dense_mul(da, db),
    )
    for row = 0; row < sparse_result.row_ptr.length() - 1; row = row + 1 {
      for position = sparse_result.row_ptr[row]
          position < sparse_result.row_ptr[row + 1]
          position = position + 1 {
        assert_true(sparse_result.values[position])
        if position + 1 < sparse_result.row_ptr[row + 1] {
          assert_true(
            sparse_result.col_indices[position] <
            sparse_result.col_indices[position + 1],
          )
        }
      }
    }
  }
}

///|
test "Bool semiring product preserves explicit cols, rectangular and empty shapes and validates input" {
  let a = @core.from_dense([[true, false, true], [false, true, false]], false)
  let b = @core.from_dense(
    [
      [false, true, false, false],
      [true, false, true, false],
      [false, false, false, false],
    ],
    false,
  )
  let result = match @ops.bool_spgemm(a, b) {
    Ok(value) => value
    Err(_) => fail("bool_spgemm failed on rectangular matrices")
  }
  assert_eq(result.cols, 4)
  assert_eq(result.row_ptr, [0, 1, 3])
  assert_eq(result.col_indices, [1, 0, 2])
  assert_eq(result.values, [true, true, true])
  let trailing = @core.from_dense(
    [[true, false, false], [false, false, false]],
    false,
  )
  let right = @core.from_dense(
    [
      [true, false, false, false],
      [false, false, false, false],
      [false, false, false, false],
    ],
    false,
  )
  let trailing_result = match @ops.bool_spgemm(trailing, right) {
    Ok(value) => value
    Err(_) => fail("bool_spgemm failed with trailing explicit cols")
  }
  assert_eq(trailing_result.cols, 4)
  assert_eq(trailing_result.row_ptr, [0, 1, 1])
  assert_eq(trailing_result.col_indices, [0])
  let empty_a : @core.SparseMatrix[Bool] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 0,
  }
  let empty_result = match @ops.bool_spgemm(empty_a, right) {
    Ok(value) => value
    Err(_) => fail("bool_spgemm failed on an empty A")
  }
  assert_eq(empty_result.row_ptr, [0])
  assert_eq(empty_result.cols, 4)
  let zero_col_a : @core.SparseMatrix[Bool] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0, 0, 0],
    cols: 0,
  }
  let empty_b_rows : @core.SparseMatrix[Bool] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 5,
  }
  let zero_col_result = match @ops.bool_spgemm(zero_col_a, empty_b_rows) {
    Ok(value) => value
    Err(_) => fail("bool_spgemm failed on empty inner dimension")
  }
  assert_eq(zero_col_result.row_ptr, [0, 0, 0])
  assert_eq(zero_col_result.cols, 5)
  match
    @ops.bool_spgemm(a, @core.from_dense([[true, false], [false, true]], false)) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("bool_spgemm accepted incompatible inner dimensions")
  }
  let malformed : @core.SparseMatrix[Bool] = @core.SparseMatrix::{
    values: [true],
    col_indices: [2],
    row_ptr: [0, 1],
    cols: 2,
  }
  match @ops.bool_spgemm(malformed, right) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("bool_spgemm accepted malformed CSR")
  }
}

///|
test "MinPlus semiring sparse product matches hand, zero retention, min merging and unreachable handling" {
  let infinity = 1.0 / 0.0
  let a_dense = [[0.0, 5.0, infinity], [2.0, infinity, 3.0]]
  let b_dense = [[infinity, 0.0], [2.0, infinity], [4.0, 0.0]]
  let a = pkg3_minplus_csr_from_dense(a_dense, 3)
  let b = pkg3_minplus_csr_from_dense(b_dense, 2)
  let result = match @ops.minplus_spgemm(a, b) {
    Ok(value) => value
    Err(_) => fail("minplus_spgemm failed on hand case")
  }
  assert_eq(result.cols, 2)
  assert_eq(result.row_ptr, [0, 2, 4])
  assert_eq(result.col_indices, [0, 1, 0, 1])
  assert_eq(result.values, [7.0, 0.0, 7.0, 2.0])
  assert_true(result.values[1] == 0.0)
  let checked = match @ops.minplus_spgemm_checked(a, b) {
    Ok(value) => value
    Err(_) => fail("minplus_spgemm_checked failed on hand case")
  }
  assert_eq(checked.values, result.values)
  let dense_result = pkg3_minplus_csr_to_dense(result)
  assert_eq(dense_result[0][0], 7.0)
  assert_eq(dense_result[0][1], 0.0)
  assert_eq(dense_result[1][0], 7.0)
  assert_eq(dense_result[1][1], 2.0)

  let unreachable_a = pkg3_minplus_csr_from_dense(
    [[1.0, infinity], [infinity, infinity]],
    2,
  )
  let unreachable_b = pkg3_minplus_csr_from_dense(
    [[infinity, 1.0], [1.0, infinity]],
    2,
  )
  let no_path_result = match @ops.minplus_spgemm(unreachable_a, unreachable_b) {
    Ok(value) => value
    Err(_) => fail("minplus_spgemm failed on unreachable paths")
  }
  assert_eq(no_path_result.row_ptr, [0, 1, 1])
  assert_eq(no_path_result.col_indices, [1])
  assert_eq(no_path_result.values, [2.0])

  let duplicate_a : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [5.0, 2.0, 20.0],
    col_indices: [0, 0, 1],
    row_ptr: [0, 3],
    cols: 2,
  }
  let duplicate_b : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [10.0, 1.0],
    col_indices: [0, 0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  let duplicate_result = match @ops.minplus_spgemm(duplicate_a, duplicate_b) {
    Ok(value) => value
    Err(_) => fail("minplus_spgemm failed on duplicate paths")
  }
  assert_eq(duplicate_result.row_ptr, [0, 1])
  assert_eq(duplicate_result.col_indices, [0])
  assert_eq(duplicate_result.values, [12.0])
}

///|
test "MinPlus semiring product preserves explicit cols, empty shapes, overflow and input validation" {
  let infinity = 1.0 / 0.0
  let mut state = 991
  for trial = 0; trial < 5; trial = trial + 1 {
    let rows = 3 + trial % 2
    let inner = 3 + trial % 3
    let cols = 2 + trial % 3
    let da : Array[Array[Double]] = []
    let db : Array[Array[Double]] = []
    for _row = 0; _row < rows; _row = _row + 1 {
      da.push(Array::make(inner, infinity))
    }
    for _row = 0; _row < inner; _row = _row + 1 {
      db.push(Array::make(cols, infinity))
    }
    for row = 0; row < rows; row = row + 1 {
      for k = 0; k < inner; k = k + 1 {
        state = (state * 1103 + 12345) % 32768
        if state % 3 != 0 {
          da[row][k] = (state % 9 - 4).to_double() / 5.0
        }
      }
    }
    for k = 0; k < inner; k = k + 1 {
      for col = 0; col < cols; col = col + 1 {
        state = (state * 1103 + 12345) % 32768
        if state % 4 != 0 {
          db[k][col] = (state % 7 - 3).to_double() / 4.0
        }
      }
    }
    let sparse_a = pkg3_minplus_csr_from_dense(da, inner)
    let sparse_b = pkg3_minplus_csr_from_dense(db, cols)
    let sparse_result = match @ops.minplus_spgemm(sparse_a, sparse_b) {
      Ok(value) => value
      Err(_) => fail("minplus_spgemm failed on random inputs")
    }
    assert_eq(sparse_result.cols, cols)
    assert_eq(
      pkg3_minplus_csr_to_dense(sparse_result),
      pkg3_minplus_dense_mul(da, db),
    )
    for value in sparse_result.values {
      assert_true(pkg3_minplus_is_finite(value))
    }
  }
  let trailing_a = pkg3_minplus_csr_from_dense([[0.0, infinity, infinity]], 3)
  let trailing_b_dense = [
    [infinity, infinity, infinity, infinity],
    [infinity, infinity, infinity, infinity],
    [infinity, infinity, infinity, infinity],
  ]
  let trailing_b = pkg3_minplus_csr_from_dense(trailing_b_dense, 4)
  let trailing_result = match @ops.minplus_spgemm(trailing_a, trailing_b) {
    Ok(value) => value
    Err(_) => fail("minplus_spgemm failed on trailing columns")
  }
  assert_eq(trailing_result.cols, 4)
  assert_eq(trailing_result.row_ptr, [0, 0])

  let empty_a : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 0,
  }
  let right : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0, 0, 0],
    cols: 4,
  }
  let empty_result = match @ops.minplus_spgemm(empty_a, right) {
    Ok(value) => value
    Err(_) => fail("minplus_spgemm failed on empty A")
  }
  assert_eq(empty_result.row_ptr, [0])
  assert_eq(empty_result.cols, 4)
  let zero_col_a : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0, 0, 0],
    cols: 0,
  }
  let zero_row_b : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 5,
  }
  let zero_inner = match @ops.minplus_spgemm(zero_col_a, zero_row_b) {
    Ok(value) => value
    Err(_) => fail("minplus_spgemm failed on zero inner dimension")
  }
  assert_eq(zero_inner.row_ptr, [0, 0, 0])
  assert_eq(zero_inner.cols, 5)

  let overflow_a = pkg3_minplus_csr_from_dense([[1.0e308]], 1)
  let overflow_b = pkg3_minplus_csr_from_dense([[1.0e308]], 1)
  let overflow_result = match @ops.minplus_spgemm(overflow_a, overflow_b) {
    Ok(value) => value
    Err(_) => fail("minplus_spgemm failed on finite overflow inputs")
  }
  assert_eq(overflow_result.row_ptr, [0, 0])
  assert_true(overflow_result.values.length() == 0)

  let a = pkg3_minplus_csr_from_dense([[1.0, infinity], [infinity, 2.0]], 2)
  let b = pkg3_minplus_csr_from_dense([[1.0], [2.0]], 1)
  match @ops.minplus_spgemm(a, pkg3_minplus_csr_from_dense([[1.0]], 1)) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("minplus_spgemm accepted incompatible dimensions")
  }
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [2],
    row_ptr: [0, 1],
    cols: 2,
  }
  match @ops.minplus_spgemm(malformed, b) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("minplus_spgemm accepted malformed CSR")
  }
  let bad_values = [0.0 / 0.0, infinity, -infinity]
  for bad in bad_values {
    let bad_a = @core.from_dense([[bad, 1.0], [1.0, 2.0]], 0.0)
    match @ops.minplus_spgemm(bad_a, a) {
      Err(@core.SparseError::NumericalBreakdown) => ()
      _ => fail("minplus_spgemm accepted a non-finite input value")
    }
  }
}
