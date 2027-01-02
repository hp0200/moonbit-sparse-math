///|
fn a0_error_option_label(error : @core.SparseError?) -> String {
  match error {
    None => ""
    Some(value) => real_bench_sparse_error_label(value)
  }
}

///|
fn a0_lanczos_stats(
  pairs : Array[@solvers.LanczosEigenpair],
) -> (Int32, Int32, Double, Double) {
  let mut converged = 0
  let mut max_residual = 0.0
  let mut min_residual = 0.0
  for i = 0; i < pairs.length(); i = i + 1 {
    let pair = pairs[i]
    if pair.converged {
      converged = converged + 1
    }
    if i == 0 || pair.residual_norm < min_residual {
      min_residual = pair.residual_norm
    }
    if pair.residual_norm > max_residual {
      max_residual = pair.residual_norm
    }
  }
  (pairs.length(), converged, min_residual, max_residual)
}

///|
fn a0_arnoldi_stats(
  pairs : Array[@solvers.ArnoldiRitzValue],
) -> (Int32, Int32, Double, Double) {
  let mut converged = 0
  let mut max_residual = 0.0
  let mut min_residual = 0.0
  for i = 0; i < pairs.length(); i = i + 1 {
    let pair = pairs[i]
    if pair.converged {
      converged = converged + 1
    }
    if i == 0 || pair.residual_norm < min_residual {
      min_residual = pair.residual_norm
    }
    if pair.residual_norm > max_residual {
      max_residual = pair.residual_norm
    }
  }
  (pairs.length(), converged, min_residual, max_residual)
}

///|
fn a0_cholesky_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  if rows != csr.cols {
    return @json.Json::object({
      "method": @json.Json::string("Cholesky"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string("Cholesky requires a square matrix"),
    })
  }
  if !spec.positive_definite {
    return @json.Json::object({
      "method": @json.Json::string("Cholesky"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string("Cholesky requires SPD input"),
    })
  }
  if rows > 12000 {
    return @json.Json::object({
      "method": @json.Json::string("Cholesky"),
      "status": @json.Json::string("skipped_size_guard"),
      "reason": @json.Json::string(
        "Cholesky symbolic+numeric fill guard rows<=12000 (A0 environment); rows=\{rows}, nnz=\{csr.values.length()}",
      ),
    })
  }
  let b = real_bench_vector(rows)
  let (factor_res, factor_ms, factor_mem) = a0_measure_call(metrics, () => {
    @solvers.numeric_cholesky(csr)
  })
  match factor_res {
    Err(error) =>
      @json.Json::object({
        "method": @json.Json::string("Cholesky"),
        "status": @json.Json::string("failed"),
        "error": @json.Json::string(real_bench_sparse_error_label(error)),
        "factor_time_ms": real_bench_double_json(factor_ms),
        "factor_memory": a0_mem_json(factor_mem),
      })
    Ok(factor) => {
      let factor_nnz = factor.values.length()
      let (solve_res, solve_ms, solve_mem) = a0_measure_call(metrics, () => {
        match @solvers.sparse_lower_triangular_solve(factor, b) {
          Err(error) => Err(error)
          Ok(y) =>
            @solvers.sparse_upper_triangular_solve(@core.transpose(factor), y)
        }
      })
      let ordered_json = if rows <= 4000 {
        let (ordered_res, ordered_ms, ordered_mem) = a0_measure_call(metrics, () => {
          @solvers.numeric_cholesky(csr, ordered=true)
        })
        match ordered_res {
          Err(error) =>
            @json.Json::object({
              "status": @json.Json::string("failed"),
              "error": @json.Json::string(real_bench_sparse_error_label(error)),
              "time_ms": real_bench_double_json(ordered_ms),
              "memory": a0_mem_json(ordered_mem),
            })
          Ok(ordered_factor) =>
            @json.Json::object({
              "status": @json.Json::string("ok"),
              "time_ms": real_bench_double_json(ordered_ms),
              "memory": a0_mem_json(ordered_mem),
              "factor_nnz": real_bench_int_json(ordered_factor.values.length()),
            })
        }
      } else {
        @json.Json::object({
          "status": @json.Json::string("skipped_size_guard"),
          "reason": @json.Json::string(
            "ordered minimum-degree Cholesky variant guarded at rows<=4000; rows=\{rows}",
          ),
        })
      }
      match solve_res {
        Err(error) =>
          @json.Json::object({
            "method": @json.Json::string("Cholesky"),
            "status": @json.Json::string("failed"),
            "error": @json.Json::string(real_bench_sparse_error_label(error)),
            "factor_time_ms": real_bench_double_json(factor_ms),
            "factor_memory": a0_mem_json(factor_mem),
            "factor_nnz": real_bench_int_json(factor_nnz),
            "ordered_variant": ordered_json,
          })
        Ok(solution) => {
          let residual = match real_bench_relative_residual(csr, solution, b) {
            Ok(value) => value
            Err(_) => 1.0
          }
          @json.Json::object({
            "method": @json.Json::string("Cholesky"),
            "status": @json.Json::string("ok"),
            "factor_time_ms": real_bench_double_json(factor_ms),
            "factor_memory": a0_mem_json(factor_mem),
            "solve_time_ms": real_bench_double_json(solve_ms),
            "solve_memory": a0_mem_json(solve_mem),
            "factor_nnz": real_bench_int_json(factor_nnz),
            "input_nnz": real_bench_int_json(csr.values.length()),
            "factor_over_input_nnz": real_bench_double_json(
              if csr.values.length() > 0 {
                factor_nnz.to_double() / csr.values.length().to_double()
              } else {
                0.0
              },
            ),
            "posterior_relative_residual": real_bench_double_json(residual),
            "ordered_variant": ordered_json,
          })
        }
      }
    }
  }
}

///|
fn a0_ldlt_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  if rows != csr.cols {
    return @json.Json::object({
      "method": @json.Json::string("LDLT"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string("LDLT requires a square matrix"),
    })
  }
  if !spec.symmetric {
    return @json.Json::object({
      "method": @json.Json::string("LDLT"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string("LDLT requires a symmetric matrix"),
    })
  }
  if rows > 1500 {
    return @json.Json::object({
      "method": @json.Json::string("LDLT"),
      "status": @json.Json::string("skipped_size_guard"),
      "reason": @json.Json::string(
        "LDLT implementation uses dense n*n workspace and O(n^3) symmetric elimination (bytes=\{rows.to_int64() * rows.to_int64() * 8L} for n=\{rows}); guarded at rows<=1500 in A0 environment; n=2048 measured 95.8s factor time in A0 profiling, so larger matrices are recorded as an A4 optimization bottleneck",
      ),
    })
  }
  let b = real_bench_vector(rows)
  let dense_work_bytes = rows.to_int64() * rows.to_int64() * 8L
  let (factor_res, factor_ms, factor_mem) = a0_measure_call(metrics, () => {
    @solvers.ldlt_factor(csr)
  })
  match factor_res {
    Err(error) =>
      @json.Json::object({
        "method": @json.Json::string("LDLT"),
        "status": @json.Json::string("failed"),
        "error": @json.Json::string(real_bench_sparse_error_label(error)),
        "factor_time_ms": real_bench_double_json(factor_ms),
        "factor_memory": a0_mem_json(factor_mem),
        "dense_workspace_bytes_analytic": real_bench_int64_json(
          dense_work_bytes,
        ),
      })
    Ok(factors) => {
      let (solve_res, solve_ms, solve_mem) = a0_measure_call(metrics, () => {
        factors.solve(b)
      })
      match solve_res {
        Err(error) =>
          @json.Json::object({
            "method": @json.Json::string("LDLT"),
            "status": @json.Json::string("failed"),
            "error": @json.Json::string(real_bench_sparse_error_label(error)),
            "factor_time_ms": real_bench_double_json(factor_ms),
            "factor_memory": a0_mem_json(factor_mem),
            "solve_time_ms": real_bench_double_json(solve_ms),
            "solve_memory": a0_mem_json(solve_mem),
            "dense_workspace_bytes_analytic": real_bench_int64_json(
              dense_work_bytes,
            ),
          })
        Ok(solution) => {
          let residual = match real_bench_relative_residual(csr, solution, b) {
            Ok(value) => value
            Err(_) => 1.0
          }
          @json.Json::object({
            "method": @json.Json::string("LDLT"),
            "status": @json.Json::string("ok"),
            "factor_time_ms": real_bench_double_json(factor_ms),
            "factor_memory": a0_mem_json(factor_mem),
            "solve_time_ms": real_bench_double_json(solve_ms),
            "solve_memory": a0_mem_json(solve_mem),
            "dense_workspace_bytes_analytic": real_bench_int64_json(
              dense_work_bytes,
            ),
            "posterior_relative_residual": real_bench_double_json(residual),
          })
        }
      }
    }
  }
}

///|
fn a0_sparse_lu_json(
  csr : @core.SparseMatrix[Double],
  metrics : A0Metrics,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  if rows != csr.cols {
    return @json.Json::object({
      "method": @json.Json::string("SparseLU"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string("sparse LU requires a square matrix"),
    })
  }
  if rows > 4000 {
    return @json.Json::object({
      "method": @json.Json::string("SparseLU"),
      "status": @json.Json::string("skipped_size_guard"),
      "reason": @json.Json::string(
        "sparse LU nested row-factor storage/fill guard rows<=4000 (A0 environment); rows=\{rows}, nnz=\{csr.values.length()}",
      ),
    })
  }
  let b = real_bench_vector(rows)
  let (factor_res, factor_ms, factor_mem) = a0_measure_call(metrics, () => {
    @solvers.sparse_lu_factor(csr)
  })
  match factor_res {
    Err(error) =>
      @json.Json::object({
        "method": @json.Json::string("SparseLU"),
        "status": @json.Json::string("failed"),
        "error": @json.Json::string(real_bench_sparse_error_label(error)),
        "factor_time_ms": real_bench_double_json(factor_ms),
        "factor_memory": a0_mem_json(factor_mem),
      })
    Ok(factors) => {
      let lower_nnz = factors.lower_nnz()
      let upper_nnz = factors.upper_nnz()
      let (solve_res, solve_ms, solve_mem) = a0_measure_call(metrics, () => {
        factors.solve(b)
      })
      match solve_res {
        Err(error) =>
          @json.Json::object({
            "method": @json.Json::string("SparseLU"),
            "status": @json.Json::string("failed"),
            "error": @json.Json::string(real_bench_sparse_error_label(error)),
            "factor_time_ms": real_bench_double_json(factor_ms),
            "factor_memory": a0_mem_json(factor_mem),
            "solve_time_ms": real_bench_double_json(solve_ms),
            "solve_memory": a0_mem_json(solve_mem),
            "lower_nnz": real_bench_int_json(lower_nnz),
            "upper_nnz": real_bench_int_json(upper_nnz),
          })
        Ok(solution) => {
          let residual = match real_bench_relative_residual(csr, solution, b) {
            Ok(value) => value
            Err(_) => 1.0
          }
          let total_factor_nnz = lower_nnz + upper_nnz
          @json.Json::object({
            "method": @json.Json::string("SparseLU"),
            "status": @json.Json::string("ok"),
            "factor_time_ms": real_bench_double_json(factor_ms),
            "factor_memory": a0_mem_json(factor_mem),
            "solve_time_ms": real_bench_double_json(solve_ms),
            "solve_memory": a0_mem_json(solve_mem),
            "lower_nnz": real_bench_int_json(lower_nnz),
            "upper_nnz": real_bench_int_json(upper_nnz),
            "factor_nnz": real_bench_int_json(total_factor_nnz),
            "input_nnz": real_bench_int_json(csr.values.length()),
            "factor_over_input_nnz": real_bench_double_json(
              if csr.values.length() > 0 {
                total_factor_nnz.to_double() / csr.values.length().to_double()
              } else {
                0.0
              },
            ),
            "posterior_relative_residual": real_bench_double_json(residual),
          })
        }
      }
    }
  }
}

///|
fn a0_direct_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
) -> @json.Json {
  @json.Json::object({
    "cholesky": a0_cholesky_json(csr, spec, metrics),
    "ldlt": a0_ldlt_json(csr, spec, metrics),
    "sparse_lu": a0_sparse_lu_json(csr, metrics),
  })
}

///|
fn a0_lanczos_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  if rows != csr.cols || !spec.symmetric {
    return @json.Json::object({
      "method": @json.Json::string("Lanczos"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string(
        "Lanczos requires a square real symmetric matrix",
      ),
    })
  }
  if rows > 12000 {
    return @json.Json::object({
      "method": @json.Json::string("Lanczos"),
      "status": @json.Json::string("skipped_size_guard"),
      "reason": @json.Json::string(
        "Lanczos full-reorthogonalization basis guard rows<=12000 (A0 environment); rows=\{rows}",
      ),
    })
  }
  let k = if rows >= 3 { 3 } else { rows }
  let max_iter = 100
  let tol = 1.0e-8
  let (result, elapsed_ms, mem) = a0_measure_call(metrics, () => {
    @solvers.lanczos_eigen_with_options(
      csr,
      k,
      max_iter,
      tol,
      @solvers.LanczosOptions::default(),
    )
  })
  match result {
    Err(error) =>
      @json.Json::object({
        "method": @json.Json::string("Lanczos"),
        "status": @json.Json::string("failed"),
        "error": @json.Json::string(real_bench_sparse_error_label(error)),
        "k": real_bench_int_json(k),
        "max_iter": real_bench_int_json(max_iter),
        "tol": real_bench_double_json(tol),
        "elapsed_ms": real_bench_double_json(elapsed_ms),
        "memory": a0_mem_json(mem),
      })
    Ok(pairs) => {
      let (count, converged, min_res, max_res) = a0_lanczos_stats(pairs)
      @json.Json::object({
        "method": @json.Json::string("Lanczos"),
        "status": @json.Json::string(
          if converged == k {
            "ok"
          } else {
            "not_converged"
          },
        ),
        "k": real_bench_int_json(k),
        "pairs_returned": real_bench_int_json(count),
        "converged_count": real_bench_int_json(converged),
        "max_iter": real_bench_int_json(max_iter),
        "tol": real_bench_double_json(tol),
        "min_residual_norm": real_bench_double_json(min_res),
        "max_residual_norm": real_bench_double_json(max_res),
        "elapsed_ms": real_bench_double_json(elapsed_ms),
        "memory": a0_mem_json(mem),
      })
    }
  }
}

///|
fn a0_arnoldi_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  let _ = spec
  if rows != csr.cols {
    return @json.Json::object({
      "method": @json.Json::string("Arnoldi"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string("Arnoldi requires a square matrix"),
    })
  }
  if rows > 12000 {
    return @json.Json::object({
      "method": @json.Json::string("Arnoldi"),
      "status": @json.Json::string("skipped_size_guard"),
      "reason": @json.Json::string(
        "Arnoldi Hessenberg basis guard rows<=12000 (A0 environment); rows=\{rows}",
      ),
    })
  }
  let k = if rows >= 3 { 3 } else { rows }
  let max_iter = 100
  let tol = 1.0e-8
  let (result, elapsed_ms, mem) = a0_measure_call(metrics, () => {
    @solvers.arnoldi_eigen_with_residuals(csr, k, max_iter, tol)
  })
  match result {
    Err(error) =>
      @json.Json::object({
        "method": @json.Json::string("Arnoldi"),
        "status": @json.Json::string("failed"),
        "error": @json.Json::string(real_bench_sparse_error_label(error)),
        "k": real_bench_int_json(k),
        "max_iter": real_bench_int_json(max_iter),
        "tol": real_bench_double_json(tol),
        "elapsed_ms": real_bench_double_json(elapsed_ms),
        "memory": a0_mem_json(mem),
      })
    Ok(pairs) => {
      let (count, converged, min_res, max_res) = a0_arnoldi_stats(pairs)
      @json.Json::object({
        "method": @json.Json::string("Arnoldi"),
        "status": @json.Json::string(
          if converged == k {
            "ok"
          } else {
            "not_converged"
          },
        ),
        "k": real_bench_int_json(k),
        "pairs_returned": real_bench_int_json(count),
        "converged_count": real_bench_int_json(converged),
        "max_iter": real_bench_int_json(max_iter),
        "tol": real_bench_double_json(tol),
        "min_residual_norm": real_bench_double_json(min_res),
        "max_residual_norm": real_bench_double_json(max_res),
        "elapsed_ms": real_bench_double_json(elapsed_ms),
        "memory": a0_mem_json(mem),
      })
    }
  }
}

///|
fn a0_shift_invert_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  if rows != csr.cols || !spec.symmetric {
    return @json.Json::object({
      "method": @json.Json::string("ShiftInvertLanczos"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string(
        "shift-invert Lanczos requires a square real symmetric matrix",
      ),
    })
  }
  if rows > 4000 {
    return @json.Json::object({
      "method": @json.Json::string("ShiftInvertLanczos"),
      "status": @json.Json::string("skipped_size_guard"),
      "reason": @json.Json::string(
        "shift-invert sparse LU factorization guard rows<=4000 (A0 environment); rows=\{rows}",
      ),
    })
  }
  let sigma = if spec.positive_definite { 0.0 } else { 1.0 }
  let k = if rows >= 2 { 2 } else { rows }
  let max_iter = 60
  let tol = 1.0e-6
  let (report, elapsed_ms, mem) = a0_measure_call(metrics, () => {
    @solvers.shift_invert_lanczos_eigen_with_report(
      csr,
      sigma,
      k,
      max_iter,
      tol,
      @solvers.ShiftInvertSolver::SparseLU,
      @solvers.LanczosOptions::default(),
    )
  })
  let (count, converged, min_res, max_res) = a0_lanczos_stats(report.pairs)
  let status = match report.error {
    Some(_) => "failed"
    None => if report.converged { "ok" } else { "not_converged" }
  }
  @json.Json::object({
    "method": @json.Json::string("ShiftInvertLanczos"),
    "status": @json.Json::string(status),
    "failure_reason": @json.Json::string(report.failure_reason),
    "error": @json.Json::string(a0_error_option_label(report.error)),
    "sigma": real_bench_double_json(sigma),
    "solver_kind": @json.Json::string("SparseLU"),
    "k": real_bench_int_json(k),
    "pairs_returned": real_bench_int_json(count),
    "converged_count": real_bench_int_json(converged),
    "iterations": real_bench_int_json(report.iterations),
    "max_iter": real_bench_int_json(max_iter),
    "tol": real_bench_double_json(tol),
    "min_residual_norm": real_bench_double_json(min_res),
    "max_residual_norm": real_bench_double_json(max_res),
    "elapsed_ms": real_bench_double_json(elapsed_ms),
    "memory": a0_mem_json(mem),
  })
}

///|
fn a0_diag_spd_from_csr(
  csr : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], String] {
  let rows = csr.row_ptr.length() - 1
  if rows != csr.cols {
    return Err("matrix is not square")
  }
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  for row = 0; row < rows; row = row + 1 {
    let mut diagonal = 0.0
    let mut found = false
    for position = csr.row_ptr[row]
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      if csr.col_indices[position] == row {
        diagonal = csr.values[position]
        found = true
      }
    }
    if !found || !a0_is_finite(diagonal) || diagonal == 0.0 {
      return Err("missing or zero diagonal at row \{row}")
    }
    let magnitude = diagonal.abs()
    values.push(magnitude)
    col_indices.push(row)
    row_ptr.push(row + 1)
  }
  Ok(@core.SparseMatrix::{ values, col_indices, row_ptr, cols: rows, })
}

///|
fn a0_generalized_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  if rows != csr.cols || !spec.symmetric || !spec.positive_definite {
    return @json.Json::object({
      "method": @json.Json::string("GeneralizedLanczos"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string(
        "generalized Lanczos benchmark scoped to symmetric SPD A with SPD diagonal M derived from A",
      ),
    })
  }
  if rows > 12000 {
    return @json.Json::object({
      "method": @json.Json::string("GeneralizedLanczos"),
      "status": @json.Json::string("skipped_size_guard"),
      "reason": @json.Json::string(
        "generalized Lanczos deflated basis guard rows<=12000; rows=\{rows}",
      ),
    })
  }
  let (m_res, m_ms, m_mem) = a0_measure_call(metrics, () => {
    a0_diag_spd_from_csr(csr)
  })
  match m_res {
    Err(message) =>
      @json.Json::object({
        "method": @json.Json::string("GeneralizedLanczos"),
        "status": @json.Json::string("not_applicable"),
        "reason": @json.Json::string(
          "cannot derive SPD diagonal M from A: \{message}",
        ),
      })
    Ok(m_matrix) => {
      let k = if rows >= 2 { 2 } else { rows }
      let max_iter = 100
      let tol = 1.0e-8
      let (report, elapsed_ms, mem) = a0_measure_call(metrics, () => {
        @solvers.generalized_lanczos_eigen_with_report(
          csr,
          m_matrix,
          k,
          max_iter,
          tol,
          @solvers.LanczosOptions::default(),
          @solvers.EigenvalueTarget::LargestMagnitude,
        )
      })
      let (count, converged, min_res, max_res) = a0_lanczos_stats(report.pairs)
      let status = match report.error {
        Some(_) => "failed"
        None => if report.converged { "ok" } else { "not_converged" }
      }
      @json.Json::object({
        "method": @json.Json::string("GeneralizedLanczos"),
        "status": @json.Json::string(status),
        "failure_reason": @json.Json::string(report.failure_reason),
        "error": @json.Json::string(a0_error_option_label(report.error)),
        "m_matrix": @json.Json::string(
          "diagonal SPD M = diag(|A_ii|) derived from A (supplemental M; A is real SuiteSparse)",
        ),
        "m_construction_time_ms": real_bench_double_json(m_ms),
        "m_construction_memory": a0_mem_json(m_mem),
        "k": real_bench_int_json(k),
        "pairs_returned": real_bench_int_json(count),
        "converged_count": real_bench_int_json(converged),
        "iterations": real_bench_int_json(report.iterations),
        "max_iter": real_bench_int_json(max_iter),
        "tol": real_bench_double_json(tol),
        "min_residual_norm": real_bench_double_json(min_res),
        "max_residual_norm": real_bench_double_json(max_res),
        "elapsed_ms": real_bench_double_json(elapsed_ms),
        "memory": a0_mem_json(mem),
      })
    }
  }
}

///|
fn a0_restarted_arnoldi_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  let _ = spec
  if rows != csr.cols {
    return @json.Json::object({
      "method": @json.Json::string("RestartedArnoldi"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string("restarted Arnoldi requires a square matrix"),
    })
  }
  if rows > 12000 {
    return @json.Json::object({
      "method": @json.Json::string("RestartedArnoldi"),
      "status": @json.Json::string("skipped_size_guard"),
      "reason": @json.Json::string(
        "restarted Arnoldi basis guard rows<=12000; rows=\{rows}",
      ),
    })
  }
  let k = if rows >= 2 { 2 } else { rows }
  let subspace = if rows >= 12 { 12 } else { rows }
  let subspace = if subspace < k { k } else { subspace }
  let max_restarts = 5
  let tol = 1.0e-6
  let (report, elapsed_ms, mem) = a0_measure_call(metrics, () => {
    @solvers.restarted_arnoldi_eigen_with_report(
      csr,
      k,
      subspace,
      max_restarts,
      tol,
      @solvers.EigenvalueTarget::LargestMagnitude,
    )
  })
  let (count, converged, min_res, max_res) = a0_arnoldi_stats(report.pairs)
  let status = match report.error {
    Some(_) => "failed"
    None => if report.converged { "ok" } else { "not_converged" }
  }
  @json.Json::object({
    "method": @json.Json::string("RestartedArnoldi"),
    "status": @json.Json::string(status),
    "failure_reason": @json.Json::string(report.failure_reason),
    "error": @json.Json::string(a0_error_option_label(report.error)),
    "k": real_bench_int_json(k),
    "subspace_size": real_bench_int_json(subspace),
    "max_restarts": real_bench_int_json(max_restarts),
    "pairs_returned": real_bench_int_json(count),
    "converged_count": real_bench_int_json(converged),
    "iterations": real_bench_int_json(report.iterations),
    "restarts": real_bench_int_json(report.restarts),
    "cycles": real_bench_int_json(report.cycles),
    "tol": real_bench_double_json(tol),
    "min_residual_norm": real_bench_double_json(min_res),
    "max_residual_norm": real_bench_double_json(max_res),
    "elapsed_ms": real_bench_double_json(elapsed_ms),
    "memory": a0_mem_json(mem),
  })
}

///|
fn a0_real_schur_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  let _ = spec
  if rows != csr.cols {
    return @json.Json::object({
      "method": @json.Json::string("RealSchur"),
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string("real Schur requires a square matrix"),
    })
  }
  if rows > 300 {
    return @json.Json::object({
      "method": @json.Json::string("RealSchur"),
      "status": @json.Json::string("skipped_size_guard"),
      "reason": @json.Json::string(
        "dense Householder/Francis real Schur uses O(n^2) dense T/Q arrays (analytic 2*n^2*8=\{rows.to_int64() * rows.to_int64() * 16L} bytes); guarded at rows<=300",
      ),
    })
  }
  let tol = 1.0e-8
  let (result, elapsed_ms, mem) = a0_measure_call(metrics, () => {
    @solvers.real_schur_decomposition(csr, tol)
  })
  match result {
    Err(error) =>
      @json.Json::object({
        "method": @json.Json::string("RealSchur"),
        "status": @json.Json::string("failed"),
        "error": @json.Json::string(real_bench_sparse_error_label(error)),
        "tol": real_bench_double_json(tol),
        "elapsed_ms": real_bench_double_json(elapsed_ms),
        "memory": a0_mem_json(mem),
      })
    Ok(schur) => {
      let summary = schur.residual_summary
      let max_res = match summary.max_residual_norm {
        None => 0.0
        Some(value) => value
      }
      let reorder_json = if schur.converged && rows >= 1 {
        let count = if rows >= 2 { 2 } else { 1 }
        let (reorder_res, reorder_ms, reorder_mem) = a0_measure_call(metrics, () => {
          @solvers.real_schur_reorder(
            csr,
            schur,
            @solvers.EigenvalueTarget::LargestMagnitude,
            count,
          )
        })
        match reorder_res {
          Err(error) =>
            @json.Json::object({
              "status": @json.Json::string("failed"),
              "error": @json.Json::string(real_bench_sparse_error_label(error)),
              "time_ms": real_bench_double_json(reorder_ms),
              "memory": a0_mem_json(reorder_mem),
            })
          Ok(reordered) =>
            @json.Json::object({
              "status": @json.Json::string(
                if reordered.converged {
                  "ok"
                } else {
                  "not_converged"
                },
              ),
              "time_ms": real_bench_double_json(reorder_ms),
              "memory": a0_mem_json(reorder_mem),
              "decomposition_residual_norm": real_bench_double_json(
                reordered.decomposition_residual_norm,
              ),
            })
        }
      } else {
        @json.Json::object({
          "status": @json.Json::string("skipped"),
          "reason": @json.Json::string("decomposition not converged"),
        })
      }
      @json.Json::object({
        "method": @json.Json::string("RealSchur"),
        "status": @json.Json::string(
          if schur.converged {
            "ok"
          } else {
            "not_converged"
          },
        ),
        "converged": @json.Json::boolean(schur.converged),
        "size": real_bench_int_json(schur.size),
        "tol": real_bench_double_json(tol),
        "real_eigenvalue_count": real_bench_int_json(
          schur.real_eigenvalue_count,
        ),
        "complex_eigenvalue_count": real_bench_int_json(
          schur.complex_eigenvalue_count,
        ),
        "decomposition_residual_norm": real_bench_double_json(
          schur.decomposition_residual_norm,
        ),
        "max_eigen_residual_norm": real_bench_double_json(max_res),
        "dense_workspace_bytes_analytic": real_bench_int64_json(
          rows.to_int64() * rows.to_int64() * 16L,
        ),
        "elapsed_ms": real_bench_double_json(elapsed_ms),
        "memory": a0_mem_json(mem),
        "reorder": reorder_json,
      })
    }
  }
}

///|
fn a0_eigen_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
) -> @json.Json {
  @json.Json::object({
    "lanczos": a0_lanczos_json(csr, spec, metrics),
    "arnoldi": a0_arnoldi_json(csr, spec, metrics),
    "shift_invert": a0_shift_invert_json(csr, spec, metrics),
    "generalized": a0_generalized_json(csr, spec, metrics),
    "restarted_arnoldi": a0_restarted_arnoldi_json(csr, spec, metrics),
    "real_schur": a0_real_schur_json(csr, spec, metrics),
  })
}

///|
fn a0_ordering_metrics_json(
  name : String,
  csr : @core.SparseMatrix[Double],
  perm : Array[Int32],
  elapsed_ms : Double,
  mem : A0Mem,
  metrics : A0Metrics,
) -> @json.Json {
  let bandwidth_before = real_bench_bandwidth(csr)
  let bandwidth_after = match real_bench_bandwidth_after(csr, perm) {
    Ok(value) => value
    Err(_) => -1
  }
  let rows = csr.row_ptr.length() - 1
  let nnz = csr.values.length()
  let fill_guard_rows = 50000
  let fill_guard_nnz = 2000000
  let (fill_fields, fill_status) = if rows > fill_guard_rows ||
    nnz > fill_guard_nnz {
    (
      @json.Json::object({
        "fill_status": @json.Json::string("skipped_size_guard"),
        "reason": @json.Json::string(
          "fill_in_analysis symbolic Cholesky fill guard rows<=50000 and nnz<=2000000 (rows=\{rows}, nnz=\{nnz}); large symbolic fill exhausts memory on ill-conditioned large indefinite patterns (turon_m n=189924 crashed) and thermomech_dM (n=204316) measured 983 MiB heap peak for 35.9M factor nnz",
        ),
      }),
      "skipped_size_guard",
    )
  } else {
    let (fill_res, fill_ms, fill_mem) = a0_measure_call(metrics, () => {
      @solvers.fill_in_analysis(csr, permutation=perm)
    })
    match fill_res {
      Err(error) =>
        (
          @json.Json::object({
            "fill_status": @json.Json::string("failed"),
            "fill_error": @json.Json::string(
              real_bench_sparse_error_label(error),
            ),
          }),
          "failed",
        )
      Ok(fill) =>
        (
          @json.Json::object({
            "fill_status": @json.Json::string("ok"),
            "fill_time_ms": real_bench_double_json(fill_ms),
            "fill_memory": a0_mem_json(fill_mem),
            "factor_nnz": real_bench_int_json(fill.factor_nnz),
            "fill_nnz": real_bench_int_json(fill.fill_nnz),
            "fill_ratio": real_bench_double_json(fill.fill_ratio),
            "factor_to_matrix_ratio": real_bench_double_json(
              fill.factor_to_matrix_ratio,
            ),
          }),
          "ok",
        )
    }
  }
  let (apply_res, apply_ms, apply_mem) = a0_measure_call(metrics, () => {
    @core.apply_ordering(csr, perm)
  })
  let reordered_nnz = apply_res.values.length()
  let reduction_pct = if bandwidth_before > 0 && bandwidth_after >= 0 {
    (bandwidth_before - bandwidth_after).to_double() /
    bandwidth_before.to_double() *
    100.0
  } else {
    0.0
  }
  @json.Json::object({
    "name": @json.Json::string(name),
    "status": @json.Json::string("ok"),
    "permutation_length": real_bench_int_json(perm.length()),
    "elapsed_ms": real_bench_double_json(elapsed_ms),
    "memory": a0_mem_json(mem),
    "bandwidth_before": real_bench_int_json(bandwidth_before),
    "bandwidth_after": real_bench_int_json(bandwidth_after),
    "bandwidth_reduction_pct": real_bench_double_json(reduction_pct),
    "apply_time_ms": real_bench_double_json(apply_ms),
    "apply_memory": a0_mem_json(apply_mem),
    "reordered_nnz": real_bench_int_json(reordered_nnz),
    "fill_status": @json.Json::string(fill_status),
    "fill": fill_fields,
    "posterior_residual_status": @json.Json::string(
      "not_applicable (ordering is a structural permutation; residual is reported for direct/eigen solvers)",
    ),
  })
}

///|
fn a0_ordering_skipped_json(
  name : String,
  status : String,
  reason : String,
) -> @json.Json {
  @json.Json::object({
    "name": @json.Json::string(name),
    "status": @json.Json::string(status),
    "reason": @json.Json::string(reason),
  })
}

///|
fn a0_ordering_json(
  csr : @core.SparseMatrix[Double],
  spec : RealBenchMatrixSpec,
  metrics : A0Metrics,
) -> @json.Json {
  let rows = csr.row_ptr.length() - 1
  let _ = spec
  if rows != csr.cols {
    return @json.Json::object({
      "status": @json.Json::string("not_applicable"),
      "reason": @json.Json::string("ordering requires a square matrix"),
    })
  }
  // RCM is O(nnz) and valid for all square real matrices.
  let (rcm_perm, rcm_ms, rcm_mem) = a0_measure_call(metrics, () => {
    @core.rcm_ordering(csr)
  })
  let rcm_json = a0_ordering_metrics_json(
    "RCM", csr, rcm_perm, rcm_ms, rcm_mem, metrics,
  )
  let mut min_json = a0_ordering_skipped_json(
    "MinimumDegree",
    "skipped_size_guard",
    "exact greedy minimum-degree source scans all nodes per elimination (O(n^2)); guarded at rows<=4000; rows=\{rows}",
  )
  let mut amd_json = a0_ordering_skipped_json(
    "ApproximateMinimumDegree",
    "skipped_size_guard",
    "AMD quotient-graph source scans all live nodes per elimination (O(n^2)); guarded at rows<=4000; rows=\{rows}",
  )
  let mut colamd_json = a0_ordering_skipped_json(
    "COLAMD",
    "skipped_size_guard",
    "COLAMD ordering guard rows<=4000; rows=\{rows}",
  )
  if rows <= 4000 {
    let (min_res, min_ms, min_mem) = a0_measure_call(metrics, () => {
      @core.minimum_degree_ordering(csr)
    })
    min_json = match min_res {
      Err(error) =>
        @json.Json::object({
          "name": @json.Json::string("MinimumDegree"),
          "status": @json.Json::string("failed"),
          "error": @json.Json::string(real_bench_sparse_error_label(error)),
          "elapsed_ms": real_bench_double_json(min_ms),
          "memory": a0_mem_json(min_mem),
        })
      Ok(value) =>
        a0_ordering_metrics_json(
          "MinimumDegree",
          csr,
          value.permutation,
          min_ms,
          min_mem,
          metrics,
        )
    }
    let (amd_res, amd_ms, amd_mem) = a0_measure_call(metrics, () => {
      @core.approximate_minimum_degree_ordering(csr)
    })
    amd_json = match amd_res {
      Err(error) =>
        @json.Json::object({
          "name": @json.Json::string("ApproximateMinimumDegree"),
          "status": @json.Json::string("failed"),
          "error": @json.Json::string(real_bench_sparse_error_label(error)),
          "elapsed_ms": real_bench_double_json(amd_ms),
          "memory": a0_mem_json(amd_mem),
        })
      Ok(value) =>
        a0_ordering_metrics_json(
          "ApproximateMinimumDegree",
          csr,
          value.permutation,
          amd_ms,
          amd_mem,
          metrics,
        )
    }
    let (col_res, col_ms, col_mem) = a0_measure_call(metrics, () => {
      @core.colamd_ordering(csr)
    })
    colamd_json = match col_res {
      Err(error) =>
        @json.Json::object({
          "name": @json.Json::string("COLAMD"),
          "status": @json.Json::string("failed"),
          "error": @json.Json::string(real_bench_sparse_error_label(error)),
          "elapsed_ms": real_bench_double_json(col_ms),
          "memory": a0_mem_json(col_mem),
        })
      Ok(value) =>
        a0_ordering_metrics_json(
          "COLAMD",
          csr,
          value.permutation,
          col_ms,
          col_mem,
          metrics,
        )
    }
  }
  @json.Json::object({
    "rcm": rcm_json,
    "minimum_degree": min_json,
    "amd": amd_json,
    "colamd": colamd_json,
  })
}
