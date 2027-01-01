///|
/// Validates a square eigenproblem matrix and returns `(n, max_abs_entry)`.
///
/// This reuses `eigen_validate` for CSR structure/finiteness diagnostics and
/// adds the explicit logical-shape check `cols == rows` required by the new
/// generalized and shift-and-invert entries.
fn eigen_operator_validate_square(
  a : @core.SparseMatrix[Double],
) -> Result[(Int32, Double), @core.SparseError] {
  let (n, scale) = match eigen_validate(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if a.cols != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok((n, scale))
}

///|
/// Returns the maximum absolute stored matrix entry (zero for an empty
/// matrix). The matrix must already be validated and finite.
fn eigen_operator_max_abs(a : @core.SparseMatrix[Double]) -> Double {
  let mut scale = 0.0
  for value in a.values {
    let magnitude = value.abs()
    if magnitude > scale {
      scale = magnitude
    }
  }
  scale
}

///|
/// Builds a full-reorthogonalized Lanczos basis for a symmetric linear
/// operator supplied as `apply`, with locked eigenvectors removed from every
/// Krylov vector.
///
/// This is the operator-callback counterpart of `eigen_lanczos_build_basis`;
/// it allows shift-and-invert and generalized operators to reuse the same
/// symmetric tridiagonal projection and Jacobi extraction without forming a
/// dense operator.
fn eigen_operator_build_basis(
  n : Int32,
  krylov_limit : Int32,
  initial : Array[Double],
  locked : Array[Array[Double]],
  apply : (Array[Double]) -> Result[Array[Double], @core.SparseError],
) -> Result[
  (Array[Array[Double]], Array[Array[Double]], Int32),
  @core.SparseError,
] {
  let projected : Array[Array[Double]] = []
  for _row = 0; _row < krylov_limit; _row = _row + 1 {
    projected.push(Array::make(krylov_limit, 0.0))
  }
  let basis : Array[Array[Double]] = []
  let mut current = initial.copy()
  let initial_floor = 1.0e-30
  let mut start_ready = true
  if locked.length() > 0 {
    let locked_norm = eigen_orthogonalize(current, locked)
    if !eigen_is_finite(locked_norm) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if locked_norm > initial_floor {
      for index = 0; index < n; index = index + 1 {
        current[index] = current[index] / locked_norm
      }
    } else {
      start_ready = false
    }
  }
  let mut basis_size = 0
  let mut exhausted = false
  if !start_ready {
    let mut found = false
    for candidate_index = 0
        candidate_index < n && !found
        candidate_index = candidate_index + 1 {
      let candidate = Array::make(n, 0.0)
      candidate[candidate_index] = 1.0
      let orthogonal_norm = eigen_orthogonalize(candidate, locked)
      if !eigen_is_finite(orthogonal_norm) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      if orthogonal_norm > initial_floor {
        for index = 0; index < n; index = index + 1 {
          candidate[index] = candidate[index] / orthogonal_norm
        }
        current = candidate
        found = true
      }
    }
    if !found {
      exhausted = true
    }
  }

  while basis_size < krylov_limit && !exhausted {
    basis.push(current)
    let column = basis_size
    basis_size = basis_size + 1
    let product = match apply(current) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if product.length() != n {
      return Err(@core.SparseError::DimensionMismatch)
    }
    for value in product {
      if !eigen_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    let product_norm = eigen_norm(product)
    if !eigen_is_finite(product_norm) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let breakdown_eps = if product_norm > 1.0 {
      product_norm * 1.0e-14
    } else {
      1.0e-14
    }
    let work = product.copy()
    for row = 0; row <= column; row = row + 1 {
      let coefficient = eigen_dot(basis[row], work)
      if !eigen_is_finite(coefficient) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      projected[row][column] = coefficient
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
      projected[row][column] = projected[row][column] + correction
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
    let residual_norm = eigen_norm(work)
    if !eigen_is_finite(residual_norm) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if basis_size < krylov_limit {
      if residual_norm > breakdown_eps {
        for index = 0; index < n; index = index + 1 {
          work[index] = work[index] / residual_norm
        }
        current = work
      } else {
        let mut restarted = false
        for candidate_index = 0
            candidate_index < n && !restarted
            candidate_index = candidate_index + 1 {
          let candidate = Array::make(n, 0.0)
          candidate[candidate_index] = 1.0
          let locked_norm = eigen_orthogonalize(candidate, locked)
          if !eigen_is_finite(locked_norm) {
            return Err(@core.SparseError::NumericalBreakdown)
          }
          let mut orthogonal_norm = locked_norm
          if orthogonal_norm > breakdown_eps {
            orthogonal_norm = eigen_orthogonalize(candidate, basis)
            if !eigen_is_finite(orthogonal_norm) {
              return Err(@core.SparseError::NumericalBreakdown)
            }
          }
          if orthogonal_norm > breakdown_eps {
            for index = 0; index < n; index = index + 1 {
              candidate[index] = candidate[index] / orthogonal_norm
            }
            current = candidate
            restarted = true
          }
        }
        if !restarted {
          exhausted = true
        }
      }
    }
  }
  Ok((basis, projected, basis_size))
}

///|
/// Runs deflated symmetric Lanczos cycles for an arbitrary symmetric operator
/// whose action and Ritz-pair finalization are supplied by callbacks.
///
/// `finalize` maps a Ritz value and Ritz vector in the working (operator)
/// coordinates to `(eigenvalue, eigenvector, residual_norm, residual_scale)`
/// in the original problem coordinates. A pair is marked converged when the
/// explicit residual is finite and at most `tol * residual_scale`. The
/// callback receives one `SolverIteration` record per restart cycle with the
/// residual of the best current Ritz candidate.
fn eigen_operator_lanczos_cycles(
  n : Int32,
  k : Int32,
  max_iter : Int32,
  tol : Double,
  seed : Int32,
  apply : (Array[Double]) -> Result[Array[Double], @core.SparseError],
  finalize : (Double, Array[Double]) -> Result[
    (Double, Array[Double], Double, Double),
    @core.SparseError,
  ],
  target : EigenvalueTarget,
  callback : (SolverIteration) -> Unit,
) -> Result[Array[LanczosEigenpair], @core.SparseError] {
  let cycle_cap = match eigen_validate_parameters(n, k, max_iter, tol) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let reports : Array[LanczosEigenpair] = []
  let locked_vectors : Array[Array[Double]] = []
  let mut last_candidates : Array[LanczosEigenpair] = []
  let mut cycle_index = 0

  while reports.length() < k {
    let remaining = n - locked_vectors.length()
    if remaining <= 0 {
      break
    }
    let cycle_limit = if cycle_cap < remaining { cycle_cap } else { remaining }
    if cycle_limit <= 0 {
      break
    }
    let initial = eigen_seed_vector_with_seed(n, seed)
    let (basis, projected, basis_size) = match
      eigen_operator_build_basis(n, cycle_limit, initial, locked_vectors, apply) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if basis_size == 0 {
      break
    }
    let symmetric_projection : Array[Array[Double]] = []
    for row = 0; row < basis_size; row = row + 1 {
      let projection_row = Array::make(basis_size, 0.0)
      for col = 0; col < basis_size; col = col + 1 {
        let value = if row <= col {
          projected[row][col]
        } else {
          projected[col][row]
        }
        if !eigen_is_finite(value) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        projection_row[col] = value
      }
      symmetric_projection.push(projection_row)
    }
    let (eigenvalues, eigenvectors) = match
      eigen_symmetric_jacobi(symmetric_projection) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let order : Array[Int32] = Array::make(basis_size, 0)
    for index = 0; index < basis_size; index = index + 1 {
      order[index] = index
    }
    order.sort_by((left, right) => {
      let left_value = eigenvalues[left]
      let right_value = eigenvalues[right]
      if eigen_lanczos_value_better(left_value, right_value, target) {
        -1
      } else if eigen_lanczos_value_better(right_value, left_value, target) {
        1
      } else {
        left.compare(right)
      }
    })

    let candidates : Array[LanczosEigenpair] = []
    let mut sample_residual = 0.0
    let mut sample_scale = 1.0
    let mut has_sample = false
    let locked_before = reports.length()
    for position = 0; position < basis_size; position = position + 1 {
      let eigen_index = order[position]
      let ritz_value = eigenvalues[eigen_index]
      let vector = Array::make(n, 0.0)
      for row = 0; row < basis_size; row = row + 1 {
        let coefficient = eigenvectors[row][eigen_index]
        if !eigen_is_finite(coefficient) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        for index = 0; index < n; index = index + 1 {
          vector[index] = vector[index] + coefficient * basis[row][index]
        }
      }
      if !eigen_normalize_in_place(vector) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      let duplicate = match
        eigen_is_duplicate_direction(vector, locked_vectors) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      if duplicate {
        continue
      }
      let (eigenvalue, eigenvector, residual_norm, residual_scale) = match
        finalize(ritz_value, vector) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      if !eigen_is_finite(eigenvalue) ||
        !eigen_is_finite(residual_norm) ||
        !eigen_is_finite(residual_scale) ||
        residual_norm < 0.0 ||
        residual_scale < 0.0 {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      if !has_sample {
        sample_residual = residual_norm
        sample_scale = residual_scale
        has_sample = true
      }
      let converged = residual_norm <= tol * residual_scale
      if converged {
        locked_vectors.push(vector.copy())
        if reports.length() < k {
          reports.push(LanczosEigenpair::{
            eigenvalue,
            eigenvector,
            residual_norm,
            converged: true,
          })
        }
        if reports.length() >= k {
          break
        }
      } else if candidates.length() < k {
        candidates.push(LanczosEigenpair::{
          eigenvalue,
          eigenvector,
          residual_norm,
          converged: false,
        })
      }
    }
    last_candidates = candidates
    cycle_index = cycle_index + 1
    let relative_residual = if sample_scale > 0.0 {
      sample_residual / sample_scale
    } else {
      0.0
    }
    callback(SolverIteration::{
      iteration: cycle_index,
      residual_norm: sample_residual,
      relative_residual,
    })
    if reports.length() == locked_before && reports.length() < k {
      break
    }
  }

  if reports.length() >= k {
    return Ok(reports)
  }
  let combined = reports.copy()
  for candidate in last_candidates {
    if combined.length() >= k {
      break
    }
    combined.push(candidate)
  }
  Ok(combined)
}

///|
/// Builds the sparse shifted matrix `A - sigma I` while preserving CSR
/// structure, merging duplicate coordinates and dropping exact zeros.
fn eigen_shift_matrix(
  a : @core.SparseMatrix[Double],
  sigma : Double,
  n : Int32,
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  for row = 0; row < n; row = row + 1 {
    let entries : Array[(Int32, Double)] = []
    for position = a.row_ptr[row]
        position < a.row_ptr[row + 1]
        position = position + 1 {
      entries.push((a.col_indices[position], a.values[position]))
    }
    if sigma != 0.0 {
      entries.push((row, -sigma))
    }
    entries.sort_by((left, right) => left.0.compare(right.0))
    let mut index = 0
    while index < entries.length() {
      let column = entries[index].0
      let mut value = entries[index].1
      index = index + 1
      while index < entries.length() && entries[index].0 == column {
        value = value + entries[index].1
        if !eigen_is_finite(value) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        index = index + 1
      }
      if value != 0.0 {
        values.push(value)
        col_indices.push(column)
      }
    }
    row_ptr.push(values.length())
  }
  Ok(@core.SparseMatrix::{ values, col_indices, row_ptr, cols: n, })
}
