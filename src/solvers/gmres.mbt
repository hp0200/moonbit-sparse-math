///|
const GMRES_BREAKDOWN_EPS : Double = 1.0e-30

///|
fn gmres_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn gmres_dot(a : Array[Double], b : Array[Double]) -> Double {
  let mut sum = 0.0
  for i = 0; i < a.length(); i = i + 1 {
    sum = sum + a[i] * b[i]
  }
  sum
}

///|
fn gmres_norm(vector : Array[Double]) -> Double {
  gmres_dot(vector, vector).sqrt()
}

///|
fn gmres_validate(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
) -> Result[Int32, @core.SparseError] {
  if restart <= 0 || max_iter <= 0 || !gmres_is_finite(tol) || tol <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if a.row_ptr.length() == 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if a.values.length() != a.col_indices.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }

  let n = a.row_ptr.length() - 1
  if b.length() != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if a.row_ptr[0] != 0 || a.row_ptr[n] != a.values.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  for row = 0; row < n; row = row + 1 {
    let start = a.row_ptr[row]
    let end = a.row_ptr[row + 1]
    if start < 0 || end < start || end > a.values.length() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  if a.cols != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for position = 0; position < a.values.length(); position = position + 1 {
    let col = a.col_indices[position]
    if col < 0 || !gmres_is_finite(a.values[position]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if col >= n {
      return Err(@core.SparseError::DimensionMismatch)
    }
  }
  for value in b {
    if !gmres_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(n)
}

///|
fn gmres_solve_upper(
  size : Int32,
  hessenberg : Array[Array[Double]],
  transformed_rhs : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let solution = Array::make(size, 0.0)
  let mut row = size - 1
  while row >= 0 {
    let mut value = transformed_rhs[row]
    for col = row + 1; col < size; col = col + 1 {
      value = value - hessenberg[row][col] * solution[col]
    }
    let diagonal = hessenberg[row][row]
    if !gmres_is_finite(diagonal) || diagonal.abs() <= GMRES_BREAKDOWN_EPS {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    solution[row] = value / diagonal
    if !gmres_is_finite(solution[row]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    row = row - 1
  }
  Ok(solution)
}

///|
fn gmres_update_solution(
  x : Array[Double],
  basis : Array[Array[Double]],
  coefficients : Array[Double],
) -> Bool {
  for i = 0; i < coefficients.length(); i = i + 1 {
    let coefficient = coefficients[i]
    if !gmres_is_finite(coefficient) {
      return false
    }
    for row = 0; row < x.length(); row = row + 1 {
      x[row] = x[row] + coefficient * basis[i][row]
      if !gmres_is_finite(x[row]) {
        return false
      }
    }
  }
  true
}

///|
/// Solves `A x = b` with restarted GMRES for a real non-symmetric system.
///
/// `tol` is a relative residual threshold. The function returns
/// `StructuralSingular` when the sparsity pattern cannot support a full-rank
/// solve, `NotConverged` when `max_iter` Arnoldi iterations are exhausted
/// without meeting that threshold, and `NumericalBreakdown` for invalid
/// inputs, non-finite values, Arnoldi breakdown, or a singular least-squares
/// system.
fn gmres_solve_core(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  callback : (SolverIteration) -> Unit,
) -> Result[(Array[Double], Int32), @core.SparseError] {
  let n = match gmres_validate(a, b, restart, tol, max_iter) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if is_structurally_singular(a) {
    return Err(@core.SparseError::StructuralSingular)
  }
  let x = Array::make(n, 0.0)
  if n == 0 {
    return Ok((x, 0))
  }

  let residual = Array::make(n, 0.0)
  for i = 0; i < n; i = i + 1 {
    residual[i] = b[i]
  }
  let b_norm = gmres_norm(residual)
  if !gmres_is_finite(b_norm) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  gmres_emit_iteration(callback, 0, b_norm, b_norm)
  if b_norm <= GMRES_BREAKDOWN_EPS {
    return Ok((x, 0))
  }

  let restart_dimension = if restart < n { restart } else { n }
  // Reuse the Krylov basis and Hessenberg work arrays across restart cycles;
  // basis rows are fully overwritten before use, while the small Hessenberg
  // and rotation arrays are reset when a new cycle starts.
  let basis : Array[Array[Double]] = []
  for _i = 0; _i <= restart_dimension; _i = _i + 1 {
    basis.push(Array::make(n, 0.0))
  }
  let hessenberg : Array[Array[Double]] = []
  for _i = 0; _i <= restart_dimension; _i = _i + 1 {
    hessenberg.push(Array::make(restart_dimension, 0.0))
  }
  let transformed_rhs = Array::make(restart_dimension + 1, 0.0)
  let cosines = Array::make(restart_dimension, 0.0)
  let sines = Array::make(restart_dimension, 0.0)
  let mut first_cycle = true
  let mut residual_norm = b_norm
  let mut total_iterations = 0

  while total_iterations < max_iter {
    if !first_cycle {
      for row = 0; row <= restart_dimension; row = row + 1 {
        let hessenberg_row = hessenberg[row]
        for col = 0; col < restart_dimension; col = col + 1 {
          hessenberg_row[col] = 0.0
        }
      }
      for i = 0; i <= restart_dimension; i = i + 1 {
        transformed_rhs[i] = 0.0
      }
      for i = 0; i < restart_dimension; i = i + 1 {
        cosines[i] = 0.0
        sines[i] = 0.0
      }
    }
    first_cycle = false
    transformed_rhs[0] = residual_norm
    for row = 0; row < n; row = row + 1 {
      basis[0][row] = residual[row] / residual_norm
    }

    let mut basis_size = 0
    let mut current = 0
    let mut happy_breakdown = false

    while current < restart_dimension && total_iterations < max_iter {
      let product = match @core.spmv(a, basis[current]) {
        Ok(value) => value
        Err(_) => return Err(@core.SparseError::NumericalBreakdown)
      }
      // The SpMV result is freshly allocated for this iteration and not needed
      // after orthogonalization, so reuse it directly as the Arnoldi work
      // vector instead of copying it into a second temporary array.
      let work = product

      // Arnoldi orthogonalization with a second Gram-Schmidt pass for
      // numerical stability.
      for previous = 0; previous <= current; previous = previous + 1 {
        let coefficient = gmres_dot(work, basis[previous])
        hessenberg[previous][current] = coefficient
        for row = 0; row < n; row = row + 1 {
          work[row] = work[row] - coefficient * basis[previous][row]
        }
      }
      for previous = 0; previous <= current; previous = previous + 1 {
        let correction = gmres_dot(work, basis[previous])
        if correction != 0.0 {
          hessenberg[previous][current] = hessenberg[previous][current] +
            correction
          for row = 0; row < n; row = row + 1 {
            work[row] = work[row] - correction * basis[previous][row]
          }
        }
      }

      let next_norm = gmres_norm(work)
      if !gmres_is_finite(next_norm) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      hessenberg[current + 1][current] = next_norm
      total_iterations = total_iterations + 1

      for previous = 0; previous < current; previous = previous + 1 {
        let upper = hessenberg[previous][current]
        let lower = hessenberg[previous + 1][current]
        hessenberg[previous][current] = cosines[previous] * upper +
          sines[previous] * lower
        hessenberg[previous + 1][current] = -sines[previous] * upper +
          cosines[previous] * lower
      }

      let pivot = hessenberg[current][current]
      let below = hessenberg[current + 1][current]
      let rotation_norm = (pivot * pivot + below * below).sqrt()
      if !gmres_is_finite(rotation_norm) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      if rotation_norm <= GMRES_BREAKDOWN_EPS {
        basis_size = current
        happy_breakdown = true
        break
      }

      cosines[current] = pivot / rotation_norm
      sines[current] = below / rotation_norm
      hessenberg[current][current] = rotation_norm
      hessenberg[current + 1][current] = 0.0
      let previous_rhs = transformed_rhs[current]
      transformed_rhs[current] = cosines[current] * previous_rhs
      transformed_rhs[current + 1] = -sines[current] * previous_rhs
      if !gmres_is_finite(transformed_rhs[current]) ||
        !gmres_is_finite(transformed_rhs[current + 1]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      gmres_emit_iteration(
        callback,
        total_iterations,
        transformed_rhs[current + 1].abs(),
        b_norm,
      )

      basis_size = current + 1
      if transformed_rhs[current + 1].abs() / b_norm <= tol {
        let coefficients = match
          gmres_solve_upper(basis_size, hessenberg, transformed_rhs) {
          Ok(value) => value
          Err(error) => return Err(error)
        }
        if !gmres_update_solution(x, basis, coefficients) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        return Ok((x, total_iterations))
      }

      if next_norm <= GMRES_BREAKDOWN_EPS {
        happy_breakdown = true
        break
      }
      for row = 0; row < n; row = row + 1 {
        basis[current + 1][row] = work[row] / next_norm
      }
      current = current + 1
    }

    if basis_size <= 0 {
      if happy_breakdown {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      return Err(@core.SparseError::NotConverged)
    }

    let coefficients = match
      gmres_solve_upper(basis_size, hessenberg, transformed_rhs) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !gmres_update_solution(x, basis, coefficients) {
      return Err(@core.SparseError::NumericalBreakdown)
    }

    let product = match @core.spmv(a, x) {
      Ok(value) => value
      Err(_) => return Err(@core.SparseError::NumericalBreakdown)
    }
    let mut residual_squared = 0.0
    for row = 0; row < n; row = row + 1 {
      residual[row] = b[row] - product[row]
      if !gmres_is_finite(residual[row]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      residual_squared = residual_squared + residual[row] * residual[row]
    }
    if !gmres_is_finite(residual_squared) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    residual_norm = residual_squared.sqrt()
    if residual_norm / b_norm <= tol {
      return Ok((x, total_iterations))
    }
    if happy_breakdown {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }

  Err(@core.SparseError::NotConverged)
}

///|
pub fn gmres_solve(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  match gmres_solve_with_iterations(a, b, restart, tol, max_iter) {
    Ok((solution, _)) => Ok(solution)
    Err(error) => Err(error)
  }
}

///|
fn gmres_emit_iteration(
  callback : (SolverIteration) -> Unit,
  iteration : Int32,
  residual_norm : Double,
  b_norm : Double,
) -> Unit {
  let relative_residual = if b_norm > 0.0 {
    residual_norm / b_norm
  } else {
    0.0
  }
  callback(SolverIteration::{ iteration, residual_norm, relative_residual, })
}

///|
fn gmres_solve_with_iterations(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
) -> Result[(Array[Double], Int32), @core.SparseError] {
  gmres_solve_core(a, b, restart, tol, max_iter, solver_noop_iteration)
}

///|
/// Solves `A x = b` with restarted GMRES and delivers per-iteration residual
/// records through `callback`.
///
/// This is an additive counterpart of `gmres_solve`; the legacy entry point
/// and its default behavior are unchanged. Iteration `0` reports `||b||_2`;
/// each subsequent record reports the Givens-updated GMRES residual estimate
/// `|g_{k+1}|` after that Arnoldi step and its ratio to `||b||_2`. For
/// restarted solves the iteration counter continues across restart cycles,
/// and the residual trajectory is piecewise decreasing within each cycle.
/// Comparing with SciPy `gmres` callbacks requires matching the restart
/// cycle / iteration counting convention and tolerance.
pub fn gmres_solve_with_callback(
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  restart : Int32,
  tol : Double,
  max_iter : Int32,
  callback : (SolverIteration) -> Unit,
) -> Result[Array[Double], @core.SparseError] {
  match gmres_solve_core(a, b, restart, tol, max_iter, callback) {
    Ok((solution, _)) => Ok(solution)
    Err(error) => Err(error)
  }
}
