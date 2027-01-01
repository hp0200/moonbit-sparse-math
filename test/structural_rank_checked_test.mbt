///|
fn[T] structural_rank_checked_expect_err(
  result : Result[T, @core.SparseError],
  label : String,
) -> Unit raise {
  match result {
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(_) => fail("unexpected sparse error for \{label}")
    Ok(_) => fail("checked structural rank accepted malformed input: \{label}")
  }
}

///|
fn structural_rank_csr(
  values : Array[Double],
  col_indices : Array[Int32],
  row_ptr : Array[Int32],
) -> @core.SparseMatrix[Double] {
  let mut cols = 0
  for col in col_indices {
    if col >= 0 && col + 1 > cols {
      cols = col + 1
    }
  }
  @core.SparseMatrix::{ values, col_indices, row_ptr, cols, }
}

///|
fn structural_rank_malformed_cases() -> Array[
  (String, @core.SparseMatrix[Double]),
] {
  [
    ("empty_storage", structural_rank_csr([], [], [])),
    ("length_mismatch", structural_rank_csr([1.0, 2.0], [0], [0, 1, 2])),
    ("non_monotonic", structural_rank_csr([1.0, 2.0], [0, 1], [0, 2, 1, 2])),
    ("wrong_start", structural_rank_csr([1.0], [0], [1, 1])),
    ("negative_column", structural_rank_csr([1.0], [-1], [0, 1])),
    ("tail_out_of_bounds", structural_rank_csr([1.0], [0], [0, 2])),
    ("negative_row_ptr", structural_rank_csr([1.0], [0], [0, -1])),
    ("zero_rows_with_values", structural_rank_csr([1.0], [0], [0])),
    (
      "values_longer_than_columns",
      structural_rank_csr([1.0, 2.0], [0], [0, 1, 1]),
    ),
  ]
}

///|
test "structural rank checked: valid inputs match unchecked entry points" {
  let full_rank = @core.from_dense(
    [
      [4.0, 1.0, 0.0, 0.0],
      [1.0, 3.0, 1.0, 0.0],
      [0.0, 1.0, 2.0, 1.0],
      [0.0, 0.0, 1.0, 5.0],
    ],
    0.0,
  )
  let singular = @core.from_dense([[1.0, 0.0], [0.0, 0.0]], 0.0)
  let duplicated = @core.from_dense([[1.0, 0.0], [1.0, 0.0]], 0.0)
  let non_greedy = @core.from_dense([[1.0, 1.0], [1.0, 0.0]], 0.0)
  let explicit_zero = structural_rank_csr([0.0], [0], [0, 1])
  let empty = structural_rank_csr([], [], [0])
  let rectangular = @core.from_dense([[1.0, 0.0, 0.0], [0.0, 0.0, 1.0]], 0.0)
  let cases : Array[(String, @core.SparseMatrix[Double])] = [
    ("full_rank", full_rank),
    ("singular", singular),
    ("duplicated", duplicated),
    ("non_greedy", non_greedy),
    ("explicit_zero", explicit_zero),
    ("empty", empty),
    ("rectangular", rectangular),
  ]
  for item in cases {
    let (label, matrix) = item
    let expected_rank = @solvers.structural_rank(matrix)
    let expected_singular = @solvers.is_structurally_singular(matrix)
    match @solvers.structural_rank_checked(matrix) {
      Ok(rank) => assert_eq(rank, expected_rank)
      Err(_) => fail("structural_rank_checked rejected valid input: \{label}")
    }
    match @solvers.is_structurally_singular_checked(matrix) {
      Ok(singular) => assert_eq(singular, expected_singular)
      Err(_) =>
        fail("is_structurally_singular_checked rejected valid input: \{label}")
    }
  }
  assert_eq(@solvers.structural_rank(full_rank), 4)
  assert_false(@solvers.is_structurally_singular(full_rank))
  assert_eq(@solvers.structural_rank_checked(singular).unwrap(), 1)
  assert_true(@solvers.is_structurally_singular_checked(singular).unwrap())
  assert_eq(@solvers.structural_rank_checked(non_greedy).unwrap(), 2)
  assert_false(@solvers.is_structurally_singular_checked(non_greedy).unwrap())
  assert_eq(@solvers.structural_rank_checked(empty).unwrap(), 0)
  assert_false(@solvers.is_structurally_singular_checked(empty).unwrap())
  assert_eq(@solvers.structural_rank_checked(rectangular).unwrap(), 2)
  assert_false(@solvers.is_structurally_singular_checked(rectangular).unwrap())
}

///|
test "structural rank checked: reuses shared CSR structure validation" {
  let valid = @core.from_dense([[1.0, 0.0], [0.0, 2.0]], 0.0)
  assert_true(@core.csr_structure_valid(valid))
  let empty = structural_rank_csr([], [], [0])
  assert_true(@core.csr_structure_valid(empty))
  let rectangular = structural_rank_csr([1.0], [2], [0, 1])
  assert_true(@core.csr_structure_valid(rectangular))
  for item in structural_rank_malformed_cases() {
    let (_label, matrix) = item
    assert_false(@core.csr_structure_valid(matrix))
  }
}

///|
test "structural rank checked: malformed CSR returns Err and keeps safe fallback" {
  for item in structural_rank_malformed_cases() {
    let (label, matrix) = item
    assert_eq(@solvers.structural_rank(matrix), 0)
    assert_true(@solvers.is_structurally_singular(matrix))
    structural_rank_checked_expect_err(
      @solvers.structural_rank_checked(matrix),
      label,
    )
    structural_rank_checked_expect_err(
      @solvers.is_structurally_singular_checked(matrix),
      label,
    )
  }
}

///|
test "structural rank checked: root facade re-exports checked APIs" {
  let full_rank = @core.from_dense(
    [
      [4.0, 1.0, 0.0, 0.0],
      [1.0, 3.0, 1.0, 0.0],
      [0.0, 1.0, 2.0, 1.0],
      [0.0, 0.0, 1.0, 5.0],
    ],
    0.0,
  )
  match @root.structural_rank_checked(full_rank) {
    Ok(rank) => {
      assert_eq(rank, @solvers.structural_rank(full_rank))
      assert_eq(rank, 4)
    }
    Err(_) => fail("root structural_rank_checked rejected valid input")
  }
  match @root.is_structurally_singular_checked(full_rank) {
    Ok(singular) => {
      assert_eq(singular, @solvers.is_structurally_singular(full_rank))
      assert_false(singular)
    }
    Err(_) => fail("root is_structurally_singular_checked rejected valid input")
  }
  let malformed = structural_rank_csr([1.0], [-1], [0, 1])
  match @root.structural_rank_checked(malformed) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(_) => fail("root structural_rank_checked returned unexpected error")
    Ok(_) => fail("root structural_rank_checked accepted malformed input")
  }
  match @root.is_structurally_singular_checked(malformed) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Err(_) =>
      fail("root is_structurally_singular_checked returned unexpected error")
    Ok(_) =>
      fail("root is_structurally_singular_checked accepted malformed input")
  }
}
