///|
fn root_facade_assert_close(
  actual : Array[Double],
  expected : Array[Double],
  tolerance : Double,
) -> Unit raise {
  assert_eq(actual.length(), expected.length())
  for index = 0; index < actual.length(); index = index + 1 {
    assert_true((actual[index] - expected[index]).abs() < tolerance)
  }
}

///|
fn root_facade_assert_same_matrix(
  actual : @root.SparseMatrix[Double],
  expected : @root.SparseMatrix[Double],
) -> Unit raise {
  assert_eq(actual.row_ptr, expected.row_ptr)
  assert_eq(actual.col_indices, expected.col_indices)
  root_facade_assert_close(actual.values, expected.values, 1.0e-12)
}

///|
test "root facade checked constructors and cols match subpackages" {
  let dense : Array[Array[Double]] = [
    [4.0, 1.0, 0.0],
    [1.0, 3.0, 1.0],
    [0.0, 1.0, 2.0],
  ]
  let root_matrix : @root.SparseMatrix[Double] = match
    @root.from_dense_checked(dense, 0.0) {
    Ok(matrix) => matrix
    Err(_) => fail("root from_dense_checked rejected a valid matrix")
  }
  let core_matrix = match @core.from_dense_checked(dense, 0.0) {
    Ok(matrix) => matrix
    Err(_) => fail("core from_dense_checked rejected a valid matrix")
  }
  root_facade_assert_same_matrix(root_matrix, core_matrix)
  assert_eq(@root.cols(root_matrix), @core.cols(core_matrix))
  assert_eq(@root.cols(root_matrix), 3)

  let ragged : Array[Array[Double]] = [[1.0, 2.0], [3.0]]
  match @root.from_dense_checked(ragged, 0.0) {
    Err(error) => assert_eq(error, @core.SparseError::DimensionMismatch)
    Ok(_) => fail("root from_dense_checked accepted a ragged matrix")
  }

  let coo : @root.CooMatrix[Double] = @root.to_coo(root_matrix)
  let root_coo_matrix = match @root.from_coo_checked(coo) {
    Ok(matrix) => matrix
    Err(_) => fail("root from_coo_checked rejected a valid COO matrix")
  }
  let core_coo = @core.to_coo(core_matrix)
  let core_coo_matrix = match @core.from_coo_checked(core_coo) {
    Ok(matrix) => matrix
    Err(_) => fail("core from_coo_checked rejected a valid COO matrix")
  }
  root_facade_assert_same_matrix(root_coo_matrix, core_coo_matrix)

  let invalid_coo : @core.CooMatrix[Double] = @core.CooMatrix::{
    values: [1.0],
    row_indices: [-1],
    col_indices: [0],
    rows: 2,
    cols: 2,
  }
  match @root.from_coo_checked(invalid_coo) {
    Err(error) => assert_eq(error, @core.SparseError::DimensionMismatch)
    Ok(_) => fail("root from_coo_checked accepted an invalid COO matrix")
  }
}

///|
test "root facade typed solvers and LDLT match subpackages" {
  let spd = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let right_hand_side : Array[Double] = [6.0, 7.0]
  let root_solution = match
    @root.pcg_solve_typed(spd, right_hand_side, 1.0e-10, 20) {
    Ok(solution) => solution
    Err(_) => fail("root pcg_solve_typed failed on an SPD system")
  }
  let core_solution = match
    @solvers.pcg_solve_typed(spd, right_hand_side, 1.0e-10, 20) {
    Ok(solution) => solution
    Err(_) => fail("core pcg_solve_typed failed on an SPD system")
  }
  root_facade_assert_close(root_solution, core_solution, 1.0e-12)
  root_facade_assert_close(root_solution, [1.0, 2.0], 1.0e-8)
  match @root.pcg_solve_typed(spd, right_hand_side, 1.0e-12, 1) {
    Err(error) => assert_eq(error, @core.SparseError::NotConverged)
    Ok(_) => fail("root pcg_solve_typed unexpectedly converged")
  }

  let indefinite = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  let ldlt_rhs : Array[Double] = [1.0, 1.0]
  let root_ldlt = match @root.ldlt_solve(indefinite, ldlt_rhs) {
    Ok(solution) => solution
    Err(_) => fail("root ldlt_solve failed on an indefinite matrix")
  }
  let core_ldlt = match @solvers.ldlt_solve(indefinite, ldlt_rhs) {
    Ok(solution) => solution
    Err(_) => fail("core ldlt_solve failed on an indefinite matrix")
  }
  root_facade_assert_close(root_ldlt, core_ldlt, 1.0e-12)
  let factors : @root.LDLTFactors = match @root.ldlt_factor(indefinite) {
    Ok(value) => value
    Err(_) => fail("root ldlt_factor failed on an indefinite matrix")
  }
  let factored_solution = match @solvers.LDLTFactors::solve(factors, ldlt_rhs) {
    Ok(solution) => solution
    Err(_) => fail("root LDLTFactors failed to solve")
  }
  root_facade_assert_close(factored_solution, root_ldlt, 1.0e-12)

  let solver : @root.LDLTSolver = @solvers.LDLTSolver::new()
  let solver_iface : &@root.LinearSolver = solver as &@root.LinearSolver
  let trait_solution = match
    @root.LinearSolver::solve(solver_iface, indefinite, ldlt_rhs) {
    Ok(solution) => solution
    Err(_) => fail("root LDLTSolver trait solve failed")
  }
  root_facade_assert_close(trait_solution, root_ldlt, 1.0e-12)
}

///|
test "root facade eigen solvers match subpackages" {
  let symmetric = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  let lanczos = match @root.lanczos_eigen(symmetric, 2, 12, 1.0e-6) {
    Ok(value) => value
    Err(_) => fail("root lanczos_eigen failed on a symmetric matrix")
  }
  let core_lanczos = match @solvers.lanczos_eigen(symmetric, 2, 12, 1.0e-6) {
    Ok(value) => value
    Err(_) => fail("core lanczos_eigen failed on a symmetric matrix")
  }
  assert_eq(lanczos.length(), core_lanczos.length())
  for index = 0; index < lanczos.length(); index = index + 1 {
    let (root_value, root_vector) = lanczos[index]
    let (core_value, core_vector) = core_lanczos[index]
    assert_eq(root_value, core_value)
    root_facade_assert_close(root_vector, core_vector, 1.0e-12)
  }

  let options : @root.LanczosOptions = @solvers.LanczosOptions::new(7, true)
  let pairs : Array[@root.LanczosEigenpair] = match
    @root.lanczos_eigen_with_options(symmetric, 2, 12, 1.0e-6, options) {
    Ok(value) => value
    Err(_) => fail("root lanczos_eigen_with_options failed")
  }
  let core_pairs : Array[@solvers.LanczosEigenpair] = match
    @solvers.lanczos_eigen_with_options(symmetric, 2, 12, 1.0e-6, options) {
    Ok(value) => value
    Err(_) => fail("core lanczos_eigen_with_options failed")
  }
  assert_eq(pairs.length(), core_pairs.length())
  for index = 0; index < pairs.length(); index = index + 1 {
    assert_eq(pairs[index].eigenvalue, core_pairs[index].eigenvalue)
    root_facade_assert_close(
      pairs[index].eigenvector,
      core_pairs[index].eigenvector,
      1.0e-12,
    )
  }

  let non_symmetric = @core.from_dense(
    [[1.5, 0.5, -0.5], [-0.5, 2.5, 0.5], [-1.0, 1.0, 2.0]],
    0.0,
  )
  let ritz = match @root.arnoldi_eigen(non_symmetric, 3, 12, 1.0e-8) {
    Ok(value) => value
    Err(_) => fail("root arnoldi_eigen failed on a real-spectrum matrix")
  }
  let core_ritz = match @solvers.arnoldi_eigen(non_symmetric, 3, 12, 1.0e-8) {
    Ok(value) => value
    Err(_) => fail("core arnoldi_eigen failed on a real-spectrum matrix")
  }
  assert_eq(ritz.length(), core_ritz.length())
  for index = 0; index < ritz.length(); index = index + 1 {
    assert_eq(ritz[index].real, core_ritz[index].real)
    assert_eq(ritz[index].imag, core_ritz[index].imag)
  }

  let residuals : Array[@root.ArnoldiRitzValue] = match
    @root.arnoldi_eigen_with_residuals(non_symmetric, 3, 12, 1.0e-8) {
    Ok(value) => value
    Err(_) => fail("root arnoldi_eigen_with_residuals failed")
  }
  let core_residuals = match
    @solvers.arnoldi_eigen_with_residuals(non_symmetric, 3, 12, 1.0e-8) {
    Ok(value) => value
    Err(_) => fail("core arnoldi_eigen_with_residuals failed")
  }
  assert_eq(residuals.length(), core_residuals.length())
  for index = 0; index < residuals.length(); index = index + 1 {
    assert_eq(residuals[index].value.real, core_residuals[index].value.real)
    assert_eq(residuals[index].value.imag, core_residuals[index].value.imag)
    assert_eq(
      residuals[index].residual_norm,
      core_residuals[index].residual_norm,
    )
    assert_eq(residuals[index].converged, core_residuals[index].converged)
  }
}

///|
test "root facade structural rank and diagnostics match subpackages" {
  let full_rank = @core.from_dense(
    [
      [4.0, 1.0, 0.0, 0.0],
      [1.0, 3.0, 1.0, 0.0],
      [0.0, 1.0, 2.0, 1.0],
      [0.0, 0.0, 1.0, 5.0],
    ],
    0.0,
  )
  assert_eq(
    @root.structural_rank(full_rank),
    @solvers.structural_rank(full_rank),
  )
  assert_eq(@root.structural_rank(full_rank), 4)
  assert_eq(
    @root.is_structurally_singular(full_rank),
    @solvers.is_structurally_singular(full_rank),
  )
  assert_false(@root.is_structurally_singular(full_rank))

  let singular = @core.from_dense([[1.0, 0.0], [0.0, 0.0]], 0.0)
  assert_eq(@root.structural_rank(singular), 1)
  assert_true(@root.is_structurally_singular(singular))

  let spd = @core.from_dense(
    [[4.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]],
    0.0,
  )
  assert_eq(@root.is_symmetric(spd), @algebra.is_symmetric(spd))
  assert_true(@root.is_symmetric(spd))
  assert_eq(@root.is_positive_definite(spd), @algebra.is_positive_definite(spd))
  assert_true(@root.is_positive_definite(spd))

  let nonsymmetric = @core.from_dense([[1.0, 2.0], [0.0, 1.0]], 0.0)
  assert_false(@root.is_symmetric(nonsymmetric))
  assert_false(@root.is_positive_definite(nonsymmetric))
}

///|
test "root facade ordering and Sell conversions match subpackages" {
  let matrix = @core.from_dense(
    [
      [4.0, 1.0, 0.0, 0.0],
      [1.0, 3.0, 1.0, 0.0],
      [0.0, 1.0, 2.0, 1.0],
      [0.0, 0.0, 1.0, 5.0],
    ],
    0.0,
  )
  assert_eq(@root.cols(matrix), @core.cols(matrix))
  let permutation = @root.rcm_ordering(matrix)
  assert_eq(permutation, @core.rcm_ordering(matrix))
  let reordered = @root.apply_ordering(matrix, permutation)
  let core_reordered = @core.apply_ordering(matrix, permutation)
  root_facade_assert_same_matrix(reordered, core_reordered)

  let x : Array[Double] = [1.0, -2.0, 3.0, -4.0]
  let expected = @core.spmv(matrix, x).unwrap()
  let sell : @root.SellMatrix = @root.csr_to_sell(matrix, 2)
  let scalar = @root.spmv_sell_scalar(sell, x)
  let simd = @root.spmv_sell_simd(sell, x)
  root_facade_assert_close(scalar, expected, 1.0e-9)
  root_facade_assert_close(simd, expected, 1.0e-9)
  root_facade_assert_close(scalar, @core.spmv_sell_scalar(sell, x), 1.0e-12)
  root_facade_assert_close(simd, @core.spmv_sell_simd(sell, x), 1.0e-12)
}

///|
#cfg(any(target="native", target="wasm"))
test "root facade matrix market IO matches subpackages" {
  let original = @core.from_dense(
    [[1.5, 0.0, 0.0], [0.0, -2.25, 0.0], [0.0, 0.0, 3.0]],
    0.0,
  )
  let root_path = "_build/root_facade_mtx_roundtrip.mtx"
  let core_path = "_build/core_facade_mtx_roundtrip.mtx"
  match @root.write_mtx(original, root_path) {
    Ok(_) => ()
    Err(message) => fail("root write_mtx failed: \{message}")
  }
  match @core.write_mtx(original, core_path) {
    Ok(_) => ()
    Err(message) => fail("core write_mtx failed: \{message}")
  }
  let root_loaded = match @root.read_mtx(root_path) {
    Ok(matrix) => matrix
    Err(message) => fail("root read_mtx failed: \{message}")
  }
  let core_loaded = match @core.read_mtx(core_path) {
    Ok(matrix) => matrix
    Err(message) => fail("core read_mtx failed: \{message}")
  }
  root_facade_assert_same_matrix(root_loaded, core_loaded)
  root_facade_assert_same_matrix(root_loaded, original)
  let root_path_via_core = match @core.read_mtx(root_path) {
    Ok(matrix) => matrix
    Err(message) => fail("core read_mtx failed on root output: \{message}")
  }
  root_facade_assert_same_matrix(root_loaded, root_path_via_core)

  let invalid : @root.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  match @root.write_mtx(invalid, "_build/root_facade_invalid.mtx") {
    Err(message) =>
      match @core.write_mtx(invalid, "_build/core_facade_invalid.mtx") {
        Err(core_message) => assert_eq(message, core_message)
        Ok(_) => fail("core write_mtx accepted an invalid CSR matrix")
      }
    Ok(_) => fail("root write_mtx accepted an invalid CSR matrix")
  }
  match @root.read_mtx("_build/root_facade_missing.mtx") {
    Err(message) =>
      match @core.read_mtx("_build/root_facade_missing.mtx") {
        Err(core_message) => assert_eq(message, core_message)
        Ok(_) => fail("core read_mtx opened a missing file")
      }
    Ok(_) => fail("root read_mtx opened a missing file")
  }
}

///|
test "root facade re-exports SPD status and checked predicate" {
  let spd = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let status : @root.PositiveDefiniteStatus = @root.is_positive_definite_checked(
    spd,
  ).unwrap()
  assert_eq(status, @algebra.PositiveDefiniteStatus::PositiveDefinite)
  assert_eq(status, @algebra.is_positive_definite_checked(spd).unwrap())
  assert_true(@root.is_positive_definite(spd))
  let asymmetric = @core.from_dense([[2.0, 1.0], [0.0, 2.0]], 0.0)
  match @root.is_positive_definite_checked(asymmetric) {
    Ok(@algebra.PositiveDefiniteStatus::NotPositiveDefinite) => ()
    _ =>
      fail(
        "expected root checked predicate to classify asymmetric matrix as not SPD",
      )
  }
  assert_false(@root.is_positive_definite(asymmetric))
}

///|
test "root facade re-exports explicit cols constructor and accessor" {
  let values : Array[Double] = [1.0]
  let col_indices : Array[Int32] = [2]
  let row_ptr : Array[Int32] = [0, 1]
  let matrix = match @root.from_csr_checked(values, col_indices, row_ptr, 4) {
    Ok(value) => value
    Err(_) => fail("root from_csr_checked rejected explicit trailing columns")
  }
  assert_eq(matrix.cols, 4)
  assert_eq(@root.cols(matrix), 4)
  assert_eq(@root.to_dense(matrix, 0.0), [[0.0, 0.0, 1.0, 0.0]])
  match @root.from_csr_checked(values, col_indices, row_ptr, 2) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("root from_csr_checked accepted out-of-range column")
    Err(_) => fail("unexpected error for root out-of-range column")
  }
}
