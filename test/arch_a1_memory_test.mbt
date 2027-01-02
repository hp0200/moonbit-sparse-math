///|
fn a1_assert_close_vec(
  actual : Array[Double],
  expected : Array[Double],
  tolerance : Double,
  label : String,
) -> Unit raise {
  assert_eq(actual.length(), expected.length())
  for index = 0; index < actual.length(); index = index + 1 {
    let diff = (actual[index] - expected[index]).abs()
    if diff.is_nan() || diff > tolerance {
      fail(
        "\{label}: index \{index} actual=\{actual[index]} expected=\{expected[index]}",
      )
    }
  }
}

///|
fn a1_residual_norm(
  a : @core.SparseMatrix[Double],
  x : Array[Double],
  b : Array[Double],
) -> Double raise {
  let ax = match @core.spmv(a, x) {
    Ok(value) => value
    Err(_) => fail("spmv failed in residual check")
  }
  let mut squared = 0.0
  for index = 0; index < b.length(); index = index + 1 {
    let diff = b[index] - ax[index]
    squared = squared + diff * diff
  }
  squared.sqrt()
}

///|
test "A1 BufferPool size-class reuse, budget, trim and lifecycle" {
  let config = @a1rt.BufferPoolConfig::new(64L, 1)
  let pool = match @a1rt.BufferPool::new(config) {
    Ok(value) => value
    Err(_) => fail("BufferPool::new rejected valid config")
  }
  let first = match pool.acquire(5) {
    Ok(value) => value
    Err(_) => fail("acquire(5) failed")
  }
  assert_eq(first.length(), 5)
  assert_true(first.capacity() >= 5)
  assert_eq(first.class_index(), 0)
  assert_true(!first.is_released())
  let stats1 = pool.stats()
  assert_eq(stats1.allocations, 1L)
  assert_eq(stats1.allocation_bytes, 64L)
  assert_eq(stats1.active_leases, 1)
  assert_eq(stats1.live_bytes, 64L)
  assert_eq(stats1.cached_buffers, 0)
  first.data()[0] = 42.0
  match first.release() {
    Ok(_) => ()
    Err(_) => fail("first release failed")
  }
  assert_true(first.is_released())
  let stats2 = pool.stats()
  assert_eq(stats2.releases, 1L)
  assert_eq(stats2.active_leases, 0)
  assert_eq(stats2.cached_buffers, 1)
  assert_eq(stats2.cached_bytes, 64L)
  assert_eq(stats2.drops, 0L)
  match first.release() {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("double release was accepted")
  }
  let after_double = pool.stats()
  assert_eq(after_double.invalid_releases, 1L)
  let second = match pool.acquire(6) {
    Ok(value) => value
    Err(_) => fail("reused acquire failed")
  }
  assert_eq(second.class_index(), 0)
  assert_eq(second.data()[0], 42.0)
  let stats3 = pool.stats()
  assert_eq(stats3.allocations, 1L)
  assert_eq(stats3.reuses, 1L)
  assert_eq(stats3.cached_buffers, 0)
  assert_eq(second.capacity(), 8)
  let third = match pool.acquire(9) {
    Ok(value) => value
    Err(_) => fail("acquire(9) failed")
  }
  assert_eq(third.class_index(), 1)
  assert_eq(third.capacity(), 16)
  match second.release() {
    Ok(_) => ()
    Err(_) => fail("second release failed")
  }
  match third.release() {
    Ok(_) => ()
    Err(_) => fail("third release failed")
  }
  let stats4 = pool.stats()
  assert_eq(stats4.cached_buffers, 1)
  assert_eq(stats4.cached_bytes, 64L)
  assert_eq(stats4.drops, 1L)
  assert_eq(stats4.live_bytes, 0L)
  assert_true(stats4.peak_live_bytes >= 192L)
  pool.trim()
  let stats5 = pool.stats()
  assert_eq(stats5.cached_buffers, 0)
  assert_eq(stats5.cached_bytes, 0L)
  assert_eq(stats5.drops, 2L)
  let zeroed = match pool.acquire_zeroed(7) {
    Ok(value) => value
    Err(_) => fail("acquire_zeroed failed")
  }
  for index = 0; index < 7; index = index + 1 {
    assert_eq(zeroed.data()[index], 0.0)
  }
  match zeroed.release() {
    Ok(_) => ()
    Err(_) => fail("zeroed release failed")
  }
  let empty = match pool.acquire(0) {
    Ok(value) => value
    Err(_) => fail("acquire(0) failed")
  }
  assert_eq(empty.length(), 0)
  assert_eq(empty.capacity(), 0)
  match empty.release() {
    Ok(_) => ()
    Err(_) => fail("empty release failed")
  }
  match pool.acquire(-1) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("negative acquire accepted")
  }
  let bad_pool = @a1rt.BufferPool::new(@a1rt.BufferPoolConfig::{
    budget_bytes: -1L,
    max_cached_buffers_per_class: 1,
    alignment_bytes: 64,
  })
  match bad_pool {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("negative budget config accepted")
  }
  let unlimited = match
    @a1rt.BufferPool::new(@a1rt.BufferPoolConfig::new(0L, 4)) {
    Ok(value) => value
    Err(_) => fail("zero-budget pool failed")
  }
  let drop_lease = match unlimited.acquire(8) {
    Ok(value) => value
    Err(_) => fail("zero-budget acquire failed")
  }
  match drop_lease.release() {
    Ok(_) => ()
    Err(_) => fail("zero-budget release failed")
  }
  assert_eq(unlimited.stats().drops, 1L)
  assert_eq(unlimited.stats().cached_buffers, 0)
}

///|
test "A1 AlignedBlock 64B capability and fallback semantics" {
  let caps = @a1rt.probe_backend_capabilities()
  let supports_alignment = @a1rt.alignment_target_supports_pointer_alignment()
  assert_eq(caps.alignment_64, supports_alignment)
  for requested in [0, 1, 8, 9, 17] {
    let block = match @a1rt.AlignedBlock::new(requested) {
      Ok(value) => value
      Err(_) => fail("AlignedBlock::new failed for \{requested}")
    }
    assert_eq(block.length(), requested)
    assert_eq(block.alignment_bytes(), 64)
    assert_true(block.capacity() >= requested)
    assert_eq(block.chunk_count(), (requested + 7) / 8)
    assert_eq(block.chunk_start(0), 0)
    assert_eq(block.chunk_start(1), 8)
    assert_eq(block.address_aligned(), supports_alignment)
    match block.mode() {
      @a1rt.AddressAligned64 => assert_true(supports_alignment)
      @a1rt.LogicalChunkFallback => assert_true(!supports_alignment)
    }
    match block.fill(3.5) {
      Ok(_) => ()
      Err(_) => fail("fill failed")
    }
    let copied = block.to_array()
    assert_eq(copied.length(), requested)
    for index = 0; index < requested; index = index + 1 {
      assert_eq(copied[index], 3.5)
    }
    if requested > 0 {
      match block.set(requested - 1, 9.0) {
        Ok(_) => ()
        Err(_) => fail("set failed")
      }
      match block.get(requested - 1) {
        Ok(value) => assert_eq(value, 9.0)
        Err(_) => fail("get failed")
      }
      match block.get(requested) {
        Err(@core.SparseError::DimensionMismatch) => ()
        _ => fail("out-of-bounds get accepted")
      }
      match block.set(-1, 1.0) {
        Err(@core.SparseError::DimensionMismatch) => ()
        _ => fail("negative set accepted")
      }
    }
  }
  if caps.target == "native" {
    assert_true(supports_alignment)
    match @a1rt.AlignedBlock::new(8) {
      Ok(block) =>
        match block.mode() {
          @a1rt.AddressAligned64 => assert_true(block.address_aligned())
          @a1rt.LogicalChunkFallback => fail("native alignment probe fell back")
        }
      Err(_) => fail("native aligned block failed")
    }
  } else {
    assert_true(!supports_alignment)
    match @a1rt.AlignedBlock::new(8) {
      Ok(block) =>
        match block.mode() {
          @a1rt.AddressAligned64 => fail("non-native claimed address alignment")
          @a1rt.LogicalChunkFallback => assert_true(!block.address_aligned())
        }
      Err(_) => fail("fallback aligned block failed")
    }
  }
  match @a1rt.AlignedBlock::new(-3) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("negative aligned block accepted")
  }
}

///|
test "A1 Workspace scratch reuse and PCG/FGMRES/BiCGSTAB/SpGEMM buffers" {
  let workspace = @a1rt.Workspace::new()
  let a = match workspace.temp_doubles("scratch.a", 10) {
    Ok(value) => value
    Err(_) => fail("temp_doubles failed")
  }
  a[0] = 7.0
  let b = match workspace.temp_doubles("scratch.a", 8) {
    Ok(value) => value
    Err(_) => fail("temp_doubles reuse failed")
  }
  assert_eq(b[0], 7.0)
  let stats1 = workspace.stats()
  assert_eq(stats1.acquire_calls, 2L)
  assert_eq(stats1.reuse_hits, 1L)
  assert_eq(stats1.grow_count, 1L)
  assert_eq(stats1.pool.allocations, 1L)
  let larger = match workspace.temp_doubles("scratch.a", 40) {
    Ok(value) => value
    Err(_) => fail("temp_doubles grow failed")
  }
  assert_true(larger.length() >= 40)
  assert_eq(workspace.stats().grow_count, 2L)
  assert_true(workspace.stats().pool.allocations >= 2L)
  let ints = match workspace.temp_ints("scratch.ints", 5) {
    Ok(value) => value
    Err(_) => fail("temp_ints failed")
  }
  ints[0] = 99
  let ints_again = match workspace.temp_ints("scratch.ints", 4) {
    Ok(value) => value
    Err(_) => fail("temp_ints reuse failed")
  }
  assert_eq(ints_again[0], 99)
  assert_eq(workspace.stats().int_allocations, 1L)
  let words = match workspace.temp_words("scratch.words", 3) {
    Ok(value) => value
    Err(_) => fail("temp_words failed")
  }
  words[0] = 7UL
  let words_again = match workspace.temp_words("scratch.words", 2) {
    Ok(value) => value
    Err(_) => fail("temp_words reuse failed")
  }
  assert_eq(words_again[0], 7UL)
  assert_eq(workspace.stats().word_allocations, 1L)
  let pcg1 = match workspace.prepare_pcg(12) {
    Ok(value) => value
    Err(_) => fail("prepare_pcg failed")
  }
  pcg1.r[0] = 5.5
  let pcg2 = match workspace.prepare_pcg(12) {
    Ok(value) => value
    Err(_) => fail("prepare_pcg reuse failed")
  }
  assert_eq(pcg2.r[0], 5.5)
  assert_true(pcg2.z.length() >= 12)
  assert_true(pcg2.p.length() >= 12)
  assert_true(pcg2.ap.length() >= 12)
  let fg1 = match workspace.prepare_fgmres(6, 4) {
    Ok(value) => value
    Err(_) => fail("prepare_fgmres failed")
  }
  assert_true(fg1.basis.length() >= 30)
  assert_true(fg1.z_basis.length() >= 30)
  assert_true(fg1.w.length() >= 6)
  assert_true(fg1.r.length() >= 6)
  fg1.basis[0] = 11.0
  let fg2 = match workspace.prepare_fgmres(6, 4) {
    Ok(value) => value
    Err(_) => fail("prepare_fgmres reuse failed")
  }
  assert_eq(fg2.basis[0], 11.0)
  let bi1 = match workspace.prepare_bicgstab(9) {
    Ok(value) => value
    Err(_) => fail("prepare_bicgstab failed")
  }
  bi1.p[0] = 13.0
  let bi2 = match workspace.prepare_bicgstab(9) {
    Ok(value) => value
    Err(_) => fail("prepare_bicgstab reuse failed")
  }
  assert_eq(bi2.p[0], 13.0)
  let sg1 = match workspace.prepare_spgemm(100) {
    Ok(value) => value
    Err(_) => fail("prepare_spgemm failed")
  }
  assert_true(sg1.acc.length() >= 100)
  assert_eq(sg1.touched.length(), 2)
  sg1.acc[0] = 21.0
  let sg2 = match workspace.prepare_spgemm(100) {
    Ok(value) => value
    Err(_) => fail("prepare_spgemm reuse failed")
  }
  assert_eq(sg2.acc[0], 21.0)
  let stats_before = workspace.stats()
  let sg_result = match
    workspace.spgemm_numeric(
      @core.from_dense([[1.0, 2.0, 0.0], [0.0, 1.0, 1.0]], 0.0),
      @core.from_dense([[2.0, 0.0], [3.0, 4.0], [0.0, 5.0]], 0.0),
    ) {
    Ok(value) => value
    Err(_) => fail("workspace spgemm_numeric failed")
  }
  assert_eq(@core.to_dense(sg_result, 0.0), [[8.0, 8.0], [3.0, 9.0]])
  let sg_result2 = match
    workspace.spgemm_numeric(
      @core.from_dense([[1.0, 2.0, 0.0], [0.0, 1.0, 1.0]], 0.0),
      @core.from_dense([[2.0, 0.0], [3.0, 4.0], [0.0, 5.0]], 0.0),
    ) {
    Ok(value) => value
    Err(_) => fail("workspace spgemm_numeric reuse failed")
  }
  assert_eq(@core.to_dense(sg_result2, 0.0), [[8.0, 8.0], [3.0, 9.0]])
  let stats_after = workspace.stats()
  assert_eq(stats_after.grow_count, stats_before.grow_count)
  assert_eq(stats_after.pool.allocations, stats_before.pool.allocations)
  assert_true(workspace.release_slot("pcg.r"))
  assert_true(!workspace.release_slot("no.such.slot"))
  let released_before = workspace.stats().pool.cached_buffers
  workspace.clear()
  assert_eq(workspace.double_slot_count(), 0)
  assert_eq(workspace.int_slot_count(), 0)
  assert_eq(workspace.word_slot_count(), 0)
  assert_true(workspace.stats().pool.cached_buffers >= released_before)
  match workspace.temp_doubles("neg", -1) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("negative temp_doubles accepted")
  }
  match workspace.prepare_fgmres(3, 0) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("zero restart fgmres accepted")
  }
  match workspace.prepare_spgemm(-1) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("negative spgemm cols accepted")
  }
}

///|
test "A1 Workspace-backed portable PCG and BiCGSTAB compared with legacy solvers" {
  let a = @core.from_dense(
    [[4.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]],
    0.0,
  )
  let b : Array[Double] = [6.0, 7.0, 5.0]
  let workspace = @a1rt.Workspace::new()
  let pcg = match
    @a1rt.portable_pcg_solve_with_workspace(workspace, a, b, 1.0e-10, 50) {
    Ok(value) => value
    Err(_) => fail("workspace PCG failed")
  }
  let legacy_pcg = match @solvers.pcg_solve_typed(a, b, 1.0e-10, 50) {
    Ok(value) => value
    Err(_) => fail("legacy PCG failed")
  }
  a1_assert_close_vec(pcg, legacy_pcg, 1.0e-8, "workspace PCG vs legacy")
  assert_true(a1_residual_norm(a, pcg, b) < 1.0e-9)
  let bicg = match
    @a1rt.portable_bicgstab_solve_with_workspace(workspace, a, b, 1.0e-10, 100) {
    Ok(value) => value
    Err(_) => fail("workspace BiCGSTAB failed")
  }
  assert_true(a1_residual_norm(a, bicg, b) < 1.0e-9)
  assert_true(workspace.prepare_pcg(3).unwrap().r.length() >= 3)
  let stats = workspace.stats()
  assert_true(stats.reuse_hits > 0L)
}

///|
test "A1 Workspace-backed portable GMRES and FGMRES compared with legacy solvers" {
  let a = @core.from_dense(
    [
      [4.0, 1.0, 0.0, 0.0],
      [1.0, 3.0, 1.0, 0.0],
      [0.0, 1.0, 3.0, 1.0],
      [0.0, 0.0, 1.0, 2.0],
    ],
    0.0,
  )
  let b : Array[Double] = [5.0, 5.0, 5.0, 3.0]
  let workspace = @a1rt.Workspace::new()
  let gmres = match
    @a1rt.portable_gmres_solve_with_workspace(workspace, a, b, 4, 1.0e-10, 100) {
    Ok(value) => value
    Err(_) => fail("workspace GMRES failed")
  }
  assert_true(a1_residual_norm(a, gmres, b) < 1.0e-8)
  let legacy_gmres = match @solvers.gmres_solve(a, b, 4, 1.0e-10, 100) {
    Ok(value) => value
    Err(_) => fail("legacy GMRES failed")
  }
  a1_assert_close_vec(gmres, legacy_gmres, 1.0e-7, "workspace GMRES vs legacy")
  let fgmres = match
    @a1rt.portable_fgmres_solve_with_workspace(
      workspace,
      a,
      b,
      4,
      1.0e-10,
      100,
      (_step, vector) => vector.copy(),
    ) {
    Ok(value) => value
    Err(_) => fail("workspace FGMRES failed")
  }
  assert_true(a1_residual_norm(a, fgmres, b) < 1.0e-8)
  let legacy_fgmres = match @solvers.fgmres_solve(a, b, 4, 1.0e-10, 100) {
    Ok(value) => value
    Err(_) => fail("legacy FGMRES failed")
  }
  a1_assert_close_vec(
    fgmres, legacy_fgmres, 1.0e-7, "workspace FGMRES vs legacy",
  )
  let nontrivial = match
    @a1rt.portable_fgmres_solve_with_workspace(
      workspace,
      a,
      b,
      4,
      1.0e-10,
      100,
      (_step, vector) => vector.copy(),
    ) {
    Ok(value) => value
    Err(_) => fail("workspace FGMRES identity callback failed")
  }
  assert_true(a1_residual_norm(a, nontrivial, b) < 1.0e-8)
  match
    @a1rt.portable_gmres_solve_with_workspace(workspace, a, b, 0, 1.0e-8, 10) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("zero restart GMRES accepted")
  }
  match @a1rt.portable_pcg_solve_with_workspace(workspace, a, b, 1.0e-10, 1) {
    Err(@core.SparseError::NotConverged) => ()
    _ => fail("one-iteration PCG did not report NotConverged")
  }
}

///|
test "A1 SymbolicPlan caches SpGEMM, etree, Cholesky, LU, preconditioner and ordering" {
  let a = @core.from_dense(
    [[4.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]],
    0.0,
  )
  let b = @core.from_dense([[1.0, 0.0], [2.0, 1.0], [0.0, 3.0]], 0.0)
  let plan = @a1rt.SymbolicPlan::new()
  let pattern1 = match plan.spgemm_pattern(a, b) {
    Ok(value) => value
    Err(_) => fail("spgemm_pattern failed")
  }
  assert_eq(pattern1.rows, 3)
  assert_eq(pattern1.cols, 2)
  assert_eq(pattern1.nnz, 6)
  let pattern2 = match plan.spgemm_pattern(a, b) {
    Ok(value) => value
    Err(_) => fail("spgemm_pattern reuse failed")
  }
  assert_eq(pattern2.row_ptr, pattern1.row_ptr)
  assert_eq(pattern2.col_indices, pattern1.col_indices)
  pattern2.col_indices[0] = 999
  let pattern3 = match plan.spgemm_pattern(a, b) {
    Ok(value) => value
    Err(_) => fail("spgemm_pattern defensive-copy failed")
  }
  assert_eq(pattern3.col_indices, pattern1.col_indices)
  let tree1 = match plan.elimination_tree(a) {
    Ok(value) => value
    Err(_) => fail("elimination tree failed")
  }
  let tree2 = match plan.elimination_tree(a) {
    Ok(value) => value
    Err(_) => fail("elimination tree reuse failed")
  }
  assert_eq(tree1, tree2)
  assert_eq(tree1, @solvers.build_elimination_tree(a))
  let chol1 = match plan.cholesky_pattern(a) {
    Ok(value) => value
    Err(_) => fail("cholesky_pattern failed")
  }
  let chol2 = match plan.cholesky_pattern(a) {
    Ok(value) => value
    Err(_) => fail("cholesky_pattern reuse failed")
  }
  assert_eq(chol1.factor_nnz, chol2.factor_nnz)
  let symbolic = match @solvers.symbolic_cholesky(a) {
    Ok(value) => value
    Err(_) => fail("core symbolic_cholesky failed")
  }
  assert_eq(chol1.factor_nnz, symbolic.values.length())
  let chol_ordered = match plan.cholesky_pattern(a, ordered=true) {
    Ok(value) => value
    Err(_) => fail("ordered cholesky_pattern failed")
  }
  assert_eq(chol_ordered.n, 3)
  let lu1 = match plan.lu_pattern(a) {
    Ok(value) => value
    Err(_) => fail("lu_pattern failed")
  }
  let lu2 = match plan.lu_pattern(a) {
    Ok(value) => value
    Err(_) => fail("lu_pattern reuse failed")
  }
  assert_eq(lu1.factor_nnz, lu2.factor_nnz)
  assert_true(lu1.factor_nnz >= 5)
  let lu_result = match
    plan.lu_pattern(@core.from_dense([[1.0, 0.0], [0.5, 2.0]], 0.0)) {
    Ok(value) => value
    Err(_) => fail("2x2 lu_pattern failed")
  }
  assert_eq(lu_result.n, 2)
  let ilu0_plan = match plan.preconditioner_pattern(a, @a1rt.ILU0) {
    Ok(value) => value
    Err(_) => fail("ILU0 plan failed")
  }
  let ic0_plan = match plan.preconditioner_pattern(a, @a1rt.IC0) {
    Ok(value) => value
    Err(_) => fail("IC0 plan failed")
  }
  assert_eq(ilu0_plan.base_pattern_nnz, 7)
  assert_eq(ilu0_plan.factor_pattern_nnz, 7)
  assert_eq(ic0_plan.factor_pattern_nnz, 5)
  match @solvers.ILU0Preconditioner::from_matrix(a) {
    Ok(_) => ()
    Err(_) => fail("ILU0 preconditioner failed")
  }
  assert_eq(ilu0_plan.factor_pattern_nnz, ilu0_plan.base_pattern_nnz)
  let ic0_pre = match @solvers.IC0Preconditioner::from_matrix(a) {
    Ok(value) => value
    Err(_) => fail("IC0 preconditioner failed")
  }
  assert_eq(ic0_pre.factor_nnz(), ic0_plan.factor_pattern_nnz)
  let ssor_plan = match plan.preconditioner_pattern(a, @a1rt.SSOR) {
    Ok(value) => value
    Err(_) => fail("SSOR plan failed")
  }
  let poly_plan = match plan.preconditioner_pattern(a, @a1rt.Polynomial) {
    Ok(value) => value
    Err(_) => fail("Polynomial plan failed")
  }
  assert_eq(ssor_plan.factor_pattern_nnz, 7)
  assert_eq(poly_plan.factor_pattern_nnz, 7)
  let block_plan = match
    plan.preconditioner_pattern(a, @a1rt.BlockJacobi, block_size=2) {
    Ok(value) => value
    Err(_) => fail("BlockJacobi plan failed")
  }
  assert_true(block_plan.factor_pattern_nnz >= 0)
  let ilut_plan = match
    plan.preconditioner_pattern(
      a,
      @a1rt.ILUT,
      fill_limit=4,
      drop_tolerance=0.01,
    ) {
    Ok(value) => value
    Err(_) => fail("ILUT plan failed")
  }
  assert_true(ilut_plan.factor_pattern_nnz > 0)
  let rcm1 = match plan.ordering(a, @a1rt.Rcm) {
    Ok(value) => value
    Err(_) => fail("RCM ordering failed")
  }
  let rcm2 = match plan.ordering(a, @a1rt.Rcm) {
    Ok(value) => value
    Err(_) => fail("RCM ordering reuse failed")
  }
  assert_eq(rcm1, rcm2)
  assert_eq(rcm1, @core.rcm_ordering(a))
  let min1 = match plan.ordering(a, @a1rt.MinimumDegree) {
    Ok(value) => value
    Err(_) => fail("MinimumDegree ordering failed")
  }
  let min2 = match plan.ordering(a, @a1rt.MinimumDegree) {
    Ok(value) => value
    Err(_) => fail("MinimumDegree reuse failed")
  }
  assert_eq(min1, min2)
  let amd = match plan.ordering(a, @a1rt.Amd) {
    Ok(value) => value
    Err(_) => fail("AMD ordering failed")
  }
  let colamd = match plan.ordering(a, @a1rt.Colamd) {
    Ok(value) => value
    Err(_) => fail("COLAMD ordering failed")
  }
  assert_eq(amd.length(), 3)
  assert_eq(colamd.length(), 3)
  let stats = plan.stats()
  assert_true(stats.hits >= 7L)
  assert_true(stats.misses >= 10L)
  assert_true(stats.total_entries >= 10)
  assert_true(stats.spgemm_entries >= 1)
  assert_true(stats.elimination_tree_entries >= 1)
  assert_true(stats.cholesky_entries >= 2)
  assert_true(stats.lu_entries >= 2)
  assert_true(stats.preconditioner_entries >= 6)
  assert_true(stats.ordering_entries >= 4)
  plan.clear()
  let cleared = plan.stats()
  assert_eq(cleared.total_entries, 0)
  assert_eq(cleared.hits, 0L)
  assert_eq(cleared.misses, 0L)
  match
    plan.spgemm_pattern(
      @core.SparseMatrix::{
        values: [],
        col_indices: [],
        row_ptr: [0, 0],
        cols: 1,
      },
      @core.SparseMatrix::{
        values: [],
        col_indices: [],
        row_ptr: [0, 0],
        cols: 1,
      },
    ) {
    Ok(value) => assert_eq(value.nnz, 0)
    Err(_) => fail("empty spgemm pattern failed")
  }
}
