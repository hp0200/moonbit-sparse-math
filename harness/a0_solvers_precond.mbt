///|
fn[P : @solvers.Preconditioner] a0_precond_apply_measure(
  metrics : A0Metrics,
  preconditioner : P,
  residual : Array[Double],
) -> (A0Timing, A0Mem, Bool) {
  let finite = [true]
  let sink = [0.0]
  let f = fn() {
    let applied = @solvers.Preconditioner::apply(preconditioner, residual)
    if applied.length() > 0 {
      sink[0] = sink[0] + applied[0]
    }
    if applied.length() != residual.length() {
      finite[0] = false
    } else {
      for value in applied {
        if !a0_is_finite(value) {
          finite[0] = false
        }
      }
    }
  }
  let (timing, mem) = a0_bench(metrics, f, 20000.0, 5)
  let _ = sink[0]
  (timing, mem, finite[0])
}

///|
fn a0_precond_json_apply(
  name : String,
  build_ms : Double,
  build_mem : A0Mem,
  apply_timing : A0Timing,
  apply_mem : A0Mem,
  factor_nnz : Int32,
  finite : Bool,
) -> @json.Json {
  @json.Json::object({
    "name": @json.Json::string(name),
    "status": @json.Json::string(if finite { "ok" } else { "failed" }),
    "build_time_ms": real_bench_double_json(build_ms),
    "build_memory": a0_mem_json(build_mem),
    "apply": a0_case_json(apply_timing, apply_mem),
    "factor_nnz": real_bench_int_json(factor_nnz),
  })
}

///|
fn a0_precond_error_json(
  name : String,
  error : @core.SparseError,
) -> @json.Json {
  @json.Json::object({
    "name": @json.Json::string(name),
    "status": @json.Json::string("failed"),
    "error": @json.Json::string(real_bench_sparse_error_label(error)),
  })
}

///|
fn a0_preconditioners_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  if rows != csr.cols {
    return @json.Json::object({
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string("preconditioners require a square matrix"),
    })
  }
  let r = real_bench_vector(rows)
  let items : Array[@json.Json] = []
  let small_scope = rows <= 12000
  let identity = @solvers.IdentityPreconditioner::new()
  let (apply_t, apply_m, finite) = a0_precond_apply_measure(
    metrics, identity, r,
  )
  items.push(
    a0_precond_json_apply(
      "Identity",
      0.0,
      a0_empty_mem(),
      apply_t,
      apply_m,
      0,
      finite,
    ),
  )
  let (jacobi_result, jac_build_ms, jac_build_mem) = a0_measure_call(metrics, () => {
    @solvers.JacobiPreconditioner::from_matrix(csr)
  })
  match jacobi_result {
    Err(error) => items.push(a0_precond_error_json("Jacobi", error))
    Ok(value) => {
      let (apply_t, apply_m, finite) = a0_precond_apply_measure(
        metrics, value, r,
      )
      items.push(
        a0_precond_json_apply(
          "Jacobi", jac_build_ms, jac_build_mem, apply_t, apply_m, rows, finite,
        ),
      )
    }
  }
  let (ssor_result, ssor_build_ms, ssor_build_mem) = a0_measure_call(metrics, () => {
    @solvers.SSORPreconditioner::from_matrix(csr, 1.0)
  })
  match ssor_result {
    Err(error) => items.push(a0_precond_error_json("SSOR(1.0)", error))
    Ok(value) => {
      let (apply_t, apply_m, finite) = a0_precond_apply_measure(
        metrics, value, r,
      )
      items.push(
        a0_precond_json_apply(
          "SSOR(1.0)", ssor_build_ms, ssor_build_mem, apply_t, apply_m, rows, finite,
        ),
      )
    }
  }
  let (poly_result, poly_build_ms, poly_build_mem) = a0_measure_call(metrics, () => {
    @solvers.PolynomialPreconditioner::from_matrix(csr, 2)
  })
  match poly_result {
    Err(error) => items.push(a0_precond_error_json("Polynomial(2)", error))
    Ok(value) => {
      let (apply_t, apply_m, finite) = a0_precond_apply_measure(
        metrics, value, r,
      )
      items.push(
        a0_precond_json_apply(
          "Polynomial(2)",
          poly_build_ms,
          poly_build_mem,
          apply_t,
          apply_m,
          value.degree(),
          finite,
        ),
      )
    }
  }
  if small_scope {
    let (ilu0, ilu_build_ms, ilu_build_mem) = a0_measure_call(metrics, () => {
      @solvers.ILU0Preconditioner::from_matrix(csr)
    })
    match ilu0 {
      Err(error) => items.push(a0_precond_error_json("ILU(0)", error))
      Ok(value) => {
        let (apply_t, apply_m, finite) = a0_precond_apply_measure(
          metrics, value, r,
        )
        items.push(
          a0_precond_json_apply(
            "ILU(0)", ilu_build_ms, ilu_build_mem, apply_t, apply_m, rows, finite,
          ),
        )
      }
    }
    if rows <= 5000 {
      let (ilut, ilut_build_ms, ilut_build_mem) = a0_measure_call(metrics, () => {
        @solvers.ILUTPreconditioner::from_matrix(csr, 5, 0.01)
      })
      match ilut {
        Err(error) => items.push(a0_precond_error_json("ILUT(5,0.01)", error))
        Ok(value) => {
          let (apply_t, apply_m, finite) = a0_precond_apply_measure(
            metrics, value, r,
          )
          items.push(
            a0_precond_json_apply(
              "ILUT(5,0.01)",
              ilut_build_ms,
              ilut_build_mem,
              apply_t,
              apply_m,
              value.factor_nnz(),
              finite,
            ),
          )
        }
      }
    } else {
      items.push(
        @json.Json::object({
          "name": @json.Json::string("ILUT(5,0.01)"),
          "status": @json.Json::string("skipped_size_guard"),
          "reason": @json.Json::string(
            "ILUT row-elimination source cost O(n^2) guarded at rows<=5000; rows=\{rows}",
          ),
        }),
      )
    }
    if spec.positive_definite {
      let (ic0, ic_build_ms, ic_build_mem) = a0_measure_call(metrics, () => {
        @solvers.IC0Preconditioner::from_matrix(csr)
      })
      match ic0 {
        Err(error) => items.push(a0_precond_error_json("IC(0)", error))
        Ok(value) => {
          let (apply_t, apply_m, finite) = a0_precond_apply_measure(
            metrics, value, r,
          )
          items.push(
            a0_precond_json_apply(
              "IC(0)",
              ic_build_ms,
              ic_build_mem,
              apply_t,
              apply_m,
              value.factor_nnz(),
              finite,
            ),
          )
        }
      }
    } else {
      items.push(
        @json.Json::object({
          "name": @json.Json::string("IC(0)"),
          "status": @json.Json::string("not_applicable"),
          "reason": @json.Json::string("IC(0) requires SPD input"),
        }),
      )
    }
    let block = if rows >= 8 { 8 } else { rows }
    let (block_p, block_build_ms, block_build_mem) = a0_measure_call(metrics, () => {
      @solvers.BlockJacobiPreconditioner::from_matrix(csr, block)
    })
    match block_p {
      Err(error) => items.push(a0_precond_error_json("BlockJacobi(8)", error))
      Ok(value) => {
        let (apply_t, apply_m, finite) = a0_precond_apply_measure(
          metrics, value, r,
        )
        items.push(
          a0_precond_json_apply(
            "BlockJacobi(8)", block_build_ms, block_build_mem, apply_t, apply_m,
            rows, finite,
          ),
        )
      }
    }
  } else {
    for name in ["ILU(0)", "ILUT(5,0.01)", "IC(0)", "BlockJacobi(8)"] {
      items.push(
        @json.Json::object({
          "name": @json.Json::string(name),
          "status": @json.Json::string("skipped_size_guard"),
          "reason": @json.Json::string(
            "preconditioner build size guard rows<=12000 for this type; rows=\{rows}; Identity/Jacobi/SSOR/Polynomial still profiled",
          ),
        }),
      )
    }
  }
  @json.Json::object({
    "status": @json.Json::string("ok"),
    "rows": real_bench_int_json(rows),
    "scope_note": @json.Json::string(
      "Standalone build/apply profiling for all preconditioner types on square matrices up to 12000 rows; large matrices profile Identity/Jacobi/SSOR/Polynomial plus solver-integrated Jacobi apply.",
    ),
    "preconditioners": @json.Json::array(items),
  })
}

///|
fn[P : @solvers.Preconditioner + @solvers.PreconditionerInfo] a0_pcg_compare_one(
  name : String,
  csr : @core.SparseMatrix[Double],
  b : Array[Double],
  tol : Double,
  max_iter : Int32,
  preconditioner : P,
  metrics : A0Metrics,
) -> @json.Json {
  let (report, elapsed_ms, mem) = a0_measure_call(metrics, () => {
    @solvers.pcg_solve_with_report(csr, b, tol, max_iter, preconditioner)
  })
  let relative = if report.initial_residual_norm > 0.0 {
    report.final_residual_norm / report.initial_residual_norm
  } else {
    0.0
  }
  @json.Json::object({
    "preconditioner": @json.Json::string(name),
    "status": @json.Json::string(
      if report.converged {
        "ok"
      } else {
        report.failure_reason
      },
    ),
    "converged": @json.Json::boolean(report.converged),
    "iterations": real_bench_int_json(report.iterations),
    "failed_at": @json.Json::string(
      if report.converged {
        "converged"
      } else {
        report.failure_reason
      },
    ),
    "elapsed_ms": real_bench_double_json(elapsed_ms),
    "final_residual_norm": real_bench_double_json(report.final_residual_norm),
    "relative_residual": real_bench_double_json(relative),
    "memory": a0_mem_json(mem),
  })
}

///|
fn a0_pcg_preconditioner_comparison(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  if rows != csr.cols || !spec.positive_definite {
    return @json.Json::object({
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string(
        "PCG preconditioner comparison is scoped to SPD square matrices",
      ),
    })
  }
  if rows > 12000 {
    return @json.Json::object({
      "status": @json.Json::string("skipped_size_guard"),
      "reason": @json.Json::string(
        "PCG preconditioner sweep guarded at rows<=12000; rows=\{rows}",
      ),
    })
  }
  let b = real_bench_vector(rows)
  let tol = 1.0e-8
  let max_iter = 3000
  let results : Array[@json.Json] = []
  let identity = @solvers.IdentityPreconditioner::new()
  results.push(
    a0_pcg_compare_one("Identity", csr, b, tol, max_iter, identity, metrics),
  )
  let jacobi = @solvers.JacobiPreconditioner::from_matrix(csr)
  match jacobi {
    Ok(value) =>
      results.push(
        a0_pcg_compare_one("Jacobi", csr, b, tol, max_iter, value, metrics),
      )
    Err(error) =>
      results.push(
        @json.Json::object({
          "preconditioner": @json.Json::string("Jacobi"),
          "status": @json.Json::string("failed"),
          "error": @json.Json::string(real_bench_sparse_error_label(error)),
        }),
      )
  }
  let ssor = @solvers.SSORPreconditioner::from_matrix(csr, 1.0)
  match ssor {
    Ok(value) =>
      results.push(
        a0_pcg_compare_one("SSOR(1.0)", csr, b, tol, max_iter, value, metrics),
      )
    Err(error) =>
      results.push(
        @json.Json::object({
          "preconditioner": @json.Json::string("SSOR(1.0)"),
          "status": @json.Json::string("failed"),
          "error": @json.Json::string(real_bench_sparse_error_label(error)),
        }),
      )
  }
  let ilu0 = @solvers.ILU0Preconditioner::from_matrix(csr)
  match ilu0 {
    Ok(value) =>
      results.push(
        a0_pcg_compare_one("ILU(0)", csr, b, tol, max_iter, value, metrics),
      )
    Err(error) =>
      results.push(
        @json.Json::object({
          "preconditioner": @json.Json::string("ILU(0)"),
          "status": @json.Json::string("failed"),
          "error": @json.Json::string(real_bench_sparse_error_label(error)),
        }),
      )
  }
  if rows <= 5000 {
    let ilut = @solvers.ILUTPreconditioner::from_matrix(csr, 5, 0.01)
    match ilut {
      Ok(value) =>
        results.push(
          a0_pcg_compare_one(
            "ILUT(5,0.01)", csr, b, tol, max_iter, value, metrics,
          ),
        )
      Err(error) =>
        results.push(
          @json.Json::object({
            "preconditioner": @json.Json::string("ILUT(5,0.01)"),
            "status": @json.Json::string("failed"),
            "error": @json.Json::string(real_bench_sparse_error_label(error)),
          }),
        )
    }
  }
  let ic0 = @solvers.IC0Preconditioner::from_matrix(csr)
  match ic0 {
    Ok(value) =>
      results.push(
        a0_pcg_compare_one("IC(0)", csr, b, tol, max_iter, value, metrics),
      )
    Err(error) =>
      results.push(
        @json.Json::object({
          "preconditioner": @json.Json::string("IC(0)"),
          "status": @json.Json::string("failed"),
          "error": @json.Json::string(real_bench_sparse_error_label(error)),
        }),
      )
  }
  let block = if rows >= 8 { 8 } else { rows }
  let block_p = @solvers.BlockJacobiPreconditioner::from_matrix(csr, block)
  match block_p {
    Ok(value) =>
      results.push(
        a0_pcg_compare_one(
          "BlockJacobi(8)", csr, b, tol, max_iter, value, metrics,
        ),
      )
    Err(error) =>
      results.push(
        @json.Json::object({
          "preconditioner": @json.Json::string("BlockJacobi(8)"),
          "status": @json.Json::string("failed"),
          "error": @json.Json::string(real_bench_sparse_error_label(error)),
        }),
      )
  }
  let poly = @solvers.PolynomialPreconditioner::from_matrix(csr, 2)
  match poly {
    Ok(value) =>
      results.push(
        a0_pcg_compare_one(
          "Polynomial(2)", csr, b, tol, max_iter, value, metrics,
        ),
      )
    Err(error) =>
      results.push(
        @json.Json::object({
          "preconditioner": @json.Json::string("Polynomial(2)"),
          "status": @json.Json::string("failed"),
          "error": @json.Json::string(real_bench_sparse_error_label(error)),
        }),
      )
  }
  @json.Json::object({
    "status": @json.Json::string("ok"),
    "rows": real_bench_int_json(rows),
    "tol": real_bench_double_json(tol),
    "max_iter": real_bench_int_json(max_iter),
    "results": @json.Json::array(results),
  })
}
