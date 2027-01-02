///|
/// A3 direct solver symbolic/numeric separation and reuse engine. Caches
/// symbolic structural plans (with `SymbolicPlan` hit accounting for
/// Cholesky/LU/preconditioner), numeric factors, multiple RHS solves and
/// shift-invert factorizations.

///|
pub(all) struct DirectFactorInfo {
  symbolic_cache_hit : Bool
  factor_cache_hit : Bool
  factor_nnz : Int32
}

///|
pub(all) struct DirectSolverCacheStats {
  cholesky_factor_entries : Int32
  cholesky_factor_hits : Int64
  cholesky_factor_misses : Int64
  lu_symbolic_entries : Int32
  lu_symbolic_hits : Int64
  lu_symbolic_misses : Int64
  lu_factor_entries : Int32
  lu_factor_hits : Int64
  lu_factor_misses : Int64
  ldlt_symbolic_entries : Int32
  ldlt_symbolic_hits : Int64
  ldlt_symbolic_misses : Int64
  ldlt_factor_entries : Int32
  ldlt_factor_hits : Int64
  ldlt_factor_misses : Int64
  shift_factor_entries : Int32
  shift_factor_hits : Int64
  shift_factor_misses : Int64
  rhs_solves : Int64
}

///|
pub(all) enum DirectShiftFactor {
  ShiftLU(@solvers.SparseLUFactors)
  ShiftCholesky(@core.SparseMatrix[Double])
  ShiftLDLT(@solvers.LDLTFactors)
}

///|
pub struct DirectSolverEngine {
  workspace : Workspace
  symbolic_plan : SymbolicPlan
  cholesky_factors : Map[String, @core.SparseMatrix[Double]]
  lu_symbolic_plans : Map[String, @solvers.SparseLUSymbolicPlan]
  lu_factors : Map[String, @solvers.SparseLUFactors]
  ldlt_symbolic_plans : Map[String, @solvers.LDLTSymbolicPlan]
  ldlt_factors : Map[String, @solvers.LDLTFactors]
  shift_factors : Map[String, DirectShiftFactor]
  mut cholesky_hits : Int64
  mut cholesky_misses : Int64
  mut lu_symbolic_hits : Int64
  mut lu_symbolic_misses : Int64
  mut lu_factor_hits : Int64
  mut lu_factor_misses : Int64
  mut ldlt_symbolic_hits : Int64
  mut ldlt_symbolic_misses : Int64
  mut ldlt_factor_hits : Int64
  mut ldlt_factor_misses : Int64
  mut shift_factor_hits : Int64
  mut shift_factor_misses : Int64
  mut rhs_solves : Int64
}

///|
pub fn DirectSolverEngine::with_shared(
  workspace : Workspace,
  symbolic_plan : SymbolicPlan,
) -> DirectSolverEngine {
  DirectSolverEngine::{
    workspace,
    symbolic_plan,
    cholesky_factors: Map([]),
    lu_symbolic_plans: Map([]),
    lu_factors: Map([]),
    ldlt_symbolic_plans: Map([]),
    ldlt_factors: Map([]),
    shift_factors: Map([]),
    cholesky_hits: 0L,
    cholesky_misses: 0L,
    lu_symbolic_hits: 0L,
    lu_symbolic_misses: 0L,
    lu_factor_hits: 0L,
    lu_factor_misses: 0L,
    ldlt_symbolic_hits: 0L,
    ldlt_symbolic_misses: 0L,
    ldlt_factor_hits: 0L,
    ldlt_factor_misses: 0L,
    shift_factor_hits: 0L,
    shift_factor_misses: 0L,
    rhs_solves: 0L,
  }
}

///|
pub fn DirectSolverEngine::new() -> DirectSolverEngine {
  DirectSolverEngine::with_shared(Workspace::new(), SymbolicPlan::new())
}

///|
pub fn DirectSolverEngine::default() -> DirectSolverEngine {
  DirectSolverEngine::new()
}

///|
pub fn DirectSolverEngine::workspace(self : DirectSolverEngine) -> Workspace {
  self.workspace
}

///|
pub fn DirectSolverEngine::symbolic_plan(
  self : DirectSolverEngine,
) -> SymbolicPlan {
  self.symbolic_plan
}

///|
/// Clears factor/plan caches but keeps the `SymbolicPlan` cache and its
/// hit/miss statistics, allowing symbolic reuse to be measured explicitly.
pub fn DirectSolverEngine::clear_factor_caches(
  self : DirectSolverEngine,
) -> Unit {
  self.cholesky_factors.clear()
  self.lu_symbolic_plans.clear()
  self.lu_factors.clear()
  self.ldlt_symbolic_plans.clear()
  self.ldlt_factors.clear()
  self.shift_factors.clear()
}

///|
/// Clears both factor caches and the underlying SymbolicPlan.
pub fn DirectSolverEngine::clear_caches(self : DirectSolverEngine) -> Unit {
  self.clear_factor_caches()
  self.symbolic_plan.clear()
}

///|
pub fn DirectSolverEngine::stats(
  self : DirectSolverEngine,
) -> DirectSolverCacheStats {
  DirectSolverCacheStats::{
    cholesky_factor_entries: self.cholesky_factors.length(),
    cholesky_factor_hits: self.cholesky_hits,
    cholesky_factor_misses: self.cholesky_misses,
    lu_symbolic_entries: self.lu_symbolic_plans.length(),
    lu_symbolic_hits: self.lu_symbolic_hits,
    lu_symbolic_misses: self.lu_symbolic_misses,
    lu_factor_entries: self.lu_factors.length(),
    lu_factor_hits: self.lu_factor_hits,
    lu_factor_misses: self.lu_factor_misses,
    ldlt_symbolic_entries: self.ldlt_symbolic_plans.length(),
    ldlt_symbolic_hits: self.ldlt_symbolic_hits,
    ldlt_symbolic_misses: self.ldlt_symbolic_misses,
    ldlt_factor_entries: self.ldlt_factors.length(),
    ldlt_factor_hits: self.ldlt_factor_hits,
    ldlt_factor_misses: self.ldlt_factor_misses,
    shift_factor_entries: self.shift_factors.length(),
    shift_factor_hits: self.shift_factor_hits,
    shift_factor_misses: self.shift_factor_misses,
    rhs_solves: self.rhs_solves,
  }
}

///|
fn direct_cholesky_key(
  a : @core.SparseMatrix[Double],
  ordered : Bool,
) -> String {
  let rows = a.row_ptr.length() - 1
  "direct.chol:\{ordered}:\{rows}x\{a.cols}:\{a.values.length()}:\{hero_csr_content_fingerprint(a)}"
}

///|
/// Symbolic Cholesky phase: computes or reuses the cached factor pattern from
/// `SymbolicPlan` without numeric factorization.
pub fn DirectSolverEngine::cholesky_symbolic(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
  ordered~ : Bool = false,
) -> Result[CholeskySymbolicPlan, @core.SparseError] {
  self.symbolic_plan.cholesky_pattern(a, ordered~)
}

///|
fn direct_cholesky_ensure(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
  ordered : Bool,
) -> Result[(@core.SparseMatrix[Double], DirectFactorInfo), @core.SparseError] {
  let key = direct_cholesky_key(a, ordered)
  match self.cholesky_factors.get(key) {
    Some(factor) => {
      self.cholesky_hits = self.cholesky_hits + 1L
      return Ok(
        (
          factor,
          DirectFactorInfo::{
            symbolic_cache_hit: false,
            factor_cache_hit: true,
            factor_nnz: factor.col_indices.length(),
          },
        ),
      )
    }
    None => ()
  }
  self.cholesky_misses = self.cholesky_misses + 1L
  let before = self.symbolic_plan.stats()
  let factor = if ordered {
    let _ = match self.symbolic_plan.cholesky_pattern(a, ordered=true) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    match @solvers.numeric_cholesky(a, ordered=true) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
  } else {
    let plan = match self.symbolic_plan.cholesky_pattern(a) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let n = a.row_ptr.length() - 1
    if plan.n != n ||
      plan.row_ptr.length() != n + 1 ||
      plan.col_indices.length() != plan.factor_nnz {
      return Err(@core.SparseError::DimensionMismatch)
    }
    let pattern = @core.SparseMatrix::{
      values: Array::make(plan.factor_nnz, 0.0),
      col_indices: plan.col_indices,
      row_ptr: plan.row_ptr,
      cols: n,
    }
    match @solvers.numeric_cholesky_with_pattern(a, pattern) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
  }
  let after = self.symbolic_plan.stats()
  let symbolic_hit = after.hits > before.hits
  self.cholesky_factors.set(key, factor)
  Ok(
    (
      factor,
      DirectFactorInfo::{
        symbolic_cache_hit: symbolic_hit,
        factor_cache_hit: false,
        factor_nnz: factor.col_indices.length(),
      },
    ),
  )
}

///|
/// Numeric Cholesky phase reusing the cached symbolic pattern from
/// `SymbolicPlan`, and caching the resulting factor for repeated solves.
pub fn DirectSolverEngine::cholesky_numeric(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
  ordered~ : Bool = false,
) -> Result[DirectFactorInfo, @core.SparseError] {
  let (_, info) = match direct_cholesky_ensure(self, a, ordered) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(info)
}

///|
pub fn DirectSolverEngine::cholesky_solve(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  ordered~ : Bool = false,
) -> Result[Array[Double], @core.SparseError] {
  let (factor, _) = match direct_cholesky_ensure(self, a, ordered) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let solution = match @solvers.cholesky_solve_with_factor(factor, b) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  self.rhs_solves = self.rhs_solves + 1L
  Ok(solution)
}

///|
pub fn DirectSolverEngine::cholesky_solve_many(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
  rhs : Array[Array[Double]],
  ordered~ : Bool = false,
) -> Result[Array[Array[Double]], @core.SparseError] {
  let (factor, _) = match direct_cholesky_ensure(self, a, ordered) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let solutions : Array[Array[Double]] = []
  for column in rhs {
    let solution = match @solvers.cholesky_solve_with_factor(factor, column) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    self.rhs_solves = self.rhs_solves + 1L
    solutions.push(solution)
  }
  Ok(solutions)
}

///|
fn direct_lu_symbolic_key(a : @core.SparseMatrix[Double]) -> String {
  let rows = a.row_ptr.length() - 1
  "direct.lu.sym:\{rows}x\{a.cols}:\{runtime_matrix_structural_fingerprint(a)}"
}

///|
fn direct_lu_factor_key(a : @core.SparseMatrix[Double]) -> String {
  let rows = a.row_ptr.length() - 1
  "direct.lu.factor:\{rows}x\{a.cols}:\{a.values.length()}:\{hero_csr_content_fingerprint(a)}"
}

///|
/// Symbolic sparse LU phase: caches the CSC symbolic plan and records a
/// structural hit/miss in `SymbolicPlan::lu_pattern`.
pub fn DirectSolverEngine::lu_symbolic(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
) -> Result[@solvers.SparseLUSymbolicPlan, @core.SparseError] {
  let key = direct_lu_symbolic_key(a)
  match self.lu_symbolic_plans.get(key) {
    Some(plan) => {
      self.lu_symbolic_hits = self.lu_symbolic_hits + 1L
      let _ = match self.symbolic_plan.lu_pattern(a) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      return Ok(plan)
    }
    None => ()
  }
  self.lu_symbolic_misses = self.lu_symbolic_misses + 1L
  let _ = match self.symbolic_plan.lu_pattern(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let plan = match @solvers.sparse_lu_symbolic(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  self.lu_symbolic_plans.set(key, plan)
  Ok(plan)
}

///|
/// Numeric sparse LU phase using the cached symbolic plan. Repeated
/// factorizations of the same values hit the numeric factor cache; updated
/// values with the same pattern reuse the symbolic plan.
pub fn DirectSolverEngine::lu_factor(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
) -> Result[DirectFactorInfo, @core.SparseError] {
  let factor_key = direct_lu_factor_key(a)
  match self.lu_factors.get(factor_key) {
    Some(factor) => {
      self.lu_factor_hits = self.lu_factor_hits + 1L
      return Ok(DirectFactorInfo::{
        symbolic_cache_hit: false,
        factor_cache_hit: true,
        factor_nnz: factor.lower_nnz() + factor.upper_nnz(),
      })
    }
    None => ()
  }
  self.lu_factor_misses = self.lu_factor_misses + 1L
  let sym_before = self.lu_symbolic_hits
  let plan = match self.lu_symbolic(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let symbolic_hit = self.lu_symbolic_hits > sym_before
  let factor = match @solvers.sparse_lu_numeric(a, plan) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  self.lu_factors.set(factor_key, factor)
  Ok(DirectFactorInfo::{
    symbolic_cache_hit: symbolic_hit,
    factor_cache_hit: false,
    factor_nnz: factor.lower_nnz() + factor.upper_nnz(),
  })
}

///|
pub fn DirectSolverEngine::lu_solve(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  match self.lu_factor(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let factor = match self.lu_factors.get(direct_lu_factor_key(a)) {
    Some(value) => value
    None => return Err(@core.SparseError::NumericalBreakdown)
  }
  let solution = match factor.solve(b) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  self.rhs_solves = self.rhs_solves + 1L
  Ok(solution)
}

///|
pub fn DirectSolverEngine::lu_solve_many(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
  rhs : Array[Array[Double]],
) -> Result[Array[Array[Double]], @core.SparseError] {
  match self.lu_factor(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let factor = match self.lu_factors.get(direct_lu_factor_key(a)) {
    Some(value) => value
    None => return Err(@core.SparseError::NumericalBreakdown)
  }
  let solutions : Array[Array[Double]] = []
  for column in rhs {
    let solution = match factor.solve(column) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    self.rhs_solves = self.rhs_solves + 1L
    solutions.push(solution)
  }
  Ok(solutions)
}

///|
fn direct_ldlt_symbolic_key(a : @core.SparseMatrix[Double]) -> String {
  let rows = a.row_ptr.length() - 1
  "direct.ldlt.sym:\{rows}x\{a.cols}:\{runtime_matrix_structural_fingerprint(a)}"
}

///|
fn direct_ldlt_factor_key(a : @core.SparseMatrix[Double]) -> String {
  let rows = a.row_ptr.length() - 1
  "direct.ldlt.factor:\{rows}x\{a.cols}:\{a.values.length()}:\{hero_csr_content_fingerprint(a)}"
}

///|
pub fn DirectSolverEngine::ldlt_symbolic(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
) -> Result[@solvers.LDLTSymbolicPlan, @core.SparseError] {
  let key = direct_ldlt_symbolic_key(a)
  match self.ldlt_symbolic_plans.get(key) {
    Some(plan) => {
      self.ldlt_symbolic_hits = self.ldlt_symbolic_hits + 1L
      return Ok(plan)
    }
    None => ()
  }
  self.ldlt_symbolic_misses = self.ldlt_symbolic_misses + 1L
  let plan = match @solvers.ldlt_symbolic(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  self.ldlt_symbolic_plans.set(key, plan)
  Ok(plan)
}

///|
pub fn DirectSolverEngine::ldlt_factor(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
) -> Result[DirectFactorInfo, @core.SparseError] {
  let factor_key = direct_ldlt_factor_key(a)
  match self.ldlt_factors.get(factor_key) {
    Some(factor) => {
      self.ldlt_factor_hits = self.ldlt_factor_hits + 1L
      return Ok(DirectFactorInfo::{
        symbolic_cache_hit: false,
        factor_cache_hit: true,
        factor_nnz: factor.size * factor.size,
      })
    }
    None => ()
  }
  self.ldlt_factor_misses = self.ldlt_factor_misses + 1L
  let before = self.ldlt_symbolic_hits
  let plan = match self.ldlt_symbolic(a) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let symbolic_hit = self.ldlt_symbolic_hits > before
  let factor = match @solvers.ldlt_numeric_with_symbolic(a, plan) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  self.ldlt_factors.set(factor_key, factor)
  Ok(DirectFactorInfo::{
    symbolic_cache_hit: symbolic_hit,
    factor_cache_hit: false,
    factor_nnz: factor.size * factor.size,
  })
}

///|
pub fn DirectSolverEngine::ldlt_solve(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  match self.ldlt_factor(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let factor = match self.ldlt_factors.get(direct_ldlt_factor_key(a)) {
    Some(value) => value
    None => return Err(@core.SparseError::NumericalBreakdown)
  }
  let solution = match factor.solve(b) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  self.rhs_solves = self.rhs_solves + 1L
  Ok(solution)
}

///|
pub fn DirectSolverEngine::ldlt_solve_many(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
  rhs : Array[Array[Double]],
) -> Result[Array[Array[Double]], @core.SparseError] {
  match self.ldlt_factor(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let factor = match self.ldlt_factors.get(direct_ldlt_factor_key(a)) {
    Some(value) => value
    None => return Err(@core.SparseError::NumericalBreakdown)
  }
  let solutions : Array[Array[Double]] = []
  for column in rhs {
    let solution = match factor.solve(column) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    self.rhs_solves = self.rhs_solves + 1L
    solutions.push(solution)
  }
  Ok(solutions)
}

///|
/// Shifted matrix `A - sigma I` preserving CSR structure, summing duplicate
/// coordinates and dropping exact zeros (same contract as the solver's
/// shift-invert factorization path).
fn direct_shift_matrix(
  a : @core.SparseMatrix[Double],
  sigma : Double,
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  match runtime_validate_csr(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let n = a.row_ptr.length() - 1
  if n != a.cols || !runtime_is_finite(sigma) {
    return Err(@core.SparseError::DimensionMismatch)
  }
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
        if !runtime_is_finite(value) {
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

///|
fn direct_shift_key(
  a : @core.SparseMatrix[Double],
  sigma : Double,
  solver_kind : @solvers.ShiftInvertSolver,
) -> String {
  let tag = match solver_kind {
    @solvers.ShiftInvertSolver::SparseLU => "lu"
    @solvers.ShiftInvertSolver::Cholesky => "chol"
    @solvers.ShiftInvertSolver::LDLT => "ldlt"
  }
  "direct.shift:\{tag}:\{sigma}:\{hero_csr_content_fingerprint(a)}"
}

///|
fn direct_shift_factor_ensure(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
  sigma : Double,
  solver_kind : @solvers.ShiftInvertSolver,
) -> Result[(DirectShiftFactor, Bool, Bool), @core.SparseError] {
  let key = direct_shift_key(a, sigma, solver_kind)
  match self.shift_factors.get(key) {
    Some(factor) => {
      self.shift_factor_hits = self.shift_factor_hits + 1L
      return Ok((factor, true, false))
    }
    None => ()
  }
  self.shift_factor_misses = self.shift_factor_misses + 1L
  let before = self.symbolic_plan.stats()
  let shifted = match direct_shift_matrix(a, sigma) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let factor = match solver_kind {
    @solvers.ShiftInvertSolver::SparseLU => {
      let _ = match self.symbolic_plan.lu_pattern(shifted) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let plan = match @solvers.sparse_lu_symbolic(shifted) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let factors = match @solvers.sparse_lu_numeric(shifted, plan) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      ShiftLU(factors)
    }
    @solvers.ShiftInvertSolver::Cholesky => {
      let plan = match self.symbolic_plan.cholesky_pattern(shifted) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let n = shifted.row_ptr.length() - 1
      if plan.n != n {
        return Err(@core.SparseError::DimensionMismatch)
      }
      let pattern = @core.SparseMatrix::{
        values: Array::make(plan.factor_nnz, 0.0),
        col_indices: plan.col_indices,
        row_ptr: plan.row_ptr,
        cols: n,
      }
      let factor = match
        @solvers.numeric_cholesky_with_pattern(shifted, pattern) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      ShiftCholesky(factor)
    }
    @solvers.ShiftInvertSolver::LDLT => {
      let plan = match @solvers.ldlt_symbolic(shifted) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let factor = match @solvers.ldlt_numeric_with_symbolic(shifted, plan) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      ShiftLDLT(factor)
    }
  }
  let after = self.symbolic_plan.stats()
  let symbolic_hit = after.hits > before.hits
  self.shift_factors.set(key, factor)
  Ok((factor, false, symbolic_hit))
}

///|
pub(all) struct ShiftInvertReuseReport {
  report : @solvers.ShiftInvertLanczosReport
  factor_cache_hit : Bool
  symbolic_cache_hit : Bool
  solve_calls : Int32
  solver_kind : @solvers.ShiftInvertSolver
}

///|
fn direct_noop_iteration(_info : @solvers.SolverIteration) -> Unit {
  ()
}

///|
/// Shift-and-invert Lanczos using cached factorization + `SymbolicPlan`
/// structural patterns. Repeated calls with the same matrix, sigma and solver
/// reuse the factor and only perform triangular/per-step solves.
pub fn DirectSolverEngine::shift_invert_lanczos_with_reuse(
  self : DirectSolverEngine,
  a : @core.SparseMatrix[Double],
  sigma : Double,
  k : Int32,
  max_iter : Int32,
  tol : Double,
  solver_kind : @solvers.ShiftInvertSolver,
  options : @solvers.LanczosOptions,
) -> Result[ShiftInvertReuseReport, @core.SparseError] {
  let (factor, factor_cache_hit, symbolic_cache_hit) = match
    direct_shift_factor_ensure(self, a, sigma, solver_kind) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let solve_calls = [0]
  let solve : (Array[Double]) -> Result[Array[Double], @core.SparseError] = rhs => {
    solve_calls[0] = solve_calls[0] + 1
    match factor {
      ShiftLU(factors) => factors.solve(rhs)
      ShiftCholesky(chol) => @solvers.cholesky_solve_with_factor(chol, rhs)
      ShiftLDLT(factors) => factors.solve(rhs)
    }
  }
  let report = @solvers.shift_invert_lanczos_eigen_with_callback_report(
    a, sigma, k, max_iter, tol, solve, options, direct_noop_iteration,
  )
  self.rhs_solves = self.rhs_solves + solve_calls[0].to_int64()
  Ok(ShiftInvertReuseReport::{
    report,
    factor_cache_hit,
    symbolic_cache_hit,
    solve_calls: solve_calls[0],
    solver_kind,
  })
}
