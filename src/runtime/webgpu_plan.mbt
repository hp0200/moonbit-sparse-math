///|
/// A4 WebGPU optional offload planning: deterministic WGSL generation, storage
/// buffer layout sizing, compute dispatch planning and tolerance readback
/// checks. All planning and shader text generation happens in MoonBit; the JS
/// host bridge only submits the generated WGSL and buffers to WebGPU.

///|
#derive(Eq, Debug)
pub(all) enum WebGpuOperation {
  WebGpuSpmvCsr
  WebGpuDot
  WebGpuAxpy
  WebGpuNorm2
  WebGpuPreconditionerApply
}

///|
pub fn WebGpuOperation::name(self : WebGpuOperation) -> String {
  match self {
    WebGpuSpmvCsr => "spmv_csr"
    WebGpuDot => "dot"
    WebGpuAxpy => "axpy"
    WebGpuNorm2 => "norm2"
    WebGpuPreconditionerApply => "preconditioner_apply"
  }
}

///|
pub(all) struct WebGpuBufferBinding {
  name : String
  element_type : String
  element_bytes : Int32
  element_count : Int32
  byte_size : Int64
  read_only : Bool
}

///|
pub(all) struct WebGpuBufferLayout {
  bindings : Array[WebGpuBufferBinding]
  total_bytes : Int64
  alignment_bytes : Int32
  uses_f32_storage : Bool
}

///|
pub fn WebGpuBufferLayout::binding(
  self : WebGpuBufferLayout,
  name : String,
) -> WebGpuBufferBinding? {
  for binding in self.bindings {
    if binding.name == name {
      return Some(binding)
    }
  }
  None
}

///|
pub(all) struct WebGpuDispatch {
  name : String
  workgroup_size : Int32
  workgroups_x : Int32
  workgroups_y : Int32
  workgroups_z : Int32
  threads_launched : Int64
}

///|
pub(all) struct WebGpuKernelStage {
  name : String
  wgsl : String
  dispatch : WebGpuDispatch
  binding_names : Array[String]
  repeat_count : Int32
}

///|
pub(all) struct WebGpuKernelPlan {
  operation : WebGpuOperation
  plan_name : String
  layout : WebGpuBufferLayout
  stages : Array[WebGpuKernelStage]
  scalar_result : Bool
  workgroup_size : Int32
  max_chunks : Int32
}

///|
pub(all) struct WebGpuPreconditionerPlan {
  kind : PreconditionerKind
  supported : Bool
  reason : String
  requires_diagonal : Bool
  polynomial_degree : Int32
  kernel_plan : WebGpuKernelPlan?
}

///|
pub(all) struct WebGpuReadbackCheck {
  consistent : Bool
  non_finite : Bool
  elements_checked : Int32
  max_relative_error : Double
  tolerance : Double
}

///|
fn webgpu_validate_nonnegative(
  name : String,
  value : Int32,
) -> Result[Unit, @core.SparseError] {
  let _ = name
  if value < 0 {
    Err(@core.SparseError::DimensionMismatch)
  } else {
    Ok(())
  }
}

///|
fn webgpu_validate_workgroup_size(
  workgroup_size : Int32,
) -> Result[Unit, @core.SparseError] {
  if workgroup_size <= 0 ||
    workgroup_size > 1024 ||
    (workgroup_size & (workgroup_size - 1)) != 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(())
}

///|
fn webgpu_ceil_div(value : Int32, divisor : Int32) -> Int32 {
  if value <= 0 {
    0
  } else {
    (value + divisor - 1) / divisor
  }
}

///|
fn webgpu_binding(
  name : String,
  element_type : String,
  element_bytes : Int32,
  element_count : Int32,
  read_only : Bool,
) -> WebGpuBufferBinding {
  let raw = element_count.to_int64() * element_bytes.to_int64()
  let aligned = if raw <= 0L { 0L } else { (raw + 3L) / 4L * 4L }
  WebGpuBufferBinding::{
    name,
    element_type,
    element_bytes,
    element_count,
    byte_size: aligned,
    read_only,
  }
}

///|
fn webgpu_layout(bindings : Array[WebGpuBufferBinding]) -> WebGpuBufferLayout {
  let mut total = 0L
  for binding in bindings {
    total = total + binding.byte_size
  }
  WebGpuBufferLayout::{
    bindings,
    total_bytes: total,
    alignment_bytes: 4,
    uses_f32_storage: true,
  }
}

///|
fn webgpu_dispatch(
  name : String,
  workgroup_size : Int32,
  workgroups_x : Int32,
) -> WebGpuDispatch {
  let safe_x = if workgroups_x < 0 { 0 } else { workgroups_x }
  WebGpuDispatch::{
    name,
    workgroup_size,
    workgroups_x: safe_x,
    workgroups_y: 1,
    workgroups_z: 1,
    threads_launched: safe_x.to_int64() * workgroup_size.to_int64(),
  }
}

///|
fn webgpu_wgsl_reduction_snippet(workgroup_size : Int32) -> String {
  if workgroup_size <= 1 {
    "  // single-invocation workgroup requires no barrier reduction\n"
  } else {
    "  var stride: u32 = \{workgroup_size / 2}u;\n  while (stride > 0u) {\n    if (lid.x < stride) {\n      wg_tmp[lid.x] = wg_tmp[lid.x] + wg_tmp[lid.x + stride];\n    }\n    workgroupBarrier();\n    stride = stride >> 1u;\n  }\n"
  }
}

///|
/// Generates the row-parallel CSR SpMV WGSL shader. Each invocation computes
/// one row from `row_ptr`, `col_indices`, `values`, `x` and writes `y`.
pub fn webgpu_generate_spmv_wgsl(
  rows : Int32,
  workgroup_size : Int32,
) -> Result[String, @core.SparseError] {
  match webgpu_validate_nonnegative("rows", rows) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match webgpu_validate_workgroup_size(workgroup_size) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let shader =
    $|@group(0) @binding(0) var<storage, read> row_ptr: array<u32>;
    $|@group(0) @binding(1) var<storage, read> col_indices: array<u32>;
    $|@group(0) @binding(2) var<storage, read> values: array<f32>;
    $|@group(0) @binding(3) var<storage, read> x: array<f32>;
    $|@group(0) @binding(4) var<storage, read_write> y: array<f32>;
    $|
    $|@compute @workgroup_size(\{workgroup_size})
    $|fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
    $|  let row = gid.x;
    $|  if (row >= \{rows}u) {
    $|    return;
    $|  }
    $|  let start = row_ptr[row];
    $|  let end = row_ptr[row + 1u];
    $|  var sum: f32 = 0.0f;
    $|  var p: u32 = start;
    $|  while (p < end) {
    $|    sum = sum + values[p] * x[col_indices[p]];
    $|    p = p + 1u;
    $|  }
    $|  y[row] = sum;
    $|}
  Ok(shader)
}

///|
/// Generates the dot-product partial reduction WGSL shader. Workgroup `wid.x`
/// accumulates its contiguous chunk into `partials[wid.x]`.
pub fn webgpu_generate_dot_partial_wgsl(
  n : Int32,
  chunks : Int32,
  workgroup_size : Int32,
) -> Result[String, @core.SparseError] {
  if n < 0 || chunks <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match webgpu_validate_workgroup_size(workgroup_size) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let reduction = webgpu_wgsl_reduction_snippet(workgroup_size)
  let shader =
    $|@group(0) @binding(0) var<storage, read> x: array<f32>;
    $|@group(0) @binding(1) var<storage, read> y: array<f32>;
    $|@group(0) @binding(2) var<storage, read_write> partials: array<f32>;
    $|var<workgroup> wg_tmp: array<f32, \{workgroup_size}>;
    $|
    $|@compute @workgroup_size(\{workgroup_size})
    $|fn main(
    $|  @builtin(local_invocation_id) lid: vec3<u32>,
    $|  @builtin(workgroup_id) wid: vec3<u32>
    $|) {
    $|  let total = \{n}u;
    $|  let chunk_count = \{chunks}u;
    $|  let per_chunk = (total + chunk_count - 1u) / chunk_count;
    $|  let start = wid.x * per_chunk;
    $|  let end = min(total, start + per_chunk);
    $|  var sum: f32 = 0.0f;
    $|  var i: u32 = start + lid.x;
    $|  while (i < end) {
    $|    sum = sum + x[i] * y[i];
    $|    i = i + \{workgroup_size}u;
    $|  }
    $|  wg_tmp[lid.x] = sum;
    $|  workgroupBarrier();
    $|\{reduction}  if (lid.x == 0u) {
    $|    partials[wid.x] = wg_tmp[0];
    $|  }
    $|}
  Ok(shader)
}

///|
/// Generates the final dot-product reduction WGSL shader for `chunks` partials.
pub fn webgpu_generate_dot_finalize_wgsl(
  chunks : Int32,
  workgroup_size : Int32,
) -> Result[String, @core.SparseError] {
  if chunks <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match webgpu_validate_workgroup_size(workgroup_size) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let reduction = webgpu_wgsl_reduction_snippet(workgroup_size)
  let shader =
    $|@group(0) @binding(2) var<storage, read> partials: array<f32>;
    $|@group(0) @binding(3) var<storage, read_write> out: array<f32>;
    $|var<workgroup> wg_tmp: array<f32, \{workgroup_size}>;
    $|
    $|@compute @workgroup_size(\{workgroup_size})
    $|fn main(@builtin(local_invocation_id) lid: vec3<u32>) {
    $|  var sum: f32 = 0.0f;
    $|  var i: u32 = lid.x;
    $|  while (i < \{chunks}u) {
    $|    sum = sum + partials[i];
    $|    i = i + \{workgroup_size}u;
    $|  }
    $|  wg_tmp[lid.x] = sum;
    $|  workgroupBarrier();
    $|\{reduction}  if (lid.x == 0u) {
    $|    out[0] = wg_tmp[0];
    $|  }
    $|}
  Ok(shader)
}

///|
/// Generates the norm2 partial reduction WGSL shader (sum of squares).
pub fn webgpu_generate_norm2_partial_wgsl(
  n : Int32,
  chunks : Int32,
  workgroup_size : Int32,
) -> Result[String, @core.SparseError] {
  if n < 0 || chunks <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match webgpu_validate_workgroup_size(workgroup_size) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let reduction = webgpu_wgsl_reduction_snippet(workgroup_size)
  let shader =
    $|@group(0) @binding(0) var<storage, read> x: array<f32>;
    $|@group(0) @binding(1) var<storage, read_write> partials: array<f32>;
    $|var<workgroup> wg_tmp: array<f32, \{workgroup_size}>;
    $|
    $|@compute @workgroup_size(\{workgroup_size})
    $|fn main(
    $|  @builtin(local_invocation_id) lid: vec3<u32>,
    $|  @builtin(workgroup_id) wid: vec3<u32>
    $|) {
    $|  let total = \{n}u;
    $|  let chunk_count = \{chunks}u;
    $|  let per_chunk = (total + chunk_count - 1u) / chunk_count;
    $|  let start = wid.x * per_chunk;
    $|  let end = min(total, start + per_chunk);
    $|  var sum: f32 = 0.0f;
    $|  var i: u32 = start + lid.x;
    $|  while (i < end) {
    $|    let v = x[i];
    $|    sum = sum + v * v;
    $|    i = i + \{workgroup_size}u;
    $|  }
    $|  wg_tmp[lid.x] = sum;
    $|  workgroupBarrier();
    $|\{reduction}  if (lid.x == 0u) {
    $|    partials[wid.x] = wg_tmp[0];
    $|  }
    $|}
  Ok(shader)
}

///|
/// Generates the norm2 final reduction shader (sum partials, store to out[0]).
pub fn webgpu_generate_norm2_finalize_wgsl(
  chunks : Int32,
  workgroup_size : Int32,
) -> Result[String, @core.SparseError] {
  if chunks <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match webgpu_validate_workgroup_size(workgroup_size) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let reduction = webgpu_wgsl_reduction_snippet(workgroup_size)
  let shader =
    $|@group(0) @binding(1) var<storage, read> partials: array<f32>;
    $|@group(0) @binding(2) var<storage, read_write> out: array<f32>;
    $|var<workgroup> wg_tmp: array<f32, \{workgroup_size}>;
    $|
    $|@compute @workgroup_size(\{workgroup_size})
    $|fn main(@builtin(local_invocation_id) lid: vec3<u32>) {
    $|  var sum: f32 = 0.0f;
    $|  var i: u32 = lid.x;
    $|  while (i < \{chunks}u) {
    $|    sum = sum + partials[i];
    $|    i = i + \{workgroup_size}u;
    $|  }
    $|  wg_tmp[lid.x] = sum;
    $|  workgroupBarrier();
    $|\{reduction}  if (lid.x == 0u) {
    $|    out[0] = sqrt(wg_tmp[0]);
    $|  }
    $|}
  Ok(shader)
}

///|
/// Generates the axpy WGSL shader: `out[i] = alpha * x[i] + y[i]`.
pub fn webgpu_generate_axpy_wgsl(
  n : Int32,
  workgroup_size : Int32,
) -> Result[String, @core.SparseError] {
  match webgpu_validate_nonnegative("n", n) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match webgpu_validate_workgroup_size(workgroup_size) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let shader =
    $|@group(0) @binding(0) var<storage, read> x: array<f32>;
    $|@group(0) @binding(1) var<storage, read> y: array<f32>;
    $|@group(0) @binding(2) var<storage, read> alpha_buf: array<f32>;
    $|@group(0) @binding(3) var<storage, read_write> out: array<f32>;
    $|
    $|@compute @workgroup_size(\{workgroup_size})
    $|fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
    $|  let i = gid.x;
    $|  if (i >= \{n}u) {
    $|    return;
    $|  }
    $|  out[i] = alpha_buf[0] * x[i] + y[i];
    $|}
  Ok(shader)
}

///|
/// Generates the Jacobi preconditioner apply WGSL shader:
/// `out[i] = inv_diag[i] * r[i]`.
pub fn webgpu_generate_precond_jacobi_wgsl(
  n : Int32,
  workgroup_size : Int32,
) -> Result[String, @core.SparseError] {
  match webgpu_validate_nonnegative("n", n) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match webgpu_validate_workgroup_size(workgroup_size) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let shader =
    $|@group(0) @binding(0) var<storage, read> r: array<f32>;
    $|@group(0) @binding(1) var<storage, read> inv_diag: array<f32>;
    $|@group(0) @binding(2) var<storage, read_write> out: array<f32>;
    $|
    $|@compute @workgroup_size(\{workgroup_size})
    $|fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
    $|  let i = gid.x;
    $|  if (i >= \{n}u) {
    $|    return;
    $|  }
    $|  out[i] = inv_diag[i] * r[i];
    $|}
  Ok(shader)
}

///|
/// Generates the polynomial preconditioner initialisation WGSL shader:
/// `cur[i] = r[i]; acc[i] = omega * r[i]`.
pub fn webgpu_generate_poly_init_wgsl(
  n : Int32,
  workgroup_size : Int32,
) -> Result[String, @core.SparseError] {
  match webgpu_validate_nonnegative("n", n) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match webgpu_validate_workgroup_size(workgroup_size) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let shader =
    $|@group(0) @binding(0) var<storage, read> r: array<f32>;
    $|@group(0) @binding(1) var<storage, read> omega_buf: array<f32>;
    $|@group(0) @binding(2) var<storage, read_write> cur: array<f32>;
    $|@group(0) @binding(3) var<storage, read_write> acc: array<f32>;
    $|
    $|@compute @workgroup_size(\{workgroup_size})
    $|fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
    $|  let i = gid.x;
    $|  if (i >= \{n}u) {
    $|    return;
    $|  }
    $|  let v = r[i];
    $|  cur[i] = v;
    $|  acc[i] = omega_buf[0] * v;
    $|}
  Ok(shader)
}

///|
/// Generates one Neumann polynomial preconditioner step:
/// `next = cur - omega * A * cur; acc += omega * next`.
pub fn webgpu_generate_poly_step_wgsl(
  rows : Int32,
  workgroup_size : Int32,
) -> Result[String, @core.SparseError] {
  match webgpu_validate_nonnegative("rows", rows) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match webgpu_validate_workgroup_size(workgroup_size) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let shader =
    $|@group(0) @binding(0) var<storage, read> row_ptr: array<u32>;
    $|@group(0) @binding(1) var<storage, read> col_indices: array<u32>;
    $|@group(0) @binding(2) var<storage, read> values: array<f32>;
    $|@group(0) @binding(3) var<storage, read> cur: array<f32>;
    $|@group(0) @binding(4) var<storage, read_write> next: array<f32>;
    $|@group(0) @binding(5) var<storage, read_write> acc: array<f32>;
    $|@group(0) @binding(6) var<storage, read> omega_buf: array<f32>;
    $|
    $|@compute @workgroup_size(\{workgroup_size})
    $|fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
    $|  let row = gid.x;
    $|  if (row >= \{rows}u) {
    $|    return;
    $|  }
    $|  let start = row_ptr[row];
    $|  let end = row_ptr[row + 1u];
    $|  var sum: f32 = 0.0f;
    $|  var p: u32 = start;
    $|  while (p < end) {
    $|    sum = sum + values[p] * cur[col_indices[p]];
    $|    p = p + 1u;
    $|  }
    $|  let omega = omega_buf[0];
    $|  let next_val = cur[row] - omega * sum;
    $|  next[row] = next_val;
    $|  acc[row] = acc[row] + omega * next_val;
    $|}
  Ok(shader)
}

///|
/// Builds the SpMV WebGPU plan (WGSL, layout, dispatch) for an `rows x cols`
/// CSR matrix with `nnz` stored entries.
pub fn webgpu_plan_spmv(
  rows : Int32,
  cols : Int32,
  nnz : Int32,
  workgroup_size~ : Int32 = 256,
) -> Result[WebGpuKernelPlan, @core.SparseError] {
  if rows < 0 || cols < 0 || nnz < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match webgpu_validate_workgroup_size(workgroup_size) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let wgsl = match webgpu_generate_spmv_wgsl(rows, workgroup_size) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let layout = webgpu_layout([
    webgpu_binding("row_ptr", "u32", 4, rows + 1, true),
    webgpu_binding("col_indices", "u32", 4, nnz, true),
    webgpu_binding("values", "f32", 4, nnz, true),
    webgpu_binding("x", "f32", 4, cols, true),
    webgpu_binding("y", "f32", 4, rows, false),
  ])
  let workgroups = webgpu_ceil_div(rows, workgroup_size)
  let dispatch = webgpu_dispatch("spmv_main", workgroup_size, workgroups)
  Ok(WebGpuKernelPlan::{
    operation: WebGpuSpmvCsr,
    plan_name: "spmv_csr_f32",
    layout,
    stages: [
      WebGpuKernelStage::{
        name: "spmv_main",
        wgsl,
        dispatch,
        binding_names: ["row_ptr", "col_indices", "values", "x", "y"],
        repeat_count: 1,
      },
    ],
    scalar_result: false,
    workgroup_size,
    max_chunks: 1,
  })
}

///|
fn webgpu_reduction_chunks(
  n : Int32,
  workgroup_size : Int32,
  max_chunks : Int32,
) -> Int32 {
  if n <= 0 {
    return 0
  }
  let raw = webgpu_ceil_div(n, workgroup_size)
  let safe_max = if max_chunks < 1 { 1 } else { max_chunks }
  if raw > safe_max {
    safe_max
  } else {
    raw
  }
}

///|
/// Builds a two-stage dot-product WebGPU plan.
pub fn webgpu_plan_dot(
  n : Int32,
  workgroup_size~ : Int32 = 256,
  max_chunks~ : Int32 = 64,
) -> Result[WebGpuKernelPlan, @core.SparseError] {
  if n < 0 || max_chunks <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match webgpu_validate_workgroup_size(workgroup_size) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let chunks = webgpu_reduction_chunks(n, workgroup_size, max_chunks)
  if chunks <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let partial = match
    webgpu_generate_dot_partial_wgsl(n, chunks, workgroup_size) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let finalize = match
    webgpu_generate_dot_finalize_wgsl(chunks, workgroup_size) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let layout = webgpu_layout([
    webgpu_binding("x", "f32", 4, n, true),
    webgpu_binding("y", "f32", 4, n, true),
    webgpu_binding("partials", "f32", 4, chunks, false),
    webgpu_binding("out", "f32", 4, 1, false),
  ])
  let partial_dispatch = webgpu_dispatch("dot_partial", workgroup_size, chunks)
  let final_dispatch = webgpu_dispatch("dot_finalize", workgroup_size, 1)
  Ok(WebGpuKernelPlan::{
    operation: WebGpuDot,
    plan_name: "dot_f32",
    layout,
    stages: [
      WebGpuKernelStage::{
        name: "dot_partial",
        wgsl: partial,
        dispatch: partial_dispatch,
        binding_names: ["x", "y", "partials"],
        repeat_count: 1,
      },
      WebGpuKernelStage::{
        name: "dot_finalize",
        wgsl: finalize,
        dispatch: final_dispatch,
        binding_names: ["partials", "out"],
        repeat_count: 1,
      },
    ],
    scalar_result: true,
    workgroup_size,
    max_chunks,
  })
}

///|
/// Builds a two-stage norm2 (Euclidean norm) WebGPU plan.
pub fn webgpu_plan_norm2(
  n : Int32,
  workgroup_size~ : Int32 = 256,
  max_chunks~ : Int32 = 64,
) -> Result[WebGpuKernelPlan, @core.SparseError] {
  if n < 0 || max_chunks <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match webgpu_validate_workgroup_size(workgroup_size) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let chunks = webgpu_reduction_chunks(n, workgroup_size, max_chunks)
  if chunks <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let partial = match
    webgpu_generate_norm2_partial_wgsl(n, chunks, workgroup_size) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let finalize = match
    webgpu_generate_norm2_finalize_wgsl(chunks, workgroup_size) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let layout = webgpu_layout([
    webgpu_binding("x", "f32", 4, n, true),
    webgpu_binding("partials", "f32", 4, chunks, false),
    webgpu_binding("out", "f32", 4, 1, false),
  ])
  let partial_dispatch = webgpu_dispatch(
    "norm2_partial", workgroup_size, chunks,
  )
  let final_dispatch = webgpu_dispatch("norm2_finalize", workgroup_size, 1)
  Ok(WebGpuKernelPlan::{
    operation: WebGpuNorm2,
    plan_name: "norm2_f32",
    layout,
    stages: [
      WebGpuKernelStage::{
        name: "norm2_partial",
        wgsl: partial,
        dispatch: partial_dispatch,
        binding_names: ["x", "partials"],
        repeat_count: 1,
      },
      WebGpuKernelStage::{
        name: "norm2_finalize",
        wgsl: finalize,
        dispatch: final_dispatch,
        binding_names: ["partials", "out"],
        repeat_count: 1,
      },
    ],
    scalar_result: true,
    workgroup_size,
    max_chunks,
  })
}

///|
/// Builds the axpy WebGPU plan.
pub fn webgpu_plan_axpy(
  n : Int32,
  workgroup_size~ : Int32 = 256,
) -> Result[WebGpuKernelPlan, @core.SparseError] {
  match webgpu_validate_nonnegative("n", n) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match webgpu_validate_workgroup_size(workgroup_size) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let wgsl = match webgpu_generate_axpy_wgsl(n, workgroup_size) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let layout = webgpu_layout([
    webgpu_binding("x", "f32", 4, n, true),
    webgpu_binding("y", "f32", 4, n, true),
    webgpu_binding("alpha", "f32", 4, 1, true),
    webgpu_binding("out", "f32", 4, n, false),
  ])
  let workgroups = webgpu_ceil_div(n, workgroup_size)
  Ok(WebGpuKernelPlan::{
    operation: WebGpuAxpy,
    plan_name: "axpy_f32",
    layout,
    stages: [
      WebGpuKernelStage::{
        name: "axpy_main",
        wgsl,
        dispatch: webgpu_dispatch("axpy_main", workgroup_size, workgroups),
        binding_names: ["x", "y", "alpha", "out"],
        repeat_count: 1,
      },
    ],
    scalar_result: false,
    workgroup_size,
    max_chunks: 1,
  })
}

///|
fn webgpu_plan_precond_jacobi(
  n : Int32,
  workgroup_size : Int32,
) -> Result[WebGpuKernelPlan, @core.SparseError] {
  let wgsl = match webgpu_generate_precond_jacobi_wgsl(n, workgroup_size) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let layout = webgpu_layout([
    webgpu_binding("r", "f32", 4, n, true),
    webgpu_binding("inv_diag", "f32", 4, n, true),
    webgpu_binding("out", "f32", 4, n, false),
  ])
  let workgroups = webgpu_ceil_div(n, workgroup_size)
  Ok(WebGpuKernelPlan::{
    operation: WebGpuPreconditionerApply,
    plan_name: "precond_jacobi_f32",
    layout,
    stages: [
      WebGpuKernelStage::{
        name: "precond_jacobi",
        wgsl,
        dispatch: webgpu_dispatch("precond_jacobi", workgroup_size, workgroups),
        binding_names: ["r", "inv_diag", "out"],
        repeat_count: 1,
      },
    ],
    scalar_result: false,
    workgroup_size,
    max_chunks: 1,
  })
}

///|
fn webgpu_plan_precond_polynomial(
  rows : Int32,
  nnz : Int32,
  degree : Int32,
  workgroup_size : Int32,
) -> Result[WebGpuKernelPlan, @core.SparseError] {
  if degree <= 0 || rows < 0 || nnz < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let init = match webgpu_generate_poly_init_wgsl(rows, workgroup_size) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let step = match webgpu_generate_poly_step_wgsl(rows, workgroup_size) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let layout = webgpu_layout([
    webgpu_binding("row_ptr", "u32", 4, rows + 1, true),
    webgpu_binding("col_indices", "u32", 4, nnz, true),
    webgpu_binding("values", "f32", 4, nnz, true),
    webgpu_binding("omega", "f32", 4, 1, true),
    webgpu_binding("r", "f32", 4, rows, true),
    webgpu_binding("cur0", "f32", 4, rows, false),
    webgpu_binding("cur1", "f32", 4, rows, false),
    webgpu_binding("acc", "f32", 4, rows, false),
  ])
  let workgroups = webgpu_ceil_div(rows, workgroup_size)
  Ok(WebGpuKernelPlan::{
    operation: WebGpuPreconditionerApply,
    plan_name: "precond_polynomial_f32",
    layout,
    stages: [
      WebGpuKernelStage::{
        name: "poly_init",
        wgsl: init,
        dispatch: webgpu_dispatch("poly_init", workgroup_size, workgroups),
        binding_names: ["r", "omega", "cur0", "acc"],
        repeat_count: 1,
      },
      WebGpuKernelStage::{
        name: "poly_step",
        wgsl: step,
        dispatch: webgpu_dispatch("poly_step", workgroup_size, workgroups),
        binding_names: [
          "row_ptr", "col_indices", "values", "cur", "next", "acc", "omega",
        ],
        repeat_count: degree,
      },
    ],
    scalar_result: false,
    workgroup_size,
    max_chunks: 1,
  })
}

///|
/// Plans a preconditioner `apply` offload. Jacobi and Polynomial are supported
/// with real WGSL kernels; other routed preconditioners return an explicit
/// unsupported decision with a reason so callers fall back to Portable.
pub fn webgpu_plan_preconditioner_apply(
  kind : PreconditionerKind,
  n : Int32,
  nnz : Int32,
  degree~ : Int32 = 2,
  workgroup_size~ : Int32 = 256,
) -> Result[WebGpuPreconditionerPlan, @core.SparseError] {
  if n < 0 || nnz < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match webgpu_validate_workgroup_size(workgroup_size) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match kind {
    Jacobi => {
      let plan = match webgpu_plan_precond_jacobi(n, workgroup_size) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      Ok(WebGpuPreconditionerPlan::{
        kind,
        supported: true,
        reason: "Jacobi diagonal scaling mapped to a real WebGPU elementwise kernel",
        requires_diagonal: true,
        polynomial_degree: 0,
        kernel_plan: Some(plan),
      })
    }
    Polynomial => {
      let plan = match
        webgpu_plan_precond_polynomial(n, nnz, degree, workgroup_size) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      Ok(WebGpuPreconditionerPlan::{
        kind,
        supported: true,
        reason: "Neumann polynomial preconditioner mapped to WebGPU init + repeated SpMV/accumulate step kernels",
        requires_diagonal: false,
        polynomial_degree: degree,
        kernel_plan: Some(plan),
      })
    }
    other =>
      Ok(WebGpuPreconditionerPlan::{
        kind: other,
        supported: false,
        reason: "preconditioner \{other.name()} requires sparse triangular or block factorization; WebGPU offload is unsupported and falls back to Portable",
        requires_diagonal: false,
        polynomial_degree: 0,
        kernel_plan: None,
      })
  }
}

///|
/// Compares a Portable double reference vector against a read-back vector.
/// Relative error uses the scale `max(1.0, |expected|)` per element.
pub fn webgpu_compare_vectors(
  expected : Array[Double],
  actual : Array[Double],
  tolerance : Double,
) -> Result[WebGpuReadbackCheck, @core.SparseError] {
  if expected.length() != actual.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !runtime_is_finite(tolerance) || tolerance <= 0.0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let mut max_error = 0.0
  let mut non_finite = false
  for index = 0; index < expected.length(); index = index + 1 {
    let reference = expected[index]
    let candidate = actual[index]
    if !runtime_is_finite(reference) || !runtime_is_finite(candidate) {
      non_finite = true
    } else {
      let scale = if reference.abs() > 1.0 { reference.abs() } else { 1.0 }
      let error = (candidate - reference).abs() / scale
      if error > max_error {
        max_error = error
      }
    }
  }
  let consistent = !non_finite && max_error <= tolerance
  Ok(WebGpuReadbackCheck::{
    consistent,
    non_finite,
    elements_checked: expected.length(),
    max_relative_error: max_error,
    tolerance,
  })
}

///|
/// Scalar variant of readback tolerance verification.
pub fn webgpu_compare_scalars(
  expected : Double,
  actual : Double,
  tolerance : Double,
) -> Result[WebGpuReadbackCheck, @core.SparseError] {
  webgpu_compare_vectors([expected], [actual], tolerance)
}
