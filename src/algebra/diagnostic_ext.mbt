///|
const CONDITION_MAX_ITERATIONS : Int32 = 256

///|
const CONDITION_TOLERANCE : Double = 1.0e-10

///|
const CONDITION_BREAKDOWN_FLOOR : Double = 1.0e-30

///|
fn condition_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn condition_dot(a : Array[Double], b : Array[Double]) -> Double {
  let mut sum = 0.0
  for i = 0; i < a.length(); i = i + 1 {
    sum = sum + a[i] * b[i]
  }
  sum
}

///|
fn condition_norm(vector : Array[Double]) -> Double {
  condition_dot(vector, vector).sqrt()
}

///|
fn condition_validate_csr(
  csr : @core.SparseMatrix[Double],
) -> Result[Int32, String] {
  if csr.row_ptr.length() == 0 {
    return Err("invalid CSR matrix: row_ptr is empty")
  }
  if csr.values.length() != csr.col_indices.length() {
    return Err("invalid CSR matrix: values and col_indices differ in length")
  }

  let rows = csr.row_ptr.length() - 1
  if rows <= 0 {
    return Err("condition number requires a non-empty matrix")
  }
  if csr.cols != rows {
    return Err("condition number requires a square matrix")
  }
  if csr.row_ptr[0] != 0 || csr.row_ptr[rows] != csr.values.length() {
    return Err("invalid CSR matrix: row_ptr does not cover all values")
  }

  for row = 0; row < rows; row = row + 1 {
    let start = csr.row_ptr[row]
    let end = csr.row_ptr[row + 1]
    if start < 0 || end < start || end > csr.values.length() {
      return Err("invalid CSR matrix: row_ptr is not monotonic")
    }
  }
  for pos = 0; pos < csr.values.length(); pos = pos + 1 {
    let col = csr.col_indices[pos]
    if col < 0 || col >= rows {
      return Err("invalid CSR matrix: column index is outside the matrix")
    }
    if !condition_is_finite(csr.values[pos]) {
      return Err("condition number requires finite matrix values")
    }
  }
  Ok(rows)
}

///|
fn condition_is_diagonal(csr : @core.SparseMatrix[Double]) -> Bool {
  let rows = csr.row_ptr.length() - 1
  for row = 0; row < rows; row = row + 1 {
    for pos = csr.row_ptr[row]; pos < csr.row_ptr[row + 1]; pos = pos + 1 {
      if csr.col_indices[pos] != row {
        return false
      }
    }
  }
  true
}

///|
fn condition_diagonal_number(
  csr : @core.SparseMatrix[Double],
  rows : Int32,
) -> Result[Double, String] {
  let diagonal = Array::make(rows, 0.0)
  for row = 0; row < rows; row = row + 1 {
    for pos = csr.row_ptr[row]; pos < csr.row_ptr[row + 1]; pos = pos + 1 {
      diagonal[row] = diagonal[row] + csr.values[pos]
    }
  }

  let mut min_abs = -1.0
  let mut max_abs = 0.0
  for value in diagonal {
    let magnitude = value.abs()
    if min_abs < 0.0 || magnitude < min_abs {
      min_abs = magnitude
    }
    if magnitude > max_abs {
      max_abs = magnitude
    }
  }
  if max_abs == 0.0 {
    return Err("zero matrix has no finite condition number")
  }
  if min_abs <= 0.0 {
    return Err("singular matrix has no finite condition number")
  }
  Ok(max_abs / min_abs)
}

///|
fn condition_apply_normal(
  csr : @core.SparseMatrix[Double],
  transpose : @core.SparseMatrix[Double],
  vector : Array[Double],
) -> Result[Array[Double], String] {
  let product = match @core.spmv(csr, vector) {
    Ok(value) => value
    Err(_) => return Err("failed to apply matrix during condition estimation")
  }
  match @core.spmv(transpose, product) {
    Ok(value) => Ok(value)
    Err(_) =>
      Err("failed to apply transposed matrix during condition estimation")
  }
}

///|
fn condition_apply_shifted(
  csr : @core.SparseMatrix[Double],
  transpose : @core.SparseMatrix[Double],
  lambda_max : Double,
  vector : Array[Double],
) -> Result[Array[Double], String] {
  let normal_product = match condition_apply_normal(csr, transpose, vector) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let shifted : Array[Double] = []
  for i = 0; i < vector.length(); i = i + 1 {
    shifted.push(lambda_max * vector[i] - normal_product[i])
  }
  Ok(shifted)
}

///|
fn condition_power_iteration(
  apply : (Array[Double]) -> Result[Array[Double], String],
  size : Int32,
  seed : Double,
) -> Result[Double, String] {
  let vector = Array::make(size, 0.0)
  for i = 0; i < size; i = i + 1 {
    vector[i] = 1.0 + seed * (i + 1).to_double()
  }
  let initial_norm = condition_norm(vector)
  if !condition_is_finite(initial_norm) || initial_norm <= 0.0 {
    return Err("failed to initialize condition number iteration")
  }
  for i = 0; i < size; i = i + 1 {
    vector[i] = vector[i] / initial_norm
  }

  let mut estimate = 0.0
  let mut has_estimate = false
  for _iteration = 0
      _iteration < CONDITION_MAX_ITERATIONS
      _iteration = _iteration + 1 {
    let applied = match apply(vector) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    let applied_norm = condition_norm(applied)
    if !condition_is_finite(applied_norm) {
      return Err("condition number iteration produced a non-finite value")
    }
    if applied_norm <= CONDITION_BREAKDOWN_FLOOR {
      return Ok(0.0)
    }

    let next = Array::make(size, 0.0)
    for i = 0; i < size; i = i + 1 {
      next[i] = applied[i] / applied_norm
    }
    let mut next_estimate = condition_dot(vector, applied)
    if next_estimate < 0.0 {
      next_estimate = 0.0
    }
    if !condition_is_finite(next_estimate) {
      return Err("condition number iteration produced a non-finite estimate")
    }
    if has_estimate &&
      (next_estimate - estimate).abs() <=
      CONDITION_TOLERANCE * (1.0 + next_estimate.abs()) {
      return Ok(next_estimate)
    }
    for i = 0; i < size; i = i + 1 {
      vector[i] = next[i]
    }
    estimate = next_estimate
    has_estimate = true
  }
  Err("condition number power iteration did not converge")
}

///|
/// Estimates the 2-norm condition number of a square matrix.
///
/// The implementation estimates the largest and smallest singular values of
/// the matrix through power iteration on `A^T * A`. The largest singular value
/// comes from standard power iteration; the smallest is recovered with shifted
/// power iteration. Diagonal matrices use an exact diagonal ratio to avoid
/// catastrophic cancellation in the shifted estimate.
pub fn estimate_condition_number(
  csr : @core.SparseMatrix[Double],
) -> Result[Double, String] {
  let rows = match condition_validate_csr(csr) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  if diagnostics_column_count(csr) != rows {
    return Err("condition number requires a square matrix")
  }
  if condition_is_diagonal(csr) {
    return condition_diagonal_number(csr, rows)
  }

  let transpose = @core.transpose(csr)
  let lambda_max = match
    condition_power_iteration(
      vector => condition_apply_normal(csr, transpose, vector),
      rows,
      0.5,
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  if lambda_max <= CONDITION_BREAKDOWN_FLOOR {
    return Err("zero matrix has no finite condition number")
  }

  let seeds : Array[Double] = [0.5, 1.25, 2.75]
  let mut lambda_gap = 0.0
  let mut found_gap = false
  for seed in seeds {
    match
      condition_power_iteration(
        vector => condition_apply_shifted(csr, transpose, lambda_max, vector),
        rows,
        seed,
      ) {
      Ok(value) => {
        if !found_gap || value > lambda_gap {
          lambda_gap = value
        }
        found_gap = true
      }
      Err(_) => ()
    }
  }
  if !found_gap {
    return Err("failed to estimate the smallest singular value")
  }

  let lambda_min = lambda_max - lambda_gap
  if !condition_is_finite(lambda_min) || lambda_min <= 0.0 {
    return Err("matrix is singular or numerically rank deficient")
  }
  let ratio = lambda_max / lambda_min
  if !condition_is_finite(ratio) || ratio < 0.0 {
    return Err("condition number estimate is not finite")
  }
  Ok(ratio.sqrt())
}

///|
/// Classifies conditioning using the numerical estimate from
/// `estimate_condition_number`.
pub fn estimate_conditioning(csr : @core.SparseMatrix[Double]) -> String {
  match estimate_condition_number(csr) {
    Ok(condition_number) =>
      if condition_number <= 1.0e2 {
        "Good"
      } else if condition_number <= 1.0e8 {
        "Moderate"
      } else {
        "Ill-conditioned (Warning)"
      }
    Err(_) => "Unknown (Warning)"
  }
}
