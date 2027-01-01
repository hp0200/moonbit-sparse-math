///|
/// Structural fill-in analysis based on the symbolic Cholesky factor.
///
/// This is a structural-only report: no numeric factorization is performed.
/// `original_nnz` counts stored non-zero entries of the input matrix,
/// `original_lower_nnz` counts unique lower-triangle (including diagonal)
/// structural entries of the (possibly permuted) input pattern,
/// `factor_nnz` is the number of stored entries of the symbolic lower factor
/// (including its diagonal), `fill_nnz` is the excess over the input lower
/// pattern, and `fill_ratio` is `fill_nnz / original_lower_nnz` (or `0.0` when
/// the input lower pattern is empty). `factor_to_matrix_ratio` is
/// `factor_nnz / original_nnz` (or `0.0` when `original_nnz == 0`).
pub(all) struct FillInAnalysis {
  n : Int32
  ordered : Bool
  permutation : Array[Int32]
  original_nnz : Int32
  original_lower_nnz : Int32
  factor_nnz : Int32
  fill_nnz : Int32
  fill_ratio : Double
  factor_to_matrix_ratio : Double
}

///|
fn fill_analysis_count_unique_pairs(pairs : Array[(Int32, Int32)]) -> Int32 {
  pairs.sort_by((left, right) => {
    if left.0 != right.0 {
      left.0.compare(right.0)
    } else {
      left.1.compare(right.1)
    }
  })
  let mut count = 0
  let mut previous_first : Int32 = -1
  let mut previous_second : Int32 = -1
  for pair in pairs {
    if pair.0 != previous_first || pair.1 != previous_second {
      count = count + 1
      previous_first = pair.0
      previous_second = pair.1
    }
  }
  count
}

///|
fn fill_analysis_input_lower_nnz(matrix : @core.SparseMatrix[Double]) -> Int32 {
  let n = matrix.row_ptr.length() - 1
  let pairs : Array[(Int32, Int32)] = []
  for row = 0; row < n; row = row + 1 {
    for position = matrix.row_ptr[row]
        position < matrix.row_ptr[row + 1]
        position = position + 1 {
      if matrix.values[position] == 0.0 {
        continue
      }
      let col = matrix.col_indices[position]
      let high = if row >= col { row } else { col }
      let low = if row <= col { row } else { col }
      pairs.push((high, low))
    }
  }
  fill_analysis_count_unique_pairs(pairs)
}

///|
/// Computes structural Cholesky fill-in statistics without numeric
/// factorization.
///
/// Options match `symbolic_cholesky`: natural ordering by default,
/// deterministic minimum-degree ordering with `ordered = true`, or an explicit
/// `permutation` (`permutation[new_index] = old_index`) that takes precedence
/// over `ordered`. Malformed, rectangular, explicit-cols-mismatched, or
/// invalid-permutation input returns the corresponding `SparseError`
/// (`DimensionMismatch` / `NumericalBreakdown` where applicable).
/// Non-finite values are rejected with `Err(NumericalBreakdown)`.
pub fn fill_in_analysis(
  a : @core.SparseMatrix[Double],
  ordered~ : Bool = false,
  permutation~ : Array[Int32] = [],
) -> Result[FillInAnalysis, @core.SparseError] {
  let n = match symbolic_matrix_size(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let mut actual_permutation : Array[Int32] = Array::make(n, 0)
  for index = 0; index < n; index = index + 1 {
    actual_permutation[index] = index
  }
  let pattern : @core.SparseMatrix[Double] = if ordered ||
    permutation.length() > 0 {
    let system = match cholesky_ordered_system(a, ordered, permutation) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if permutation.length() > 0 {
      actual_permutation = permutation.copy()
    } else {
      let info = match cholesky_ordering(a) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      actual_permutation = info.permutation
    }
    let permuted = system.0
    let factor_pattern = system.1
    let original_nnz = fill_analysis_count_stored_nonzeros(a)
    let original_lower_nnz = fill_analysis_input_lower_nnz(permuted)
    let factor_nnz = factor_pattern.values.length()
    let fill_nnz = if factor_nnz > original_lower_nnz {
      factor_nnz - original_lower_nnz
    } else {
      0
    }
    let fill_ratio = if original_lower_nnz > 0 {
      fill_nnz.to_double() / original_lower_nnz.to_double()
    } else {
      0.0
    }
    let factor_to_matrix_ratio = if original_nnz > 0 {
      factor_nnz.to_double() / original_nnz.to_double()
    } else {
      0.0
    }
    return Ok(FillInAnalysis::{
      n,
      ordered: ordered && permutation.length() == 0,
      permutation: actual_permutation,
      original_nnz,
      original_lower_nnz,
      factor_nnz,
      fill_nnz,
      fill_ratio,
      factor_to_matrix_ratio,
    })
  } else {
    let factor_pattern = match symbolic_cholesky_natural(a) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    factor_pattern
  }

  let original_nnz = fill_analysis_count_stored_nonzeros(a)
  let original_lower_nnz = fill_analysis_input_lower_nnz(a)
  let factor_nnz = pattern.values.length()
  let fill_nnz = if factor_nnz > original_lower_nnz {
    factor_nnz - original_lower_nnz
  } else {
    0
  }
  let fill_ratio = if original_lower_nnz > 0 {
    fill_nnz.to_double() / original_lower_nnz.to_double()
  } else {
    0.0
  }
  let factor_to_matrix_ratio = if original_nnz > 0 {
    factor_nnz.to_double() / original_nnz.to_double()
  } else {
    0.0
  }
  Ok(FillInAnalysis::{
    n,
    ordered: false,
    permutation: actual_permutation,
    original_nnz,
    original_lower_nnz,
    factor_nnz,
    fill_nnz,
    fill_ratio,
    factor_to_matrix_ratio,
  })
}

///|
fn fill_analysis_count_stored_nonzeros(
  matrix : @core.SparseMatrix[Double],
) -> Int32 {
  let mut count = 0
  for value in matrix.values {
    if value != 0.0 {
      count = count + 1
    }
  }
  count
}
