///|
/// Experimental structural comparison record for one reordering candidate.
///
/// All metrics are structural: `bandwidth` is the maximum `|i-j|` over the
/// normalized reordered pattern, `reordered_nnz` is the normalized stored
/// non-zero count after applying the permutation, and `symbolic_factor_nnz` /
/// `fill_nnz` / `fill_ratio` come from the structural-only symbolic Cholesky
/// analysis of the permuted pattern. No numeric factorization or solver
/// convergence claim is made.
pub(all) struct ReorderingCandidateReport {
  name : String
  experimental : Bool
  permutation : Array[Int32]
  bandwidth : Int32
  original_nnz : Int32
  reordered_nnz : Int32
  symbolic_factor_nnz : Int32
  fill_nnz : Int32
  fill_ratio : Double
  notes : String
}

///|
/// Experimental comparison report for natural, RCM, minimum-degree, and
/// approximate minimum-degree ordering candidates.
///
/// This API is explicitly experimental: the candidate set, metric definitions,
/// and tie-breaking may change in future versions. `best_bandwidth` and
/// `best_fill` name the first candidate achieving the minimum bandwidth or
/// minimum symbolic factor nnz respectively.
pub(all) struct ReorderingComparisonReport {
  nodes : Int32
  original_bandwidth : Int32
  original_nnz : Int32
  candidates : Array[ReorderingCandidateReport]
  best_bandwidth : String
  best_fill : String
  experimental : Bool
  disclaimer : String
}

///|
fn reordering_bandwidth(matrix : @core.SparseMatrix[Double]) -> Int32 {
  let rows = matrix.row_ptr.length() - 1
  let mut bandwidth = 0
  for row = 0; row < rows; row = row + 1 {
    for position = matrix.row_ptr[row]
        position < matrix.row_ptr[row + 1]
        position = position + 1 {
      if matrix.values[position] == 0.0 {
        continue
      }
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
fn reordering_validate(
  csr : @core.SparseMatrix[Double],
) -> Result[Int32, @core.SparseError] {
  if !@core.csr_structure_valid(csr) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let n = csr.row_ptr.length() - 1
  if csr.cols != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in csr.values {
    if value.is_nan() || value.is_inf() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(n)
}

///|
fn reordering_candidate(
  csr : @core.SparseMatrix[Double],
  name : String,
  permutation : Array[Int32],
  original_nnz : Int32,
  notes : String,
) -> Result[ReorderingCandidateReport, @core.SparseError] {
  let n = csr.row_ptr.length() - 1
  let reordered = @core.apply_ordering(csr, permutation)
  if reordered.row_ptr.length() != n + 1 || reordered.cols != n {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let bandwidth = reordering_bandwidth(reordered)
  let reordered_nnz = reordered.values.length()
  let fill = match fill_in_analysis(csr, permutation~) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(ReorderingCandidateReport::{
    name,
    experimental: true,
    permutation,
    bandwidth,
    original_nnz,
    reordered_nnz,
    symbolic_factor_nnz: fill.factor_nnz,
    fill_nnz: fill.fill_nnz,
    fill_ratio: fill.fill_ratio,
    notes,
  })
}

///|
/// Experimental comparison of structural reordering candidates beyond RCM.
///
/// Candidates are `"natural"`, `"rcm"`, `"minimum_degree"`, and
/// `"approximate_minimum_degree"`. Each is scored by bandwidth, normalized
/// nnz, and symbolic Cholesky pre-solve structure (`symbolic_factor_nnz`,
/// `fill_nnz`, `fill_ratio`). The API is marked experimental in its name and
/// in every report (`experimental = true`) and makes no claim about solver
/// convergence or numerical accuracy.
///
/// Malformed or rectangular input returns `Err(DimensionMismatch)` and
/// non-finite values return `Err(NumericalBreakdown)`. The empty `0x0` matrix
/// yields empty permutations, zero metrics, and `"natural"` as the first
/// tied best candidate.
pub fn experimental_reordering_comparison(
  csr : @core.SparseMatrix[Double],
) -> Result[ReorderingComparisonReport, @core.SparseError] {
  let n = match reordering_validate(csr) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let identity = Array::make(n, 0)
  for index = 0; index < n; index = index + 1 {
    identity[index] = index
  }
  let natural_matrix = @core.apply_ordering(csr, identity)
  let original_bandwidth = reordering_bandwidth(natural_matrix)
  let original_nnz = natural_matrix.values.length()

  let rcm_permission = @core.rcm_ordering(csr)
  let minimum_degree = match @core.minimum_degree_ordering(csr) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let approximate_minimum_degree = match
    @core.approximate_minimum_degree_ordering(csr) {
    Ok(value) => value
    Err(error) => return Err(error)
  }

  let candidates : Array[ReorderingCandidateReport] = []
  let natural_candidate = match
    reordering_candidate(
      csr, "natural", identity, original_nnz, "Baseline natural ordering (identity).",
    ) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  candidates.push(natural_candidate)
  let rcm_candidate = match
    reordering_candidate(
      csr, "rcm", rcm_permission, original_nnz, "Reverse Cuthill-McKee ordering (core.rcm_ordering).",
    ) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  candidates.push(rcm_candidate)
  let minimum_candidate = match
    reordering_candidate(
      csr,
      "minimum_degree",
      minimum_degree.permutation,
      original_nnz,
      "Deterministic greedy minimum-degree ordering (experimental candidate).",
    ) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  candidates.push(minimum_candidate)
  let approximate_candidate = match
    reordering_candidate(
      csr,
      "approximate_minimum_degree",
      approximate_minimum_degree.permutation,
      original_nnz,
      "Quotient-graph approximate minimum-degree (AMD-style) ordering (experimental).",
    ) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  candidates.push(approximate_candidate)

  let mut best_bandwidth_name = candidates[0].name
  let mut best_bandwidth_value = candidates[0].bandwidth
  let mut best_fill_name = candidates[0].name
  let mut best_fill_value = candidates[0].symbolic_factor_nnz
  for candidate in candidates {
    if candidate.bandwidth < best_bandwidth_value {
      best_bandwidth_value = candidate.bandwidth
      best_bandwidth_name = candidate.name
    }
    if candidate.symbolic_factor_nnz < best_fill_value {
      best_fill_value = candidate.symbolic_factor_nnz
      best_fill_name = candidate.name
    }
  }

  Ok(ReorderingComparisonReport::{
    nodes: n,
    original_bandwidth,
    original_nnz,
    candidates,
    best_bandwidth: best_bandwidth_name,
    best_fill: best_fill_name,
    experimental: true,
    disclaimer: "Experimental structural comparison only: metrics cover normalized nnz, bandwidth, and symbolic Cholesky fill; they do not guarantee solver convergence or numerical accuracy.",
  })
}
