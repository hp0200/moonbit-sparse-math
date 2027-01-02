///|
/// Supported compute-backend operations.
pub(all) enum BackendOperation {
  Spmv
  SpgemmSymbolic
  SpgemmNumeric
  Dot
  Axpy
  Norm2
}

///|
/// Backend selection preference for `BackendRouter`.
pub(all) enum BackendPreference {
  PortableOnly
  Auto
  SimdWhenAvailable
}

///|
/// Runtime capability probe result.  All fields are produced by actual
/// execution probes or target/runtime environment inspection; unavailable
/// host features report `false` with an explicit detail string.
pub(all) struct BackendCapabilities {
  target : String
  simd_v128 : Bool
  simd_detail : String
  logical_threads : Int32
  thread_detail : String
  alignment_64 : Bool
  alignment_detail : String
  wasm_target : Bool
  wasm_v128 : Bool
  wasm_shared_array_buffer : Bool
  wasm_worker : Bool
  wasm_webgpu_adapter : Bool
  wasm_detail : String
}

///|
/// Common compute-backend abstraction covering SpMV, SpGEMM symbolic/numeric,
/// and vector kernels.
pub(open) trait ComputeBackend {
  fn backend_name(self : Self) -> String
  fn backend_capabilities(self : Self) -> BackendCapabilities
  fn supports(self : Self, operation : BackendOperation) -> Bool
  fn spmv(self : Self, a : @core.SparseMatrix[Double], x : Array[Double]) -> Result[
    Array[Double],
    @core.SparseError,
  ]
  fn spgemm_symbolic(
    self : Self,
    a : @core.SparseMatrix[Double],
    b : @core.SparseMatrix[Double],
  ) -> Result[SpgemmSymbolicPattern, @core.SparseError]
  fn spgemm_numeric(
    self : Self,
    a : @core.SparseMatrix[Double],
    b : @core.SparseMatrix[Double],
  ) -> Result[@core.SparseMatrix[Double], @core.SparseError]
  fn dot(self : Self, x : Array[Double], y : Array[Double]) -> Result[
    Double,
    @core.SparseError,
  ]
  fn axpy(self : Self, alpha : Double, x : Array[Double], y : Array[Double]) -> Result[
    Array[Double],
    @core.SparseError,
  ]
  fn norm2(self : Self, x : Array[Double]) -> Result[Double, @core.SparseError]
}

///|
#cfg(target="native")
fn backend_target_name() -> String {
  "native"
}

///|
#cfg(target="wasm")
fn backend_target_name() -> String {
  "wasm"
}

///|
#cfg(target="wasm-gc")
fn backend_target_name() -> String {
  "wasm-gc"
}

///|
#cfg(target="js")
fn backend_target_name() -> String {
  "js"
}

///|
#cfg(not(any(target="native", target="wasm", target="wasm-gc", target="js")))
fn backend_target_name() -> String {
  "other"
}

///|
#cfg(any(target="wasm", target="wasm-gc", target="js"))
fn backend_target_is_wasm_like() -> Bool {
  true
}

///|
#cfg(not(any(target="wasm", target="wasm-gc", target="js")))
fn backend_target_is_wasm_like() -> Bool {
  false
}

///|
fn backend_probe_simd_v128() -> Bool {
  let csr = @core.SparseMatrix::{
    values: [2.0, 1.0, 1.0, 3.0],
    col_indices: [0, 1, 0, 1],
    row_ptr: [0, 2, 4],
    cols: 2,
  }
  let x : Array[Double] = [1.0, 2.0]
  let scalar = match @core.spmv(csr, x) {
    Ok(value) => value
    Err(_) => return false
  }
  let simd = @core.spmv_simd(csr, x)
  if simd.length() != scalar.length() {
    return false
  }
  for index = 0; index < scalar.length(); index = index + 1 {
    let value = simd[index]
    if !runtime_is_finite(value) || (value - scalar[index]).abs() > 1.0e-12 {
      return false
    }
  }
  true
}

///|
fn backend_parse_positive_int(text : String) -> Int32 {
  let trimmed = text.trim()
  let value : Int32 = @string.from_str(trimmed) catch { _ => return -1 }
  if value > 0 {
    value
  } else {
    -1
  }
}

///|
fn backend_probe_threads() -> (Int32, String) {
  let keys = [
    "MOONBIT_RUNTIME_THREADS", "OMP_NUM_THREADS", "NUMBER_OF_PROCESSORS",
  ]
  for key in keys {
    match @env.get_env_var(key) {
      Some(text) => {
        let value = backend_parse_positive_int(text)
        if value > 0 {
          let trimmed = text.trim()
          return (value, "runtime env \{key}=\{trimmed}")
        }
      }
      None => ()
    }
  }
  (1, "no positive thread-count env variable exposed; portable fallback 1")
}

///|
#cfg(target="js")
extern "js" fn backend_js_probe_sab() -> Bool =
  #|() => (typeof SharedArrayBuffer !== "undefined")

///|
#cfg(target="js")
extern "js" fn backend_js_probe_worker() -> Bool =
  #|() => (typeof Worker !== "undefined")

///|
#cfg(target="js")
extern "js" fn backend_js_probe_webgpu() -> Bool =
  #|() => (typeof navigator !== "undefined" && typeof navigator.gpu !== "undefined" && navigator.gpu !== null)

///|
#cfg(not(target="js"))
fn backend_js_probe_sab() -> Bool {
  false
}

///|
#cfg(not(target="js"))
fn backend_js_probe_worker() -> Bool {
  false
}

///|
#cfg(not(target="js"))
fn backend_js_probe_webgpu() -> Bool {
  false
}

///|
fn backend_probe_wasm_host() -> (Bool, Bool, Bool, String) {
  if backend_target_name() == "js" {
    let sab = backend_js_probe_sab()
    let worker = backend_js_probe_worker()
    let webgpu = backend_js_probe_webgpu()
    (
      sab,
      worker,
      webgpu,
      "js host global probes: SharedArrayBuffer=\{sab}, Worker=\{worker}, navigator.gpu=\{webgpu} (WebGPU adapter request is async; presence only)",
    )
  } else if backend_target_is_wasm_like() {
    (
      false,
      false,
      false,
      "\{backend_target_name()} target has no JS host global probe bindings compiled; SharedArrayBuffer/Worker/WebGPU reported unavailable",
    )
  } else {
    (false, false, false, "not applicable on native target")
  }
}

///|
/// Performs actual runtime capability probing for the current target.
pub fn probe_backend_capabilities() -> BackendCapabilities {
  let simd = backend_probe_simd_v128()
  let simd_detail = if simd {
    "tiny 2x2 f64x2 CSR SpMV functional probe matched scalar exactly"
  } else {
    "tiny f64x2 CSR SpMV probe failed or was unavailable; scalar fallback required"
  }
  let (threads, thread_detail) = backend_probe_threads()
  let alignment = alignment_target_supports_pointer_alignment()
  let alignment_detail = if alignment {
    "64-byte logical start address verified by native alignment probe"
  } else {
    "target uses explicit 64-byte chunk-rounded logical fallback (address alignment not provable)"
  }
  let (sab, worker, webgpu, wasm_detail) = backend_probe_wasm_host()
  let wasm_target = backend_target_is_wasm_like()
  BackendCapabilities::{
    target: backend_target_name(),
    simd_v128: simd,
    simd_detail,
    logical_threads: threads,
    thread_detail,
    alignment_64: alignment,
    alignment_detail,
    wasm_target,
    wasm_v128: wasm_target && simd,
    wasm_shared_array_buffer: sab,
    wasm_worker: worker,
    wasm_webgpu_adapter: webgpu,
    wasm_detail,
  }
}

///|
fn backend_error_label(error : @core.SparseError) -> String {
  match error {
    DimensionMismatch => "DimensionMismatch"
    NumericalBreakdown => "NumericalBreakdown"
    NotConverged => "NotConverged"
    StructuralSingular => "StructuralSingular"
  }
}

///|
/// Pure MoonBit scalar fallback backend implementing all compute operations.
/// It validates dimensions/finiteness explicitly and delegates SpGEMM numeric
/// to the existing public `@ops.matmul` adapter for compatibility with legacy
/// callers.
pub struct PortableScalarBackend {}

///|
pub fn PortableScalarBackend::new() -> PortableScalarBackend {
  PortableScalarBackend::{ }
}

///|
pub fn PortableScalarBackend::capabilities() -> BackendCapabilities {
  probe_backend_capabilities()
}

///|
pub impl ComputeBackend for PortableScalarBackend with fn backend_name(
  self : PortableScalarBackend,
) -> String {
  let _ = self
  "portable_scalar"
}

///|
pub impl ComputeBackend for PortableScalarBackend with fn backend_capabilities(
  self : PortableScalarBackend,
) -> BackendCapabilities {
  let _ = self
  probe_backend_capabilities()
}

///|
pub impl ComputeBackend for PortableScalarBackend with fn supports(
  self : PortableScalarBackend,
  operation : BackendOperation,
) -> Bool {
  let _ = (self, operation)
  true
}

///|
pub impl ComputeBackend for PortableScalarBackend with fn spmv(
  self : PortableScalarBackend,
  a : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let _ = self
  match runtime_validate_csr(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  if x.length() != a.cols {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !runtime_vector_is_finite(x) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let rows = a.row_ptr.length() - 1
  let y = Array::make(rows, 0.0)
  for row = 0; row < rows; row = row + 1 {
    let mut sum = 0.0
    for position = a.row_ptr[row]
        position < a.row_ptr[row + 1]
        position = position + 1 {
      let product = a.values[position] * x[a.col_indices[position]]
      if !runtime_is_finite(product) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      sum = sum + product
      if !runtime_is_finite(sum) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    y[row] = sum
  }
  Ok(y)
}

///|
pub impl ComputeBackend for PortableScalarBackend with fn spgemm_symbolic(
  self : PortableScalarBackend,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[SpgemmSymbolicPattern, @core.SparseError] {
  let _ = self
  runtime_spgemm_symbolic_pattern(a, b)
}

///|
pub impl ComputeBackend for PortableScalarBackend with fn spgemm_numeric(
  self : PortableScalarBackend,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  let _ = self
  match runtime_validate_csr(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match runtime_validate_csr(b) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let a_rows = a.row_ptr.length() - 1
  let b_rows = b.row_ptr.length() - 1
  if a_rows > 0 && a.cols != b_rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match @ops.matmul(a, b) {
    Ok(value) => Ok(value)
    Err(error) => Err(error)
  }
}

///|
pub impl ComputeBackend for PortableScalarBackend with fn dot(
  self : PortableScalarBackend,
  x : Array[Double],
  y : Array[Double],
) -> Result[Double, @core.SparseError] {
  let _ = self
  if x.length() != y.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !runtime_vector_is_finite(x) || !runtime_vector_is_finite(y) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut sum = 0.0
  for index = 0; index < x.length(); index = index + 1 {
    let product = x[index] * y[index]
    if !runtime_is_finite(product) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    sum = sum + product
    if !runtime_is_finite(sum) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(sum)
}

///|
pub impl ComputeBackend for PortableScalarBackend with fn axpy(
  self : PortableScalarBackend,
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let _ = self
  if x.length() != y.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !runtime_is_finite(alpha) ||
    !runtime_vector_is_finite(x) ||
    !runtime_vector_is_finite(y) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let result = Array::make(x.length(), 0.0)
  for index = 0; index < x.length(); index = index + 1 {
    let value = y[index] + alpha * x[index]
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    result[index] = value
  }
  Ok(result)
}

///|
pub impl ComputeBackend for PortableScalarBackend with fn norm2(
  self : PortableScalarBackend,
  x : Array[Double],
) -> Result[Double, @core.SparseError] {
  let _ = self
  if !runtime_vector_is_finite(x) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut sum = 0.0
  for value in x {
    let square = value * value
    if !runtime_is_finite(square) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    sum = sum + square
    if !runtime_is_finite(sum) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(sum.sqrt())
}

///|
/// Adapter exposing the A2 hero SpMV pipeline through the `ComputeBackend`
/// trait.  It supports only SpMV (other operations are rejected so the router
/// falls back to PortableScalarBackend); the A1 backend name is kept stable.
pub struct CoreSimdBackend {
  engine : HeroKernelEngine
}

///|
pub fn CoreSimdBackend::new() -> CoreSimdBackend {
  CoreSimdBackend::{ engine: HeroKernelEngine::new(), }
}

///|
pub fn CoreSimdBackend::with_config(
  config : HeroKernelConfig,
) -> CoreSimdBackend {
  CoreSimdBackend::{ engine: HeroKernelEngine::with_config(config), }
}

///|
pub fn CoreSimdBackend::engine(self : CoreSimdBackend) -> HeroKernelEngine {
  self.engine
}

///|
pub impl ComputeBackend for CoreSimdBackend with fn backend_name(
  self : CoreSimdBackend,
) -> String {
  let _ = self
  "core_simd_spmv_adapter"
}

///|
pub impl ComputeBackend for CoreSimdBackend with fn backend_capabilities(
  self : CoreSimdBackend,
) -> BackendCapabilities {
  let _ = self
  probe_backend_capabilities()
}

///|
pub impl ComputeBackend for CoreSimdBackend with fn supports(
  self : CoreSimdBackend,
  operation : BackendOperation,
) -> Bool {
  let _ = self
  match operation {
    Spmv => true
    _ => false
  }
}

///|
pub impl ComputeBackend for CoreSimdBackend with fn spmv(
  self : CoreSimdBackend,
  a : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  match self.engine.spmv_auto(a, x) {
    Ok(result) => Ok(result.value)
    Err(error) => Err(error)
  }
}

///|
pub impl ComputeBackend for CoreSimdBackend with fn spgemm_symbolic(
  self : CoreSimdBackend,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[SpgemmSymbolicPattern, @core.SparseError] {
  let _ = (self, a, b)
  Err(@core.SparseError::DimensionMismatch)
}

///|
pub impl ComputeBackend for CoreSimdBackend with fn spgemm_numeric(
  self : CoreSimdBackend,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  let _ = (self, a, b)
  Err(@core.SparseError::DimensionMismatch)
}

///|
pub impl ComputeBackend for CoreSimdBackend with fn dot(
  self : CoreSimdBackend,
  x : Array[Double],
  y : Array[Double],
) -> Result[Double, @core.SparseError] {
  let _ = (self, x, y)
  Err(@core.SparseError::DimensionMismatch)
}

///|
pub impl ComputeBackend for CoreSimdBackend with fn axpy(
  self : CoreSimdBackend,
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  let _ = (self, alpha, x, y)
  Err(@core.SparseError::DimensionMismatch)
}

///|
pub impl ComputeBackend for CoreSimdBackend with fn norm2(
  self : CoreSimdBackend,
  x : Array[Double],
) -> Result[Double, @core.SparseError] {
  let _ = (self, x)
  Err(@core.SparseError::DimensionMismatch)
}

///|
/// Routing policy: preference, whether candidate results are verified against
/// the Portable scalar reference, minimum nnz for accelerated SpMV routing,
/// and whether the candidate requires verified 64-byte alignment.
pub(all) struct RouterPolicy {
  preference : BackendPreference
  verify_against_portable : Bool
  simd_min_nnz : Int32
  require_alignment_64 : Bool
}

///|
pub fn RouterPolicy::default() -> RouterPolicy {
  RouterPolicy::{
    preference: Auto,
    verify_against_portable: true,
    simd_min_nnz: 1,
    require_alignment_64: false,
  }
}

///|
pub fn RouterPolicy::portable_only() -> RouterPolicy {
  RouterPolicy::{
    preference: PortableOnly,
    verify_against_portable: true,
    simd_min_nnz: 1,
    require_alignment_64: false,
  }
}

///|
pub fn RouterPolicy::new(
  preference : BackendPreference,
  verify_against_portable : Bool,
  simd_min_nnz : Int32,
  require_alignment_64 : Bool,
) -> RouterPolicy {
  RouterPolicy::{
    preference,
    verify_against_portable,
    simd_min_nnz,
    require_alignment_64,
  }
}

///|
/// Diagnostic metadata for one routed call.  `fallback_reason` is non-empty
/// whenever a candidate was unavailable, unsupported, errored, or produced a
/// result inconsistent with the Portable scalar reference.
pub(all) struct BackendRouteInfo {
  operation : BackendOperation
  preferred : BackendPreference
  candidate : String
  used : String
  fallback_used : Bool
  fallback_reason : String
  consistency_checked : Bool
  consistent : Bool
}

///|
pub(all) struct BackendRouteResult[T] {
  info : BackendRouteInfo
  value : T
}

///|
/// Operation router with PortableScalarBackend fallback and consistency
/// verification.  Candidate backends are supplied as trait objects; no matrix
/// IDs or hard-coded matrix tables are used.
pub struct BackendRouter {
  portable : PortableScalarBackend
  policy : RouterPolicy
  capabilities : BackendCapabilities
  mut fallback_calls : Int64
  mut mismatch_count : Int64
}

///|
pub fn BackendRouter::new(policy : RouterPolicy) -> BackendRouter {
  BackendRouter::{
    portable: PortableScalarBackend::new(),
    policy,
    capabilities: probe_backend_capabilities(),
    fallback_calls: 0L,
    mismatch_count: 0L,
  }
}

///|
pub fn BackendRouter::default() -> BackendRouter {
  BackendRouter::new(RouterPolicy::default())
}

///|
pub fn BackendRouter::policy(self : BackendRouter) -> RouterPolicy {
  self.policy
}

///|
pub fn BackendRouter::capabilities(self : BackendRouter) -> BackendCapabilities {
  self.capabilities
}

///|
pub fn BackendRouter::fallback_calls(self : BackendRouter) -> Int64 {
  self.fallback_calls
}

///|
pub fn BackendRouter::mismatch_count(self : BackendRouter) -> Int64 {
  self.mismatch_count
}

///|
fn router_operation_label(operation : BackendOperation) -> String {
  match operation {
    Spmv => "spmv"
    SpgemmSymbolic => "spgemm_symbolic"
    SpgemmNumeric => "spgemm_numeric"
    Dot => "dot"
    Axpy => "axpy"
    Norm2 => "norm2"
  }
}

///|
fn router_should_try(
  self : BackendRouter,
  candidate : &ComputeBackend,
  operation : BackendOperation,
  nnz_hint : Int32,
) -> (Bool, String) {
  match self.policy.preference {
    PortableOnly => return (false, "routing preference is PortableOnly")
    _ => ()
  }
  if !ComputeBackend::supports(candidate, operation) {
    return (
      false,
      "candidate does not support \{router_operation_label(operation)}",
    )
  }
  let caps = ComputeBackend::backend_capabilities(candidate)
  if self.policy.require_alignment_64 && !caps.alignment_64 {
    return (false, "candidate lacks verified 64-byte alignment capability")
  }
  match operation {
    Spmv => {
      if !caps.simd_v128 {
        return (false, "candidate SIMD probe returned unavailable")
      }
      if nnz_hint < self.policy.simd_min_nnz {
        return (
          false,
          "matrix nnz \{nnz_hint} below routing threshold \{self.policy.simd_min_nnz}",
        )
      }
      (true, "")
    }
    _ => (true, "")
  }
}

///|
fn router_vectors_close(
  expected : Array[Double],
  actual : Array[Double],
) -> Bool {
  if expected.length() != actual.length() {
    return false
  }
  let mut scale = 1.0
  for value in expected {
    let magnitude = value.abs()
    if magnitude > scale {
      scale = magnitude
    }
  }
  let tolerance = scale * 1.0e-12
  for index = 0; index < expected.length(); index = index + 1 {
    let diff = (expected[index] - actual[index]).abs()
    if diff.is_nan() || diff > tolerance {
      return false
    }
  }
  true
}

///|
fn router_scalars_close(expected : Double, actual : Double) -> Bool {
  let scale = if expected.abs() > 1.0 { expected.abs() } else { 1.0 }
  let diff = (expected - actual).abs()
  !diff.is_nan() && diff <= scale * 1.0e-12
}

///|
fn router_patterns_equal(
  left : SpgemmSymbolicPattern,
  right : SpgemmSymbolicPattern,
) -> Bool {
  left.rows == right.rows &&
  left.cols == right.cols &&
  left.nnz == right.nnz &&
  left.row_ptr == right.row_ptr &&
  left.col_indices == right.col_indices
}

///|
fn router_matrices_close(
  expected : @core.SparseMatrix[Double],
  actual : @core.SparseMatrix[Double],
) -> Bool {
  if expected.cols != actual.cols ||
    expected.row_ptr.length() != actual.row_ptr.length() ||
    expected.values.length() != actual.values.length() {
    return false
  }
  if expected.row_ptr != actual.row_ptr ||
    expected.col_indices != actual.col_indices {
    return false
  }
  for index = 0; index < expected.values.length(); index = index + 1 {
    if !router_scalars_close(expected.values[index], actual.values[index]) {
      return false
    }
  }
  true
}

///|
fn router_info(
  operation : BackendOperation,
  preference : BackendPreference,
  candidate : String,
  used : String,
  fallback_used : Bool,
  fallback_reason : String,
  consistency_checked : Bool,
  consistent : Bool,
) -> BackendRouteInfo {
  BackendRouteInfo::{
    operation,
    preferred: preference,
    candidate,
    used,
    fallback_used,
    fallback_reason,
    consistency_checked,
    consistent,
  }
}

///|
pub fn BackendRouter::route_spmv(
  self : BackendRouter,
  candidate : &ComputeBackend,
  a : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[BackendRouteResult[Array[Double]], @core.SparseError] {
  let portable_value = match ComputeBackend::spmv(self.portable, a, x) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let candidate_name = ComputeBackend::backend_name(candidate)
  let nnz_hint = a.values.length()
  let (should_try, reason) = router_should_try(self, candidate, Spmv, nnz_hint)
  if !should_try {
    self.fallback_calls = self.fallback_calls + 1
    return Ok(BackendRouteResult::{
      info: router_info(
        Spmv,
        self.policy.preference,
        candidate_name,
        "portable_scalar",
        true,
        reason,
        false,
        true,
      ),
      value: portable_value,
    })
  }
  match ComputeBackend::spmv(candidate, a, x) {
    Err(error) => {
      self.fallback_calls = self.fallback_calls + 1
      Ok(BackendRouteResult::{
        info: router_info(
          Spmv,
          self.policy.preference,
          candidate_name,
          "portable_scalar",
          true,
          "candidate error: \{backend_error_label(error)}",
          false,
          true,
        ),
        value: portable_value,
      })
    }
    Ok(candidate_value) => {
      let checked = self.policy.verify_against_portable
      let consistent = if checked {
        router_vectors_close(portable_value, candidate_value)
      } else {
        true
      }
      if !consistent {
        self.mismatch_count = self.mismatch_count + 1
        self.fallback_calls = self.fallback_calls + 1
        Ok(BackendRouteResult::{
          info: router_info(
            Spmv,
            self.policy.preference,
            candidate_name,
            "portable_scalar",
            true,
            "candidate result inconsistent with portable scalar reference",
            true,
            false,
          ),
          value: portable_value,
        })
      } else {
        Ok(BackendRouteResult::{
          info: router_info(
            Spmv,
            self.policy.preference,
            candidate_name,
            candidate_name,
            false,
            "",
            checked,
            true,
          ),
          value: candidate_value,
        })
      }
    }
  }
}

///|
pub fn BackendRouter::route_spmv_auto(
  self : BackendRouter,
  a : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[BackendRouteResult[Array[Double]], @core.SparseError] {
  let candidate = CoreSimdBackend::new()
  let candidate_ref : &ComputeBackend = candidate as &ComputeBackend
  BackendRouter::route_spmv(self, candidate_ref, a, x)
}

///|
pub fn BackendRouter::route_spgemm_symbolic(
  self : BackendRouter,
  candidate : &ComputeBackend,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[BackendRouteResult[SpgemmSymbolicPattern], @core.SparseError] {
  let portable_value = match
    ComputeBackend::spgemm_symbolic(self.portable, a, b) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let candidate_name = ComputeBackend::backend_name(candidate)
  let (should_try, reason) = router_should_try(
    self,
    candidate,
    SpgemmSymbolic,
    a.values.length(),
  )
  if !should_try {
    self.fallback_calls = self.fallback_calls + 1
    return Ok(BackendRouteResult::{
      info: router_info(
        SpgemmSymbolic,
        self.policy.preference,
        candidate_name,
        "portable_scalar",
        true,
        reason,
        false,
        true,
      ),
      value: portable_value,
    })
  }
  match ComputeBackend::spgemm_symbolic(candidate, a, b) {
    Err(error) => {
      self.fallback_calls = self.fallback_calls + 1
      Ok(BackendRouteResult::{
        info: router_info(
          SpgemmSymbolic,
          self.policy.preference,
          candidate_name,
          "portable_scalar",
          true,
          "candidate error: \{backend_error_label(error)}",
          false,
          true,
        ),
        value: portable_value,
      })
    }
    Ok(candidate_value) => {
      let checked = self.policy.verify_against_portable
      let consistent = if checked {
        router_patterns_equal(portable_value, candidate_value)
      } else {
        true
      }
      if !consistent {
        self.mismatch_count = self.mismatch_count + 1
        self.fallback_calls = self.fallback_calls + 1
        Ok(BackendRouteResult::{
          info: router_info(
            SpgemmSymbolic,
            self.policy.preference,
            candidate_name,
            "portable_scalar",
            true,
            "candidate result inconsistent with portable scalar reference",
            true,
            false,
          ),
          value: portable_value,
        })
      } else {
        Ok(BackendRouteResult::{
          info: router_info(
            SpgemmSymbolic,
            self.policy.preference,
            candidate_name,
            candidate_name,
            false,
            "",
            checked,
            true,
          ),
          value: candidate_value,
        })
      }
    }
  }
}

///|
pub fn BackendRouter::route_spgemm_numeric(
  self : BackendRouter,
  candidate : &ComputeBackend,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[BackendRouteResult[@core.SparseMatrix[Double]], @core.SparseError] {
  let portable_value = match
    ComputeBackend::spgemm_numeric(self.portable, a, b) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let candidate_name = ComputeBackend::backend_name(candidate)
  let (should_try, reason) = router_should_try(
    self,
    candidate,
    SpgemmNumeric,
    a.values.length(),
  )
  if !should_try {
    self.fallback_calls = self.fallback_calls + 1
    return Ok(BackendRouteResult::{
      info: router_info(
        SpgemmNumeric,
        self.policy.preference,
        candidate_name,
        "portable_scalar",
        true,
        reason,
        false,
        true,
      ),
      value: portable_value,
    })
  }
  match ComputeBackend::spgemm_numeric(candidate, a, b) {
    Err(error) => {
      self.fallback_calls = self.fallback_calls + 1
      Ok(BackendRouteResult::{
        info: router_info(
          SpgemmNumeric,
          self.policy.preference,
          candidate_name,
          "portable_scalar",
          true,
          "candidate error: \{backend_error_label(error)}",
          false,
          true,
        ),
        value: portable_value,
      })
    }
    Ok(candidate_value) => {
      let checked = self.policy.verify_against_portable
      let consistent = if checked {
        router_matrices_close(portable_value, candidate_value)
      } else {
        true
      }
      if !consistent {
        self.mismatch_count = self.mismatch_count + 1
        self.fallback_calls = self.fallback_calls + 1
        Ok(BackendRouteResult::{
          info: router_info(
            SpgemmNumeric,
            self.policy.preference,
            candidate_name,
            "portable_scalar",
            true,
            "candidate result inconsistent with portable scalar reference",
            true,
            false,
          ),
          value: portable_value,
        })
      } else {
        Ok(BackendRouteResult::{
          info: router_info(
            SpgemmNumeric,
            self.policy.preference,
            candidate_name,
            candidate_name,
            false,
            "",
            checked,
            true,
          ),
          value: candidate_value,
        })
      }
    }
  }
}

///|
pub fn BackendRouter::route_dot(
  self : BackendRouter,
  candidate : &ComputeBackend,
  x : Array[Double],
  y : Array[Double],
) -> Result[BackendRouteResult[Double], @core.SparseError] {
  let portable_value = match ComputeBackend::dot(self.portable, x, y) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let candidate_name = ComputeBackend::backend_name(candidate)
  let (should_try, reason) = router_should_try(self, candidate, Dot, x.length())
  if !should_try {
    self.fallback_calls = self.fallback_calls + 1
    return Ok(BackendRouteResult::{
      info: router_info(
        Dot,
        self.policy.preference,
        candidate_name,
        "portable_scalar",
        true,
        reason,
        false,
        true,
      ),
      value: portable_value,
    })
  }
  match ComputeBackend::dot(candidate, x, y) {
    Err(error) => {
      self.fallback_calls = self.fallback_calls + 1
      Ok(BackendRouteResult::{
        info: router_info(
          Dot,
          self.policy.preference,
          candidate_name,
          "portable_scalar",
          true,
          "candidate error: \{backend_error_label(error)}",
          false,
          true,
        ),
        value: portable_value,
      })
    }
    Ok(candidate_value) => {
      let checked = self.policy.verify_against_portable
      let consistent = if checked {
        router_scalars_close(portable_value, candidate_value)
      } else {
        true
      }
      if !consistent {
        self.mismatch_count = self.mismatch_count + 1
        self.fallback_calls = self.fallback_calls + 1
        Ok(BackendRouteResult::{
          info: router_info(
            Dot,
            self.policy.preference,
            candidate_name,
            "portable_scalar",
            true,
            "candidate result inconsistent with portable scalar reference",
            true,
            false,
          ),
          value: portable_value,
        })
      } else {
        Ok(BackendRouteResult::{
          info: router_info(
            Dot,
            self.policy.preference,
            candidate_name,
            candidate_name,
            false,
            "",
            checked,
            true,
          ),
          value: candidate_value,
        })
      }
    }
  }
}

///|
pub fn BackendRouter::route_axpy(
  self : BackendRouter,
  candidate : &ComputeBackend,
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
) -> Result[BackendRouteResult[Array[Double]], @core.SparseError] {
  let portable_value = match ComputeBackend::axpy(self.portable, alpha, x, y) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let candidate_name = ComputeBackend::backend_name(candidate)
  let (should_try, reason) = router_should_try(
    self,
    candidate,
    Axpy,
    x.length(),
  )
  if !should_try {
    self.fallback_calls = self.fallback_calls + 1
    return Ok(BackendRouteResult::{
      info: router_info(
        Axpy,
        self.policy.preference,
        candidate_name,
        "portable_scalar",
        true,
        reason,
        false,
        true,
      ),
      value: portable_value,
    })
  }
  match ComputeBackend::axpy(candidate, alpha, x, y) {
    Err(error) => {
      self.fallback_calls = self.fallback_calls + 1
      Ok(BackendRouteResult::{
        info: router_info(
          Axpy,
          self.policy.preference,
          candidate_name,
          "portable_scalar",
          true,
          "candidate error: \{backend_error_label(error)}",
          false,
          true,
        ),
        value: portable_value,
      })
    }
    Ok(candidate_value) => {
      let checked = self.policy.verify_against_portable
      let consistent = if checked {
        router_vectors_close(portable_value, candidate_value)
      } else {
        true
      }
      if !consistent {
        self.mismatch_count = self.mismatch_count + 1
        self.fallback_calls = self.fallback_calls + 1
        Ok(BackendRouteResult::{
          info: router_info(
            Axpy,
            self.policy.preference,
            candidate_name,
            "portable_scalar",
            true,
            "candidate result inconsistent with portable scalar reference",
            true,
            false,
          ),
          value: portable_value,
        })
      } else {
        Ok(BackendRouteResult::{
          info: router_info(
            Axpy,
            self.policy.preference,
            candidate_name,
            candidate_name,
            false,
            "",
            checked,
            true,
          ),
          value: candidate_value,
        })
      }
    }
  }
}

///|
pub fn BackendRouter::route_norm2(
  self : BackendRouter,
  candidate : &ComputeBackend,
  x : Array[Double],
) -> Result[BackendRouteResult[Double], @core.SparseError] {
  let portable_value = match ComputeBackend::norm2(self.portable, x) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let candidate_name = ComputeBackend::backend_name(candidate)
  let (should_try, reason) = router_should_try(
    self,
    candidate,
    Norm2,
    x.length(),
  )
  if !should_try {
    self.fallback_calls = self.fallback_calls + 1
    return Ok(BackendRouteResult::{
      info: router_info(
        Norm2,
        self.policy.preference,
        candidate_name,
        "portable_scalar",
        true,
        reason,
        false,
        true,
      ),
      value: portable_value,
    })
  }
  match ComputeBackend::norm2(candidate, x) {
    Err(error) => {
      self.fallback_calls = self.fallback_calls + 1
      Ok(BackendRouteResult::{
        info: router_info(
          Norm2,
          self.policy.preference,
          candidate_name,
          "portable_scalar",
          true,
          "candidate error: \{backend_error_label(error)}",
          false,
          true,
        ),
        value: portable_value,
      })
    }
    Ok(candidate_value) => {
      let checked = self.policy.verify_against_portable
      let consistent = if checked {
        router_scalars_close(portable_value, candidate_value)
      } else {
        true
      }
      if !consistent {
        self.mismatch_count = self.mismatch_count + 1
        self.fallback_calls = self.fallback_calls + 1
        Ok(BackendRouteResult::{
          info: router_info(
            Norm2,
            self.policy.preference,
            candidate_name,
            "portable_scalar",
            true,
            "candidate result inconsistent with portable scalar reference",
            true,
            false,
          ),
          value: portable_value,
        })
      } else {
        Ok(BackendRouteResult::{
          info: router_info(
            Norm2,
            self.policy.preference,
            candidate_name,
            candidate_name,
            false,
            "",
            checked,
            true,
          ),
          value: candidate_value,
        })
      }
    }
  }
}

///|
/// Full A2 hero backend implementing all `ComputeBackend` operations through
/// `HeroKernelEngine` (aligned SELL/BSR/CSR SpMV, two-phase SpGEMM and vector
/// kernels).
pub struct HeroKernelBackend {
  engine : HeroKernelEngine
}

///|
pub fn HeroKernelBackend::new() -> HeroKernelBackend {
  HeroKernelBackend::{ engine: HeroKernelEngine::new(), }
}

///|
pub fn HeroKernelBackend::with_config(
  config : HeroKernelConfig,
) -> HeroKernelBackend {
  HeroKernelBackend::{ engine: HeroKernelEngine::with_config(config), }
}

///|
pub fn HeroKernelBackend::engine(self : HeroKernelBackend) -> HeroKernelEngine {
  self.engine
}

///|
pub fn HeroKernelBackend::capabilities() -> HeroCapabilities {
  probe_hero_capabilities()
}

///|
pub impl ComputeBackend for HeroKernelBackend with fn backend_name(
  self : HeroKernelBackend,
) -> String {
  let _ = self
  "hero_kernel_backend"
}

///|
pub impl ComputeBackend for HeroKernelBackend with fn backend_capabilities(
  self : HeroKernelBackend,
) -> BackendCapabilities {
  let _ = self
  probe_backend_capabilities()
}

///|
pub impl ComputeBackend for HeroKernelBackend with fn supports(
  self : HeroKernelBackend,
  operation : BackendOperation,
) -> Bool {
  let _ = (self, operation)
  true
}

///|
pub impl ComputeBackend for HeroKernelBackend with fn spmv(
  self : HeroKernelBackend,
  a : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  match self.engine.spmv_auto(a, x) {
    Ok(result) => Ok(result.value)
    Err(error) => Err(error)
  }
}

///|
pub impl ComputeBackend for HeroKernelBackend with fn spgemm_symbolic(
  self : HeroKernelBackend,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[SpgemmSymbolicPattern, @core.SparseError] {
  match self.engine.spgemm_symbolic(a, b) {
    Ok(result) => Ok(result.value)
    Err(error) => Err(error)
  }
}

///|
pub impl ComputeBackend for HeroKernelBackend with fn spgemm_numeric(
  self : HeroKernelBackend,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
) -> Result[@core.SparseMatrix[Double], @core.SparseError] {
  match self.engine.spgemm_numeric(a, b) {
    Ok(result) => Ok(result.value)
    Err(error) => Err(error)
  }
}

///|
pub impl ComputeBackend for HeroKernelBackend with fn dot(
  self : HeroKernelBackend,
  x : Array[Double],
  y : Array[Double],
) -> Result[Double, @core.SparseError] {
  match self.engine.dot(x, y) {
    Ok(result) => Ok(result.value)
    Err(error) => Err(error)
  }
}

///|
pub impl ComputeBackend for HeroKernelBackend with fn axpy(
  self : HeroKernelBackend,
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
) -> Result[Array[Double], @core.SparseError] {
  match self.engine.axpy(alpha, x, y) {
    Ok(result) => Ok(result.value)
    Err(error) => Err(error)
  }
}

///|
pub impl ComputeBackend for HeroKernelBackend with fn norm2(
  self : HeroKernelBackend,
  x : Array[Double],
) -> Result[Double, @core.SparseError] {
  match self.engine.norm2(x) {
    Ok(result) => Ok(result.value)
    Err(error) => Err(error)
  }
}

///|
pub(all) struct HeroCapabilities {
  target : String
  simd_v128 : Bool
  native_thread_pool : Bool
  native_pool_max_threads : Int32
  native_pool_probe_ok : Bool
  native_pool_probe_threads : Int32
  native_pool_probe_chunks : Int32
  native_pool_probe_active_workers : Int32
  alignment_64 : Bool
  wasm_target : Bool
  wasm_v128 : Bool
  wasm_worker_available : Bool
  wasm_shared_array_buffer : Bool
  wasm_worker : Bool
  wasm_atomics : Bool
  wasm_fallback_reason : String
  detail : String
}

///|
/// Performs a real parallel functional probe of the native worker pool (unless
/// non-native) and combines SIMD, alignment and Wasm Worker/SAB capability
/// evidence.
pub fn probe_hero_capabilities() -> HeroCapabilities {
  let target = backend_target_name()
  let simd = backend_probe_simd_v128()
  let alignment = alignment_target_supports_pointer_alignment()
  let wasm_caps = probe_wasm_worker_capabilities()
  let native_supported = parallel_target_is_native()
  let max_threads = parallel_max_threads()
  let mut probe_ok = false
  let mut probe_threads = 1
  let mut probe_chunks = 0
  let mut probe_active = 0
  if native_supported {
    let n = 8192
    let x = Array::makei(n, i => (i % 13 - 6).to_double())
    let y = Array::makei(n, i => (i % 7 - 3).to_double())
    let want_threads = if max_threads >= 4 { 4 } else { max_threads }
    let config = HeroKernelConfig::default()
      .with_threads(want_threads)
      .with_min_parallel_work(1L)
      .with_min_simd_work(1)
      .with_deterministic(true)
    let engine = HeroKernelEngine::with_config(config)
    match engine.dot(x, y) {
      Ok(result) => {
        let expected = @core.kernel_dot_range_scalar(x, y, 0, n)
        let scale = if expected.abs() > 1.0 { expected.abs() } else { 1.0 }
        let value_ok = (result.value - expected).abs() <= scale * 1.0e-9
        probe_threads = result.report.effective_threads
        probe_chunks = result.report.chunk_count
        let stats = parallel_stats()
        probe_active = stats.active_workers
        probe_ok = value_ok && probe_threads > 1 && probe_chunks > 1
      }
      Err(_) => ()
    }
  }
  let detail = if native_supported {
    "native SIMD probe=\{simd}; thread pool max=\{max_threads}, probe effective_threads=\{probe_threads}, chunks=\{probe_chunks}, active_workers=\{probe_active}, probe_ok=\{probe_ok}; alignment_64=\{alignment}"
  } else if wasm_caps.wasm_target {
    "wasm-like target SIMD=\{simd}; Wasm worker available=\{wasm_caps.available}; fallback=\{wasm_caps.reason}"
  } else {
    "target=\{target}; SIMD=\{simd}; alignment_64=\{alignment}"
  }
  HeroCapabilities::{
    target,
    simd_v128: simd,
    native_thread_pool: native_supported,
    native_pool_max_threads: max_threads,
    native_pool_probe_ok: probe_ok,
    native_pool_probe_threads: probe_threads,
    native_pool_probe_chunks: probe_chunks,
    native_pool_probe_active_workers: probe_active,
    alignment_64: alignment,
    wasm_target: wasm_caps.wasm_target,
    wasm_v128: wasm_caps.v128_simd,
    wasm_worker_available: wasm_caps.available,
    wasm_shared_array_buffer: wasm_caps.shared_array_buffer,
    wasm_worker: wasm_caps.worker,
    wasm_atomics: wasm_caps.atomics,
    wasm_fallback_reason: wasm_caps.reason,
    detail,
  }
}

///|
fn router_vectors_close_tolerance(
  expected : Array[Double],
  actual : Array[Double],
  tolerance : Double,
) -> Bool {
  if expected.length() != actual.length() {
    return false
  }
  let tol = if tolerance.is_nan() || tolerance < 0.0 {
    1.0e-12
  } else {
    tolerance
  }
  let mut scale = 1.0
  for value in expected {
    let magnitude = value.abs()
    if magnitude > scale {
      scale = magnitude
    }
  }
  for index = 0; index < expected.length(); index = index + 1 {
    let diff = (expected[index] - actual[index]).abs()
    if diff.is_nan() || diff > scale * tol {
      return false
    }
  }
  true
}

///|
fn router_scalars_close_tolerance(
  expected : Double,
  actual : Double,
  tolerance : Double,
) -> Bool {
  let tol = if tolerance.is_nan() || tolerance < 0.0 {
    1.0e-12
  } else {
    tolerance
  }
  let scale = if expected.abs() > 1.0 { expected.abs() } else { 1.0 }
  let diff = (expected - actual).abs()
  !diff.is_nan() && diff <= scale * tol
}

///|
fn router_matrices_close_tolerance(
  expected : @core.SparseMatrix[Double],
  actual : @core.SparseMatrix[Double],
  tolerance : Double,
) -> Bool {
  if expected.cols != actual.cols ||
    expected.row_ptr.length() != actual.row_ptr.length() ||
    expected.values.length() != actual.values.length() {
    return false
  }
  if expected.row_ptr != actual.row_ptr ||
    expected.col_indices != actual.col_indices {
    return false
  }
  for index = 0; index < expected.values.length(); index = index + 1 {
    if !router_scalars_close_tolerance(
        expected.values[index],
        actual.values[index],
        tolerance,
      ) {
      return false
    }
  }
  true
}

///|
pub fn BackendRouter::route_spmv_hero(
  self : BackendRouter,
  a : @core.SparseMatrix[Double],
  x : Array[Double],
  tolerance~ : Double = 1.0e-10,
  deterministic~ : Bool = true,
) -> Result[BackendRouteResult[Array[Double]], @core.SparseError] {
  let portable_value = match ComputeBackend::spmv(self.portable, a, x) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let config = HeroKernelConfig::default()
    .with_tolerance(tolerance)
    .with_deterministic(deterministic)
  let candidate = HeroKernelBackend::with_config(config)
  let candidate_ref : &ComputeBackend = candidate as &ComputeBackend
  let candidate_name = ComputeBackend::backend_name(candidate_ref)
  let (should_try, reason) = router_should_try(
    self,
    candidate_ref,
    Spmv,
    a.values.length(),
  )
  if !should_try {
    self.fallback_calls = self.fallback_calls + 1L
    return Ok(BackendRouteResult::{
      info: router_info(
        Spmv,
        self.policy.preference,
        candidate_name,
        "portable_scalar",
        true,
        reason,
        false,
        true,
      ),
      value: portable_value,
    })
  }
  match ComputeBackend::spmv(candidate_ref, a, x) {
    Err(error) => {
      self.fallback_calls = self.fallback_calls + 1L
      Ok(BackendRouteResult::{
        info: router_info(
          Spmv,
          self.policy.preference,
          candidate_name,
          "portable_scalar",
          true,
          "candidate error: \{backend_error_label(error)}",
          false,
          true,
        ),
        value: portable_value,
      })
    }
    Ok(candidate_value) => {
      let checked = self.policy.verify_against_portable
      let consistent = if checked {
        router_vectors_close_tolerance(
          portable_value, candidate_value, tolerance,
        )
      } else {
        true
      }
      if !consistent {
        self.mismatch_count = self.mismatch_count + 1L
        self.fallback_calls = self.fallback_calls + 1L
        Ok(BackendRouteResult::{
          info: router_info(
            Spmv,
            self.policy.preference,
            candidate_name,
            "portable_scalar",
            true,
            "candidate result inconsistent with portable scalar reference (tolerance=\{tolerance})",
            true,
            false,
          ),
          value: portable_value,
        })
      } else {
        Ok(BackendRouteResult::{
          info: router_info(
            Spmv,
            self.policy.preference,
            candidate_name,
            candidate_name,
            false,
            "",
            checked,
            true,
          ),
          value: candidate_value,
        })
      }
    }
  }
}

///|
pub fn BackendRouter::route_spgemm_symbolic_hero(
  self : BackendRouter,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
  tolerance~ : Double = 1.0e-10,
  deterministic~ : Bool = true,
) -> Result[BackendRouteResult[SpgemmSymbolicPattern], @core.SparseError] {
  let portable_value = match
    ComputeBackend::spgemm_symbolic(self.portable, a, b) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let config = HeroKernelConfig::default()
    .with_tolerance(tolerance)
    .with_deterministic(deterministic)
  let candidate = HeroKernelBackend::with_config(config)
  let candidate_ref : &ComputeBackend = candidate as &ComputeBackend
  let candidate_name = ComputeBackend::backend_name(candidate_ref)
  let (should_try, reason) = router_should_try(
    self,
    candidate_ref,
    SpgemmSymbolic,
    a.values.length(),
  )
  if !should_try {
    self.fallback_calls = self.fallback_calls + 1L
    return Ok(BackendRouteResult::{
      info: router_info(
        SpgemmSymbolic,
        self.policy.preference,
        candidate_name,
        "portable_scalar",
        true,
        reason,
        false,
        true,
      ),
      value: portable_value,
    })
  }
  match ComputeBackend::spgemm_symbolic(candidate_ref, a, b) {
    Err(error) => {
      self.fallback_calls = self.fallback_calls + 1L
      Ok(BackendRouteResult::{
        info: router_info(
          SpgemmSymbolic,
          self.policy.preference,
          candidate_name,
          "portable_scalar",
          true,
          "candidate error: \{backend_error_label(error)}",
          false,
          true,
        ),
        value: portable_value,
      })
    }
    Ok(candidate_value) => {
      let checked = self.policy.verify_against_portable
      let consistent = if checked {
        router_patterns_equal(portable_value, candidate_value)
      } else {
        true
      }
      if !consistent {
        self.mismatch_count = self.mismatch_count + 1L
        self.fallback_calls = self.fallback_calls + 1L
        Ok(BackendRouteResult::{
          info: router_info(
            SpgemmSymbolic,
            self.policy.preference,
            candidate_name,
            "portable_scalar",
            true,
            "candidate symbolic pattern inconsistent with portable reference",
            true,
            false,
          ),
          value: portable_value,
        })
      } else {
        Ok(BackendRouteResult::{
          info: router_info(
            SpgemmSymbolic,
            self.policy.preference,
            candidate_name,
            candidate_name,
            false,
            "",
            checked,
            true,
          ),
          value: candidate_value,
        })
      }
    }
  }
}

///|
pub fn BackendRouter::route_spgemm_numeric_hero(
  self : BackendRouter,
  a : @core.SparseMatrix[Double],
  b : @core.SparseMatrix[Double],
  tolerance~ : Double = 1.0e-10,
  deterministic~ : Bool = true,
) -> Result[BackendRouteResult[@core.SparseMatrix[Double]], @core.SparseError] {
  let portable_value = match
    ComputeBackend::spgemm_numeric(self.portable, a, b) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let config = HeroKernelConfig::default()
    .with_tolerance(tolerance)
    .with_deterministic(deterministic)
  let candidate = HeroKernelBackend::with_config(config)
  let candidate_ref : &ComputeBackend = candidate as &ComputeBackend
  let candidate_name = ComputeBackend::backend_name(candidate_ref)
  let (should_try, reason) = router_should_try(
    self,
    candidate_ref,
    SpgemmNumeric,
    a.values.length(),
  )
  if !should_try {
    self.fallback_calls = self.fallback_calls + 1L
    return Ok(BackendRouteResult::{
      info: router_info(
        SpgemmNumeric,
        self.policy.preference,
        candidate_name,
        "portable_scalar",
        true,
        reason,
        false,
        true,
      ),
      value: portable_value,
    })
  }
  match ComputeBackend::spgemm_numeric(candidate_ref, a, b) {
    Err(error) => {
      self.fallback_calls = self.fallback_calls + 1L
      Ok(BackendRouteResult::{
        info: router_info(
          SpgemmNumeric,
          self.policy.preference,
          candidate_name,
          "portable_scalar",
          true,
          "candidate error: \{backend_error_label(error)}",
          false,
          true,
        ),
        value: portable_value,
      })
    }
    Ok(candidate_value) => {
      let checked = self.policy.verify_against_portable
      let consistent = if checked {
        router_matrices_close_tolerance(
          portable_value, candidate_value, tolerance,
        )
      } else {
        true
      }
      if !consistent {
        self.mismatch_count = self.mismatch_count + 1L
        self.fallback_calls = self.fallback_calls + 1L
        Ok(BackendRouteResult::{
          info: router_info(
            SpgemmNumeric,
            self.policy.preference,
            candidate_name,
            "portable_scalar",
            true,
            "candidate result inconsistent with portable scalar reference (tolerance=\{tolerance})",
            true,
            false,
          ),
          value: portable_value,
        })
      } else {
        Ok(BackendRouteResult::{
          info: router_info(
            SpgemmNumeric,
            self.policy.preference,
            candidate_name,
            candidate_name,
            false,
            "",
            checked,
            true,
          ),
          value: candidate_value,
        })
      }
    }
  }
}

///|
pub fn BackendRouter::route_dot_hero(
  self : BackendRouter,
  x : Array[Double],
  y : Array[Double],
  tolerance~ : Double = 1.0e-10,
  deterministic~ : Bool = true,
) -> Result[BackendRouteResult[Double], @core.SparseError] {
  let portable_value = match ComputeBackend::dot(self.portable, x, y) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let config = HeroKernelConfig::default()
    .with_tolerance(tolerance)
    .with_deterministic(deterministic)
  let candidate = HeroKernelBackend::with_config(config)
  let candidate_ref : &ComputeBackend = candidate as &ComputeBackend
  let candidate_name = ComputeBackend::backend_name(candidate_ref)
  let (should_try, reason) = router_should_try(
    self,
    candidate_ref,
    Dot,
    x.length(),
  )
  if !should_try {
    self.fallback_calls = self.fallback_calls + 1L
    return Ok(BackendRouteResult::{
      info: router_info(
        Dot,
        self.policy.preference,
        candidate_name,
        "portable_scalar",
        true,
        reason,
        false,
        true,
      ),
      value: portable_value,
    })
  }
  match ComputeBackend::dot(candidate_ref, x, y) {
    Err(error) => {
      self.fallback_calls = self.fallback_calls + 1L
      Ok(BackendRouteResult::{
        info: router_info(
          Dot,
          self.policy.preference,
          candidate_name,
          "portable_scalar",
          true,
          "candidate error: \{backend_error_label(error)}",
          false,
          true,
        ),
        value: portable_value,
      })
    }
    Ok(candidate_value) => {
      let checked = self.policy.verify_against_portable
      let consistent = if checked {
        router_scalars_close_tolerance(
          portable_value, candidate_value, tolerance,
        )
      } else {
        true
      }
      if !consistent {
        self.mismatch_count = self.mismatch_count + 1L
        self.fallback_calls = self.fallback_calls + 1L
        Ok(BackendRouteResult::{
          info: router_info(
            Dot,
            self.policy.preference,
            candidate_name,
            "portable_scalar",
            true,
            "candidate result inconsistent with portable scalar reference (tolerance=\{tolerance})",
            true,
            false,
          ),
          value: portable_value,
        })
      } else {
        Ok(BackendRouteResult::{
          info: router_info(
            Dot,
            self.policy.preference,
            candidate_name,
            candidate_name,
            false,
            "",
            checked,
            true,
          ),
          value: candidate_value,
        })
      }
    }
  }
}

///|
pub fn BackendRouter::route_axpy_hero(
  self : BackendRouter,
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
  tolerance~ : Double = 1.0e-10,
  deterministic~ : Bool = true,
) -> Result[BackendRouteResult[Array[Double]], @core.SparseError] {
  let portable_value = match ComputeBackend::axpy(self.portable, alpha, x, y) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let config = HeroKernelConfig::default()
    .with_tolerance(tolerance)
    .with_deterministic(deterministic)
  let candidate = HeroKernelBackend::with_config(config)
  let candidate_ref : &ComputeBackend = candidate as &ComputeBackend
  let candidate_name = ComputeBackend::backend_name(candidate_ref)
  let (should_try, reason) = router_should_try(
    self,
    candidate_ref,
    Axpy,
    x.length(),
  )
  if !should_try {
    self.fallback_calls = self.fallback_calls + 1L
    return Ok(BackendRouteResult::{
      info: router_info(
        Axpy,
        self.policy.preference,
        candidate_name,
        "portable_scalar",
        true,
        reason,
        false,
        true,
      ),
      value: portable_value,
    })
  }
  match ComputeBackend::axpy(candidate_ref, alpha, x, y) {
    Err(error) => {
      self.fallback_calls = self.fallback_calls + 1L
      Ok(BackendRouteResult::{
        info: router_info(
          Axpy,
          self.policy.preference,
          candidate_name,
          "portable_scalar",
          true,
          "candidate error: \{backend_error_label(error)}",
          false,
          true,
        ),
        value: portable_value,
      })
    }
    Ok(candidate_value) => {
      let checked = self.policy.verify_against_portable
      let consistent = if checked {
        router_vectors_close_tolerance(
          portable_value, candidate_value, tolerance,
        )
      } else {
        true
      }
      if !consistent {
        self.mismatch_count = self.mismatch_count + 1L
        self.fallback_calls = self.fallback_calls + 1L
        Ok(BackendRouteResult::{
          info: router_info(
            Axpy,
            self.policy.preference,
            candidate_name,
            "portable_scalar",
            true,
            "candidate result inconsistent with portable scalar reference (tolerance=\{tolerance})",
            true,
            false,
          ),
          value: portable_value,
        })
      } else {
        Ok(BackendRouteResult::{
          info: router_info(
            Axpy,
            self.policy.preference,
            candidate_name,
            candidate_name,
            false,
            "",
            checked,
            true,
          ),
          value: candidate_value,
        })
      }
    }
  }
}

///|
pub fn BackendRouter::route_norm2_hero(
  self : BackendRouter,
  x : Array[Double],
  tolerance~ : Double = 1.0e-10,
  deterministic~ : Bool = true,
) -> Result[BackendRouteResult[Double], @core.SparseError] {
  let portable_value = match ComputeBackend::norm2(self.portable, x) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let config = HeroKernelConfig::default()
    .with_tolerance(tolerance)
    .with_deterministic(deterministic)
  let candidate = HeroKernelBackend::with_config(config)
  let candidate_ref : &ComputeBackend = candidate as &ComputeBackend
  let candidate_name = ComputeBackend::backend_name(candidate_ref)
  let (should_try, reason) = router_should_try(
    self,
    candidate_ref,
    Norm2,
    x.length(),
  )
  if !should_try {
    self.fallback_calls = self.fallback_calls + 1L
    return Ok(BackendRouteResult::{
      info: router_info(
        Norm2,
        self.policy.preference,
        candidate_name,
        "portable_scalar",
        true,
        reason,
        false,
        true,
      ),
      value: portable_value,
    })
  }
  match ComputeBackend::norm2(candidate_ref, x) {
    Err(error) => {
      self.fallback_calls = self.fallback_calls + 1L
      Ok(BackendRouteResult::{
        info: router_info(
          Norm2,
          self.policy.preference,
          candidate_name,
          "portable_scalar",
          true,
          "candidate error: \{backend_error_label(error)}",
          false,
          true,
        ),
        value: portable_value,
      })
    }
    Ok(candidate_value) => {
      let checked = self.policy.verify_against_portable
      let consistent = if checked {
        router_scalars_close_tolerance(
          portable_value, candidate_value, tolerance,
        )
      } else {
        true
      }
      if !consistent {
        self.mismatch_count = self.mismatch_count + 1L
        self.fallback_calls = self.fallback_calls + 1L
        Ok(BackendRouteResult::{
          info: router_info(
            Norm2,
            self.policy.preference,
            candidate_name,
            "portable_scalar",
            true,
            "candidate result inconsistent with portable scalar reference (tolerance=\{tolerance})",
            true,
            false,
          ),
          value: portable_value,
        })
      } else {
        Ok(BackendRouteResult::{
          info: router_info(
            Norm2,
            self.policy.preference,
            candidate_name,
            candidate_name,
            false,
            "",
            checked,
            true,
          ),
          value: candidate_value,
        })
      }
    }
  }
}
