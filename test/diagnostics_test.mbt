///|
test "is_symmetric accepts a symmetric sparse matrix" {
  let csr = @core.from_dense(
    [[2.0, 1.0, 0.0], [1.0, 3.0, 4.0], [0.0, 4.0, 5.0]],
    0.0,
  )
  assert_eq(@algebra.is_symmetric(csr), true)
}

///|
test "is_symmetric rejects an asymmetric matrix" {
  let csr = @core.from_dense([[1.0, 2.0], [0.0, 1.0]], 0.0)
  assert_eq(@algebra.is_symmetric(csr), false)
}

///|
test "is_symmetric rejects a non-square matrix" {
  let csr = @core.from_dense([[1.0, 0.0, 2.0], [0.0, 1.0, 0.0]], 0.0)
  assert_eq(@algebra.is_symmetric(csr), false)
}

///|
test "is_symmetric ignores explicitly stored zero entries" {
  let csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [2.0, 0.0, 3.0],
    col_indices: [0, 1, 1],
    row_ptr: [0, 2, 3],
  }
  assert_eq(@algebra.is_symmetric(csr), true)
}

///|
test "is_symmetric rejects non-finite values" {
  let csr = @core.from_dense([[1.0, 0.0 / 0.0], [0.0, 1.0]], 0.0)
  assert_eq(@algebra.is_symmetric(csr), false)
}

///|
test "is_symmetric merges duplicate coordinates when checking mirrors" {
  let csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 1.0, 0.0],
    col_indices: [1, 0, 0],
    row_ptr: [0, 1, 3],
  }
  assert_eq(@algebra.is_symmetric(csr), true)
}

///|
test "is_symmetric accepts a difference exactly at relative tolerance" {
  let csr = @core.from_dense([[1.0e12, 2.0], [1.0, 1.0e12]], 0.0)
  assert_eq(@algebra.is_symmetric(csr), true)
}

///|
test "is_positive_definite accepts a symmetric positive definite matrix" {
  let csr = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  assert_eq(@algebra.is_positive_definite(csr), true)
}

///|
test "is_positive_definite rejects a positive semidefinite matrix" {
  let csr = @core.from_dense([[1.0, 1.0], [1.0, 1.0]], 0.0)
  assert_eq(@algebra.is_positive_definite(csr), false)
}

///|
test "is_positive_definite rejects a non-symmetric matrix" {
  let csr = @core.from_dense([[2.0, 1.0], [0.0, 2.0]], 0.0)
  assert_eq(@algebra.is_positive_definite(csr), false)
}

///|
test "is_positive_definite rejects a non-square matrix" {
  let csr = @core.from_dense([[2.0, 0.0, 1.0], [0.0, 2.0, 0.0]], 0.0)
  assert_eq(@algebra.is_positive_definite(csr), false)
}

///|
test "is_positive_definite handles a single node matrix" {
  let csr = @core.from_dense([[5.0]], 0.0)
  assert_eq(@algebra.is_positive_definite(csr), true)
}

///|
test "is_positive_definite rejects a negative diagonal" {
  let csr = @core.from_dense([[-1.0, 0.0], [0.0, 2.0]], 0.0)
  assert_eq(@algebra.is_positive_definite(csr), false)
}

///|
test "is_positive_definite keeps relative precision for tiny matrices" {
  let csr = @core.from_dense([[1.0e-20, 0.0], [0.0, 2.0e-20]], 0.0)
  assert_eq(@algebra.is_positive_definite(csr), true)
}

///|
test "get_connected_components finds disconnected groups and an isolated node" {
  let csr = @core.from_dense(
    [
      [1.0, 1.0, 0.0, 0.0, 0.0],
      [1.0, 1.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 2.0, 0.0, 0.0],
      [0.0, 0.0, 0.0, 3.0, 1.0],
      [0.0, 0.0, 0.0, 1.0, 3.0],
    ],
    0.0,
  )
  assert_eq(@algebra.get_connected_components(csr), [0, 0, 1, 2, 2])
}

///|
test "get_connected_components treats directed edges as undirected" {
  let csr = @core.from_dense(
    [[0.0, 1.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 1.0]],
    0.0,
  )
  assert_eq(@algebra.get_connected_components(csr), [0, 0, 1])
}

///|
test "get_connected_components handles a single node" {
  let csr = @core.from_dense([[7.0]], 0.0)
  assert_eq(@algebra.get_connected_components(csr), [0])
}

///|
test "get_connected_components handles an empty matrix" {
  let empty : Array[Array[Double]] = []
  let csr = @core.from_dense(empty, 0.0)
  assert_eq(@algebra.get_connected_components(csr), [])
}

///|
test "get_connected_components ignores explicitly stored zero entries" {
  let csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 0.0, 1.0, 1.0, 1.0],
    col_indices: [0, 1, 1, 2, 3],
    row_ptr: [0, 2, 3, 4, 5],
  }
  assert_eq(@algebra.get_connected_components(csr), [0, 1, 2, 3])
}

///|
fn diagnostics_test_next_random(state : Int64) -> Int64 {
  let mut x = state
  x = x ^ (x << 13)
  x = x ^ (x >> 7)
  x = x ^ (x << 17)
  x & 0x7FFF_FFFFL
}

///|
fn diagnostics_test_column_count(csr : @core.SparseMatrix[Double]) -> Int32 {
  let rows = csr.row_ptr.length() - 1
  let mut max_col : Int32 = -1
  for col in csr.col_indices {
    if col > max_col {
      max_col = col
    }
  }
  if max_col < 0 {
    rows
  } else {
    max_col + 1
  }
}

///|
fn diagnostics_test_value_at(
  csr : @core.SparseMatrix[Double],
  row : Int32,
  col : Int32,
) -> Double {
  let mut value = 0.0
  for k = csr.row_ptr[row]; k < csr.row_ptr[row + 1]; k = k + 1 {
    if csr.col_indices[k] == col {
      value = value + csr.values[k]
    }
  }
  value
}

///|
fn diagnostics_test_scale(csr : @core.SparseMatrix[Double]) -> Double {
  let mut scale = 0.0
  for value in csr.values {
    if value.is_nan() || value.is_inf() {
      return -1.0
    }
    let magnitude = value.abs()
    if magnitude > scale {
      scale = magnitude
    }
  }
  scale
}

///|
fn diagnostics_test_legacy_is_symmetric(
  csr : @core.SparseMatrix[Double],
) -> Bool {
  let rows = csr.row_ptr.length() - 1
  if diagnostics_test_column_count(csr) != rows {
    return false
  }
  let scale = diagnostics_test_scale(csr)
  if scale < 0.0 {
    return false
  }
  let tolerance = scale * 1.0e-12
  for i = 0; i < rows; i = i + 1 {
    for k = csr.row_ptr[i]; k < csr.row_ptr[i + 1]; k = k + 1 {
      let j = csr.col_indices[k]
      if j < 0 || j >= rows {
        return false
      }
      let value = csr.values[k]
      if value.abs() <= tolerance {
        continue
      }
      let mirror = diagnostics_test_value_at(csr, j, i)
      if (value - mirror).abs() > tolerance {
        return false
      }
    }
  }
  true
}

///|
fn diagnostics_test_random_matrix(
  case_index : Int32,
) -> @core.SparseMatrix[Double] {
  let mut state = 88172645463325252L + case_index.to_int64() * 7919L
  let rows = case_index % 8
  let cols = if case_index % 5 == 0 { rows + 1 } else { rows }
  let choices : Array[Double] = [
    0.0, 1.0, -1.0, 0.5, -0.5, 1.0e-13, -1.0e-13, 2.0, 1.0e12,
  ]
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  let span = if cols > 0 { cols } else { 1 }
  for _row = 0; _row < rows; _row = _row + 1 {
    state = diagnostics_test_next_random(state)
    let count = (state % 5L).to_int()
    for _entry = 0; _entry < count; _entry = _entry + 1 {
      state = diagnostics_test_next_random(state)
      let col = (state % span.to_int64()).to_int()
      state = diagnostics_test_next_random(state)
      let value = choices[(state % choices.length().to_int64()).to_int()]
      values.push(value)
      col_indices.push(col)
    }
    row_ptr.push(values.length())
  }
  @core.SparseMatrix::{ values, col_indices, row_ptr, }
}

///|
test "is_symmetric preserves legacy semantics on unsorted and duplicate coordinates" {
  let unsorted : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0, 3.0, 1.0, 4.0],
    col_indices: [2, 0, 1, 0, 2],
    row_ptr: [0, 2, 3, 5],
  }
  assert_true(diagnostics_test_legacy_is_symmetric(unsorted))
  assert_true(@algebra.is_symmetric(unsorted))

  let duplicate_nonzero : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [0.25, 0.75, 1.0],
    col_indices: [1, 1, 0],
    row_ptr: [0, 2, 3],
  }
  assert_false(diagnostics_test_legacy_is_symmetric(duplicate_nonzero))
  assert_false(@algebra.is_symmetric(duplicate_nonzero))

  let zero_and_negative : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [2.0, 0.0, 3.0, -1.0],
    col_indices: [0, 1, 1, -1],
    row_ptr: [0, 2, 3, 4],
  }
  assert_false(diagnostics_test_legacy_is_symmetric(zero_and_negative))
  assert_false(@algebra.is_symmetric(zero_and_negative))
}

///|
test "is_symmetric matches legacy semantics across generated edge matrices" {
  for case_index = 0; case_index < 160; case_index = case_index + 1 {
    let csr = diagnostics_test_random_matrix(case_index)
    assert_eq(
      @algebra.is_symmetric(csr),
      diagnostics_test_legacy_is_symmetric(csr),
    )
  }
}

///|
test "is_symmetric handles empty and single-node matrices" {
  let empty : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
  }
  assert_true(@algebra.is_symmetric(empty))
  let single = @core.from_dense([[5.0]], 0.0)
  assert_true(@algebra.is_symmetric(single))
}

///|
test "is_symmetric stays linear on large dense unsorted rows" {
  let n = 512
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  for row = 0; row < n; row = row + 1 {
    for reverse = 0; reverse < n; reverse = reverse + 1 {
      let col = n - 1 - reverse
      values.push(if (row + col) % 3 == 0 { 1.0 } else { -0.5 })
      col_indices.push(col)
    }
    row_ptr.push(values.length())
  }
  let csr = @core.SparseMatrix::{ values, col_indices, row_ptr, }
  assert_true(@algebra.is_symmetric(csr))
  values[values.length() - 1] = 10.0
  assert_false(@algebra.is_symmetric(csr))
}
