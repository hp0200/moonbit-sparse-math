///|
/// A2 Wasm V128 / Worker / SharedArrayBuffer capability probing, chunk message
/// protocol and single-thread fallback planning.  Numerical kernels remain in
/// MoonBit `.mbt`; JS externs only probe host capabilities.  When a host does
/// not provide SharedArrayBuffer + Worker + Atomics, planning records an
/// explicit single-thread fallback reason instead of pretending parallelism.

///|
#cfg(target="js")
extern "js" fn wasm_js_probe_atomics() -> Bool =
  #|() => (typeof Atomics !== "undefined")

///|
#cfg(not(target="js"))
fn wasm_js_probe_atomics() -> Bool {
  false
}

///|
#cfg(target="js")
extern "js" fn wasm_js_probe_hardware_threads() -> Int32 =
  #|() => {
  #|  if (typeof navigator !== "undefined" && typeof navigator.hardwareConcurrency === "number" && navigator.hardwareConcurrency > 0) {
  #|    return navigator.hardwareConcurrency | 0;
  #|  }
  #|  if (typeof require === "function") {
  #|    try {
  #|      const os = require("os");
  #|      if (os && typeof os.cpus === "function") {
  #|        const n = os.cpus().length | 0;
  #|        if (n > 0) return n;
  #|      }
  #|    } catch (e) {}
  #|  }
  #|  return 1;
  #|}

///|
#cfg(not(target="js"))
fn wasm_js_probe_hardware_threads() -> Int32 {
  1
}

///|
pub(all) struct WasmWorkerCapabilities {
  target : String
  wasm_target : Bool
  v128_simd : Bool
  shared_array_buffer : Bool
  worker : Bool
  atomics : Bool
  hardware_threads : Int32
  available : Bool
  reason : String
}

///|
/// Probes actual host globals on the `js` target and reports explicit
/// unavailability on raw Wasm targets.
pub fn probe_wasm_worker_capabilities() -> WasmWorkerCapabilities {
  let target = backend_target_name()
  let wasm_target = backend_target_is_wasm_like()
  let simd = wasm_target && backend_probe_simd_v128()
  if target == "js" {
    let sab = backend_js_probe_sab()
    let worker = backend_js_probe_worker()
    let atomics = wasm_js_probe_atomics()
    let threads = wasm_js_probe_hardware_threads()
    let available = sab && worker && atomics && threads > 1
    let reason = if available {
      "SharedArrayBuffer/Worker/Atomics host globals detected; Worker chunk transport mode available"
    } else {
      "JS host lacks one of SharedArrayBuffer=\{sab}, Worker=\{worker}, Atomics=\{atomics}, hardware_threads=\{threads} > 1; explicit single-thread V128 fallback"
    }
    WasmWorkerCapabilities::{
      target,
      wasm_target,
      v128_simd: simd,
      shared_array_buffer: sab,
      worker,
      atomics,
      hardware_threads: threads,
      available,
      reason,
    }
  } else if wasm_target {
    WasmWorkerCapabilities::{
      target,
      wasm_target,
      v128_simd: simd,
      shared_array_buffer: false,
      worker: false,
      atomics: false,
      hardware_threads: 1,
      available: false,
      reason: "raw \{target} target has no SharedArrayBuffer/Worker host binding compiled; explicit single-thread V128 chunk fallback",
    }
  } else {
    WasmWorkerCapabilities::{
      target,
      wasm_target,
      v128_simd: false,
      shared_array_buffer: false,
      worker: false,
      atomics: false,
      hardware_threads: 1,
      available: false,
      reason: "native target uses the C thread pool; Wasm Worker path not applicable",
    }
  }
}

///|
pub let wasm_worker_protocol_magic : Int32 = 0x4D425457

///|
pub let wasm_worker_protocol_version : Int32 = 1

///|
pub let wasm_worker_message_words : Int32 = 8

///|
pub(all) enum WasmWorkerOpCode {
  SpmvCsr
  SpmvSell
  SpmvBsr
  Dot
  Axpy
  Norm2
  SpgemmRows
}

///|
pub fn wasm_worker_opcode_code(op : WasmWorkerOpCode) -> Int32 {
  match op {
    SpmvCsr => 1
    SpmvSell => 2
    SpmvBsr => 3
    Dot => 4
    Axpy => 5
    Norm2 => 6
    SpgemmRows => 7
  }
}

///|
pub fn wasm_worker_opcode_decode(code : Int32) -> WasmWorkerOpCode? {
  match code {
    1 => Some(SpmvCsr)
    2 => Some(SpmvSell)
    3 => Some(SpmvBsr)
    4 => Some(Dot)
    5 => Some(Axpy)
    6 => Some(Norm2)
    7 => Some(SpgemmRows)
    _ => None
  }
}

///|
pub(all) struct WasmChunkMessage {
  job_id : Int32
  chunk_id : Int32
  op : WasmWorkerOpCode
  start : Int32
  end : Int32
  sequence : Int32
}

///|
/// Packs one chunk message into 8 little-endian Int32 words:
/// `[magic, version, job_id, chunk_id, op_code, start, end, sequence]`.
pub fn wasm_worker_pack_message(message : WasmChunkMessage) -> Array[Int32] {
  [
    wasm_worker_protocol_magic,
    wasm_worker_protocol_version,
    message.job_id,
    message.chunk_id,
    wasm_worker_opcode_code(message.op),
    message.start,
    message.end,
    message.sequence,
  ]
}

///|
/// Unpacks and validates a chunk message.  Malformed magic/version, wrong
/// word count, unknown opcode, negative ids or inverted ranges return
/// `Err(DimensionMismatch)`.
pub fn wasm_worker_unpack_message(
  words : Array[Int32],
) -> Result[WasmChunkMessage, @core.SparseError] {
  if words.length() != wasm_worker_message_words {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let magic = words.unsafe_get(0)
  let version = words.unsafe_get(1)
  if magic != wasm_worker_protocol_magic ||
    version != wasm_worker_protocol_version {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let job_id = words.unsafe_get(2)
  let chunk_id = words.unsafe_get(3)
  let op_code = words.unsafe_get(4)
  let start = words.unsafe_get(5)
  let end = words.unsafe_get(6)
  let sequence = words.unsafe_get(7)
  if job_id < 0 || chunk_id < 0 || start < 0 || end < start || sequence < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let op = match wasm_worker_opcode_decode(op_code) {
    Some(value) => value
    None => return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(WasmChunkMessage::{ job_id, chunk_id, op, start, end, sequence, })
}

///|
/// SharedArrayBuffer word layout used by the Worker chunk protocol: a
/// 16-word control header, one f64 partial per chunk stored as two 32-bit
/// words, and one Int32 status word per chunk.
pub(all) struct WasmSharedBufferLayout {
  header_words : Int32
  partials_offset_words : Int32
  partials_words : Int32
  status_offset_words : Int32
  status_words : Int32
  total_words : Int32
  total_bytes : Int64
}

///|
pub fn wasm_worker_shared_layout(
  n_chunks : Int32,
) -> Result[WasmSharedBufferLayout, @core.SparseError] {
  if n_chunks < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let header_words = 16
  let partials_offset_words = header_words
  let partials_words = n_chunks * 2
  let status_offset_words = partials_offset_words + partials_words
  let status_words = n_chunks
  let total_words = status_offset_words + status_words
  if total_words < status_offset_words {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(WasmSharedBufferLayout::{
    header_words,
    partials_offset_words,
    partials_words,
    status_offset_words,
    status_words,
    total_words,
    total_bytes: total_words.to_int64() * 4L,
  })
}

///|
/// Generates balanced chunk messages for a job using the shared chunk planner.
pub fn wasm_worker_build_messages(
  job_id : Int32,
  op : WasmWorkerOpCode,
  total_items : Int32,
  max_chunks : Int32,
  sequence_base : Int32,
) -> Result[Array[WasmChunkMessage], @core.SparseError] {
  if job_id < 0 || total_items < 0 || max_chunks < 0 || sequence_base < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if total_items == 0 {
    return Ok([])
  }
  let chunks = if max_chunks < 1 {
    1
  } else if max_chunks > total_items {
    total_items
  } else {
    max_chunks
  }
  let messages : Array[WasmChunkMessage] = []
  for chunk = 0; chunk < chunks; chunk = chunk + 1 {
    let start = total_items * chunk / chunks
    let end = total_items * (chunk + 1) / chunks
    messages.push(WasmChunkMessage::{
      job_id,
      chunk_id: chunk,
      op,
      start,
      end,
      sequence: sequence_base + chunk,
    })
  }
  Ok(messages)
}

///|
pub(all) struct WasmWorkerConfig {
  worker_count : Int32
  min_chunks_per_worker : Int32
  min_elements : Int32
  deterministic : Bool
}

///|
pub fn WasmWorkerConfig::default() -> WasmWorkerConfig {
  WasmWorkerConfig::{
    worker_count: 4,
    min_chunks_per_worker: 4,
    min_elements: 65536,
    deterministic: true,
  }
}

///|
pub fn WasmWorkerConfig::new(
  worker_count : Int32,
  min_chunks_per_worker : Int32,
  min_elements : Int32,
  deterministic : Bool,
) -> WasmWorkerConfig {
  WasmWorkerConfig::{
    worker_count,
    min_chunks_per_worker,
    min_elements,
    deterministic,
  }
}

///|
#derive(Eq, Debug)
pub(all) enum WasmWorkerMode {
  SharedArrayBufferWorker
  SingleThreadFallback
}

///|
pub(all) struct WasmWorkerPlan {
  mode : WasmWorkerMode
  effective_workers : Int32
  planned_chunks : Int32
  deterministic : Bool
  shared_layout : WasmSharedBufferLayout?
  reason : String
  capabilities : WasmWorkerCapabilities
}

///|
/// Plans a Wasm worker job.  Worker mode is selected only when the host
/// capability probe succeeds and the workload satisfies the configured
/// thresholds; otherwise the plan explicitly records SingleThreadFallback and
/// the reason.
pub fn plan_wasm_worker_job(
  n_elements : Int32,
  config : WasmWorkerConfig,
) -> WasmWorkerPlan {
  let caps = probe_wasm_worker_capabilities()
  let _layout = match wasm_worker_shared_layout(0) {
    Ok(value) => value
    Err(_) =>
      WasmSharedBufferLayout::{
        header_words: 16,
        partials_offset_words: 16,
        partials_words: 0,
        status_offset_words: 16,
        status_words: 0,
        total_words: 16,
        total_bytes: 64L,
      }
  }
  if !caps.available {
    return WasmWorkerPlan::{
      mode: SingleThreadFallback,
      effective_workers: 1,
      planned_chunks: if n_elements > 0 {
        1
      } else {
        0
      },
      deterministic: config.deterministic,
      shared_layout: None,
      reason: caps.reason,
      capabilities: caps,
    }
  }
  let available_workers = if config.worker_count < caps.hardware_threads {
    config.worker_count
  } else {
    caps.hardware_threads
  }
  if available_workers <= 1 ||
    n_elements < config.min_elements ||
    config.min_chunks_per_worker < 1 {
    let why = if available_workers <= 1 {
      "worker_count/hardware_threads yields \{available_workers} worker"
    } else if n_elements < config.min_elements {
      "elements \{n_elements} below Wasm worker threshold \{config.min_elements}"
    } else {
      "min_chunks_per_worker=\{(config.min_chunks_per_worker)} disables chunk parallelism"
    }
    return WasmWorkerPlan::{
      mode: SingleThreadFallback,
      effective_workers: 1,
      planned_chunks: if n_elements > 0 {
        1
      } else {
        0
      },
      deterministic: config.deterministic,
      shared_layout: None,
      reason: why,
      capabilities: caps,
    }
  }
  let mut chunks = available_workers * config.min_chunks_per_worker
  if chunks < available_workers {
    chunks = available_workers
  }
  if chunks > n_elements {
    chunks = n_elements
  }
  if chunks < 1 {
    chunks = 1
  }
  let shared_layout = match wasm_worker_shared_layout(chunks) {
    Ok(value) => Some(value)
    Err(_) => None
  }
  WasmWorkerPlan::{
    mode: SharedArrayBufferWorker,
    effective_workers: available_workers,
    planned_chunks: chunks,
    deterministic: config.deterministic,
    shared_layout,
    reason: "SharedArrayBufferWorker mode planned from real host capability probe",
    capabilities: caps,
  }
}
