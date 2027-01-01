///|
fn contract_error_label(error : @core.SparseError) -> String {
  match error {
    @core.SparseError::DimensionMismatch => "DimensionMismatch"
    @core.SparseError::NumericalBreakdown => "NumericalBreakdown"
    @core.SparseError::NotConverged => "NotConverged"
    @core.SparseError::StructuralSingular => "StructuralSingular"
  }
}

///|
fn contract_test_matrix() -> @core.SparseMatrix[Double] {
  @core.from_dense([[4.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]], 0.0)
}

///|
test "contracts: permutation predicate rejects invalid permutations" {
  assert_true(@contracts.is_permutation([0, 2, 1]))
  assert_false(@contracts.is_permutation([0, 0, 1]))
  assert_false(@contracts.is_permutation([0, 1, 3]))
  assert_false(@contracts.is_permutation([0, -1, 2]))
}

///|
test "contracts: COO conversion and transpose preserve shape invariants" {
  let matrix = contract_test_matrix()
  let coo = @contracts.csr_to_coo(matrix).unwrap()
  assert_eq(coo.rows, 3)
  assert_eq(coo.cols, 3)
  assert_eq(coo.values.length(), matrix.values.length())

  let transposed = @contracts.transpose(matrix).unwrap()
  assert_eq(transposed.row_ptr.length(), 4)
  assert_eq(transposed.values.length(), matrix.values.length())
}

///|
test "contracts: permutation and RCM preserve nonzero count and bandwidth" {
  let matrix = contract_test_matrix()
  let permuted = @contracts.permute(matrix, [0, 2, 1]).unwrap()
  assert_eq(permuted.row_ptr.length(), 4)
  assert_eq(permuted.values.length(), matrix.values.length())

  let ordering = @contracts.rcm(matrix).unwrap()
  assert_true(@contracts.is_permutation(ordering))
  assert_true(
    @contracts.bandwidth(@contracts.permute(matrix, ordering).unwrap()) <=
    @contracts.bandwidth(matrix),
  )
}

///|
test "contracts: symmetry and positive-definiteness diagnostics agree" {
  let matrix = contract_test_matrix()
  assert_true(@contracts.is_symmetric(matrix).unwrap())
  assert_true(@contracts.is_positive_definite(matrix))

  let asymmetric = @core.from_dense([[2.0, 1.0], [0.0, 2.0]], 0.0)
  assert_false(@contracts.is_symmetric(asymmetric).unwrap())
  assert_false(@contracts.is_positive_definite(asymmetric))
}

///|
test "contracts: PCG respects bounds and reduces residual" {
  let matrix = contract_test_matrix()
  let b = [1.0, 2.0, 3.0]
  let x0 = [0.0, 0.0, 0.0]
  let outcome = match @contracts.pcg(matrix, b, x0) {
    Ok(value) => value
    Err(error) => fail("PCG contract failed: \{contract_error_label(error)}")
  }
  assert_true(outcome.iterations <= @contracts.MAX_ITERATIONS)
  assert_true(outcome.residual_norm >= 0.0)
  let ax = @core.spmv(matrix, outcome.solution).unwrap()
  for i = 0; i < b.length(); i = i + 1 {
    assert_true((ax[i] - b[i]).abs() < 1.0e-8)
  }
}

///|
test "contracts: PCG handles an already converged initial guess" {
  let matrix = @core.from_dense([[2.0, 0.0], [0.0, 3.0]], 0.0)
  let b = [2.0, 3.0]
  let x0 = [1.0, 1.0]
  let outcome = match @contracts.pcg(matrix, b, x0) {
    Ok(value) => value
    Err(error) =>
      fail("PCG early-exit contract failed: \{contract_error_label(error)}")
  }
  assert_eq(outcome.iterations, 0)
  assert_true(outcome.residual_norm >= 0.0)
  assert_true(outcome.residual_norm < 1.0e-12)
  assert_eq(outcome.solution, x0)
}

///|
fn contract_duplicate_and_zero_matrix() -> @core.SparseMatrix[Double] {
  @core.SparseMatrix::{
    values: [2.0, 0.0, 3.0, 1.0, 0.0, 0.0, 1.0, 2.0],
    col_indices: [0, 1, 1, 2, 2, 0, 1, 2],
    row_ptr: [0, 2, 5, 8],
    cols: 3,
  }
}

///|
fn contract_cancellation_matrix() -> @core.SparseMatrix[Double] {
  @core.SparseMatrix::{
    values: [2.0, 0.5, -0.5, 1.0, 3.0, 0.0],
    col_indices: [0, 1, 1, 0, 1, 1],
    row_ptr: [0, 3, 6],
    cols: 2,
  }
}

///|
test "contracts: C3 permute accepts duplicate columns and explicit zeros" {
  let matrix = contract_duplicate_and_zero_matrix()
  let input_nnz = matrix.values.length()
  let permuted = @contracts.permute(matrix, [2, 0, 1]).unwrap()
  assert_eq(input_nnz, 8)
  assert_eq(permuted.values.length(), 5)
  assert_true(permuted.values.length() <= input_nnz)
}

///|
test "contracts: C3 permute accepts duplicate coordinates that cancel to zero" {
  let matrix = contract_cancellation_matrix()
  let input_nnz = matrix.values.length()
  let permuted = @contracts.permute(matrix, [1, 0]).unwrap()
  assert_eq(input_nnz, 6)
  assert_eq(permuted.values.length(), 3)
  assert_true(permuted.values.length() <= input_nnz)
}

///|
test "contracts: C4 rcm accepts symmetric duplicate and zero input without panic" {
  let matrix = contract_duplicate_and_zero_matrix()
  assert_true(@contracts.is_symmetric(matrix).unwrap())
  let ordering = @contracts.rcm(matrix).unwrap()
  assert_true(@contracts.is_permutation(ordering))
  let permuted = @contracts.permute(matrix, ordering).unwrap()
  assert_eq(permuted.values.length(), 5)
  assert_true(permuted.values.length() <= matrix.values.length())
  assert_true(@contracts.bandwidth(permuted) <= @contracts.bandwidth(matrix))
}

///|
test "contracts: apply_ordering invalid permutation returns empty matrix without panic" {
  let matrix = contract_test_matrix()
  let invalid_perm = @core.apply_ordering(matrix, [0, 0, 1])
  assert_eq(invalid_perm.values.length(), 0)
  assert_eq(invalid_perm.col_indices.length(), 0)
  assert_eq(invalid_perm.row_ptr.length(), 1)
  assert_eq(invalid_perm.row_ptr[0], 0)
  let wrong_length = @core.apply_ordering(matrix, [0, 1])
  assert_eq(wrong_length.values.length(), 0)
  assert_eq(wrong_length.row_ptr.length(), 1)
}

///|
test "contracts: C1 csr_to_coo handles zero nnz, empty, and trailing empty columns" {
  let zero_nnz = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0, 0, 0, 0],
    cols: 0,
  }
  let zero_coo = @contracts.csr_to_coo(zero_nnz).unwrap()
  assert_eq(zero_coo.rows, 3)
  assert_eq(zero_coo.cols, 0)
  assert_eq(zero_coo.values.length(), 0)
  assert_eq(zero_coo.row_indices.length(), 0)
  assert_eq(zero_coo.col_indices.length(), 0)

  let empty = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 0,
  }
  let empty_coo = @contracts.csr_to_coo(empty).unwrap()
  assert_eq(empty_coo.rows, 0)
  assert_eq(empty_coo.cols, 0)
  assert_eq(empty_coo.values.length(), 0)

  let trailing_empty_columns = @core.SparseMatrix::{
    values: [2.0],
    col_indices: [1],
    row_ptr: [0, 0, 1, 1],
    cols: 2,
  }
  let trailing_coo = @contracts.csr_to_coo(trailing_empty_columns).unwrap()
  assert_eq(trailing_coo.rows, 3)
  assert_eq(trailing_coo.cols, 2)
  assert_eq(trailing_coo.values, [2.0])
  assert_eq(trailing_coo.row_indices, [1])
  assert_eq(trailing_coo.col_indices, [1])
}

///|
test "contracts: C2 transpose handles zero nnz and trailing empty rows" {
  let zero_nnz = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0, 0, 0, 0],
    cols: 0,
  }
  let zero_transposed = @contracts.transpose(zero_nnz).unwrap()
  assert_eq(zero_transposed.row_ptr, [0])
  assert_eq(zero_transposed.values.length(), 0)
  assert_eq(zero_transposed.col_indices.length(), 0)

  let trailing_empty_rows = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [0],
    row_ptr: [0, 1, 1, 1],
    cols: 1,
  }
  let transposed = @contracts.transpose(trailing_empty_rows).unwrap()
  assert_eq(transposed.row_ptr, [0, 1])
  assert_eq(transposed.values, [1.0])
  assert_eq(transposed.col_indices, [0])
}

///|
test "contracts: C5 recheck uses global symmetry tolerance on large matrices" {
  let size = 130
  let dense : Array[Array[Double]] = []
  for row = 0; row < size; row = row + 1 {
    let entries = Array::make(size, 0.0)
    entries[row] = 1.0e12
    dense.push(entries)
  }
  dense[0][1] = 2.0
  dense[1][0] = 1.0
  let matrix = @core.from_dense(dense, 0.0)
  assert_true(@algebra.is_symmetric(matrix))
  assert_true(@contracts.is_symmetric(matrix).unwrap())
}

///|
test "contracts: C5 preserves false symmetry diagnostics for asymmetric matrices" {
  let small_asymmetric = @core.from_dense([[2.0, 1.0], [0.0, 2.0]], 0.0)
  assert_false(@algebra.is_symmetric(small_asymmetric))
  assert_false(@contracts.is_symmetric(small_asymmetric).unwrap())

  let tolerance_asymmetric = @core.from_dense(
    [[1.0e12, 2.0], [0.0, 1.0e12]],
    0.0,
  )
  assert_false(@algebra.is_symmetric(tolerance_asymmetric))
  assert_false(@contracts.is_symmetric(tolerance_asymmetric).unwrap())
}

///|
fn contract_malformed_matrices() -> Array[@core.SparseMatrix[Double]] {
  [
    @core.SparseMatrix::{ values: [], col_indices: [], row_ptr: [], cols: 0, },
    @core.SparseMatrix::{
      values: [1.0],
      col_indices: [],
      row_ptr: [0, 1],
      cols: 1,
    },
    @core.SparseMatrix::{
      values: [1.0],
      col_indices: [0],
      row_ptr: [1, 1],
      cols: 1,
    },
    @core.SparseMatrix::{
      values: [1.0],
      col_indices: [0],
      row_ptr: [0, 2, 1],
      cols: 1,
    },
    @core.SparseMatrix::{
      values: [1.0],
      col_indices: [-1],
      row_ptr: [0, 1],
      cols: 1,
    },
    @core.SparseMatrix::{
      values: [1.0],
      col_indices: [2],
      row_ptr: [0, 1],
      cols: 2,
    },
    @core.SparseMatrix::{
      values: [1.0],
      col_indices: [0],
      row_ptr: [0, 1],
      cols: -1,
    },
  ]
}

///|
test "contracts: C1-C5 return SparseError for malformed CSR and invalid permutations" {
  for malformed in contract_malformed_matrices() {
    match @contracts.csr_to_coo(malformed) {
      Err(@core.SparseError::DimensionMismatch) => ()
      _ => fail("C1 accepted malformed CSR")
    }
    match @contracts.transpose(malformed) {
      Err(@core.SparseError::DimensionMismatch) => ()
      _ => fail("C2 accepted malformed CSR")
    }
    match @contracts.permute(malformed, []) {
      Err(@core.SparseError::DimensionMismatch) => ()
      _ => fail("C3 accepted malformed CSR")
    }
    match @contracts.rcm(malformed) {
      Err(@core.SparseError::DimensionMismatch) => ()
      _ => fail("C4 accepted malformed CSR")
    }
    match @contracts.is_symmetric(malformed) {
      Err(@core.SparseError::DimensionMismatch) => ()
      _ => fail("C5 accepted malformed CSR")
    }
    assert_eq(@contracts.bandwidth(malformed), 0)
  }

  let matrix = contract_test_matrix()
  let invalid_permutations : Array[Array[Int32]] = [
    [0, 1],
    [0, 0, 1],
    [0, 1, 3],
    [0, -1, 1],
  ]
  for permutation in invalid_permutations {
    match @contracts.permute(matrix, permutation) {
      Err(@core.SparseError::DimensionMismatch) => ()
      _ => fail("C3 accepted invalid permutation")
    }
  }

  let rectangular = @core.from_dense([[1.0, 2.0, 3.0], [0.0, 1.0, 0.0]], 0.0)
  match @contracts.permute(rectangular, [0, 1]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("C3 accepted rectangular matrix")
  }
  match @contracts.rcm(rectangular) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("C4 accepted rectangular matrix")
  }
  match @contracts.is_symmetric(rectangular) {
    Ok(false) => ()
    _ => fail("C5 should return Ok(false) for valid rectangular matrix")
  }
  assert_eq(@contracts.csr_to_coo(rectangular).unwrap().cols, 3)
  assert_eq(@contracts.transpose(rectangular).unwrap().cols, 2)

  let asymmetric = @core.from_dense([[2.0, 1.0], [0.0, 2.0]], 0.0)
  match @contracts.rcm(asymmetric) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("C4 accepted asymmetric matrix")
  }

  let empty = @core.from_dense(([] : Array[Array[Double]]), 0.0)
  assert_eq(@contracts.permute(empty, []).unwrap().row_ptr, [0])
  assert_eq(@contracts.rcm(empty).unwrap(), [])
}

///|
test "contracts: C6 pcg returns SparseError failures without panic" {
  let matrix = contract_test_matrix()
  let b = [1.0, 2.0, 3.0]
  let x0 = [0.0, 0.0, 0.0]
  match @contracts.pcg(matrix, [1.0, 2.0], x0) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("C6 accepted mismatched b length")
  }
  match @contracts.pcg(matrix, b, [0.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("C6 accepted mismatched x0 length")
  }

  let asymmetric = @core.from_dense([[2.0, 1.0], [0.0, 2.0]], 0.0)
  match @contracts.pcg(asymmetric, [1.0, 1.0], [0.0, 0.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("C6 accepted non-symmetric matrix")
  }
  let indefinite = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  match @contracts.pcg(indefinite, [1.0, 1.0], [0.0, 0.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("C6 accepted indefinite matrix")
  }
  let negative_diagonal = @core.from_dense([[-1.0, 0.0], [0.0, 2.0]], 0.0)
  match @contracts.pcg(negative_diagonal, [1.0, 1.0], [0.0, 0.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("C6 accepted matrix with non-positive diagonal")
  }
  let non_finite = @core.from_dense([[4.0, 0.0 / 0.0], [0.0, 3.0]], 0.0)
  match @contracts.pcg(non_finite, [1.0, 1.0], [0.0, 0.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("C6 accepted non-finite matrix")
  }
  match @contracts.pcg(matrix, [0.0 / 0.0, 1.0, 2.0], x0) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("C6 accepted non-finite b")
  }
  match @contracts.pcg(matrix, b, [0.0 / 0.0, 0.0, 0.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("C6 accepted non-finite x0")
  }

  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [],
    cols: 0,
  }
  match @contracts.pcg(malformed, [], []) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("C6 accepted malformed CSR")
  }
  let rectangular = @core.from_dense([[1.0, 2.0, 3.0], [0.0, 1.0, 0.0]], 0.0)
  match @contracts.pcg(rectangular, [1.0, 1.0], [0.0, 0.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("C6 accepted rectangular matrix")
  }
  let empty = @core.from_dense(([] : Array[Array[Double]]), 0.0)
  match @contracts.pcg(empty, [], []) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("C6 accepted empty matrix")
  }
}
