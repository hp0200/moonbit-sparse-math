///|
fn f4_assert_close(
  actual : Array[Double],
  expected : Array[Double],
  tolerance : Double,
  label : String,
) -> Unit raise {
  assert_eq(actual.length(), expected.length())
  for index = 0; index < actual.length(); index = index + 1 {
    if (actual[index] - expected[index]).abs() > tolerance {
      fail("\{label}: mismatch at index \{index}")
    }
  }
}

///|
fn f4_is_permutation(permutation : Array[Int32], n : Int32) -> Bool {
  if permutation.length() != n {
    return false
  }
  let seen = Array::make(n, false)
  for value in permutation {
    if value < 0 || value >= n || seen[value] {
      return false
    }
    seen[value] = true
  }
  true
}

///|
fn f4_assert_ordering_valid(
  permutation : Array[Int32],
  inverse_permutation : Array[Int32],
  n : Int32,
) -> Unit raise {
  assert_eq(permutation.length(), n)
  assert_eq(inverse_permutation.length(), n)
  let seen = Array::make(n, false)
  for new_index = 0; new_index < n; new_index = new_index + 1 {
    let old_index = permutation[new_index]
    assert_true(old_index >= 0 && old_index < n)
    assert_false(seen[old_index])
    seen[old_index] = true
    assert_eq(inverse_permutation[old_index], new_index)
  }
  for old_index = 0; old_index < n; old_index = old_index + 1 {
    assert_eq(permutation[inverse_permutation[old_index]], old_index)
  }
}

///|
fn f4_bandwidth(matrix : @core.SparseMatrix[Double]) -> Int32 {
  let rows = matrix.row_ptr.length() - 1
  let mut bandwidth = 0
  for row = 0; row < rows; row = row + 1 {
    for position = matrix.row_ptr[row]
        position < matrix.row_ptr[row + 1]
        position = position + 1 {
      let col = matrix.col_indices[position]
      let distance = if row >= col { row - col } else { col - row }
      if distance > bandwidth {
        bandwidth = distance
      }
    }
  }
  bandwidth
}

///|
fn f4_has_note_containing(notes : Array[String], needle : String) -> Bool {
  for note in notes {
    if note.contains(needle) {
      return true
    }
  }
  false
}

///|
fn f4_star_dense(n : Int32) -> Array[Array[Double]] {
  let dense : Array[Array[Double]] = []
  for i = 0; i < n; i = i + 1 {
    dense.push(Array::make(n, 0.0))
    dense[i][i] = 4.0
    if i > 0 {
      dense[0][i] = 1.0
      dense[i][0] = 1.0
    }
  }
  dense
}

///|
fn f4_tridiagonal_dense(n : Int32) -> Array[Array[Double]] {
  let dense : Array[Array[Double]] = []
  for _i = 0; _i < n; _i = _i + 1 {
    dense.push(Array::make(n, 0.0))
  }
  for i = 0; i < n; i = i + 1 {
    dense[i][i] = 4.0
    if i + 1 < n {
      dense[i][i + 1] = -1.0
      dense[i + 1][i] = -1.0
    }
  }
  dense
}

///|
fn f4_grid_dense(grid_size : Int32) -> Array[Array[Double]] {
  let n = grid_size * grid_size
  let dense : Array[Array[Double]] = []
  for _i = 0; _i < n; _i = _i + 1 {
    dense.push(Array::make(n, 0.0))
  }
  for row = 0; row < grid_size; row = row + 1 {
    for col = 0; col < grid_size; col = col + 1 {
      let node = row * grid_size + col
      dense[node][node] = 5.0
      if col + 1 < grid_size {
        dense[node][node + 1] = -1.0
        dense[node + 1][node] = -1.0
      }
      if row + 1 < grid_size {
        dense[node][node + grid_size] = -1.0
        dense[node + grid_size][node] = -1.0
      }
    }
  }
  dense
}

///|
fn f4_scrambled_path_dense(nodes : Int32) -> Array[Array[Double]] {
  let labels : Array[Int32] = []
  for i = 0; i < nodes / 2; i = i + 1 {
    labels.push(i * 2)
  }
  for i = 0; i < nodes / 2; i = i + 1 {
    labels.push(i * 2 + 1)
  }
  let positions = Array::make(nodes, 0)
  for position = 0; position < nodes; position = position + 1 {
    positions[labels[position]] = position
  }
  let dense : Array[Array[Double]] = []
  for _i = 0; _i < nodes; _i = _i + 1 {
    dense.push(Array::make(nodes, 0.0))
  }
  for node = 0; node < nodes; node = node + 1 {
    let position = positions[node]
    dense[position][position] = 1.0
    if node + 1 < nodes {
      let next_position = positions[node + 1]
      dense[position][next_position] = 1.0
      dense[next_position][position] = 1.0
    }
  }
  dense
}

///|
fn f4_random_spd(n : Int32, seed : Int32) -> @core.SparseMatrix[Double] {
  let dense : Array[Array[Double]] = []
  for _row = 0; _row < n; _row = _row + 1 {
    dense.push(Array::make(n, 0.0))
  }
  let mut state = seed
  for row = 0; row < n; row = row + 1 {
    for col = row + 1; col < n; col = col + 1 {
      state = (state * 1103 + 12345) % 32768
      let value = (state % 7 - 3).to_double() / 4.0
      dense[row][col] = value
      dense[col][row] = value
    }
  }
  for row = 0; row < n; row = row + 1 {
    let mut off_sum = 0.0
    for col = 0; col < n; col = col + 1 {
      if col != row {
        off_sum = off_sum + dense[row][col].abs()
      }
    }
    dense[row][row] = off_sum + 1.0 + (row % 3).to_double() * 0.5
  }
  @core.from_dense(dense, 0.0)
}

///|
fn f4_diagonal_symmetric(values : Array[Double]) -> @core.SparseMatrix[Double] {
  let dense : Array[Array[Double]] = []
  for row = 0; row < values.length(); row = row + 1 {
    let entries = Array::make(values.length(), 0.0)
    entries[row] = values[row]
    dense.push(entries)
  }
  @core.from_dense(dense, 0.0)
}

///|
test "F4-1 eigenvalue selection matches analytic symmetric targets" {
  let matrix = f4_diagonal_symmetric([4.0, -2.0, 1.0])
  let targets_and_expected : Array[(@solvers.EigenvalueTarget, Array[Double])] = [
    (@solvers.EigenvalueTarget::LargestAlgebraic, [4.0]),
    (@solvers.EigenvalueTarget::SmallestAlgebraic, [-2.0]),
    (@solvers.EigenvalueTarget::LargestMagnitude, [4.0]),
    (@solvers.EigenvalueTarget::SmallestMagnitude, [1.0]),
  ]
  for entry in targets_and_expected {
    let pairs = @solvers.lanczos_eigen_selected(matrix, 1, 20, 1.0e-8, entry.0).unwrap()
    assert_eq(pairs.length(), 1)
    assert_true((pairs[0].eigenvalue - entry.1[0]).abs() < 1.0e-6)
    assert_true(pairs[0].residual_norm < 1.0e-5)
    assert_true(pairs[0].converged)
  }
  let largest_two = @solvers.lanczos_eigen_selected(
    matrix,
    2,
    20,
    1.0e-8,
    @solvers.EigenvalueTarget::LargestAlgebraic,
  ).unwrap()
  assert_true((largest_two[0].eigenvalue - 4.0).abs() < 1.0e-6)
  assert_true((largest_two[1].eigenvalue - 1.0).abs() < 1.0e-6)
  let smallest_two = @solvers.lanczos_eigen_selected(
    matrix,
    2,
    20,
    1.0e-8,
    @solvers.EigenvalueTarget::SmallestAlgebraic,
  ).unwrap()
  assert_true((smallest_two[0].eigenvalue + 2.0).abs() < 1.0e-6)
  assert_true((smallest_two[1].eigenvalue - 1.0).abs() < 1.0e-6)
  let magnitude_two = @solvers.lanczos_eigen_selected(
    matrix,
    2,
    20,
    1.0e-8,
    @solvers.EigenvalueTarget::LargestMagnitude,
  ).unwrap()
  assert_true((magnitude_two[0].eigenvalue - 4.0).abs() < 1.0e-6)
  assert_true((magnitude_two[1].eigenvalue + 2.0).abs() < 1.0e-6)
  let small_magnitude_two = @solvers.lanczos_eigen_selected(
    matrix,
    2,
    20,
    1.0e-8,
    @solvers.EigenvalueTarget::SmallestMagnitude,
  ).unwrap()
  assert_true((small_magnitude_two[0].eigenvalue - 1.0).abs() < 1.0e-6)
  assert_true((small_magnitude_two[1].eigenvalue + 2.0).abs() < 1.0e-6)
}

///|
test "F4-1 Lanczos selection validates boundaries and is seed-reproducible" {
  let symmetric = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  match
    @solvers.lanczos_eigen_selected(
      symmetric,
      0,
      12,
      1.0e-6,
      @solvers.EigenvalueTarget::LargestAlgebraic,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for k = 0")
  }
  match
    @solvers.lanczos_eigen_selected(
      symmetric,
      3,
      12,
      1.0e-6,
      @solvers.EigenvalueTarget::LargestAlgebraic,
    ) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for k > n")
  }
  match
    @solvers.lanczos_eigen_selected(
      symmetric,
      1,
      0,
      1.0e-6,
      @solvers.EigenvalueTarget::LargestAlgebraic,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for max_iter = 0")
  }
  match
    @solvers.lanczos_eigen_selected(
      symmetric,
      1,
      12,
      0.0,
      @solvers.EigenvalueTarget::LargestAlgebraic,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for tol = 0")
  }
  let empty = @core.from_dense(([] : Array[Array[Double]]), 0.0)
  match
    @solvers.lanczos_eigen_selected(
      empty,
      1,
      12,
      1.0e-6,
      @solvers.EigenvalueTarget::LargestAlgebraic,
    ) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for empty matrix")
  }
  let non_symmetric = @core.from_dense([[1.0, 2.0], [0.0, 1.0]], 0.0)
  match
    @solvers.lanczos_eigen_selected(
      non_symmetric,
      1,
      12,
      1.0e-6,
      @solvers.EigenvalueTarget::LargestAlgebraic,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-symmetric Lanczos")
  }

  let random = f4_random_spd(4, 42)
  let options = @solvers.LanczosOptions::new(17, true)
  let first = @solvers.lanczos_eigen_selected_with_options(
    random,
    2,
    20,
    1.0e-8,
    @solvers.EigenvalueTarget::LargestMagnitude,
    options,
  ).unwrap()
  let second = @solvers.lanczos_eigen_selected_with_options(
    random,
    2,
    20,
    1.0e-8,
    @solvers.EigenvalueTarget::LargestMagnitude,
    options,
  ).unwrap()
  assert_eq(first.length(), 2)
  assert_eq(second.length(), 2)
  assert_true(first[0].eigenvalue.abs() >= first[1].eigenvalue.abs())
  for index = 0; index < 2; index = index + 1 {
    assert_true(
      (first[index].eigenvalue - second[index].eigenvalue).abs() < 1.0e-12,
    )
    f4_assert_close(
      first[index].eigenvector,
      second[index].eigenvector,
      1.0e-12,
      "Lanczos selected seed reproducibility",
    )
    let residual = @solvers.eigenpair_residual_norm(
      random,
      first[index].eigenvalue,
      first[index].eigenvector,
    ).unwrap()
    assert_true(residual < 1.0e-5)
  }
}

///|
test "F4-1 Arnoldi selection handles real and complex spectra and errors" {
  let real_matrix = @core.from_dense(
    [[1.5, 0.5, -0.5], [-0.5, 2.5, 0.5], [-1.0, 1.0, 2.0]],
    0.0,
  )
  let largest = @solvers.arnoldi_eigen_selected(
    real_matrix,
    1,
    15,
    1.0e-8,
    @solvers.EigenvalueTarget::LargestAlgebraic,
  ).unwrap()
  assert_eq(largest.length(), 1)
  assert_true((largest[0].real - 3.0).abs() < 1.0e-5)
  assert_true(largest[0].imag.abs() < 1.0e-5)
  let smallest = @solvers.arnoldi_eigen_selected(
    real_matrix,
    1,
    15,
    1.0e-8,
    @solvers.EigenvalueTarget::SmallestAlgebraic,
  ).unwrap()
  assert_true((smallest[0].real - 1.0).abs() < 1.0e-5)
  let reports = @solvers.arnoldi_eigen_selected_with_residuals(
    real_matrix,
    2,
    15,
    1.0e-8,
    @solvers.EigenvalueTarget::LargestMagnitude,
  ).unwrap()
  assert_eq(reports.length(), 2)
  assert_true(reports[0].converged && reports[1].converged)
  assert_true(reports[0].residual_norm < 1.0e-6)
  let rotation = @core.from_dense([[0.0, -1.0], [1.0, 0.0]], 0.0)
  let rotation_values = @solvers.arnoldi_eigen_selected(
    rotation,
    2,
    8,
    1.0e-8,
    @solvers.EigenvalueTarget::LargestMagnitude,
  ).unwrap()
  assert_eq(rotation_values.length(), 2)
  for value in rotation_values {
    assert_true(value.real.abs() < 1.0e-6)
    assert_true((value.imag.abs() - 1.0).abs() < 1.0e-6)
  }
  match
    @solvers.arnoldi_eigen_selected(
      real_matrix,
      0,
      15,
      1.0e-8,
      @solvers.EigenvalueTarget::LargestAlgebraic,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for Arnoldi k = 0")
  }
  match
    @solvers.arnoldi_eigen_selected(
      real_matrix,
      4,
      15,
      1.0e-8,
      @solvers.EigenvalueTarget::LargestAlgebraic,
    ) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for Arnoldi k > n")
  }
  let empty = @core.from_dense(([] : Array[Array[Double]]), 0.0)
  match
    @solvers.arnoldi_eigen_selected(
      empty,
      1,
      15,
      1.0e-8,
      @solvers.EigenvalueTarget::LargestAlgebraic,
    ) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for empty Arnoldi input")
  }
  match
    @solvers.arnoldi_eigen_selected(
      real_matrix,
      1,
      15,
      -1.0e-8,
      @solvers.EigenvalueTarget::LargestAlgebraic,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for negative Arnoldi tol")
  }
}

///|
test "F4-1 pure selection helpers rank reports deterministically" {
  let reports : Array[@solvers.LanczosEigenpair] = [
    @solvers.LanczosEigenpair::{
      eigenvalue: 2.0,
      eigenvector: [1.0],
      residual_norm: 0.1,
      converged: true,
    },
    @solvers.LanczosEigenpair::{
      eigenvalue: -5.0,
      eigenvector: [2.0],
      residual_norm: 0.2,
      converged: true,
    },
    @solvers.LanczosEigenpair::{
      eigenvalue: 1.0,
      eigenvector: [3.0],
      residual_norm: 0.3,
      converged: false,
    },
    @solvers.LanczosEigenpair::{
      eigenvalue: -0.5,
      eigenvector: [4.0],
      residual_norm: 0.4,
      converged: true,
    },
  ]
  let by_largest = @solvers.select_lanczos_eigenpairs(
    reports,
    2,
    @solvers.EigenvalueTarget::LargestAlgebraic,
  ).unwrap()
  assert_eq(by_largest[0].eigenvalue, 2.0)
  assert_eq(by_largest[1].eigenvalue, 1.0)
  let by_smallest = @solvers.select_lanczos_eigenpairs(
    reports,
    2,
    @solvers.EigenvalueTarget::SmallestAlgebraic,
  ).unwrap()
  assert_eq(by_smallest[0].eigenvalue, -5.0)
  assert_eq(by_smallest[1].eigenvalue, -0.5)
  let by_magnitude = @solvers.select_lanczos_eigenpairs(
    reports,
    2,
    @solvers.EigenvalueTarget::LargestMagnitude,
  ).unwrap()
  assert_eq(by_magnitude[0].eigenvalue, -5.0)
  assert_eq(by_magnitude[1].eigenvalue, 2.0)
  let by_small_magnitude = @solvers.select_lanczos_eigenpairs(
    reports,
    2,
    @solvers.EigenvalueTarget::SmallestMagnitude,
  ).unwrap()
  assert_eq(by_small_magnitude[0].eigenvalue, -0.5)
  assert_eq(by_small_magnitude[1].eigenvalue, 1.0)

  let ritz : Array[@solvers.ArnoldiRitzValue] = [
    @solvers.ArnoldiRitzValue::{
      value: @algebra.Complex::new(2.0, 1.0),
      residual_norm: 0.1,
      converged: true,
    },
    @solvers.ArnoldiRitzValue::{
      value: @algebra.Complex::new(-3.0, 0.0),
      residual_norm: 0.1,
      converged: true,
    },
    @solvers.ArnoldiRitzValue::{
      value: @algebra.Complex::new(1.0, -0.5),
      residual_norm: 0.1,
      converged: true,
    },
    @solvers.ArnoldiRitzValue::{
      value: @algebra.Complex::new(-2.0, 3.0),
      residual_norm: 0.1,
      converged: true,
    },
  ]
  let ritz_largest = @solvers.select_arnoldi_ritz_values(
    ritz,
    2,
    @solvers.EigenvalueTarget::LargestAlgebraic,
  ).unwrap()
  assert_eq(ritz_largest[0].value, @algebra.Complex::new(2.0, 1.0))
  assert_eq(ritz_largest[1].value, @algebra.Complex::new(1.0, -0.5))
  let ritz_smallest = @solvers.select_arnoldi_ritz_values(
    ritz,
    2,
    @solvers.EigenvalueTarget::SmallestAlgebraic,
  ).unwrap()
  assert_eq(ritz_smallest[0].value, @algebra.Complex::new(-3.0, 0.0))
  assert_eq(ritz_smallest[1].value, @algebra.Complex::new(-2.0, 3.0))
  let ritz_magnitude = @solvers.select_arnoldi_ritz_values(
    ritz,
    2,
    @solvers.EigenvalueTarget::LargestMagnitude,
  ).unwrap()
  assert_eq(ritz_magnitude[0].value, @algebra.Complex::new(-2.0, 3.0))
  assert_eq(ritz_magnitude[1].value, @algebra.Complex::new(-3.0, 0.0))
  let ritz_small_magnitude = @solvers.select_arnoldi_ritz_values(
    ritz,
    2,
    @solvers.EigenvalueTarget::SmallestMagnitude,
  ).unwrap()
  assert_eq(ritz_small_magnitude[0].value, @algebra.Complex::new(1.0, -0.5))
  assert_eq(ritz_small_magnitude[1].value, @algebra.Complex::new(2.0, 1.0))

  match
    @solvers.select_lanczos_eigenpairs(
      reports,
      0,
      @solvers.EigenvalueTarget::LargestAlgebraic,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for helper k = 0")
  }
  match
    @solvers.select_lanczos_eigenpairs(
      reports,
      5,
      @solvers.EigenvalueTarget::LargestAlgebraic,
    ) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for helper k > available")
  }
  match
    @solvers.select_lanczos_eigenpairs(
      [],
      1,
      @solvers.EigenvalueTarget::LargestAlgebraic,
    ) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for empty helper input")
  }
  let nonfinite : Array[@solvers.LanczosEigenpair] = [
    @solvers.LanczosEigenpair::{
      eigenvalue: 0.0 / 0.0,
      eigenvector: [],
      residual_norm: 0.0,
      converged: false,
    },
  ]
  match
    @solvers.select_lanczos_eigenpairs(
      nonfinite,
      1,
      @solvers.EigenvalueTarget::LargestAlgebraic,
    ) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite eigenvalue")
  }
}

///|
test "F4-2 eigenpair_residual_norm matches hand calculations and boundaries" {
  let diagonal = @core.from_dense([[2.0, 0.0], [0.0, 5.0]], 0.0)
  assert_true(
    @solvers.eigenpair_residual_norm(diagonal, 2.0, [1.0, 0.0]).unwrap() <
    1.0e-12,
  )
  assert_true(
    (@solvers.eigenpair_residual_norm(diagonal, 3.0, [2.0, 0.0]).unwrap() - 2.0).abs() <
    1.0e-12,
  )
  assert_true(
    @solvers.eigenpair_residual_norm(diagonal, 5.0, [0.0, -1.0]).unwrap() <
    1.0e-12,
  )
  let coupled = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let residual = @solvers.eigenpair_residual_norm(coupled, 5.0, [1.0, 1.0]).unwrap()
  assert_true((residual - 1.0).abs() < 1.0e-12)

  match @solvers.eigenpair_residual_norm(coupled, 0.0 / 0.0, [1.0, 1.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for NaN eigenvalue")
  }
  match @solvers.eigenpair_residual_norm(coupled, 1.0, [1.0, 0.0 / 0.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for NaN eigenvector")
  }
  let nonfinite_matrix = @core.from_dense([[1.0, 0.0 / 0.0], [0.0, 1.0]], 0.0)
  match @solvers.eigenpair_residual_norm(nonfinite_matrix, 1.0, [1.0, 1.0]) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite matrix")
  }
  match @solvers.eigenpair_residual_norm(coupled, 1.0, [1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for short eigenvector")
  }
  let rectangular = @core.from_dense([[1.0, 2.0, 3.0], [0.0, 1.0, 0.0]], 0.0)
  match @solvers.eigenpair_residual_norm(rectangular, 1.0, [1.0, 1.0, 1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for rectangular eigenpair")
  }
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  match @solvers.eigenpair_residual_norm(malformed, 1.0, [1.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for malformed eigenpair matrix")
  }
  let empty = @core.from_dense(([] : Array[Array[Double]]), 0.0)
  assert_eq(@solvers.eigenpair_residual_norm(empty, 3.0, []).unwrap(), 0.0)
}

///|
test "F4-2 residual summaries mark unavailable input and report real residuals" {
  let unavailable = @solvers.summarize_lanczos_residuals([])
  assert_false(unavailable.available)
  assert_eq(unavailable.count, 0)
  assert_eq(unavailable.status, "unavailable")
  assert_eq(unavailable.min_residual_norm, None)
  assert_eq(unavailable.max_residual_norm, None)
  assert_eq(unavailable.mean_residual_norm, None)
  assert_true(unavailable.boundary_note.length() > 0)

  let matrix = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  let pairs = @solvers.lanczos_eigen_with_options(
    matrix,
    2,
    12,
    1.0e-6,
    @solvers.LanczosOptions::default(),
  ).unwrap()
  let summary = @solvers.summarize_lanczos_residuals(pairs)
  assert_true(summary.available)
  assert_eq(summary.status, "available")
  assert_eq(summary.count, 2)
  assert_eq(summary.converged_count, 2)
  assert_true(summary.all_converged)
  let minimum = match summary.min_residual_norm {
    Some(value) => value
    None => fail("missing minimum residual")
  }
  let maximum = match summary.max_residual_norm {
    Some(value) => value
    None => fail("missing maximum residual")
  }
  let mean = match summary.mean_residual_norm {
    Some(value) => value
    None => fail("missing mean residual")
  }
  assert_true(minimum <= mean && mean <= maximum)
  assert_true(maximum < 1.0e-5)
  assert_true(summary.boundary_note.length() > 0)

  let real_matrix = @core.from_dense(
    [[1.5, 0.5, -0.5], [-0.5, 2.5, 0.5], [-1.0, 1.0, 2.0]],
    0.0,
  )
  let ritz_reports = @solvers.arnoldi_eigen_with_residuals(
    real_matrix, 3, 15, 1.0e-8,
  ).unwrap()
  let ritz_summary = @solvers.summarize_arnoldi_residuals(ritz_reports)
  assert_true(ritz_summary.available)
  assert_eq(ritz_summary.count, 3)
  assert_true(ritz_summary.all_converged)
  assert_true(ritz_summary.boundary_note.length() > 0)

  let nonfinite : Array[@solvers.LanczosEigenpair] = [
    @solvers.LanczosEigenpair::{
      eigenvalue: 1.0,
      eigenvector: [1.0],
      residual_norm: 0.0 / 0.0,
      converged: false,
    },
  ]
  let bad_summary = @solvers.summarize_lanczos_residuals(nonfinite)
  assert_false(bad_summary.available)
  assert_eq(bad_summary.status, "unavailable")
  assert_eq(bad_summary.min_residual_norm, None)
}

///|
test "F4-3 graph_structure_stats matches hand calculation" {
  let csr : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 1.0, 2.0, 0.0, 1.0, 1.0, -1.0],
    col_indices: [0, 1, 1, 2, 0, 4, 4],
    row_ptr: [0, 4, 5, 5, 7, 7],
    cols: 5,
  }
  assert_eq(@core.to_adjacency_list(csr), [[0, 1], [0], [], [], []])
  let stats = @algebra.graph_structure_stats(csr).unwrap()
  assert_eq(stats.nodes, 5)
  assert_eq(stats.edges, 3)
  assert_eq(stats.degrees, [2, 1, 0, 0, 0])
  assert_eq(stats.in_degrees, [2, 1, 0, 0, 0])
  assert_eq(stats.degree_distribution, [(0, 3), (1, 1), (2, 1)])
  assert_eq(stats.isolated_nodes, [2, 3, 4])
  assert_eq(stats.self_loops, [0])
  assert_eq(stats.self_loop_count, 1)
  assert_eq(stats.component_count, 4)
  assert_eq(stats.component_sizes, [2, 1, 1, 1])
}

///|
test "F4-3 graph_structure_stats handles directed, empty, rectangular, and invalid input" {
  let directed = @core.from_dense(
    [[0.0, 1.0, 0.0], [0.0, 0.0, 0.0], [1.0, 0.0, 0.0]],
    0.0,
  )
  let stats = @algebra.graph_structure_stats(directed).unwrap()
  assert_eq(stats.nodes, 3)
  assert_eq(stats.edges, 2)
  assert_eq(stats.degrees, [1, 0, 1])
  assert_eq(stats.in_degrees, [1, 1, 0])
  assert_eq(stats.degree_distribution, [(0, 1), (1, 2)])
  assert_eq(stats.isolated_nodes, [])
  assert_eq(stats.self_loops, [])
  assert_eq(stats.self_loop_count, 0)
  assert_eq(stats.component_count, 1)
  assert_eq(stats.component_sizes, [3])

  let empty = @core.from_dense(([] : Array[Array[Double]]), 0.0)
  let empty_stats = @algebra.graph_structure_stats(empty).unwrap()
  assert_eq(empty_stats.nodes, 0)
  assert_eq(empty_stats.edges, 0)
  assert_eq(empty_stats.degrees, [])
  assert_eq(empty_stats.degree_distribution, [])
  assert_eq(empty_stats.component_count, 0)
  assert_eq(empty_stats.component_sizes, [])

  let rectangular = @core.from_dense([[1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], 0.0)
  match @algebra.graph_structure_stats(rectangular) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for rectangular graph stats")
  }
  let zero_columns = @core.from_dense(([[], []] : Array[Array[Double]]), 0.0)
  match @algebra.graph_structure_stats(zero_columns) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for 2x0 graph stats")
  }
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  match @algebra.graph_structure_stats(malformed) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for malformed graph stats")
  }
  let nonfinite = @core.from_dense([[1.0, 0.0], [0.0, 0.0 / 0.0]], 0.0)
  match @algebra.graph_structure_stats(nonfinite) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite graph stats")
  }
}

///|
test "F4-3 graph_structure_stats agrees with adjacency and components on fixed seed random" {
  let csr = @core.random_sparse_matrix(12, 12, 24, 2027L).unwrap()
  let adjacency = @core.to_adjacency_list(csr)
  let stats = @algebra.graph_structure_stats(csr).unwrap()
  assert_eq(stats.nodes, 12)
  let mut edge_sum = 0
  for row = 0; row < 12; row = row + 1 {
    assert_eq(stats.degrees[row], adjacency[row].length())
    edge_sum = edge_sum + adjacency[row].length()
  }
  assert_eq(stats.edges, edge_sum)
  let mut in_sum = 0
  for value in stats.in_degrees {
    in_sum = in_sum + value
  }
  assert_eq(in_sum, stats.edges)
  let mut distribution_sum = 0
  for entry in stats.degree_distribution {
    distribution_sum = distribution_sum + entry.1
  }
  assert_eq(distribution_sum, stats.nodes)
  let mut size_sum = 0
  for size in stats.component_sizes {
    size_sum = size_sum + size
  }
  assert_eq(size_sum, stats.nodes)
  let labels = @algebra.get_connected_components(csr)
  let mut component_count = 0
  for label in labels {
    if label + 1 > component_count {
      component_count = label + 1
    }
  }
  assert_eq(stats.component_count, component_count)
  let expected_sizes = Array::make(component_count, 0)
  for label in labels {
    expected_sizes[label] = expected_sizes[label] + 1
  }
  let actual_sizes = stats.component_sizes.copy()
  actual_sizes.sort_by((left, right) => left.compare(right))
  expected_sizes.sort_by((left, right) => left.compare(right))
  assert_eq(actual_sizes, expected_sizes)
  let isolated : Array[Int32] = []
  for node = 0; node < 12; node = node + 1 {
    if stats.degrees[node] == 0 && stats.in_degrees[node] == 0 {
      isolated.push(node)
    }
  }
  assert_eq(stats.isolated_nodes, isolated)
}

///|
test "F4-4 fill_in_analysis matches symbolic Cholesky and ordered options" {
  let matrix = @core.from_dense(f4_star_dense(4), 0.0)
  let natural = @solvers.fill_in_analysis(matrix).unwrap()
  assert_eq(natural.n, 4)
  assert_false(natural.ordered)
  assert_eq(natural.permutation, [0, 1, 2, 3])
  assert_eq(natural.original_nnz, 10)
  assert_eq(natural.original_lower_nnz, 7)
  assert_eq(natural.factor_nnz, 10)
  assert_eq(natural.fill_nnz, 3)
  assert_true((natural.fill_ratio - 3.0 / 7.0).abs() < 1.0e-12)
  assert_true((natural.factor_to_matrix_ratio - 1.0).abs() < 1.0e-12)
  let natural_symbolic = @solvers.symbolic_cholesky(matrix).unwrap()
  assert_eq(natural.factor_nnz, natural_symbolic.values.length())

  let ordered = @solvers.fill_in_analysis(matrix, ordered=true).unwrap()
  let ordering = @solvers.cholesky_ordering(matrix).unwrap()
  assert_true(ordered.ordered)
  assert_eq(ordered.permutation, ordering.permutation)
  assert_eq(ordered.original_nnz, 10)
  assert_eq(ordered.original_lower_nnz, 7)
  assert_eq(ordered.factor_nnz, 7)
  assert_eq(ordered.fill_nnz, 0)
  assert_eq(ordered.fill_ratio, 0.0)
  let ordered_symbolic = @solvers.symbolic_cholesky(matrix, ordered=true).unwrap()
  assert_eq(ordered.factor_nnz, ordered_symbolic.values.length())

  let explicit = @solvers.fill_in_analysis(
    matrix,
    permutation=ordering.permutation,
  ).unwrap()
  assert_false(explicit.ordered)
  assert_eq(explicit.permutation, ordering.permutation)
  assert_eq(explicit.factor_nnz, ordered.factor_nnz)
  assert_eq(explicit.fill_nnz, ordered.fill_nnz)

  let tridiagonal = @core.from_dense(f4_tridiagonal_dense(4), 0.0)
  let no_fill = @solvers.fill_in_analysis(tridiagonal).unwrap()
  assert_eq(no_fill.original_nnz, 10)
  assert_eq(no_fill.original_lower_nnz, 7)
  assert_eq(no_fill.factor_nnz, 7)
  assert_eq(no_fill.fill_nnz, 0)
  assert_eq(no_fill.fill_ratio, 0.0)
}

///|
test "F4-4 fill_in_analysis validates shapes, columns, permutations, and nonfinite input" {
  let empty = @core.from_dense(([] : Array[Array[Double]]), 0.0)
  let empty_natural = @solvers.fill_in_analysis(empty).unwrap()
  assert_eq(empty_natural.n, 0)
  assert_eq(empty_natural.factor_nnz, 0)
  assert_eq(empty_natural.original_nnz, 0)
  assert_eq(empty_natural.fill_nnz, 0)
  assert_eq(empty_natural.fill_ratio, 0.0)
  assert_eq(empty_natural.factor_to_matrix_ratio, 0.0)
  assert_eq(empty_natural.permutation, [])
  let empty_ordered = @solvers.fill_in_analysis(empty, ordered=true).unwrap()
  assert_eq(empty_ordered.factor_nnz, 0)
  assert_eq(empty_ordered.permutation, [])

  let rectangular = @core.from_dense([[4.0, 1.0, 0.0], [1.0, 3.0, 0.0]], 0.0)
  match @solvers.fill_in_analysis(rectangular) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for rectangular fill analysis")
  }
  let mismatch : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [2.0, 1.0, 1.0, 3.0],
    col_indices: [0, 1, 0, 1],
    row_ptr: [0, 2, 4],
    cols: 3,
  }
  match @solvers.fill_in_analysis(mismatch) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for explicit cols mismatch")
  }
  let matrix = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let invalid_permutations : Array[Array[Int32]] = [
    [0],
    [0, 0],
    [1, 2],
    [-1, 1],
  ]
  for permutation in invalid_permutations {
    match @solvers.fill_in_analysis(matrix, permutation~) {
      Err(@core.SparseError::DimensionMismatch) => ()
      _ => fail("expected DimensionMismatch for invalid fill permutation")
    }
  }
  let nonfinite = @core.from_dense([[4.0, 0.0 / 0.0], [0.0, 3.0]], 0.0)
  match @solvers.fill_in_analysis(nonfinite) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite fill input")
  }
  let zero_columns = @core.from_dense(([[], []] : Array[Array[Double]]), 0.0)
  match @solvers.fill_in_analysis(zero_columns) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for 2x0 fill input")
  }
  let duplicate_pattern : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [4.0, 1.0, 1.0, 2.0, 3.0],
    col_indices: [0, 1, 1, 0, 1],
    row_ptr: [0, 3, 5],
    cols: 2,
  }
  let duplicate_fill = @solvers.fill_in_analysis(duplicate_pattern).unwrap()
  let duplicate_symbolic = @solvers.symbolic_cholesky(duplicate_pattern).unwrap()
  assert_eq(duplicate_fill.factor_nnz, duplicate_symbolic.values.length())
  assert_eq(duplicate_fill.original_nnz, 5)
  assert_eq(duplicate_fill.original_lower_nnz, 3)
  assert_eq(duplicate_fill.fill_nnz, 0)
}

///|
test "F4-4 fill_in_analysis fixed seed random agrees with symbolic options" {
  let csr = @core.random_sparse_matrix(8, 8, 24, 777L).unwrap()
  let natural = @solvers.fill_in_analysis(csr).unwrap()
  let natural_symbolic = @solvers.symbolic_cholesky(csr).unwrap()
  assert_eq(natural.factor_nnz, natural_symbolic.values.length())
  assert_eq(natural.original_nnz, 24)
  assert_true(natural.fill_nnz >= 0)
  assert_true(natural.fill_ratio >= 0.0)
  assert_true(natural.factor_to_matrix_ratio >= 0.0)

  let ordered = @solvers.fill_in_analysis(csr, ordered=true).unwrap()
  let ordered_symbolic = @solvers.symbolic_cholesky(csr, ordered=true).unwrap()
  assert_eq(ordered.factor_nnz, ordered_symbolic.values.length())
  assert_true(ordered.ordered)
  f4_assert_ordering_valid(
    ordered.permutation,
    @solvers.cholesky_ordering(csr).unwrap().inverse_permutation,
    8,
  )
  let explicit = @solvers.fill_in_analysis(csr, permutation=ordered.permutation).unwrap()
  assert_eq(explicit.factor_nnz, ordered.factor_nnz)
  assert_eq(explicit.fill_nnz, ordered.fill_nnz)
}

///|
test "F4-5 numerical_health_report aggregates diagnostics conservatively" {
  let diagonal = f4_diagonal_symmetric([1.0, 2.0, 4.0, 8.0])
  let healthy = @solvers.numerical_health_report(diagonal).unwrap()
  assert_true(healthy.square)
  assert_true(healthy.symmetric)
  assert_eq(
    healthy.positive_definite_status,
    @algebra.PositiveDefiniteStatus::PositiveDefinite,
  )
  assert_eq(healthy.positive_definite_label, "positive_definite")
  assert_true(healthy.diagonally_dominant)
  let condition = match healthy.condition_number_estimate {
    Some(value) => value
    None => fail("missing condition estimate for diagonal matrix")
  }
  assert_true((condition - 8.0).abs() < 1.0e-3)
  assert_eq(healthy.conditioning, "Good")
  assert_eq(healthy.structural_rank, 4)
  assert_false(healthy.structurally_singular)
  assert_eq(healthy.singularity_risk, "low")

  let indefinite = @core.from_dense([[1.0, 2.0], [2.0, 1.0]], 0.0)
  let indefinite_report = @solvers.numerical_health_report(indefinite).unwrap()
  assert_true(indefinite_report.symmetric)
  assert_eq(
    indefinite_report.positive_definite_status,
    @algebra.PositiveDefiniteStatus::NotPositiveDefinite,
  )
  assert_eq(indefinite_report.positive_definite_label, "not_positive_definite")
  assert_false(indefinite_report.diagonally_dominant)
  assert_eq(indefinite_report.structural_rank, 2)
  assert_false(indefinite_report.structurally_singular)
  assert_eq(indefinite_report.singularity_risk, "low")

  let asymmetric = @core.from_dense([[2.0, 3.0], [1.0, 2.0]], 0.0)
  let asymmetric_report = @solvers.numerical_health_report(asymmetric).unwrap()
  assert_false(asymmetric_report.symmetric)
  assert_eq(
    asymmetric_report.positive_definite_status,
    @algebra.PositiveDefiniteStatus::NotPositiveDefinite,
  )
  assert_eq(asymmetric_report.positive_definite_label, "not_positive_definite")
  assert_false(asymmetric_report.diagonally_dominant)

  let undecidable = @core.from_dense([[1.0, 1.0], [1.0, 1.0 + 1.0e-14]], 0.0)
  let undecidable_report = @solvers.numerical_health_report(undecidable).unwrap()
  assert_eq(
    undecidable_report.positive_definite_status,
    @algebra.PositiveDefiniteStatus::Undecidable,
  )
  assert_eq(undecidable_report.positive_definite_label, "undecidable")
  assert_true(undecidable_report.positive_definite_label != "positive_definite")
  assert_true(f4_has_note_containing(undecidable_report.notes, "undecidable"))

  let singular = @core.from_dense([[1.0, 0.0], [0.0, 0.0]], 0.0)
  let singular_report = @solvers.numerical_health_report(singular).unwrap()
  assert_eq(singular_report.structural_rank, 1)
  assert_true(singular_report.structurally_singular)
  assert_eq(singular_report.singularity_risk, "structural_singular")
  assert_eq(singular_report.condition_number_estimate, None)
  assert_eq(singular_report.conditioning, "Unknown (Warning)")
  assert_true(f4_has_note_containing(singular_report.notes, "structural"))

  let rectangular = @core.from_dense([[2.0, 0.0, 1.0], [0.0, 2.0, 0.0]], 0.0)
  let rectangular_report = @solvers.numerical_health_report(rectangular).unwrap()
  assert_false(rectangular_report.square)
  assert_false(rectangular_report.symmetric)
  assert_eq(
    rectangular_report.positive_definite_status,
    @algebra.PositiveDefiniteStatus::NotPositiveDefinite,
  )
  assert_eq(rectangular_report.condition_number_estimate, None)
  assert_eq(rectangular_report.singularity_risk, "unknown")
  assert_true(f4_has_note_containing(rectangular_report.notes, "rectangular"))

  let empty = @core.from_dense(([] : Array[Array[Double]]), 0.0)
  let empty_report = @solvers.numerical_health_report(empty).unwrap()
  assert_true(empty_report.square)
  assert_true(empty_report.symmetric)
  assert_eq(
    empty_report.positive_definite_status,
    @algebra.PositiveDefiniteStatus::NotPositiveDefinite,
  )
  assert_eq(empty_report.condition_number_estimate, None)
  assert_eq(empty_report.structural_rank, 0)
  assert_false(empty_report.structurally_singular)
  assert_eq(empty_report.singularity_risk, "unknown")
  assert_true(f4_has_note_containing(empty_report.notes, "empty"))

  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  match @solvers.numerical_health_report(malformed) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for malformed health input")
  }
  let nonfinite = @core.from_dense([[1.0, 0.0 / 0.0], [0.0, 1.0]], 0.0)
  match @solvers.numerical_health_report(nonfinite) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite health input")
  }
}

///|
test "F4-5 numerical_health_report certifies fixed seed random diagonally dominant SPD" {
  let matrix = f4_random_spd(5, 99)
  let report = @solvers.numerical_health_report(matrix).unwrap()
  assert_true(report.square)
  assert_true(report.symmetric)
  assert_eq(
    report.positive_definite_status,
    @algebra.PositiveDefiniteStatus::PositiveDefinite,
  )
  assert_eq(report.positive_definite_label, "positive_definite")
  assert_true(report.diagonally_dominant)
  assert_true(report.condition_number_estimate is Some(_))
  assert_eq(report.structural_rank, 5)
  assert_false(report.structurally_singular)
  assert_eq(report.singularity_risk, "low")
}

///|
test "L-01/L-02 minimum_degree_ordering matches existing Cholesky ordering" {
  let star = @core.from_dense(f4_star_dense(4), 0.0)
  let info = @core.minimum_degree_ordering(star).unwrap()
  assert_eq(info.permutation, [1, 2, 0, 3])
  assert_eq(info.inverse_permutation, [2, 0, 1, 3])
  f4_assert_ordering_valid(info.permutation, info.inverse_permutation, 4)
  let cholesky_info = @solvers.cholesky_ordering(star).unwrap()
  assert_eq(info.permutation, cholesky_info.permutation)
  assert_eq(info.inverse_permutation, cholesky_info.inverse_permutation)
  let natural = @solvers.fill_in_analysis(star).unwrap()
  let reduced = @solvers.fill_in_analysis(star, permutation=info.permutation).unwrap()
  assert_eq(natural.factor_nnz, 10)
  assert_eq(reduced.factor_nnz, 7)
  assert_true(reduced.factor_nnz < natural.factor_nnz)

  let tridiagonal = @core.from_dense(f4_tridiagonal_dense(4), 0.0)
  let tri_info = @core.minimum_degree_ordering(tridiagonal).unwrap()
  f4_assert_ordering_valid(
    tri_info.permutation,
    tri_info.inverse_permutation,
    4,
  )
  let repeated = @core.minimum_degree_ordering(tridiagonal).unwrap()
  assert_eq(tri_info.permutation, repeated.permutation)

  let empty = @core.from_dense(([] : Array[Array[Double]]), 0.0)
  let empty_info = @core.minimum_degree_ordering(empty).unwrap()
  assert_eq(empty_info.permutation, [])
  assert_eq(empty_info.inverse_permutation, [])
  let rectangular = @core.from_dense([[1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], 0.0)
  match @core.minimum_degree_ordering(rectangular) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for rectangular min degree")
  }
  let zero_columns = @core.from_dense(([[], []] : Array[Array[Double]]), 0.0)
  match @core.minimum_degree_ordering(zero_columns) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for 2x0 min degree")
  }
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  match @core.minimum_degree_ordering(malformed) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for malformed min degree")
  }
  let nonfinite = @core.from_dense([[1.0, 0.0 / 0.0], [0.0, 1.0]], 0.0)
  match @core.minimum_degree_ordering(nonfinite) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite min degree")
  }
}

///|
test "L-01 approximate_minimum_degree_ordering reduces star and grid fill deterministically" {
  let star = @core.from_dense(f4_star_dense(4), 0.0)
  let star_info = @core.approximate_minimum_degree_ordering(star).unwrap()
  f4_assert_ordering_valid(
    star_info.permutation,
    star_info.inverse_permutation,
    4,
  )
  let star_again = @core.approximate_minimum_degree_ordering(star).unwrap()
  assert_eq(star_info.permutation, star_again.permutation)
  let star_natural = @solvers.fill_in_analysis(star).unwrap()
  let star_amd = @solvers.fill_in_analysis(
    star,
    permutation=star_info.permutation,
  ).unwrap()
  assert_eq(star_natural.factor_nnz, 10)
  assert_eq(star_amd.factor_nnz, 7)
  assert_true(star_amd.factor_nnz < star_natural.factor_nnz)

  let grid = @core.from_dense(f4_grid_dense(5), 0.0)
  let grid_info = @core.approximate_minimum_degree_ordering(grid).unwrap()
  f4_assert_ordering_valid(
    grid_info.permutation,
    grid_info.inverse_permutation,
    25,
  )
  let grid_natural = @solvers.fill_in_analysis(grid).unwrap()
  let grid_amd = @solvers.fill_in_analysis(
    grid,
    permutation=grid_info.permutation,
  ).unwrap()
  assert_true(grid_amd.factor_nnz <= grid_natural.factor_nnz)
  assert_eq(grid_natural.factor_nnz, 129)
  let grid_repeat = @core.approximate_minimum_degree_ordering(grid).unwrap()
  assert_eq(grid_info.permutation, grid_repeat.permutation)

  let random_pattern = @core.random_sparse_matrix(12, 12, 30, 31337L).unwrap()
  let info = @core.approximate_minimum_degree_ordering(random_pattern).unwrap()
  f4_assert_ordering_valid(info.permutation, info.inverse_permutation, 12)
  let again = @core.approximate_minimum_degree_ordering(random_pattern).unwrap()
  assert_eq(info.permutation, again.permutation)
  let random_fill = @solvers.fill_in_analysis(
    random_pattern,
    permutation=info.permutation,
  ).unwrap()
  assert_true(random_fill.factor_nnz > 0)

  let graph = @core.from_dense(
    [
      [1.0, 1.0, 0.0, 0.0, 0.0],
      [1.0, 1.0, 1.0, 0.0, 0.0],
      [0.0, 1.0, 1.0, 0.0, 0.0],
      [0.0, 0.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 0.0, 0.0, 2.0],
    ],
    0.0,
  )
  let graph_info = @core.approximate_minimum_degree_ordering(graph).unwrap()
  f4_assert_ordering_valid(
    graph_info.permutation,
    graph_info.inverse_permutation,
    5,
  )
  let isolated_rank = graph_info.inverse_permutation[3]
  let self_loop_rank = graph_info.inverse_permutation[4]
  assert_true(isolated_rank < 2)
  assert_true(self_loop_rank < 2)

  let empty = @core.from_dense(([] : Array[Array[Double]]), 0.0)
  let empty_info = @core.approximate_minimum_degree_ordering(empty).unwrap()
  assert_eq(empty_info.permutation, [])
  let rectangular = @core.from_dense([[1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], 0.0)
  match @core.approximate_minimum_degree_ordering(rectangular) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for rectangular AMD")
  }
  let zero_columns = @core.from_dense(([[], []] : Array[Array[Double]]), 0.0)
  match @core.approximate_minimum_degree_ordering(zero_columns) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for 2x0 AMD")
  }
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  match @core.approximate_minimum_degree_ordering(malformed) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for malformed AMD")
  }
  let nonfinite = @core.from_dense([[1.0, 0.0 / 0.0], [0.0, 1.0]], 0.0)
  match @core.approximate_minimum_degree_ordering(nonfinite) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite AMD")
  }
}

///|
test "F4-6 experimental_reordering_comparison compares candidates and validates input" {
  let star = @core.from_dense(f4_star_dense(4), 0.0)
  let report = @solvers.experimental_reordering_comparison(star).unwrap()
  assert_eq(report.nodes, 4)
  assert_true(report.experimental)
  assert_true(report.disclaimer.length() > 0)
  assert_eq(report.original_bandwidth, 3)
  assert_eq(report.original_nnz, 10)
  assert_eq(report.candidates.length(), 4)
  let expected_names = [
    "natural", "rcm", "minimum_degree", "approximate_minimum_degree",
  ]
  for index = 0; index < 4; index = index + 1 {
    let candidate = report.candidates[index]
    assert_eq(candidate.name, expected_names[index])
    assert_true(candidate.experimental)
    assert_true(candidate.notes.length() > 0)
    assert_eq(candidate.original_nnz, report.original_nnz)
    assert_eq(candidate.reordered_nnz, report.original_nnz)
    assert_true(f4_is_permutation(candidate.permutation, 4))
    let fill = @solvers.fill_in_analysis(
      star,
      permutation=candidate.permutation,
    ).unwrap()
    assert_eq(candidate.symbolic_factor_nnz, fill.factor_nnz)
    assert_eq(candidate.fill_nnz, fill.fill_nnz)
    let reordered = @core.apply_ordering(star, candidate.permutation)
    assert_eq(candidate.bandwidth, f4_bandwidth(reordered))
  }
  assert_eq(report.candidates[0].symbolic_factor_nnz, 10)
  assert_true(
    report.best_fill == "rcm" ||
    report.best_fill == "minimum_degree" ||
    report.best_fill == "approximate_minimum_degree",
  )
  assert_true(
    report.best_bandwidth == "natural" ||
    report.best_bandwidth == "rcm" ||
    report.best_bandwidth == "minimum_degree" ||
    report.best_bandwidth == "approximate_minimum_degree",
  )

  let path = @core.from_dense(f4_scrambled_path_dense(20), 0.0)
  let path_report = @solvers.experimental_reordering_comparison(path).unwrap()
  assert_true(path_report.original_bandwidth > 5)
  let rcm_candidate = path_report.candidates[1]
  assert_eq(rcm_candidate.name, "rcm")
  assert_true(rcm_candidate.bandwidth < path_report.original_bandwidth)
  assert_true(rcm_candidate.bandwidth <= 2)
  let mut best_bandwidth = path_report.candidates[0].bandwidth
  for candidate in path_report.candidates {
    if candidate.bandwidth < best_bandwidth {
      best_bandwidth = candidate.bandwidth
    }
  }
  let mut best_candidate = path_report.candidates[0]
  let mut best_candidate_found = false
  for candidate in path_report.candidates {
    if candidate.name == path_report.best_bandwidth {
      best_candidate = candidate
      best_candidate_found = true
    }
  }
  assert_true(best_candidate_found)
  assert_eq(best_candidate.bandwidth, best_bandwidth)
  let mut best_fill = path_report.candidates[0].symbolic_factor_nnz
  for candidate in path_report.candidates {
    if candidate.symbolic_factor_nnz < best_fill {
      best_fill = candidate.symbolic_factor_nnz
    }
  }
  let mut best_fill_candidate = path_report.candidates[0]
  let mut best_fill_found = false
  for candidate in path_report.candidates {
    if candidate.name == path_report.best_fill {
      best_fill_candidate = candidate
      best_fill_found = true
    }
  }
  assert_true(best_fill_found)
  assert_eq(best_fill_candidate.symbolic_factor_nnz, best_fill)

  let empty = @core.from_dense(([] : Array[Array[Double]]), 0.0)
  let empty_report = @solvers.experimental_reordering_comparison(empty).unwrap()
  assert_eq(empty_report.nodes, 0)
  assert_eq(empty_report.original_bandwidth, 0)
  assert_eq(empty_report.original_nnz, 0)
  assert_eq(empty_report.best_bandwidth, "natural")
  assert_eq(empty_report.best_fill, "natural")
  for candidate in empty_report.candidates {
    assert_eq(candidate.permutation, [])
    assert_eq(candidate.bandwidth, 0)
    assert_eq(candidate.reordered_nnz, 0)
    assert_eq(candidate.symbolic_factor_nnz, 0)
  }

  let rectangular = @core.from_dense([[1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], 0.0)
  match @solvers.experimental_reordering_comparison(rectangular) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for rectangular reorder comparison")
  }
  let malformed : @core.SparseMatrix[Double] = @core.SparseMatrix::{
    values: [1.0, 2.0],
    col_indices: [0],
    row_ptr: [0, 1, 2],
    cols: 1,
  }
  match @solvers.experimental_reordering_comparison(malformed) {
    Err(@core.SparseError::DimensionMismatch) => ()
    _ => fail("expected DimensionMismatch for malformed reorder comparison")
  }
  let nonfinite = @core.from_dense([[1.0, 0.0 / 0.0], [0.0, 1.0]], 0.0)
  match @solvers.experimental_reordering_comparison(nonfinite) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    _ => fail("expected NumericalBreakdown for non-finite reorder comparison")
  }
}

///|
test "F4-6 experimental_reordering_comparison fixed seed random consistency" {
  let matrix = f4_random_spd(6, 123)
  let report = @solvers.experimental_reordering_comparison(matrix).unwrap()
  assert_eq(report.nodes, 6)
  assert_eq(report.candidates.length(), 4)
  assert_eq(report.original_nnz, matrix.values.length())
  for candidate in report.candidates {
    assert_eq(candidate.permutation.length(), 6)
    let reordered = @core.apply_ordering(matrix, candidate.permutation)
    assert_eq(candidate.reordered_nnz, reordered.values.length())
    assert_eq(candidate.bandwidth, f4_bandwidth(reordered))
    let fill = @solvers.fill_in_analysis(
      matrix,
      permutation=candidate.permutation,
    ).unwrap()
    assert_eq(candidate.symbolic_factor_nnz, fill.factor_nnz)
    assert_eq(candidate.fill_nnz, fill.fill_nnz)
  }
  let repeated = @solvers.experimental_reordering_comparison(matrix).unwrap()
  for index = 0; index < 4; index = index + 1 {
    assert_eq(repeated.candidates[index].name, report.candidates[index].name)
    assert_eq(
      repeated.candidates[index].permutation,
      report.candidates[index].permutation,
    )
    assert_eq(
      repeated.candidates[index].symbolic_factor_nnz,
      report.candidates[index].symbolic_factor_nnz,
    )
  }
}

///|
test "F4 root facade re-exports new diagnostics, eigen, and ordering APIs" {
  let star = @core.from_dense(f4_star_dense(4), 0.0)
  let graph : @root.GraphStructureStats = @root.graph_structure_stats(star).unwrap()
  assert_eq(graph.nodes, 4)
  assert_eq(graph.edges, 10)
  let fill : @root.FillInAnalysis = @root.fill_in_analysis(star).unwrap()
  assert_eq(fill.factor_nnz, 10)
  let health : @root.NumericalHealthReport = @root.numerical_health_report(star).unwrap()
  assert_eq(
    health.positive_definite_status,
    @root.PositiveDefiniteStatus::PositiveDefinite,
  )
  let min_degree : @root.MinimumDegreeOrdering = @root.minimum_degree_ordering(
    star,
  ).unwrap()
  assert_eq(min_degree.permutation, [1, 2, 0, 3])
  let amd : @root.MinimumDegreeOrdering = @root.approximate_minimum_degree_ordering(
    star,
  ).unwrap()
  assert_eq(amd.permutation.length(), 4)
  let pairs : Array[@root.LanczosEigenpair] = @root.lanczos_eigen_selected(
    star,
    1,
    20,
    1.0e-6,
    @root.EigenvalueTarget::LargestAlgebraic,
  ).unwrap()
  assert_eq(pairs.length(), 1)
  let real_matrix = @core.from_dense(
    [[1.5, 0.5, -0.5], [-0.5, 2.5, 0.5], [-1.0, 1.0, 2.0]],
    0.0,
  )
  let ritz = @root.arnoldi_eigen_selected(
    real_matrix,
    1,
    15,
    1.0e-8,
    @root.EigenvalueTarget::LargestAlgebraic,
  ).unwrap()
  assert_eq(ritz.length(), 1)
  let residual = @root.eigenpair_residual_norm(
    star,
    pairs[0].eigenvalue,
    pairs[0].eigenvector,
  ).unwrap()
  assert_true(residual >= 0.0)
  let summary : @root.EigenResidualSummary = @root.summarize_lanczos_residuals(
    pairs,
  )
  assert_true(summary.available)
  let comparison : @root.ReorderingComparisonReport = @root.experimental_reordering_comparison(
    star,
  ).unwrap()
  assert_eq(comparison.candidates.length(), 4)
  let candidate : @root.ReorderingCandidateReport = comparison.candidates[0]
  assert_eq(candidate.name, "natural")
  let ritz_reports : Array[@root.ArnoldiRitzValue] = @root.arnoldi_eigen_selected_with_residuals(
    real_matrix,
    2,
    15,
    1.0e-8,
    @root.EigenvalueTarget::LargestMagnitude,
  ).unwrap()
  let picked : Array[@root.ArnoldiRitzValue] = @root.select_arnoldi_ritz_values(
    ritz_reports,
    1,
    @root.EigenvalueTarget::LargestMagnitude,
  ).unwrap()
  assert_eq(picked.length(), 1)
  let picked_lanczos : Array[@root.LanczosEigenpair] = @root.select_lanczos_eigenpairs(
    pairs,
    1,
    @root.EigenvalueTarget::LargestMagnitude,
  ).unwrap()
  assert_eq(picked_lanczos.length(), 1)
  let arnoldi_summary = @root.summarize_arnoldi_residuals(ritz_reports)
  assert_true(arnoldi_summary.available)
  let options_pairs = @root.lanczos_eigen_selected_with_options(
    star,
    1,
    20,
    1.0e-6,
    @root.EigenvalueTarget::LargestAlgebraic,
    @root.LanczosOptions::default(),
  ).unwrap()
  assert_eq(options_pairs.length(), 1)
}
