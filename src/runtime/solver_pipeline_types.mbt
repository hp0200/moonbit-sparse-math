///|
/// A3 solver pipeline public configuration, failure codes and diagnostic
/// reports. All report fields are stable value/array/string records with no
/// raw memory pointers.

///|
#derive(Eq, Debug)
pub(all) enum SolverMethod {
  Auto
  Pcg
  Gmres
  Fgmres
  Bicgstab
  Tfqmr
}

///|
pub fn SolverMethod::name(self : SolverMethod) -> String {
  match self {
    Auto => "Auto"
    Pcg => "PCG"
    Gmres => "GMRES(m)"
    Fgmres => "FGMRES(m)"
    Bicgstab => "BiCGSTAB"
    Tfqmr => "TFQMR"
  }
}

///|
pub fn solver_method_from_name(name : String) -> SolverMethod? {
  match name {
    "Auto" | "auto" => Some(Auto)
    "PCG" | "Pcg" | "pcg" => Some(Pcg)
    "GMRES" | "Gmres" | "gmres" | "GMRES(m)" => Some(Gmres)
    "FGMRES" | "Fgmres" | "fgmres" | "FGMRES(m)" => Some(Fgmres)
    "BiCGSTAB" | "Bicgstab" | "bicgstab" => Some(Bicgstab)
    "TFQMR" | "Tfqmr" | "tfqmr" => Some(Tfqmr)
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) enum SolverFailureCode {
  Converged
  DimensionMismatch
  NumericalBreakdown
  NotConverged
  StructuralSingular
}

///|
pub fn SolverFailureCode::value(self : SolverFailureCode) -> Int32 {
  match self {
    Converged => 0
    DimensionMismatch => 1
    NumericalBreakdown => 2
    NotConverged => 3
    StructuralSingular => 4
  }
}

///|
pub fn SolverFailureCode::name(self : SolverFailureCode) -> String {
  match self {
    Converged => "converged"
    DimensionMismatch => "dimension_mismatch"
    NumericalBreakdown => "numerical_breakdown"
    NotConverged => "not_converged"
    StructuralSingular => "structural_singular"
  }
}

///|
pub fn SolverFailureCode::from_sparse_error(
  error : @core.SparseError,
) -> SolverFailureCode {
  match error {
    @core.SparseError::DimensionMismatch => DimensionMismatch
    @core.SparseError::NumericalBreakdown => NumericalBreakdown
    @core.SparseError::NotConverged => NotConverged
    @core.SparseError::StructuralSingular => StructuralSingular
  }
}

///|
/// Configuration for the A3 iterative solver pipeline. Tolerance uses the
/// unified portable criterion `||b - A x||_2 <= tol * max(||b||_2, 1.0)` for
/// every Krylov method. `deterministic` selects ordered partial reductions,
/// while `allow_simd` / `allow_parallel` select scalar/portable or
/// V128/native-pool execution.
pub(all) struct SolverPipelineConfig {
  method_kind : SolverMethod
  tol : Double
  max_iter : Int32
  restart : Int32
  deterministic : Bool
  allow_simd : Bool
  allow_parallel : Bool
  threads : Int32
  min_parallel_work : Int64
  min_simd_work : Int32
  auto_preconditioner : AutoPreconditionerConfig
  enable_fallback : Bool
}

///|
pub fn SolverPipelineConfig::default() -> SolverPipelineConfig {
  SolverPipelineConfig::{
    method_kind: Auto,
    tol: 1.0e-10,
    max_iter: 200,
    restart: 30,
    deterministic: true,
    allow_simd: true,
    allow_parallel: true,
    threads: parallel_default_max_threads(),
    min_parallel_work: 1_000_000L,
    min_simd_work: 64,
    auto_preconditioner: AutoPreconditionerConfig::default(),
    enable_fallback: true,
  }
}

///|
pub fn SolverPipelineConfig::new(
  solver_method : SolverMethod,
  tol : Double,
  max_iter : Int32,
  restart : Int32,
) -> SolverPipelineConfig {
  let base = SolverPipelineConfig::default()
  SolverPipelineConfig::{
    method_kind: solver_method,
    tol,
    max_iter,
    restart,
    deterministic: base.deterministic,
    allow_simd: base.allow_simd,
    allow_parallel: base.allow_parallel,
    threads: base.threads,
    min_parallel_work: base.min_parallel_work,
    min_simd_work: base.min_simd_work,
    auto_preconditioner: base.auto_preconditioner,
    enable_fallback: base.enable_fallback,
  }
}

///|
/// Portable configuration: scalar kernels, serial reductions, deterministic
/// order, and the same unified tolerance convention.
pub fn SolverPipelineConfig::portable(
  solver_method : SolverMethod,
  tol : Double,
  max_iter : Int32,
  restart : Int32,
) -> SolverPipelineConfig {
  let config = SolverPipelineConfig::new(solver_method, tol, max_iter, restart)
  SolverPipelineConfig::{
    method_kind: config.method_kind,
    tol: config.tol,
    max_iter: config.max_iter,
    restart: config.restart,
    deterministic: true,
    allow_simd: false,
    allow_parallel: false,
    threads: 1,
    min_parallel_work: config.min_parallel_work,
    min_simd_work: config.min_simd_work,
    auto_preconditioner: config.auto_preconditioner,
    enable_fallback: config.enable_fallback,
  }
}

///|
pub fn SolverPipelineConfig::with_method(
  self : SolverPipelineConfig,
  solver_method : SolverMethod,
) -> SolverPipelineConfig {
  let next = self
  SolverPipelineConfig::{
    method_kind: solver_method,
    tol: next.tol,
    max_iter: next.max_iter,
    restart: next.restart,
    deterministic: next.deterministic,
    allow_simd: next.allow_simd,
    allow_parallel: next.allow_parallel,
    threads: next.threads,
    min_parallel_work: next.min_parallel_work,
    min_simd_work: next.min_simd_work,
    auto_preconditioner: next.auto_preconditioner,
    enable_fallback: next.enable_fallback,
  }
}

///|
pub fn SolverPipelineConfig::with_tolerance(
  self : SolverPipelineConfig,
  tol : Double,
) -> SolverPipelineConfig {
  let next = self
  SolverPipelineConfig::{
    method_kind: next.method_kind,
    tol,
    max_iter: next.max_iter,
    restart: next.restart,
    deterministic: next.deterministic,
    allow_simd: next.allow_simd,
    allow_parallel: next.allow_parallel,
    threads: next.threads,
    min_parallel_work: next.min_parallel_work,
    min_simd_work: next.min_simd_work,
    auto_preconditioner: next.auto_preconditioner,
    enable_fallback: next.enable_fallback,
  }
}

///|
pub fn SolverPipelineConfig::with_max_iter(
  self : SolverPipelineConfig,
  max_iter : Int32,
) -> SolverPipelineConfig {
  let next = self
  SolverPipelineConfig::{
    method_kind: next.method_kind,
    tol: next.tol,
    max_iter,
    restart: next.restart,
    deterministic: next.deterministic,
    allow_simd: next.allow_simd,
    allow_parallel: next.allow_parallel,
    threads: next.threads,
    min_parallel_work: next.min_parallel_work,
    min_simd_work: next.min_simd_work,
    auto_preconditioner: next.auto_preconditioner,
    enable_fallback: next.enable_fallback,
  }
}

///|
pub fn SolverPipelineConfig::with_restart(
  self : SolverPipelineConfig,
  restart : Int32,
) -> SolverPipelineConfig {
  let next = self
  SolverPipelineConfig::{
    method_kind: next.method_kind,
    tol: next.tol,
    max_iter: next.max_iter,
    restart,
    deterministic: next.deterministic,
    allow_simd: next.allow_simd,
    allow_parallel: next.allow_parallel,
    threads: next.threads,
    min_parallel_work: next.min_parallel_work,
    min_simd_work: next.min_simd_work,
    auto_preconditioner: next.auto_preconditioner,
    enable_fallback: next.enable_fallback,
  }
}

///|
pub fn SolverPipelineConfig::with_deterministic(
  self : SolverPipelineConfig,
  deterministic : Bool,
) -> SolverPipelineConfig {
  let next = self
  SolverPipelineConfig::{
    method_kind: next.method_kind,
    tol: next.tol,
    max_iter: next.max_iter,
    restart: next.restart,
    deterministic,
    allow_simd: next.allow_simd,
    allow_parallel: next.allow_parallel,
    threads: next.threads,
    min_parallel_work: next.min_parallel_work,
    min_simd_work: next.min_simd_work,
    auto_preconditioner: next.auto_preconditioner,
    enable_fallback: next.enable_fallback,
  }
}

///|
pub fn SolverPipelineConfig::with_allow_simd(
  self : SolverPipelineConfig,
  allow_simd : Bool,
) -> SolverPipelineConfig {
  let next = self
  SolverPipelineConfig::{
    method_kind: next.method_kind,
    tol: next.tol,
    max_iter: next.max_iter,
    restart: next.restart,
    deterministic: next.deterministic,
    allow_simd,
    allow_parallel: next.allow_parallel,
    threads: next.threads,
    min_parallel_work: next.min_parallel_work,
    min_simd_work: next.min_simd_work,
    auto_preconditioner: next.auto_preconditioner,
    enable_fallback: next.enable_fallback,
  }
}

///|
pub fn SolverPipelineConfig::with_allow_parallel(
  self : SolverPipelineConfig,
  allow_parallel : Bool,
) -> SolverPipelineConfig {
  let next = self
  SolverPipelineConfig::{
    method_kind: next.method_kind,
    tol: next.tol,
    max_iter: next.max_iter,
    restart: next.restart,
    deterministic: next.deterministic,
    allow_simd: next.allow_simd,
    allow_parallel,
    threads: next.threads,
    min_parallel_work: next.min_parallel_work,
    min_simd_work: next.min_simd_work,
    auto_preconditioner: next.auto_preconditioner,
    enable_fallback: next.enable_fallback,
  }
}

///|
pub fn SolverPipelineConfig::with_threads(
  self : SolverPipelineConfig,
  threads : Int32,
) -> SolverPipelineConfig {
  let next = self
  SolverPipelineConfig::{
    method_kind: next.method_kind,
    tol: next.tol,
    max_iter: next.max_iter,
    restart: next.restart,
    deterministic: next.deterministic,
    allow_simd: next.allow_simd,
    allow_parallel: next.allow_parallel,
    threads,
    min_parallel_work: next.min_parallel_work,
    min_simd_work: next.min_simd_work,
    auto_preconditioner: next.auto_preconditioner,
    enable_fallback: next.enable_fallback,
  }
}

///|
pub fn SolverPipelineConfig::with_min_parallel_work(
  self : SolverPipelineConfig,
  min_parallel_work : Int64,
) -> SolverPipelineConfig {
  let next = self
  SolverPipelineConfig::{
    method_kind: next.method_kind,
    tol: next.tol,
    max_iter: next.max_iter,
    restart: next.restart,
    deterministic: next.deterministic,
    allow_simd: next.allow_simd,
    allow_parallel: next.allow_parallel,
    threads: next.threads,
    min_parallel_work,
    min_simd_work: next.min_simd_work,
    auto_preconditioner: next.auto_preconditioner,
    enable_fallback: next.enable_fallback,
  }
}

///|
pub fn SolverPipelineConfig::with_min_simd_work(
  self : SolverPipelineConfig,
  min_simd_work : Int32,
) -> SolverPipelineConfig {
  let next = self
  SolverPipelineConfig::{
    method_kind: next.method_kind,
    tol: next.tol,
    max_iter: next.max_iter,
    restart: next.restart,
    deterministic: next.deterministic,
    allow_simd: next.allow_simd,
    allow_parallel: next.allow_parallel,
    threads: next.threads,
    min_parallel_work: next.min_parallel_work,
    min_simd_work,
    auto_preconditioner: next.auto_preconditioner,
    enable_fallback: next.enable_fallback,
  }
}

///|
pub fn SolverPipelineConfig::with_auto_preconditioner(
  self : SolverPipelineConfig,
  auto_preconditioner : AutoPreconditionerConfig,
) -> SolverPipelineConfig {
  let next = self
  SolverPipelineConfig::{
    method_kind: next.method_kind,
    tol: next.tol,
    max_iter: next.max_iter,
    restart: next.restart,
    deterministic: next.deterministic,
    allow_simd: next.allow_simd,
    allow_parallel: next.allow_parallel,
    threads: next.threads,
    min_parallel_work: next.min_parallel_work,
    min_simd_work: next.min_simd_work,
    auto_preconditioner,
    enable_fallback: next.enable_fallback,
  }
}

///|
pub fn SolverPipelineConfig::with_fallback(
  self : SolverPipelineConfig,
  enable_fallback : Bool,
) -> SolverPipelineConfig {
  let next = self
  SolverPipelineConfig::{
    method_kind: next.method_kind,
    tol: next.tol,
    max_iter: next.max_iter,
    restart: next.restart,
    deterministic: next.deterministic,
    allow_simd: next.allow_simd,
    allow_parallel: next.allow_parallel,
    threads: next.threads,
    min_parallel_work: next.min_parallel_work,
    min_simd_work: next.min_simd_work,
    auto_preconditioner: next.auto_preconditioner,
    enable_fallback,
  }
}

///|
/// Diagnostic for one solver attempt inside a pipeline run (including failed
/// attempts before fallback).
pub(all) struct SolverAttemptReport {
  method_used : String
  preconditioner_name : String
  backend : String
  converged : Bool
  failure_code : SolverFailureCode
  failure_code_value : Int32
  failure_reason : String
  iterations : Int32
  initial_residual_norm : Double
  final_residual_norm : Double
  residual_history : Array[Double]
  relative_residual_history : Array[Double]
}

///|
/// Enhanced A3 solver pipeline report. Contains backend, preconditioner
/// route/fallback decision, failure code, full residual/iteration history,
/// timing, workspace allocation accounting and symbolic/preconditioner cache
/// deltas.
pub(all) struct SolverPipelineReport {
  solution : Array[Double]
  converged : Bool
  method_used : String
  requested_method : SolverMethod
  backend : String
  preconditioner_name : String
  preconditioner_kind : PreconditionerKind
  preconditioner_rule : String
  preconditioner_reason : String
  preconditioner_override_used : Bool
  preconditioner_fallback_used : Bool
  preconditioner_fallback_reason : String
  failure_code : SolverFailureCode
  failure_code_value : Int32
  failure_reason : String
  error : @core.SparseError?
  iterations : Int32
  matrix_nnz : Int32
  initial_residual_norm : Double
  final_residual_norm : Double
  residual_history : Array[Double]
  residual_history_relative : Array[Double]
  iteration_history : Array[@solvers.SolverIteration]
  elapsed_ms : Double
  attempts : Array[SolverAttemptReport]
  fallback_chain_used : Array[String]
  workspace_stats : WorkspaceStats
  iteration_allocations : Int64
  iteration_buffer_pool_allocations : Int64
  workspace_pool_allocations_delta : Int64
  workspace_pool_bytes_delta : Int64
  workspace_grow_delta : Int64
  workspace_reuse_hits_delta : Int64
  preconditioner_cache_hit : Bool
  symbolic_plan_hits_delta : Int64
  symbolic_plan_misses_delta : Int64
  deterministic : Bool
  allow_simd : Bool
  allow_parallel : Bool
  row_permutation_used : Bool
  row_permutation_note : String
}

///|
pub(all) struct SolverPipelineEngineStats {
  solves : Int64
  converged_solves : Int64
  failed_solves : Int64
  fallback_attempts : Int64
  total_iterations : Int64
  iteration_allocations : Int64
}
