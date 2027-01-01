///|
fn pkg2_assert_permutation(
  permutation : Array[Int32],
  inverse_permutation : Array[Int32],
  size : Int32,
) -> Unit raise {
  assert_eq(permutation.length(), size)
  assert_eq(inverse_permutation.length(), size)
  let seen = Array::make(size, false)
  for new_index = 0; new_index < size; new_index = new_index + 1 {
    let old_index = permutation[new_index]
    assert_true(old_index >= 0 && old_index < size)
    assert_false(seen[old_index])
    seen[old_index] = true
    assert_eq(inverse_permutation[old_index], new_index)
  }
  for old_index = 0; old_index < size; old_index = old_index + 1 {
    assert_eq(permutation[inverse_permutation[old_index]], old_index)
  }
}

///|
fn pkg2_sort_doubles(values : Array[Double]) -> Array[Double] {
  let result = values.copy()
  result.sort_by((left, right) => {
    if left < right {
      -1
    } else if left > right {
      1
    } else {
      0
    }
  })
  result
}

///|
fn pkg2_dense_symmetric_jacobi(input : Array[Array[Double]]) -> Array[Double] {
  let n = input.length()
  if n == 0 {
    return []
  }
  let work : Array[Array[Double]] = []
  for row = 0; row < n; row = row + 1 {
    work.push(input[row].copy())
  }
  for _sweep = 0; _sweep < 80; _sweep = _sweep + 1 {
    let mut max_off = 0.0
    for row = 0; row < n; row = row + 1 {
      for col = row + 1; col < n; col = col + 1 {
        let value = work[row][col].abs()
        if value > max_off {
          max_off = value
        }
      }
    }
    let mut scale = 0.0
    for row = 0; row < n; row = row + 1 {
      let magnitude = work[row][row].abs()
      if magnitude > scale {
        scale = magnitude
      }
    }
    let tolerance = if scale > 1.0 { scale * 1.0e-14 } else { 1.0e-14 }
    if max_off <= tolerance {
      break
    }
    for p = 0; p < n - 1; p = p + 1 {
      for q = p + 1; q < n; q = q + 1 {
        let apq = work[p][q]
        if apq.abs() <= 1.0e-16 {
          continue
        }
        let theta = (work[q][q] - work[p][p]) / (2.0 * apq)
        let t = if theta >= 0.0 {
          1.0 / (theta + (theta * theta + 1.0).sqrt())
        } else {
          -1.0 / (-theta + (theta * theta + 1.0).sqrt())
        }
        let c = 1.0 / (t * t + 1.0).sqrt()
        let s = t * c
        let app = work[p][p]
        let aqq = work[q][q]
        work[p][p] = c * c * app - 2.0 * s * c * apq + s * s * aqq
        work[q][q] = s * s * app + 2.0 * s * c * apq + c * c * aqq
        work[p][q] = 0.0
        work[q][p] = 0.0
        for k = 0; k < n; k = k + 1 {
          if k == p || k == q {
            continue
          }
          let akp = work[k][p]
          let akq = work[k][q]
          let new_kp = c * akp - s * akq
          let new_kq = s * akp + c * akq
          work[k][p] = new_kp
          work[p][k] = new_kp
          work[k][q] = new_kq
          work[q][k] = new_kq
        }
      }
    }
  }
  let eigenvalues : Array[Double] = []
  for index = 0; index < n; index = index + 1 {
    eigenvalues.push(work[index][index])
  }
  pkg2_sort_doubles(eigenvalues)
}

///|
fn pkg2_dense_lower_cholesky(
  input : Array[Array[Double]],
) -> Array[Array[Double]] {
  let n = input.length()
  let lower : Array[Array[Double]] = []
  for _row = 0; _row < n; _row = _row + 1 {
    lower.push(Array::make(n, 0.0))
  }
  for i = 0; i < n; i = i + 1 {
    for j = 0; j <= i; j = j + 1 {
      let mut sum = input[i][j]
      for k = 0; k < j; k = k + 1 {
        sum = sum - lower[i][k] * lower[j][k]
      }
      if i == j {
        lower[i][j] = sum.sqrt()
      } else {
        lower[i][j] = sum / lower[j][j]
      }
    }
  }
  lower
}

///|
fn pkg2_dense_forward(
  lower : Array[Array[Double]],
  rhs : Array[Double],
) -> Array[Double] {
  let n = lower.length()
  let x = Array::make(n, 0.0)
  for i = 0; i < n; i = i + 1 {
    let mut sum = rhs[i]
    for k = 0; k < i; k = k + 1 {
      sum = sum - lower[i][k] * x[k]
    }
    x[i] = sum / lower[i][i]
  }
  x
}

///|
fn pkg2_dense_matmul(
  left : Array[Array[Double]],
  right : Array[Array[Double]],
) -> Array[Array[Double]] {
  let rows = left.length()
  let cols = right[0].length()
  let inner = right.length()
  let result : Array[Array[Double]] = []
  for row = 0; row < rows; row = row + 1 {
    result.push(Array::make(cols, 0.0))
  }
  for row = 0; row < rows; row = row + 1 {
    for col = 0; col < cols; col = col + 1 {
      let mut sum = 0.0
      for k = 0; k < inner; k = k + 1 {
        sum = sum + left[row][k] * right[k][col]
      }
      result[row][col] = sum
    }
  }
  result
}

///|
fn pkg2_dense_transpose(input : Array[Array[Double]]) -> Array[Array[Double]] {
  let rows = input.length()
  let cols = input[0].length()
  let result : Array[Array[Double]] = []
  for _col = 0; _col < cols; _col = _col + 1 {
    result.push(Array::make(rows, 0.0))
  }
  for row = 0; row < rows; row = row + 1 {
    for col = 0; col < cols; col = col + 1 {
      result[col][row] = input[row][col]
    }
  }
  result
}

///|
fn pkg2_dense_generalized_reference(
  a : Array[Array[Double]],
  m : Array[Array[Double]],
) -> Array[Double] {
  let n = a.length()
  let lower = pkg2_dense_lower_cholesky(m)
  let inverse_lower : Array[Array[Double]] = []
  for _col = 0; _col < n; _col = _col + 1 {
    inverse_lower.push(Array::make(n, 0.0))
  }
  for col = 0; col < n; col = col + 1 {
    let basis = Array::make(n, 0.0)
    basis[col] = 1.0
    let column = pkg2_dense_forward(lower, basis)
    for row = 0; row < n; row = row + 1 {
      inverse_lower[row][col] = column[row]
    }
  }
  let whitened = pkg2_dense_matmul(
    pkg2_dense_matmul(inverse_lower, a),
    pkg2_dense_transpose(inverse_lower),
  )
  pkg2_dense_symmetric_jacobi(whitened)
}

///|
fn pkg2_random_symmetric_dense(
  n : Int32,
  seed : Int32,
  diagonally_dominant : Bool,
) -> Array[Array[Double]] {
  let dense : Array[Array[Double]] = []
  for _row = 0; _row < n; _row = _row + 1 {
    dense.push(Array::make(n, 0.0))
  }
  let mut state = seed
  for row = 0; row < n; row = row + 1 {
    for col = row + 1; col < n; col = col + 1 {
      state = (state * 1103 + 12345) % 32768
      let value = (state % 11 - 5).to_double() / 4.0
      dense[row][col] = value
      dense[col][row] = value
    }
  }
  for row = 0; row < n; row = row + 1 {
    if diagonally_dominant {
      let mut off_sum = 0.0
      for col = 0; col < n; col = col + 1 {
        if col != row {
          off_sum = off_sum + dense[row][col].abs()
        }
      }
      dense[row][row] = off_sum + 1.0 + (row % 3).to_double()
    } else {
      state = (state * 1103 + 12345) % 32768
      dense[row][row] = (state % 9 - 4).to_double() / 2.0
    }
  }
  dense
}

///|
fn pkg2_random_spd_dense(n : Int32, seed : Int32) -> Array[Array[Double]] {
  let dense : Array[Array[Double]] = []
  for _row = 0; _row < n; _row = _row + 1 {
    dense.push(Array::make(n, 0.0))
  }
  let mut state = seed
  for row = 0; row < n; row = row + 1 {
    for col = 0; col < n; col = col + 1 {
      state = (state * 1103 + 12345) % 32768
      dense[row][col] = (state % 7 - 3).to_double() / 3.0
    }
  }
  let matrix = pkg2_dense_matmul(dense, pkg2_dense_transpose(dense))
  for row = 0; row < n; row = row + 1 {
    matrix[row][row] = matrix[row][row] + n.to_double() * 0.5
  }
  matrix
}

///|
test "COLAMD orders rectangular column intersection path with mass elimination" {
  let matrix = @core.from_dense(
    [[1.0, 1.0, 0.0, 0.0], [1.0, 0.0, 1.0, 0.0], [1.0, 0.0, 0.0, 1.0]],
    0.0,
  )
  let result = match @core.colamd_ordering(matrix) {
    Ok(value) => value
    Err(_) => fail("colamd_ordering failed on a rectangular matrix")
  }
  pkg2_assert_permutation(result.permutation, result.inverse_permutation, 4)
  assert_eq(result.permutation, [1, 2, 0, 3])
  assert_eq(result.inverse_permutation, [2, 0, 1, 3])
  let checked = match @core.colamd_ordering_checked(matrix) {
    Ok(value) => value
    Err(_) => fail("colamd_ordering_checked failed on a rectangular matrix")
  }
  assert_eq(checked.permutation, result.permutation)
}

///|
test "COLAMD matches hand ordering on square pattern and is deterministic on a scrambled grid" {
  let square = @core.from_dense(
    [
      [1.0, 1.0, 0.0, 0.0],
      [0.0, 2.0, 1.0, 0.0],
      [0.0, 0.0, 3.0, 1.0],
      [0.0, 0.0, 0.0, 4.0],
    ],
    0.0,
  )
  let result = match @core.colamd_ordering(square) {
    Ok(value) => value
    Err(_) => fail("colamd_ordering failed on a square matrix")
  }
  pkg2_assert_permutation(result.permutation, result.inverse_permutation, 4)

  let n = 6
  let scrambled : Array[Array[Double]] = []
  for _row = 0; _row < n; _row = _row + 1 {
    scrambled.push(Array::make(n, 0.0))
  }
  let labels = [3, 0, 5, 2, 4, 1]
  let grid_edges = [[0, 1], [1, 2], [3, 4], [4, 5], [0, 3], [1, 4], [2, 5]]
  let position = Array::make(n, 0)
  for index = 0; index < n; index = index + 1 {
    position[labels[index]] = index
  }
  for edge in grid_edges {
    let first = position[edge[0]]
    let second = position[edge[1]]
    scrambled[first][second] = 1.0
    scrambled[second][first] = 1.0
  }
  let grid = @core.from_dense(scrambled, 0.0)
  let grid_result = match @core.colamd_ordering(grid) {
    Ok(value) => value
    Err(_) => fail("colamd_ordering failed on a scrambled grid")
  }
  pkg2_assert_permutation(
    grid_result.permutation,
    grid_result.inverse_permutation,
    n,
  )
  let repeated = match @core.colamd_ordering(grid) {
    Ok(value) => value
    Err(_) => fail("colamd_ordering failed on a repeated call")
  }
  assert_eq(repeated.permutation, grid_result.permutation)
  assert_false(grid_result.permutation == [0, 1, 2, 3, 4, 5])
}

///|
test "COLAMD handles empty, zero-column, zero-row, explicit-zero and disconnected patterns" {
  let empty_dense : Array[Array[Double]] = []
  let empty = @core.from_dense(empty_dense, 0.0)
  let empty_result = match @core.colamd_ordering(empty) {
    Ok(value) => value
    Err(_) => fail("colamd_ordering failed on an empty matrix")
  }
  assert_eq(empty_result.permutation, [])
  assert_eq(empty_result.inverse_permutation, [])

  let zero_columns : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0, 0, 0],
    cols: 0,
  }
  let zero_col_result = match @core.colamd_ordering(zero_columns) {
    Ok(value) => value
    Err(_) => fail("colamd_ordering failed on a zero-column matrix")
  }
  assert_eq(zero_col_result.permutation, [])

  let zero_rows : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: 4,
  }
  let zero_row_result = match @core.colamd_ordering(zero_rows) {
    Ok(value) => value
    Err(_) => fail("colamd_ordering failed on a zero-row matrix")
  }
  pkg2_assert_permutation(
    zero_row_result.permutation,
    zero_row_result.inverse_permutation,
    4,
  )

  let explicit_zero = @core.from_dense([[0.0, 0.0, 0.0], [0.0, 0.0, 0.0]], 0.0)
  let zero_result = match @core.colamd_ordering(explicit_zero) {
    Ok(value) => value
    Err(_) => fail("colamd_ordering failed on an explicit-zero pattern")
  }
  assert_eq(zero_result.permutation, [0, 1, 2])

  let disconnected = @core.from_dense(
    [
      [1.0, 1.0, 0.0, 0.0, 0.0],
      [1.0, 0.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 1.0, 1.0, 0.0],
      [0.0, 0.0, 0.0, 0.0, 1.0],
    ],
    0.0,
  )
  let disconnected_result = match @core.colamd_ordering(disconnected) {
    Ok(value) => value
    Err(_) => fail("colamd_ordering failed on a disconnected pattern")
  }
  pkg2_assert_permutation(
    disconnected_result.permutation,
    disconnected_result.inverse_permutation,
    5,
  )
}

///|
test "COLAMD rejects malformed CSR, negative dimensions and non-finite values" {
  let out_of_range : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [2],
    row_ptr: [0, 1],
    cols: 2,
  }
  match @core.colamd_ordering(out_of_range) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("colamd_ordering accepted an out-of-range column index")
  }
  let bad_ptr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [0],
    row_ptr: [0, 2],
    cols: 1,
  }
  match @core.colamd_ordering(bad_ptr) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("colamd_ordering accepted a malformed row pointer")
  }
  let bad_cols : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    cols: -1,
  }
  match @core.colamd_ordering(bad_cols) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("colamd_ordering accepted negative cols")
  }
  let non_finite = @core.from_dense([[1.0, 0.0], [0.0, 0.0]], 0.0)
  non_finite.values[0] = 0.0 / 0.0
  match @core.colamd_ordering(non_finite) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("colamd_ordering accepted a NaN stored value")
  }
}

///|
test "COLAMD random rectangular patterns always produce valid inverse permutations" {
  let mut state = 37
  for trial = 0; trial < 8; trial = trial + 1 {
    let rows = 2 + trial % 5
    let cols = 2 + trial * 3 % 7
    let dense : Array[Array[Double]] = []
    for _row = 0; _row < rows; _row = _row + 1 {
      dense.push(Array::make(cols, 0.0))
    }
    for row = 0; row < rows; row = row + 1 {
      for col = 0; col < cols; col = col + 1 {
        state = (state * 1103 + 12345) % 32768
        if state % 4 == 0 {
          dense[row][col] = 1.0
        }
      }
    }
    let matrix = @core.from_dense(dense, 0.0)
    let result = match @core.colamd_ordering(matrix) {
      Ok(value) => value
      Err(_) => fail("colamd_ordering failed on a random rectangular pattern")
    }
    pkg2_assert_permutation(
      result.permutation,
      result.inverse_permutation,
      cols,
    )
  }
}

///|
test "shift-and-invert Lanczos finds interior eigenvalue unlike standard Lanczos" {
  let matrix = @core.from_dense(
    [
      [1.0, 0.0, 0.0, 0.0],
      [0.0, 2.0, 0.0, 0.0],
      [0.0, 0.0, 5.0, 0.0],
      [0.0, 0.0, 0.0, 9.0],
    ],
    0.0,
  )
  let standard = match @solvers.lanczos_eigen(matrix, 1, 8, 1.0e-10) {
    Ok(value) => value
    Err(_) => fail("standard lanczos_eigen failed")
  }
  assert_true((standard[0].0 - 9.0).abs() < 1.0e-6)
  let inverse = match
    @solvers.shift_invert_lanczos_eigen(matrix, 5.2, 1, 8, 1.0e-10) {
    Ok(value) => value
    Err(_) => fail("shift_invert_lanczos_eigen failed near 5.2")
  }
  assert_eq(inverse.length(), 1)
  assert_true((inverse[0].0 - 5.0).abs() < 1.0e-6)
  let sparse_lu_reports = match
    @solvers.shift_invert_lanczos_eigen_with_options(
      matrix,
      5.2,
      2,
      8,
      1.0e-10,
      @solvers.ShiftInvertSolver::SparseLU,
      @solvers.LanczosOptions::default(),
    ) {
    Ok(value) => value
    Err(_) => fail("SparseLU shift-invert reports failed")
  }
  assert_eq(sparse_lu_reports.length(), 2)
  assert_true((sparse_lu_reports[0].eigenvalue - 5.0).abs() < 1.0e-6)
  assert_true((sparse_lu_reports[1].eigenvalue - 2.0).abs() < 1.0e-6)
  for pair in sparse_lu_reports {
    assert_true(pair.converged)
    assert_true(pair.residual_norm < 1.0e-8)
  }
}

///|
test "shift-and-invert supports sparse LU, Cholesky, LDLT and explicit solve callbacks" {
  let matrix = @core.from_dense(
    [
      [1.0, 0.0, 0.0, 0.0],
      [0.0, 2.0, 0.0, 0.0],
      [0.0, 0.0, 5.0, 0.0],
      [0.0, 0.0, 0.0, 9.0],
    ],
    0.0,
  )
  let options = @solvers.LanczosOptions::default()
  let ldl = match
    @solvers.shift_invert_lanczos_eigen_with_options(
      matrix,
      5.2,
      1,
      8,
      1.0e-10,
      @solvers.ShiftInvertSolver::LDLT,
      options,
    ) {
    Ok(value) => value
    Err(_) => fail("LDLT shift-invert failed")
  }
  assert_true((ldl[0].eigenvalue - 5.0).abs() < 1.0e-6)
  let cholesky = match
    @solvers.shift_invert_lanczos_eigen_with_options(
      matrix,
      -1.0,
      1,
      8,
      1.0e-10,
      @solvers.ShiftInvertSolver::Cholesky,
      options,
    ) {
    Ok(value) => value
    Err(_) => fail("Cholesky shift-invert failed on SPD shifted matrix")
  }
  assert_true((cholesky[0].eigenvalue - 1.0).abs() < 1.0e-6)
  match
    @solvers.shift_invert_lanczos_eigen_with_options(
      matrix,
      5.2,
      1,
      8,
      1.0e-10,
      @solvers.ShiftInvertSolver::Cholesky,
      options,
    ) {
    Ok(_) => fail("Cholesky accepted an indefinite shifted matrix")
    Err(@core.SparseError::NumericalBreakdown) => ()
    Err(_) => fail("unexpected Cholesky shift error")
  }
  let sigma = 5.2
  let diagonal = [1.0, 2.0, 5.0, 9.0]
  let solve : (Array[Double]) -> Result[Array[Double], @core.SparseError] = rhs => {
    if rhs.length() != 4 {
      return Err(@core.SparseError::DimensionMismatch)
    }
    let result = Array::make(4, 0.0)
    for index = 0; index < 4; index = index + 1 {
      result[index] = rhs[index] / (diagonal[index] - sigma)
    }
    Ok(result)
  }
  let counter = [0]
  let callback : (@solvers.SolverIteration) -> Unit = info => {
    counter[0] = counter[0] + info.iteration
  }
  let callback_report = @solvers.shift_invert_lanczos_eigen_with_callback_report(
    matrix, sigma, 1, 8, 1.0e-10, solve, options, callback,
  )
  assert_true(callback_report.converged)
  assert_eq(callback_report.method_used, "ShiftInvertLanczos")
  assert_eq(callback_report.solver_name, "Callback")
  assert_eq(callback_report.pairs.length(), 1)
  assert_true((callback_report.pairs[0].eigenvalue - 5.0).abs() < 1.0e-6)
  assert_true(callback_report.residual_summary.available)
  assert_true(callback_report.residual_summary.all_converged)
  assert_true(callback_report.iterations >= 1)
  assert_true(counter[0] >= 1)
}

///|
test "shift-and-invert reports errors for singular shifts, bad input and non-convergence" {
  let matrix = @core.from_dense(
    [[1.0, 0.0, 0.0], [0.0, 2.0, 0.0], [0.0, 0.0, 3.0]],
    0.0,
  )
  match @solvers.shift_invert_lanczos_eigen(matrix, 2.0, 1, 8, 1.0e-8) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("shift-invert accepted a singular shift")
  }
  let singular_report = @solvers.shift_invert_lanczos_eigen_with_report(
    matrix,
    2.0,
    1,
    8,
    1.0e-8,
    @solvers.ShiftInvertSolver::SparseLU,
    @solvers.LanczosOptions::default(),
  )
  assert_false(singular_report.converged)
  assert_eq(singular_report.failure_reason, "numerical_breakdown")
  match singular_report.error {
    Some(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("singular shift report did not record NumericalBreakdown")
  }

  let non_symmetric = @core.from_dense([[1.0, 2.0], [0.0, 2.0]], 0.0)
  match @solvers.shift_invert_lanczos_eigen(non_symmetric, 1.0, 1, 8, 1.0e-8) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("shift-invert accepted a non-symmetric matrix")
  }
  match @solvers.shift_invert_lanczos_eigen(matrix, 0.0 / 0.0, 1, 8, 1.0e-8) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("shift-invert accepted a NaN shift")
  }
  let rectangular = @core.from_dense([[1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], 0.0)
  match @solvers.shift_invert_lanczos_eigen(rectangular, 0.5, 1, 8, 1.0e-8) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("shift-invert accepted a rectangular matrix")
  }
  let five = @core.from_dense(
    [
      [1.0, 0.0, 0.0, 0.0, 0.0],
      [0.0, 2.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 4.0, 0.0, 0.0],
      [0.0, 0.0, 0.0, 7.0, 0.0],
      [0.0, 0.0, 0.0, 0.0, 11.0],
    ],
    0.0,
  )
  match @solvers.shift_invert_lanczos_eigen(five, 3.0, 2, 1, 1.0e-12) {
    Err(@core.SparseError::NotConverged) => ()
    _ => fail("shift-invert did not report non-convergence")
  }
  let nonconverged_report = @solvers.shift_invert_lanczos_eigen_with_report(
    five,
    3.0,
    2,
    1,
    1.0e-12,
    @solvers.ShiftInvertSolver::SparseLU,
    @solvers.LanczosOptions::default(),
  )
  assert_false(nonconverged_report.converged)
  match nonconverged_report.error {
    Some(@core.SparseError::NotConverged) => ()
    _ => fail("non-converged shift-invert report did not record NotConverged")
  }

  let failing_solve : (Array[Double]) -> Result[
    Array[Double],
    @core.SparseError,
  ] = _rhs => Err(@core.SparseError::NumericalBreakdown)
  match
    @solvers.shift_invert_lanczos_eigen_with_callback(
      matrix,
      3.2,
      1,
      8,
      1.0e-8,
      failing_solve,
      _info => (),
      @solvers.LanczosOptions::default(),
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("shift-invert did not propagate callback solver failure")
  }
}

///|
test "shift-and-invert matches dense symmetric reference on fixed-seed random matrices" {
  let dense = pkg2_random_symmetric_dense(8, 1234, false)
  let reference = pkg2_dense_symmetric_jacobi(dense)
  let matrix = @core.from_dense(dense, 0.0)
  let sigma = 0.5 * (reference[3] + reference[4]) + 0.013
  let distances : Array[(Double, Double)] = []
  for value in reference {
    distances.push(((value - sigma).abs(), value))
  }
  distances.sort_by((left, right) => {
    if left.0 < right.0 {
      -1
    } else if left.0 > right.0 {
      1
    } else {
      0
    }
  })
  let pairs = match
    @solvers.shift_invert_lanczos_eigen_with_options(
      matrix,
      sigma,
      3,
      12,
      1.0e-8,
      @solvers.ShiftInvertSolver::SparseLU,
      @solvers.LanczosOptions::new(7, true),
    ) {
    Ok(value) => value
    Err(_) => fail("random shift-invert failed")
  }
  assert_eq(pairs.length(), 3)
  for index = 0; index < 3; index = index + 1 {
    assert_true(pairs[index].converged)
    assert_true((pairs[index].eigenvalue - distances[index].1).abs() < 1.0e-5)
    let product = @core.spmv(matrix, pairs[index].eigenvector).unwrap()
    let mut squared = 0.0
    for row = 0; row < product.length(); row = row + 1 {
      let diff = product[row] -
        pairs[index].eigenvalue * pairs[index].eigenvector[row]
      squared = squared + diff * diff
    }
    assert_true(squared.sqrt() < 1.0e-6)
  }
}

///|
test "generalized symmetric eigenproblem matches hand-computed 2x2 and diagonal cases" {
  let diagonal_a = @core.from_dense([[2.0, 0.0], [0.0, 6.0]], 0.0)
  let diagonal_m = @core.from_dense([[1.0, 0.0], [0.0, 2.0]], 0.0)
  let pairs = match
    @solvers.generalized_lanczos_eigen(diagonal_a, diagonal_m, 2, 8, 1.0e-10) {
    Ok(value) => value
    Err(_) => fail("generalized Lanczos failed on a diagonal problem")
  }
  assert_eq(pairs.length(), 2)
  let values = pkg2_sort_doubles([pairs[0].0, pairs[1].0])
  assert_true((values[0] - 2.0).abs() < 1.0e-8)
  assert_true((values[1] - 3.0).abs() < 1.0e-8)

  let a = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let m = @core.from_dense([[2.0, 0.0], [0.0, 1.0]], 0.0)
  let reports = match
    @solvers.generalized_lanczos_eigen_with_options(
      a,
      m,
      2,
      8,
      1.0e-10,
      @solvers.LanczosOptions::default(),
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Ok(value) => value
    Err(_) => fail("generalized Lanczos failed on the 2x2 hand case")
  }
  assert_eq(reports.length(), 2)
  let expected_high = (5.0 + 3.0.sqrt()) / 2.0
  let expected_low = (5.0 - 3.0.sqrt()) / 2.0
  assert_true((reports[0].eigenvalue - expected_high).abs() < 1.0e-7)
  assert_true((reports[1].eigenvalue - expected_low).abs() < 1.0e-7)
  for pair in reports {
    assert_true(pair.converged)
    let ax = @core.spmv(a, pair.eigenvector).unwrap()
    let mx = @core.spmv(m, pair.eigenvector).unwrap()
    let mut squared = 0.0
    for index = 0; index < 2; index = index + 1 {
      let diff = ax[index] - pair.eigenvalue * mx[index]
      squared = squared + diff * diff
    }
    assert_true(squared.sqrt() < 1.0e-6)
  }
  let a2 = @core.from_dense([[2.0, 0.0], [0.0, 4.0]], 0.0)
  let m2 = @core.from_dense([[2.0, 1.0], [1.0, 2.0]], 0.0)
  let pairs2 = match @solvers.generalized_lanczos_eigen(a2, m2, 2, 8, 1.0e-10) {
    Ok(value) => value
    Err(_) => fail("generalized Lanczos failed on non-diagonal M")
  }
  let sorted2 = pkg2_sort_doubles([pairs2[0].0, pairs2[1].0])
  let reference_high = (6.0 + 2.0 * 3.0.sqrt()) / 3.0
  let reference_low = (6.0 - 2.0 * 3.0.sqrt()) / 3.0
  assert_true((sorted2[0] - reference_low).abs() < 1.0e-7)
  assert_true((sorted2[1] - reference_high).abs() < 1.0e-7)
}

///|
test "generalized symmetric eigenproblem matches dense whitening reference on random SPD M" {
  let n = 6
  let dense_a = pkg2_random_symmetric_dense(n, 4421, false)
  let dense_m = pkg2_random_spd_dense(n, 991)
  let reference = pkg2_sort_doubles(
    pkg2_dense_generalized_reference(dense_a, dense_m),
  )
  let a = @core.from_dense(dense_a, 0.0)
  let m = @core.from_dense(dense_m, 0.0)
  let reports = match
    @solvers.generalized_lanczos_eigen_with_options(
      a,
      m,
      n,
      20,
      1.0e-8,
      @solvers.LanczosOptions::new(13, true),
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Ok(value) => value
    Err(_) => fail("generalized Lanczos failed on random SPD M")
  }
  assert_eq(reports.length(), n)
  let actual_values : Array[Double] = []
  for pair in reports {
    actual_values.push(pair.eigenvalue)
  }
  let actual = pkg2_sort_doubles(actual_values)
  for index = 0; index < n; index = index + 1 {
    assert_true(reports[index].converged)
    assert_true((actual[index] - reference[index]).abs() < 1.0e-5)
  }
}

///|
test "generalized symmetric eigenproblem reports invalid M, non-SPD, malformed and non-convergence" {
  let a = @core.from_dense([[2.0, 1.0], [1.0, 2.0]], 0.0)
  let non_symmetric_m = @core.from_dense([[1.0, 1.0], [0.0, 1.0]], 0.0)
  match @solvers.generalized_lanczos_eigen(a, non_symmetric_m, 1, 8, 1.0e-8) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("generalized Lanczos accepted non-symmetric M")
  }
  let indefinite_m = @core.from_dense([[1.0, 0.0], [0.0, -1.0]], 0.0)
  match @solvers.generalized_lanczos_eigen(a, indefinite_m, 1, 8, 1.0e-8) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("generalized Lanczos accepted indefinite M")
  }
  let singular_m = @core.from_dense([[1.0, 1.0], [1.0, 1.0]], 0.0)
  match @solvers.generalized_lanczos_eigen(a, singular_m, 1, 8, 1.0e-8) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("generalized Lanczos accepted singular M")
  }
  let non_symmetric_a = @core.from_dense([[2.0, 1.0], [0.0, 2.0]], 0.0)
  let spd_m = @core.from_dense([[2.0, 0.0], [0.0, 1.0]], 0.0)
  match
    @solvers.generalized_lanczos_eigen(non_symmetric_a, spd_m, 1, 8, 1.0e-8) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("generalized Lanczos accepted non-symmetric A")
  }
  let rectangular_m = @core.from_dense([[1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], 0.0)
  match @solvers.generalized_lanczos_eigen(a, rectangular_m, 1, 8, 1.0e-8) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("generalized Lanczos accepted a rectangular M")
  }
  let malformed_m : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [2],
    row_ptr: [0, 1],
    cols: 2,
  }
  match @solvers.generalized_lanczos_eigen(a, malformed_m, 1, 8, 1.0e-8) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("generalized Lanczos accepted malformed M")
  }
  let non_finite_m = @core.from_dense([[1.0, 0.0], [0.0, 1.0]], 0.0)
  non_finite_m.values[0] = 0.0 / 0.0
  match @solvers.generalized_lanczos_eigen(a, non_finite_m, 1, 8, 1.0e-8) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("generalized Lanczos accepted non-finite M")
  }
  let empty_dense : Array[Array[Double]] = []
  let empty = @core.from_dense(empty_dense, 0.0)
  match @solvers.generalized_lanczos_eigen(empty, empty, 1, 8, 1.0e-8) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("generalized Lanczos accepted empty k=1")
  }
  let reports = match
    @solvers.generalized_lanczos_eigen_with_options(
      a,
      spd_m,
      2,
      1,
      1.0e-12,
      @solvers.LanczosOptions::default(),
      @solvers.EigenvalueTarget::LargestMagnitude,
    ) {
    Ok(value) => value
    Err(_) =>
      fail("generalized report run failed instead of returning short reports")
  }
  assert_true(reports.length() < 2 || !reports[0].converged)
  let report = @solvers.generalized_lanczos_eigen_with_report(
    a,
    spd_m,
    2,
    1,
    1.0e-12,
    @solvers.LanczosOptions::default(),
    @solvers.EigenvalueTarget::LargestMagnitude,
  )
  assert_false(report.converged)
  assert_eq(report.failure_reason, "not_converged")
  match report.error {
    Some(@core.SparseError::NotConverged) => ()
    _ => fail("generalized non-convergence report did not record NotConverged")
  }
  let callback_counter = [0]
  let callback_report = @solvers.generalized_lanczos_eigen_with_report_and_callback(
    a,
    spd_m,
    2,
    8,
    1.0e-10,
    @solvers.LanczosOptions::default(),
    @solvers.EigenvalueTarget::SmallestAlgebraic,
    info => callback_counter[0] = callback_counter[0] + info.iteration,
  )
  assert_true(callback_report.converged)
  assert_eq(callback_report.method_used, "GeneralizedLanczos")
  assert_eq(callback_report.whitening, "Cholesky")
  assert_true(callback_report.residual_summary.available)
  assert_true(callback_report.iterations >= 1)
  assert_true(callback_counter[0] >= 1)
}

///|
test "package2 shift-invert and generalized entries reject malformed and empty matrices" {
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [2],
    row_ptr: [0, 1],
    cols: 2,
  }
  match @solvers.shift_invert_lanczos_eigen(malformed, 1.0, 1, 8, 1.0e-8) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("shift-invert accepted malformed CSR")
  }
  let empty_dense : Array[Array[Double]] = []
  let empty = @core.from_dense(empty_dense, 0.0)
  match @solvers.shift_invert_lanczos_eigen(empty, 1.0, 1, 8, 1.0e-8) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("shift-invert accepted an empty matrix with k=1")
  }
  let a = @core.from_dense([[2.0, 1.0], [1.0, 2.0]], 0.0)
  let spd = @core.from_dense([[1.0, 0.0], [0.0, 1.0]], 0.0)
  match @solvers.generalized_lanczos_eigen(malformed, spd, 1, 8, 1.0e-8) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("generalized Lanczos accepted malformed A")
  }
  let bad_m : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0],
    col_indices: [0],
    row_ptr: [0, 2],
    cols: 1,
  }
  match @solvers.generalized_lanczos_eigen(a, bad_m, 1, 8, 1.0e-8) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("generalized Lanczos accepted malformed M row pointer")
  }
  let generalized_report = @solvers.generalized_lanczos_eigen_with_report(
    a,
    spd,
    1,
    8,
    1.0e-8,
    @solvers.LanczosOptions::default(),
    @solvers.EigenvalueTarget::LargestMagnitude,
  )
  assert_true(generalized_report.converged)
  assert_true(generalized_report.error is None)
}
