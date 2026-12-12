///|
const FACADE_DIRECT_LIMIT : Int32 = 128

///|
const FACADE_GMRES_RESTART : Int32 = 32

///|
/// Configuration shared by the expert solver facade.
pub(all) struct SolverConfig {
  tol : Double
  max_iter : Int32
  verbose : Bool
}

///|
pub fn SolverConfig::default() -> SolverConfig {
  SolverConfig::{ tol: 1.0e-10, max_iter: 200, verbose: false, }
}

///|
pub fn SolverConfig::new(
  tol : Double,
  max_iter : Int32,
  verbose : Bool,
) -> SolverConfig {
  SolverConfig::{ tol, max_iter, verbose, }
}

///|
/// Result returned by the expert solver facade.
pub(all) struct SolverReport {
  solution : Array[Double]
  method_used : String
  iterations : Int32
  residual : Double
  diagnostic_msg : String
}

///|
fn facade_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn facade_validate(
  csr : @core.SparseMatrix[Double],
  b : Array[Double],
  config : SolverConfig,
) -> Result[Int32, @core.SparseError] {
  if config.max_iter <= 0 || !facade_is_finite(config.tol) || config.tol <= 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if csr.row_ptr.length() == 0 ||
    csr.values.length() != csr.col_indices.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }

  let rows = csr.row_ptr.length() - 1
  if b.length() != rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if csr.row_ptr[0] != 0 || csr.row_ptr[rows] != csr.values.length() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  for row = 0; row < rows; row = row + 1 {
    let start = csr.row_ptr[row]
    let end = csr.row_ptr[row + 1]
    if start < 0 || end < start || end > csr.values.length() {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for position = 0; position < csr.values.length(); position = position + 1 {
    let col = csr.col_indices[position]
    if col < 0 || col >= rows || !facade_is_finite(csr.values[position]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for value in b {
    if !facade_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(rows)
}

///|
fn facade_residual_norm(
  csr : @core.SparseMatrix[Double],
  b : Array[Double],
  x : Array[Double],
) -> Double {
  let rows = csr.row_ptr.length() - 1
  let mut squared = 0.0
  for row = 0; row < rows; row = row + 1 {
    let mut product = 0.0
    for position = csr.row_ptr[row]
        position < csr.row_ptr[row + 1]
        position = position + 1 {
      product = product + csr.values[position] * x[csr.col_indices[position]]
    }
    let difference = b[row] - product
    squared = squared + difference * difference
  }
  squared.sqrt()
}

///|
fn facade_pcg_error(message : String) -> @core.SparseError {
  if message.contains("converge") {
    @core.SparseError::NotConverged
  } else {
    @core.SparseError::NumericalBreakdown
  }
}

///|
fn facade_error_label(error : @core.SparseError) -> String {
  match error {
    @core.SparseError::DimensionMismatch =>
      "矩阵与右端向量维度不匹配"
    @core.SparseError::NumericalBreakdown => "数值计算失败"
    @core.SparseError::NotConverged => "迭代求解未收敛"
    @core.SparseError::StructuralSingular => "矩阵结构奇异"
  }
}

///|
fn facade_report(
  csr : @core.SparseMatrix[Double],
  b : Array[Double],
  solution : Array[Double],
  method_used : String,
  iterations : Int32,
  diagnostic_msg : String,
  config : SolverConfig,
) -> SolverReport {
  let residual = facade_residual_norm(csr, b, solution)
  let report = SolverReport::{
    solution,
    method_used,
    iterations,
    residual,
    diagnostic_msg,
  }
  if config.verbose {
    println(
      "[sparse-math] method=\{report.method_used}, iterations=\{report.iterations}, residual=\{report.residual}",
    )
  }
  report
}

///|
/// Solves `A x = b` through a single expert entry point.
///
/// Structurally singular systems are rejected before numerical work starts.
/// Small symmetric positive-definite systems use sparse Cholesky, larger SPD
/// systems use Jacobi PCG, and non-SPD systems use restarted GMRES.
pub fn solve(
  csr : @core.SparseMatrix[Double],
  b : Array[Double],
  config : SolverConfig,
) -> Result[SolverReport, @core.SparseError] {
  let rows = match facade_validate(csr, b, config) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if rows == 0 {
    return Ok(
      facade_report(csr, b, [], "None", 0, "空方程组无需迭代", config),
    )
  }
  if is_structurally_singular(csr) {
    return Err(@core.SparseError::StructuralSingular)
  }

  let symmetric = @algebra.is_symmetric(csr)
  let spd = symmetric && @algebra.is_positive_definite(csr)
  if spd {
    if rows <= FACADE_DIRECT_LIMIT {
      match cholesky_solve(csr, b) {
        Ok(solution) =>
          return Ok(
            facade_report(
              csr, b, solution, "Cholesky", 0, "对称正定矩阵：使用 Cholesky 直接法",
              config,
            ),
          )
        Err(cholesky_error) =>
          match pcg_solve_with_iterations(csr, b, config.tol, config.max_iter) {
            Ok((solution, iterations)) =>
              return Ok(
                facade_report(
                  csr, b, solution, "PCG", iterations, "Cholesky 路径失败，已回退到 Jacobi PCG",
                  config,
                ),
              )
            Err(_) => return Err(cholesky_error)
          }
      }
    }
    match pcg_solve_with_iterations(csr, b, config.tol, config.max_iter) {
      Ok((solution, iterations)) =>
        return Ok(
          facade_report(
            csr, b, solution, "PCG", iterations, "对称正定矩阵：规模超过直接法阈值，使用 Jacobi PCG",
            config,
          ),
        )
      Err(message) => return Err(facade_pcg_error(message))
    }
  }

  let restart = if rows < FACADE_GMRES_RESTART {
    rows
  } else {
    FACADE_GMRES_RESTART
  }
  match
    gmres_solve_with_iterations(csr, b, restart, config.tol, config.max_iter) {
    Ok((solution, iterations)) =>
      Ok(
        facade_report(
          csr, b, solution, "GMRES", iterations, "非对称或非正定矩阵：使用重启 GMRES",
          config,
        ),
      )
    Err(error) => Err(error)
  }
}

///|
/// Convenience entry point that accepts a dense matrix.
///
/// All expected errors are converted into a friendly warning and an all-zero
/// result vector so application code can keep running without exception
/// handling. Callers that need to distinguish failure from a genuine zero
/// solution should use `solve` instead.
pub fn quick_solve(
  dense_a : Array[Array[Double]],
  b : Array[Double],
) -> Array[Double] {
  let csr = @core.from_dense(dense_a, 0.0)
  match solve(csr, b, SolverConfig::default()) {
    Ok(report) => report.solution
    Err(error) => {
      println(
        "[sparse-math] 求解失败：\{facade_error_label(error)}；已返回全 0 向量。",
      )
      Array::make(b.length(), 0.0)
    }
  }
}
