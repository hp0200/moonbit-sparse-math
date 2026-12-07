///|
fn symbolic_tridiagonal_dense(n : Int32) -> Array[Array[Double]] {
  let dense : Array[Array[Double]] = []
  for i = 0; i < n; i = i + 1 {
    dense.push(Array::make(n, 0.0))
  }
  for i = 0; i < n; i = i + 1 {
    dense[i][i] = 4.0
    if i + 1 < n {
      dense[i][i + 1] = -1.0
      dense[i + 1][i] = -1.0
    }
  }
  dense
}

///|
fn symbolic_star_dense(n : Int32) -> Array[Array[Double]] {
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
fn symbolic_grid_dense(grid_size : Int32) -> Array[Array[Double]] {
  let n = grid_size * grid_size
  let dense : Array[Array[Double]] = []
  for i = 0; i < n; i = i + 1 {
    dense.push(Array::make(n, 0.0))
  }
  for row = 0; row < grid_size; row = row + 1 {
    for col = 0; col < grid_size; col = col + 1 {
      let node = row * grid_size + col
      dense[node][node] = 5.0
      if col + 1 < grid_size {
        dense[node][node + 1] = -1.0
        dense[node + 1][node] = -1.0
      }
      if row + 1 < grid_size {
        dense[node][node + grid_size] = -1.0
        dense[node + grid_size][node] = -1.0
      }
    }
  }
  dense
}

///|
test "elimination tree follows a tridiagonal chain" {
  let matrix = @core.from_dense(symbolic_tridiagonal_dense(4), 0.0)
  assert_eq(@solvers.build_elimination_tree(matrix), [1, 2, 3, -1])
}

///|
test "symbolic cholesky exposes star fill-in" {
  let matrix = @core.from_dense(symbolic_star_dense(4), 0.0)
  let factor = match @solvers.symbolic_cholesky(matrix) {
    Ok(value) => value
    Err(_) => fail("symbolic cholesky failed for star matrix")
  }

  assert_eq(@solvers.build_elimination_tree(matrix), [1, 2, 3, -1])
  assert_eq(factor.row_ptr, [0, 1, 3, 6, 10])
  assert_eq(factor.col_indices, [0, 0, 1, 0, 1, 2, 0, 1, 2, 3])
  assert_eq(factor.values.length(), factor.col_indices.length())
  for value in factor.values {
    assert_eq(value, 0.0)
  }
}

///|
test "symbolic cholesky matches 3x3 grid fill pattern" {
  let matrix = @core.from_dense(symbolic_grid_dense(3), 0.0)
  let factor = match @solvers.symbolic_cholesky(matrix) {
    Ok(value) => value
    Err(_) => fail("symbolic cholesky failed for 3x3 grid")
  }

  assert_eq(@solvers.build_elimination_tree(matrix), [
    1, 2, 3, 4, 5, 6, 7, 8, -1,
  ])
  assert_eq(factor.row_ptr, [0, 1, 3, 5, 9, 13, 17, 21, 25, 29])
  assert_eq(factor.values.length(), 29)
}

///|
test "symbolic cholesky adds fill-in on a 5x5 grid" {
  let matrix = @core.from_dense(symbolic_grid_dense(5), 0.0)
  let factor = match @solvers.symbolic_cholesky(matrix) {
    Ok(value) => value
    Err(_) => fail("symbolic cholesky failed for 5x5 grid")
  }

  assert_eq(matrix.values.length(), 105)
  assert_eq(factor.values.length(), 129)
  assert_true(factor.values.length() > matrix.values.length())
}

///|
test "symbolic cholesky handles empty and scalar matrices" {
  let empty_dense : Array[Array[Double]] = []
  let empty = @core.from_dense(empty_dense, 0.0)
  assert_eq(@solvers.build_elimination_tree(empty), [])
  let empty_factor = match @solvers.symbolic_cholesky(empty) {
    Ok(value) => value
    Err(_) => fail("symbolic cholesky failed for empty matrix")
  }
  assert_eq(empty_factor.row_ptr, [0])
  assert_eq(empty_factor.col_indices, [])
  assert_eq(empty_factor.values, [])

  let scalar = @core.from_dense([[9.0]], 0.0)
  assert_eq(@solvers.build_elimination_tree(scalar), [-1])
  let scalar_factor = match @solvers.symbolic_cholesky(scalar) {
    Ok(value) => value
    Err(_) => fail("symbolic cholesky failed for scalar matrix")
  }
  assert_eq(scalar_factor.row_ptr, [0, 1])
  assert_eq(scalar_factor.col_indices, [0])
  assert_eq(scalar_factor.values, [0.0])
}
