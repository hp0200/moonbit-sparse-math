///|
/// Shared configuration, result/report types and auto-tuning cache for the A2
/// hero kernels.

///|
pub(all) struct HeroKernelConfig {
  threads : Int32
  min_parallel_work : Int64
  min_simd_work : Int32
  deterministic : Bool
  tolerance : Double
  allow_simd : Bool
  allow_parallel : Bool
}

///|
pub fn HeroKernelConfig::default() -> HeroKernelConfig {
  HeroKernelConfig::{
    threads: parallel_default_max_threads(),
    min_parallel_work: 1_000_000L,
    min_simd_work: 64,
    deterministic: true,
    tolerance: 1.0e-10,
    allow_simd: true,
    allow_parallel: true,
  }
}

///|
pub fn HeroKernelConfig::new(
  threads : Int32,
  min_parallel_work : Int64,
  min_simd_work : Int32,
  deterministic : Bool,
  tolerance : Double,
) -> HeroKernelConfig {
  HeroKernelConfig::{
    threads,
    min_parallel_work,
    min_simd_work,
    deterministic,
    tolerance,
    allow_simd: true,
    allow_parallel: true,
  }
}

///|
pub fn HeroKernelConfig::portable() -> HeroKernelConfig {
  HeroKernelConfig::{
    threads: 1,
    min_parallel_work: 1L,
    min_simd_work: 2147483647,
    deterministic: true,
    tolerance: 1.0e-10,
    allow_simd: false,
    allow_parallel: false,
  }
}

///|
pub fn HeroKernelConfig::with_threads(
  self : HeroKernelConfig,
  threads : Int32,
) -> HeroKernelConfig {
  HeroKernelConfig::{
    threads,
    min_parallel_work: self.min_parallel_work,
    min_simd_work: self.min_simd_work,
    deterministic: self.deterministic,
    tolerance: self.tolerance,
    allow_simd: self.allow_simd,
    allow_parallel: self.allow_parallel,
  }
}

///|
pub fn HeroKernelConfig::with_allow_simd(
  self : HeroKernelConfig,
  allow_simd : Bool,
) -> HeroKernelConfig {
  HeroKernelConfig::{
    threads: self.threads,
    min_parallel_work: self.min_parallel_work,
    min_simd_work: self.min_simd_work,
    deterministic: self.deterministic,
    tolerance: self.tolerance,
    allow_simd,
    allow_parallel: self.allow_parallel,
  }
}

///|
pub fn HeroKernelConfig::with_allow_parallel(
  self : HeroKernelConfig,
  allow_parallel : Bool,
) -> HeroKernelConfig {
  HeroKernelConfig::{
    threads: self.threads,
    min_parallel_work: self.min_parallel_work,
    min_simd_work: self.min_simd_work,
    deterministic: self.deterministic,
    tolerance: self.tolerance,
    allow_simd: self.allow_simd,
    allow_parallel,
  }
}

///|
pub fn HeroKernelConfig::with_deterministic(
  self : HeroKernelConfig,
  deterministic : Bool,
) -> HeroKernelConfig {
  HeroKernelConfig::{
    threads: self.threads,
    min_parallel_work: self.min_parallel_work,
    min_simd_work: self.min_simd_work,
    deterministic,
    tolerance: self.tolerance,
    allow_simd: self.allow_simd,
    allow_parallel: self.allow_parallel,
  }
}

///|
pub fn HeroKernelConfig::with_min_parallel_work(
  self : HeroKernelConfig,
  min_parallel_work : Int64,
) -> HeroKernelConfig {
  HeroKernelConfig::{
    threads: self.threads,
    min_parallel_work,
    min_simd_work: self.min_simd_work,
    deterministic: self.deterministic,
    tolerance: self.tolerance,
    allow_simd: self.allow_simd,
    allow_parallel: self.allow_parallel,
  }
}

///|
pub fn HeroKernelConfig::with_min_simd_work(
  self : HeroKernelConfig,
  min_simd_work : Int32,
) -> HeroKernelConfig {
  HeroKernelConfig::{
    threads: self.threads,
    min_parallel_work: self.min_parallel_work,
    min_simd_work,
    deterministic: self.deterministic,
    tolerance: self.tolerance,
    allow_simd: self.allow_simd,
    allow_parallel: self.allow_parallel,
  }
}

///|
pub(all) struct HeroKernelReport {
  kernel : String
  format : String
  use_simd : Bool
  use_parallel : Bool
  effective_threads : Int32
  chunk_count : Int32
  aligned : Bool
  deterministic : Bool
  fallback_reason : String
  simd_decision : String
}

///|
pub(all) struct HeroKernelResult[T] {
  value : T
  report : HeroKernelReport
}

///|
pub(all) struct HeroAutoTuneEntry {
  key : String
  format : String
  use_simd : Bool
  simd_us : Double
  scalar_us : Double
  reason : String
  source : String
}

///|
pub(all) struct HeroAutoTuneStats {
  entries : Int32
  hits : Int64
  misses : Int64
  rejected : Int64
}

///|
pub struct HeroAutoTuner {
  entries : Map[String, HeroAutoTuneEntry]
  mut hits : Int64
  mut misses : Int64
  mut rejected : Int64
}

///|
pub fn HeroAutoTuner::new() -> HeroAutoTuner {
  HeroAutoTuner::{ entries: Map([]), hits: 0L, misses: 0L, rejected: 0L, }
}

///|
pub fn HeroAutoTuner::default() -> HeroAutoTuner {
  HeroAutoTuner::new()
}

///|
pub fn HeroAutoTuner::clear(self : HeroAutoTuner) -> Unit {
  self.entries.clear()
  self.hits = 0L
  self.misses = 0L
  self.rejected = 0L
}

///|
pub fn HeroAutoTuner::stats(self : HeroAutoTuner) -> HeroAutoTuneStats {
  HeroAutoTuneStats::{
    entries: self.entries.length(),
    hits: self.hits,
    misses: self.misses,
    rejected: self.rejected,
  }
}

///|
pub fn HeroAutoTuner::lookup(
  self : HeroAutoTuner,
  key : String,
) -> HeroAutoTuneEntry? {
  match self.entries.get(key) {
    Some(entry) => {
      self.hits = self.hits + 1L
      Some(entry)
    }
    None => {
      self.misses = self.misses + 1L
      None
    }
  }
}

///|
pub fn HeroAutoTuner::record(
  self : HeroAutoTuner,
  entry : HeroAutoTuneEntry,
) -> Unit {
  if !entry.use_simd {
    self.rejected = self.rejected + 1L
  }
  self.entries.set(entry.key, entry)
}

///|
pub struct HeroKernelEngine {
  workspace : Workspace
  symbolic_plan : SymbolicPlan
  autotuner : HeroAutoTuner
  mut config : HeroKernelConfig
  sell_cache : Map[String, HeroSellMatrix]
  bsr_cache : Map[String, HeroBsrMatrix]
}

///|
pub fn HeroKernelEngine::new() -> HeroKernelEngine {
  HeroKernelEngine::{
    workspace: Workspace::new(),
    symbolic_plan: SymbolicPlan::new(),
    autotuner: HeroAutoTuner::new(),
    config: HeroKernelConfig::default(),
    sell_cache: Map([]),
    bsr_cache: Map([]),
  }
}

///|
pub fn HeroKernelEngine::with_config(
  config : HeroKernelConfig,
) -> HeroKernelEngine {
  HeroKernelEngine::{
    workspace: Workspace::new(),
    symbolic_plan: SymbolicPlan::new(),
    autotuner: HeroAutoTuner::new(),
    config,
    sell_cache: Map([]),
    bsr_cache: Map([]),
  }
}

///|
pub fn HeroKernelEngine::config(self : HeroKernelEngine) -> HeroKernelConfig {
  self.config
}

///|
pub fn HeroKernelEngine::set_config(
  self : HeroKernelEngine,
  config : HeroKernelConfig,
) -> Unit {
  self.config = config
}

///|
pub fn HeroKernelEngine::workspace(self : HeroKernelEngine) -> Workspace {
  self.workspace
}

///|
pub fn HeroKernelEngine::symbolic_plan(self : HeroKernelEngine) -> SymbolicPlan {
  self.symbolic_plan
}

///|
pub fn HeroKernelEngine::autotuner(self : HeroKernelEngine) -> HeroAutoTuner {
  self.autotuner
}

///|
pub fn HeroKernelEngine::clear_autotune(self : HeroKernelEngine) -> Unit {
  self.autotuner.clear()
}

///|
pub fn HeroKernelConfig::with_tolerance(
  self : HeroKernelConfig,
  tolerance : Double,
) -> HeroKernelConfig {
  HeroKernelConfig::{
    threads: self.threads,
    min_parallel_work: self.min_parallel_work,
    min_simd_work: self.min_simd_work,
    deterministic: self.deterministic,
    tolerance,
    allow_simd: self.allow_simd,
    allow_parallel: self.allow_parallel,
  }
}
