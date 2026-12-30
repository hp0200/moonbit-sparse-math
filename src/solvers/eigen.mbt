///|
fn eigen_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn eigen_hypot(first : Double, second : Double) -> Double {
  let first_abs = first.abs()
  let second_abs = second.abs()
  let scale = if first_abs > second_abs { first_abs } else { second_abs }
  if scale == 0.0 || !eigen_is_finite(scale) {
    return scale
  }
  let normalized_first = first / scale
  let normalized_second = second / scale
  scale *
  (normalized_first * normalized_first + normalized_second * normalized_second).sqrt()
}

///|
fn eigen_hypot3(first : Double, second : Double, third : Double) -> Double {
  let first_abs = first.abs()
  let second_abs = second.abs()
  let third_abs = third.abs()
  let mut scale = first_abs
  if second_abs > scale {
    scale = second_abs
  }
  if third_abs > scale {
    scale = third_abs
  }
  if scale == 0.0 || !eigen_is_finite(scale) {
    return scale
  }
  let normalized_first = first / scale
  let normalized_second = second / scale
  let normalized_third = third / scale
  scale *
  (normalized_first * normalized_first +
  normalized_second * normalized_second +
  normalized_third * normalized_third).sqrt()
}

///|
fn eigen_dot(first : Array[Double], second : Array[Double]) -> Double {
  let mut sum = 0.0
  for index = 0; index < first.length(); index = index + 1 {
    sum = sum + first[index] * second[index]
  }
  sum
}

///|
fn eigen_norm(vector : Array[Double]) -> Double {
  let mut sum = 0.0
  for value in vector {
    sum = sum + value * value
  }
  if !eigen_is_finite(sum) || sum < 0.0 {
    return sum
  }
  sum.sqrt()
}

///|
fn eigen_validate(
  a : @core.SparseMatrix[Double],
) -> Result[(Int32, Double), @core.SparseError] {
  if a.row_ptr.length() == 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if a.values.length() != a.col_indices.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let n = a.row_ptr.length() - 1
  if a.row_ptr[0] != 0 || a.row_ptr[n] != a.values.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut scale = 0.0
  for row = 0; row < n; row = row + 1 {
    let start = a.row_ptr[row]
    let end = a.row_ptr[row + 1]
    if start < 0 || end < start || end > a.values.length() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for position = start; position < end; position = position + 1 {
      let col = a.col_indices[position]
      let value = a.values[position]
      if col < 0 || col >= n {
        return Err(@core.SparseError::DimensionMismatch)
      }
      if !eigen_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      let magnitude = value.abs()
      if magnitude > scale {
        scale = magnitude
      }
    }
  }
  Ok((n, scale))
}

///|
fn eigen_validate_parameters(
  n : Int32,
  k : Int32,
  max_iter : Int32,
  tol : Double,
) -> Result[Int32, @core.SparseError] {
  if k <= 0 || max_iter <= 0 || !eigen_is_finite(tol) || tol <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if k > n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if max_iter < n {
    Ok(max_iter)
  } else {
    Ok(n)
  }
}

///|
fn eigen_seed_vector(n : Int32) -> Array[Double] {
  let vector : Array[Double] = Array::make(n, 0.0)
  if n == 1 {
    vector[0] = 1.0
    return vector
  }
  let mut state = 0.741953
  for index = 0; index < n; index = index + 1 {
    state = (state * 9301.0 + 49297.0) % 233280.0
    vector[index] = state / 233280.0 - 0.5
  }
  let norm = eigen_norm(vector)
  if !eigen_is_finite(norm) || norm <= 1.0e-15 {
    for index = 0; index < n; index = index + 1 {
      vector[index] = 1.0 / n.to_double().sqrt()
    }
    return vector
  }
  for index = 0; index < n; index = index + 1 {
    vector[index] = vector[index] / norm
  }
  vector
}

///|
fn eigen_normalize_in_place(vector : Array[Double]) -> Bool {
  let norm = eigen_norm(vector)
  if !eigen_is_finite(norm) || norm <= 1.0e-30 {
    return false
  }
  for index = 0; index < vector.length(); index = index + 1 {
    vector[index] = vector[index] / norm
    if !eigen_is_finite(vector[index]) {
      return false
    }
  }
  true
}

///|
fn eigen_orthogonalize(
  candidate : Array[Double],
  basis : Array[Array[Double]],
) -> Double {
  for _pass = 0; _pass < 2; _pass = _pass + 1 {
    for vector in basis {
      let coefficient = eigen_dot(vector, candidate)
      if !eigen_is_finite(coefficient) {
        return coefficient
      }
      for index = 0; index < candidate.length(); index = index + 1 {
        candidate[index] = candidate[index] - coefficient * vector[index]
      }
    }
  }
  eigen_norm(candidate)
}

///|
fn eigen_canonicalize_direction(vector : Array[Double]) -> Unit {
  let mut largest_index = 0
  let mut largest = 0.0
  for index = 0; index < vector.length(); index = index + 1 {
    let magnitude = vector[index].abs()
    if magnitude > largest {
      largest = magnitude
      largest_index = index
    }
  }
  if largest > 0.0 && vector[largest_index] < 0.0 {
    for index = 0; index < vector.length(); index = index + 1 {
      vector[index] = -vector[index]
    }
  }
}

///|
/// Jacobi eigensolver for a dense real symmetric matrix.
///
/// Eigenvectors are returned by columns: `vectors[row][column]`.
fn eigen_symmetric_jacobi(
  matrix : Array[Array[Double]],
) -> Result[(Array[Double], Array[Array[Double]]), @core.SparseError] {
  let n = matrix.length()
  if n == 0 {
    return Ok(([], []))
  }
  let work : Array[Array[Double]] = []
  let vectors : Array[Array[Double]] = []
  for row = 0; row < n; row = row + 1 {
    work.push(matrix[row].copy())
    let identity_row = Array::make(n, 0.0)
    identity_row[row] = 1.0
    vectors.push(identity_row)
  }

  let max_sweeps = 80
  let mut converged = false
  for _sweep = 0; _sweep < max_sweeps; _sweep = _sweep + 1 {
    let mut diagonal_scale = 0.0
    for index = 0; index < n; index = index + 1 {
      let magnitude = work[index][index].abs()
      if magnitude > diagonal_scale {
        diagonal_scale = magnitude
      }
    }
    let threshold = if diagonal_scale > 0.0 {
      diagonal_scale * 1.0e-15
    } else {
      1.0e-300
    }
    let mut rotated = false
    for first = 0; first < n - 1; first = first + 1 {
      for second = first + 1; second < n; second = second + 1 {
        let off_diagonal = work[first][second]
        if off_diagonal.abs() <= threshold {
          continue
        }
        let first_diagonal = work[first][first]
        let second_diagonal = work[second][second]
        let theta = (second_diagonal - first_diagonal) / (2.0 * off_diagonal)
        let theta_abs = theta.abs()
        let denominator = theta_abs + eigen_hypot(theta, 1.0)
        let tangent = if theta >= 0.0 {
          1.0 / denominator
        } else {
          -1.0 / denominator
        }
        let cosine = 1.0 / eigen_hypot(tangent, 1.0)
        let sine = tangent * cosine
        if !eigen_is_finite(cosine) || !eigen_is_finite(sine) {
          return Err(@core.SparseError::NumericalBreakdown)
        }

        for row = 0; row < n; row = row + 1 {
          if row != first && row != second {
            let first_value = work[row][first]
            let second_value = work[row][second]
            let new_first = cosine * first_value - sine * second_value
            let new_second = sine * first_value + cosine * second_value
            if !eigen_is_finite(new_first) || !eigen_is_finite(new_second) {
              return Err(@core.SparseError::NumericalBreakdown)
            }
            work[row][first] = new_first
            work[first][row] = new_first
            work[row][second] = new_second
            work[second][row] = new_second
          }
        }

        let updated_first = cosine * cosine * first_diagonal -
          2.0 * sine * cosine * off_diagonal +
          sine * sine * second_diagonal
        let updated_second = sine * sine * first_diagonal +
          2.0 * sine * cosine * off_diagonal +
          cosine * cosine * second_diagonal
        if !eigen_is_finite(updated_first) || !eigen_is_finite(updated_second) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
        work[first][first] = updated_first
        work[second][second] = updated_second
        work[first][second] = 0.0
        work[second][first] = 0.0

        for row = 0; row < n; row = row + 1 {
          let first_value = vectors[row][first]
          let second_value = vectors[row][second]
          vectors[row][first] = cosine * first_value - sine * second_value
          vectors[row][second] = sine * first_value + cosine * second_value
        }
        rotated = true
      }
    }
    if !rotated {
      converged = true
      break
    }
  }
  if !converged {
    return Err(@core.SparseError::NotConverged)
  }
  let eigenvalues = Array::make(n, 0.0)
  for index = 0; index < n; index = index + 1 {
    let eigenvalue = work[index][index]
    if !eigen_is_finite(eigenvalue) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    eigenvalues[index] = eigenvalue
  }
  Ok((eigenvalues, vectors))
}

///|
fn eigen_order_by_magnitude(values : Array[Double]) -> Array[Int32] {
  let count = values.length()
  let order : Array[Int32] = Array::make(count, 0)
  for index = 0; index < count; index = index + 1 {
    order[index] = index
  }
  for first = 0; first < count; first = first + 1 {
    let mut best = first
    for second = first + 1; second < count; second = second + 1 {
      let candidate_magnitude = values[order[second]].abs()
      let best_magnitude = values[order[best]].abs()
      if candidate_magnitude > best_magnitude ||
        (
          candidate_magnitude == best_magnitude &&
          values[order[second]] > values[order[best]]
        ) {
        best = second
      }
    }
    if best != first {
      let saved = order[first]
      order[first] = order[best]
      order[best] = saved
    }
  }
  order
}

///|
/// Single-basis Lanczos baseline used for no-deflation comparisons and as a
/// fallback when deflation cannot collect enough converged pairs.
fn eigen_lanczos_no_deflation_reports(
  a : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
  seed : Int32,
) -> Result[Array[LanczosEigenpair], @core.SparseError] {
  let (n, matrix_scale) = match eigen_validate(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let krylov_limit = match eigen_validate_parameters(n, k, max_iter, tol) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if !@algebra.is_symmetric(a) {
    return Err(@core.SparseError::NumericalBreakdown)
  }

  let breakdown_eps = if matrix_scale > 0.0 {
    matrix_scale * 1.0e-14
  } else {
    1.0e-30
  }
  let projected : Array[Array[Double]] = []
  for _row = 0; _row < krylov_limit; _row = _row + 1 {
    projected.push(Array::make(krylov_limit, 0.0))
  }
  let basis : Array[Array[Double]] = []
  let mut current = eigen_seed_vector_with_seed(n, seed)
  let mut basis_size = 0
  let mut exhausted = false

  while basis_size < krylov_limit && !exhausted {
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
      projected[row][column] = coefficient
      for index = 0; index < n; index = index + 1 {
        work[index] = work[index] - coefficient * basis[row][index]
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
          let orthogonal_norm = eigen_orthogonalize(candidate, basis)
          if !eigen_is_finite(orthogonal_norm) {
            return Err(@core.SparseError::NumericalBreakdown)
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

  if basis_size < k {
    return Err(@core.SparseError::NotConverged)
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
  let order = eigen_order_by_magnitude(eigenvalues)
  let residual_scale = if matrix_scale > 1.0 { matrix_scale } else { 1.0 }
  let reports : Array[LanczosEigenpair] = []

  for position = 0; position < k; position = position + 1 {
    let eigen_index = order[position]
    let eigenvalue = eigenvalues[eigen_index]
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
    eigen_canonicalize_direction(vector)

    let product = match @core.spmv(a, vector) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let mut residual_squared = 0.0
    for index = 0; index < n; index = index + 1 {
      let difference = product[index] - eigenvalue * vector[index]
      residual_squared = residual_squared + difference * difference
    }
    if !eigen_is_finite(residual_squared) || residual_squared < 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let residual_norm = residual_squared.sqrt()
    reports.push(LanczosEigenpair::{
      eigenvalue,
      eigenvector: vector,
      residual_norm,
      converged: residual_norm <= tol * residual_scale,
    })
  }
  Ok(reports)
}

///|
fn eigen_complex_is_finite(value : @algebra.Complex) -> Bool {
  eigen_is_finite(value.real) && eigen_is_finite(value.imag)
}

///|
fn eigen_complex_add(
  first : @algebra.Complex,
  second : @algebra.Complex,
) -> @algebra.Complex {
  @algebra.Complex::new(first.real + second.real, first.imag + second.imag)
}

///|
fn eigen_complex_sub(
  first : @algebra.Complex,
  second : @algebra.Complex,
) -> @algebra.Complex {
  @algebra.Complex::new(first.real - second.real, first.imag - second.imag)
}

///|
fn eigen_complex_mul(
  first : @algebra.Complex,
  second : @algebra.Complex,
) -> @algebra.Complex {
  @algebra.Complex::new(
    first.real * second.real - first.imag * second.imag,
    first.real * second.imag + first.imag * second.real,
  )
}

///|
fn eigen_complex_scale(
  value : @algebra.Complex,
  scalar : Double,
) -> @algebra.Complex {
  @algebra.Complex::new(value.real * scalar, value.imag * scalar)
}

///|
fn eigen_complex_neg(value : @algebra.Complex) -> @algebra.Complex {
  @algebra.Complex::new(-value.real, -value.imag)
}

///|
fn eigen_complex_conj(value : @algebra.Complex) -> @algebra.Complex {
  @algebra.Complex::new(value.real, -value.imag)
}

///|
fn eigen_complex_modulus(value : @algebra.Complex) -> Double {
  eigen_hypot(value.real, value.imag)
}

///|
fn eigen_complex_sqrt(value : @algebra.Complex) -> @algebra.Complex {
  let modulus = eigen_complex_modulus(value)
  if modulus == 0.0 || !eigen_is_finite(modulus) {
    return @algebra.Complex::new(0.0, 0.0)
  }
  let real_squared = (modulus + value.real) * 0.5
  let imag_squared = (modulus - value.real) * 0.5
  let real_part = (if real_squared > 0.0 { real_squared } else { 0.0 }).sqrt()
  let imag_magnitude = (if imag_squared > 0.0 { imag_squared } else { 0.0 }).sqrt()
  let imag_part = if value.imag >= 0.0 {
    imag_magnitude
  } else {
    -imag_magnitude
  }
  @algebra.Complex::new(real_part, imag_part)
}

///|
fn eigen_wilkinson_shift(
  first_diagonal : @algebra.Complex,
  upper : @algebra.Complex,
  lower : @algebra.Complex,
  second_diagonal : @algebra.Complex,
) -> @algebra.Complex {
  let half_difference = eigen_complex_scale(
    eigen_complex_sub(first_diagonal, second_diagonal),
    0.5,
  )
  let discriminant = eigen_complex_add(
    eigen_complex_mul(half_difference, half_difference),
    eigen_complex_mul(upper, lower),
  )
  let root = eigen_complex_sqrt(discriminant)
  let mean = eigen_complex_scale(
    eigen_complex_add(first_diagonal, second_diagonal),
    0.5,
  )
  let first_candidate = eigen_complex_add(mean, root)
  let second_candidate = eigen_complex_sub(mean, root)
  let first_distance = eigen_complex_modulus(
    eigen_complex_sub(first_candidate, second_diagonal),
  )
  let second_distance = eigen_complex_modulus(
    eigen_complex_sub(second_candidate, second_diagonal),
  )
  if first_distance <= second_distance {
    first_candidate
  } else {
    second_candidate
  }
}

///|
fn eigen_hessenberg_qr_step(
  matrix : Array[Array[@algebra.Complex]],
  start : Int32,
  end : Int32,
  shift : @algebra.Complex,
) -> Result[Unit, @core.SparseError] {
  let cosines : Array[@algebra.Complex] = []
  let sines : Array[@algebra.Complex] = []
  for index = start; index <= end; index = index + 1 {
    matrix[index][index] = eigen_complex_sub(matrix[index][index], shift)
  }

  for row = start; row < end; row = row + 1 {
    let upper = matrix[row][row]
    let lower = matrix[row + 1][row]
    let full_norm = eigen_hypot3(
      upper.real,
      upper.imag,
      eigen_hypot(lower.real, lower.imag),
    )
    if full_norm == 0.0 || !eigen_is_finite(full_norm) {
      cosines.push(@algebra.Complex::new(1.0, 0.0))
      sines.push(@algebra.Complex::new(0.0, 0.0))
      continue
    }
    let cosine = eigen_complex_scale(upper, 1.0 / full_norm)
    let sine = eigen_complex_scale(lower, 1.0 / full_norm)
    cosines.push(cosine)
    sines.push(sine)
    let cosine_conjugate = eigen_complex_conj(cosine)
    let sine_conjugate = eigen_complex_conj(sine)
    for col = start; col <= end; col = col + 1 {
      let top = matrix[row][col]
      let bottom = matrix[row + 1][col]
      let new_top = eigen_complex_add(
        eigen_complex_mul(cosine_conjugate, top),
        eigen_complex_mul(sine_conjugate, bottom),
      )
      let new_bottom = eigen_complex_add(
        eigen_complex_mul(eigen_complex_neg(sine), top),
        eigen_complex_mul(cosine, bottom),
      )
      if !eigen_complex_is_finite(new_top) ||
        !eigen_complex_is_finite(new_bottom) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      matrix[row][col] = new_top
      matrix[row + 1][col] = new_bottom
    }
  }

  let rotation_count = cosines.length()
  for rotation = 0; rotation < rotation_count; rotation = rotation + 1 {
    let row = start + rotation
    let cosine = cosines[rotation]
    let sine = sines[rotation]
    let sine_conjugate = eigen_complex_conj(sine)
    let cosine_conjugate = eigen_complex_conj(cosine)
    for index = start; index <= end; index = index + 1 {
      let left = matrix[index][row]
      let right = matrix[index][row + 1]
      let new_left = eigen_complex_add(
        eigen_complex_mul(left, cosine),
        eigen_complex_mul(right, sine),
      )
      let new_right = eigen_complex_add(
        eigen_complex_mul(eigen_complex_neg(left), sine_conjugate),
        eigen_complex_mul(right, cosine_conjugate),
      )
      if !eigen_complex_is_finite(new_left) ||
        !eigen_complex_is_finite(new_right) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      matrix[index][row] = new_left
      matrix[index][row + 1] = new_right
    }
  }

  for index = start; index <= end; index = index + 1 {
    matrix[index][index] = eigen_complex_add(matrix[index][index], shift)
  }
  for row = start; row <= end; row = row + 1 {
    for col = start; col <= end; col = col + 1 {
      if !eigen_complex_is_finite(matrix[row][col]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
  }
  Ok(())
}

///|
fn eigen_hessenberg_eigenvalues(
  original : Array[Array[@algebra.Complex]],
  tol : Double,
) -> Result[Array[@algebra.Complex], @core.SparseError] {
  let n = original.length()
  if n == 0 {
    return Ok([])
  }
  let matrix : Array[Array[@algebra.Complex]] = []
  let mut scale = 0.0
  for row = 0; row < n; row = row + 1 {
    let copied = original[row].copy()
    for value in copied {
      if !eigen_complex_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      let magnitude = eigen_complex_modulus(value)
      if magnitude > scale {
        scale = magnitude
      }
    }
    matrix.push(copied)
  }
  let scale_floor = if scale > 0.0 { scale } else { 1.0 }
  let mut qr_epsilon = tol * 1.0e-2
  if qr_epsilon < 1.0e-15 {
    qr_epsilon = 1.0e-15
  }
  if qr_epsilon > 1.0e-11 {
    qr_epsilon = 1.0e-11
  }

  let eigenvalues : Array[@algebra.Complex] = []
  let mut high = n - 1
  let mut active_iterations = 0
  while high >= 0 {
    let mut low = high
    while low > 0 {
      let diagonal_scale = eigen_complex_modulus(matrix[low - 1][low - 1]) +
        eigen_complex_modulus(matrix[low][low])
      let threshold = qr_epsilon *
        (if diagonal_scale > 0.0 { diagonal_scale } else { scale_floor })
      if eigen_complex_modulus(matrix[low][low - 1]) <= threshold {
        matrix[low][low - 1] = @algebra.Complex::new(0.0, 0.0)
        break
      }
      low = low - 1
    }

    if low == high {
      eigenvalues.push(matrix[high][high])
      high = high - 1
      active_iterations = 0
      continue
    }

    if high - low == 1 {
      let first_diagonal = matrix[low][low]
      let upper = matrix[low][high]
      let lower = matrix[high][low]
      let second_diagonal = matrix[high][high]
      let half_difference = eigen_complex_scale(
        eigen_complex_sub(first_diagonal, second_diagonal),
        0.5,
      )
      let discriminant = eigen_complex_add(
        eigen_complex_mul(half_difference, half_difference),
        eigen_complex_mul(upper, lower),
      )
      let root = eigen_complex_sqrt(discriminant)
      let mean = eigen_complex_scale(
        eigen_complex_add(first_diagonal, second_diagonal),
        0.5,
      )
      eigenvalues.push(eigen_complex_add(mean, root))
      eigenvalues.push(eigen_complex_sub(mean, root))
      high = high - 2
      active_iterations = 0
      continue
    }

    active_iterations = active_iterations + 1
    if active_iterations > 300 {
      return Err(@core.SparseError::NotConverged)
    }
    let shift = eigen_wilkinson_shift(
      matrix[high - 1][high - 1],
      matrix[high - 1][high],
      matrix[high][high - 1],
      matrix[high][high],
    )
    match eigen_hessenberg_qr_step(matrix, low, high, shift) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
  }
  Ok(eigenvalues)
}

///|
fn eigen_order_complex_by_magnitude(
  values : Array[@algebra.Complex],
) -> Array[Int32] {
  let count = values.length()
  let order : Array[Int32] = Array::make(count, 0)
  for index = 0; index < count; index = index + 1 {
    order[index] = index
  }
  for first = 0; first < count; first = first + 1 {
    let mut best = first
    for second = first + 1; second < count; second = second + 1 {
      let candidate_magnitude = eigen_complex_modulus(values[order[second]])
      let best_magnitude = eigen_complex_modulus(values[order[best]])
      if candidate_magnitude > best_magnitude ||
        (
          candidate_magnitude == best_magnitude &&
          values[order[second]].real > values[order[best]].real
        ) {
        best = second
      }
    }
    if best != first {
      let saved = order[first]
      order[first] = order[best]
      order[best] = saved
    }
  }
  order
}

///|
/// Internal Arnoldi implementation returning Ritz values together with
/// explicit residual norms computed from the Ritz vectors.
fn eigen_arnoldi_with_reports(
  a : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
) -> Result[Array[ArnoldiRitzValue], @core.SparseError] {
  let (n, matrix_scale) = match eigen_validate(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let krylov_limit = match eigen_validate_parameters(n, k, max_iter, tol) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let breakdown_eps = if matrix_scale > 0.0 {
    matrix_scale * 1.0e-14
  } else {
    1.0e-30
  }
  let hessenberg : Array[Array[Double]] = []
  for _row = 0; _row <= krylov_limit; _row = _row + 1 {
    hessenberg.push(Array::make(krylov_limit, 0.0))
  }
  let basis : Array[Array[Double]] = []
  let mut current = eigen_seed_vector(n)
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

  if basis_size < k {
    return Err(@core.SparseError::NotConverged)
  }
  let complex_projection : Array[Array[@algebra.Complex]] = []
  for row = 0; row < basis_size; row = row + 1 {
    let projection_row : Array[@algebra.Complex] = []
    for col = 0; col < basis_size; col = col + 1 {
      projection_row.push(@algebra.Complex::new(hessenberg[row][col], 0.0))
    }
    complex_projection.push(projection_row)
  }
  let eigenvalues = match
    eigen_hessenberg_eigenvalues(complex_projection, tol) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let order = eigen_order_complex_by_magnitude(eigenvalues)
  let residual_scale = if matrix_scale > 1.0 { matrix_scale } else { 1.0 }
  let reports : Array[ArnoldiRitzValue] = []
  for position = 0; position < k; position = position + 1 {
    let value = eigenvalues[order[position]]
    let residual_norm = match
      eigen_arnoldi_ritz_residual(
        a, basis, complex_projection, value, n, matrix_scale,
      ) {
      Ok(norm) => norm
      Err(error) => return Err(error)
    }
    reports.push(ArnoldiRitzValue::{
      value,
      residual_norm,
      converged: residual_norm <= tol * residual_scale,
    })
  }
  Ok(reports)
}

///|
const EIGEN_DEFAULT_SEED : Int32 = 0

///|
/// Additive configuration for Lanczos eigenpair extraction.
///
/// `seed = 0` keeps the historical deterministic initial vector. `deflation`
/// locks converged eigenpairs and orthogonalizes subsequent Krylov cycles
/// against them; disabling it is intended for baseline comparisons.
pub(all) struct LanczosOptions {
  seed : Int32
  deflation : Bool
}

///|
pub fn LanczosOptions::default() -> LanczosOptions {
  LanczosOptions::{ seed: EIGEN_DEFAULT_SEED, deflation: true, }
}

///|
pub fn LanczosOptions::new(seed : Int32, deflation : Bool) -> LanczosOptions {
  LanczosOptions::{ seed, deflation, }
}

///|
/// Lanczos eigenpair with explicit residual norm and convergence state.
pub(all) struct LanczosEigenpair {
  eigenvalue : Double
  eigenvector : Array[Double]
  residual_norm : Double
  converged : Bool
}

///|
/// Arnoldi Ritz value with explicit Ritz residual norm and convergence state.
///
/// `residual_norm` is the explicitly computed `||A u - theta u||_2` for the
/// corresponding Ritz vector `u`, and `converged` only reports whether that
/// residual satisfies the requested tolerance criterion. For non-symmetric
/// matrices these are Galerkin approximations: the residual is a diagnostic,
/// not a guaranteed bound on eigenvalue error, especially for defective or
/// highly non-normal matrices. No additional eigenvalue/eigenvector error
/// guarantee API is provided.
pub(all) struct ArnoldiRitzValue {
  value : @algebra.Complex
  residual_norm : Double
  converged : Bool
}

///|
fn eigen_seed_vector_with_seed(n : Int32, seed : Int32) -> Array[Double] {
  if seed == EIGEN_DEFAULT_SEED {
    return eigen_seed_vector(n)
  }
  let vector : Array[Double] = Array::make(n, 0.0)
  if n == 1 {
    vector[0] = 1.0
    return vector
  }
  let raw = (seed.to_double() * 9301.0 + 49297.0) % 233280.0
  let mut state = if raw < 0.0 { raw + 233280.0 } else { raw }
  if state == 0.0 {
    state = 131071.0
  }
  for index = 0; index < n; index = index + 1 {
    state = (state * 9301.0 + 49297.0) % 233280.0
    vector[index] = state / 233280.0 - 0.5
  }
  let norm = eigen_norm(vector)
  if !eigen_is_finite(norm) || norm <= 1.0e-15 {
    for index = 0; index < n; index = index + 1 {
      vector[index] = 1.0 / n.to_double().sqrt()
    }
    return vector
  }
  for index = 0; index < n; index = index + 1 {
    vector[index] = vector[index] / norm
  }
  vector
}

///|
fn eigen_pair_residual_norm(
  a : @core.SparseMatrix[Double],
  eigenvalue : Double,
  vector : Array[Double],
) -> Result[Double, @core.SparseError] {
  let product = match @core.spmv(a, vector) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let mut squared = 0.0
  for index = 0; index < vector.length(); index = index + 1 {
    let difference = product[index] - eigenvalue * vector[index]
    squared = squared + difference * difference
  }
  if !eigen_is_finite(squared) || squared < 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(squared.sqrt())
}

///|
fn eigen_is_duplicate_direction(
  vector : Array[Double],
  locked : Array[Array[Double]],
) -> Result[Bool, @core.SparseError] {
  for existing in locked {
    let overlap = eigen_dot(existing, vector)
    if !eigen_is_finite(overlap) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if overlap.abs() > 1.0 - 1.0e-8 {
      return Ok(true)
    }
  }
  Ok(false)
}

///|
fn eigen_lanczos_build_basis(
  a : @core.SparseMatrix[Double],
  n : Int32,
  matrix_scale : Double,
  krylov_limit : Int32,
  initial : Array[Double],
  locked : Array[Array[Double]],
) -> Result[
  (Array[Array[Double]], Array[Array[Double]], Int32),
  @core.SparseError,
] {
  let breakdown_eps = if matrix_scale > 0.0 {
    matrix_scale * 1.0e-14
  } else {
    1.0e-30
  }
  let projected : Array[Array[Double]] = []
  for _row = 0; _row < krylov_limit; _row = _row + 1 {
    projected.push(Array::make(krylov_limit, 0.0))
  }
  let basis : Array[Array[Double]] = []
  let mut current = initial.copy()
  let mut start_ready = true
  if locked.length() > 0 {
    let locked_norm = eigen_orthogonalize(current, locked)
    if !eigen_is_finite(locked_norm) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if locked_norm > breakdown_eps {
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
      if orthogonal_norm > breakdown_eps {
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
fn eigen_lanczos_deflated_reports(
  a : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
  seed : Int32,
) -> Result[Array[LanczosEigenpair], @core.SparseError] {
  let (n, matrix_scale) = match eigen_validate(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  match eigen_validate_parameters(n, k, max_iter, tol) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  if !@algebra.is_symmetric(a) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let residual_scale = if matrix_scale > 1.0 { matrix_scale } else { 1.0 }
  let seed_vector = eigen_seed_vector_with_seed(n, seed)
  let locked_values : Array[Double] = []
  let locked_vectors : Array[Array[Double]] = []
  let locked_residuals : Array[Double] = []

  while locked_values.length() < k {
    let remaining_dim = n - locked_vectors.length()
    if remaining_dim <= 0 {
      break
    }
    let cycle_limit = if max_iter < remaining_dim {
      max_iter
    } else {
      remaining_dim
    }
    let (basis, projected, basis_size) = match
      eigen_lanczos_build_basis(
        a, n, matrix_scale, cycle_limit, seed_vector, locked_vectors,
      ) {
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
    let order = eigen_order_by_magnitude(eigenvalues)
    let locked_before = locked_values.length()
    for position = 0; position < eigenvalues.length(); position = position + 1 {
      let eigen_index = order[position]
      let eigenvalue = eigenvalues[eigen_index]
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
      eigen_canonicalize_direction(vector)
      let residual_norm = match
        eigen_pair_residual_norm(a, eigenvalue, vector) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      if residual_norm <= tol * residual_scale {
        let duplicate = match
          eigen_is_duplicate_direction(vector, locked_vectors) {
          Ok(value) => value
          Err(error) => return Err(error)
        }
        if !duplicate {
          locked_values.push(eigenvalue)
          locked_vectors.push(vector)
          locked_residuals.push(residual_norm)
        }
      }
    }
    if locked_values.length() == locked_before {
      break
    }
  }

  if locked_values.length() >= k {
    let order = eigen_order_by_magnitude(locked_values)
    let reports : Array[LanczosEigenpair] = []
    for position = 0; position < k; position = position + 1 {
      let eigen_index = order[position]
      reports.push(LanczosEigenpair::{
        eigenvalue: locked_values[eigen_index],
        eigenvector: locked_vectors[eigen_index],
        residual_norm: locked_residuals[eigen_index],
        converged: true,
      })
    }
    return Ok(reports)
  }
  eigen_lanczos_no_deflation_reports(a, k, max_iter, tol, seed)
}

///|
/// Computes `k` extreme eigenpairs of a real symmetric sparse matrix with
/// deflation and explicit residual reports.
///
/// Converged eigenpairs are locked and removed from subsequent Krylov cycles by
/// full reorthogonalization against the locked vectors. Each report carries the
/// explicit residual norm `||A v - lambda v||_2` and a `converged` flag using
/// the threshold `tol * max(max_abs_entry(A), 1)`. When enough converged pairs
/// cannot be collected, the reports fall back to the single-basis path with
/// honest per-pair convergence flags; `lanczos_eigen` returns `NotConverged`
/// if any requested pair is not converged.
pub fn lanczos_eigen_with_options(
  a : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
  options : LanczosOptions,
) -> Result[Array[LanczosEigenpair], @core.SparseError] {
  if options.deflation {
    eigen_lanczos_deflated_reports(a, k, max_iter, tol, options.seed)
  } else {
    eigen_lanczos_no_deflation_reports(a, k, max_iter, tol, options.seed)
  }
}

///|
/// Computes the `k` extreme eigenpairs of a real symmetric sparse matrix.
///
/// The Krylov process uses full reorthogonalized Lanczos iterations with
/// eigenpair deflation and matrix-vector products through `@core.spmv`.
/// Eigenpairs are ordered by descending eigenvalue magnitude. Returns
/// `NotConverged` when any requested eigenpair does not meet the explicit
/// residual threshold within `max_iter` iterations. Use
/// `lanczos_eigen_with_options` for a configurable seed, residual reports, or
/// a no-deflation baseline.
pub fn lanczos_eigen(
  a : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
) -> Result[Array[(Double, Array[Double])], @core.SparseError] {
  let reports = match
    lanczos_eigen_with_options(a, k, max_iter, tol, LanczosOptions::default()) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let pairs : Array[(Double, Array[Double])] = []
  for report in reports {
    if !report.converged {
      return Err(@core.SparseError::NotConverged)
    }
    pairs.push((report.eigenvalue, report.eigenvector))
  }
  Ok(pairs)
}

///|
fn eigen_complex_div(
  first : @algebra.Complex,
  second : @algebra.Complex,
) -> @algebra.Complex {
  let denominator = second.real * second.real + second.imag * second.imag
  if denominator == 0.0 || !eigen_is_finite(denominator) {
    return @algebra.Complex::new(0.0 / 0.0, 0.0 / 0.0)
  }
  let inverse = 1.0 / denominator
  @algebra.Complex::new(
    (first.real * second.real + first.imag * second.imag) * inverse,
    (first.imag * second.real - first.real * second.imag) * inverse,
  )
}

///|
fn eigen_complex_normalize_in_place(vector : Array[@algebra.Complex]) -> Bool {
  let mut squared = 0.0
  for value in vector {
    if !eigen_complex_is_finite(value) {
      return false
    }
    squared = squared + value.real * value.real + value.imag * value.imag
  }
  if !eigen_is_finite(squared) || squared <= 1.0e-30 {
    return false
  }
  let norm = squared.sqrt()
  if !eigen_is_finite(norm) {
    return false
  }
  for index = 0; index < vector.length(); index = index + 1 {
    vector[index] = eigen_complex_scale(vector[index], 1.0 / norm)
    if !eigen_complex_is_finite(vector[index]) {
      return false
    }
  }
  true
}

///|
fn eigen_complex_solve_shifted(
  matrix : Array[Array[@algebra.Complex]],
  shift : @algebra.Complex,
  rhs : Array[@algebra.Complex],
) -> Result[Array[@algebra.Complex], @core.SparseError] {
  let size = matrix.length()
  if size == 0 || rhs.length() != size {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let work_matrix : Array[Array[@algebra.Complex]] = []
  for row = 0; row < size; row = row + 1 {
    let row_copy = matrix[row].copy()
    row_copy[row] = eigen_complex_sub(row_copy[row], shift)
    work_matrix.push(row_copy)
  }
  let work_rhs = rhs.copy()
  for col = 0; col < size; col = col + 1 {
    let mut pivot_row = col
    let mut pivot_modulus = eigen_complex_modulus(work_matrix[col][col])
    if !eigen_is_finite(pivot_modulus) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    for row = col + 1; row < size; row = row + 1 {
      let magnitude = eigen_complex_modulus(work_matrix[row][col])
      if !eigen_is_finite(magnitude) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      if magnitude > pivot_modulus {
        pivot_modulus = magnitude
        pivot_row = row
      }
    }
    if pivot_modulus <= 1.0e-300 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    if pivot_row != col {
      let saved_row = work_matrix[col]
      work_matrix[col] = work_matrix[pivot_row]
      work_matrix[pivot_row] = saved_row
      let saved_rhs = work_rhs[col]
      work_rhs[col] = work_rhs[pivot_row]
      work_rhs[pivot_row] = saved_rhs
    }
    let pivot = work_matrix[col][col]
    for row = col + 1; row < size; row = row + 1 {
      let entry = work_matrix[row][col]
      if entry.real == 0.0 && entry.imag == 0.0 {
        continue
      }
      let factor = eigen_complex_div(entry, pivot)
      if !eigen_complex_is_finite(factor) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      work_matrix[row][col] = @algebra.Complex::new(0.0, 0.0)
      for target = col + 1; target < size; target = target + 1 {
        work_matrix[row][target] = eigen_complex_sub(
          work_matrix[row][target],
          eigen_complex_mul(factor, work_matrix[col][target]),
        )
        if !eigen_complex_is_finite(work_matrix[row][target]) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
      }
      work_rhs[row] = eigen_complex_sub(
        work_rhs[row],
        eigen_complex_mul(factor, work_rhs[col]),
      )
      if !eigen_complex_is_finite(work_rhs[row]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
  }
  let solution : Array[@algebra.Complex] = []
  for _index = 0; _index < size; _index = _index + 1 {
    solution.push(@algebra.Complex::new(0.0, 0.0))
  }
  let mut row = size - 1
  while row >= 0 {
    let mut sum = work_rhs[row]
    for col = row + 1; col < size; col = col + 1 {
      sum = eigen_complex_sub(
        sum,
        eigen_complex_mul(work_matrix[row][col], solution[col]),
      )
    }
    let diagonal = work_matrix[row][row]
    if eigen_complex_modulus(diagonal) <= 1.0e-300 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    solution[row] = eigen_complex_div(sum, diagonal)
    if !eigen_complex_is_finite(solution[row]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    row = row - 1
  }
  Ok(solution)
}

///|
fn eigen_arnoldi_ritz_residual(
  a : @core.SparseMatrix[Double],
  basis : Array[Array[Double]],
  hessenberg : Array[Array[@algebra.Complex]],
  theta : @algebra.Complex,
  n : Int32,
  matrix_scale : Double,
) -> Result[Double, @core.SparseError] {
  let m = basis.length()
  if m == 0 || hessenberg.length() != m {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut vector : Array[@algebra.Complex] = []
  for index = 0; index < m; index = index + 1 {
    let real_seed = ((index * 7 + 3) % 13).to_double() - 5.0
    let imag_seed = ((index * 5 + 2) % 11).to_double() - 4.0
    vector.push(@algebra.Complex::new(real_seed, imag_seed))
  }
  if !eigen_complex_normalize_in_place(vector) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let perturb = if matrix_scale > 0.0 { matrix_scale * 1.0e-9 } else { 1.0e-9 }
  let shift = @algebra.Complex::new(
    theta.real + perturb,
    theta.imag + 0.5 * perturb,
  )
  for _iteration = 0; _iteration < 4; _iteration = _iteration + 1 {
    let solved = match eigen_complex_solve_shifted(hessenberg, shift, vector) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !eigen_complex_normalize_in_place(solved) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    vector = solved
  }
  let real_part = Array::make(n, 0.0)
  let imag_part = Array::make(n, 0.0)
  for row = 0; row < m; row = row + 1 {
    let coefficient = vector[row]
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
    let theta_real = theta.real * real_part[index] -
      theta.imag * imag_part[index]
    let theta_imag = theta.real * imag_part[index] +
      theta.imag * real_part[index]
    let real_difference = product_real[index] - theta_real
    let imag_difference = product_imag[index] - theta_imag
    residual_squared = residual_squared +
      real_difference * real_difference +
      imag_difference * imag_difference
  }
  if !eigen_is_finite(residual_squared) || residual_squared < 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(residual_squared.sqrt())
}

///|
/// Approximates `k` dominant eigenvalues of a real non-symmetric sparse matrix
/// and returns explicit Ritz residual norms.
///
/// The Arnoldi basis and shifted complex Hessenberg QR path are unchanged.
/// For each Ritz value `theta` this function obtains a Ritz vector `u` from the
/// projected matrix and computes `||A u - theta u||_2` explicitly. A pair is
/// marked converged when that residual is at most
/// `tol * max(max_abs_entry(A), 1)`. Non-symmetric Ritz values are Galerkin
/// approximations: accuracy is bounded by this residual and may be lower for
/// defective or highly non-normal matrices. The residual norm is a Ritz
/// residual diagnostic, not a guaranteed bound on eigenvalue error; no
/// additional accuracy/error-guarantee API is provided. When the basis is
/// exhausted before the residual criterion is met, `converged` is false;
/// `arnoldi_eigen` returns `NotConverged`.
pub fn arnoldi_eigen_with_residuals(
  a : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
) -> Result[Array[ArnoldiRitzValue], @core.SparseError] {
  eigen_arnoldi_with_reports(a, k, max_iter, tol)
}

///|
/// Approximates `k` dominant eigenvalues of a real non-symmetric sparse matrix.
///
/// An orthonormal Arnoldi basis is built with `@core.spmv`, then the upper
/// Hessenberg projection is reduced by shifted complex QR iteration. The
/// returned Ritz values are real when the matrix has real dominant
/// eigenvalues, and conjugate pairs otherwise; they are sorted by descending
/// magnitude. Each Ritz value must satisfy the explicit residual criterion
/// `||A u - theta u||_2 <= tol * max(max_abs_entry(A), 1)`; otherwise
/// `NotConverged` is returned. Use `arnoldi_eigen_with_residuals` to inspect
/// residual norms and per-value convergence flags. Non-symmetric Ritz values
/// are Galerkin approximations and the residual norm is a diagnostic rather
/// than a guaranteed eigenvalue error bound; no additional error guarantee API
/// is provided.
pub fn arnoldi_eigen(
  a : @core.SparseMatrix[Double],
  k : Int32,
  max_iter : Int32,
  tol : Double,
) -> Result[Array[@algebra.Complex], @core.SparseError] {
  let reports = match arnoldi_eigen_with_residuals(a, k, max_iter, tol) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let result : Array[@algebra.Complex] = []
  for report in reports {
    if !report.converged {
      return Err(@core.SparseError::NotConverged)
    }
    result.push(report.value)
  }
  Ok(result)
}
