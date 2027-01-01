///|
/// Configuration for power-iteration PageRank.
///
/// `damping` must satisfy `0 < damping < 1`, `tolerance` must be finite and
/// positive, and `max_iterations` must be positive. The default configuration
/// uses damping `0.85`, tolerance `1e-10`, and 200 iterations.
pub(all) struct PageRankOptions {
  damping : Double
  tolerance : Double
  max_iterations : Int32
}

///|
pub fn PageRankOptions::default() -> PageRankOptions {
  PageRankOptions::{ damping: 0.85, tolerance: 1.0e-10, max_iterations: 200, }
}

///|
pub fn PageRankOptions::new(
  damping : Double,
  tolerance : Double,
  max_iterations : Int32,
) -> PageRankOptions {
  PageRankOptions::{ damping, tolerance, max_iterations, }
}

///|
/// Result report for PageRank power iteration.
///
/// `ranks` is the final L1-normalized PageRank vector (or `[]` on validation
/// failure), `iterations` is the number of completed power iterations,
/// `residual_history[k]` is the L1 norm `||r_{k+1} - r_k||_1` after iteration
/// `k+1`, and `converged` is true exactly when the latest residual is at most
/// `PageRankOptions.tolerance`. On success `failure_reason = "converged"` and
/// `error = None`; validation errors use the existing `SparseError` names and
/// non-convergence reports `"not_converged"` with `Some(NotConverged)`.
pub(all) struct PageRankReport {
  ranks : Array[Double]
  iterations : Int32
  converged : Bool
  failure_reason : String
  error : @core.SparseError?
  damping : Double
  final_residual_norm : Double
  residual_history : Array[Double]
}

///|
fn pagerank_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn pagerank_error_reason(error : @core.SparseError) -> String {
  match error {
    @core.SparseError::DimensionMismatch => "dimension_mismatch"
    @core.SparseError::NumericalBreakdown => "numerical_breakdown"
    @core.SparseError::NotConverged => "not_converged"
    @core.SparseError::StructuralSingular => "structural_singular"
  }
}

///|
fn pagerank_report_error(
  damping : Double,
  error : @core.SparseError,
) -> PageRankReport {
  PageRankReport::{
    ranks: [],
    iterations: 0,
    converged: false,
    failure_reason: pagerank_error_reason(error),
    error: Some(error),
    damping,
    final_residual_norm: 0.0,
    residual_history: [],
  }
}

///|
/// Applies one power-iteration step to a column-normalized transition matrix.
///
/// Input CSR convention: `graph[i, j]` is the nonnegative transition weight
/// from node `j` to node `i`. Columns with positive weight are normalized by
/// their column sum; columns with zero sum are dangling nodes, and their rank
/// mass is distributed uniformly across all `n` nodes.
fn pagerank_step(
  normalized : @core.SparseMatrix[Double],
  dangling : Array[Bool],
  n : Int32,
  rank : Array[Double],
  damping : Double,
) -> Result[Array[Double], @core.SparseError] {
  let scores = match @core.spmv(normalized, rank) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let mut dangling_mass = 0.0
  for node = 0; node < n; node = node + 1 {
    if dangling[node] {
      dangling_mass = dangling_mass + rank[node]
    }
  }
  if !pagerank_is_finite(dangling_mass) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let node_count = n.to_double()
  let teleport = (1.0 - damping) / node_count
  let dangling_share = damping * dangling_mass / node_count
  let next = Array::make(n, 0.0)
  for node = 0; node < n; node = node + 1 {
    let value = teleport + damping * scores[node] + dangling_share
    if !pagerank_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    next[node] = value
  }
  Ok(next)
}

///|
fn pagerank_l1_difference(
  first : Array[Double],
  second : Array[Double],
) -> Result[Double, @core.SparseError] {
  let mut difference = 0.0
  for index = 0; index < first.length(); index = index + 1 {
    difference = difference + (first[index] - second[index]).abs()
  }
  if !pagerank_is_finite(difference) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(difference)
}

///|
/// Validates and normalizes a PageRank transition graph.
///
/// Returns the normalized CSR transition matrix (same sparsity pattern as the
/// input, with column sums equal to one for non-dangling columns and zero for
/// dangling columns) together with the dangling-node mask.
fn pagerank_prepare_graph(
  graph : @core.SparseMatrix[Double],
) -> Result[(@core.SparseMatrix[Double], Array[Bool], Int32), @core.SparseError] {
  if !@core.csr_structure_valid(graph) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let rows = graph.row_ptr.length() - 1
  if graph.cols != rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for value in graph.values {
    if !pagerank_is_finite(value) || value < 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  let column_sums = Array::make(graph.cols, 0.0)
  for row = 0; row < rows; row = row + 1 {
    for position = graph.row_ptr[row]
        position < graph.row_ptr[row + 1]
        position = position + 1 {
      let column = graph.col_indices[position]
      let value = graph.values[position]
      if value != 0.0 {
        column_sums[column] = column_sums[column] + value
        if !pagerank_is_finite(column_sums[column]) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
      }
    }
  }
  let dangling = Array::make(rows, false)
  for column = 0; column < rows; column = column + 1 {
    if column_sums[column] == 0.0 {
      dangling[column] = true
    }
  }
  let normalized_values = graph.values.copy()
  for row = 0; row < rows; row = row + 1 {
    for position = graph.row_ptr[row]
        position < graph.row_ptr[row + 1]
        position = position + 1 {
      let column = graph.col_indices[position]
      let sum = column_sums[column]
      let value = if sum > 0.0 { graph.values[position] / sum } else { 0.0 }
      if !pagerank_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      normalized_values[position] = value
    }
  }
  let normalized = @core.SparseMatrix::{
    values: normalized_values,
    col_indices: graph.col_indices,
    row_ptr: graph.row_ptr,
    cols: graph.cols,
  }
  Ok((normalized, dangling, rows))
}

///|
fn pagerank_prepare_initial(
  n : Int32,
  initial : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  if n == 0 {
    if initial.length() != 0 {
      return Err(@core.SparseError::DimensionMismatch)
    }
    return Ok([])
  }
  if initial.length() == 0 {
    return Ok(Array::make(n, 1.0 / n.to_double()))
  }
  if initial.length() != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let mut total = 0.0
  for value in initial {
    if !pagerank_is_finite(value) || value < 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    total = total + value
  }
  if !pagerank_is_finite(total) || total <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let rank = Array::make(n, 0.0)
  for index = 0; index < n; index = index + 1 {
    rank[index] = initial[index] / total
  }
  Ok(rank)
}

///|
/// Checked PageRank entry point returning the full diagnostic report.
///
/// The input is a square CSR transition graph using the column convention
/// `graph[i, j]` = weight of transition from node `j` to node `i` (weights
/// are normalized by their column sums). An empty `initial` vector selects
/// the uniform initial distribution; otherwise `initial` must have length
/// `n`, finite nonnegative entries, and a positive sum, and is normalized to
/// L1 norm one. Dangling columns (zero total weight) distribute their rank
/// mass uniformly to all nodes. Residuals are the L1 successive-iterate
/// differences `||r_{k+1} - r_k||_1`; convergence is `residual <= tolerance`.
///
/// Validation errors return `Err` (`DimensionMismatch` for malformed CSR,
/// non-square graphs, or mismatched initial-vector length;
/// `NumericalBreakdown` for negative/non-finite weights, invalid damping or
/// tolerance, invalid iteration budgets, or invalid initial vectors).
/// Completed runs return `Ok` reports; a run that exhausts `max_iterations`
/// without meeting tolerance has `converged = false`,
/// `failure_reason = "not_converged"`, and `error = Some(NotConverged)`.
pub fn pagerank_checked(
  graph : @core.SparseMatrix[Double],
  initial : Array[Double],
  options : PageRankOptions,
) -> Result[PageRankReport, @core.SparseError] {
  if !pagerank_is_finite(options.damping) ||
    options.damping <= 0.0 ||
    options.damping >= 1.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if !pagerank_is_finite(options.tolerance) || options.tolerance <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if options.max_iterations <= 0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let (normalized, dangling, n) = match pagerank_prepare_graph(graph) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let mut rank = match pagerank_prepare_initial(n, initial) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if n == 0 {
    return Ok(PageRankReport::{
      ranks: [],
      iterations: 0,
      converged: true,
      failure_reason: "converged",
      error: None,
      damping: options.damping,
      final_residual_norm: 0.0,
      residual_history: [0.0],
    })
  }
  let history : Array[Double] = []
  let mut final_residual = 0.0
  let mut converged = false
  let mut completed = 0
  for iteration = 1
      iteration <= options.max_iterations
      iteration = iteration + 1 {
    let next = match
      pagerank_step(normalized, dangling, n, rank, options.damping) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let residual = match pagerank_l1_difference(next, rank) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    rank = next
    history.push(residual)
    final_residual = residual
    completed = iteration
    if residual <= options.tolerance {
      converged = true
      break
    }
  }
  let error = if converged {
    None
  } else {
    Some(@core.SparseError::NotConverged)
  }
  Ok(PageRankReport::{
    ranks: rank,
    iterations: completed,
    converged,
    failure_reason: if converged {
      "converged"
    } else {
      "not_converged"
    },
    error,
    damping: options.damping,
    final_residual_norm: final_residual,
    residual_history: history,
  })
}

///|
/// PageRank with an explicit initial vector using a checked `Result` API.
///
/// Returns the full `PageRankReport` on a completed run (including an honest
/// `converged = false` report on non-convergence). Validation errors return
/// `Err(SparseError)`. See `pagerank_checked` for the graph convention and
/// residual definition.
pub fn pagerank_with_initial(
  graph : @core.SparseMatrix[Double],
  initial : Array[Double],
  damping : Double,
  tol : Double,
  max_iter : Int32,
) -> Result[PageRankReport, @core.SparseError] {
  pagerank_checked(graph, initial, PageRankOptions::{
    damping,
    tolerance: tol,
    max_iterations: max_iter,
  })
}

///|
/// Computes PageRank with the uniform initial distribution.
///
/// Returns `Ok(ranks)` on convergence, validation `Err` on malformed/invalid
/// inputs, and `Err(NotConverged)` if the iteration budget is exhausted.
pub fn pagerank(
  graph : @core.SparseMatrix[Double],
  damping : Double,
  tol : Double,
  max_iter : Int32,
) -> Result[Array[Double], @core.SparseError] {
  let report = match
    pagerank_checked(graph, [], PageRankOptions::{
      damping,
      tolerance: tol,
      max_iterations: max_iter,
    }) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if !report.converged {
    return Err(@core.SparseError::NotConverged)
  }
  Ok(report.ranks)
}

///|
/// PageRank diagnostic entry point that never raises.
///
/// Validation errors and non-convergence are encoded in the returned
/// `PageRankReport` (`error = Some(...)`, `converged = false`, and the
/// corresponding `failure_reason`). See `pagerank_checked` for graph and
/// residual semantics.
pub fn pagerank_with_report(
  graph : @core.SparseMatrix[Double],
  initial : Array[Double],
  options : PageRankOptions,
) -> PageRankReport {
  match pagerank_checked(graph, initial, options) {
    Ok(report) => report
    Err(error) => pagerank_report_error(options.damping, error)
  }
}
