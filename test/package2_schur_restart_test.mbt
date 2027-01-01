///|
fn pkg2_dense_max_difference(
  left : Array[Array[Double]],
  right : Array[Array[Double]],
) -> Double {
  let mut maximum = 0.0
  for row = 0; row < left.length(); row = row + 1 {
    for col = 0; col < left[row].length(); col = col + 1 {
      let difference = (left[row][col] - right[row][col]).abs()
      if difference > maximum {
        maximum = difference
      }
    }
  }
  maximum
}

///|
fn pkg2_orthogonality_error(q : Array[Array[Double]]) -> Double {
  let n = q.length()
  let product = pkg2_dense_matmul(pkg2_dense_transpose(q), q)
  let mut maximum = 0.0
  for row = 0; row < n; row = row + 1 {
    for col = 0; col < n; col = col + 1 {
      let expected = if row == col { 1.0 } else { 0.0 }
      let difference = (product[row][col] - expected).abs()
      if difference > maximum {
        maximum = difference
      }
    }
  }
  maximum
}

///|
fn pkg2_schur_dense_residual(
  a : Array[Array[Double]],
  t : Array[Array[Double]],
  q : Array[Array[Double]],
) -> Double {
  let aq = pkg2_dense_matmul(a, q)
  let qt = pkg2_dense_matmul(q, t)
  pkg2_dense_max_difference(aq, qt)
}

///|
fn pkg2_householder_matrix(n : Int32) -> Array[Array[Double]] {
  let matrix : Array[Array[Double]] = []
  for row = 0; row < n; row = row + 1 {
    let values = Array::make(n, -2.0 / n.to_double())
    values[row] = values[row] + 1.0
    matrix.push(values)
  }
  matrix
}

///|
fn pkg2_random_nonsymmetric_dense(
  n : Int32,
  seed : Int32,
) -> Array[Array[Double]] {
  let matrix : Array[Array[Double]] = []
  for _row = 0; _row < n; _row = _row + 1 {
    matrix.push(Array::make(n, 0.0))
  }
  let mut state = seed
  for row = 0; row < n; row = row + 1 {
    for col = 0; col < n; col = col + 1 {
      state = (state * 1103 + 12345) % 32768
      matrix[row][col] = (state % 13 - 6).to_double() / 4.0
    }
  }
  matrix
}

///|
fn pkg2_contains_schur_value(
  values : Array[@solvers.SchurEigenvalue],
  real : Double,
  imag : Double,
  tolerance : Double,
) -> Bool {
  for entry in values {
    if (entry.value.real - real).abs() < tolerance &&
      (entry.value.imag - imag).abs() < tolerance {
      return true
    }
  }
  false
}

///|
fn pkg2_contains_complex(
  values : Array[@algebra.Complex],
  real : Double,
  imag : Double,
  tolerance : Double,
) -> Bool {
  for entry in values {
    if (entry.real - real).abs() < tolerance &&
      (entry.imag - imag).abs() < tolerance {
      return true
    }
  }
  false
}

///|
fn pkg2_contains_ritz(
  values : Array[@solvers.ArnoldiRitzValue],
  real : Double,
  imag : Double,
  tolerance : Double,
) -> Bool {
  for entry in values {
    if (entry.value.real - real).abs() < tolerance &&
      (entry.value.imag - imag).abs() < tolerance {
      return true
    }
  }
  false
}

///|
fn pkg2_schur_real_values(result : @solvers.RealSchurResult) -> Array[Double] {
  let values : Array[Double] = []
  for entry in result.eigenvalues {
    if !entry.is_complex {
      values.push(entry.value.real)
    }
  }
  pkg2_sort_doubles(values)
}

///|
test "restarted Arnoldi recovers full spectrum of small rotation and mixed matrices" {
  let rotation = @core.from_dense([[0.0, -1.0], [1.0, 0.0]], 0.0)
  let rotation_report = @solvers.restarted_arnoldi_eigen_with_report(
    rotation,
    2,
    2,
    2,
    1.0e-10,
    @solvers.EigenvalueTarget::LargestMagnitude,
  )
  assert_true(rotation_report.converged)
  assert_eq(rotation_report.method_used, "RestartedArnoldi")
  assert_eq(rotation_report.pairs.length(), 2)
  assert_eq(rotation_report.cycles, 1)
  assert_eq(rotation_report.restarts, 0)
  assert_true(rotation_report.residual_summary.available)
  assert_true(rotation_report.residual_summary.all_converged)
  assert_true(pkg2_contains_ritz(rotation_report.pairs, 0.0, 1.0, 1.0e-7))
  assert_true(pkg2_contains_ritz(rotation_report.pairs, 0.0, -1.0, 1.0e-7))

  let mixed = @core.from_dense(
    [[0.0, -1.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.0, 2.0]],
    0.0,
  )
  let mixed_report = @solvers.restarted_arnoldi_eigen_with_report(
    mixed,
    3,
    3,
    2,
    1.0e-10,
    @solvers.EigenvalueTarget::LargestMagnitude,
  )
  assert_true(mixed_report.converged)
  assert_eq(mixed_report.pairs.length(), 3)
  assert_true(pkg2_contains_ritz(mixed_report.pairs, 2.0, 0.0, 1.0e-7))
  assert_true(pkg2_contains_ritz(mixed_report.pairs, 0.0, 1.0, 1.0e-7))
  assert_true(pkg2_contains_ritz(mixed_report.pairs, 0.0, -1.0, 1.0e-7))
  let values = match
    @solvers.restarted_arnoldi_eigen(
      mixed,
      3,
      3,
      2,
      1.0e-10,
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Ok(value) => value
    Err(_) => fail("restarted_arnoldi_eigen failed on mixed spectrum")
  }
  assert_eq(values.length(), 3)
  assert_true(pkg2_contains_complex(values, 2.0, 0.0, 1.0e-7))
  assert_true(pkg2_contains_complex(values, 0.0, 1.0, 1.0e-7))
}

///|
test "restarted Arnoldi performs explicit restarts and updates residuals" {
  let matrix = @core.from_dense(
    [
      [10.0, 0.0, 0.0, 0.0, 0.0, 0.0],
      [0.0, 4.0, 0.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 1.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 0.0, 0.5, 0.0, 0.0],
      [0.0, 0.0, 0.0, 0.0, 0.2, 0.0],
      [0.0, 0.0, 0.0, 0.0, 0.0, 0.1],
    ],
    0.0,
  )
  let history : Array[Double] = []
  let report = @solvers.restarted_arnoldi_eigen_with_report_and_callback(
    matrix,
    1,
    2,
    40,
    1.0e-9,
    @solvers.EigenvalueTarget::LargestMagnitude,
    info => history.push(info.residual_norm),
  )
  assert_true(report.converged)
  assert_eq(report.pairs.length(), 1)
  assert_true((report.pairs[0].value.real - 10.0).abs() < 1.0e-6)
  assert_true(report.pairs[0].value.imag.abs() < 1.0e-8)
  assert_true(report.restarts > 0)
  assert_true(report.cycles == report.restarts + 1)
  assert_true(report.iterations == report.cycles * 2)
  assert_eq(history.length(), report.cycles)
  assert_true(history[history.length() - 1] < 1.0e-6)
  let values = match
    @solvers.restarted_arnoldi_eigen_with_callback(
      matrix,
      1,
      2,
      40,
      1.0e-9,
      @solvers.EigenvalueTarget::LargestMagnitude,
      _info => (),
    ) {
    Ok(value) => value
    Err(_) => fail("restarted Arnoldi callback variant failed")
  }
  assert_eq(values.length(), 1)
  assert_true((values[0].real - 10.0).abs() < 1.0e-6)
  let residuals = match
    @solvers.restarted_arnoldi_eigen_with_residuals(
      matrix,
      1,
      2,
      40,
      1.0e-9,
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Ok(value) => value
    Err(_) => fail("restarted Arnoldi residual variant failed")
  }
  assert_eq(residuals.length(), 1)
  assert_true(residuals[0].converged)
  assert_true(residuals[0].residual_norm < 1.0e-6)
}

///|
test "restarted Arnoldi handles non-convergence, defective matrices and invalid parameters" {
  let matrix = @core.from_dense(
    [
      [10.0, 0.0, 0.0, 0.0],
      [0.0, 4.0, 0.0, 0.0],
      [0.0, 0.0, 1.0, 0.0],
      [0.0, 0.0, 0.0, 0.5],
    ],
    0.0,
  )
  match
    @solvers.restarted_arnoldi_eigen(
      matrix,
      1,
      2,
      0,
      1.0e-14,
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Err(@core.SparseError::NotConverged) => ()
    _ => fail("restarted Arnoldi did not report NotConverged")
  }
  let report = @solvers.restarted_arnoldi_eigen_with_report(
    matrix,
    1,
    2,
    0,
    1.0e-14,
    @solvers.EigenvalueTarget::LargestMagnitude,
  )
  assert_false(report.converged)
  assert_eq(report.restarts, 0)
  assert_eq(report.cycles, 1)
  assert_eq(report.failure_reason, "not_converged")
  match report.error {
    Some(@core.SparseError::NotConverged) => ()
    _ => fail("restarted Arnoldi report did not record NotConverged")
  }
  let defective = @core.from_dense([[2.0, 1.0], [0.0, 2.0]], 0.0)
  let defective_report = @solvers.restarted_arnoldi_eigen_with_report(
    defective,
    2,
    2,
    2,
    1.0e-10,
    @solvers.EigenvalueTarget::LargestMagnitude,
  )
  assert_true(defective_report.pairs.length() <= 2)
  assert_true(defective_report.boundary_note.length() > 0)
  for pair in defective_report.pairs {
    assert_false(pair.residual_norm.is_nan() || pair.residual_norm.is_inf())
  }
  let rectangular = @core.from_dense([[1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], 0.0)
  match
    @solvers.restarted_arnoldi_eigen(
      rectangular,
      1,
      1,
      1,
      1.0e-8,
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("restarted Arnoldi accepted a rectangular matrix")
  }
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [2],
    row_ptr: [0, 1],
    cols: 2,
  }
  match
    @solvers.restarted_arnoldi_eigen(
      malformed,
      1,
      1,
      1,
      1.0e-8,
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("restarted Arnoldi accepted malformed CSR")
  }
  match
    @solvers.restarted_arnoldi_eigen(
      matrix,
      5,
      5,
      1,
      1.0e-8,
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("restarted Arnoldi accepted k > n")
  }
  match
    @solvers.restarted_arnoldi_eigen(
      matrix,
      2,
      1,
      1,
      1.0e-8,
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("restarted Arnoldi accepted subspace_size < k")
  }
  match
    @solvers.restarted_arnoldi_eigen(
      matrix,
      1,
      2,
      -1,
      1.0e-8,
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("restarted Arnoldi accepted negative max_restarts")
  }
  match
    @solvers.restarted_arnoldi_eigen(
      matrix,
      1,
      2,
      1,
      0.0,
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("restarted Arnoldi accepted zero tolerance")
  }
}

///|
test "restarted Arnoldi matches existing Arnoldi on fixed-seed random non-symmetric matrices" {
  let n = 5
  let dense = pkg2_random_nonsymmetric_dense(n, 777)
  let matrix = @core.from_dense(dense, 0.0)
  let reference = match @solvers.arnoldi_eigen(matrix, n, n * 5, 1.0e-9) {
    Ok(value) => value
    Err(_) => fail("reference arnoldi_eigen failed on a random 5x5 matrix")
  }
  let reports = match
    @solvers.restarted_arnoldi_eigen_with_residuals(
      matrix,
      n,
      n,
      2,
      1.0e-9,
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Ok(value) => value
    Err(_) => fail("restarted Arnoldi failed on a random 5x5 matrix")
  }
  assert_eq(reports.length(), n)
  assert_true(reports[0].converged)
  for value in reference {
    let mut best = 1.0e300
    for report in reports {
      let dr = report.value.real - value.real
      let di = report.value.imag - value.imag
      let distance = (dr * dr + di * di).sqrt()
      if distance < best {
        best = distance
      }
    }
    assert_true(best < 1.0e-4)
  }
}

///|
test "real Schur decomposition matches hand spectrum for symmetric, rotation and mixed matrices" {
  let symmetric = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  let symmetric_dense = [[1.0, 2.0], [2.0, 1.0]]
  let symmetric_result = match
    @solvers.real_schur_decomposition(symmetric, 1.0e-10) {
    Ok(value) => value
    Err(_) => fail("real_schur_decomposition failed on a symmetric matrix")
  }
  assert_eq(symmetric_result.size, 2)
  assert_eq(symmetric_result.block_sizes, [1, 1])
  assert_eq(symmetric_result.real_eigenvalue_count, 2)
  assert_eq(symmetric_result.complex_eigenvalue_count, 0)
  let symmetric_values = pkg2_schur_real_values(symmetric_result)
  assert_true((symmetric_values[0] + 1.0).abs() < 1.0e-6)
  assert_true((symmetric_values[1] - 3.0).abs() < 1.0e-6)
  assert_true(symmetric_result.converged)
  assert_true(symmetric_result.residual_summary.available)
  assert_true(symmetric_result.residual_summary.all_converged)
  assert_true(symmetric_result.decomposition_residual_norm < 1.0e-8)
  assert_true(
    pkg2_schur_dense_residual(
      symmetric_dense,
      symmetric_result.quasi_triangular,
      symmetric_result.orthogonal,
    ) <
    1.0e-8,
  )
  assert_true(pkg2_orthogonality_error(symmetric_result.orthogonal) < 1.0e-8)
  assert_true(symmetric_result.boundary_note.contains("not guaranteed"))

  let rotation = @core.from_dense([[0.0, -1.0], [1.0, 0.0]], 0.0)
  let rotation_result = match
    @solvers.real_schur_decomposition(rotation, 1.0e-10) {
    Ok(value) => value
    Err(_) => fail("real_schur_decomposition failed on a rotation matrix")
  }
  assert_eq(rotation_result.block_sizes, [2])
  assert_eq(rotation_result.real_eigenvalue_count, 0)
  assert_eq(rotation_result.complex_eigenvalue_count, 2)
  assert_true(
    pkg2_contains_schur_value(rotation_result.eigenvalues, 0.0, 1.0, 1.0e-6),
  )
  assert_true(
    pkg2_contains_schur_value(rotation_result.eigenvalues, 0.0, -1.0, 1.0e-6),
  )
  assert_true(rotation_result.converged)
  assert_true(
    pkg2_schur_dense_residual(
      [[0.0, -1.0], [1.0, 0.0]],
      rotation_result.quasi_triangular,
      rotation_result.orthogonal,
    ) <
    1.0e-8,
  )

  let mixed = @core.from_dense(
    [[0.0, -1.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.0, 2.0]],
    0.0,
  )
  let mixed_result = match @solvers.real_schur_decomposition(mixed, 1.0e-10) {
    Ok(value) => value
    Err(_) => fail("real_schur_decomposition failed on a mixed spectrum")
  }
  assert_eq(mixed_result.real_eigenvalue_count, 1)
  assert_eq(mixed_result.complex_eigenvalue_count, 2)
  assert_true(
    pkg2_contains_schur_value(mixed_result.eigenvalues, 2.0, 0.0, 1.0e-6),
  )
  assert_true(
    pkg2_contains_schur_value(mixed_result.eigenvalues, 0.0, 1.0, 1.0e-6),
  )
  assert_true(
    pkg2_contains_schur_value(mixed_result.eigenvalues, 0.0, -1.0, 1.0e-6),
  )
  assert_true(mixed_result.converged)
  assert_true(pkg2_orthogonality_error(mixed_result.orthogonal) < 1.0e-8)
  assert_true(
    pkg2_schur_dense_residual(
      [[0.0, -1.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.0, 2.0]],
      mixed_result.quasi_triangular,
      mixed_result.orthogonal,
    ) <
    1.0e-8,
  )
}

///|
test "real Schur decomposition matches constructed orthogonal similarity and handles defective/empty input" {
  let t0 = [
    [4.0, 1.0, -1.0, 2.0],
    [0.0, -2.0, 1.0, 0.5],
    [0.0, 0.0, 1.0, -3.0],
    [0.0, 0.0, 0.0, 3.0],
  ]
  let q0 = pkg2_householder_matrix(4)
  let dense = pkg2_dense_matmul(
    pkg2_dense_matmul(q0, t0),
    pkg2_dense_transpose(q0),
  )
  let matrix = @core.from_dense(dense, 0.0)
  let result = match @solvers.real_schur_decomposition(matrix, 1.0e-10) {
    Ok(value) => value
    Err(_) => fail("real_schur_decomposition failed on constructed matrix")
  }
  assert_eq(result.real_eigenvalue_count, 4)
  assert_eq(result.complex_eigenvalue_count, 0)
  let values = pkg2_schur_real_values(result)
  let expected = [-2.0, 1.0, 3.0, 4.0]
  for index = 0; index < 4; index = index + 1 {
    assert_true((values[index] - expected[index]).abs() < 1.0e-6)
  }
  assert_true(result.converged)
  assert_true(result.decomposition_residual_norm < 1.0e-7)
  assert_true(pkg2_orthogonality_error(result.orthogonal) < 1.0e-8)
  assert_true(
    pkg2_schur_dense_residual(dense, result.quasi_triangular, result.orthogonal) <
    1.0e-7,
  )

  let defective = @core.from_dense([[2.0, 1.0], [0.0, 2.0]], 0.0)
  let defective_result = match
    @solvers.real_schur_decomposition(defective, 1.0e-10) {
    Ok(value) => value
    Err(_) =>
      fail("real_schur_decomposition failed on a defective Jordan block")
  }
  let defective_values = pkg2_schur_real_values(defective_result)
  assert_eq(defective_values.length(), 2)
  assert_true((defective_values[0] - 2.0).abs() < 1.0e-8)
  assert_true((defective_values[1] - 2.0).abs() < 1.0e-8)
  assert_true(defective_result.boundary_note.contains("Defective"))
  assert_false(defective_result.converged)
  assert_true(defective_result.residual_summary.available)
  assert_false(defective_result.residual_summary.all_converged)

  let empty_dense : Array[Array[Double]] = []
  let empty = @core.from_dense(empty_dense, 0.0)
  let empty_result = match @solvers.real_schur_decomposition(empty, 1.0e-8) {
    Ok(value) => value
    Err(_) => fail("real_schur_decomposition failed on an empty matrix")
  }
  assert_eq(empty_result.size, 0)
  assert_eq(empty_result.eigenvalues.length(), 0)
  assert_eq(empty_result.block_sizes, [])
  assert_eq(empty_result.decomposition_residual_norm, 0.0)
  assert_true(empty_result.converged)
  let one = @core.from_dense([[5.0]], 0.0)
  let one_result = match @solvers.real_schur_decomposition(one, 1.0e-8) {
    Ok(value) => value
    Err(_) => fail("real_schur_decomposition failed on a 1x1 matrix")
  }
  assert_eq(one_result.real_eigenvalue_count, 1)
  assert_true((one_result.eigenvalues[0].value.real - 5.0).abs() < 1.0e-10)
  assert_true(one_result.converged)
}

///|
test "real Schur decomposition matches reference eigenvalues on fixed-seed random non-symmetric matrices" {
  let n = 5
  let dense = pkg2_random_nonsymmetric_dense(n, 2027)
  let matrix = @core.from_dense(dense, 0.0)
  let reference = match @solvers.arnoldi_eigen(matrix, n, n * 5, 1.0e-9) {
    Ok(value) => value
    Err(_) => fail("reference Arnoldi failed on random 5x5 for Schur")
  }
  let result = match @solvers.real_schur_decomposition(matrix, 1.0e-10) {
    Ok(value) => value
    Err(_) => fail("real_schur_decomposition failed on random 5x5")
  }
  assert_eq(result.eigenvalues.length(), n)
  for value in reference {
    let mut best = 1.0e300
    for entry in result.eigenvalues {
      let dr = entry.value.real - value.real
      let di = entry.value.imag - value.imag
      let distance = (dr * dr + di * di).sqrt()
      if distance < best {
        best = distance
      }
    }
    assert_true(best < 1.0e-4)
  }
  assert_true(result.converged)
  assert_true(pkg2_orthogonality_error(result.orthogonal) < 1.0e-8)
  assert_true(
    pkg2_schur_dense_residual(dense, result.quasi_triangular, result.orthogonal) <
    1.0e-7,
  )
}

///|
test "real Schur decomposition rejects malformed, rectangular, non-finite and invalid tolerance input" {
  let rectangular = @core.from_dense([[1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], 0.0)
  match @solvers.real_schur_decomposition(rectangular, 1.0e-8) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("real Schur accepted a rectangular matrix")
  }
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [2],
    row_ptr: [0, 1],
    cols: 2,
  }
  match @solvers.real_schur_decomposition(malformed, 1.0e-8) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("real Schur accepted malformed CSR")
  }
  let non_finite = @core.from_dense([[1.0, 0.0], [0.0, 1.0]], 0.0)
  non_finite.values[0] = 0.0 / 0.0
  match @solvers.real_schur_decomposition(non_finite, 1.0e-8) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("real Schur accepted a NaN entry")
  }
  let matrix = @core.from_dense([[1.0, 0.0], [0.0, 2.0]], 0.0)
  match @solvers.real_schur_decomposition(matrix, 0.0) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("real Schur accepted zero tolerance")
  }
  match @solvers.real_schur_decomposition(matrix, 0.0 / 0.0) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("real Schur accepted NaN tolerance")
  }
}

///|
test "real Schur reordering moves target eigenvalues and complex pairs while preserving decomposition" {
  let t0 = [
    [4.0, 1.0, -1.0, 2.0],
    [0.0, -2.0, 1.0, 0.5],
    [0.0, 0.0, 1.0, -3.0],
    [0.0, 0.0, 0.0, 3.0],
  ]
  let q0 = pkg2_householder_matrix(4)
  let dense = pkg2_dense_matmul(
    pkg2_dense_matmul(q0, t0),
    pkg2_dense_transpose(q0),
  )
  let matrix = @core.from_dense(dense, 0.0)
  let base = match @solvers.real_schur_decomposition(matrix, 1.0e-10) {
    Ok(value) => value
    Err(_) => fail("real Schur base decomposition failed")
  }
  let reordered = match
    @solvers.real_schur_reorder(
      matrix,
      base,
      @solvers.EigenvalueTarget::LargestAlgebraic,
      2,
    ) {
    Ok(value) => value
    Err(_) => fail("real_schur_reorder failed on real spectrum")
  }
  assert_eq(reordered.block_sizes, [1, 1, 1, 1])
  assert_true((reordered.eigenvalues[0].value.real - 4.0).abs() < 1.0e-6)
  assert_true((reordered.eigenvalues[1].value.real - 3.0).abs() < 1.0e-6)
  let all_values = pkg2_schur_real_values(reordered)
  let expected = [-2.0, 1.0, 3.0, 4.0]
  for index = 0; index < 4; index = index + 1 {
    assert_true((all_values[index] - expected[index]).abs() < 1.0e-6)
  }
  assert_true(reordered.converged)
  assert_true(reordered.decomposition_residual_norm < 1.0e-7)
  assert_true(pkg2_orthogonality_error(reordered.orthogonal) < 1.0e-8)
  assert_true(
    pkg2_schur_dense_residual(
      dense,
      reordered.quasi_triangular,
      reordered.orthogonal,
    ) <
    1.0e-7,
  )
  let unchanged = match
    @solvers.real_schur_reorder(
      matrix,
      base,
      @solvers.EigenvalueTarget::SmallestAlgebraic,
      0,
    ) {
    Ok(value) => value
    Err(_) => fail("real_schur_reorder count=0 failed")
  }
  assert_eq(unchanged.block_sizes, base.block_sizes)
  match
    @solvers.real_schur_reorder(
      matrix,
      base,
      @solvers.EigenvalueTarget::LargestMagnitude,
      5,
    ) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("real_schur_reorder accepted count > n")
  }
  match
    @solvers.real_schur_reorder(
      @core.from_dense([[1.0]], 0.0),
      base,
      @solvers.EigenvalueTarget::LargestMagnitude,
      1,
    ) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("real_schur_reorder accepted mismatched matrix dimensions")
  }

  let mixed = @core.from_dense(
    [[0.0, -1.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.0, 5.0]],
    0.0,
  )
  let mixed_base = match @solvers.real_schur_decomposition(mixed, 1.0e-10) {
    Ok(value) => value
    Err(_) => fail("mixed Schur base failed")
  }
  let smallest = match
    @solvers.real_schur_reorder(
      mixed,
      mixed_base,
      @solvers.EigenvalueTarget::SmallestMagnitude,
      1,
    ) {
    Ok(value) => value
    Err(_) => fail("complex pair reorder failed")
  }
  assert_eq(smallest.block_sizes[0], 2)
  assert_true(smallest.eigenvalues[0].is_complex)
  assert_true(smallest.complex_eigenvalue_count == 2)
  assert_true(smallest.converged)
  assert_true(pkg2_orthogonality_error(smallest.orthogonal) < 1.0e-8)
  let largest = match
    @solvers.real_schur_reorder(
      mixed,
      mixed_base,
      @solvers.EigenvalueTarget::LargestMagnitude,
      1,
    ) {
    Ok(value) => value
    Err(_) => fail("real block reorder on mixed matrix failed")
  }
  assert_eq(largest.block_sizes[0], 1)
  assert_true((largest.eigenvalues[0].value.real - 5.0).abs() < 1.0e-6)
  assert_true(largest.converged)
  assert_true(
    pkg2_schur_dense_residual(
      [[0.0, -1.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.0, 5.0]],
      largest.quasi_triangular,
      largest.orthogonal,
    ) <
    1.0e-7,
  )
}

///|
test "root facade reexports package2 ordering and eigen APIs" {
  let matrix = @core.from_dense(
    [[2.0, 0.0, 0.0], [0.0, 4.0, 0.0], [0.0, 0.0, 9.0]],
    0.0,
  )
  let ordering = match @root.colamd_ordering(matrix) {
    Ok(value) => value
    Err(_) => fail("root colamd_ordering failed")
  }
  pkg2_assert_permutation(ordering.permutation, ordering.inverse_permutation, 3)
  let checked = match @root.colamd_ordering_checked(matrix) {
    Ok(value) => value
    Err(_) => fail("root colamd_ordering_checked failed")
  }
  assert_eq(checked.permutation, ordering.permutation)

  let shift_pairs = match
    @root.shift_invert_lanczos_eigen(matrix, 4.2, 1, 8, 1.0e-8) {
    Ok(value) => value
    Err(_) => fail("root shift_invert_lanczos_eigen failed")
  }
  assert_true((shift_pairs[0].0 - 4.0).abs() < 1.0e-6)
  let shift_report : @root.ShiftInvertLanczosReport = @root.shift_invert_lanczos_eigen_with_report(
    matrix,
    4.2,
    1,
    8,
    1.0e-8,
    @root.ShiftInvertSolver::SparseLU,
    @root.LanczosOptions::default(),
  )
  assert_true(shift_report.converged)

  let m = @core.from_dense(
    [[2.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 3.0]],
    0.0,
  )
  let generalized = match
    @root.generalized_lanczos_eigen(matrix, m, 3, 12, 1.0e-8) {
    Ok(value) => value
    Err(_) => fail("root generalized_lanczos_eigen failed")
  }
  assert_eq(generalized.length(), 3)
  let generalized_report : @root.GeneralizedLanczosReport = @root.generalized_lanczos_eigen_with_report(
    matrix,
    m,
    3,
    12,
    1.0e-8,
    @root.LanczosOptions::default(),
    @root.EigenvalueTarget::LargestMagnitude,
  )
  assert_true(generalized_report.converged)

  let arnoldi_values = match
    @root.restarted_arnoldi_eigen(
      matrix,
      3,
      3,
      2,
      1.0e-8,
      @root.EigenvalueTarget::LargestMagnitude,
    ) {
    Ok(value) => value
    Err(_) => fail("root restarted_arnoldi_eigen failed")
  }
  assert_eq(arnoldi_values.length(), 3)
  let arnoldi_report : @root.RestartedArnoldiReport = @root.restarted_arnoldi_eigen_with_report(
    matrix,
    3,
    3,
    2,
    1.0e-8,
    @root.EigenvalueTarget::LargestMagnitude,
  )
  assert_true(arnoldi_report.converged)

  let schur : @root.RealSchurResult = match
    @root.real_schur_decomposition(matrix, 1.0e-8) {
    Ok(value) => value
    Err(_) => fail("root real_schur_decomposition failed")
  }
  assert_true(schur.converged)
  assert_true(schur.eigenvalues.length() == 3)
  let reordered : @root.RealSchurResult = match
    @root.real_schur_reorder(
      matrix,
      schur,
      @root.EigenvalueTarget::LargestAlgebraic,
      1,
    ) {
    Ok(value) => value
    Err(_) => fail("root real_schur_reorder failed")
  }
  assert_true((reordered.eigenvalues[0].value.real - 9.0).abs() < 1.0e-6)
}

///|
test "package2 restarted Arnoldi rejects empty and non-finite matrices" {
  let empty_dense : Array[Array[Double]] = []
  let empty = @core.from_dense(empty_dense, 0.0)
  match
    @solvers.restarted_arnoldi_eigen(
      empty,
      1,
      1,
      1,
      1.0e-8,
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("restarted Arnoldi accepted an empty matrix with k=1")
  }
  let non_finite = @core.from_dense([[1.0, 0.0], [0.0, 2.0]], 0.0)
  non_finite.values[0] = 0.0 / 0.0
  match
    @solvers.restarted_arnoldi_eigen(
      non_finite,
      1,
      1,
      1,
      1.0e-8,
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("restarted Arnoldi accepted a NaN entry")
  }
}
