///|
test "structural rank matches a full-rank sparse matrix" {
  let matrix = @core.from_dense(
    [
      [4.0, 1.0, 0.0, 0.0],
      [1.0, 3.0, 1.0, 0.0],
      [0.0, 1.0, 2.0, 1.0],
      [0.0, 0.0, 1.0, 5.0],
    ],
    0.0,
  )
  assert_eq(@solvers.structural_rank(matrix), 4)
  assert_false(@solvers.is_structurally_singular(matrix))
}

///|
test "structural rank detects an uncovered column" {
  let matrix = @core.from_dense([[1.0, 0.0], [0.0, 0.0]], 0.0)
  assert_eq(@solvers.structural_rank(matrix), 1)
  assert_true(@solvers.is_structurally_singular(matrix))
}

///|
test "structural rank detects duplicated column support" {
  let matrix = @core.from_dense([[1.0, 0.0], [1.0, 0.0]], 0.0)
  assert_eq(@solvers.structural_rank(matrix), 1)
  assert_true(@solvers.is_structurally_singular(matrix))
}

///|
test "structural rank augments a non-greedy matching" {
  let matrix = @core.from_dense([[1.0, 1.0], [1.0, 0.0]], 0.0)
  assert_eq(@solvers.structural_rank(matrix), 2)
  assert_false(@solvers.is_structurally_singular(matrix))
}

///|
test "cholesky_solve rejects a structurally singular matrix" {
  let matrix = @core.from_dense([[1.0, 0.0], [1.0, 0.0]], 0.0)
  match @solvers.cholesky_solve(matrix, [1.0, 2.0]) {
    Ok(_) => fail("cholesky_solve accepted a structurally singular matrix")
    Err(error) => assert_eq(error, @core.SparseError::StructuralSingular)
  }
}
