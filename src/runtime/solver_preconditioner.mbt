///|
/// A3 solver preconditioner wrapper, construction, caching and zero-allocation
/// `apply_into` dispatch.

///|
pub(all) enum SolverPreconditioner {
  PrecondIdentity
  PrecondJacobi(@solvers.JacobiPreconditioner)
  PrecondIC0(@solvers.IC0Preconditioner)
  PrecondILU0(@solvers.ILU0Preconditioner)
  PrecondSSOR(@solvers.SSORPreconditioner)
  PrecondILUT(@solvers.ILUTPreconditioner)
  PrecondBlockJacobi(@solvers.BlockJacobiPreconditioner)
  PrecondPolynomial(@solvers.PolynomialPreconditioner)
}

///|
pub fn SolverPreconditioner::name(self : SolverPreconditioner) -> String {
  match self {
    PrecondIdentity => "Identity"
    PrecondJacobi(_) => "Jacobi"
    PrecondIC0(_) => "IC(0)"
    PrecondILU0(_) => "ILU(0)"
    PrecondSSOR(_) => "SSOR"
    PrecondILUT(_) => "ILUT"
    PrecondBlockJacobi(_) => "BlockJacobi"
    PrecondPolynomial(_) => "Polynomial"
  }
}

///|
pub fn SolverPreconditioner::apply_into(
  self : SolverPreconditioner,
  r : Array[Double],
  out : Array[Double],
  work_current : Array[Double],
  work_next : Array[Double],
  n : Int32,
) -> Result[Unit, @core.SparseError] {
  match self {
    PrecondIdentity => {
      if n < 0 || r.length() < n || out.length() < n {
        return Err(@core.SparseError::DimensionMismatch)
      }
      for index = 0; index < n; index = index + 1 {
        out[index] = r[index]
      }
      Ok(())
    }
    PrecondJacobi(preconditioner) => preconditioner.apply_into(r, out, n)
    PrecondIC0(preconditioner) => preconditioner.apply_into(r, out, n)
    PrecondILU0(preconditioner) => preconditioner.apply_into(r, out, n)
    PrecondSSOR(preconditioner) => preconditioner.apply_into(r, out, n)
    PrecondILUT(preconditioner) => preconditioner.apply_into(r, out, n)
    PrecondBlockJacobi(preconditioner) => preconditioner.apply_into(r, out, n)
    PrecondPolynomial(preconditioner) =>
      preconditioner.apply_into(r, out, work_current, work_next, n)
  }
}

///|
fn solver_preconditioner_build_direct(
  a : @core.SparseMatrix[Double],
  kind : PreconditionerKind,
  config : AutoPreconditionerConfig,
) -> Result[SolverPreconditioner, @core.SparseError] {
  match kind {
    Jacobi => {
      let preconditioner = match @solvers.JacobiPreconditioner::from_matrix(a) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      Ok(PrecondJacobi(preconditioner))
    }
    IC0 => {
      let preconditioner = match @solvers.IC0Preconditioner::from_matrix(a) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      Ok(PrecondIC0(preconditioner))
    }
    ILU0 => {
      let preconditioner = match @solvers.ILU0Preconditioner::from_matrix(a) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      Ok(PrecondILU0(preconditioner))
    }
    SSOR => {
      let preconditioner = match
        @solvers.SSORPreconditioner::from_matrix(a, config.ssor_omega) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      Ok(PrecondSSOR(preconditioner))
    }
    ILUT => {
      let preconditioner = match
        @solvers.ILUTPreconditioner::from_matrix(
          a,
          config.ilut_fill_limit,
          config.ilut_drop_tolerance,
        ) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      Ok(PrecondILUT(preconditioner))
    }
    BlockJacobi => {
      let n = a.row_ptr.length() - 1
      let mut block_size = config.block_jacobi_block_size
      if block_size <= 0 {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      if n > 0 && block_size > n {
        block_size = n
      }
      let preconditioner = match
        @solvers.BlockJacobiPreconditioner::from_matrix(a, block_size) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      Ok(PrecondBlockJacobi(preconditioner))
    }
    Polynomial => {
      let preconditioner = match
        @solvers.PolynomialPreconditioner::from_matrix(
          a,
          config.polynomial_degree,
        ) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      Ok(PrecondPolynomial(preconditioner))
    }
  }
}

///|
pub fn build_solver_preconditioner(
  a : @core.SparseMatrix[Double],
  kind : PreconditionerKind,
  config : AutoPreconditionerConfig,
) -> Result[SolverPreconditioner, @core.SparseError] {
  solver_preconditioner_build_direct(a, kind, config)
}

///|
fn solver_preconditioner_fallback_chain(
  kind : PreconditionerKind,
) -> Array[PreconditionerKind] {
  match kind {
    Jacobi => [Jacobi]
    IC0 => [IC0, BlockJacobi, SSOR, ILU0, Jacobi]
    ILU0 => [ILU0, BlockJacobi, Jacobi]
    SSOR => [SSOR, BlockJacobi, Jacobi]
    ILUT => [ILUT, ILU0, BlockJacobi, Jacobi]
    BlockJacobi => [BlockJacobi, SSOR, ILU0, Jacobi]
    Polynomial => [Polynomial, SSOR, BlockJacobi, Jacobi]
  }
}

///|
fn solver_preconditioner_cache_key(
  a : @core.SparseMatrix[Double],
  kind : PreconditionerKind,
  config : AutoPreconditionerConfig,
) -> String {
  let rows = a.row_ptr.length() - 1
  let fp = hero_csr_content_fingerprint(a)
  let params = match kind {
    Jacobi => ""
    IC0 => ""
    ILU0 => ""
    SSOR => ":\{config.ssor_omega}"
    ILUT => ":\{config.ilut_fill_limit}:\{config.ilut_drop_tolerance}"
    BlockJacobi => ":\{config.block_jacobi_block_size}"
    Polynomial => ":\{config.polynomial_degree}"
  }
  "solver.precond:\{kind.tag()}\{params}:\{rows}x\{a.cols}:\{a.values.length()}:\{fp}"
}

///|
struct CachedSolverPreconditioner {
  preconditioner : SolverPreconditioner
  actual_name : String
  fallback_used : Bool
  fallback_reason : String
}

///|
pub(all) struct PreconditionerCacheStats {
  entries : Int32
  hits : Int64
  misses : Int64
  builds : Int64
  fallbacks : Int64
  symbolic_plan_hits : Int64
  symbolic_plan_misses : Int64
}

///|
pub struct SolverPreconditionerCache {
  entries : Map[String, CachedSolverPreconditioner]
  mut hits : Int64
  mut misses : Int64
  mut builds : Int64
  mut fallbacks : Int64
  mut symbolic_plan_hits : Int64
  mut symbolic_plan_misses : Int64
}

///|
pub fn SolverPreconditionerCache::new() -> SolverPreconditionerCache {
  SolverPreconditionerCache::{
    entries: Map([]),
    hits: 0L,
    misses: 0L,
    builds: 0L,
    fallbacks: 0L,
    symbolic_plan_hits: 0L,
    symbolic_plan_misses: 0L,
  }
}

///|
pub fn SolverPreconditionerCache::stats(
  self : SolverPreconditionerCache,
) -> PreconditionerCacheStats {
  PreconditionerCacheStats::{
    entries: self.entries.length(),
    hits: self.hits,
    misses: self.misses,
    builds: self.builds,
    fallbacks: self.fallbacks,
    symbolic_plan_hits: self.symbolic_plan_hits,
    symbolic_plan_misses: self.symbolic_plan_misses,
  }
}

///|
pub fn SolverPreconditionerCache::clear(
  self : SolverPreconditionerCache,
) -> Unit {
  self.entries.clear()
}

///|
fn solver_preconditioner_error_label(error : @core.SparseError) -> String {
  match error {
    @core.SparseError::DimensionMismatch => "DimensionMismatch"
    @core.SparseError::NumericalBreakdown => "NumericalBreakdown"
    @core.SparseError::NotConverged => "NotConverged"
    @core.SparseError::StructuralSingular => "StructuralSingular"
  }
}

///|
/// Returns a cached or freshly built preconditioner. Cache misses query
/// `SymbolicPlan::preconditioner_pattern` and then attempt the routed kind,
/// falling back through a deterministic chain with explicit reasons. If even
/// Jacobi cannot be built (for example a missing diagonal), Identity is used
/// and the reason is recorded rather than silently pretending a factorization
/// succeeded.
fn solver_preconditioner_cache_get(
  self : SolverPreconditionerCache,
  symbolic_plan : SymbolicPlan,
  a : @core.SparseMatrix[Double],
  kind : PreconditionerKind,
  config : AutoPreconditionerConfig,
) -> CachedSolverPreconditioner {
  let key = solver_preconditioner_cache_key(a, kind, config)
  match self.entries.get(key) {
    Some(cached) => {
      self.hits = self.hits + 1L
      return cached
    }
    None => ()
  }
  self.misses = self.misses + 1L
  let chain = solver_preconditioner_fallback_chain(kind)
  let failures : Array[String] = []
  let mut selected : CachedSolverPreconditioner? = None
  for candidate in chain {
    let before = symbolic_plan.stats()
    match candidate.symbolic_kind() {
      Some(symbolic_kind) => {
        let pattern = match
          symbolic_plan.preconditioner_pattern(
            a,
            symbolic_kind,
            fill_limit=config.ilut_fill_limit,
            drop_tolerance=config.ilut_drop_tolerance,
            block_size=config.block_jacobi_block_size,
          ) {
          Ok(value) => value
          Err(error) => {
            failures.push(
              "\{candidate.name()} symbolic plan failed: \{solver_preconditioner_error_label(error)}",
            )
            continue
          }
        }
        let _ = pattern
      }
      None => ()
    }
    let after_symbol = symbolic_plan.stats()
    self.symbolic_plan_hits = self.symbolic_plan_hits +
      (after_symbol.hits - before.hits)
    self.symbolic_plan_misses = self.symbolic_plan_misses +
      (after_symbol.misses - before.misses)
    match solver_preconditioner_build_direct(a, candidate, config) {
      Ok(preconditioner) => {
        self.builds = self.builds + 1L
        let fallback_used = candidate != kind
        if fallback_used {
          self.fallbacks = self.fallbacks + 1L
        }
        let fallback_reason = if fallback_used {
          "requested \{kind.name()} failed: \{failures.join("; ")}; fell back to \{candidate.name()}"
        } else {
          ""
        }
        let cached = CachedSolverPreconditioner::{
          preconditioner,
          actual_name: preconditioner.name(),
          fallback_used,
          fallback_reason,
        }
        selected = Some(cached)
        break
      }
      Err(error) =>
        failures.push(
          "\{candidate.name()} build failed: \{solver_preconditioner_error_label(error)}",
        )
    }
  }
  let result = match selected {
    Some(cached) => cached
    None => {
      self.builds = self.builds + 1L
      self.fallbacks = self.fallbacks + 1L
      CachedSolverPreconditioner::{
        preconditioner: PrecondIdentity,
        actual_name: "Identity",
        fallback_used: true,
        fallback_reason: "all preconditioner candidates failed (\{failures.join("; ")}); using Identity",
      }
    }
  }
  self.entries.set(key, result)
  result
}
