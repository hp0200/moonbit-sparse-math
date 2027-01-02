///|
fn a3_arg_value(text : String, default_value : String) -> String {
  match text.split_once("=") {
    Some((_, value)) => value.to_owned()
    None => default_value
  }
}

///|
fn a3_arg_int(text : String, default_value : Int32) -> Int32 {
  match text.split_once("=") {
    Some((_, value)) => {
      let parsed : Int32 = @string.from_str(value) catch { _ => default_value }
      parsed
    }
    None => default_value
  }
}

///|
fn a3_arg_double(text : String, default_value : Double) -> Double {
  match text.split_once("=") {
    Some((_, value)) => {
      let parsed : Double = @string.from_str(value) catch { _ => default_value }
      parsed
    }
    None => default_value
  }
}

///|
fn a3_print_route(decision : @a3rt.PreconditionerRouteDecision) -> Unit {
  let d = decision.diagnostics
  let cond = match d.condition_estimate {
    Some(value) => value.to_string()
    None => "none"
  }
  println(
    "ROUTE kind=\{decision.kind.name()} rule=\{decision.rule} override=\{decision.override_used} symmetric=\{d.symmetric} spd=\{d.positive_definite_label} diag_dominant=\{d.diagonally_dominant} dominant_ratio=\{d.diagonally_dominant_row_ratio} density=\{d.density} cond=\{cond} cond_method=\{d.condition_estimate_method} reason=\{decision.reason}",
  )
}

///|
fn a3_true_residual(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x : Array[Double],
) -> String {
  if x.length() != b.length() {
    return "invalid_solution"
  }
  match @core.spmv(a, x) {
    Ok(ax) => {
      let mut squared = 0.0
      for index = 0; index < b.length(); index = index + 1 {
        let diff = b[index] - ax[index]
        squared = squared + diff * diff
      }
      squared.sqrt().to_string()
    }
    Err(_) => "spmv_error"
  }
}

///|
fn a3_print_report(
  label : String,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  report : @a3rt.SolverPipelineReport,
) -> Unit {
  println(
    "\{label} solution_residual=\{a3_true_residual(a, b, report.solution)}",
  )
  println(
    "\{label} converged=\{report.converged} method=\{report.method_used} backend=\{report.backend} preconditioner=\{report.preconditioner_name} route_kind=\{report.preconditioner_kind.name()} failure_code=\{report.failure_code.name()} iterations=\{report.iterations} initial_residual=\{report.initial_residual_norm} final_residual=\{report.final_residual_norm} elapsed_ms=\{report.elapsed_ms} iter_allocations=\{report.iteration_allocations} iter_pool_allocations=\{report.iteration_buffer_pool_allocations} workspace_pool_delta=\{report.workspace_pool_allocations_delta} workspace_pool_bytes_delta=\{report.workspace_pool_bytes_delta} workspace_grow_delta=\{report.workspace_grow_delta} workspace_reuse_hits_delta=\{report.workspace_reuse_hits_delta} precond_cache_hit=\{report.preconditioner_cache_hit} symbolic_hits_delta=\{report.symbolic_plan_hits_delta} symbolic_misses_delta=\{report.symbolic_plan_misses_delta} fallback_used=\{report.preconditioner_fallback_used} fallback_reason=\{report.preconditioner_fallback_reason} row_perm=\{report.row_permutation_used} row_perm_note=\{report.row_permutation_note} rule=\{report.preconditioner_rule} attempts=\{report.attempts.length()} chain=\{report.fallback_chain_used.join("->")}",
  )
  for attempt in report.attempts {
    println(
      "  ATTEMPT method=\{attempt.method_used} preconditioner=\{attempt.preconditioner_name} backend=\{attempt.backend} converged=\{attempt.converged} failure=\{attempt.failure_code.name()} iterations=\{attempt.iterations} initial=\{attempt.initial_residual_norm} final=\{attempt.final_residual_norm} history_len=\{attempt.residual_history.length()}",
    )
  }
}

///|
fn main {
  let args = @env.args()[1:]
  let positional : Array[String] = []
  let mut tol = 1.0e-8
  let mut max_iter = 300
  let mut restart = 30
  let mut method_name = "Auto"
  let mut override_name = ""
  let mut enable_fallback = true
  let mut repeat = 2
  let mut run_legacy_pcg = false
  let mut run_direct_lu = false
  let mut allow_parallel = true
  let mut threads = 0
  let mut min_parallel_work = 1_000_000L
  let mut block_size = @a3rt.AutoPreconditionerConfig::default().block_jacobi_block_size
  let mut ssor_omega = 1.0
  let mut polynomial_degree = 2
  let mut ilut_p = 5
  let mut ilut_tau = 0.01
  for arg in args {
    if arg.has_prefix("--tol=") {
      tol = a3_arg_double(arg, tol)
    } else if arg.has_prefix("--max-iter=") {
      max_iter = a3_arg_int(arg, max_iter)
    } else if arg.has_prefix("--restart=") {
      restart = a3_arg_int(arg, restart)
    } else if arg.has_prefix("--method=") {
      method_name = a3_arg_value(arg, method_name)
    } else if arg.has_prefix("--override=") {
      override_name = a3_arg_value(arg, override_name)
    } else if arg == "--no-fallback" {
      enable_fallback = false
    } else if arg.has_prefix("--repeat=") {
      repeat = a3_arg_int(arg, repeat)
    } else if arg == "--legacy-pcg" {
      run_legacy_pcg = true
    } else if arg == "--direct-lu" {
      run_direct_lu = true
    } else if arg == "--no-parallel" {
      allow_parallel = false
    } else if arg.has_prefix("--threads=") {
      threads = a3_arg_int(arg, threads)
    } else if arg.has_prefix("--min-parallel-work=") {
      min_parallel_work = @string.from_str(a3_arg_value(arg, "1000000")) catch {
        _ => min_parallel_work
      }
    } else if arg.has_prefix("--block-size=") {
      block_size = a3_arg_int(arg, block_size)
    } else if arg.has_prefix("--ssor-omega=") {
      ssor_omega = a3_arg_double(arg, ssor_omega)
    } else if arg.has_prefix("--poly-degree=") {
      polynomial_degree = a3_arg_int(arg, polynomial_degree)
    } else if arg.has_prefix("--ilut-p=") {
      ilut_p = a3_arg_int(arg, ilut_p)
    } else if arg.has_prefix("--ilut-tau=") {
      ilut_tau = a3_arg_double(arg, ilut_tau)
    } else if !arg.has_prefix("--") {
      positional.push(arg)
    }
  }
  if positional.length() == 0 {
    fail(
      "usage: arch_a3_runner <matrix.mtx> [--tol=] [--max-iter=] [--method=Auto|Pcg|Gmres|Fgmres|Bicgstab|Tfqmr] [--override=IC0|...] [--no-fallback] [--repeat=N] [--legacy-pcg]",
    )
  }
  let path = positional[0]
  let a = match @core.read_mtx(path) {
    Ok(value) => value
    Err(message) => fail("read_mtx failed: \{message}")
  }
  let rows = a.row_ptr.length() - 1
  println(
    "MATRIX path=\{path} rows=\{rows} cols=\{a.cols} nnz=\{a.values.length()}",
  )
  let method_kind = match @a3rt.solver_method_from_name(method_name) {
    Some(value) => value
    None => fail("unknown method: \{method_name}")
  }
  let mut auto_config = @a3rt.AutoPreconditionerConfig::default()
    .with_block_size(block_size)
    .with_ssor_omega(ssor_omega)
    .with_polynomial_degree(polynomial_degree)
    .with_ilut(ilut_p, ilut_tau)
  if override_name != "" {
    match @a3rt.preconditioner_kind_from_name(override_name) {
      Some(kind) => auto_config = auto_config.with_override_kind(kind)
      None => fail("unknown preconditioner override: \{override_name}")
    }
  }
  let mut config = @a3rt.SolverPipelineConfig::new(
      method_kind, tol, max_iter, restart,
    )
    .with_auto_preconditioner(auto_config)
    .with_fallback(enable_fallback)
  if !allow_parallel {
    config = config.with_allow_parallel(false)
  }
  if threads > 0 {
    config = config.with_threads(threads)
  }
  if min_parallel_work != 1_000_000L {
    config = config.with_min_parallel_work(min_parallel_work)
  }
  let route = match @a3rt.route_preconditioner(a, auto_config) {
    Ok(value) => value
    Err(_) => fail("route failed")
  }
  a3_print_route(route)
  let b = Array::make(rows, 0.0)
  for index = 0; index < rows; index = index + 1 {
    b[index] = (index % 5 - 2).to_double()
  }
  if run_legacy_pcg {
    let jacobi = match @solvers.JacobiPreconditioner::from_matrix(a) {
      Ok(value) => value
      Err(_) => fail("legacy jacobi failed")
    }
    let legacy = @solvers.pcg_solve_with_report(a, b, tol, max_iter, jacobi)
    println(
      "LEGACY_PCG converged=\{legacy.converged} preconditioner=Jacobi failure_reason=\{legacy.failure_reason} iterations=\{legacy.iterations} initial_residual=\{legacy.initial_residual_norm} final_residual=\{legacy.final_residual_norm} elapsed_ms=\{legacy.elapsed_ms}",
    )
  }
  if run_direct_lu {
    let direct = @a3rt.DirectSolverEngine::new()
    match direct.lu_factor(a) {
      Ok(info) => {
        let start = @env.now()
        match direct.lu_solve(a, b) {
          Ok(x) => {
            let us = @env.now() - start
            println(
              "DIRECT_LU ok factor_cache_hit=\{info.factor_cache_hit} factor_nnz=\{info.factor_nnz} solve_us=\{us} residual=\{a3_true_residual(a, b, x)}",
            )
          }
          Err(_) => println("DIRECT_LU solve failed")
        }
      }
      Err(_) => println("DIRECT_LU factor failed")
    }
  }
  let engine = @a3rt.SolverPipelineEngine::new()
  let first = engine.solve_with_report(a, b, config)
  a3_print_report("PIPELINE1", a, b, first)
  if repeat > 1 {
    for round = 2; round <= repeat; round = round + 1 {
      let next = engine.solve_with_report(a, b, config)
      a3_print_report("PIPELINE\{round}", a, b, next)
    }
  }
  let cache_stats = engine.preconditioner_cache_stats()
  println(
    "PRECOND_CACHE entries=\{cache_stats.entries} hits=\{cache_stats.hits} misses=\{cache_stats.misses} builds=\{cache_stats.builds} fallbacks=\{cache_stats.fallbacks} symbolic_hits=\{cache_stats.symbolic_plan_hits} symbolic_misses=\{cache_stats.symbolic_plan_misses}",
  )
  let plan_stats = engine.symbolic_plan().stats()
  println(
    "SYMBOLIC_PLAN entries=\{plan_stats.total_entries} hits=\{plan_stats.hits} misses=\{plan_stats.misses} precond_entries=\{plan_stats.preconditioner_entries}",
  )
}
