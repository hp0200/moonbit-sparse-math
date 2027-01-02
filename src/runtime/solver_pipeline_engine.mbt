///|
/// A3 solver pipeline engine: automatic preconditioner routing, zero-GC
/// Workspace-backed Krylov loops, FGMRES/BiCGSTAB/TFQMR fallback, enhanced
/// reports, and reusable caches.

///|
fn solver_pipeline_error_label(error : @core.SparseError) -> String {
  match error {
    @core.SparseError::DimensionMismatch => "dimension_mismatch"
    @core.SparseError::NumericalBreakdown => "numerical_breakdown"
    @core.SparseError::NotConverged => "not_converged"
    @core.SparseError::StructuralSingular => "structural_singular"
  }
}

///|
fn solver_pipeline_validate(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  config : SolverPipelineConfig,
) -> Result[Int32, @core.SparseError] {
  if !runtime_is_finite(config.tol) ||
    config.tol <= 0.0 ||
    config.max_iter <= 0 ||
    config.restart <= 0 ||
    config.threads <= 0 ||
    config.min_parallel_work < 0L ||
    config.min_simd_work < 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  match runtime_validate_csr(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let n = a.row_ptr.length() - 1
  if n != a.cols || b.length() != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !runtime_vector_is_finite(b) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if n > 0 {
    match @solvers.is_structurally_singular_checked(a) {
      Ok(true) => return Err(@core.SparseError::StructuralSingular)
      Ok(false) => ()
      Err(error) => return Err(error)
    }
  }
  Ok(n)
}

///|
fn solver_pipeline_hero_config(
  config : SolverPipelineConfig,
) -> HeroKernelConfig {
  HeroKernelConfig::{
    threads: config.threads,
    min_parallel_work: config.min_parallel_work,
    min_simd_work: config.min_simd_work,
    deterministic: config.deterministic,
    tolerance: config.tol,
    allow_simd: config.allow_simd,
    allow_parallel: config.allow_parallel,
  }
}

///|
fn solver_pipeline_method_chain(
  requested : SolverMethod,
  diagnostics : PreconditionerDiagnostics,
  enable_fallback : Bool,
) -> Array[SolverMethod] {
  let chain : Array[SolverMethod] = []
  let primary = match requested {
    Auto =>
      match diagnostics.spd_status {
        @algebra.PositiveDefiniteStatus::PositiveDefinite => Pcg
        @algebra.PositiveDefiniteStatus::Undecidable =>
          if diagnostics.symmetric {
            Pcg
          } else {
            Fgmres
          }
        @algebra.PositiveDefiniteStatus::NotPositiveDefinite => Fgmres
      }
    other => other
  }
  chain.push(primary)
  if enable_fallback {
    let candidates = [Fgmres, Bicgstab, Tfqmr]
    for candidate in candidates {
      let mut duplicate = false
      for existing in chain {
        if existing == candidate {
          duplicate = true
        }
      }
      if !duplicate {
        chain.push(candidate)
      }
    }
  }
  chain
}

///|
fn solver_pipeline_chain_needs_preconditioner(
  chain : Array[SolverMethod],
) -> Bool {
  for entry in chain {
    if entry != Tfqmr {
      return true
    }
  }
  false
}

///|
fn solver_pipeline_copy_history(
  history : SolverHistoryWorkspace,
  count : Int32,
) -> Array[Double] {
  let mut safe_count = count
  if safe_count < 0 {
    safe_count = 0
  }
  if safe_count > history.capacity {
    safe_count = history.capacity
  }
  let out = Array::make(safe_count, 0.0)
  for index = 0; index < safe_count; index = index + 1 {
    out[index] = history.residuals[index]
  }
  out
}

///|
fn solver_pipeline_relative_history(history : Array[Double]) -> Array[Double] {
  let count = history.length()
  let out = Array::make(count, 0.0)
  if count == 0 {
    return out
  }
  let initial = history[0]
  if initial > 0.0 {
    for index = 0; index < count; index = index + 1 {
      out[index] = history[index] / initial
    }
  }
  out
}

///|
fn solver_pipeline_iteration_history(
  residual : Array[Double],
  relative : Array[Double],
) -> Array[@solvers.SolverIteration] {
  let out : Array[@solvers.SolverIteration] = []
  let count = if residual.length() < relative.length() {
    residual.length()
  } else {
    relative.length()
  }
  for index = 0; index < count; index = index + 1 {
    out.push(@solvers.SolverIteration::{
      iteration: index,
      residual_norm: residual[index],
      relative_residual: relative[index],
    })
  }
  out
}

///|
const SOLVER_DIRECT_FALLBACK_MAX_ROWS : Int32 = 4096

///|
const SOLVER_DIRECT_FALLBACK_MAX_NNZ : Int32 = 200000

///|
fn solver_matrix_diagonal_usable(a : @core.SparseMatrix[Double]) -> Bool {
  let rows = a.row_ptr.length() - 1
  for row = 0; row < rows; row = row + 1 {
    let mut diagonal = 0.0
    let mut found = false
    for position = a.row_ptr[row]
        position < a.row_ptr[row + 1]
        position = position + 1 {
      if a.col_indices[position] == row {
        diagonal = diagonal + a.values[position]
        found = true
      }
    }
    if !found || !runtime_is_finite(diagonal) || diagonal == 0.0 {
      return false
    }
  }
  true
}

///|
fn solver_permute_matrix_rows(
  a : @core.SparseMatrix[Double],
  perm : Array[Int32],
) -> @core.SparseMatrix[Double] {
  let n = a.row_ptr.length() - 1
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  for new_row = 0; new_row < n; new_row = new_row + 1 {
    let old_row = perm[new_row]
    for position = a.row_ptr[old_row]
        position < a.row_ptr[old_row + 1]
        position = position + 1 {
      values.push(a.values[position])
      col_indices.push(a.col_indices[position])
    }
    row_ptr.push(values.length())
  }
  @core.SparseMatrix::{ values, col_indices, row_ptr, cols: a.cols, }
}

///|
fn solver_permute_vector_rows(
  b : Array[Double],
  perm : Array[Int32],
) -> Array[Double] {
  let n = b.length()
  let out = Array::make(n, 0.0)
  for new_row = 0; new_row < n; new_row = new_row + 1 {
    out[new_row] = b[perm[new_row]]
  }
  out
}

///|
fn solver_pipeline_true_residual_norm(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x : Array[Double],
) -> Result[Double, @core.SparseError] {
  let ax = match @core.spmv(a, x) {
    Ok(value) => value
    Err(_) => return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut squared = 0.0
  for index = 0; index < b.length(); index = index + 1 {
    let diff = b[index] - ax[index]
    if !runtime_is_finite(diff) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    squared = squared + diff * diff
  }
  let value = squared.sqrt()
  if !runtime_is_finite(value) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(value)
}

///|
fn solver_pipeline_empty_report(
  a : @core.SparseMatrix[Double],
  config : SolverPipelineConfig,
  error : @core.SparseError,
) -> SolverPipelineReport {
  let failure_code = SolverFailureCode::from_sparse_error(error)
  let reason = solver_pipeline_error_label(error)
  SolverPipelineReport::{
    solution: [],
    converged: false,
    method_used: "None",
    requested_method: config.method_kind,
    backend: "none",
    preconditioner_name: "None",
    preconditioner_kind: Jacobi,
    preconditioner_rule: "validation_failed",
    preconditioner_reason: reason,
    preconditioner_override_used: false,
    preconditioner_fallback_used: false,
    preconditioner_fallback_reason: "",
    failure_code,
    failure_code_value: failure_code.value(),
    failure_reason: reason,
    error: Some(error),
    iterations: 0,
    matrix_nnz: a.values.length(),
    initial_residual_norm: 0.0,
    final_residual_norm: 0.0,
    residual_history: [],
    residual_history_relative: [],
    iteration_history: [],
    elapsed_ms: 0.0,
    attempts: [],
    fallback_chain_used: [],
    workspace_stats: Workspace::new().stats(),
    iteration_allocations: 0L,
    iteration_buffer_pool_allocations: 0L,
    workspace_pool_allocations_delta: 0L,
    workspace_pool_bytes_delta: 0L,
    workspace_grow_delta: 0L,
    workspace_reuse_hits_delta: 0L,
    preconditioner_cache_hit: false,
    symbolic_plan_hits_delta: 0L,
    symbolic_plan_misses_delta: 0L,
    deterministic: config.deterministic,
    allow_simd: config.allow_simd,
    allow_parallel: config.allow_parallel,
    row_permutation_used: false,
    row_permutation_note: "",
  }
}

///|
pub struct SolverPipelineEngine {
  workspace : Workspace
  symbolic_plan : SymbolicPlan
  preconditioner_cache : SolverPreconditionerCache
  direct_engine : DirectSolverEngine
  mut solves : Int64
  mut converged_solves : Int64
  mut failed_solves : Int64
  mut fallback_attempts : Int64
  mut total_iterations : Int64
  mut iteration_allocations : Int64
}

///|
pub fn SolverPipelineEngine::new() -> SolverPipelineEngine {
  let workspace = Workspace::new()
  let symbolic_plan = SymbolicPlan::new()
  let direct_engine = DirectSolverEngine::with_shared(workspace, symbolic_plan)
  SolverPipelineEngine::{
    workspace,
    symbolic_plan,
    preconditioner_cache: SolverPreconditionerCache::new(),
    direct_engine,
    solves: 0L,
    converged_solves: 0L,
    failed_solves: 0L,
    fallback_attempts: 0L,
    total_iterations: 0L,
    iteration_allocations: 0L,
  }
}

///|
pub fn SolverPipelineEngine::default() -> SolverPipelineEngine {
  SolverPipelineEngine::new()
}

///|
pub fn SolverPipelineEngine::workspace(
  self : SolverPipelineEngine,
) -> Workspace {
  self.workspace
}

///|
pub fn SolverPipelineEngine::symbolic_plan(
  self : SolverPipelineEngine,
) -> SymbolicPlan {
  self.symbolic_plan
}

///|
pub fn SolverPipelineEngine::preconditioner_cache_stats(
  self : SolverPipelineEngine,
) -> PreconditionerCacheStats {
  self.preconditioner_cache.stats()
}

///|
pub fn SolverPipelineEngine::clear_preconditioner_cache(
  self : SolverPipelineEngine,
) -> Unit {
  self.preconditioner_cache.clear()
}

///|
pub fn SolverPipelineEngine::clear_caches(self : SolverPipelineEngine) -> Unit {
  self.preconditioner_cache.clear()
  self.symbolic_plan.clear()
}

///|
pub fn SolverPipelineEngine::stats(
  self : SolverPipelineEngine,
) -> SolverPipelineEngineStats {
  SolverPipelineEngineStats::{
    solves: self.solves,
    converged_solves: self.converged_solves,
    failed_solves: self.failed_solves,
    fallback_attempts: self.fallback_attempts,
    total_iterations: self.total_iterations,
    iteration_allocations: self.iteration_allocations,
  }
}

///|
pub fn SolverPipelineEngine::solve_with_report(
  self : SolverPipelineEngine,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  config : SolverPipelineConfig,
) -> SolverPipelineReport {
  let started = @env.now()
  let n = match solver_pipeline_validate(a, b, config) {
    Ok(value) => value
    Err(error) => {
      self.solves = self.solves + 1L
      self.failed_solves = self.failed_solves + 1L
      return solver_pipeline_empty_report(a, config, error)
    }
  }
  let mut working_a = a
  let mut working_b = b
  let mut row_permutation_used = false
  let mut row_permutation_note = ""
  if n > 0 && !solver_matrix_diagonal_usable(a) {
    match @solvers.structural_row_permutation(a) {
      Ok(perm) => {
        let candidate = solver_permute_matrix_rows(a, perm)
        if solver_matrix_diagonal_usable(candidate) {
          working_a = candidate
          working_b = solver_permute_vector_rows(b, perm)
          row_permutation_used = true
          row_permutation_note = "row permutation from maximum bipartite matching applied to obtain nonzero diagonal entries"
        } else {
          row_permutation_note = "row permutation did not yield a usable diagonal; keeping original matrix"
        }
      }
      Err(_) =>
        row_permutation_note = "row permutation unavailable; keeping original matrix"
    }
  }
  let route_decision = match
    route_preconditioner(working_a, config.auto_preconditioner) {
    Ok(value) => value
    Err(error) => {
      self.solves = self.solves + 1L
      self.failed_solves = self.failed_solves + 1L
      return solver_pipeline_empty_report(a, config, error)
    }
  }
  let route_rule = if row_permutation_used {
    "row_permuted:\{route_decision.rule}"
  } else {
    route_decision.rule
  }
  let route_reason = if row_permutation_used {
    "\{row_permutation_note}; \{route_decision.reason}"
  } else {
    route_decision.reason
  }
  let ws_before = self.workspace.stats()
  let symbolic_before = self.symbolic_plan.stats()
  let cache_before = self.preconditioner_cache.stats()
  let chain = solver_pipeline_method_chain(
    config.method_kind,
    route_decision.diagnostics,
    config.enable_fallback,
  )
  let kernel_config = solver_pipeline_hero_config(config)
  let scratch = match solver_vector_scratch_prepare(self.workspace) {
    Ok(value) => value
    Err(error) => {
      self.solves = self.solves + 1L
      self.failed_solves = self.failed_solves + 1L
      return solver_pipeline_empty_report(a, config, error)
    }
  }
  let history = match self.workspace.prepare_solver_history(config.max_iter) {
    Ok(value) => value
    Err(error) => {
      self.solves = self.solves + 1L
      self.failed_solves = self.failed_solves + 1L
      return solver_pipeline_empty_report(a, config, error)
    }
  }
  let cached_optional = if solver_pipeline_chain_needs_preconditioner(chain) {
    Some(
      solver_preconditioner_cache_get(
        self.preconditioner_cache,
        self.symbolic_plan,
        working_a,
        route_decision.kind,
        config.auto_preconditioner,
      ),
    )
  } else {
    None
  }
  let attempts : Array[SolverAttemptReport] = []
  let fallback_chain_used : Array[String] = []
  let mut final_solution : Array[Double] = []
  let mut final_converged = false
  let mut final_method_name = "None"
  let mut final_backend = "none"
  let mut final_failure_code = NumericalBreakdown
  let mut final_error : @core.SparseError? = Some(
    @core.SparseError::NumericalBreakdown,
  )
  let mut final_iterations = 0
  let mut final_initial_residual = 0.0
  let mut final_residual = 0.0
  let mut final_residual_history : Array[Double] = []
  let mut final_relative_history : Array[Double] = []
  let mut total_iteration_allocations = 0L
  let mut total_iteration_pool_allocations = 0L
  let mut preconditioner_name_used = "None"
  let mut preconditioner_fallback_used = false
  let mut preconditioner_fallback_reason = ""
  for attempt_method in chain {
    fallback_chain_used.push(attempt_method.name())
    let usage = SolverBackendUsage::new()
    let outcome = match attempt_method {
      Pcg => {
        let preconditioner = match cached_optional {
          Some(cached) => cached.preconditioner
          None => PrecondIdentity
        }
        solver_pipeline_pcg_loop(
          self.workspace,
          kernel_config,
          scratch,
          history,
          preconditioner,
          working_a,
          working_b,
          n,
          config.tol,
          config.max_iter,
          usage,
        )
      }
      Gmres | Fgmres => {
        let preconditioner = match cached_optional {
          Some(cached) => cached.preconditioner
          None => PrecondIdentity
        }
        solver_pipeline_gmres_loop(
          self.workspace,
          kernel_config,
          scratch,
          history,
          preconditioner,
          working_a,
          working_b,
          n,
          config.restart,
          config.tol,
          config.max_iter,
          usage,
        )
      }
      Bicgstab => {
        let preconditioner = match cached_optional {
          Some(cached) => cached.preconditioner
          None => PrecondIdentity
        }
        solver_pipeline_bicgstab_loop(
          self.workspace,
          kernel_config,
          scratch,
          history,
          preconditioner,
          working_a,
          working_b,
          n,
          config.tol,
          config.max_iter,
          usage,
        )
      }
      Tfqmr =>
        solver_pipeline_tfqmr_loop(
          self.workspace,
          kernel_config,
          scratch,
          history,
          working_a,
          working_b,
          n,
          config.tol,
          config.max_iter,
          usage,
        )
      Auto =>
        // `chain` never contains Auto; defensive fallback.
        solver_pipeline_gmres_loop(
          self.workspace,
          kernel_config,
          scratch,
          history,
          PrecondIdentity,
          working_a,
          working_b,
          n,
          config.restart,
          config.tol,
          config.max_iter,
          usage,
        )
    }
    let residual_history = solver_pipeline_copy_history(
      history,
      outcome.history_count,
    )
    let relative_history = solver_pipeline_relative_history(residual_history)
    let attempt_preconditioner_name = if attempt_method == Tfqmr {
      "None"
    } else {
      match cached_optional {
        Some(cached) => cached.actual_name
        None => "Identity"
      }
    }
    let failure_reason = if outcome.converged {
      "converged"
    } else {
      outcome.failure_code.name()
    }
    attempts.push(SolverAttemptReport::{
      method_used: attempt_method.name(),
      preconditioner_name: attempt_preconditioner_name,
      backend: usage.backend_name(),
      converged: outcome.converged,
      failure_code: outcome.failure_code,
      failure_code_value: outcome.failure_code.value(),
      failure_reason,
      iterations: outcome.iterations,
      initial_residual_norm: outcome.initial_residual_norm,
      final_residual_norm: outcome.final_residual_norm,
      residual_history,
      relative_residual_history: relative_history,
    })
    total_iteration_allocations = total_iteration_allocations +
      outcome.iteration_workspace_acquires
    total_iteration_pool_allocations = total_iteration_pool_allocations +
      outcome.iteration_pool_allocations
    final_solution = outcome.solution
    final_converged = outcome.converged
    final_method_name = attempt_method.name()
    final_backend = usage.backend_name()
    final_failure_code = outcome.failure_code
    final_error = outcome.error
    final_iterations = outcome.iterations
    final_initial_residual = outcome.initial_residual_norm
    final_residual = outcome.final_residual_norm
    final_residual_history = residual_history
    final_relative_history = relative_history
    preconditioner_name_used = attempt_preconditioner_name
    match cached_optional {
      Some(cached) => {
        preconditioner_fallback_used = cached.fallback_used
        preconditioner_fallback_reason = cached.fallback_reason
      }
      None => {
        preconditioner_fallback_used = false
        preconditioner_fallback_reason = ""
      }
    }
    if outcome.converged {
      break
    }
    match outcome.failure_code {
      DimensionMismatch | StructuralSingular => break
      _ => ()
    }
  }
  if !final_converged &&
    config.method_kind == Auto &&
    config.enable_fallback &&
    n > 0 &&
    n <= SOLVER_DIRECT_FALLBACK_MAX_ROWS &&
    working_a.values.length() <= SOLVER_DIRECT_FALLBACK_MAX_NNZ {
    match self.direct_engine.lu_solve(working_a, working_b) {
      Ok(direct_solution) =>
        match
          solver_pipeline_true_residual_norm(
            working_a, working_b, direct_solution,
          ) {
          Ok(final_norm) => {
            let initial_norm = final_initial_residual
            let direct_history : Array[Double] = [final_norm]
            let direct_relative : Array[Double] = [
              if initial_norm > 0.0 {
                final_norm / initial_norm
              } else {
                0.0
              },
            ]
            attempts.push(SolverAttemptReport::{
              method_used: "SparseLU",
              preconditioner_name: "ExactLU",
              backend: "direct_sparse_lu",
              converged: true,
              failure_code: Converged,
              failure_code_value: 0,
              failure_reason: "converged",
              iterations: 0,
              initial_residual_norm: initial_norm,
              final_residual_norm: final_norm,
              residual_history: direct_history,
              relative_residual_history: direct_relative,
            })
            fallback_chain_used.push("SparseLU")
            final_solution = direct_solution
            final_converged = true
            final_method_name = "SparseLU"
            final_backend = "direct_sparse_lu"
            final_failure_code = Converged
            final_error = None
            final_iterations = 0
            final_residual = final_norm
            final_residual_history = direct_history
            final_relative_history = direct_relative
            preconditioner_name_used = "ExactLU"
            preconditioner_fallback_used = true
            let prior = preconditioner_fallback_reason
            preconditioner_fallback_reason = if prior == "" {
              "iterative chain did not converge; direct sparse LU fallback succeeded"
            } else {
              "\{prior}; iterative chain did not converge; direct sparse LU fallback succeeded"
            }
          }
          Err(_) => ()
        }
      Err(_) => ()
    }
  }
  let elapsed_ms = (@env.now() - started).to_double()
  let ws_after = self.workspace.stats()
  let symbolic_after = self.symbolic_plan.stats()
  let cache_after = self.preconditioner_cache.stats()
  let iteration_history = solver_pipeline_iteration_history(
    final_residual_history, final_relative_history,
  )
  let final_reason = if final_converged {
    "converged"
  } else {
    final_failure_code.name()
  }
  let report = SolverPipelineReport::{
    solution: final_solution,
    converged: final_converged,
    method_used: final_method_name,
    requested_method: config.method_kind,
    backend: final_backend,
    preconditioner_name: preconditioner_name_used,
    preconditioner_kind: route_decision.kind,
    preconditioner_rule: route_rule,
    preconditioner_reason: route_reason,
    preconditioner_override_used: route_decision.override_used,
    preconditioner_fallback_used,
    preconditioner_fallback_reason,
    failure_code: final_failure_code,
    failure_code_value: final_failure_code.value(),
    failure_reason: final_reason,
    error: final_error,
    iterations: final_iterations,
    matrix_nnz: a.values.length(),
    initial_residual_norm: final_initial_residual,
    final_residual_norm: final_residual,
    residual_history: final_residual_history,
    residual_history_relative: final_relative_history,
    iteration_history,
    elapsed_ms,
    attempts,
    fallback_chain_used,
    workspace_stats: ws_after,
    iteration_allocations: total_iteration_allocations,
    iteration_buffer_pool_allocations: total_iteration_pool_allocations,
    workspace_pool_allocations_delta: ws_after.pool.allocations -
    ws_before.pool.allocations,
    workspace_pool_bytes_delta: ws_after.pool.allocation_bytes -
    ws_before.pool.allocation_bytes,
    workspace_grow_delta: ws_after.grow_count - ws_before.grow_count,
    workspace_reuse_hits_delta: ws_after.reuse_hits - ws_before.reuse_hits,
    preconditioner_cache_hit: cache_after.hits > cache_before.hits,
    symbolic_plan_hits_delta: symbolic_after.hits - symbolic_before.hits,
    symbolic_plan_misses_delta: symbolic_after.misses - symbolic_before.misses,
    deterministic: config.deterministic,
    allow_simd: config.allow_simd,
    allow_parallel: config.allow_parallel,
    row_permutation_used,
    row_permutation_note,
  }
  self.solves = self.solves + 1L
  if final_converged {
    self.converged_solves = self.converged_solves + 1L
  } else {
    self.failed_solves = self.failed_solves + 1L
  }
  if chain.length() > 1 {
    self.fallback_attempts = self.fallback_attempts +
      (chain.length() - 1).to_int64()
  }
  self.total_iterations = self.total_iterations + final_iterations.to_int64()
  self.iteration_allocations = self.iteration_allocations +
    total_iteration_allocations
  report
}

///|
pub fn SolverPipelineEngine::solve(
  self : SolverPipelineEngine,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  config : SolverPipelineConfig,
) -> Result[Array[Double], @core.SparseError] {
  let report = self.solve_with_report(a, b, config)
  if report.converged {
    Ok(report.solution)
  } else {
    match report.error {
      Some(error) => Err(error)
      None => Err(@core.SparseError::NotConverged)
    }
  }
}

///|
/// Solves the same matrix for multiple right-hand sides, reusing the
/// Workspace slots, SymbolicPlan and preconditioner cache built by earlier
/// solves.
pub fn SolverPipelineEngine::solve_many_with_reports(
  self : SolverPipelineEngine,
  a : @core.SparseMatrix[Double],
  rhs : Array[Array[Double]],
  config : SolverPipelineConfig,
) -> Array[SolverPipelineReport] {
  let reports : Array[SolverPipelineReport] = []
  for column in rhs {
    reports.push(self.solve_with_report(a, column, config))
  }
  reports
}

///|
pub fn SolverPipelineEngine::solve_many(
  self : SolverPipelineEngine,
  a : @core.SparseMatrix[Double],
  rhs : Array[Array[Double]],
  config : SolverPipelineConfig,
) -> Result[Array[Array[Double]], @core.SparseError] {
  let solutions : Array[Array[Double]] = []
  for column in rhs {
    match self.solve(a, column, config) {
      Ok(value) => solutions.push(value)
      Err(error) => return Err(error)
    }
  }
  Ok(solutions)
}

///|
/// Top-level convenience wrapper constructing a fresh pipeline engine.
pub fn solver_pipeline_solve_with_report(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  config : SolverPipelineConfig,
) -> SolverPipelineReport {
  SolverPipelineEngine::new().solve_with_report(a, b, config)
}

///|
pub fn solver_pipeline_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  config : SolverPipelineConfig,
) -> Result[Array[Double], @core.SparseError] {
  SolverPipelineEngine::new().solve(a, b, config)
}
