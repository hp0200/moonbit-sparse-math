///|
fn a3_tridiag_csr(
  n : Int32,
  diag : Double,
  lower : Double,
  upper : Double,
) -> @core.SparseMatrix[Double] {
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  for row = 0; row < n; row = row + 1 {
    if row > 0 {
      values.push(lower)
      col_indices.push(row - 1)
    }
    values.push(diag)
    col_indices.push(row)
    if row + 1 < n {
      values.push(upper)
      col_indices.push(row + 1)
    }
    row_ptr.push(values.length())
  }
  @core.SparseMatrix::{ values, col_indices, row_ptr, cols: n, }
}

///|
fn a3_dense_symmetric(
  n : Int32,
  diagonal : (Int32) -> Double,
  offdiag : Double,
) -> @core.SparseMatrix[Double] {
  let dense : Array[Array[Double]] = []
  for row = 0; row < n; row = row + 1 {
    let entries = Array::make(n, 0.0)
    for col = 0; col < n; col = col + 1 {
      if row == col {
        entries[col] = diagonal(row)
      } else {
        entries[col] = offdiag
      }
    }
    dense.push(entries)
  }
  @core.from_dense(dense, 0.0)
}

///|
fn a3_dense_nonsymmetric(
  n : Int32,
  diag : Double,
  offdiag : Double,
) -> @core.SparseMatrix[Double] {
  let dense : Array[Array[Double]] = []
  for row = 0; row < n; row = row + 1 {
    let entries = Array::make(n, 0.0)
    for col = 0; col < n; col = col + 1 {
      if row == col {
        entries[col] = diag
      } else {
        entries[col] = offdiag * (1.0 + 0.01 * (row + 1).to_double())
      }
    }
    dense.push(entries)
  }
  @core.from_dense(dense, 0.0)
}

///|
fn a3_residual_norm(
  a : @core.SparseMatrix[Double],
  x : Array[Double],
  b : Array[Double],
) -> Double raise {
  let ax = match @core.spmv(a, x) {
    Ok(value) => value
    Err(_) => fail("spmv failed in A3 residual check")
  }
  let mut sum = 0.0
  for index = 0; index < b.length(); index = index + 1 {
    let diff = b[index] - ax[index]
    sum = sum + diff * diff
  }
  sum.sqrt()
}

///|
fn a3_relative_error(
  actual : Array[Double],
  expected : Array[Double],
) -> Double {
  let mut maximum = 0.0
  for index = 0; index < actual.length(); index = index + 1 {
    let scale = if expected[index].abs() > 1.0 {
      expected[index].abs()
    } else {
      1.0
    }
    let error = (actual[index] - expected[index]).abs() / scale
    if error > maximum {
      maximum = error
    }
  }
  maximum
}

///|
fn a3_config(method_kind : @a1rt.SolverMethod) -> @a1rt.SolverPipelineConfig {
  @a1rt.SolverPipelineConfig::new(method_kind, 1.0e-10, 500, 16)
}

///|
test "A3 routing diagnostics selects every preconditioner kind explainably" {
  let config = @a1rt.AutoPreconditionerConfig::default()
  let small = a3_tridiag_csr(8, 4.0, -1.0, -1.0)
  let small_decision = match @a1rt.route_preconditioner(small, config) {
    Ok(value) => value
    Err(_) => fail("small route failed")
  }
  assert_eq(small_decision.kind, @a1rt.PreconditionerKind::Jacobi)
  assert_eq(small_decision.rule, "small_scale_fallback")
  assert_true(small_decision.reason.length() > 0)
  assert_true(small_decision.diagnostics.symmetric)
  assert_true(small_decision.diagnostics.diagonally_dominant)
  let spd_diag = a3_tridiag_csr(100, 4.0, -1.0, -1.0)
  let ssor_decision = match @a1rt.route_preconditioner(spd_diag, config) {
    Ok(value) => value
    Err(_) => fail("ssor route failed")
  }
  assert_eq(ssor_decision.kind, @a1rt.PreconditionerKind::SSOR)
  assert_eq(ssor_decision.rule, "spd_diagonally_dominant")
  assert_true(
    ssor_decision.diagnostics.spd_status ==
    @algebra.PositiveDefiniteStatus::PositiveDefinite,
  )
  let undecidable = a3_tridiag_csr(200, 2.2, -1.1, -1.1)
  let ic0_decision = match @a1rt.route_preconditioner(undecidable, config) {
    Ok(value) => value
    Err(_) => fail("ic0 route failed")
  }
  assert_eq(ic0_decision.kind, @a1rt.PreconditionerKind::IC0)
  assert_eq(ic0_decision.rule, "symmetric_undecidable_ic0")
  assert_true(ic0_decision.diagnostics.symmetric)
  assert_true(!ic0_decision.diagnostics.diagonally_dominant)
  let nonsym_tridiag = a3_tridiag_csr(120, 4.0, -0.5, -1.0)
  let ilu0_decision = match @a1rt.route_preconditioner(nonsym_tridiag, config) {
    Ok(value) => value
    Err(_) => fail("ilu0 route failed")
  }
  assert_eq(ilu0_decision.kind, @a1rt.PreconditionerKind::ILU0)
  assert_eq(ilu0_decision.rule, "nonsymmetric_medium_ilu0")
  assert_true(!ilu0_decision.diagnostics.symmetric)
  let dense_nonsym = a3_dense_nonsymmetric(24, 5.0, 0.2)
  let ilut_decision = match @a1rt.route_preconditioner(dense_nonsym, config) {
    Ok(value) => value
    Err(_) => fail("ilut route failed")
  }
  assert_eq(ilut_decision.kind, @a1rt.PreconditionerKind::ILUT)
  assert_eq(ilut_decision.rule, "nonsymmetric_dense_or_ill_conditioned_ilut")
  assert_true(ilut_decision.diagnostics.density > 0.05)
  let indefinite_dense = a3_dense_symmetric(
    20,
    row => if row % 2 == 0 { 4.0 } else { -4.0 },
    0.5,
  )
  let block_config = config.with_large_rows_threshold(16)
  let block_decision = match
    @a1rt.route_preconditioner(indefinite_dense, block_config) {
    Ok(value) => value
    Err(_) => fail("block route failed")
  }
  assert_eq(block_decision.kind, @a1rt.PreconditionerKind::BlockJacobi)
  assert_eq(block_decision.rule, "symmetric_indefinite_large_block_jacobi")
  let poly_tridiag = a3_tridiag_csr(100, 4.0, -0.5, -1.0)
  let poly_config = config.with_large_rows_threshold(16)
  let poly_decision = match
    @a1rt.route_preconditioner(poly_tridiag, poly_config) {
    Ok(value) => value
    Err(_) => fail("polynomial route failed")
  }
  assert_eq(poly_decision.kind, @a1rt.PreconditionerKind::Polynomial)
  assert_eq(poly_decision.rule, "nonsymmetric_large_diag_dominant_polynomial")
  let override_config = config.with_override_kind(
    @a1rt.PreconditionerKind::ILU0,
  )
  let override_decision = match
    @a1rt.route_preconditioner(small, override_config) {
    Ok(value) => value
    Err(_) => fail("override route failed")
  }
  assert_eq(override_decision.kind, @a1rt.PreconditionerKind::ILU0)
  assert_true(override_decision.override_used)
  assert_eq(override_decision.rule, "config_override")
  let bad = @core.from_dense([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], 0.0)
  match @a1rt.route_preconditioner(bad, config) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("rectangular route was accepted")
  }
  let nan_matrix : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 0.0 / 0.0],
    col_indices: [0, 1],
    row_ptr: [0, 1, 2],
    cols: 2,
  }
  match @a1rt.route_preconditioner(nan_matrix, config) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("non-finite route was accepted")
  }
}

///|
test "A3 pipeline solves with every Krylov method and portable consistency" {
  let a = a3_tridiag_csr(32, 4.0, -1.0, -1.0)
  let n = 32
  let b : Array[Double] = []
  for index = 0; index < n; index = index + 1 {
    b.push((index % 5).to_double() - 2.0)
  }
  let expected = match @solvers.cholesky_solve(a, b) {
    Ok(value) => value
    Err(_) => fail("reference cholesky solve failed")
  }
  let methods = [
    @a1rt.SolverMethod::Pcg,
    @a1rt.SolverMethod::Gmres,
    @a1rt.SolverMethod::Fgmres,
    @a1rt.SolverMethod::Bicgstab,
    @a1rt.SolverMethod::Tfqmr,
  ]
  let engine = @a1rt.SolverPipelineEngine::new()
  for method_kind in methods {
    let config = @a1rt.SolverPipelineConfig::new(method_kind, 1.0e-10, 500, 16)
    let report = engine.solve_with_report(a, b, config)
    assert_true(report.converged)
    assert_eq(report.failure_code, @a1rt.SolverFailureCode::Converged)
    assert_eq(report.failure_code_value, 0)
    assert_true(report.method_used.length() > 0)
    assert_true(report.backend.length() > 0)
    assert_true(report.preconditioner_rule.length() > 0)
    assert_true(report.preconditioner_reason.length() > 0)
    assert_eq(report.residual_history.length(), report.iterations + 1)
    assert_eq(
      report.iteration_history.length(),
      report.residual_history.length(),
    )
    assert_true(report.elapsed_ms >= 0.0)
    assert_true(report.iteration_allocations == 0L)
    assert_true(report.iteration_buffer_pool_allocations == 0L)
    assert_true(a3_relative_error(report.solution, expected) < 1.0e-6)
    let residual = a3_residual_norm(a, report.solution, b)
    let b_norm = @core.kernel_norm2(b)
    let threshold = 1.0e-10 * (if b_norm > 1.0 { b_norm } else { 1.0 })
    assert_true(residual <= threshold * 10.0 + 1.0e-12)
    let portable_config = @a1rt.SolverPipelineConfig::portable(
      method_kind, 1.0e-10, 500, 16,
    )
    let portable = engine.solve_with_report(a, b, portable_config)
    assert_true(portable.converged)
    assert_eq(portable.backend, "portable_scalar")
    assert_true(a3_relative_error(portable.solution, report.solution) < 1.0e-6)
    let ok_solution = match engine.solve(a, b, config) {
      Ok(value) => value
      Err(_) => fail("pipeline solve returned Err for converged problem")
    }
    assert_true(a3_relative_error(ok_solution, expected) < 1.0e-6)
  }
  let mismatch = engine.solve_with_report(
    a,
    [1.0, 2.0],
    a3_config(@a1rt.SolverMethod::Pcg),
  )
  assert_true(!mismatch.converged)
  assert_eq(mismatch.failure_code, @a1rt.SolverFailureCode::DimensionMismatch)
  assert_eq(mismatch.failure_code_value, 1)
  assert_true(mismatch.error is Some(@core.SparseError::DimensionMismatch))
}

///|
test "A3 pipeline zero-GC iteration accounting and repeated solve reuse" {
  let a = a3_tridiag_csr(48, 4.0, -1.0, -1.0)
  let b : Array[Double] = []
  for index = 0; index < 48; index = index + 1 {
    b.push(1.0 + (index % 3).to_double())
  }
  let engine = @a1rt.SolverPipelineEngine::new()
  let config = @a1rt.SolverPipelineConfig::new(
    @a1rt.SolverMethod::Pcg,
    1.0e-10,
    300,
    16,
  )
  let first = engine.solve_with_report(a, b, config)
  assert_true(first.converged)
  assert_eq(first.iteration_allocations, 0L)
  assert_eq(first.iteration_buffer_pool_allocations, 0L)
  assert_true(!first.preconditioner_cache_hit)
  assert_true(first.workspace_pool_allocations_delta > 0L)
  assert_true(first.workspace_grow_delta > 0L)
  let second = engine.solve_with_report(a, b, config)
  assert_true(second.converged)
  assert_eq(second.iteration_allocations, 0L)
  assert_eq(second.iteration_buffer_pool_allocations, 0L)
  assert_eq(second.workspace_pool_allocations_delta, 0L)
  assert_eq(second.workspace_pool_bytes_delta, 0L)
  assert_eq(second.workspace_grow_delta, 0L)
  assert_true(second.preconditioner_cache_hit)
  assert_true(second.workspace_reuse_hits_delta > 0L)
  let cache_stats = engine.preconditioner_cache_stats()
  assert_true(cache_stats.hits >= 1L)
  assert_true(cache_stats.builds >= 1L)
  let many = engine.solve_many_with_reports(
    a,
    [b, b.map(value => value * 2.0), b],
    config,
  )
  assert_eq(many.length(), 3)
  for report in many {
    assert_true(report.converged)
    assert_eq(report.iteration_allocations, 0L)
    assert_eq(report.workspace_pool_allocations_delta, 0L)
    assert_true(report.preconditioner_cache_hit)
  }
  let stats = engine.stats()
  assert_true(stats.solves >= 5L)
  assert_true(stats.converged_solves >= 5L)
  assert_true(stats.iteration_allocations == 0L)
}

///|
test "A3 pipeline fallback chain and explicit failure codes" {
  let indefinite = @core.from_dense([[1.0, 0.0], [0.0, -1.0]], 0.0)
  let b : Array[Double] = [1.0, 1.0]
  let engine = @a1rt.SolverPipelineEngine::new()
  let fallback_config = @a1rt.SolverPipelineConfig::new(
    @a1rt.SolverMethod::Pcg,
    1.0e-10,
    50,
    2,
  )
  let report = engine.solve_with_report(indefinite, b, fallback_config)
  assert_true(report.converged)
  assert_true(report.fallback_chain_used.length() > 1)
  assert_true(report.attempts.length() > 1)
  assert_true(!report.attempts[0].converged)
  assert_eq(
    report.attempts[0].failure_code,
    @a1rt.SolverFailureCode::NumericalBreakdown,
  )
  assert_true(report.attempts[1].converged)
  assert_true(report.method_used != "PCG")
  assert_true(a3_relative_error(report.solution, [1.0, -1.0]) < 1.0e-6)
  let no_fallback = fallback_config.with_fallback(false)
  let failed = engine.solve_with_report(indefinite, b, no_fallback)
  assert_true(!failed.converged)
  assert_eq(failed.failure_code, @a1rt.SolverFailureCode::NumericalBreakdown)
  assert_eq(failed.failure_code_value, 2)
  assert_eq(failed.attempts.length(), 1)
  assert_true(failed.error is Some(@core.SparseError::NumericalBreakdown))
  match engine.solve(indefinite, b, no_fallback) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("failed pipeline did not return NumericalBreakdown")
  }
  let hard = @core.from_dense(
    [[4.0, 1.0, 0.0], [1.0, 4.0, 1.0], [0.0, 1.0, 4.0]],
    0.0,
  )
  let not_converged = engine.solve_with_report(
    hard,
    [1.0, 2.0, 3.0],
    @a1rt.SolverPipelineConfig::new(@a1rt.SolverMethod::Fgmres, 1.0e-14, 1, 3).with_fallback(
      false,
    ),
  )
  assert_true(!not_converged.converged)
  assert_eq(not_converged.failure_code, @a1rt.SolverFailureCode::NotConverged)
  assert_eq(not_converged.failure_code_value, 3)
  assert_true(not_converged.residual_history.length() >= 1)
  let singular = @core.from_dense([[1.0, 0.0], [0.0, 0.0]], 0.0)
  let singular_failure = engine.solve_with_report(
    singular,
    [1.0, 2.0],
    fallback_config,
  )
  assert_true(!singular_failure.converged)
  assert_eq(
    singular_failure.failure_code,
    @a1rt.SolverFailureCode::StructuralSingular,
  )
  assert_eq(singular_failure.failure_code_value, 4)
  let empty : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 0,
  }
  let empty_report = engine.solve_with_report(empty, [], fallback_config)
  assert_true(empty_report.converged)
  assert_eq(empty_report.solution.length(), 0)
  assert_eq(empty_report.iterations, 0)
  let zero_rhs = engine.solve_with_report(
    hard,
    [0.0, 0.0, 0.0],
    fallback_config,
  )
  assert_true(zero_rhs.converged)
  assert_eq(zero_rhs.solution, [0.0, 0.0, 0.0])
}

///|
test "A3 direct solver reuse for Cholesky LU LDLT and multiple RHS" {
  let a = a3_tridiag_csr(12, 4.0, -1.0, -1.0)
  let n = 12
  let b1 : Array[Double] = []
  let b2 : Array[Double] = []
  for index = 0; index < n; index = index + 1 {
    b1.push(1.0 + index.to_double())
    b2.push(if index % 2 == 0 { 1.0 } else { -1.0 })
  }
  let expected1 = match @solvers.cholesky_solve(a, b1) {
    Ok(value) => value
    Err(_) => fail("reference cholesky failed")
  }
  let engine = @a1rt.DirectSolverEngine::new()
  let sym1 = match engine.cholesky_symbolic(a) {
    Ok(value) => value
    Err(_) => fail("cholesky_symbolic failed")
  }
  let sym2 = match engine.cholesky_symbolic(a) {
    Ok(value) => value
    Err(_) => fail("cholesky_symbolic reuse failed")
  }
  assert_eq(sym1.factor_nnz, sym2.factor_nnz)
  assert_true(engine.symbolic_plan().stats().hits >= 1L)
  let info1 = match engine.cholesky_numeric(a) {
    Ok(value) => value
    Err(_) => fail("cholesky_numeric failed")
  }
  assert_true(info1.symbolic_cache_hit)
  assert_true(!info1.factor_cache_hit)
  assert_true(info1.factor_nnz > 0)
  let info2 = match engine.cholesky_numeric(a) {
    Ok(value) => value
    Err(_) => fail("cholesky_numeric cache failed")
  }
  assert_true(info2.factor_cache_hit)
  engine.clear_factor_caches()
  let info3 = match engine.cholesky_numeric(a) {
    Ok(value) => value
    Err(_) => fail("cholesky_numeric symbolic reuse failed")
  }
  assert_true(info3.symbolic_cache_hit)
  assert_true(!info3.factor_cache_hit)
  let solutions = match engine.cholesky_solve_many(a, [b1, b2]) {
    Ok(value) => value
    Err(_) => fail("cholesky_solve_many failed")
  }
  assert_eq(solutions.length(), 2)
  assert_true(a3_relative_error(solutions[0], expected1) < 1.0e-8)
  assert_true(a3_residual_norm(a, solutions[0], b1) < 1.0e-8)
  assert_true(a3_residual_norm(a, solutions[1], b2) < 1.0e-8)
  let stats_chol = engine.stats()
  assert_true(stats_chol.cholesky_factor_hits >= 2L)
  assert_true(stats_chol.rhs_solves >= 2L)
  let sym_lu1 = match engine.lu_symbolic(a) {
    Ok(value) => value
    Err(_) => fail("lu_symbolic failed")
  }
  let sym_lu2 = match engine.lu_symbolic(a) {
    Ok(value) => value
    Err(_) => fail("lu_symbolic reuse failed")
  }
  assert_eq(sym_lu1.size(), sym_lu2.size())
  let lu_info1 = match engine.lu_factor(a) {
    Ok(value) => value
    Err(_) => fail("lu_factor failed")
  }
  assert_true(lu_info1.symbolic_cache_hit)
  assert_true(!lu_info1.factor_cache_hit)
  let lu_info2 = match engine.lu_factor(a) {
    Ok(value) => value
    Err(_) => fail("lu_factor cache failed")
  }
  assert_true(lu_info2.factor_cache_hit)
  let lu_sol = match engine.lu_solve(a, b1) {
    Ok(value) => value
    Err(_) => fail("lu_solve failed")
  }
  assert_true(a3_relative_error(lu_sol, expected1) < 1.0e-8)
  let lu_many = match engine.lu_solve_many(a, [b1, b2]) {
    Ok(value) => value
    Err(_) => fail("lu_solve_many failed")
  }
  assert_eq(lu_many.length(), 2)
  assert_true(a3_residual_norm(a, lu_many[1], b2) < 1.0e-8)
  let a_scaled = a3_tridiag_csr(12, 5.0, -1.0, -1.0)
  let lu_info3 = match engine.lu_factor(a_scaled) {
    Ok(value) => value
    Err(_) => fail("lu_factor changed values failed")
  }
  assert_true(lu_info3.symbolic_cache_hit)
  assert_true(!lu_info3.factor_cache_hit)
  let lu_stats = engine.stats()
  assert_true(lu_stats.lu_symbolic_hits >= 2L)
  assert_true(lu_stats.lu_factor_hits >= 2L)
  let indefinite = @core.from_dense([[2.0, 0.0], [0.0, -1.0]], 0.0)
  let b_ldlt : Array[Double] = [2.0, 3.0]
  let ldlt_sym1 = match engine.ldlt_symbolic(indefinite) {
    Ok(value) => value
    Err(_) => fail("ldlt_symbolic failed")
  }
  let ldlt_sym2 = match engine.ldlt_symbolic(indefinite) {
    Ok(value) => value
    Err(_) => fail("ldlt_symbolic reuse failed")
  }
  assert_eq(ldlt_sym1.size(), 2)
  assert_eq(ldlt_sym2.pattern_nnz(), ldlt_sym1.pattern_nnz())
  let ldlt_info1 = match engine.ldlt_factor(indefinite) {
    Ok(value) => value
    Err(_) => fail("ldlt_factor failed")
  }
  assert_true(ldlt_info1.symbolic_cache_hit)
  assert_true(!ldlt_info1.factor_cache_hit)
  let ldlt_info2 = match engine.ldlt_factor(indefinite) {
    Ok(value) => value
    Err(_) => fail("ldlt_factor cache failed")
  }
  assert_true(ldlt_info2.factor_cache_hit)
  let ldlt_sol = match engine.ldlt_solve(indefinite, b_ldlt) {
    Ok(value) => value
    Err(_) => fail("ldlt_solve failed")
  }
  assert_true(a3_relative_error(ldlt_sol, [1.0, -3.0]) < 1.0e-8)
  let ldlt_many = match
    engine.ldlt_solve_many(indefinite, [b_ldlt, [4.0, -2.0]]) {
    Ok(value) => value
    Err(_) => fail("ldlt_solve_many failed")
  }
  assert_eq(ldlt_many.length(), 2)
  assert_true(a3_relative_error(ldlt_many[1], [2.0, 2.0]) < 1.0e-8)
  let final_stats = engine.stats()
  assert_true(final_stats.ldlt_factor_hits >= 2L)
  assert_true(final_stats.rhs_solves >= 6L)
}

///|
test "A3 shift-invert reuses cached factor and symbolic plan" {
  let a = a3_tridiag_csr(8, 2.0, -1.0, -1.0)
  let engine = @a1rt.DirectSolverEngine::new()
  let options = @solvers.LanczosOptions::default()
  let first = match
    engine.shift_invert_lanczos_with_reuse(
      a,
      0.0,
      1,
      40,
      1.0e-8,
      @solvers.ShiftInvertSolver::SparseLU,
      options,
    ) {
    Ok(value) => value
    Err(_) => fail("shift-invert reuse first call failed")
  }
  assert_true(first.report.converged)
  assert_true(!first.factor_cache_hit)
  assert_true(first.solve_calls > 0)
  let second = match
    engine.shift_invert_lanczos_with_reuse(
      a,
      0.0,
      1,
      40,
      1.0e-8,
      @solvers.ShiftInvertSolver::SparseLU,
      options,
    ) {
    Ok(value) => value
    Err(_) => fail("shift-invert reuse second call failed")
  }
  assert_true(second.report.converged)
  assert_true(second.factor_cache_hit)
  assert_true(second.solve_calls > 0)
  let stats1 = engine.stats()
  assert_true(stats1.shift_factor_hits >= 1L)
  engine.clear_factor_caches()
  let third = match
    engine.shift_invert_lanczos_with_reuse(
      a,
      0.0,
      1,
      40,
      1.0e-8,
      @solvers.ShiftInvertSolver::SparseLU,
      options,
    ) {
    Ok(value) => value
    Err(_) => fail("shift-invert symbolic reuse failed")
  }
  assert_true(third.report.converged)
  assert_true(third.symbolic_cache_hit)
  let chol = match
    engine.shift_invert_lanczos_with_reuse(
      a,
      -1.0,
      1,
      60,
      1.0e-8,
      @solvers.ShiftInvertSolver::Cholesky,
      options,
    ) {
    Ok(value) => value
    Err(_) => fail("shift-invert Cholesky reuse failed")
  }
  assert_true(chol.report.converged)
  assert_true(chol.solve_calls > 0)
}

///|
test "A3 tolerance deterministic parallel and fixed-seed random consistency" {
  let a = a3_tridiag_csr(128, 4.0 + 0.001, -0.8, -1.1)
  let b : Array[Double] = []
  for index = 0; index < 128; index = index + 1 {
    b.push((index * 37 % 101).to_double() / 50.0 - 1.0)
  }
  let loose = @a1rt.SolverPipelineConfig::new(
    @a1rt.SolverMethod::Bicgstab,
    1.0e-6,
    400,
    16,
  )
  let tight = loose.with_tolerance(1.0e-10)
  let engine = @a1rt.SolverPipelineEngine::new()
  let loose_report = engine.solve_with_report(a, b, loose)
  let tight_report = engine.solve_with_report(a, b, tight)
  assert_true(loose_report.converged)
  assert_true(tight_report.converged)
  assert_true(loose_report.iterations <= tight_report.iterations)
  assert_true(
    loose_report.final_residual_norm <=
    tight_report.final_residual_norm + 1.0e-12,
  )
  let portable = @a1rt.SolverPipelineConfig::portable(
    @a1rt.SolverMethod::Bicgstab,
    1.0e-10,
    400,
    16,
  )
  let scalar_report = engine.solve_with_report(a, b, portable)
  let simd_config = tight
    .with_allow_simd(true)
    .with_allow_parallel(true)
    .with_threads(4)
    .with_min_parallel_work(1L)
    .with_min_simd_work(1)
    .with_deterministic(true)
  let simd_report = engine.solve_with_report(a, b, simd_config)
  let non_det_report = engine.solve_with_report(
    a,
    b,
    simd_config.with_deterministic(false),
  )
  assert_true(scalar_report.converged)
  assert_true(simd_report.converged)
  assert_true(non_det_report.converged)
  assert_eq(scalar_report.backend, "portable_scalar")
  assert_true(simd_report.backend.contains("simd"))
  assert_true(
    a3_relative_error(scalar_report.solution, simd_report.solution) < 1.0e-6,
  )
  assert_true(
    a3_relative_error(scalar_report.solution, non_det_report.solution) < 1.0e-6,
  )
  for report in [scalar_report, simd_report, non_det_report] {
    assert_eq(report.iteration_allocations, 0L)
    assert_eq(report.iteration_buffer_pool_allocations, 0L)
  }
  let mut seed = 123456789UL
  for round = 0; round < 4; round = round + 1 {
    let n = 12 + round * 7
    let dense : Array[Array[Double]] = []
    for row = 0; row < n; row = row + 1 {
      let entries = Array::make(n, 0.0)
      entries[row] = 5.0
      dense.push(entries)
    }
    for row = 0; row < n; row = row + 1 {
      seed = (seed * 1103515245UL + 12345UL) & 0x7FFFFFFFUL
      let col = seed.to_int() % n
      if col != row {
        let value = ((seed.to_int() % 7).to_double() + 1.0) * 0.1
        dense[row][col] = value
        dense[col][row] = value
      }
    }
    let random_a = @core.from_dense(dense, 0.0)
    let rhs = Array::make(n, 1.0)
    let cfg = @a1rt.SolverPipelineConfig::new(
      @a1rt.SolverMethod::Auto,
      1.0e-9,
      300,
      n,
    )
    let r = engine.solve_with_report(random_a, rhs, cfg)
    assert_true(r.converged)
    assert_true(a3_residual_norm(random_a, r.solution, rhs) < 1.0e-7)
    let p = @a1rt.SolverPipelineConfig::portable(
      @a1rt.SolverMethod::Auto,
      1.0e-9,
      300,
      n,
    )
    let pr = engine.solve_with_report(random_a, rhs, p)
    assert_true(pr.converged)
    assert_true(a3_relative_error(r.solution, pr.solution) < 1.0e-5)
  }
}

///|
test "A3 root facade reexports pipeline and direct reuse APIs" {
  let a = a3_tridiag_csr(20, 4.0, -1.0, -1.0)
  let decision = match
    @root.route_preconditioner(a, @root.AutoPreconditionerConfig::default()) {
    Ok(value) => value
    Err(_) => fail("root route_preconditioner failed")
  }
  assert_true(decision.reason.length() > 0)
  let rhs : Array[Double] = []
  for index = 0; index < 20; index = index + 1 {
    rhs.push(1.0 + (index % 4).to_double())
  }
  let config = @root.SolverPipelineConfig::new(
    @root.SolverMethod::Auto,
    1.0e-10,
    200,
    10,
  )
  let report = @root.solver_pipeline_solve_with_report(a, rhs, config)
  assert_true(report.converged)
  assert_true(report.failure_code.name().length() > 0)
  let engine = @root.DirectSolverEngine::new()
  let symbolic = match
    @root.ldlt_symbolic(@core.from_dense([[2.0, 0.0], [0.0, -1.0]], 0.0)) {
    Ok(value) => value
    Err(_) => fail("root ldlt_symbolic failed")
  }
  assert_eq(symbolic.size(), 2)
  let _ = engine
}

///|
fn a3_check_apply_into(
  expected : Array[Double],
  actual : Array[Double],
  n : Int32,
  label : String,
) -> Unit raise {
  assert_eq(expected.length(), actual.length())
  for index = 0; index < n; index = index + 1 {
    let diff = (expected[index] - actual[index]).abs()
    if diff > 1.0e-10 {
      fail(
        "\{label} mismatch at \{index}: \{expected[index]} vs \{actual[index]}",
      )
    }
  }
}

///|
test "A3 preconditioner apply_into matches allocating apply for every kind" {
  let a = a3_tridiag_csr(8, 4.0, -1.0, -1.0)
  let nonsym = a3_tridiag_csr(8, 4.0, -0.5, -1.0)
  let n = 8
  let r : Array[Double] = [1.0, -2.0, 3.0, -4.0, 5.0, -6.0, 7.0, -8.0]
  let out = Array::make(n, 0.0)
  let work0 = Array::make(n, 0.0)
  let work1 = Array::make(n, 0.0)
  let jacobi = @solvers.JacobiPreconditioner::from_matrix(a).unwrap()
  let expected_jacobi = @solvers.Preconditioner::apply(jacobi, r)
  match jacobi.apply_into(r, out, n) {
    Ok(_) => ()
    Err(_) => fail("Jacobi apply_into failed")
  }
  a3_check_apply_into(expected_jacobi, out, n, "Jacobi")
  let ic0 = @solvers.IC0Preconditioner::from_matrix(a).unwrap()
  let expected_ic0 = @solvers.Preconditioner::apply(ic0, r)
  match ic0.apply_into(r, out, n) {
    Ok(_) => ()
    Err(_) => fail("IC0 apply_into failed")
  }
  a3_check_apply_into(expected_ic0, out, n, "IC0")
  let ilu0 = @solvers.ILU0Preconditioner::from_matrix(nonsym).unwrap()
  let expected_ilu0 = @solvers.Preconditioner::apply(ilu0, r)
  match ilu0.apply_into(r, out, n) {
    Ok(_) => ()
    Err(_) => fail("ILU0 apply_into failed")
  }
  a3_check_apply_into(expected_ilu0, out, n, "ILU0")
  let ssor = @solvers.SSORPreconditioner::from_matrix(a, 1.0).unwrap()
  let expected_ssor = @solvers.Preconditioner::apply(ssor, r)
  match ssor.apply_into(r, out, n) {
    Ok(_) => ()
    Err(_) => fail("SSOR apply_into failed")
  }
  a3_check_apply_into(expected_ssor, out, n, "SSOR")
  let ilut = @solvers.ILUTPreconditioner::from_matrix(a, 3, 0.001).unwrap()
  let expected_ilut = @solvers.Preconditioner::apply(ilut, r)
  match ilut.apply_into(r, out, n) {
    Ok(_) => ()
    Err(_) => fail("ILUT apply_into failed")
  }
  a3_check_apply_into(expected_ilut, out, n, "ILUT")
  let block = @solvers.BlockJacobiPreconditioner::from_matrix(a, 4).unwrap()
  let expected_block = @solvers.Preconditioner::apply(block, r)
  match block.apply_into(r, out, n) {
    Ok(_) => ()
    Err(_) => fail("BlockJacobi apply_into failed")
  }
  a3_check_apply_into(expected_block, out, n, "BlockJacobi")
  let poly = @solvers.PolynomialPreconditioner::from_matrix(a, 2).unwrap()
  let expected_poly = @solvers.Preconditioner::apply(poly, r)
  match poly.apply_into(r, out, work0, work1, n) {
    Ok(_) => ()
    Err(_) => fail("Polynomial apply_into failed")
  }
  a3_check_apply_into(expected_poly, out, n, "Polynomial")
  let identity = @solvers.IdentityPreconditioner::new()
  match identity.apply_into(r, out, n) {
    Ok(_) => ()
    Err(_) => fail("Identity apply_into failed")
  }
  a3_check_apply_into(r, out, n, "Identity")
}

///|
test "A3 row permutation and direct fallback rescue zero-diagonal systems" {
  let permuted = @core.from_dense(
    [[0.0, 2.0, 1.0], [1.0, 0.0, 2.0], [2.0, 1.0, 0.0]],
    0.0,
  )
  let b : Array[Double] = [1.0, 2.0, 3.0]
  let engine = @a1rt.SolverPipelineEngine::new()
  let config = @a1rt.SolverPipelineConfig::new(
    @a1rt.SolverMethod::Auto,
    1.0e-10,
    50,
    3,
  )
  let routed = engine.solve_with_report(permuted, b, config)
  assert_true(routed.converged)
  assert_true(routed.row_permutation_used)
  assert_true(routed.row_permutation_note.length() > 0)
  assert_true(routed.preconditioner_rule.contains("row_permuted:"))
  assert_true(a3_residual_norm(permuted, routed.solution, b) < 1.0e-8)
  let tridiag = a3_tridiag_csr(6, 4.0, -1.0, -1.0)
  let rhs : Array[Double] = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0]
  let direct_config = @a1rt.SolverPipelineConfig::new(
    @a1rt.SolverMethod::Auto,
    1.0e-12,
    1,
    3,
  )
  let direct = engine.solve_with_report(tridiag, rhs, direct_config)
  assert_true(direct.converged)
  assert_eq(direct.method_used, "SparseLU")
  assert_eq(direct.backend, "direct_sparse_lu")
  assert_eq(direct.preconditioner_name, "ExactLU")
  assert_true(direct.fallback_chain_used.length() >= 2)
  assert_true(direct.attempts.length() >= 2)
  let last_index = direct.attempts.length() - 1
  assert_eq(direct.attempts[last_index].method_used, "SparseLU")
  assert_true(direct.attempts[last_index].converged)
  assert_true(a3_residual_norm(tridiag, direct.solution, rhs) < 1.0e-8)
}

///|
test "A3 symbolic numeric split APIs validate reuse and stale plans" {
  let a = a3_tridiag_csr(5, 4.0, -1.0, -1.0)
  let n = 5
  let b : Array[Double] = [1.0, 2.0, 3.0, 4.0, 5.0]
  let b2 : Array[Double] = [2.0, -1.0, 0.5, 3.0, -2.0]
  let symbolic = match @solvers.symbolic_cholesky(a) {
    Ok(value) => value
    Err(_) => fail("symbolic_cholesky failed")
  }
  let factor = match @solvers.numeric_cholesky_with_pattern(a, symbolic) {
    Ok(value) => value
    Err(_) => fail("numeric_cholesky_with_pattern failed")
  }
  let factor_direct = match @solvers.numeric_cholesky(a) {
    Ok(value) => value
    Err(_) => fail("numeric_cholesky failed")
  }
  assert_eq(factor.values.length(), factor_direct.values.length())
  for index = 0; index < factor.values.length(); index = index + 1 {
    assert_true(
      (factor.values[index] - factor_direct.values[index]).abs() < 1.0e-12,
    )
  }
  let sol = match @solvers.cholesky_solve_with_factor(factor, b) {
    Ok(value) => value
    Err(_) => fail("cholesky_solve_with_factor failed")
  }
  assert_true(a3_residual_norm(a, sol, b) < 1.0e-8)
  let many = match @solvers.cholesky_solve_many_with_factor(factor, [b, b2]) {
    Ok(value) => value
    Err(_) => fail("cholesky_solve_many_with_factor failed")
  }
  assert_eq(many.length(), 2)
  assert_true(a3_residual_norm(a, many[1], b2) < 1.0e-8)
  let bad_pattern = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [0],
    row_ptr: [0, 1, 1, 1, 1, 1],
    cols: n,
  }
  match @solvers.numeric_cholesky_with_pattern(a, bad_pattern) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("numeric_cholesky_with_pattern accepted nonzero placeholder")
  }
  let lu_plan = match @solvers.sparse_lu_symbolic(a) {
    Ok(value) => value
    Err(_) => fail("sparse_lu_symbolic failed")
  }
  assert_eq(lu_plan.size(), n)
  let lu_factor = match @solvers.sparse_lu_numeric(a, lu_plan) {
    Ok(value) => value
    Err(_) => fail("sparse_lu_numeric failed")
  }
  let lu_sol = match lu_factor.solve(b) {
    Ok(value) => value
    Err(_) => fail("sparse_lu_numeric factor solve failed")
  }
  assert_true(a3_residual_norm(a, lu_sol, b) < 1.0e-8)
  let scaled = a3_tridiag_csr(5, 5.0, -1.0, -1.0)
  let scaled_factor = match @solvers.sparse_lu_numeric(scaled, lu_plan) {
    Ok(value) => value
    Err(_) => fail("sparse_lu_numeric rejected same-pattern updated values")
  }
  let scaled_sol = match scaled_factor.solve(b) {
    Ok(value) => value
    Err(_) => fail("same-pattern numeric factor solve failed")
  }
  assert_true(a3_residual_norm(scaled, scaled_sol, b) < 1.0e-8)
  let changed_pattern = @core.from_dense(
    [
      [4.0, 0.0, 0.0, 0.0, 0.0],
      [0.0, 4.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 4.0, 0.0, 0.0],
      [0.0, 0.0, 0.0, 4.0, 0.0],
      [0.0, 0.0, 0.0, 0.0, 4.0],
    ],
    0.0,
  )
  match @solvers.sparse_lu_numeric(changed_pattern, lu_plan) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("sparse_lu_numeric accepted stale symbolic plan")
  }
  let indefinite = @core.from_dense([[2.0, 0.0], [0.0, -1.0]], 0.0)
  let ldlt_plan = match @solvers.ldlt_symbolic(indefinite) {
    Ok(value) => value
    Err(_) => fail("ldlt_symbolic failed")
  }
  assert_eq(ldlt_plan.pattern_nnz(), 2)
  let ldlt = match @solvers.ldlt_numeric_with_symbolic(indefinite, ldlt_plan) {
    Ok(value) => value
    Err(_) => fail("ldlt_numeric_with_symbolic failed")
  }
  let ldlt_sol = match ldlt.solve([2.0, 3.0]) {
    Ok(value) => value
    Err(_) => fail("ldlt symbolic numeric factor solve failed")
  }
  assert_true(a3_relative_error(ldlt_sol, [1.0, -3.0]) < 1.0e-8)
  let larger = @core.from_dense(
    [[2.0, 0.0, 0.0], [0.0, -1.0, 0.0], [0.0, 0.0, 1.0]],
    0.0,
  )
  match @solvers.ldlt_numeric_with_symbolic(larger, ldlt_plan) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("ldlt_numeric_with_symbolic accepted stale plan")
  }
  let permuted = @core.from_dense(
    [[0.0, 2.0, 1.0], [1.0, 0.0, 2.0], [2.0, 1.0, 0.0]],
    0.0,
  )
  let perm = match @solvers.structural_row_permutation(permuted) {
    Ok(value) => value
    Err(_) => fail("structural_row_permutation failed")
  }
  assert_eq(perm.length(), 3)
  let permuted_rows = Array::make(3, 0)
  for new_row = 0; new_row < 3; new_row = new_row + 1 {
    permuted_rows[new_row] = perm[new_row]
  }
  for new_row = 0; new_row < 3; new_row = new_row + 1 {
    let old_row = permuted_rows[new_row]
    let mut diagonal = 0.0
    for position = permuted.row_ptr[old_row]
        position < permuted.row_ptr[old_row + 1]
        position = position + 1 {
      if permuted.col_indices[position] == new_row {
        diagonal = permuted.values[position]
      }
    }
    assert_true(diagonal != 0.0)
  }
  let singular = @core.from_dense([[1.0, 0.0], [0.0, 0.0]], 0.0)
  match @solvers.structural_row_permutation(singular) {
    Err(@core.SparseError::StructuralSingular) => ()
    _ =>
      fail("structural_row_permutation accepted structurally singular matrix")
  }
}
