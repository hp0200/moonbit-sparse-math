///|
/// Diagnostic report for explicitly restarted Arnoldi / IRAM-style eigen
/// extraction.
///
/// `pairs` are ordered according to the requested `EigenvalueTarget` and
/// carry explicit Ritz residual norms and convergence flags. `restarts` counts
/// how many times the Arnoldi basis was explicitly restarted, `cycles` counts
/// Arnoldi factorizations, and `iterations` counts total Arnoldi steps
/// (matrix-vector products). Residual norms are diagnostics, not guaranteed
/// eigenvalue error bounds for defective or highly non-normal matrices.
pub(all) struct RestartedArnoldiReport {
  method_used : String
  subspace_size : Int32
  max_restarts : Int32
  pairs : Array[ArnoldiRitzValue]
  residual_summary : EigenResidualSummary
  converged : Bool
  failure_reason : String
  error : @core.SparseError?
  iterations : Int32
  restarts : Int32
  cycles : Int32
  boundary_note : String
}

///|
fn restarted_arnoldi_report_error(
  subspace_size : Int32,
  max_restarts : Int32,
  error : @core.SparseError,
) -> RestartedArnoldiReport {
  RestartedArnoldiReport::{
    method_used: "RestartedArnoldi",
    subspace_size,
    max_restarts,
    pairs: [],
    residual_summary: summarize_arnoldi_residuals([]),
    converged: false,
    failure_reason: solver_report_error_reason(error),
    error: Some(error),
    iterations: 0,
    restarts: 0,
    cycles: 0,
    boundary_note: "No finite Ritz residual data is available; no accuracy conclusion is claimed.",
  }
}

///|
fn restarted_arnoldi_report_from_pairs(
  subspace_size : Int32,
  max_restarts : Int32,
  k : Int32,
  pairs : Array[ArnoldiRitzValue],
  iterations : Int32,
  restarts : Int32,
  cycles : Int32,
) -> RestartedArnoldiReport {
  let summary = summarize_arnoldi_residuals(pairs)
  let mut all_converged = pairs.length() == k
  for pair in pairs {
    if !pair.converged {
      all_converged = false
    }
  }
  let error = if all_converged {
    None
  } else {
    Some(@core.SparseError::NotConverged)
  }
  RestartedArnoldiReport::{
    method_used: "RestartedArnoldi",
    subspace_size,
    max_restarts,
    pairs,
    residual_summary: summary,
    converged: all_converged,
    failure_reason: if all_converged {
      "converged"
    } else {
      "not_converged"
    },
    error,
    iterations,
    restarts,
    cycles,
    boundary_note: summary.boundary_note,
  }
}

///|
fn restarted_arnoldi_build_basis(
  a : @core.SparseMatrix[Double],
  n : Int32,
  krylov_limit : Int32,
  matrix_scale : Double,
  initial : Array[Double],
  locked : Array[Array[Double]],
) -> Result[
  (Array[Array[Double]], Array[Array[Double]], Int32),
  @core.SparseError,
] {
  let hessenberg : Array[Array[Double]] = []
  for _row = 0; _row <= krylov_limit; _row = _row + 1 {
    hessenberg.push(Array::make(krylov_limit, 0.0))
  }
  let breakdown_eps = if matrix_scale > 0.0 {
    matrix_scale * 1.0e-14
  } else {
    1.0e-30
  }
  let basis : Array[Array[Double]] = []
  let mut current = initial.copy()
  let mut ready = false
  if locked.length() > 0 {
    let norm = eigen_orthogonalize(current, locked)
    if !eigen_is_finite(norm) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if norm > breakdown_eps {
      for index = 0; index < n; index = index + 1 {
        current[index] = current[index] / norm
      }
      ready = true
    }
  } else if eigen_normalize_in_place(current) {
    ready = true
  }
  if !ready {
    for candidate_index = 0
        candidate_index < n && !ready
        candidate_index = candidate_index + 1 {
      let candidate = Array::make(n, 0.0)
      candidate[candidate_index] = 1.0
      let norm = if locked.length() > 0 {
        eigen_orthogonalize(candidate, locked)
      } else {
        eigen_norm(candidate)
      }
      if !eigen_is_finite(norm) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      if norm > breakdown_eps {
        for index = 0; index < n; index = index + 1 {
          candidate[index] = candidate[index] / norm
        }
        current = candidate
        ready = true
      }
    }
  }
  if !ready {
    return Ok((basis, hessenberg, 0))
  }
  let mut basis_size = 0
  let mut stopped = false
  while basis_size < krylov_limit && !stopped {
    basis.push(current)
    let column = basis_size
    basis_size = basis_size + 1
    let product = match @core.spmv(a, current) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    for value in product {
      if !eigen_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    let work = product.copy()
    for row = 0; row <= column; row = row + 1 {
      let coefficient = eigen_dot(basis[row], work)
      if !eigen_is_finite(coefficient) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      hessenberg[row][column] = coefficient
      for index = 0; index < n; index = index + 1 {
        work[index] = work[index] - coefficient * basis[row][index]
      }
    }
    if locked.length() > 0 {
      for vector in locked {
        let coefficient = eigen_dot(vector, work)
        if !eigen_is_finite(coefficient) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        for index = 0; index < n; index = index + 1 {
          work[index] = work[index] - coefficient * vector[index]
        }
      }
    }
    for row = 0; row <= column; row = row + 1 {
      let correction = eigen_dot(basis[row], work)
      if !eigen_is_finite(correction) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      hessenberg[row][column] = hessenberg[row][column] + correction
      for index = 0; index < n; index = index + 1 {
        work[index] = work[index] - correction * basis[row][index]
      }
    }
    if locked.length() > 0 {
      for vector in locked {
        let correction = eigen_dot(vector, work)
        if !eigen_is_finite(correction) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        for index = 0; index < n; index = index + 1 {
          work[index] = work[index] - correction * vector[index]
        }
      }
    }
    let next_norm = eigen_norm(work)
    if !eigen_is_finite(next_norm) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if basis_size < krylov_limit {
      if next_norm <= breakdown_eps {
        stopped = true
      } else {
        hessenberg[column + 1][column] = next_norm
        for index = 0; index < n; index = index + 1 {
          work[index] = work[index] / next_norm
        }
        current = work
      }
    }
  }
  Ok((basis, hessenberg, basis_size))
}

///|
fn restarted_arnoldi_ritz_candidate(
  a : @core.SparseMatrix[Double],
  basis : Array[Array[Double]],
  hessenberg : Array[Array[Double]],
  theta : @algebra.Complex,
  n : Int32,
  matrix_scale : Double,
) -> Result[(Double, Array[Double], Array[Double]), @core.SparseError] {
  let m = basis.length()
  if m == 0 || hessenberg.length() < m {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let projection : Array[Array[@algebra.Complex]] = []
  for row = 0; row < m; row = row + 1 {
    let projection_row : Array[@algebra.Complex] = []
    for col = 0; col < m; col = col + 1 {
      projection_row.push(@algebra.Complex::new(hessenberg[row][col], 0.0))
    }
    projection.push(projection_row)
  }
  let mut y : Array[@algebra.Complex] = []
  for index = 0; index < m; index = index + 1 {
    let real_seed = ((index * 7 + 3) % 13).to_double() - 5.0
    let imag_seed = ((index * 5 + 2) % 11).to_double() - 4.0
    y.push(@algebra.Complex::new(real_seed, imag_seed))
  }
  if !eigen_complex_normalize_in_place(y) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let perturb = if matrix_scale > 0.0 { matrix_scale * 1.0e-9 } else { 1.0e-9 }
  let shift = @algebra.Complex::new(
    theta.real + perturb,
    theta.imag + 0.5 * perturb,
  )
  for _iteration = 0; _iteration < 4; _iteration = _iteration + 1 {
    let solved = match eigen_complex_solve_shifted(projection, shift, y) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !eigen_complex_normalize_in_place(solved) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    y = solved
  }
  let real_part = Array::make(n, 0.0)
  let imag_part = Array::make(n, 0.0)
  for row = 0; row < m; row = row + 1 {
    let coefficient = y[row]
    if !eigen_complex_is_finite(coefficient) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for index = 0; index < n; index = index + 1 {
      real_part[index] = real_part[index] + coefficient.real * basis[row][index]
      imag_part[index] = imag_part[index] + coefficient.imag * basis[row][index]
    }
  }
  let mut norm_squared = 0.0
  for index = 0; index < n; index = index + 1 {
    norm_squared = norm_squared +
      real_part[index] * real_part[index] +
      imag_part[index] * imag_part[index]
  }
  if !eigen_is_finite(norm_squared) || norm_squared <= 1.0e-30 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let norm = norm_squared.sqrt()
  for index = 0; index < n; index = index + 1 {
    real_part[index] = real_part[index] / norm
    imag_part[index] = imag_part[index] / norm
  }
  let product_real = match @core.spmv(a, real_part) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let product_imag = match @core.spmv(a, imag_part) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let mut residual_squared = 0.0
  for index = 0; index < n; index = index + 1 {
    let theta_real_part = theta.real * real_part[index] -
      theta.imag * imag_part[index]
    let theta_imag_part = theta.real * imag_part[index] +
      theta.imag * real_part[index]
    let diff_real = product_real[index] - theta_real_part
    let diff_imag = product_imag[index] - theta_imag_part
    residual_squared = residual_squared +
      diff_real * diff_real +
      diff_imag * diff_imag
  }
  if !eigen_is_finite(residual_squared) || residual_squared < 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok((residual_squared.sqrt(), real_part, imag_part))
}

///|
fn restarted_arnoldi_run(
  a : @core.SparseMatrix[Double],
  k : Int32,
  subspace_size : Int32,
  max_restarts : Int32,
  tol : Double,
  target : EigenvalueTarget,
  callback : (SolverIteration) -> Unit,
) -> Result[RestartedArnoldiReport, @core.SparseError] {
  let (n, matrix_scale) = match eigen_operator_validate_square(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if k <= 0 ||
    subspace_size <= 0 ||
    max_restarts < 0 ||
    !eigen_is_finite(tol) ||
    tol <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if k > n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if subspace_size < k {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let residual_scale = if matrix_scale > 1.0 { matrix_scale } else { 1.0 }
  let locked_vectors : Array[Array[Double]] = []
  let locked_reports : Array[ArnoldiRitzValue] = []
  let mut restart_seed = eigen_seed_vector_with_seed(n, 0)
  let mut restarts = 0
  let mut cycles = 0
  let mut iterations = 0
  let mut last_unconverged : Array[ArnoldiRitzValue] = []
  let mut pending = eigen_seed_vector_with_seed(n, 0)

  while cycles <= max_restarts && locked_reports.length() < k {
    let remaining_dim = n - locked_vectors.length()
    if remaining_dim <= 0 {
      break
    }
    let m_limit = if subspace_size < remaining_dim {
      subspace_size
    } else {
      remaining_dim
    }
    if m_limit <= 0 {
      break
    }
    let (basis, hessenberg, basis_size) = match
      restarted_arnoldi_build_basis(
        a, n, m_limit, matrix_scale, pending, locked_vectors,
      ) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if basis_size == 0 {
      break
    }
    cycles = cycles + 1
    iterations = iterations + basis_size
    let projection : Array[Array[@algebra.Complex]] = []
    for row = 0; row < basis_size; row = row + 1 {
      let projection_row : Array[@algebra.Complex] = []
      for col = 0; col < basis_size; col = col + 1 {
        projection_row.push(@algebra.Complex::new(hessenberg[row][col], 0.0))
      }
      projection.push(projection_row)
    }
    let ritz_values = match eigen_hessenberg_eigenvalues(projection, tol) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let order : Array[Int32] = Array::make(basis_size, 0)
    for index = 0; index < basis_size; index = index + 1 {
      order[index] = index
    }
    order.sort_by((left, right) => {
      if eigen_ritz_value_better(ritz_values[left], ritz_values[right], target) {
        -1
      } else if eigen_ritz_value_better(
          ritz_values[right],
          ritz_values[left],
          target,
        ) {
        1
      } else {
        left.compare(right)
      }
    })
    let cycle_unconverged : Array[ArnoldiRitzValue] = []
    let mut has_unconverged_vector = false
    let mut unconverged_real : Array[Double] = []
    let mut unconverged_imag : Array[Double] = []
    let mut sample_residual = 0.0
    let mut has_sample = false
    for position = 0; position < basis_size; position = position + 1 {
      if locked_reports.length() >= k {
        break
      }
      let theta = ritz_values[order[position]]
      let (residual_norm, real_part, imag_part) = match
        restarted_arnoldi_ritz_candidate(
          a, basis, hessenberg, theta, n, matrix_scale,
        ) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      if !has_sample {
        sample_residual = residual_norm
        has_sample = true
      }
      let converged = residual_norm <= tol * residual_scale
      let is_complex = theta.imag.abs() >
        1.0e-7 * (1.0 + eigen_complex_modulus(theta))
      if converged {
        if !is_complex {
          let vector = real_part.copy()
          if eigen_normalize_in_place(vector) {
            eigen_canonicalize_direction(vector)
            let real_residual = match
              eigen_pair_residual_norm(a, theta.real, vector) {
              Ok(value) => value
              Err(error) => return Err(error)
            }
            if real_residual <= tol * residual_scale {
              let duplicate = match
                eigen_is_duplicate_direction(vector, locked_vectors) {
                Ok(value) => value
                Err(error) => return Err(error)
              }
              if !duplicate {
                locked_vectors.push(vector.copy())
                if locked_reports.length() < k {
                  locked_reports.push(ArnoldiRitzValue::{
                    value: @algebra.Complex::new(theta.real, 0.0),
                    residual_norm: real_residual,
                    converged: true,
                  })
                }
              }
            }
          }
        } else {
          let mut first = real_part.copy()
          let mut first_ok = eigen_normalize_in_place(first)
          if first_ok {
            eigen_canonicalize_direction(first)
          }
          let second = imag_part.copy()
          let mut second_ok = false
          if first_ok {
            let norm = eigen_orthogonalize(second, [first])
            if eigen_is_finite(norm) && norm > 1.0e-8 {
              for index = 0; index < n; index = index + 1 {
                second[index] = second[index] / norm
              }
              eigen_canonicalize_direction(second)
              second_ok = true
            }
          }
          if !first_ok {
            first = imag_part.copy()
            first_ok = eigen_normalize_in_place(first)
            if first_ok {
              eigen_canonicalize_direction(first)
            }
          }
          let mut span_free = first_ok
          if span_free {
            let duplicate = match
              eigen_is_duplicate_direction(first, locked_vectors) {
              Ok(value) => value
              Err(error) => return Err(error)
            }
            if duplicate {
              span_free = false
            }
          }
          if span_free && second_ok {
            let duplicate = match
              eigen_is_duplicate_direction(second, locked_vectors) {
              Ok(value) => value
              Err(error) => return Err(error)
            }
            if duplicate {
              span_free = false
            }
          }
          if span_free {
            locked_vectors.push(first.copy())
            if second_ok {
              locked_vectors.push(second.copy())
            }
            let conjugate = eigen_complex_conj(theta)
            if locked_reports.length() < k {
              locked_reports.push(ArnoldiRitzValue::{
                value: theta,
                residual_norm,
                converged: true,
              })
            }
            if locked_reports.length() < k {
              locked_reports.push(ArnoldiRitzValue::{
                value: conjugate,
                residual_norm,
                converged: true,
              })
            }
          }
        }
      } else {
        cycle_unconverged.push(ArnoldiRitzValue::{
          value: theta,
          residual_norm,
          converged: false,
        })
        if !has_unconverged_vector {
          has_unconverged_vector = true
          unconverged_real = real_part
          unconverged_imag = imag_part
        }
      }
    }
    last_unconverged = cycle_unconverged
    let relative_residual = if residual_scale > 0.0 {
      sample_residual / residual_scale
    } else {
      0.0
    }
    callback(SolverIteration::{
      iteration: cycles,
      residual_norm: sample_residual,
      relative_residual,
    })
    if locked_reports.length() >= k || cycles > max_restarts {
      break
    }
    // Explicit restart: use the best unconverged Ritz vector (orthogonalized
    // against all locked vectors) as the next cycle's starting vector.
    let mut next_vector : Array[Double] = []
    if has_unconverged_vector {
      let real_norm = eigen_norm(unconverged_real)
      let imag_norm = eigen_norm(unconverged_imag)
      next_vector = if real_norm >= imag_norm {
        unconverged_real.copy()
      } else {
        unconverged_imag.copy()
      }
    } else {
      next_vector = eigen_seed_vector_with_seed(n, 1000 + cycles)
    }
    let mut vector_ready = false
    if next_vector.length() == n {
      let norm = if locked_vectors.length() > 0 {
        eigen_orthogonalize(next_vector, locked_vectors)
      } else {
        eigen_norm(next_vector)
      }
      if eigen_is_finite(norm) && norm > 1.0e-30 {
        for index = 0; index < n; index = index + 1 {
          next_vector[index] = next_vector[index] / norm
        }
        vector_ready = true
      }
    }
    if !vector_ready {
      for candidate_index = 0
          candidate_index < n && !vector_ready
          candidate_index = candidate_index + 1 {
        let candidate = Array::make(n, 0.0)
        candidate[candidate_index] = 1.0
        let norm = if locked_vectors.length() > 0 {
          eigen_orthogonalize(candidate, locked_vectors)
        } else {
          eigen_norm(candidate)
        }
        if eigen_is_finite(norm) && norm > 1.0e-30 {
          for index = 0; index < n; index = index + 1 {
            candidate[index] = candidate[index] / norm
          }
          next_vector = candidate
          vector_ready = true
        }
      }
    }
    if !vector_ready {
      break
    }
    restart_seed = next_vector
    pending = next_vector
    restarts = restarts + 1
  }
  let combined : Array[ArnoldiRitzValue] = []
  for report in locked_reports {
    combined.push(report)
  }
  for report in last_unconverged {
    if combined.length() >= k {
      break
    }
    combined.push(report)
  }
  combined.sort_by((left, right) => {
    if eigen_ritz_value_better(left.value, right.value, target) {
      -1
    } else if eigen_ritz_value_better(right.value, left.value, target) {
      1
    } else {
      0
    }
  })
  let result_pairs : Array[ArnoldiRitzValue] = []
  for report in combined {
    if result_pairs.length() >= k {
      break
    }
    result_pairs.push(report)
  }
  if restart_seed.length() == 0 {
    ignore(restart_seed)
  }
  Ok(
    restarted_arnoldi_report_from_pairs(
      subspace_size, max_restarts, k, result_pairs, iterations, restarts, cycles,
    ),
  )
}

///|
/// Explicitly restarted Arnoldi returning Ritz reports with explicit residual
/// norms and convergence flags.
///
/// `subspace_size` is the Arnoldi basis dimension per cycle (clamped to the
/// complementary dimension after locked vectors) and `max_restarts` bounds the
/// number of explicit restarts. Each cycle computes Ritz values from the
/// projected Hessenberg matrix, locks converged real/complex Ritz vectors
/// through full reorthogonalization, and, when needed, restarts from the best
/// unconverged Ritz vector. Non-symmetric Ritz residuals are Galerkin
/// diagnostics, not guaranteed eigenvalue error bounds.
pub fn restarted_arnoldi_eigen_with_residuals(
  a : @core.SparseMatrix[Double],
  k : Int32,
  subspace_size : Int32,
  max_restarts : Int32,
  tol : Double,
  target : EigenvalueTarget,
) -> Result[Array[ArnoldiRitzValue], @core.SparseError] {
  let report = match
    restarted_arnoldi_run(
      a, k, subspace_size, max_restarts, tol, target, solver_noop_iteration,
    ) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(report.pairs)
}

///|
/// Explicitly restarted Arnoldi returning selected complex Ritz values.
///
/// Returns `NotConverged` if fewer than `k` converged Ritz values are found
/// within `max_restarts` explicit restarts.
pub fn restarted_arnoldi_eigen(
  a : @core.SparseMatrix[Double],
  k : Int32,
  subspace_size : Int32,
  max_restarts : Int32,
  tol : Double,
  target : EigenvalueTarget,
) -> Result[Array[@algebra.Complex], @core.SparseError] {
  let reports = match
    restarted_arnoldi_eigen_with_residuals(
      a, k, subspace_size, max_restarts, tol, target,
    ) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if reports.length() < k {
    return Err(@core.SparseError::NotConverged)
  }
  let values : Array[@algebra.Complex] = []
  for report in reports {
    if !report.converged {
      return Err(@core.SparseError::NotConverged)
    }
    values.push(report.value)
  }
  Ok(values)
}

///|
/// Explicitly restarted Arnoldi with a diagnostic report containing residual
/// summary, convergence/failure code, restart count, cycle count, and total
/// Arnoldi steps.
pub fn restarted_arnoldi_eigen_with_report(
  a : @core.SparseMatrix[Double],
  k : Int32,
  subspace_size : Int32,
  max_restarts : Int32,
  tol : Double,
  target : EigenvalueTarget,
) -> RestartedArnoldiReport {
  match
    restarted_arnoldi_run(
      a, k, subspace_size, max_restarts, tol, target, solver_noop_iteration,
    ) {
    Ok(report) => report
    Err(error) =>
      restarted_arnoldi_report_error(subspace_size, max_restarts, error)
  }
}

///|
/// Explicitly restarted Arnoldi with a diagnostic report and additive
/// per-cycle iteration callback.
pub fn restarted_arnoldi_eigen_with_report_and_callback(
  a : @core.SparseMatrix[Double],
  k : Int32,
  subspace_size : Int32,
  max_restarts : Int32,
  tol : Double,
  target : EigenvalueTarget,
  callback : (SolverIteration) -> Unit,
) -> RestartedArnoldiReport {
  match
    restarted_arnoldi_run(
      a, k, subspace_size, max_restarts, tol, target, callback,
    ) {
    Ok(report) => report
    Err(error) =>
      restarted_arnoldi_report_error(subspace_size, max_restarts, error)
  }
}

///|
/// Explicitly restarted Arnoldi with per-cycle callback returning converged
/// complex Ritz values or `NotConverged`.
pub fn restarted_arnoldi_eigen_with_callback(
  a : @core.SparseMatrix[Double],
  k : Int32,
  subspace_size : Int32,
  max_restarts : Int32,
  tol : Double,
  target : EigenvalueTarget,
  callback : (SolverIteration) -> Unit,
) -> Result[Array[@algebra.Complex], @core.SparseError] {
  let report = match
    restarted_arnoldi_run(
      a, k, subspace_size, max_restarts, tol, target, callback,
    ) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if !report.converged || report.pairs.length() < k {
    return Err(@core.SparseError::NotConverged)
  }
  let values : Array[@algebra.Complex] = []
  for pair in report.pairs {
    if !pair.converged {
      return Err(@core.SparseError::NotConverged)
    }
    values.push(pair.value)
  }
  Ok(values)
}
