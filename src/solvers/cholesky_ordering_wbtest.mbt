///|
fn cholesky_wb_star_dense(n : Int32) -> Array[Array[Double]] {
  let dense : Array[Array[Double]] = []
  for i = 0; i < n; i = i + 1 {
    dense.push(Array::make(n, 0.0))
    dense[i][i] = 4.0
    if i > 0 {
      dense[0][i] = 1.0
      dense[i][0] = 1.0
    }
  }
  dense
}

///|
test "minimum degree ordering is deterministic and reversible" {
  let matrix = @core.from_dense(cholesky_wb_star_dense(4), 0.0)
  let ordering = match cholesky_minimum_degree_ordering(matrix) {
    Ok(value) => value
    Err(_) => fail("minimum degree ordering failed on star matrix")
  }
  assert_eq(ordering.permutation, [1, 2, 0, 3])
  assert_eq(ordering.inverse_permutation, [2, 0, 1, 3])

  let seen = Array::make(4, false)
  for new_index = 0; new_index < 4; new_index = new_index + 1 {
    let old_index = ordering.permutation[new_index]
    assert_true(old_index >= 0 && old_index < 4)
    assert_false(seen[old_index])
    seen[old_index] = true
    assert_eq(ordering.inverse_permutation[old_index], new_index)
  }
  for old_index = 0; old_index < 4; old_index = old_index + 1 {
    assert_eq(
      ordering.permutation[ordering.inverse_permutation[old_index]],
      old_index,
    )
  }

  let second = match cholesky_minimum_degree_ordering(matrix) {
    Ok(value) => value
    Err(_) => fail("second minimum degree ordering failed")
  }
  assert_eq(second.permutation, ordering.permutation)
  assert_eq(second.inverse_permutation, ordering.inverse_permutation)
}

///|
test "ordered symbolic cholesky reduces star fill and uses permuted layout" {
  let matrix = @core.from_dense(cholesky_wb_star_dense(4), 0.0)
  let natural = match symbolic_cholesky(matrix) {
    Ok(value) => value
    Err(_) => fail("natural symbolic cholesky failed")
  }
  let ordered = match symbolic_cholesky_ordered(matrix) {
    Ok(value) => value
    Err(_) => fail("ordered symbolic cholesky failed")
  }
  assert_eq(natural.values.length(), 10)
  assert_eq(ordered.pattern.values.length(), 7)
  assert_true(ordered.pattern.values.length() < natural.values.length())
  assert_eq(ordered.pattern.row_ptr, [0, 1, 2, 5, 7])
  assert_eq(ordered.pattern.col_indices, [0, 1, 0, 1, 2, 2, 3])
  assert_eq(ordered.permutation, [1, 2, 0, 3])
  assert_eq(
    ordered.pattern.values.length(),
    ordered.pattern.col_indices.length(),
  )
}

///|
test "ordered numeric cholesky and solve agree with natural path" {
  let matrix = @core.from_dense(cholesky_wb_star_dense(4), 0.0)
  let b = [7.0, 5.0, 5.0, 5.0]
  let natural = match cholesky_solve_natural(matrix, b, 4) {
    Ok(value) => value
    Err(_) => fail("natural cholesky solve failed")
  }
  let ordered = match cholesky_solve_ordered(matrix, b, 4) {
    Ok(value) => value
    Err(_) => fail("ordered cholesky solve failed")
  }
  let public = match cholesky_solve(matrix, b) {
    Ok(value) => value
    Err(_) => fail("public cholesky solve failed")
  }
  for i = 0; i < 4; i = i + 1 {
    assert_true((natural[i] - 1.0).abs() < 1.0e-9)
    assert_true((ordered[i] - natural[i]).abs() < 1.0e-9)
    assert_true((public[i] - ordered[i]).abs() < 1.0e-9)
  }

  let ordered_factor = match numeric_cholesky_ordered(matrix) {
    Ok(value) => value
    Err(_) => fail("ordered numeric cholesky failed")
  }
  assert_eq(ordered_factor.factor.values.length(), 7)
  assert_eq(ordered_factor.permutation, [1, 2, 0, 3])
  assert_eq(ordered_factor.inverse_permutation, [2, 0, 1, 3])
}
