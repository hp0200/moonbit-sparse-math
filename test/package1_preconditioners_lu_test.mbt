///|
fn p2_assert_close(
  actual : Array[Double],
  expected : Array[Double],
  tolerance : Double,
  label : String,
) -> Unit raise {
  assert_eq(actual.length(), expected.length())
  for i = 0; i < actual.length(); i = i + 1 {
    if !((actual[i] - expected[i]).abs() <= tolerance) {
      fail(label + ": vector mismatch")
    }
  }
}

///|
fn p2_residual(
  matrix : @core.SparseMatrix[Double],
  b : Array[Double],
  x : Array[Double],
) -> Double {
  let ax = @core.spmv(matrix, x).unwrap()
  let mut squared = 0.0
  for i = 0; i < b.length(); i = i + 1 {
    let difference = b[i] - ax[i]
    squared = squared + difference * difference
  }
  squared.sqrt()
}

///|
fn p2_transpose_residual(
  matrix : @core.SparseMatrix[Double],
  b : Array[Double],
  x : Array[Double],
) -> Double {
  let atx = @core.transpose_mul(matrix, x).unwrap()
  let mut squared = 0.0
  for i = 0; i < b.length(); i = i + 1 {
    let difference = b[i] - atx[i]
    squared = squared + difference * difference
  }
  squared.sqrt()
}

///|
test "package1 ILUT factorizes with fill, applies exactly and validates parameters" {
  let matrix = @core.from_dense(
    [[4.0, 1.0, 1.0], [1.0, 4.0, 0.0], [1.0, 0.0, 4.0]],
    0.0,
  )
  let expected : Array[Double] = [1.0, 2.0, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let ilut = match @solvers.ILUTPreconditioner::from_matrix(matrix, 2, 0.0) {
    Ok(value) => value
    Err(_) => fail("ILUT(2, 0) construction failed")
  }
  assert_true(ilut.factor_nnz() > 7)
  assert_eq(ilut.factor_nnz(), 9)
  let applied = @solvers.Preconditioner::apply(ilut, b)
  p2_assert_close(applied, expected, 1.0e-10, "ILUT exact apply")
  assert_eq(@solvers.preconditioner_name(ilut), "ILUT")
  assert_eq(ilut.size(), 3)
  assert_eq(ilut.fill_limit(), 2)
  assert_eq(ilut.drop_tolerance(), 0.0)
  let dropped = match @solvers.ILUTPreconditioner::from_matrix(matrix, 2, 0.9) {
    Ok(value) => value
    Err(_) => fail("ILUT(2, 0.9) construction failed")
  }
  assert_true(dropped.factor_nnz() < ilut.factor_nnz())
  let mismatched = @solvers.Preconditioner::apply(ilut, [1.0, 2.0])
  assert_eq(mismatched.length(), 0)
  match @solvers.ILUTPreconditioner::from_matrix(matrix, -1, 0.0) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("ILUT negative p should fail")
  }
  match @solvers.ILUTPreconditioner::from_matrix(matrix, 2, -0.1) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("ILUT negative tau should fail")
  }
  match @solvers.ILUTPreconditioner::from_matrix(matrix, 2, 1.5) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("ILUT tau > 1 should fail")
  }
  match @solvers.ILUTPreconditioner::from_matrix(matrix, 2, 0.0 / 0.0) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("ILUT non-finite tau should fail")
  }
  let zero_pivot = @core.from_dense([[0.0, 1.0], [1.0, 0.0]], 0.0)
  match @solvers.ILUTPreconditioner::from_matrix(zero_pivot, 1, 0.0) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("ILUT zero pivot should fail")
  }
  let non_finite = @core.from_dense([[4.0, 0.0 / 0.0], [1.0, 3.0]], 0.0)
  match @solvers.ILUTPreconditioner::from_matrix(non_finite, 1, 0.0) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("ILUT non-finite matrix should fail")
  }
  let rectangular = @core.from_dense([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], 0.0)
  match @solvers.ILUTPreconditioner::from_matrix(rectangular, 1, 0.0) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("ILUT rectangular should fail")
  }
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0, 3.0],
    col_indices: [0, 1],
    row_ptr: [0, 2, 3],
    cols: 2,
  }
  match @solvers.ILUTPreconditioner::from_matrix(malformed, 1, 0.0) {
    Err(_) => ()
    Ok(_) => fail("ILUT malformed CSR should fail")
  }
}

///|
test "package1 ILUT fixed-seed random and FGMRES report integration" {
  let dense : Array[Array[Double]] = []
  let mut state = 41
  for row = 0; row < 6; row = row + 1 {
    let values = Array::make(6, 0.0)
    let mut off = 0.0
    for col = 0; col < 6; col = col + 1 {
      if row != col {
        state = (state * 1103 + 12345) % 32768
        let value = (state % 5 - 2).to_double() / 8.0
        values[col] = value
        off = off + value.abs()
      }
    }
    values[row] = off + 2.5
    dense.push(values)
  }
  let matrix = @core.from_dense(dense, 0.0)
  let expected : Array[Double] = [1.0, -1.0, 2.0, 0.5, -0.5, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let ilut = match @solvers.ILUTPreconditioner::from_matrix(matrix, 3, 1.0e-4) {
    Ok(value) => value
    Err(_) => fail("random ILUT factorization failed")
  }
  let applied = @solvers.Preconditioner::apply(ilut, b)
  assert_eq(applied.length(), 6)
  for value in applied {
    assert_true(!value.is_nan() && !value.is_inf())
  }
  let report = @solvers.fgmres_solve_with_report_preconditioned(
    matrix, b, 4, 1.0e-10, 100, ilut,
  )
  assert_eq(report.method_used, "FGMRES(m)")
  assert_eq(report.preconditioner_name, "ILUT")
  assert_true(report.converged)
  p2_assert_close(report.solution, expected, 1.0e-5, "ILUT FGMRES report")
}

///|
test "package1 BlockJacobi solves blocks directly and validates block size" {
  let matrix = @core.from_dense(
    [
      [4.0, 1.0, 5.0, 0.0],
      [1.0, 3.0, 0.0, 6.0],
      [7.0, 2.0, 5.0, 1.0],
      [0.0, 3.0, 1.0, 4.0],
    ],
    0.0,
  )
  let block = match @solvers.BlockJacobiPreconditioner::from_matrix(matrix, 2) {
    Ok(value) => value
    Err(_) => fail("BlockJacobi construction failed")
  }
  assert_eq(@solvers.preconditioner_name(block), "BlockJacobi")
  assert_eq(block.size(), 4)
  assert_eq(block.block_size(), 2)
  let b : Array[Double] = [6.0, 7.0, 12.0, 9.0]
  let expected : Array[Double] = [1.0, 2.0, 39.0 / 19.0, 33.0 / 19.0]
  let applied = @solvers.Preconditioner::apply(block, b)
  p2_assert_close(applied, expected, 1.0e-12, "BlockJacobi block solve")
  let diagonal = match
    @solvers.BlockJacobiPreconditioner::from_matrix(matrix, 1) {
    Ok(value) => value
    Err(_) => fail("BlockJacobi size 1 failed")
  }
  let diag_applied = @solvers.Preconditioner::apply(diagonal, b)
  assert_true((applied[2] - diag_applied[2]).abs() > 1.0e-6)
  let wrong = @solvers.Preconditioner::apply(block, [1.0, 2.0])
  assert_eq(wrong.length(), 0)
  match @solvers.BlockJacobiPreconditioner::from_matrix(matrix, 0) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("BlockJacobi block_size=0 should fail")
  }
  match @solvers.BlockJacobiPreconditioner::from_matrix(matrix, -1) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("BlockJacobi negative block_size should fail")
  }
  match @solvers.BlockJacobiPreconditioner::from_matrix(matrix, 5) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("BlockJacobi block_size > n should fail")
  }
  let singular_block = @core.from_dense(
    [
      [1.0, 1.0, 0.0, 0.0],
      [1.0, 1.0, 0.0, 0.0],
      [0.0, 0.0, 2.0, 0.0],
      [0.0, 0.0, 0.0, 2.0],
    ],
    0.0,
  )
  match @solvers.BlockJacobiPreconditioner::from_matrix(singular_block, 2) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("BlockJacobi singular block should fail")
  }
  let rectangular = @core.from_dense([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], 0.0)
  match @solvers.BlockJacobiPreconditioner::from_matrix(rectangular, 1) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("BlockJacobi rectangular should fail")
  }
  let non_finite = @core.from_dense([[1.0, 0.0 / 0.0], [0.0, 2.0]], 0.0)
  match @solvers.BlockJacobiPreconditioner::from_matrix(non_finite, 1) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("BlockJacobi non-finite should fail")
  }
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [0],
    row_ptr: [0, 2],
    cols: 1,
  }
  match @solvers.BlockJacobiPreconditioner::from_matrix(malformed, 1) {
    Err(_) => ()
    Ok(_) => fail("BlockJacobi malformed CSR should fail")
  }
}

///|
test "package1 BlockJacobi fixed-seed random and PCG report integration" {
  let dense : Array[Array[Double]] = []
  let mut state = 57
  for row = 0; row < 8; row = row + 1 {
    let values = Array::make(8, 0.0)
    let mut off = 0.0
    for col = 0; col < 8; col = col + 1 {
      if row != col && (row / 2 == col / 2 || true) {
        state = (state * 1103 + 12345) % 32768
        let magnitude = (state % 4 + 1).to_double() / 20.0
        let value = if (row + col) % 2 == 0 { magnitude } else { -magnitude }
        values[col] = value
        off = off + value.abs()
      }
    }
    values[row] = off + 2.0
    dense.push(values)
  }
  for row = 0; row < 8; row = row + 1 {
    for col = row + 1; col < 8; col = col + 1 {
      let average = 0.5 * (dense[row][col] + dense[col][row])
      dense[row][col] = average
      dense[col][row] = average
    }
  }
  let matrix = @core.from_dense(dense, 0.0)
  let expected : Array[Double] = [1.0, 2.0, 3.0, 4.0, 1.0, 2.0, 3.0, 4.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let block = match @solvers.BlockJacobiPreconditioner::from_matrix(matrix, 2) {
    Ok(value) => value
    Err(_) => fail("random BlockJacobi failed")
  }
  let applied = @solvers.Preconditioner::apply(block, b)
  assert_eq(applied.length(), 8)
  for value in applied {
    assert_true(!value.is_nan() && !value.is_inf())
  }
  let report = @solvers.pcg_solve_with_report(matrix, b, 1.0e-8, 100, block)
  assert_eq(report.method_used, "PCG")
  assert_eq(report.preconditioner_name, "BlockJacobi")
  assert_true(report.converged)
}

///|
test "package1 Polynomial preconditioner applies Neumann polynomial" {
  let matrix = @core.from_dense([[2.0, 1.0], [1.0, 2.0]], 0.0)
  let polynomial = match
    @solvers.PolynomialPreconditioner::from_matrix_with_scale(matrix, 2, 0.25) {
    Ok(value) => value
    Err(_) => fail("Polynomial construction failed")
  }
  assert_eq(@solvers.preconditioner_name(polynomial), "Polynomial")
  assert_eq(polynomial.size(), 2)
  assert_eq(polynomial.degree(), 2)
  assert_true((polynomial.omega() - 0.25).abs() <= 1.0e-15)
  let applied = @solvers.Preconditioner::apply(polynomial, [1.0, 0.0])
  let expected : Array[Double] = [0.453125, -0.125]
  p2_assert_close(applied, expected, 1.0e-12, "Polynomial hand")
  let default_poly = match
    @solvers.PolynomialPreconditioner::from_matrix(matrix, 2) {
    Ok(value) => value
    Err(_) => fail("Polynomial default construction failed")
  }
  assert_true((default_poly.omega() - 1.0 / 3.0).abs() <= 1.0e-12)
  let default_applied = @solvers.Preconditioner::apply(default_poly, [1.0, 0.0])
  assert_true(default_applied[1].abs() > 1.0e-12)
  let wrong = @solvers.Preconditioner::apply(polynomial, [1.0])
  assert_eq(wrong.length(), 0)
  match @solvers.PolynomialPreconditioner::from_matrix(matrix, 0) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("Polynomial degree 0 should fail")
  }
  match @solvers.PolynomialPreconditioner::from_matrix(matrix, -1) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("Polynomial negative degree should fail")
  }
  match
    @solvers.PolynomialPreconditioner::from_matrix_with_scale(matrix, 2, 0.0) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("Polynomial omega=0 should fail")
  }
  match
    @solvers.PolynomialPreconditioner::from_matrix_with_scale(
      matrix,
      2,
      0.0 / 0.0,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("Polynomial non-finite omega should fail")
  }
  let zero = @core.from_dense([[0.0, 0.0], [0.0, 0.0]], 0.0)
  match @solvers.PolynomialPreconditioner::from_matrix(zero, 2) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("Polynomial zero matrix should fail")
  }
  let rectangular = @core.from_dense([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], 0.0)
  match @solvers.PolynomialPreconditioner::from_matrix(rectangular, 2) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("Polynomial rectangular should fail")
  }
  let non_finite = @core.from_dense([[1.0, 0.0 / 0.0], [0.0, 2.0]], 0.0)
  match @solvers.PolynomialPreconditioner::from_matrix(non_finite, 2) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("Polynomial non-finite matrix should fail")
  }
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [0],
    row_ptr: [0, 2],
    cols: 1,
  }
  match @solvers.PolynomialPreconditioner::from_matrix(malformed, 2) {
    Err(_) => ()
    Ok(_) => fail("Polynomial malformed CSR should fail")
  }
}

///|
test "package1 Polynomial fixed-seed random and FGMRES report integration" {
  let dense : Array[Array[Double]] = []
  let mut state = 73
  for row = 0; row < 6; row = row + 1 {
    let values = Array::make(6, 0.0)
    let mut off = 0.0
    for col = 0; col < 6; col = col + 1 {
      if row != col {
        state = (state * 1103 + 12345) % 32768
        let value = (state % 5 - 2).to_double() / 10.0
        values[col] = value
        off = off + value.abs()
      }
    }
    values[row] = off + 2.5
    dense.push(values)
  }
  let matrix = @core.from_dense(dense, 0.0)
  let expected : Array[Double] = [1.0, -1.0, 2.0, 0.5, -0.5, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let polynomial = match
    @solvers.PolynomialPreconditioner::from_matrix(matrix, 3) {
    Ok(value) => value
    Err(_) => fail("random Polynomial failed")
  }
  let applied = @solvers.Preconditioner::apply(polynomial, b)
  assert_eq(applied.length(), 6)
  for value in applied {
    assert_true(!value.is_nan() && !value.is_inf())
  }
  let report = @solvers.fgmres_solve_with_report_preconditioned(
    matrix, b, 4, 1.0e-8, 150, polynomial,
  )
  assert_eq(report.method_used, "FGMRES(m)")
  assert_eq(report.preconditioner_name, "Polynomial")
  assert_true(report.converged)
  p2_assert_close(report.solution, expected, 1.0e-5, "Polynomial FGMRES report")
}

///|
test "package1 sparse LU hand, partial pivoting, transpose and multiple RHS" {
  let matrix = @core.from_dense(
    [[0.0, 2.0, 1.0], [1.0, 0.0, 3.0], [4.0, 5.0, 6.0]],
    0.0,
  )
  let expected : Array[Double] = [1.0, -2.0, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let factors = match @solvers.sparse_lu_factor(matrix) {
    Ok(value) => value
    Err(_) => fail("sparse LU factorization failed on pivoting matrix")
  }
  assert_eq(factors.size(), 3)
  assert_eq(factors.pivot_order().length(), 3)
  let solution = match factors.solve(b) {
    Ok(value) => value
    Err(_) => fail("sparse LU solve failed")
  }
  p2_assert_close(solution, expected, 1.0e-10, "sparse LU hand")
  let direct = match @solvers.sparse_lu_solve(matrix, b) {
    Ok(value) => value
    Err(_) => fail("sparse_lu_solve failed")
  }
  p2_assert_close(direct, expected, 1.0e-10, "sparse_lu_solve hand")
  let checked = match @solvers.sparse_lu_solve_checked(matrix, b) {
    Ok(value) => value
    Err(_) => fail("sparse_lu_solve_checked failed")
  }
  p2_assert_close(checked, expected, 1.0e-10, "sparse_lu_solve_checked")
  let transpose_expected : Array[Double] = [2.0, -1.0, 0.5]
  let transpose_b = @core.transpose_mul(matrix, transpose_expected).unwrap()
  let transpose_solution = match factors.solve_transpose(transpose_b) {
    Ok(value) => value
    Err(_) => fail("sparse LU transpose solve failed")
  }
  p2_assert_close(
    transpose_solution, transpose_expected, 1.0e-10, "sparse LU transpose",
  )
  assert_true(
    p2_transpose_residual(matrix, transpose_b, transpose_solution) <= 1.0e-9,
  )
  let direct_t = match @solvers.sparse_lu_solve_transpose(matrix, transpose_b) {
    Ok(value) => value
    Err(_) => fail("sparse_lu_solve_transpose failed")
  }
  p2_assert_close(
    direct_t, transpose_expected, 1.0e-10, "sparse_lu_solve_transpose",
  )
  let rhs : Array[Array[Double]] = [b, [1.0, 2.0, 3.0], [0.0, 0.0, 0.0]]
  let many = match factors.solve_many(rhs) {
    Ok(value) => value
    Err(_) => fail("sparse LU solve_many failed")
  }
  assert_eq(many.length(), 3)
  p2_assert_close(many[0], expected, 1.0e-10, "sparse LU many 0")
  let x1 = match factors.solve(rhs[1]) {
    Ok(value) => value
    Err(_) => fail("sparse LU rhs1 failed")
  }
  p2_assert_close(many[1], x1, 1.0e-12, "sparse LU many 1")
  assert_eq(many[2], [0.0, 0.0, 0.0])
  let many_direct = match @solvers.sparse_lu_solve_many(matrix, rhs) {
    Ok(value) => value
    Err(_) => fail("sparse_lu_solve_many failed")
  }
  p2_assert_close(many_direct[0], expected, 1.0e-10, "sparse_lu_solve_many")
  let many_checked = match @solvers.sparse_lu_solve_many_checked(matrix, rhs) {
    Ok(value) => value
    Err(_) => fail("sparse_lu_solve_many_checked failed")
  }
  p2_assert_close(many_checked[1], x1, 1.0e-12, "sparse_lu_solve_many_checked")
}

///|
test "package1 sparse LU refinement and sparse structure on large tridiagonal" {
  let matrix = @core.from_dense(
    [[0.0, 2.0, 1.0], [1.0, 0.0, 3.0], [4.0, 5.0, 6.0]],
    0.0,
  )
  let expected : Array[Double] = [1.0, -2.0, 3.0]
  let b = @core.spmv(matrix, expected).unwrap()
  let factors = @solvers.sparse_lu_factor(matrix).unwrap()
  let initial : Array[Double] = [0.0, 0.0, 0.0]
  let (refined, steps) = match
    @solvers.sparse_lu_refine(factors, matrix, b, initial, 5, 1.0e-12) {
    Ok(value) => value
    Err(_) => fail("sparse LU refinement failed")
  }
  assert_true(steps >= 1)
  p2_assert_close(refined, expected, 1.0e-10, "sparse LU refinement")
  assert_true(p2_residual(matrix, b, refined) <= 1.0e-9)
  let (exact_refined, exact_steps) = match
    @solvers.sparse_lu_refine(factors, matrix, b, expected, 5, 1.0e-12) {
    Ok(value) => value
    Err(_) => fail("sparse LU exact refinement failed")
  }
  assert_eq(exact_steps, 0)
  p2_assert_close(
    exact_refined, expected, 1.0e-12, "sparse LU exact refinement",
  )
  let refined_direct = match
    @solvers.sparse_lu_solve_refined(matrix, b, 5, 1.0e-12) {
    Ok(value) => value
    Err(_) => fail("sparse_lu_solve_refined failed")
  }
  p2_assert_close(refined_direct, expected, 1.0e-10, "sparse_lu_solve_refined")
  match @solvers.sparse_lu_refine(factors, matrix, b, initial, 0, 1.0e-12) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("refine max_iter=0 should fail")
  }
  match @solvers.sparse_lu_refine(factors, matrix, b, initial, 5, 0.0) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("refine tol=0 should fail")
  }
  match @solvers.sparse_lu_refine(factors, matrix, b, [1.0], 5, 1.0e-12) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("refine x length mismatch should fail")
  }
  match
    @solvers.sparse_lu_refine(
      factors,
      matrix,
      b,
      [0.0, 0.0 / 0.0, 0.0],
      5,
      1.0e-12,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("refine non-finite x0 should fail")
  }
  // Sparse structure check: tridiagonal factors must remain linear in n.
  let size = 200
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr = Array::make(size + 1, 0)
  for row = 0; row < size; row = row + 1 {
    if row > 0 {
      values.push(-1.0)
      col_indices.push(row - 1)
    }
    values.push(4.0)
    col_indices.push(row)
    if row + 1 < size {
      values.push(-1.0)
      col_indices.push(row + 1)
    }
    row_ptr[row + 1] = values.length()
  }
  let tri : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values,
    col_indices,
    row_ptr,
    cols: size,
  }
  let tri_factors = match @solvers.sparse_lu_factor(tri) {
    Ok(value) => value
    Err(_) => fail("tridiagonal sparse LU failed")
  }
  let nnz = tri_factors.lower_nnz() + tri_factors.upper_nnz()
  assert_true(nnz < 2000)
  let rhs = Array::make(size, 1.0)
  let tri_x = match tri_factors.solve(rhs) {
    Ok(value) => value
    Err(_) => fail("tridiagonal solve failed")
  }
  assert_true(p2_residual(tri, rhs, tri_x) <= 1.0e-9)
}

///|
test "package1 sparse LU fixed-seed random and edge/error cases" {
  let dense : Array[Array[Double]] = []
  let mut state = 101
  for row = 0; row < 8; row = row + 1 {
    let values = Array::make(8, 0.0)
    let mut off = 0.0
    for col = 0; col < 8; col = col + 1 {
      if row != col {
        state = (state * 1103 + 12345) % 32768
        let value = (state % 7 - 3).to_double() / 6.0
        values[col] = value
        off = off + value.abs()
      }
    }
    values[row] = off + 2.0
    dense.push(values)
  }
  let matrix = @core.from_dense(dense, 0.0)
  let expected : Array[Double] = [1.0, -1.0, 2.0, 0.5, -0.5, 3.0, -2.0, 1.5]
  let b = @core.spmv(matrix, expected).unwrap()
  let solution = match @solvers.sparse_lu_solve(matrix, b) {
    Ok(value) => value
    Err(_) => fail("random sparse LU solve failed")
  }
  p2_assert_close(solution, expected, 1.0e-9, "random sparse LU")
  let transpose_expected : Array[Double] = [
    0.5, 1.0, -1.5, 2.0, -2.0, 0.25, 3.0, -0.5,
  ]
  let transpose_b = @core.transpose_mul(matrix, transpose_expected).unwrap()
  let transpose_solution = match
    @solvers.sparse_lu_solve_transpose(matrix, transpose_b) {
    Ok(value) => value
    Err(_) => fail("random sparse LU transpose failed")
  }
  p2_assert_close(
    transpose_solution, transpose_expected, 1.0e-9, "random sparse LU transpose",
  )
  assert_true(
    p2_transpose_residual(matrix, transpose_b, transpose_solution) <= 1.0e-8,
  )
  assert_true(p2_residual(matrix, b, solution) <= 1.0e-8)
  let empty_dense : Array[Array[Double]] = []
  let empty = @core.from_dense(empty_dense, 0.0)
  let empty_factors = match @solvers.sparse_lu_factor(empty) {
    Ok(value) => value
    Err(_) => fail("sparse LU empty factor failed")
  }
  assert_eq(empty_factors.size(), 0)
  assert_eq(@solvers.sparse_lu_solve(empty, []).unwrap(), [])
  assert_eq(@solvers.sparse_lu_solve_transpose(empty, []).unwrap(), [])
  let wide = @core.from_dense([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], 0.0)
  match @solvers.sparse_lu_factor(wide) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("sparse LU rectangular should fail")
  }
  let zero_matrix = @core.from_dense([[0.0, 0.0], [0.0, 0.0]], 0.0)
  match @solvers.sparse_lu_factor(zero_matrix) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("sparse LU zero matrix should fail")
  }
  let singular = @core.from_dense([[1.0, 1.0], [1.0, 1.0]], 0.0)
  match @solvers.sparse_lu_factor(singular) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("sparse LU singular matrix should fail")
  }
  let non_finite = @core.from_dense([[1.0, 0.0 / 0.0], [2.0, 3.0]], 0.0)
  match @solvers.sparse_lu_factor(non_finite) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("sparse LU non-finite matrix should fail")
  }
  let bad : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0, 1],
    row_ptr: [0, 1, 3],
    cols: 2,
  }
  match @solvers.sparse_lu_factor(bad) {
    Err(_) => ()
    Ok(_) => fail("sparse LU malformed CSR should fail")
  }
  let factors = @solvers.sparse_lu_factor(matrix).unwrap()
  match factors.solve([1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("sparse LU solve rhs mismatch should fail")
  }
  match factors.solve([1.0, 0.0 / 0.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("sparse LU solve non-finite rhs should fail")
  }
  match factors.solve_transpose([1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("sparse LU transpose rhs mismatch should fail")
  }
  let aliased = @solvers.sparse_lu_factor_checked(matrix).unwrap()
  assert_eq(aliased.size(), 8)
  let transposed_alias = @solvers.sparse_lu_solve_transpose_checked(
    matrix, transpose_b,
  ).unwrap()
  p2_assert_close(
    transposed_alias, transpose_expected, 1.0e-9, "sparse_lu_solve_transpose_checked",
  )
}

///|
test "package1 preconditioners handle empty matrices" {
  let dense : Array[Array[Double]] = []
  let empty = @core.from_dense(dense, 0.0)
  let ilut = match @solvers.ILUTPreconditioner::from_matrix(empty, 1, 0.0) {
    Ok(value) => value
    Err(_) => fail("empty ILUT failed")
  }
  assert_eq(ilut.size(), 0)
  assert_eq(@solvers.Preconditioner::apply(ilut, []), [])
  let block = match @solvers.BlockJacobiPreconditioner::from_matrix(empty, 1) {
    Ok(value) => value
    Err(_) => fail("empty BlockJacobi failed")
  }
  assert_eq(block.size(), 0)
  assert_eq(@solvers.Preconditioner::apply(block, []), [])
  let polynomial = match
    @solvers.PolynomialPreconditioner::from_matrix(empty, 2) {
    Ok(value) => value
    Err(_) => fail("empty Polynomial failed")
  }
  assert_eq(polynomial.size(), 0)
  assert_eq(@solvers.Preconditioner::apply(polynomial, []), [])
}
