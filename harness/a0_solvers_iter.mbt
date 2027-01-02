///|
pub(all) struct A0KernelTimes {
  n : Int32
  spmv_ms : Double
  dot_ms : Double
  axpy_ms : Double
  copy_ms : Double
  norm_ms : Double
}

///|
fn a0_measure_kernel_times(
  csr : @core.SparseMatrix[Double],
  x : Array[Double],
  metrics : A0Metrics,
) -> A0KernelTimes {
  let n = csr.row_ptr.length() - 1
  let sink = [0.0]
  let spmv_f = fn() {
    let value = a0_spmv_csr(csr, x)
    if value.length() > 0 {
      sink[0] = sink[0] + value[0]
    }
  }
  let (spmv_t, _) = a0_bench(metrics, spmv_f, 20000.0, 5)
  let a = real_bench_vector(n)
  let b = real_bench_vector(n)
  let y = Array::make(n, 0.0)
  let dot_f = fn() { sink[0] = sink[0] + a0_dot(a, b) }
  let (dot_t, _) = a0_bench(metrics, dot_f, 20000.0, 5)
  let axpy_f = fn() {
    a0_axpy(0.5, a, y)
    sink[0] = sink[0] + y[0]
  }
  let (axpy_t, _) = a0_bench(metrics, axpy_f, 20000.0, 5)
  let copy_f = fn() {
    let copied = a0_vector_copy(a)
    sink[0] = sink[0] + copied[0]
  }
  let (copy_t, _) = a0_bench(metrics, copy_f, 20000.0, 5)
  let norm_f = fn() { sink[0] = sink[0] + a0_dot(a, a).sqrt() }
  let (norm_t, _) = a0_bench(metrics, norm_f, 20000.0, 5)
  let _ = sink[0]
  A0KernelTimes::{
    n,
    spmv_ms: spmv_t.median_ms,
    dot_ms: dot_t.median_ms,
    axpy_ms: axpy_t.median_ms,
    copy_ms: copy_t.median_ms,
    norm_ms: norm_t.median_ms,
  }
}

///|
priv struct A0TimedPreconditioner {
  inner : &@solvers.Preconditioner
  label : String
  calls : Array[Int32]
  apply_us : Array[Double]
}

///|
impl @solvers.Preconditioner for A0TimedPreconditioner with fn apply(
  self : A0TimedPreconditioner,
  residual : Array[Double],
) -> Array[Double] {
  let started = @bench.monotonic_clock_start()
  let applied = @solvers.Preconditioner::apply(self.inner, residual)
  let elapsed_us = @bench.monotonic_clock_end(started)
  self.calls[0] = self.calls[0] + 1
  self.apply_us[0] = self.apply_us[0] + elapsed_us
  applied
}

///|
impl @solvers.PreconditionerInfo for A0TimedPreconditioner with fn name(
  self : A0TimedPreconditioner,
) -> String {
  self.label
}

///|
fn a0_breakdown_json(
  elapsed_ms : Double,
  iterations : Int32,
  kernels : A0KernelTimes,
  spmv_calls : Int32,
  spmv_formula : String,
  dot_ops : Int64,
  axpy_ops : Int64,
  copy_ops : Int64,
  norm_ops : Int64,
  vector_formula : String,
  precond_apply_ms : Double,
  precond_apply_calls : Int32,
  format_conversion_ms : Double,
) -> @json.Json {
  let spmv_ms = spmv_calls.to_double() * kernels.spmv_ms
  let vector_ms = dot_ops.to_double() * kernels.dot_ms +
    axpy_ops.to_double() * kernels.axpy_ms +
    copy_ops.to_double() * kernels.copy_ms +
    norm_ops.to_double() * kernels.norm_ms
  let other_ms = elapsed_ms -
    spmv_ms -
    vector_ms -
    precond_apply_ms -
    format_conversion_ms
  @json.Json::object({
    "measured_wall_ms": real_bench_double_json(elapsed_ms),
    "iterations": real_bench_int_json(iterations),
    "per_iteration_ms": real_bench_double_json(
      if iterations > 0 {
        elapsed_ms / iterations.to_double()
      } else {
        0.0
      },
    ),
    "isolated_spmv_median_ms": real_bench_double_json(kernels.spmv_ms),
    "source_derived_spmv_calls": real_bench_int_json(spmv_calls),
    "source_spmv_formula": @json.Json::string(spmv_formula),
    "attributed_spmv_ms": real_bench_double_json(spmv_ms),
    "source_dot_ops": real_bench_int64_json(dot_ops),
    "source_axpy_ops": real_bench_int64_json(axpy_ops),
    "source_copy_ops": real_bench_int64_json(copy_ops),
    "source_norm_ops": real_bench_int64_json(norm_ops),
    "source_vector_formula": @json.Json::string(vector_formula),
    "isolated_vector_kernels_ms": @json.Json::object({
      "dot_ms": real_bench_double_json(kernels.dot_ms),
      "axpy_ms": real_bench_double_json(kernels.axpy_ms),
      "copy_ms": real_bench_double_json(kernels.copy_ms),
      "norm_ms": real_bench_double_json(kernels.norm_ms),
      "vector_length": real_bench_int_json(kernels.n),
    }),
    "attributed_vector_kernel_ms": real_bench_double_json(vector_ms),
    "measured_preconditioner_apply_ms": real_bench_double_json(precond_apply_ms),
    "measured_preconditioner_apply_calls": real_bench_int_json(
      precond_apply_calls,
    ),
    "format_conversion_ms": real_bench_double_json(format_conversion_ms),
    "attributed_other_control_ms": real_bench_double_json(other_ms),
    "breakdown_note": @json.Json::string(
      "Wall time, preconditioner apply time (wrapper clock), allocation counters and isolated microkernels are measured. SpMV and vector-kernel attributions multiply isolated measured medians by operation counts derived from the current library source; residual other/control captures unattributed overhead and timer noise. Solver inputs are CSR directly, so in-solver format conversion is zero (standalone conversion costs are reported under spmv.conversion).",
    ),
  })
}

///|
fn a0_pcg_scope_max_iter(rows : Int32) -> Int32 {
  if rows <= 50000 {
    3000
  } else if rows <= 500000 {
    1000
  } else {
    200
  }
}

///|
fn a0_other_scope_max_iter(rows : Int32) -> Int32 {
  if rows <= 50000 {
    300
  } else if rows <= 500000 {
    200
  } else {
    50
  }
}

///|
fn a0_run_pcg(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
  kernels : A0KernelTimes,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  if rows != csr.cols {
    return @json.Json::object({
      "solver": @json.Json::string("PCG"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string("PCG requires a square matrix"),
    })
  }
  if !spec.positive_definite {
    return @json.Json::object({
      "solver": @json.Json::string("PCG"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string(
        "PCG/Jacobi path scoped to manifest SPD matrices; non-SPD square matrices use FGMRES/GMRES/BiCGSTAB",
      ),
    })
  }
  let jacobi = match @solvers.JacobiPreconditioner::from_matrix(csr) {
    Ok(value) => value
    Err(error) =>
      return @json.Json::object({
        "solver": @json.Json::string("PCG"),
        "status": @json.Json::string("failed"),
        "error": @json.Json::string(real_bench_sparse_error_label(error)),
      })
  }
  let b = real_bench_vector(rows)
  let tol = 1.0e-8
  let max_iter = a0_pcg_scope_max_iter(rows)
  let calls = [0]
  let apply_us = [0.0]
  let timed = A0TimedPreconditioner::{
    inner: jacobi,
    label: "Jacobi",
    calls,
    apply_us,
  }
  let (report, elapsed_ms, mem) = a0_measure_call(metrics, () => {
    @solvers.pcg_solve_with_report(csr, b, tol, max_iter, timed)
  })
  let spmv_calls = report.iterations
  let dot_ops = report.iterations.to_int64() * 4L
  let axpy_ops = report.iterations.to_int64() * 3L
  let relative_residual = if report.initial_residual_norm > 0.0 {
    report.final_residual_norm / report.initial_residual_norm
  } else {
    0.0
  }
  let precond_ms = apply_us[0] / 1000.0
  @json.Json::object({
    "solver": @json.Json::string("PCG"),
    "preconditioner": @json.Json::string("Jacobi"),
    "status": @json.Json::string(
      if report.converged {
        "ok"
      } else {
        report.failure_reason
      },
    ),
    "converged": @json.Json::boolean(report.converged),
    "failure_reason": @json.Json::string(report.failure_reason),
    "error": @json.Json::string(
      match report.error {
        None => ""
        Some(error) => real_bench_sparse_error_label(error)
      },
    ),
    "tol": real_bench_double_json(tol),
    "max_iter": real_bench_int_json(max_iter),
    "iterations": real_bench_int_json(report.iterations),
    "initial_residual_norm": real_bench_double_json(
      report.initial_residual_norm,
    ),
    "final_residual_norm": real_bench_double_json(report.final_residual_norm),
    "relative_residual": real_bench_double_json(relative_residual),
    "elapsed_ms": real_bench_double_json(elapsed_ms),
    "memory": a0_mem_json(mem),
    "breakdown": a0_breakdown_json(
      elapsed_ms,
      report.iterations,
      kernels,
      spmv_calls,
      "iterations (one SpMV per completed PCG iteration; x0=0 uses b as initial residual without SpMV; source-verified)",
      dot_ops,
      axpy_ops,
      0L,
      0L,
      "iterations * (4 dot + 3 axpy-like vector passes) from pcg_solve_with_report source",
      precond_ms,
      calls[0],
      0.0,
    ),
  })
}

///|
fn a0_gmres_result_json(
  csr : @core.SparseMatrix[Double],
  b : Array[Double],
  kernels : A0KernelTimes,
  solver_label : String,
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  elapsed_ms : Double,
  mem : A0Mem,
  iterations : Int32,
  final_estimate : Double,
  solution : Array[Double],
  error_label : String,
  converged : Bool,
  precond_apply_ms : Double,
  precond_apply_calls : Int32,
  is_fgmres : Bool,
) -> @json.Json {
  let final_relative = if error_label == "" {
    match real_bench_relative_residual(csr, solution, b) {
      Ok(value) => value
      Err(_) => final_estimate
    }
  } else {
    final_estimate
  }
  let cycles = if restart > 0 {
    (iterations + restart - 1) / restart
  } else {
    0
  }
  let mut sum_pairs = 0L
  let mut remaining = iterations
  while remaining > 0 {
    let cycle_len = if remaining < restart { remaining } else { restart }
    sum_pairs = sum_pairs +
      cycle_len.to_int64() * (cycle_len.to_int64() + 1L) / 2L
    remaining = remaining - cycle_len
  }
  let spmv_calls = if is_fgmres {
    1 + cycles + iterations * 2
  } else {
    1 + cycles + iterations
  }
  let dot_ops = sum_pairs * 2L + iterations.to_int64() * 3L
  let axpy_ops = sum_pairs * 3L + iterations.to_int64() * 2L
  let copy_ops = iterations.to_int64()
  let norm_ops = iterations.to_int64() * 2L
  @json.Json::object({
    "solver": @json.Json::string(solver_label),
    "preconditioner": @json.Json::string(
      if is_fgmres {
        "Identity (flexible callback)"
      } else {
        "None"
      },
    ),
    "status": @json.Json::string(
      if converged {
        "ok"
      } else if error_label == "NotConverged" {
        "not_converged"
      } else {
        "failed"
      },
    ),
    "converged": @json.Json::boolean(converged),
    "failure_reason": @json.Json::string(
      if converged {
        "converged"
      } else if error_label == "NotConverged" {
        "not_converged"
      } else {
        error_label
      },
    ),
    "error": @json.Json::string(error_label),
    "tol": real_bench_double_json(tol),
    "restart": real_bench_int_json(restart),
    "max_iter": real_bench_int_json(max_iter),
    "iterations": real_bench_int_json(iterations),
    "restart_cycles": real_bench_int_json(cycles),
    "final_relative_residual": real_bench_double_json(final_relative),
    "residual_source": @json.Json::string(
      if converged {
        "true_residual"
      } else {
        "last_iteration_estimate"
      },
    ),
    "elapsed_ms": real_bench_double_json(elapsed_ms),
    "memory": a0_mem_json(mem),
    "breakdown": a0_breakdown_json(
      elapsed_ms,
      iterations,
      kernels,
      spmv_calls,
      if is_fgmres {
        "source-derived upper bound: 1 initial + iterations*2 (Arnoldi SpMV + true-residual SpMV) + restart_cycles end-of-cycle SpMV from fgmres_core; mid-cycle convergence skips final cycle-end SpMV"
      } else {
        "source-derived upper bound: iterations + restart_cycles end-of-cycle SpMV from gmres_solve_core (x0=0 has no initial SpMV; mid-cycle convergence skips final cycle-end SpMV)"
      },
      dot_ops,
      axpy_ops,
      copy_ops,
      norm_ops,
      "sum over cycles of 2*MGS dot/axpy passes (sum m(m+1)/2) + per-iteration solution/basis updates from source; derived formula using isolated vector kernels of length n",
      precond_apply_ms,
      precond_apply_calls,
      0.0,
    ),
  })
}

///|
fn a0_run_gmres(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
  kernels : A0KernelTimes,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  if rows != csr.cols {
    return @json.Json::object({
      "solver": @json.Json::string("GMRES"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string("GMRES requires a square matrix"),
    })
  }
  if rows > 250000 {
    return @json.Json::object({
      "solver": @json.Json::string("GMRES"),
      "status": @json.Json::string("skipped_size_guard"),
      "reason": @json.Json::string(
        "GMRES Arnoldi basis/orthogonalization size guard rows<=250000 (A0 large-matrix budget); rows=\{rows}",
      ),
    })
  }
  if spec.positive_definite {
    return @json.Json::object({
      "solver": @json.Json::string("GMRES"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string(
        "GMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG",
      ),
    })
  }
  let b = real_bench_vector(rows)
  let restart = if rows < 30 { rows } else { 30 }
  let restart = if restart <= 0 { 1 } else { restart }
  let tol = 1.0e-8
  let max_iter = 300
  let last_iter = [0]
  let last_est = [1.0]
  let solution : Array[Array[Double]?] = [None]
  let error_message = [""]
  let (_, elapsed_ms, mem) = a0_measure_call(metrics, () => {
    let result = @solvers.gmres_solve_with_callback(
      csr,
      b,
      restart,
      tol,
      max_iter,
      info => {
        last_iter[0] = info.iteration
        last_est[0] = info.relative_residual
      },
    )
    match result {
      Ok(value) => solution[0] = Some(value)
      Err(error) => error_message[0] = real_bench_sparse_error_label(error)
    }
  })
  match solution[0] {
    Some(value) =>
      a0_gmres_result_json(
        csr,
        b,
        kernels,
        "GMRES",
        restart,
        tol,
        max_iter,
        elapsed_ms,
        mem,
        last_iter[0],
        last_est[0],
        value,
        "",
        true,
        0.0,
        0,
        false,
      )
    None =>
      a0_gmres_result_json(
        csr,
        b,
        kernels,
        "GMRES",
        restart,
        tol,
        max_iter,
        elapsed_ms,
        mem,
        last_iter[0],
        last_est[0],
        [],
        error_message[0],
        false,
        0.0,
        0,
        false,
      )
  }
}

///|
fn a0_run_fgmres(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
  kernels : A0KernelTimes,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  if rows != csr.cols {
    return @json.Json::object({
      "solver": @json.Json::string("FGMRES(m)"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string("FGMRES requires a square matrix"),
    })
  }
  if rows > 250000 {
    return @json.Json::object({
      "solver": @json.Json::string("FGMRES(m)"),
      "status": @json.Json::string("skipped_size_guard"),
      "reason": @json.Json::string(
        "FGMRES dual-basis (V_m and Z_m) size guard rows<=250000 (A0 large-matrix budget); rows=\{rows}",
      ),
    })
  }
  if spec.positive_definite {
    return @json.Json::object({
      "solver": @json.Json::string("FGMRES(m)"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string(
        "FGMRES baseline scoped to non-SPD square matrices; SPD matrices use PCG",
      ),
    })
  }
  let b = real_bench_vector(rows)
  let restart = if rows < 30 { rows } else { 30 }
  let restart = if restart <= 0 { 1 } else { restart }
  let tol = 1.0e-8
  let max_iter = 300
  let apply_calls = [0]
  let apply_us = [0.0]
  let apply_z = (step : Int32, vector : Array[Double]) => {
    let _ = step
    let started = @bench.monotonic_clock_start()
    let copied = a0_vector_copy(vector)
    let elapsed_us = @bench.monotonic_clock_end(started)
    apply_calls[0] = apply_calls[0] + 1
    apply_us[0] = apply_us[0] + elapsed_us
    copied
  }
  let (report, elapsed_ms, mem) = a0_measure_call(metrics, () => {
    @solvers.fgmres_solve_flexible_with_report(
      csr, b, restart, tol, max_iter, apply_z,
    )
  })
  let error_label = match report.error {
    None => ""
    Some(error) => real_bench_sparse_error_label(error)
  }
  let solution = if report.converged { report.solution } else { [] }
  let final_est = if report.residual_history.length() > 0 {
    report.residual_history[report.residual_history.length() - 1]
  } else {
    0.0
  }
  let b_norm = a0_dot(b, b).sqrt()
  let final_estimate = if b_norm > 0.0 { final_est / b_norm } else { final_est }
  a0_gmres_result_json(
    csr,
    b,
    kernels,
    "FGMRES(m)",
    restart,
    tol,
    max_iter,
    elapsed_ms,
    mem,
    report.iterations,
    final_estimate,
    solution,
    error_label,
    report.converged,
    apply_us[0] / 1000.0,
    apply_calls[0],
    true,
  )
}

///|
fn a0_run_bicgstab(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
  kernels : A0KernelTimes,
) -> @json.Json {
  let _ = spec
  let rows = csr.row_ptr.length() - 1
  if rows != csr.cols {
    return @json.Json::object({
      "solver": @json.Json::string("BiCGSTAB"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string("BiCGSTAB requires a square matrix"),
    })
  }
  let b = real_bench_vector(rows)
  let tol = 1.0e-8
  let max_iter = a0_other_scope_max_iter(rows)
  let (report, elapsed_ms, mem) = a0_measure_call(metrics, () => {
    @solvers.bicgstab_solve_with_report(csr, b, tol, max_iter)
  })
  let relative_residual = if report.initial_residual_norm > 0.0 {
    report.final_residual_norm / report.initial_residual_norm
  } else {
    0.0
  }
  let spmv_calls = report.iterations * 2 + 1
  let dot_ops = report.iterations.to_int64() * 5L + 1L
  let axpy_ops = report.iterations.to_int64() * 4L
  @json.Json::object({
    "solver": @json.Json::string("BiCGSTAB"),
    "preconditioner": @json.Json::string("None"),
    "status": @json.Json::string(
      if report.converged {
        "ok"
      } else {
        report.failure_reason
      },
    ),
    "converged": @json.Json::boolean(report.converged),
    "failure_reason": @json.Json::string(report.failure_reason),
    "error": @json.Json::string(
      match report.error {
        None => ""
        Some(error) => real_bench_sparse_error_label(error)
      },
    ),
    "tol": real_bench_double_json(tol),
    "max_iter": real_bench_int_json(max_iter),
    "iterations": real_bench_int_json(report.iterations),
    "initial_residual_norm": real_bench_double_json(
      report.initial_residual_norm,
    ),
    "final_residual_norm": real_bench_double_json(report.final_residual_norm),
    "relative_residual": real_bench_double_json(relative_residual),
    "elapsed_ms": real_bench_double_json(elapsed_ms),
    "memory": a0_mem_json(mem),
    "breakdown": a0_breakdown_json(
      elapsed_ms,
      report.iterations,
      kernels,
      spmv_calls,
      "iterations*2 + 1 (two SpMVs per completed iteration: A*p and A*s, plus true-residual check SpMV from bicgstab_solve_core source)",
      dot_ops,
      axpy_ops,
      0L,
      0L,
      "iterations * (5 dot + 4 axpy-like passes) + initial norm from bicgstab_solve_core source (early-exit paths may use fewer SpMVs)",
      0.0,
      0,
      0.0,
    ),
  })
}
