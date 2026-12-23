///|
fn eigen_deflation_dot(first : Array[Double], second : Array[Double]) -> Double {
  let mut sum = 0.0
  for index = 0; index < first.length(); index = index + 1 {
    sum = sum + first[index] * second[index]
  }
  sum
}

///|
fn eigen_deflation_max_abs_error(
  actual : Array[Double],
  expected : Array[Double],
) -> Double {
  let mut maximum = 0.0
  for index = 0; index < actual.length(); index = index + 1 {
    let error = (actual[index] - expected[index]).abs()
    if error > maximum {
      maximum = error
    }
  }
  maximum
}

///|
fn eigen_deflation_residual_norm(
  matrix : @core.SparseMatrix[Double],
  eigenvalue : Double,
  vector : Array[Double],
) -> Double {
  let product = @core.spmv(matrix, vector).unwrap()
  let mut squared = 0.0
  for index = 0; index < product.length(); index = index + 1 {
    let difference = product[index] - eigenvalue * vector[index]
    squared = squared + difference * difference
  }
  squared.sqrt()
}

///|
fn eigen_deflation_diagonal(
  values : Array[Double],
) -> @core.SparseMatrix[Double] {
  let dense : Array[Array[Double]] = []
  for row = 0; row < values.length(); row = row + 1 {
    let entries = Array::make(values.length(), 0.0)
    entries[row] = values[row]
    dense.push(entries)
  }
  @core.from_dense(dense, 0.0)
}

///|
fn eigen_deflation_tridiagonal(size : Int32) -> @core.SparseMatrix[Double] {
  let dense : Array[Array[Double]] = []
  for row = 0; row < size; row = row + 1 {
    let entries = Array::make(size, 0.0)
    entries[row] = 4.0
    if row > 0 {
      entries[row - 1] = -1.0
    }
    if row + 1 < size {
      entries[row + 1] = -1.0
    }
    dense.push(entries)
  }
  @core.from_dense(dense, 0.0)
}

///|
test "Lanczos handles repeated and clustered eigenvalues without panic" {
  let repeated = eigen_deflation_diagonal([1.0, 1.0, 1.0, 1.0])
  let repeated_reports = match
    @solvers.lanczos_eigen_with_options(
      repeated,
      4,
      10,
      1.0e-8,
      @solvers.LanczosOptions::default(),
    ) {
    Ok(value) => value
    Err(_) => fail("repeated eigenvalue Lanczos run failed")
  }
  assert_eq(repeated_reports.length(), 4)
  for report in repeated_reports {
    assert_true(report.converged)
    assert_true(report.residual_norm < 1.0e-7)
    assert_true((report.eigenvalue - 1.0).abs() < 1.0e-8)
    assert_true(
      eigen_deflation_residual_norm(
        repeated,
        report.eigenvalue,
        report.eigenvector,
      ) <
      1.0e-7,
    )
  }
  for first = 0; first < repeated_reports.length(); first = first + 1 {
    for second = first + 1
        second < repeated_reports.length()
        second = second + 1 {
      let overlap = eigen_deflation_dot(
        repeated_reports[first].eigenvector,
        repeated_reports[second].eigenvector,
      ).abs()
      assert_true(overlap < 1.0e-6)
    }
  }
  let repeated_pairs = @solvers.lanczos_eigen(repeated, 4, 10, 1.0e-8).unwrap()
  assert_eq(repeated_pairs.length(), 4)

  let clustered = eigen_deflation_diagonal([2.0, 2.000001, 2.000002, 2.000003])
  let clustered_reports = match
    @solvers.lanczos_eigen_with_options(
      clustered,
      3,
      10,
      1.0e-7,
      @solvers.LanczosOptions::default(),
    ) {
    Ok(value) => value
    Err(_) => fail("clustered eigenvalue Lanczos run failed")
  }
  assert_eq(clustered_reports.length(), 3)
  for report in clustered_reports {
    assert_true(report.converged)
    assert_true(report.residual_norm < 1.0e-6)
    assert_true(
      eigen_deflation_residual_norm(
        clustered,
        report.eigenvalue,
        report.eigenvector,
      ) <
      1.0e-6,
    )
  }
}

///|
test "Lanczos seed is configurable and reproducible" {
  let matrix = eigen_deflation_diagonal([1.0, 1.0, 1.0, 1.0])
  let first = @solvers.lanczos_eigen_with_options(
    matrix,
    4,
    10,
    1.0e-8,
    @solvers.LanczosOptions::new(12345, true),
  ).unwrap()
  let second = @solvers.lanczos_eigen_with_options(
    matrix,
    4,
    10,
    1.0e-8,
    @solvers.LanczosOptions::new(12345, true),
  ).unwrap()
  assert_eq(first.length(), 4)
  assert_eq(second.length(), 4)
  for index = 0; index < 4; index = index + 1 {
    assert_true(first[index].converged)
    assert_true(second[index].converged)
    assert_true(
      eigen_deflation_max_abs_error(
        first[index].eigenvector,
        second[index].eigenvector,
      ) <
      1.0e-12,
    )
    assert_true(
      (first[index].eigenvalue - second[index].eigenvalue).abs() < 1.0e-12,
    )
  }
  let other = @solvers.lanczos_eigen_with_options(
    matrix,
    4,
    10,
    1.0e-8,
    @solvers.LanczosOptions::new(67890, true),
  ).unwrap()
  let mut differed = false
  for index = 0; index < 4; index = index + 1 {
    assert_true(other[index].converged)
    if eigen_deflation_max_abs_error(
        first[index].eigenvector,
        other[index].eigenvector,
      ) >
      1.0e-6 {
      differed = true
    }
  }
  assert_true(differed)
}

///|
test "Lanczos deflation matches no-deflation without duplicate pairs" {
  let matrix = eigen_deflation_tridiagonal(5)
  let deflated = @solvers.lanczos_eigen_with_options(
    matrix,
    3,
    20,
    1.0e-8,
    @solvers.LanczosOptions::new(0, true),
  ).unwrap()
  let baseline = @solvers.lanczos_eigen_with_options(
    matrix,
    3,
    20,
    1.0e-8,
    @solvers.LanczosOptions::new(0, false),
  ).unwrap()
  assert_eq(deflated.length(), 3)
  assert_eq(baseline.length(), 3)
  for index = 0; index < 3; index = index + 1 {
    assert_true(deflated[index].converged)
    assert_true(baseline[index].converged)
    assert_true(
      (deflated[index].eigenvalue - baseline[index].eigenvalue).abs() < 1.0e-6,
    )
    assert_true(deflated[index].residual_norm < 1.0e-6)
    assert_true(baseline[index].residual_norm < 1.0e-6)
    assert_true(
      eigen_deflation_residual_norm(
        matrix,
        deflated[index].eigenvalue,
        deflated[index].eigenvector,
      ) <
      1.0e-6,
    )
  }
  for first = 0; first < 3; first = first + 1 {
    for second = first + 1; second < 3; second = second + 1 {
      let overlap = eigen_deflation_dot(
        deflated[first].eigenvector,
        deflated[second].eigenvector,
      ).abs()
      let same_value = (deflated[first].eigenvalue - deflated[second].eigenvalue).abs() <
        1.0e-6
      assert_true(overlap < 1.0e-6)
      assert_true(!(same_value && overlap > 0.99))
    }
  }
  let legacy = @solvers.lanczos_eigen(matrix, 3, 20, 1.0e-8).unwrap()
  assert_eq(legacy.length(), 3)
  for index = 0; index < 3; index = index + 1 {
    assert_true((legacy[index].0 - deflated[index].eigenvalue).abs() < 1.0e-6)
  }
}

///|
test "Arnoldi reports explicit residuals for real and complex spectra" {
  let real_matrix = @core.from_dense(
    [[1.5, 0.5, -0.5], [-0.5, 2.5, 0.5], [-1.0, 1.0, 2.0]],
    0.0,
  )
  let real_reports = @solvers.arnoldi_eigen_with_residuals(
    real_matrix, 3, 12, 1.0e-8,
  ).unwrap()
  assert_eq(real_reports.length(), 3)
  let expected_real = [3.0, 2.0, 1.0]
  for index = 0; index < 3; index = index + 1 {
    assert_true(real_reports[index].converged)
    assert_true(real_reports[index].residual_norm < 1.0e-7)
    assert_true(
      (real_reports[index].value.real - expected_real[index]).abs() < 1.0e-6,
    )
    assert_true(real_reports[index].value.imag.abs() < 1.0e-6)
  }
  assert_eq(
    @solvers.arnoldi_eigen(real_matrix, 3, 12, 1.0e-8).unwrap().length(),
    3,
  )

  let complex_matrix = @core.from_dense([[0.0, -1.0], [1.0, 0.0]], 0.0)
  let complex_reports = @solvers.arnoldi_eigen_with_residuals(
    complex_matrix, 2, 8, 1.0e-8,
  ).unwrap()
  assert_eq(complex_reports.length(), 2)
  for report in complex_reports {
    assert_true(report.converged)
    assert_true(report.residual_norm < 1.0e-7)
    assert_true(report.value.real.abs() < 1.0e-6)
    assert_true((report.value.imag.abs() - 1.0).abs() < 1.0e-6)
  }

  let mixed_matrix = @core.from_dense(
    [[0.0, -1.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.0, 2.0]],
    0.0,
  )
  let mixed_reports = @solvers.arnoldi_eigen_with_residuals(
    mixed_matrix, 3, 15, 1.0e-8,
  ).unwrap()
  assert_eq(mixed_reports.length(), 3)
  for report in mixed_reports {
    assert_true(report.converged)
    assert_true(report.residual_norm < 1.0e-7)
  }
}

///|
test "Arnoldi reports non-convergence when max_iter limits the basis" {
  let matrix = eigen_deflation_diagonal([5.0, 4.0, 3.0, 2.0, 1.0])
  let reports = @solvers.arnoldi_eigen_with_residuals(matrix, 1, 2, 1.0e-12).unwrap()
  assert_eq(reports.length(), 1)
  assert_true(!reports[0].converged)
  assert_true(reports[0].residual_norm > 1.0e-10)
  match @solvers.arnoldi_eigen(matrix, 1, 2, 1.0e-12) {
    Err(@core.SparseError::NotConverged) => ()
    Err(_) => fail("unexpected Arnoldi error for truncated basis")
    Ok(_) => fail("truncated Arnoldi basis reported convergence")
  }
  match @solvers.arnoldi_eigen_with_residuals(matrix, 3, 2, 1.0e-8) {
    Err(@core.SparseError::NotConverged) => ()
    Err(_) => fail("unexpected error when max_iter is smaller than k")
    Ok(_) => fail("Arnoldi accepted max_iter smaller than k")
  }
}

///|
test "Lanczos deflation converges across multiple Krylov cycles" {
  let matrix = eigen_deflation_diagonal([1000.0, 100.0, 10.0, 1.0, 0.1, 0.01])
  let reports = @solvers.lanczos_eigen_with_options(
    matrix,
    3,
    4,
    1.0e-6,
    @solvers.LanczosOptions::new(0, true),
  ).unwrap()
  assert_eq(reports.length(), 3)
  let expected = [1000.0, 100.0, 10.0]
  for index = 0; index < 3; index = index + 1 {
    assert_true(reports[index].converged)
    assert_true(reports[index].residual_norm <= 1.0e-3 + 1.0e-12)
    assert_true((reports[index].eigenvalue - expected[index]).abs() < 1.0e-2)
    assert_true(
      eigen_deflation_residual_norm(
        matrix,
        reports[index].eigenvalue,
        reports[index].eigenvector,
      ) <
      1.0e-2,
    )
  }
  for first = 0; first < 3; first = first + 1 {
    for second = first + 1; second < 3; second = second + 1 {
      let overlap = eigen_deflation_dot(
        reports[first].eigenvector,
        reports[second].eigenvector,
      ).abs()
      assert_true(overlap < 1.0e-6)
    }
  }
  let legacy = @solvers.lanczos_eigen(matrix, 3, 4, 1.0e-6).unwrap()
  assert_eq(legacy.length(), 3)
}
