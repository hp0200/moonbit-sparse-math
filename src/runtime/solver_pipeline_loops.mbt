///|
/// A3 zero-GC iterative solver loops. Each loop runs entirely on Workspace
/// arrays, A2 vector kernels, validated in-place SpMV and preconditioner
/// `apply_into`; the measured workspace acquire and pool allocation deltas
/// across the iteration loop are zero on a prepared workspace.

///|
const SOLVER_GMRES_BREAKDOWN_EPS : Double = 1.0e-30

///|
const SOLVER_BICGSTAB_BREAKDOWN_EPS : Double = 1.0e-300

///|
const SOLVER_TFQMR_BREAKDOWN_EPS : Double = 1.0e-300

///|
priv struct PipelineLoopOutcome {
  solution : Array[Double]
  converged : Bool
  iterations : Int32
  failure_code : SolverFailureCode
  error : @core.SparseError?
  initial_residual_norm : Double
  final_residual_norm : Double
  history_count : Int32
  iteration_workspace_acquires : Int64
  iteration_pool_allocations : Int64
}

///|
fn solver_pipeline_threshold(tol : Double, b_norm : Double) -> Double {
  let scale = if b_norm > 1.0 { b_norm } else { 1.0 }
  tol * scale
}

///|
fn solver_pipeline_copy_vec(x : Array[Double], n : Int32) -> Array[Double] {
  let out = Array::make(n, 0.0)
  for index = 0; index < n; index = index + 1 {
    out.unsafe_set(index, x.unsafe_get(index))
  }
  out
}

///|
fn solver_pipeline_history_put(
  history : SolverHistoryWorkspace,
  index : Int32,
  value : Double,
) -> Unit {
  if index >= 0 && index < history.capacity {
    history.residuals.unsafe_set(index, value)
  }
}

///|
fn solver_pipeline_loop_outcome(
  workspace : Workspace,
  x : Array[Double],
  n : Int32,
  converged : Bool,
  iterations : Int32,
  failure_code : SolverFailureCode,
  error : @core.SparseError?,
  initial_residual_norm : Double,
  final_residual_norm : Double,
  history_count : Int32,
  acquire_before : Int64,
  pool_before : Int64,
) -> PipelineLoopOutcome {
  let stats = workspace.stats()
  let solution = solver_pipeline_copy_vec(x, n)
  PipelineLoopOutcome::{
    solution,
    converged,
    iterations,
    failure_code,
    error,
    initial_residual_norm,
    final_residual_norm,
    history_count,
    iteration_workspace_acquires: stats.acquire_calls - acquire_before,
    iteration_pool_allocations: stats.pool.allocations - pool_before,
  }
}

///|
fn solver_pipeline_failure_code(error : @core.SparseError) -> SolverFailureCode {
  match error {
    @core.SparseError::DimensionMismatch => DimensionMismatch
    @core.SparseError::NumericalBreakdown => NumericalBreakdown
    @core.SparseError::NotConverged => NotConverged
    @core.SparseError::StructuralSingular => StructuralSingular
  }
}

///|
fn solver_pipeline_precond_workspace(
  workspace : Workspace,
  n : Int32,
) -> Result[(Array[Double], Array[Double]), @core.SparseError] {
  let work0 = match workspace.temp_doubles("solver.precond.work0", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let work1 = match workspace.temp_doubles("solver.precond.work1", n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok((work0, work1))
}

///|
fn solver_pipeline_apply_preconditioner(
  preconditioner : SolverPreconditioner,
  r : Array[Double],
  out : Array[Double],
  work0 : Array[Double],
  work1 : Array[Double],
  n : Int32,
) -> Result[Unit, @core.SparseError] {
  match preconditioner.apply_into(r, out, work0, work1, n) {
    Ok(_) => Ok(())
    Err(error) => Err(error)
  }
}

///|
/// Zero-GC preconditioned conjugate gradient loop.
fn solver_pipeline_pcg_loop(
  workspace : Workspace,
  config : HeroKernelConfig,
  scratch : SolverVectorScratch,
  history : SolverHistoryWorkspace,
  preconditioner : SolverPreconditioner,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  n : Int32,
  tol : Double,
  max_iter : Int32,
  usage : SolverBackendUsage,
) -> PipelineLoopOutcome {
  let ws = match workspace.prepare_solver_pcg(n) {
    Ok(value) => value
    Err(error) =>
      return PipelineLoopOutcome::{
        solution: [],
        converged: false,
        iterations: 0,
        failure_code: solver_pipeline_failure_code(error),
        error: Some(error),
        initial_residual_norm: 0.0,
        final_residual_norm: 0.0,
        history_count: 0,
        iteration_workspace_acquires: 0L,
        iteration_pool_allocations: 0L,
      }
  }
  let (work0, work1) = match solver_pipeline_precond_workspace(workspace, n) {
    Ok(value) => value
    Err(error) =>
      return PipelineLoopOutcome::{
        solution: [],
        converged: false,
        iterations: 0,
        failure_code: solver_pipeline_failure_code(error),
        error: Some(error),
        initial_residual_norm: 0.0,
        final_residual_norm: 0.0,
        history_count: 0,
        iteration_workspace_acquires: 0L,
        iteration_pool_allocations: 0L,
      }
  }
  let x = ws.x
  let r = ws.r
  let z = ws.z
  let p = ws.p
  let ap = ws.ap
  solver_vector_zero_into(x, n)
  solver_vector_copy_into(b, r, n)
  let b_norm = match solver_vector_norm2(scratch, config, usage, r, n) {
    Ok(value) => value
    Err(error) =>
      return PipelineLoopOutcome::{
        solution: solver_pipeline_copy_vec(x, n),
        converged: false,
        iterations: 0,
        failure_code: solver_pipeline_failure_code(error),
        error: Some(error),
        initial_residual_norm: 0.0,
        final_residual_norm: 0.0,
        history_count: 0,
        iteration_workspace_acquires: 0L,
        iteration_pool_allocations: 0L,
      }
  }
  let threshold = solver_pipeline_threshold(tol, b_norm)
  solver_pipeline_history_put(history, 0, b_norm)
  if b_norm <= threshold {
    return solver_pipeline_loop_outcome(
      workspace,
      x,
      n,
      true,
      0,
      Converged,
      None,
      b_norm,
      b_norm,
      1,
      0L,
      0L,
    )
  }
  match
    solver_pipeline_apply_preconditioner(preconditioner, r, z, work0, work1, n) {
    Ok(_) => ()
    Err(error) =>
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        0,
        solver_pipeline_failure_code(error),
        Some(error),
        b_norm,
        b_norm,
        1,
        0L,
        0L,
      )
  }
  solver_vector_copy_into(z, p, n)
  let mut rz = match solver_vector_dot(scratch, config, usage, r, z, n) {
    Ok(value) => value
    Err(error) =>
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        0,
        solver_pipeline_failure_code(error),
        Some(error),
        b_norm,
        b_norm,
        1,
        0L,
        0L,
      )
  }
  if !runtime_is_finite(rz) || rz <= 0.0 {
    return solver_pipeline_loop_outcome(
      workspace,
      x,
      n,
      false,
      0,
      NumericalBreakdown,
      Some(@core.SparseError::NumericalBreakdown),
      b_norm,
      b_norm,
      1,
      0L,
      0L,
    )
  }
  let before = workspace.stats()
  let acquire_before = before.acquire_calls
  let pool_before = before.pool.allocations
  let mut iteration = 0
  let mut current_norm = b_norm
  while iteration < max_iter {
    match solver_spmv_into(config, usage, a, p, ap, n) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    let pap = match solver_vector_dot(scratch, config, usage, p, ap, n) {
      Ok(value) => value
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    if !runtime_is_finite(pap) || pap <= 0.0 {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    let alpha = rz / pap
    if !runtime_is_finite(alpha) {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    match solver_vector_axpy(scratch, config, usage, alpha, p, x, x, n) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    match solver_vector_axpy(scratch, config, usage, -alpha, ap, r, r, n) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    current_norm = match solver_vector_norm2(scratch, config, usage, r, n) {
      Ok(value) => value
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    iteration = iteration + 1
    solver_pipeline_history_put(history, iteration, current_norm)
    if current_norm <= threshold {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        true,
        iteration,
        Converged,
        None,
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    match
      solver_pipeline_apply_preconditioner(
        preconditioner, r, z, work0, work1, n,
      ) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    let rz_new = match solver_vector_dot(scratch, config, usage, r, z, n) {
      Ok(value) => value
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    if !runtime_is_finite(rz_new) || rz_new <= 0.0 {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    let beta = rz_new / rz
    if !runtime_is_finite(beta) {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    match solver_vector_axpy(scratch, config, usage, beta, p, z, p, n) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    rz = rz_new
  }
  solver_pipeline_loop_outcome(
    workspace,
    x,
    n,
    false,
    max_iter,
    NotConverged,
    Some(@core.SparseError::NotConverged),
    b_norm,
    current_norm,
    max_iter + 1,
    acquire_before,
    pool_before,
  )
}

///|
fn solver_pipeline_gmres_solve_upper(
  h : Array[Double],
  m : Int32,
  used : Int32,
  g : Array[Double],
  y : Array[Double],
) -> Result[Unit, @core.SparseError] {
  let mut row = used - 1
  while row >= 0 {
    let mut sum = g[row]
    for col = row + 1; col < used; col = col + 1 {
      sum = sum - h[row * m + col] * y[col]
    }
    let diagonal = h[row * m + row]
    if !runtime_is_finite(diagonal) ||
      diagonal.abs() <= SOLVER_GMRES_BREAKDOWN_EPS {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let value = sum / diagonal
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    y[row] = value
    row = row - 1
  }
  Ok(())
}

///|
/// Zero-GC GMRES/FGMRES(m) loop with right preconditioning and true-residual
/// history. Both GMRES and FGMRES share this flexible Arnoldi basis because
/// the preconditioner `apply_into` is deterministic and fixed per solve.
fn solver_pipeline_gmres_loop(
  workspace : Workspace,
  config : HeroKernelConfig,
  scratch : SolverVectorScratch,
  history : SolverHistoryWorkspace,
  preconditioner : SolverPreconditioner,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  n : Int32,
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  usage : SolverBackendUsage,
) -> PipelineLoopOutcome {
  let mut m = if restart < n { restart } else { n }
  if m < 1 {
    m = 1
  }
  let gs = match workspace.prepare_solver_gmres(n, m) {
    Ok(value) => value
    Err(error) =>
      return PipelineLoopOutcome::{
        solution: [],
        converged: false,
        iterations: 0,
        failure_code: solver_pipeline_failure_code(error),
        error: Some(error),
        initial_residual_norm: 0.0,
        final_residual_norm: 0.0,
        history_count: 0,
        iteration_workspace_acquires: 0L,
        iteration_pool_allocations: 0L,
      }
  }
  let (work0, work1) = match solver_pipeline_precond_workspace(workspace, n) {
    Ok(value) => value
    Err(error) =>
      return PipelineLoopOutcome::{
        solution: [],
        converged: false,
        iterations: 0,
        failure_code: solver_pipeline_failure_code(error),
        error: Some(error),
        initial_residual_norm: 0.0,
        final_residual_norm: 0.0,
        history_count: 0,
        iteration_workspace_acquires: 0L,
        iteration_pool_allocations: 0L,
      }
  }
  let x = gs.x
  let trial = gs.trial
  let r = gs.r
  let w = gs.w
  let ax = gs.ax
  let h = gs.h
  let cs = gs.cs
  let sn = gs.sn
  let g = gs.g
  let y = gs.y
  solver_vector_zero_into(x, n)
  let b_norm = match solver_vector_norm2(scratch, config, usage, b, n) {
    Ok(value) => value
    Err(error) =>
      return PipelineLoopOutcome::{
        solution: [],
        converged: false,
        iterations: 0,
        failure_code: solver_pipeline_failure_code(error),
        error: Some(error),
        initial_residual_norm: 0.0,
        final_residual_norm: 0.0,
        history_count: 0,
        iteration_workspace_acquires: 0L,
        iteration_pool_allocations: 0L,
      }
  }
  let threshold = solver_pipeline_threshold(tol, b_norm)
  solver_pipeline_history_put(history, 0, b_norm)
  if b_norm <= threshold {
    let solution = solver_pipeline_copy_vec(x, n)
    return PipelineLoopOutcome::{
      solution,
      converged: true,
      iterations: 0,
      failure_code: Converged,
      error: None,
      initial_residual_norm: b_norm,
      final_residual_norm: b_norm,
      history_count: 1,
      iteration_workspace_acquires: 0L,
      iteration_pool_allocations: 0L,
    }
  }
  let before = workspace.stats()
  let acquire_before = before.acquire_calls
  let pool_before = before.pool.allocations
  let h_needed = (m + 1) * m
  let mut total_iterations = 0
  let mut x_initialized = false
  let mut current_norm = b_norm
  while total_iterations < max_iter {
    let beta = if !x_initialized {
      solver_vector_copy_into(b, r, n)
      b_norm
    } else {
      match solver_residual_norm(config, scratch, usage, a, b, x, ax, r, n) {
        Ok(value) => value
        Err(error) =>
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            total_iterations,
            solver_pipeline_failure_code(error),
            Some(error),
            b_norm,
            current_norm,
            total_iterations + 1,
            acquire_before,
            pool_before,
          )
      }
    }
    current_norm = beta
    if beta <= threshold {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        true,
        total_iterations,
        Converged,
        None,
        b_norm,
        beta,
        total_iterations + 1,
        acquire_before,
        pool_before,
      )
    }
    if !runtime_is_finite(beta) {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        total_iterations,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        beta,
        total_iterations + 1,
        acquire_before,
        pool_before,
      )
    }
    let basis0 = gs.basis[0]
    for index = 0; index < n; index = index + 1 {
      basis0[index] = r[index] / beta
    }
    for index = 0; index < h_needed; index = index + 1 {
      h.unsafe_set(index, 0.0)
    }
    for index = 0; index < m; index = index + 1 {
      cs.unsafe_set(index, 0.0)
      sn.unsafe_set(index, 0.0)
    }
    for index = 0; index <= m; index = index + 1 {
      g.unsafe_set(index, 0.0)
    }
    g.unsafe_set(0, beta)
    x_initialized = true
    let mut used = 0
    let mut inner = 0
    let mut breakdown = false
    while inner < m && total_iterations < max_iter {
      let basis_j = gs.basis[inner]
      let z_j = gs.z_basis[inner]
      match
        solver_pipeline_apply_preconditioner(
          preconditioner, basis_j, z_j, work0, work1, n,
        ) {
        Ok(_) => ()
        Err(error) =>
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            total_iterations,
            solver_pipeline_failure_code(error),
            Some(error),
            b_norm,
            current_norm,
            total_iterations + 1,
            acquire_before,
            pool_before,
          )
      }
      match solver_spmv_into(config, usage, a, z_j, w, n) {
        Ok(_) => ()
        Err(error) =>
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            total_iterations,
            solver_pipeline_failure_code(error),
            Some(error),
            b_norm,
            current_norm,
            total_iterations + 1,
            acquire_before,
            pool_before,
          )
      }
      for previous = 0; previous <= inner; previous = previous + 1 {
        let coefficient = match
          solver_vector_dot(scratch, config, usage, w, gs.basis[previous], n) {
          Ok(value) => value
          Err(error) =>
            return solver_pipeline_loop_outcome(
              workspace,
              x,
              n,
              false,
              total_iterations,
              solver_pipeline_failure_code(error),
              Some(error),
              b_norm,
              current_norm,
              total_iterations + 1,
              acquire_before,
              pool_before,
            )
        }
        h.unsafe_set(previous * m + inner, coefficient)
        match
          solver_vector_axpy(
            scratch,
            config,
            usage,
            -coefficient,
            gs.basis[previous],
            w,
            w,
            n,
          ) {
          Ok(_) => ()
          Err(error) =>
            return solver_pipeline_loop_outcome(
              workspace,
              x,
              n,
              false,
              total_iterations,
              solver_pipeline_failure_code(error),
              Some(error),
              b_norm,
              current_norm,
              total_iterations + 1,
              acquire_before,
              pool_before,
            )
        }
      }
      for previous = 0; previous <= inner; previous = previous + 1 {
        let correction = match
          solver_vector_dot(scratch, config, usage, w, gs.basis[previous], n) {
          Ok(value) => value
          Err(error) =>
            return solver_pipeline_loop_outcome(
              workspace,
              x,
              n,
              false,
              total_iterations,
              solver_pipeline_failure_code(error),
              Some(error),
              b_norm,
              current_norm,
              total_iterations + 1,
              acquire_before,
              pool_before,
            )
        }
        if correction != 0.0 {
          let position = previous * m + inner
          let updated = h.unsafe_get(position) + correction
          h.unsafe_set(position, updated)
          match
            solver_vector_axpy(
              scratch,
              config,
              usage,
              -correction,
              gs.basis[previous],
              w,
              w,
              n,
            ) {
            Ok(_) => ()
            Err(error) =>
              return solver_pipeline_loop_outcome(
                workspace,
                x,
                n,
                false,
                total_iterations,
                solver_pipeline_failure_code(error),
                Some(error),
                b_norm,
                current_norm,
                total_iterations + 1,
                acquire_before,
                pool_before,
              )
          }
        }
      }
      let next_norm = match solver_vector_norm2(scratch, config, usage, w, n) {
        Ok(value) => value
        Err(error) =>
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            total_iterations,
            solver_pipeline_failure_code(error),
            Some(error),
            b_norm,
            current_norm,
            total_iterations + 1,
            acquire_before,
            pool_before,
          )
      }
      h.unsafe_set((inner + 1) * m + inner, next_norm)
      total_iterations = total_iterations + 1
      for previous = 0; previous < inner; previous = previous + 1 {
        let upper = h.unsafe_get(previous * m + inner)
        let lower = h.unsafe_get((previous + 1) * m + inner)
        h.unsafe_set(
          previous * m + inner,
          cs[previous] * upper + sn[previous] * lower,
        )
        h.unsafe_set(
          (previous + 1) * m + inner,
          -sn[previous] * upper + cs[previous] * lower,
        )
      }
      let diagonal = h.unsafe_get(inner * m + inner)
      let below = h.unsafe_get((inner + 1) * m + inner)
      let rotation_norm = (diagonal * diagonal + below * below).sqrt()
      if !runtime_is_finite(rotation_norm) {
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          total_iterations,
          NumericalBreakdown,
          Some(@core.SparseError::NumericalBreakdown),
          b_norm,
          current_norm,
          total_iterations + 1,
          acquire_before,
          pool_before,
        )
      }
      if rotation_norm <= SOLVER_GMRES_BREAKDOWN_EPS {
        cs.unsafe_set(inner, 1.0)
        sn.unsafe_set(inner, 0.0)
        h.unsafe_set(inner * m + inner, diagonal)
        h.unsafe_set((inner + 1) * m + inner, 0.0)
      } else {
        cs.unsafe_set(inner, diagonal / rotation_norm)
        sn.unsafe_set(inner, below / rotation_norm)
        h.unsafe_set(inner * m + inner, rotation_norm)
        h.unsafe_set((inner + 1) * m + inner, 0.0)
      }
      let old_g = g.unsafe_get(inner)
      g.unsafe_set(inner, cs[inner] * old_g)
      g.unsafe_set(inner + 1, -sn[inner] * old_g)
      used = inner + 1
      match solver_pipeline_gmres_solve_upper(h, m, used, g, y) {
        Ok(_) => ()
        Err(error) =>
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            total_iterations,
            solver_pipeline_failure_code(error),
            Some(error),
            b_norm,
            current_norm,
            total_iterations + 1,
            acquire_before,
            pool_before,
          )
      }
      // trial = x_cycle + sum_i y_i z_i; x_cycle stays unchanged until the
      // end of this restart cycle (or convergence).
      solver_vector_copy_into(x, trial, n)
      for coefficient_index = 0
          coefficient_index < used
          coefficient_index = coefficient_index + 1 {
        let coefficient = y[coefficient_index]
        if !runtime_is_finite(coefficient) {
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            total_iterations,
            NumericalBreakdown,
            Some(@core.SparseError::NumericalBreakdown),
            b_norm,
            current_norm,
            total_iterations + 1,
            acquire_before,
            pool_before,
          )
        }
        match
          solver_vector_axpy(
            scratch,
            config,
            usage,
            coefficient,
            gs.z_basis[coefficient_index],
            trial,
            trial,
            n,
          ) {
          Ok(_) => ()
          Err(error) =>
            return solver_pipeline_loop_outcome(
              workspace,
              x,
              n,
              false,
              total_iterations,
              solver_pipeline_failure_code(error),
              Some(error),
              b_norm,
              current_norm,
              total_iterations + 1,
              acquire_before,
              pool_before,
            )
        }
      }
      let true_norm = match
        solver_residual_norm(config, scratch, usage, a, b, trial, ax, r, n) {
        Ok(value) => value
        Err(error) =>
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            total_iterations,
            solver_pipeline_failure_code(error),
            Some(error),
            b_norm,
            current_norm,
            total_iterations + 1,
            acquire_before,
            pool_before,
          )
      }
      current_norm = true_norm
      solver_pipeline_history_put(history, total_iterations, true_norm)
      if true_norm <= threshold {
        solver_vector_copy_into(trial, x, n)
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          true,
          total_iterations,
          Converged,
          None,
          b_norm,
          true_norm,
          total_iterations + 1,
          acquire_before,
          pool_before,
        )
      }
      if next_norm <= SOLVER_GMRES_BREAKDOWN_EPS {
        solver_vector_copy_into(trial, x, n)
        breakdown = true
        break
      }
      let basis_next = gs.basis[inner + 1]
      for index = 0; index < n; index = index + 1 {
        basis_next[index] = w[index] / next_norm
      }
      inner = inner + 1
    }
    if !breakdown && used > 0 {
      solver_vector_copy_into(trial, x, n)
    }
    if breakdown {
      break
    }
    if inner == 0 && total_iterations >= max_iter {
      break
    }
  }
  if current_norm <= threshold {
    return solver_pipeline_loop_outcome(
      workspace,
      x,
      n,
      true,
      total_iterations,
      Converged,
      None,
      b_norm,
      current_norm,
      total_iterations + 1,
      acquire_before,
      pool_before,
    )
  }
  if total_iterations >= max_iter {
    solver_pipeline_loop_outcome(
      workspace,
      x,
      n,
      false,
      total_iterations,
      NotConverged,
      Some(@core.SparseError::NotConverged),
      b_norm,
      current_norm,
      total_iterations + 1,
      acquire_before,
      pool_before,
    )
  } else {
    solver_pipeline_loop_outcome(
      workspace,
      x,
      n,
      false,
      total_iterations,
      NumericalBreakdown,
      Some(@core.SparseError::NumericalBreakdown),
      b_norm,
      current_norm,
      total_iterations + 1,
      acquire_before,
      pool_before,
    )
  }
}

///|
/// Zero-GC right-preconditioned BiCGSTAB loop.
fn solver_pipeline_bicgstab_loop(
  workspace : Workspace,
  config : HeroKernelConfig,
  scratch : SolverVectorScratch,
  history : SolverHistoryWorkspace,
  preconditioner : SolverPreconditioner,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  n : Int32,
  tol : Double,
  max_iter : Int32,
  usage : SolverBackendUsage,
) -> PipelineLoopOutcome {
  let ws = match workspace.prepare_solver_bicgstab(n) {
    Ok(value) => value
    Err(error) =>
      return PipelineLoopOutcome::{
        solution: [],
        converged: false,
        iterations: 0,
        failure_code: solver_pipeline_failure_code(error),
        error: Some(error),
        initial_residual_norm: 0.0,
        final_residual_norm: 0.0,
        history_count: 0,
        iteration_workspace_acquires: 0L,
        iteration_pool_allocations: 0L,
      }
  }
  let (work0, work1) = match solver_pipeline_precond_workspace(workspace, n) {
    Ok(value) => value
    Err(error) =>
      return PipelineLoopOutcome::{
        solution: [],
        converged: false,
        iterations: 0,
        failure_code: solver_pipeline_failure_code(error),
        error: Some(error),
        initial_residual_norm: 0.0,
        final_residual_norm: 0.0,
        history_count: 0,
        iteration_workspace_acquires: 0L,
        iteration_pool_allocations: 0L,
      }
  }
  let x = ws.x
  let r = ws.r
  let r_hat = ws.r_hat
  let p = ws.p
  let v = ws.v
  let s = ws.s
  let t = ws.t
  let ph = ws.ph
  let sh = ws.sh
  let ax = ws.ax
  solver_vector_zero_into(x, n)
  solver_vector_copy_into(b, r, n)
  solver_vector_copy_into(b, r_hat, n)
  solver_vector_zero_into(p, n)
  solver_vector_zero_into(v, n)
  let b_norm = match solver_vector_norm2(scratch, config, usage, b, n) {
    Ok(value) => value
    Err(error) =>
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        0,
        solver_pipeline_failure_code(error),
        Some(error),
        0.0,
        0.0,
        0,
        0L,
        0L,
      )
  }
  let threshold = solver_pipeline_threshold(tol, b_norm)
  solver_pipeline_history_put(history, 0, b_norm)
  if b_norm <= threshold {
    return solver_pipeline_loop_outcome(
      workspace,
      x,
      n,
      true,
      0,
      Converged,
      None,
      b_norm,
      b_norm,
      1,
      0L,
      0L,
    )
  }
  let before = workspace.stats()
  let acquire_before = before.acquire_calls
  let pool_before = before.pool.allocations
  let mut rho_prev = 1.0
  let mut alpha_prev = 1.0
  let mut omega_prev = 1.0
  let mut iteration = 0
  let mut current_norm = b_norm
  while iteration < max_iter {
    let rho = match solver_vector_dot(scratch, config, usage, r_hat, r, n) {
      Ok(value) => value
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    if !runtime_is_finite(rho) || rho.abs() <= SOLVER_BICGSTAB_BREAKDOWN_EPS {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    if iteration == 0 {
      solver_vector_copy_into(r, p, n)
    } else {
      if !runtime_is_finite(omega_prev) ||
        omega_prev.abs() <= SOLVER_BICGSTAB_BREAKDOWN_EPS {
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          NumericalBreakdown,
          Some(@core.SparseError::NumericalBreakdown),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
      }
      let beta = rho / rho_prev * (alpha_prev / omega_prev)
      if !runtime_is_finite(beta) {
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          NumericalBreakdown,
          Some(@core.SparseError::NumericalBreakdown),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
      }
      for index = 0; index < n; index = index + 1 {
        let value = r[index] + beta * (p[index] - omega_prev * v[index])
        if !runtime_is_finite(value) {
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            iteration,
            NumericalBreakdown,
            Some(@core.SparseError::NumericalBreakdown),
            b_norm,
            current_norm,
            iteration + 1,
            acquire_before,
            pool_before,
          )
        }
        p[index] = value
      }
    }
    match
      solver_pipeline_apply_preconditioner(
        preconditioner, p, ph, work0, work1, n,
      ) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    match solver_spmv_into(config, usage, a, ph, v, n) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    let denominator = match
      solver_vector_dot(scratch, config, usage, r_hat, v, n) {
      Ok(value) => value
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    if !runtime_is_finite(denominator) ||
      denominator.abs() <= SOLVER_BICGSTAB_BREAKDOWN_EPS {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    let alpha = rho / denominator
    if !runtime_is_finite(alpha) {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    match solver_vector_axpy(scratch, config, usage, -alpha, v, r, s, n) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    let s_norm = match solver_vector_norm2(scratch, config, usage, s, n) {
      Ok(value) => value
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    if s_norm <= threshold {
      match solver_vector_axpy(scratch, config, usage, alpha, ph, x, x, n) {
        Ok(_) => ()
        Err(error) =>
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            iteration,
            solver_pipeline_failure_code(error),
            Some(error),
            b_norm,
            current_norm,
            iteration + 1,
            acquire_before,
            pool_before,
          )
      }
      let actual_norm = match
        solver_residual_norm(config, scratch, usage, a, b, x, ax, t, n) {
        Ok(value) => value
        Err(error) =>
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            iteration,
            solver_pipeline_failure_code(error),
            Some(error),
            b_norm,
            current_norm,
            iteration + 1,
            acquire_before,
            pool_before,
          )
      }
      let completed = iteration + 1
      solver_pipeline_history_put(history, completed, actual_norm)
      if actual_norm <= threshold {
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          true,
          completed,
          Converged,
          None,
          b_norm,
          actual_norm,
          completed + 1,
          acquire_before,
          pool_before,
        )
      }
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        completed,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        actual_norm,
        completed + 1,
        acquire_before,
        pool_before,
      )
    }
    match
      solver_pipeline_apply_preconditioner(
        preconditioner, s, sh, work0, work1, n,
      ) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    match solver_spmv_into(config, usage, a, sh, t, n) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    let tt = match solver_vector_dot(scratch, config, usage, t, t, n) {
      Ok(value) => value
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    if !runtime_is_finite(tt) || tt.abs() <= SOLVER_BICGSTAB_BREAKDOWN_EPS {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    let ts = match solver_vector_dot(scratch, config, usage, t, s, n) {
      Ok(value) => value
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    if !runtime_is_finite(ts) {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    let omega = ts / tt
    if !runtime_is_finite(omega) || omega.abs() <= SOLVER_BICGSTAB_BREAKDOWN_EPS {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    match solver_vector_axpy(scratch, config, usage, alpha, ph, x, x, n) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    match solver_vector_axpy(scratch, config, usage, omega, sh, x, x, n) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    match solver_vector_axpy(scratch, config, usage, -omega, t, s, r, n) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    iteration = iteration + 1
    let actual_norm = match
      solver_residual_norm(config, scratch, usage, a, b, x, ax, t, n) {
      Ok(value) => value
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    current_norm = actual_norm
    solver_pipeline_history_put(history, iteration, actual_norm)
    if actual_norm <= threshold {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        true,
        iteration,
        Converged,
        None,
        b_norm,
        actual_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    rho_prev = rho
    alpha_prev = alpha
    omega_prev = omega
  }
  solver_pipeline_loop_outcome(
    workspace,
    x,
    n,
    false,
    max_iter,
    NotConverged,
    Some(@core.SparseError::NotConverged),
    b_norm,
    current_norm,
    max_iter + 1,
    acquire_before,
    pool_before,
  )
}

///|
/// Zero-GC TFQMR loop (unpreconditioned; used as final fallback).
fn solver_pipeline_tfqmr_loop(
  workspace : Workspace,
  config : HeroKernelConfig,
  scratch : SolverVectorScratch,
  history : SolverHistoryWorkspace,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  n : Int32,
  tol : Double,
  max_iter : Int32,
  usage : SolverBackendUsage,
) -> PipelineLoopOutcome {
  let ws = match workspace.prepare_solver_tfqmr(n) {
    Ok(value) => value
    Err(error) =>
      return PipelineLoopOutcome::{
        solution: [],
        converged: false,
        iterations: 0,
        failure_code: solver_pipeline_failure_code(error),
        error: Some(error),
        initial_residual_norm: 0.0,
        final_residual_norm: 0.0,
        history_count: 0,
        iteration_workspace_acquires: 0L,
        iteration_pool_allocations: 0L,
      }
  }
  let x = ws.x
  let rstar = ws.rstar
  let u = ws.u
  let w = ws.w
  let uhat = ws.uhat
  let v = ws.v
  let d = ws.d
  let ax = ws.ax
  let u_next = ws.u_next
  let tmp_u = ws.tmp_u
  let tmp_v = ws.tmp_v
  let au = ws.au
  solver_vector_zero_into(x, n)
  solver_vector_copy_into(b, rstar, n)
  solver_vector_copy_into(b, u, n)
  solver_vector_copy_into(b, w, n)
  let b_norm = match solver_vector_norm2(scratch, config, usage, b, n) {
    Ok(value) => value
    Err(error) =>
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        0,
        solver_pipeline_failure_code(error),
        Some(error),
        0.0,
        0.0,
        0,
        0L,
        0L,
      )
  }
  let threshold = solver_pipeline_threshold(tol, b_norm)
  solver_pipeline_history_put(history, 0, b_norm)
  if b_norm <= threshold {
    return solver_pipeline_loop_outcome(
      workspace,
      x,
      n,
      true,
      0,
      Converged,
      None,
      b_norm,
      b_norm,
      1,
      0L,
      0L,
    )
  }
  match solver_spmv_into(config, usage, a, u, v, n) {
    Ok(_) => ()
    Err(error) =>
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        0,
        solver_pipeline_failure_code(error),
        Some(error),
        b_norm,
        b_norm,
        1,
        0L,
        0L,
      )
  }
  solver_vector_copy_into(v, uhat, n)
  solver_vector_zero_into(d, n)
  let before = workspace.stats()
  let acquire_before = before.acquire_calls
  let pool_before = before.pool.allocations
  let mut rho = match
    solver_vector_dot(scratch, config, usage, rstar, rstar, n) {
    Ok(value) => value
    Err(error) =>
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        0,
        solver_pipeline_failure_code(error),
        Some(error),
        b_norm,
        b_norm,
        1,
        acquire_before,
        pool_before,
      )
  }
  let mut rho_last = rho
  let mut tau = b_norm
  let mut theta = 0.0
  let mut eta = 0.0
  let mut alpha = 0.0
  let mut iteration = 0
  let mut current_norm = b_norm
  while iteration < max_iter {
    let even = iteration % 2 == 0
    if even {
      let vtrstar = match
        solver_vector_dot(scratch, config, usage, rstar, v, n) {
        Ok(value) => value
        Err(error) =>
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            iteration,
            solver_pipeline_failure_code(error),
            Some(error),
            b_norm,
            current_norm,
            iteration + 1,
            acquire_before,
            pool_before,
          )
      }
      if !runtime_is_finite(vtrstar) ||
        vtrstar.abs() <= SOLVER_TFQMR_BREAKDOWN_EPS {
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          NumericalBreakdown,
          Some(@core.SparseError::NumericalBreakdown),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
      }
      alpha = rho / vtrstar
      if !runtime_is_finite(alpha) || alpha.abs() <= SOLVER_TFQMR_BREAKDOWN_EPS {
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          NumericalBreakdown,
          Some(@core.SparseError::NumericalBreakdown),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
      }
      match
        solver_vector_axpy(scratch, config, usage, -alpha, v, u, u_next, n) {
        Ok(_) => ()
        Err(error) =>
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            iteration,
            solver_pipeline_failure_code(error),
            Some(error),
            b_norm,
            current_norm,
            iteration + 1,
            acquire_before,
            pool_before,
          )
      }
    }
    match solver_vector_axpy(scratch, config, usage, -alpha, uhat, w, w, n) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    let d_factor = theta * theta / alpha * eta
    if !runtime_is_finite(d_factor) {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    for index = 0; index < n; index = index + 1 {
      let value = u[index] + d_factor * d[index]
      if !runtime_is_finite(value) {
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          NumericalBreakdown,
          Some(@core.SparseError::NumericalBreakdown),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
      }
      d[index] = value
    }
    if !runtime_is_finite(tau) || tau <= SOLVER_TFQMR_BREAKDOWN_EPS {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    let w_norm = match solver_vector_norm2(scratch, config, usage, w, n) {
      Ok(value) => value
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    theta = w_norm / tau
    if !runtime_is_finite(theta) {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    let c = (1.0 / (1.0 + theta * theta)).sqrt()
    if !runtime_is_finite(c) {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    tau = tau * theta * c
    eta = c * c * alpha
    if !runtime_is_finite(tau) || !runtime_is_finite(eta) {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        false,
        iteration,
        NumericalBreakdown,
        Some(@core.SparseError::NumericalBreakdown),
        b_norm,
        current_norm,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    match solver_vector_axpy(scratch, config, usage, eta, d, x, x, n) {
      Ok(_) => ()
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    iteration = iteration + 1
    let true_res = match
      solver_residual_norm(config, scratch, usage, a, b, x, ax, tmp_u, n) {
      Ok(value) => value
      Err(error) =>
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          solver_pipeline_failure_code(error),
          Some(error),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
    }
    current_norm = true_res
    solver_pipeline_history_put(history, iteration, true_res)
    if true_res <= threshold {
      return solver_pipeline_loop_outcome(
        workspace,
        x,
        n,
        true,
        iteration,
        Converged,
        None,
        b_norm,
        true_res,
        iteration + 1,
        acquire_before,
        pool_before,
      )
    }
    if !even {
      if !runtime_is_finite(rho_last) ||
        rho_last.abs() <= SOLVER_TFQMR_BREAKDOWN_EPS {
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          NumericalBreakdown,
          Some(@core.SparseError::NumericalBreakdown),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
      }
      let rho_new = match
        solver_vector_dot(scratch, config, usage, rstar, w, n) {
        Ok(value) => value
        Err(error) =>
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            iteration,
            solver_pipeline_failure_code(error),
            Some(error),
            b_norm,
            current_norm,
            iteration + 1,
            acquire_before,
            pool_before,
          )
      }
      if !runtime_is_finite(rho_new) {
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          NumericalBreakdown,
          Some(@core.SparseError::NumericalBreakdown),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
      }
      let beta = rho_new / rho_last
      if !runtime_is_finite(beta) {
        return solver_pipeline_loop_outcome(
          workspace,
          x,
          n,
          false,
          iteration,
          NumericalBreakdown,
          Some(@core.SparseError::NumericalBreakdown),
          b_norm,
          current_norm,
          iteration + 1,
          acquire_before,
          pool_before,
        )
      }
      let beta_sq = beta * beta
      for index = 0; index < n; index = index + 1 {
        let updated_u = w[index] + beta * u[index]
        let updated_v = beta * uhat[index] + beta_sq * v[index]
        if !runtime_is_finite(updated_u) || !runtime_is_finite(updated_v) {
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            iteration,
            NumericalBreakdown,
            Some(@core.SparseError::NumericalBreakdown),
            b_norm,
            current_norm,
            iteration + 1,
            acquire_before,
            pool_before,
          )
        }
        tmp_u[index] = updated_u
        tmp_v[index] = updated_v
      }
      match solver_spmv_into(config, usage, a, tmp_u, au, n) {
        Ok(_) => ()
        Err(error) =>
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            iteration,
            solver_pipeline_failure_code(error),
            Some(error),
            b_norm,
            current_norm,
            iteration + 1,
            acquire_before,
            pool_before,
          )
      }
      for index = 0; index < n; index = index + 1 {
        let updated_v = tmp_v[index] + au[index]
        if !runtime_is_finite(updated_v) {
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            iteration,
            NumericalBreakdown,
            Some(@core.SparseError::NumericalBreakdown),
            b_norm,
            current_norm,
            iteration + 1,
            acquire_before,
            pool_before,
          )
        }
        tmp_v[index] = updated_v
      }
      solver_vector_copy_into(tmp_u, u, n)
      solver_vector_copy_into(tmp_v, v, n)
      solver_vector_copy_into(au, uhat, n)
      rho = rho_new
    } else {
      match solver_spmv_into(config, usage, a, u_next, au, n) {
        Ok(_) => ()
        Err(error) =>
          return solver_pipeline_loop_outcome(
            workspace,
            x,
            n,
            false,
            iteration,
            solver_pipeline_failure_code(error),
            Some(error),
            b_norm,
            current_norm,
            iteration + 1,
            acquire_before,
            pool_before,
          )
      }
      solver_vector_copy_into(au, uhat, n)
      solver_vector_copy_into(u_next, u, n)
      rho_last = rho
    }
  }
  solver_pipeline_loop_outcome(
    workspace,
    x,
    n,
    false,
    max_iter,
    NotConverged,
    Some(@core.SparseError::NotConverged),
    b_norm,
    current_norm,
    max_iter + 1,
    acquire_before,
    pool_before,
  )
}
