///|
/// A4 end-to-end zero-copy / single-copy pipeline primitives: external JS
/// TypedArray/SharedArrayBuffer views, native raw pointers (NumPy ctypes-style
/// buffers), aligned Workspace staging, vector/CSR views and copy accounting.

///|
#derive(Eq, Debug)
pub(all) enum ZeroCopyBackingKind {
  ManagedBuffer
  WorkspaceAlignedBuffer
  JsTypedArrayBuffer
  JsSharedArrayBuffer
  NativeRawPointer
  WorkspaceStagedCopy
}

///|
pub fn ZeroCopyBackingKind::name(self : ZeroCopyBackingKind) -> String {
  match self {
    ManagedBuffer => "managed_buffer"
    WorkspaceAlignedBuffer => "workspace_aligned_buffer"
    JsTypedArrayBuffer => "js_typed_array"
    JsSharedArrayBuffer => "js_shared_array_buffer"
    NativeRawPointer => "native_raw_pointer"
    WorkspaceStagedCopy => "workspace_staged_copy"
  }
}

///|
#derive(Eq, Debug)
pub(all) enum ZeroCopyCopyMode {
  ZeroCopyShared
  SingleCopyAligned
}

///|
pub fn ZeroCopyCopyMode::name(self : ZeroCopyCopyMode) -> String {
  match self {
    ZeroCopyShared => "zero_copy_shared"
    SingleCopyAligned => "single_copy_aligned"
  }
}

///|
pub(all) struct ExternalByteBuffer {
  bytes : FixedArray[Byte]
  length_f64 : Int32
  byte_offset : Int32
  shared : Bool
  aligned_chunk_64 : Bool
  aligned_f64 : Bool
  kind : ZeroCopyBackingKind
}

///|
pub(all) struct ExternalI32Buffer {
  bytes : FixedArray[Byte]
  length_i32 : Int32
  byte_offset : Int32
  shared : Bool
  aligned_chunk_64 : Bool
  aligned_i32 : Bool
  kind : ZeroCopyBackingKind
}

///|
pub(all) struct NativeRawBuffer {
  address : UInt64
  byte_length : Int64
  alignment_bytes : Int32
}

///|
pub(all) struct NativeRawVector {
  address : UInt64
  length : Int32
}

///|
pub(all) struct NativeRawCsr {
  row_ptr_address : UInt64
  row_ptr_length : Int32
  col_indices_address : UInt64
  col_indices_length : Int32
  values_address : UInt64
  values_length : Int32
}

///|
pub(all) struct ExternalCsrBytes {
  row_ptr : ExternalI32Buffer
  col_indices : ExternalI32Buffer
  values : ExternalByteBuffer
}

///|
pub(all) struct WorkspaceStagedCsr {
  row_ptr : Array[Int32]
  col_indices : Array[Int32]
  values : AlignedBlock
  capacity_nnz : Int32
}

///|
pub(all) enum ZeroCopyVector {
  ZcManaged(Array[Double])
  ZcWorkspaceAligned(AlignedBlock, Int32)
  ZcJsBytes(ExternalByteBuffer)
  ZcNativeRaw(NativeRawVector)
}

///|
pub(all) enum ZeroCopyCsrBacking {
  CsrManaged(@core.SparseMatrix[Double])
  CsrJsBytes(ExternalCsrBytes)
  CsrNativeRaw(NativeRawCsr)
  CsrWorkspaceStaged(WorkspaceStagedCsr)
}

///|
pub struct ZeroCopyCsrView {
  backing : ZeroCopyCsrBacking
  rows : Int32
  cols : Int32
  nnz : Int32
}

///|
pub(all) struct ZeroCopyImportReport {
  source_kind : ZeroCopyBackingKind
  copy_mode : ZeroCopyCopyMode
  copy_count : Int32
  copied_bytes : Int64
  input_bytes : Int64
  alignment_bytes : Int32
  alignment_mode : AlignmentMode
  alignment_checked : Bool
  alignment_verified : Bool
  bounds_validated : Bool
  finite_validated : Bool
  zero_copy_achieved : Bool
  workspace_pool_allocations_delta : Int64
  workspace_pool_bytes_delta : Int64
  workspace_reuse_hits_delta : Int64
  aligned_allocations_delta : Int64
  aligned_bytes_allocated_delta : Int64
  aligned_peak_live_bytes : Int64
  note : String
}

///|
pub(all) struct ZeroCopyVectorImport {
  vector : ZeroCopyVector
  report : ZeroCopyImportReport
}

///|
pub(all) struct ZeroCopyCsrImport {
  view : ZeroCopyCsrView
  report : ZeroCopyImportReport
}

///|
pub(all) struct ZeroCopyOperationReport {
  operation : String
  csr_kind : ZeroCopyBackingKind?
  input_kind : ZeroCopyBackingKind?
  output_kind : ZeroCopyBackingKind
  csr_copy_count : Int32
  input_copy_count : Int32
  output_copy_count : Int32
  total_copy_count : Int32
  input_bytes : Int64
  output_bytes : Int64
  copied_bytes : Int64
  zero_copy_achieved : Bool
  peak_bytes : Int64
  workspace_pool_allocations_delta : Int64
  workspace_pool_bytes_delta : Int64
  workspace_reuse_hits_delta : Int64
  aligned_allocations_delta : Int64
  aligned_bytes_allocated_delta : Int64
  aligned_peak_live_bytes : Int64
  bounds_validated : Bool
  finite_validated : Bool
  alignment_mode : AlignmentMode
  alignment_verified : Bool
  note : String
}

///|
pub fn ZeroCopyOperationReport::within_copy_budget(
  self : ZeroCopyOperationReport,
  max_copies : Int32,
) -> Bool {
  self.total_copy_count <= max_copies
}

///|
pub fn ZeroCopyOperationReport::within_peak_budget(
  self : ZeroCopyOperationReport,
  max_bytes : Int64,
) -> Bool {
  self.peak_bytes <= max_bytes
}

///|
pub(all) struct ZeroCopyScalarResult {
  value : Double
  report : ZeroCopyOperationReport
}

///|
pub(all) struct ZeroCopySolveResult {
  report : ZeroCopyOperationReport
  converged : Bool
  iterations : Int32
  initial_residual_norm : Double
  final_residual_norm : Double
}

///|
pub(all) struct ZeroCopyExportReport {
  target_kind : ZeroCopyBackingKind
  copy_count : Int32
  copied_bytes : Int64
  alignment_mode : AlignmentMode
  alignment_verified : Bool
  bounds_validated : Bool
  finite_validated : Bool
}

///|
// ---------- Native raw pointer FFI ----------

///|
#cfg(target="native")
extern "C" fn native_raw_alloc_ffi(
  byte_length : Int64,
  alignment_bytes : Int32,
) -> UInt64 = "mbt_runtime_raw_alloc"

///|
#cfg(target="native")
extern "C" fn native_raw_free_ffi(address : UInt64) -> Unit = "mbt_runtime_raw_free"

///|
#cfg(target="native")
extern "C" fn native_raw_is_aligned_ffi(
  address : UInt64,
  alignment_bytes : Int32,
) -> Int32 = "mbt_runtime_raw_is_aligned"

///|
#cfg(target="native")
extern "C" fn native_raw_load_f64_ffi(
  address : UInt64,
  index : Int32,
) -> Double = "mbt_runtime_raw_load_f64"

///|
#cfg(target="native")
extern "C" fn native_raw_store_f64_ffi(
  address : UInt64,
  index : Int32,
  value : Double,
) -> Unit = "mbt_runtime_raw_store_f64"

///|
#cfg(target="native")
extern "C" fn native_raw_load_i32_ffi(address : UInt64, index : Int32) -> Int32 = "mbt_runtime_raw_load_i32"

///|
#cfg(target="native")
extern "C" fn native_raw_store_i32_ffi(
  address : UInt64,
  index : Int32,
  value : Int32,
) -> Unit = "mbt_runtime_raw_store_i32"

///|
#cfg(not(target="native"))
fn native_raw_alloc_ffi(
  _byte_length : Int64,
  _alignment_bytes : Int32,
) -> UInt64 {
  0UL
}

///|
#cfg(not(target="native"))
fn native_raw_free_ffi(_address : UInt64) -> Unit {
  ()
}

///|
#cfg(not(target="native"))
fn native_raw_is_aligned_ffi(
  _address : UInt64,
  _alignment_bytes : Int32,
) -> Int32 {
  0
}

///|
#cfg(not(target="native"))
fn native_raw_load_f64_ffi(_address : UInt64, _index : Int32) -> Double {
  0.0
}

///|
#cfg(not(target="native"))
fn native_raw_store_f64_ffi(
  _address : UInt64,
  _index : Int32,
  _value : Double,
) -> Unit {
  ()
}

///|
#cfg(not(target="native"))
fn native_raw_load_i32_ffi(_address : UInt64, _index : Int32) -> Int32 {
  0
}

///|
#cfg(not(target="native"))
fn native_raw_store_i32_ffi(
  _address : UInt64,
  _index : Int32,
  _value : Int32,
) -> Unit {
  ()
}

///|
#cfg(target="native")
fn zero_copy_native_available() -> Bool {
  true
}

///|
#cfg(not(target="native"))
fn zero_copy_native_available() -> Bool {
  false
}

///|
pub fn native_raw_buffer_alloc(
  byte_length : Int64,
  alignment_bytes~ : Int32 = 64,
) -> Result[NativeRawBuffer, @core.SparseError] {
  if !zero_copy_native_available() || byte_length < 0L || alignment_bytes <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let address = native_raw_alloc_ffi(byte_length, alignment_bytes)
  if address == 0UL {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(NativeRawBuffer::{ address, byte_length, alignment_bytes, })
}

///|
pub fn NativeRawBuffer::free(self : NativeRawBuffer) -> Unit {
  native_raw_free_ffi(self.address)
}

///|
pub fn zero_copy_raw_load_f64(
  address : UInt64,
  index : Int32,
) -> Result[Double, @core.SparseError] {
  if !zero_copy_native_available() || address == 0UL || index < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(native_raw_load_f64_ffi(address, index))
}

///|
pub fn zero_copy_raw_store_f64(
  address : UInt64,
  index : Int32,
  value : Double,
) -> Result[Unit, @core.SparseError] {
  if !zero_copy_native_available() || address == 0UL || index < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  native_raw_store_f64_ffi(address, index, value)
  Ok(())
}

///|
pub fn zero_copy_raw_load_i32(
  address : UInt64,
  index : Int32,
) -> Result[Int32, @core.SparseError] {
  if !zero_copy_native_available() || address == 0UL || index < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(native_raw_load_i32_ffi(address, index))
}

///|
pub fn zero_copy_raw_store_i32(
  address : UInt64,
  index : Int32,
  value : Int32,
) -> Result[Unit, @core.SparseError] {
  if !zero_copy_native_available() || address == 0UL || index < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  native_raw_store_i32_ffi(address, index, value)
  Ok(())
}

///|
// ---------- JS TypedArray / SharedArrayBuffer FFI ----------

///|
#cfg(target="js")
extern "js" fn zero_copy_js_alloc_bytes_impl(
  byte_length : Int32,
  shared : Bool,
  byte_offset : Int32,
) -> FixedArray[Byte] =
  #|(byteLength, shared, byteOffset) => {
  #|  try {
  #|    const len = Math.max(0, byteLength | 0);
  #|    const offset = Math.max(0, byteOffset | 0);
  #|    const total = offset + len;
  #|    const buffer = shared ? new SharedArrayBuffer(total) : new ArrayBuffer(total);
  #|    return new Uint8Array(buffer, offset, len);
  #|  } catch (_e) {
  #|    return new Uint8Array(0);
  #|  }
  #|}

///|
#cfg(target="js")
extern "js" fn zero_copy_js_byte_offset(bytes : FixedArray[Byte]) -> Int32 =
  #|(bytes) => bytes.byteOffset | 0

///|
#cfg(target="js")
extern "js" fn zero_copy_js_is_shared(bytes : FixedArray[Byte]) -> Bool =
  #|(bytes) => (typeof SharedArrayBuffer !== "undefined" && bytes.buffer instanceof SharedArrayBuffer)

///|
#cfg(target="js")
extern "js" fn zero_copy_js_load_f64(
  bytes : FixedArray[Byte],
  index : Int32,
) -> Double =
  #|(bytes, index) => {
  #|  if ((bytes.byteOffset & 7) === 0) {
  #|    const cache = globalThis.__mbtSparseF64Views || (globalThis.__mbtSparseF64Views = new WeakMap());
  #|    let view = cache.get(bytes);
  #|    if (!view) {
  #|      view = new Float64Array(bytes.buffer, bytes.byteOffset, bytes.byteLength >> 3);
  #|      cache.set(bytes, view);
  #|    }
  #|    return view[index];
  #|  }
  #|  const dvCache = globalThis.__mbtSparseF64DataViews || (globalThis.__mbtSparseF64DataViews = new WeakMap());
  #|  let dv = dvCache.get(bytes);
  #|  if (!dv) { dv = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength); dvCache.set(bytes, dv); }
  #|  return dv.getFloat64(index * 8, true);
  #|}

///|
#cfg(target="js")
extern "js" fn zero_copy_js_store_f64(
  bytes : FixedArray[Byte],
  index : Int32,
  value : Double,
) -> Unit =
  #|(bytes, index, value) => {
  #|  if ((bytes.byteOffset & 7) === 0) {
  #|    const cache = globalThis.__mbtSparseF64Views || (globalThis.__mbtSparseF64Views = new WeakMap());
  #|    let view = cache.get(bytes);
  #|    if (!view) {
  #|      view = new Float64Array(bytes.buffer, bytes.byteOffset, bytes.byteLength >> 3);
  #|      cache.set(bytes, view);
  #|    }
  #|    view[index] = value;
  #|    return;
  #|  }
  #|  const dvCache = globalThis.__mbtSparseF64DataViews || (globalThis.__mbtSparseF64DataViews = new WeakMap());
  #|  let dv = dvCache.get(bytes);
  #|  if (!dv) { dv = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength); dvCache.set(bytes, dv); }
  #|  dv.setFloat64(index * 8, value, true);
  #|}

///|
#cfg(target="js")
extern "js" fn zero_copy_js_load_i32(
  bytes : FixedArray[Byte],
  index : Int32,
) -> Int32 =
  #|(bytes, index) => {
  #|  if ((bytes.byteOffset & 3) === 0) {
  #|    const cache = globalThis.__mbtSparseI32Views || (globalThis.__mbtSparseI32Views = new WeakMap());
  #|    let view = cache.get(bytes);
  #|    if (!view) {
  #|      view = new Int32Array(bytes.buffer, bytes.byteOffset, bytes.byteLength >> 2);
  #|      cache.set(bytes, view);
  #|    }
  #|    return view[index] | 0;
  #|  }
  #|  const dvCache = globalThis.__mbtSparseI32DataViews || (globalThis.__mbtSparseI32DataViews = new WeakMap());
  #|  let dv = dvCache.get(bytes);
  #|  if (!dv) { dv = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength); dvCache.set(bytes, dv); }
  #|  return dv.getInt32(index * 4, true) | 0;
  #|}

///|
#cfg(target="js")
extern "js" fn zero_copy_js_store_i32(
  bytes : FixedArray[Byte],
  index : Int32,
  value : Int32,
) -> Unit =
  #|(bytes, index, value) => {
  #|  if ((bytes.byteOffset & 3) === 0) {
  #|    const cache = globalThis.__mbtSparseI32Views || (globalThis.__mbtSparseI32Views = new WeakMap());
  #|    let view = cache.get(bytes);
  #|    if (!view) {
  #|      view = new Int32Array(bytes.buffer, bytes.byteOffset, bytes.byteLength >> 2);
  #|      cache.set(bytes, view);
  #|    }
  #|    view[index] = value | 0;
  #|    return;
  #|  }
  #|  const dvCache = globalThis.__mbtSparseI32DataViews || (globalThis.__mbtSparseI32DataViews = new WeakMap());
  #|  let dv = dvCache.get(bytes);
  #|  if (!dv) { dv = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength); dvCache.set(bytes, dv); }
  #|  dv.setInt32(index * 4, value | 0, true);
  #|}

///|
#cfg(not(target="js"))
fn zero_copy_js_alloc_bytes_impl(
  _byte_length : Int32,
  _shared : Bool,
  _byte_offset : Int32,
) -> FixedArray[Byte] {
  FixedArray::make(0, b'\x00')
}

///|
#cfg(not(target="js"))
fn zero_copy_js_byte_offset(_bytes : FixedArray[Byte]) -> Int32 {
  0
}

///|
#cfg(not(target="js"))
fn zero_copy_js_is_shared(_bytes : FixedArray[Byte]) -> Bool {
  false
}

///|
#cfg(not(target="js"))
fn zero_copy_js_load_f64(_bytes : FixedArray[Byte], _index : Int32) -> Double {
  0.0
}

///|
#cfg(not(target="js"))
fn zero_copy_js_store_f64(
  _bytes : FixedArray[Byte],
  _index : Int32,
  _value : Double,
) -> Unit {
  ()
}

///|
#cfg(not(target="js"))
fn zero_copy_js_load_i32(_bytes : FixedArray[Byte], _index : Int32) -> Int32 {
  0
}

///|
#cfg(not(target="js"))
fn zero_copy_js_store_i32(
  _bytes : FixedArray[Byte],
  _index : Int32,
  _value : Int32,
) -> Unit {
  ()
}

///|
#cfg(target="js")
fn zero_copy_js_target() -> Bool {
  true
}

///|
#cfg(not(target="js"))
fn zero_copy_js_target() -> Bool {
  false
}

///|
pub fn zero_copy_js_alloc_f64_bytes(
  length : Int32,
  shared~ : Bool = false,
  byte_offset~ : Int32 = 0,
) -> Result[FixedArray[Byte], @core.SparseError] {
  if !zero_copy_js_target() || length < 0 || byte_offset < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let length64 = length.to_int64() * 8L
  if length64 > 2147483647L || byte_offset.to_int64() + length64 > 2147483647L {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let bytes = zero_copy_js_alloc_bytes_impl(
    length64.to_int(),
    shared,
    byte_offset,
  )
  if bytes.length() != length64.to_int() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(bytes)
}

///|
pub fn zero_copy_js_alloc_i32_bytes(
  length : Int32,
  shared~ : Bool = false,
  byte_offset~ : Int32 = 0,
) -> Result[FixedArray[Byte], @core.SparseError] {
  if !zero_copy_js_target() || length < 0 || byte_offset < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let length_bytes = length.to_int64() * 4L
  if length_bytes > 2147483647L ||
    byte_offset.to_int64() + length_bytes > 2147483647L {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let bytes = zero_copy_js_alloc_bytes_impl(
    length_bytes.to_int(),
    shared,
    byte_offset,
  )
  if bytes.length() != length_bytes.to_int() {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(bytes)
}

///|
fn zero_copy_ext_f64_load(
  buffer : ExternalByteBuffer,
  index : Int32,
) -> Result[Double, @core.SparseError] {
  if index < 0 || index >= buffer.length_f64 || !zero_copy_js_target() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(zero_copy_js_load_f64(buffer.bytes, index))
}

///|
fn zero_copy_ext_f64_store(
  buffer : ExternalByteBuffer,
  index : Int32,
  value : Double,
) -> Result[Unit, @core.SparseError] {
  if index < 0 || index >= buffer.length_f64 || !zero_copy_js_target() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !runtime_is_finite(value) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  zero_copy_js_store_f64(buffer.bytes, index, value)
  Ok(())
}

///|
fn zero_copy_ext_i32_load(
  buffer : ExternalI32Buffer,
  index : Int32,
) -> Result[Int32, @core.SparseError] {
  if index < 0 || index >= buffer.length_i32 || !zero_copy_js_target() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(zero_copy_js_load_i32(buffer.bytes, index))
}

///|
pub fn zero_copy_wrap_js_f64_buffer(
  bytes : FixedArray[Byte],
) -> Result[ExternalByteBuffer, @core.SparseError] {
  if !zero_copy_js_target() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if bytes.length() < 0 || bytes.length() % 8 != 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let offset = zero_copy_js_byte_offset(bytes)
  let shared = zero_copy_js_is_shared(bytes)
  let kind = if shared { JsSharedArrayBuffer } else { JsTypedArrayBuffer }
  Ok(ExternalByteBuffer::{
    bytes,
    length_f64: bytes.length() / 8,
    byte_offset: offset,
    shared,
    aligned_chunk_64: offset % alignment_bytes_64 == 0,
    aligned_f64: offset % 8 == 0,
    kind,
  })
}

///|
pub fn zero_copy_wrap_js_i32_buffer(
  bytes : FixedArray[Byte],
) -> Result[ExternalI32Buffer, @core.SparseError] {
  if !zero_copy_js_target() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if bytes.length() < 0 || bytes.length() % 4 != 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let offset = zero_copy_js_byte_offset(bytes)
  let shared = zero_copy_js_is_shared(bytes)
  let kind = if shared { JsSharedArrayBuffer } else { JsTypedArrayBuffer }
  Ok(ExternalI32Buffer::{
    bytes,
    length_i32: bytes.length() / 4,
    byte_offset: offset,
    shared,
    aligned_chunk_64: offset % alignment_bytes_64 == 0,
    aligned_i32: offset % 4 == 0,
    kind,
  })
}

///|
// ---------- Vector view accessors ----------

///|
pub fn zero_copy_vector_length(vector : ZeroCopyVector) -> Int32 {
  match vector {
    ZcManaged(values) => values.length()
    ZcWorkspaceAligned(block, length) => {
      let _ = block
      length
    }
    ZcJsBytes(buffer) => buffer.length_f64
    ZcNativeRaw(raw) => raw.length
  }
}

///|
pub fn zero_copy_vector_kind(vector : ZeroCopyVector) -> ZeroCopyBackingKind {
  match vector {
    ZcManaged(_) => ManagedBuffer
    ZcWorkspaceAligned(_, _) => WorkspaceAlignedBuffer
    ZcJsBytes(buffer) => buffer.kind
    ZcNativeRaw(_) => NativeRawPointer
  }
}

///|
pub fn zero_copy_vector_alignment_mode(
  vector : ZeroCopyVector,
) -> AlignmentMode {
  match vector {
    ZcManaged(_) => LogicalChunkFallback
    ZcWorkspaceAligned(block, _) => block.mode()
    ZcJsBytes(_) => LogicalChunkFallback
    ZcNativeRaw(_) => AddressAligned64
  }
}

///|
pub fn zero_copy_vector_load(
  vector : ZeroCopyVector,
  index : Int32,
) -> Result[Double, @core.SparseError] {
  match vector {
    ZcManaged(values) =>
      if index < 0 || index >= values.length() {
        Err(@core.SparseError::DimensionMismatch)
      } else {
        Ok(values[index])
      }
    ZcWorkspaceAligned(block, length) =>
      if index < 0 || index >= length {
        Err(@core.SparseError::DimensionMismatch)
      } else {
        block.get(index)
      }
    ZcJsBytes(buffer) => zero_copy_ext_f64_load(buffer, index)
    ZcNativeRaw(raw) =>
      if index < 0 || index >= raw.length {
        Err(@core.SparseError::DimensionMismatch)
      } else {
        zero_copy_raw_load_f64(raw.address, index)
      }
  }
}

///|
pub fn zero_copy_vector_store(
  vector : ZeroCopyVector,
  index : Int32,
  value : Double,
) -> Result[Unit, @core.SparseError] {
  if !runtime_is_finite(value) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  match vector {
    ZcManaged(values) =>
      if index < 0 || index >= values.length() {
        Err(@core.SparseError::DimensionMismatch)
      } else {
        values[index] = value
        Ok(())
      }
    ZcWorkspaceAligned(block, length) =>
      if index < 0 || index >= length {
        Err(@core.SparseError::DimensionMismatch)
      } else {
        block.set(index, value)
      }
    ZcJsBytes(buffer) => zero_copy_ext_f64_store(buffer, index, value)
    ZcNativeRaw(raw) =>
      if index < 0 || index >= raw.length {
        Err(@core.SparseError::DimensionMismatch)
      } else {
        zero_copy_raw_store_f64(raw.address, index, value)
      }
  }
}

///|
pub fn zero_copy_vector_validate_finite(
  vector : ZeroCopyVector,
) -> Result[Unit, @core.SparseError] {
  let length = zero_copy_vector_length(vector)
  for index = 0; index < length; index = index + 1 {
    let value = match zero_copy_vector_load(vector, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(())
}

///|
// ---------- CSR view accessors ----------

///|
pub fn zero_copy_csr_rows(view : ZeroCopyCsrView) -> Int32 {
  view.rows
}

///|
pub fn zero_copy_csr_cols(view : ZeroCopyCsrView) -> Int32 {
  view.cols
}

///|
pub fn zero_copy_csr_nnz(view : ZeroCopyCsrView) -> Int32 {
  view.nnz
}

///|
pub fn zero_copy_csr_backing_kind(
  view : ZeroCopyCsrView,
) -> ZeroCopyBackingKind {
  match view.backing {
    CsrManaged(_) => ManagedBuffer
    CsrJsBytes(_) => JsTypedArrayBuffer
    CsrNativeRaw(_) => NativeRawPointer
    CsrWorkspaceStaged(_) => WorkspaceStagedCopy
  }
}

///|
pub fn zero_copy_csr_row_ptr(
  view : ZeroCopyCsrView,
  row : Int32,
) -> Result[Int32, @core.SparseError] {
  if row < 0 || row > view.rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match view.backing {
    CsrManaged(matrix) => Ok(matrix.row_ptr[row])
    CsrJsBytes(ext) => zero_copy_ext_i32_load(ext.row_ptr, row)
    CsrNativeRaw(raw) =>
      if row >= raw.row_ptr_length {
        Err(@core.SparseError::DimensionMismatch)
      } else {
        zero_copy_raw_load_i32(raw.row_ptr_address, row)
      }
    CsrWorkspaceStaged(staged) =>
      if row >= staged.row_ptr.length() {
        Err(@core.SparseError::DimensionMismatch)
      } else {
        Ok(staged.row_ptr[row])
      }
  }
}

///|
pub fn zero_copy_csr_col(
  view : ZeroCopyCsrView,
  position : Int32,
) -> Result[Int32, @core.SparseError] {
  if position < 0 || position >= view.nnz {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match view.backing {
    CsrManaged(matrix) => Ok(matrix.col_indices[position])
    CsrJsBytes(ext) => zero_copy_ext_i32_load(ext.col_indices, position)
    CsrNativeRaw(raw) =>
      if position >= raw.col_indices_length {
        Err(@core.SparseError::DimensionMismatch)
      } else {
        zero_copy_raw_load_i32(raw.col_indices_address, position)
      }
    CsrWorkspaceStaged(staged) =>
      if position >= staged.col_indices.length() {
        Err(@core.SparseError::DimensionMismatch)
      } else {
        Ok(staged.col_indices[position])
      }
  }
}

///|
pub fn zero_copy_csr_value(
  view : ZeroCopyCsrView,
  position : Int32,
) -> Result[Double, @core.SparseError] {
  if position < 0 || position >= view.nnz {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match view.backing {
    CsrManaged(matrix) => Ok(matrix.values[position])
    CsrJsBytes(ext) => zero_copy_ext_f64_load(ext.values, position)
    CsrNativeRaw(raw) =>
      if position >= raw.values_length {
        Err(@core.SparseError::DimensionMismatch)
      } else {
        zero_copy_raw_load_f64(raw.values_address, position)
      }
    CsrWorkspaceStaged(staged) =>
      if position >= staged.capacity_nnz {
        Err(@core.SparseError::DimensionMismatch)
      } else {
        staged.values.get(position)
      }
  }
}

///|
pub fn zero_copy_csr_validate(
  view : ZeroCopyCsrView,
) -> Result[Unit, @core.SparseError] {
  if view.rows < 0 || view.cols < 0 || view.nnz < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let first = match zero_copy_csr_row_ptr(view, 0) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if first != 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let last = match zero_copy_csr_row_ptr(view, view.rows) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if last != view.nnz {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for row = 0; row < view.rows; row = row + 1 {
    let start = match zero_copy_csr_row_ptr(view, row) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let end = match zero_copy_csr_row_ptr(view, row + 1) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if start < 0 || end < start || end > view.nnz {
      return Err(@core.SparseError::DimensionMismatch)
    }
  }
  for position = 0; position < view.nnz; position = position + 1 {
    let col = match zero_copy_csr_col(view, position) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if col < 0 || col >= view.cols {
      return Err(@core.SparseError::DimensionMismatch)
    }
    let value = match zero_copy_csr_value(view, position) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(())
}

///|
// ---------- Import helpers ----------

///|
fn zero_copy_ws_report(
  source_kind : ZeroCopyBackingKind,
  copy_mode : ZeroCopyCopyMode,
  copy_count : Int32,
  copied_bytes : Int64,
  input_bytes : Int64,
  alignment_mode : AlignmentMode,
  alignment_checked : Bool,
  alignment_verified : Bool,
  zero_copy_achieved : Bool,
  before : WorkspaceStats,
  after : WorkspaceStats,
  aligned_before : WorkspaceAlignedStats,
  aligned_after : WorkspaceAlignedStats,
  note : String,
) -> ZeroCopyImportReport {
  ZeroCopyImportReport::{
    source_kind,
    copy_mode,
    copy_count,
    copied_bytes,
    input_bytes,
    alignment_bytes: alignment_bytes_64,
    alignment_mode,
    alignment_checked,
    alignment_verified,
    bounds_validated: true,
    finite_validated: true,
    zero_copy_achieved,
    workspace_pool_allocations_delta: after.pool.allocations -
    before.pool.allocations,
    workspace_pool_bytes_delta: after.pool.allocation_bytes -
    before.pool.allocation_bytes,
    workspace_reuse_hits_delta: after.reuse_hits - before.reuse_hits,
    aligned_allocations_delta: aligned_after.allocations -
    aligned_before.allocations,
    aligned_bytes_allocated_delta: aligned_after.bytes_allocated -
    aligned_before.bytes_allocated,
    aligned_peak_live_bytes: aligned_after.peak_live_bytes,
    note,
  }
}

///|
pub fn zero_copy_import_csr_managed(
  matrix : @core.SparseMatrix[Double],
) -> Result[ZeroCopyCsrImport, @core.SparseError] {
  let rows = if matrix.row_ptr.length() > 0 {
    matrix.row_ptr.length() - 1
  } else {
    -1
  }
  let view = ZeroCopyCsrView::{
    backing: CsrManaged(matrix),
    rows,
    cols: matrix.cols,
    nnz: matrix.values.length(),
  }
  match zero_copy_csr_validate(view) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  Ok(ZeroCopyCsrImport::{
    view,
    report: ZeroCopyImportReport::{
      source_kind: ManagedBuffer,
      copy_mode: ZeroCopyShared,
      copy_count: 0,
      copied_bytes: 0L,
      input_bytes: 0L,
      alignment_bytes: alignment_bytes_64,
      alignment_mode: LogicalChunkFallback,
      alignment_checked: false,
      alignment_verified: true,
      bounds_validated: true,
      finite_validated: true,
      zero_copy_achieved: true,
      workspace_pool_allocations_delta: 0L,
      workspace_pool_bytes_delta: 0L,
      workspace_reuse_hits_delta: 0L,
      aligned_allocations_delta: 0L,
      aligned_bytes_allocated_delta: 0L,
      aligned_peak_live_bytes: 0L,
      note: "managed CSR arrays are viewed directly without copying",
    },
  })
}

///|
pub fn zero_copy_import_vector_managed(
  values : Array[Double],
) -> Result[ZeroCopyVectorImport, @core.SparseError] {
  let vector = ZcManaged(values)
  match zero_copy_vector_validate_finite(vector) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  Ok(ZeroCopyVectorImport::{
    vector,
    report: ZeroCopyImportReport::{
      source_kind: ManagedBuffer,
      copy_mode: ZeroCopyShared,
      copy_count: 0,
      copied_bytes: 0L,
      input_bytes: values.length().to_int64() * 8L,
      alignment_bytes: alignment_bytes_64,
      alignment_mode: LogicalChunkFallback,
      alignment_checked: false,
      alignment_verified: true,
      bounds_validated: true,
      finite_validated: true,
      zero_copy_achieved: true,
      workspace_pool_allocations_delta: 0L,
      workspace_pool_bytes_delta: 0L,
      workspace_reuse_hits_delta: 0L,
      aligned_allocations_delta: 0L,
      aligned_bytes_allocated_delta: 0L,
      aligned_peak_live_bytes: 0L,
      note: "managed vector is used directly without copying",
    },
  })
}

///|
fn zero_copy_copy_bytes_to_workspace_vector(
  bytes : ExternalByteBuffer,
  workspace : Workspace,
) -> Result[ZeroCopyVector, @core.SparseError] {
  let length = bytes.length_f64
  let block = match
    workspace.temp_aligned_block("zero_copy.vector.aligned", length) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  for index = 0; index < length; index = index + 1 {
    let value = match zero_copy_ext_f64_load(bytes, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    match block.set(index, value) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
  }
  Ok(ZcWorkspaceAligned(block, length))
}

///|
pub fn zero_copy_import_vector_bytes(
  bytes : FixedArray[Byte],
  workspace : Workspace,
) -> Result[ZeroCopyVectorImport, @core.SparseError] {
  let buffer = match zero_copy_wrap_js_f64_buffer(bytes) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let before = workspace.stats()
  let aligned_before = workspace.aligned_stats()
  let shareable = buffer.aligned_f64 &&
    buffer.aligned_chunk_64 &&
    zero_copy_js_target()
  if shareable {
    let vector = ZcJsBytes(buffer)
    match zero_copy_vector_validate_finite(vector) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
    return Ok(ZeroCopyVectorImport::{
      vector,
      report: zero_copy_ws_report(
        buffer.kind,
        ZeroCopyShared,
        0,
        0L,
        buffer.length_f64.to_int64() * 8L,
        LogicalChunkFallback,
        true,
        true,
        true,
        before,
        workspace.stats(),
        aligned_before,
        workspace.aligned_stats(),
        "JS typed array / shared memory view is shared directly (chunk-offset aligned, Float64 view)",
      ),
    })
  }
  let vector = match
    zero_copy_copy_bytes_to_workspace_vector(buffer, workspace) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  match zero_copy_vector_validate_finite(vector) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let after = workspace.stats()
  let aligned_after = workspace.aligned_stats()
  let (mode, verified) = match vector {
    ZcWorkspaceAligned(block, _) => (block.mode(), block.address_aligned())
    _ => (LogicalChunkFallback, false)
  }
  Ok(ZeroCopyVectorImport::{
    vector,
    report: zero_copy_ws_report(
      buffer.kind,
      SingleCopyAligned,
      1,
      buffer.length_f64.to_int64() * 8L,
      buffer.length_f64.to_int64() * 8L,
      mode,
      true,
      verified,
      false,
      before,
      after,
      aligned_before,
      aligned_after,
      if buffer.aligned_f64 {
        "JS buffer offset is not 64-byte chunk aligned; copied once into aligned Workspace block"
      } else {
        "JS buffer offset is not Float64 aligned; copied once into aligned Workspace block"
      },
    ),
  })
}

///|
pub fn zero_copy_import_vector_raw(
  address : UInt64,
  length : Int32,
  workspace : Workspace,
) -> Result[ZeroCopyVectorImport, @core.SparseError] {
  if length < 0 || !zero_copy_native_available() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if length > 0 && address == 0UL {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let input_bytes = length.to_int64() * 8L
  let before = workspace.stats()
  let aligned_before = workspace.aligned_stats()
  let aligned = length == 0 ||
    native_raw_is_aligned_ffi(address, alignment_bytes_64) != 0
  if aligned {
    let vector = ZcNativeRaw(NativeRawVector::{ address, length, })
    match zero_copy_vector_validate_finite(vector) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
    return Ok(ZeroCopyVectorImport::{
      vector,
      report: zero_copy_ws_report(
        NativeRawPointer,
        ZeroCopyShared,
        0,
        0L,
        input_bytes,
        AddressAligned64,
        true,
        true,
        true,
        before,
        workspace.stats(),
        aligned_before,
        workspace.aligned_stats(),
        "native raw pointer is 64-byte aligned and shared directly",
      ),
    })
  }
  let block = match
    workspace.temp_aligned_block("zero_copy.vector.aligned", length) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  for index = 0; index < length; index = index + 1 {
    let value = match zero_copy_raw_load_f64(address, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    match block.set(index, value) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
  }
  let vector = ZcWorkspaceAligned(block, length)
  let after = workspace.stats()
  let aligned_after = workspace.aligned_stats()
  Ok(ZeroCopyVectorImport::{
    vector,
    report: zero_copy_ws_report(
      NativeRawPointer,
      SingleCopyAligned,
      1,
      input_bytes,
      input_bytes,
      block.mode(),
      true,
      block.address_aligned(),
      false,
      before,
      after,
      aligned_before,
      aligned_after,
      "native raw pointer is not 64-byte aligned; copied once into aligned Workspace block",
    ),
  })
}

///|
pub fn zero_copy_js_store_f64_element(
  bytes : FixedArray[Byte],
  index : Int32,
  value : Double,
) -> Result[Unit, @core.SparseError] {
  if !zero_copy_js_target() ||
    index < 0 ||
    (index + 1).to_int64() * 8L > bytes.length().to_int64() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  zero_copy_js_store_f64(bytes, index, value)
  Ok(())
}

///|
pub fn zero_copy_js_store_i32_element(
  bytes : FixedArray[Byte],
  index : Int32,
  value : Int32,
) -> Result[Unit, @core.SparseError] {
  if !zero_copy_js_target() ||
    index < 0 ||
    (index + 1).to_int64() * 4L > bytes.length().to_int64() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  zero_copy_js_store_i32(bytes, index, value)
  Ok(())
}

///|
pub fn zero_copy_import_csr_bytes(
  row_ptr_bytes : FixedArray[Byte],
  col_indices_bytes : FixedArray[Byte],
  values_bytes : FixedArray[Byte],
  rows : Int32,
  cols : Int32,
  nnz : Int32,
  workspace : Workspace,
) -> Result[ZeroCopyCsrImport, @core.SparseError] {
  if rows < 0 || cols < 0 || nnz < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let row_ptr_len = (rows + 1).to_int64()
  let row_ptr_expected = row_ptr_len * 4L
  let col_expected = nnz.to_int64() * 4L
  let val_expected = nnz.to_int64() * 8L
  if row_ptr_expected > 2147483647L ||
    col_expected > 2147483647L ||
    val_expected > 2147483647L ||
    row_ptr_bytes.length().to_int64() != row_ptr_expected ||
    col_indices_bytes.length().to_int64() != col_expected ||
    values_bytes.length().to_int64() != val_expected {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let row_ptr = match zero_copy_wrap_js_i32_buffer(row_ptr_bytes) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let col_indices = match zero_copy_wrap_js_i32_buffer(col_indices_bytes) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let values = match zero_copy_wrap_js_f64_buffer(values_bytes) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if row_ptr.length_i32 != rows + 1 ||
    col_indices.length_i32 != nnz ||
    values.length_f64 != nnz {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let input_bytes = row_ptr_expected + col_expected + val_expected
  let before = workspace.stats()
  let aligned_before = workspace.aligned_stats()
  let shareable = row_ptr.aligned_chunk_64 &&
    col_indices.aligned_chunk_64 &&
    values.aligned_chunk_64 &&
    row_ptr.aligned_i32 &&
    col_indices.aligned_i32 &&
    values.aligned_f64 &&
    zero_copy_js_target()
  if shareable {
    let kind = if values.shared {
      JsSharedArrayBuffer
    } else {
      JsTypedArrayBuffer
    }
    let view = ZeroCopyCsrView::{
      backing: CsrJsBytes(ExternalCsrBytes::{ row_ptr, col_indices, values, }),
      rows,
      cols,
      nnz,
    }
    match zero_copy_csr_validate(view) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
    return Ok(ZeroCopyCsrImport::{
      view,
      report: zero_copy_ws_report(
        kind,
        ZeroCopyShared,
        0,
        0L,
        input_bytes,
        LogicalChunkFallback,
        true,
        true,
        true,
        before,
        workspace.stats(),
        aligned_before,
        workspace.aligned_stats(),
        "JS typed arrays for row_ptr/col_indices/values are shared directly (chunk-offset aligned)",
      ),
    })
  }
  let staged_row_ptr = match
    workspace.temp_ints("zero_copy.csr.row_ptr", rows + 1) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  for index = 0; index <= rows; index = index + 1 {
    staged_row_ptr[index] = match zero_copy_ext_i32_load(row_ptr, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
  }
  let staged_col_indices = match
    workspace.temp_ints("zero_copy.csr.col_indices", nnz) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  for index = 0; index < nnz; index = index + 1 {
    staged_col_indices[index] = match
      zero_copy_ext_i32_load(col_indices, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
  }
  let staged_values = match
    workspace.temp_aligned_block("zero_copy.csr.values", nnz) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  for index = 0; index < nnz; index = index + 1 {
    let value = match zero_copy_ext_f64_load(values, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    match staged_values.set(index, value) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
  }
  let view = ZeroCopyCsrView::{
    backing: CsrWorkspaceStaged(WorkspaceStagedCsr::{
      row_ptr: staged_row_ptr,
      col_indices: staged_col_indices,
      values: staged_values,
      capacity_nnz: nnz,
    }),
    rows,
    cols,
    nnz,
  }
  match zero_copy_csr_validate(view) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let after = workspace.stats()
  let aligned_after = workspace.aligned_stats()
  Ok(ZeroCopyCsrImport::{
    view,
    report: zero_copy_ws_report(
      WorkspaceStagedCopy,
      SingleCopyAligned,
      1,
      input_bytes,
      input_bytes,
      staged_values.mode(),
      true,
      staged_values.address_aligned(),
      false,
      before,
      after,
      aligned_before,
      aligned_after,
      "external CSR buffers were not shareable/aligned; copied once into Workspace staging",
    ),
  })
}

///|
pub fn zero_copy_import_csr_raw(
  row_ptr_address : UInt64,
  row_ptr_length : Int32,
  col_indices_address : UInt64,
  col_indices_length : Int32,
  values_address : UInt64,
  values_length : Int32,
  rows : Int32,
  cols : Int32,
  nnz : Int32,
  workspace : Workspace,
) -> Result[ZeroCopyCsrImport, @core.SparseError] {
  if !zero_copy_native_available() ||
    rows < 0 ||
    cols < 0 ||
    nnz < 0 ||
    row_ptr_length != rows + 1 ||
    col_indices_length != nnz ||
    values_length != nnz {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if (row_ptr_length > 0 && row_ptr_address == 0UL) ||
    (col_indices_length > 0 && col_indices_address == 0UL) ||
    (values_length > 0 && values_address == 0UL) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let input_bytes = (row_ptr_length.to_int64() + col_indices_length.to_int64()) *
    4L +
    values_length.to_int64() * 8L
  let before = workspace.stats()
  let aligned_before = workspace.aligned_stats()
  let shareable = native_raw_is_aligned_ffi(row_ptr_address, alignment_bytes_64) !=
    0 &&
    native_raw_is_aligned_ffi(col_indices_address, alignment_bytes_64) != 0 &&
    native_raw_is_aligned_ffi(values_address, alignment_bytes_64) != 0
  if shareable {
    let view = ZeroCopyCsrView::{
      backing: CsrNativeRaw(NativeRawCsr::{
        row_ptr_address,
        row_ptr_length,
        col_indices_address,
        col_indices_length,
        values_address,
        values_length,
      }),
      rows,
      cols,
      nnz,
    }
    match zero_copy_csr_validate(view) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
    return Ok(ZeroCopyCsrImport::{
      view,
      report: zero_copy_ws_report(
        NativeRawPointer,
        ZeroCopyShared,
        0,
        0L,
        input_bytes,
        AddressAligned64,
        true,
        true,
        true,
        before,
        workspace.stats(),
        aligned_before,
        workspace.aligned_stats(),
        "native raw CSR pointers are 64-byte aligned and shared directly",
      ),
    })
  }
  let staged_row_ptr = match
    workspace.temp_ints("zero_copy.csr.row_ptr", row_ptr_length) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  for index = 0; index < row_ptr_length; index = index + 1 {
    staged_row_ptr[index] = match
      zero_copy_raw_load_i32(row_ptr_address, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
  }
  let staged_col_indices = match
    workspace.temp_ints("zero_copy.csr.col_indices", col_indices_length) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  for index = 0; index < col_indices_length; index = index + 1 {
    staged_col_indices[index] = match
      zero_copy_raw_load_i32(col_indices_address, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
  }
  let staged_values = match
    workspace.temp_aligned_block("zero_copy.csr.values", values_length) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  for index = 0; index < values_length; index = index + 1 {
    let value = match zero_copy_raw_load_f64(values_address, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    match staged_values.set(index, value) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
  }
  let view = ZeroCopyCsrView::{
    backing: CsrWorkspaceStaged(WorkspaceStagedCsr::{
      row_ptr: staged_row_ptr,
      col_indices: staged_col_indices,
      values: staged_values,
      capacity_nnz: values_length,
    }),
    rows,
    cols,
    nnz,
  }
  match zero_copy_csr_validate(view) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let after = workspace.stats()
  let aligned_after = workspace.aligned_stats()
  Ok(ZeroCopyCsrImport::{
    view,
    report: zero_copy_ws_report(
      WorkspaceStagedCopy,
      SingleCopyAligned,
      1,
      input_bytes,
      input_bytes,
      staged_values.mode(),
      true,
      staged_values.address_aligned(),
      false,
      before,
      after,
      aligned_before,
      aligned_after,
      "native raw CSR pointers were not all 64-byte aligned; copied once into Workspace staging",
    ),
  })
}

///|
fn zero_copy_csr_spmv_array(
  view : ZeroCopyCsrView,
  x : Array[Double],
  y : Array[Double],
) -> Result[Unit, @core.SparseError] {
  if x.length() != view.cols || y.length() != view.rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for index = 0; index < x.length(); index = index + 1 {
    if !runtime_is_finite(x[index]) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  for row = 0; row < view.rows; row = row + 1 {
    let start = match zero_copy_csr_row_ptr(view, row) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let end = match zero_copy_csr_row_ptr(view, row + 1) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let mut sum = 0.0
    for position = start; position < end; position = position + 1 {
      let col = match zero_copy_csr_col(view, position) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let value = match zero_copy_csr_value(view, position) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      sum = sum + value * x[col]
      if !runtime_is_finite(sum) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    y[row] = sum
  }
  Ok(())
}

///|
fn zero_copy_csr_spmv_vector(
  view : ZeroCopyCsrView,
  x : ZeroCopyVector,
  y : ZeroCopyVector,
) -> Result[Unit, @core.SparseError] {
  if zero_copy_vector_length(x) != view.cols ||
    zero_copy_vector_length(y) != view.rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  match zero_copy_vector_validate_finite(x) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  for row = 0; row < view.rows; row = row + 1 {
    let start = match zero_copy_csr_row_ptr(view, row) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let end = match zero_copy_csr_row_ptr(view, row + 1) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let mut sum = 0.0
    for position = start; position < end; position = position + 1 {
      let col = match zero_copy_csr_col(view, position) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let value = match zero_copy_csr_value(view, position) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let x_value = match zero_copy_vector_load(x, col) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      sum = sum + value * x_value
      if !runtime_is_finite(sum) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    match zero_copy_vector_store(y, row, sum) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
  }
  Ok(())
}

///|
pub fn zero_copy_vector_dot(
  x : ZeroCopyVector,
  y : ZeroCopyVector,
) -> Result[Double, @core.SparseError] {
  let n = zero_copy_vector_length(x)
  if zero_copy_vector_length(y) != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let mut sum = 0.0
  for index = 0; index < n; index = index + 1 {
    let xv = match zero_copy_vector_load(x, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let yv = match zero_copy_vector_load(y, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !runtime_is_finite(xv) || !runtime_is_finite(yv) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    sum = sum + xv * yv
    if !runtime_is_finite(sum) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(sum)
}

///|
pub fn zero_copy_vector_norm2(
  x : ZeroCopyVector,
) -> Result[Double, @core.SparseError] {
  let n = zero_copy_vector_length(x)
  let mut sum = 0.0
  for index = 0; index < n; index = index + 1 {
    let xv = match zero_copy_vector_load(x, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !runtime_is_finite(xv) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    sum = sum + xv * xv
    if !runtime_is_finite(sum) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  Ok(sum.sqrt())
}

///|
fn zero_copy_vector_axpy_into(
  alpha : Double,
  x : ZeroCopyVector,
  y : ZeroCopyVector,
  out : ZeroCopyVector,
) -> Result[Unit, @core.SparseError] {
  if !runtime_is_finite(alpha) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let n = zero_copy_vector_length(x)
  if zero_copy_vector_length(y) != n || zero_copy_vector_length(out) != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for index = 0; index < n; index = index + 1 {
    let xv = match zero_copy_vector_load(x, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let yv = match zero_copy_vector_load(y, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !runtime_is_finite(xv) || !runtime_is_finite(yv) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let value = alpha * xv + yv
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    match zero_copy_vector_store(out, index, value) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
  }
  Ok(())
}

///|
pub fn zero_copy_export_vector(
  source : ZeroCopyVector,
  target : ZeroCopyVector,
) -> Result[ZeroCopyExportReport, @core.SparseError] {
  let n = zero_copy_vector_length(source)
  if zero_copy_vector_length(target) != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  for index = 0; index < n; index = index + 1 {
    let value = match zero_copy_vector_load(source, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    match zero_copy_vector_store(target, index, value) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
  }
  Ok(ZeroCopyExportReport::{
    target_kind: zero_copy_vector_kind(target),
    copy_count: 1,
    copied_bytes: n.to_int64() * 8L,
    alignment_mode: zero_copy_vector_alignment_mode(target),
    alignment_verified: match target {
      ZcWorkspaceAligned(block, _) => block.address_aligned()
      ZcNativeRaw(_) => true
      _ => true
    },
    bounds_validated: true,
    finite_validated: true,
  })
}

///|
fn zero_copy_peak_memory_bytes(
  before : WorkspaceStats,
  after : WorkspaceStats,
  aligned_before : WorkspaceAlignedStats,
  aligned_after : WorkspaceAlignedStats,
) -> (Int64, Int64, Int64) {
  let pool_peak_delta = after.pool.peak_live_bytes - before.pool.live_bytes
  let aligned_peak_delta = aligned_after.peak_live_bytes -
    aligned_before.live_bytes
  let safe_pool = if pool_peak_delta > 0L { pool_peak_delta } else { 0L }
  let safe_aligned = if aligned_peak_delta > 0L {
    aligned_peak_delta
  } else {
    0L
  }
  (safe_pool + safe_aligned, safe_pool, safe_aligned)
}

///|
fn zero_copy_make_operation_report(
  operation : String,
  csr_kind : ZeroCopyBackingKind?,
  input_kind : ZeroCopyBackingKind?,
  output : ZeroCopyVector,
  csr_copy_count : Int32,
  input_copy_count : Int32,
  output_copy_count : Int32,
  input_bytes : Int64,
  output_bytes : Int64,
  before : WorkspaceStats,
  after : WorkspaceStats,
  aligned_before : WorkspaceAlignedStats,
  aligned_after : WorkspaceAlignedStats,
  note : String,
) -> ZeroCopyOperationReport {
  let (peak_delta, _pool_peak, _aligned_peak) = zero_copy_peak_memory_bytes(
    before, after, aligned_before, aligned_after,
  )
  let peak = if aligned_after.peak_live_bytes > peak_delta {
    aligned_after.peak_live_bytes
  } else {
    peak_delta
  }
  let total = csr_copy_count + input_copy_count + output_copy_count
  let copied = if total > 0 { input_bytes + output_bytes } else { 0L }
  let mode = zero_copy_vector_alignment_mode(output)
  let verified = match output {
    ZcWorkspaceAligned(block, _) => block.address_aligned()
    _ =>
      match mode {
        AddressAligned64 => true
        LogicalChunkFallback => zero_copy_js_target()
      }
  }
  ZeroCopyOperationReport::{
    operation,
    csr_kind,
    input_kind,
    output_kind: zero_copy_vector_kind(output),
    csr_copy_count,
    input_copy_count,
    output_copy_count,
    total_copy_count: total,
    input_bytes,
    output_bytes,
    copied_bytes: copied,
    zero_copy_achieved: total == 0,
    peak_bytes: peak,
    workspace_pool_allocations_delta: after.pool.allocations -
    before.pool.allocations,
    workspace_pool_bytes_delta: after.pool.allocation_bytes -
    before.pool.allocation_bytes,
    workspace_reuse_hits_delta: after.reuse_hits - before.reuse_hits,
    aligned_allocations_delta: aligned_after.allocations -
    aligned_before.allocations,
    aligned_bytes_allocated_delta: aligned_after.bytes_allocated -
    aligned_before.bytes_allocated,
    aligned_peak_live_bytes: aligned_after.peak_live_bytes,
    bounds_validated: true,
    finite_validated: true,
    alignment_mode: mode,
    alignment_verified: verified,
    note,
  }
}

///|
pub fn zero_copy_spmv_direct(
  workspace : Workspace,
  view : ZeroCopyCsrView,
  x : ZeroCopyVector,
  out : ZeroCopyVector,
  csr_report~ : ZeroCopyImportReport? = None,
  x_report~ : ZeroCopyImportReport? = None,
) -> Result[ZeroCopyOperationReport, @core.SparseError] {
  workspace.reset_peak_memory()
  let before = workspace.stats()
  let aligned_before = workspace.aligned_stats()
  match zero_copy_csr_validate(view) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match zero_copy_csr_spmv_vector(view, x, out) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let after = workspace.stats()
  let aligned_after = workspace.aligned_stats()
  let csr_copy = match csr_report {
    Some(report) => report.copy_count
    None => 0
  }
  let x_copy = match x_report {
    Some(report) => report.copy_count
    None => 0
  }
  let csr_kind = match csr_report {
    Some(report) => Some(report.source_kind)
    None => Some(zero_copy_csr_backing_kind(view))
  }
  let x_kind = match x_report {
    Some(report) => Some(report.source_kind)
    None => Some(zero_copy_vector_kind(x))
  }
  Ok(
    zero_copy_make_operation_report(
      "spmv",
      csr_kind,
      x_kind,
      out,
      csr_copy,
      x_copy,
      0,
      view.nnz.to_int64() * 12L +
      (view.rows.to_int64() + view.cols.to_int64()) * 8L,
      view.rows.to_int64() * 8L,
      before,
      after,
      aligned_before,
      aligned_after,
      "SpMV executed directly from the imported CSR/vector views into the output view",
    ),
  )
}

///|
pub fn zero_copy_dot_direct(
  workspace : Workspace,
  x : ZeroCopyVector,
  y : ZeroCopyVector,
) -> Result[ZeroCopyScalarResult, @core.SparseError] {
  workspace.reset_peak_memory()
  let before = workspace.stats()
  let aligned_before = workspace.aligned_stats()
  let value = match zero_copy_vector_dot(x, y) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let after = workspace.stats()
  let aligned_after = workspace.aligned_stats()
  let n = zero_copy_vector_length(x)
  let report = zero_copy_make_operation_report(
    "dot",
    None,
    Some(zero_copy_vector_kind(x)),
    x,
    0,
    0,
    0,
    n.to_int64() * 16L,
    8L,
    before,
    after,
    aligned_before,
    aligned_after,
    "dot product executed directly over imported vector views",
  )
  Ok(ZeroCopyScalarResult::{ value, report, })
}

///|
pub fn zero_copy_norm2_direct(
  workspace : Workspace,
  x : ZeroCopyVector,
) -> Result[ZeroCopyScalarResult, @core.SparseError] {
  workspace.reset_peak_memory()
  let before = workspace.stats()
  let aligned_before = workspace.aligned_stats()
  let value = match zero_copy_vector_norm2(x) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let after = workspace.stats()
  let aligned_after = workspace.aligned_stats()
  let n = zero_copy_vector_length(x)
  let report = zero_copy_make_operation_report(
    "norm2",
    None,
    Some(zero_copy_vector_kind(x)),
    x,
    0,
    0,
    0,
    n.to_int64() * 8L,
    8L,
    before,
    after,
    aligned_before,
    aligned_after,
    "norm2 executed directly over imported vector view",
  )
  Ok(ZeroCopyScalarResult::{ value, report, })
}

///|
pub fn zero_copy_axpy_direct(
  workspace : Workspace,
  alpha : Double,
  x : ZeroCopyVector,
  y : ZeroCopyVector,
  out : ZeroCopyVector,
) -> Result[ZeroCopyOperationReport, @core.SparseError] {
  workspace.reset_peak_memory()
  let before = workspace.stats()
  let aligned_before = workspace.aligned_stats()
  match zero_copy_vector_axpy_into(alpha, x, y, out) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let after = workspace.stats()
  let aligned_after = workspace.aligned_stats()
  let n = zero_copy_vector_length(x)
  Ok(
    zero_copy_make_operation_report(
      "axpy",
      None,
      Some(zero_copy_vector_kind(x)),
      out,
      0,
      0,
      0,
      n.to_int64() * 16L,
      n.to_int64() * 8L,
      before,
      after,
      aligned_before,
      aligned_after,
      "axpy executed directly over imported vector views into output view",
    ),
  )
}

///|
/// Zero-copy PCG (plain CG) over a zero-copy CSR view and Workspace-backed
/// Krylov vectors. Matrix and RHS are read through their views; the final
/// solution is written once into x_out (export_copy_count=1).
pub fn zero_copy_pcg_solve_direct(
  workspace : Workspace,
  view : ZeroCopyCsrView,
  b : ZeroCopyVector,
  x_out : ZeroCopyVector,
  tol : Double,
  max_iter : Int32,
  csr_report~ : ZeroCopyImportReport? = None,
  b_report~ : ZeroCopyImportReport? = None,
) -> Result[ZeroCopySolveResult, @core.SparseError] {
  if !runtime_is_finite(tol) || tol <= 0.0 || max_iter <= 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if view.rows != view.cols ||
    zero_copy_vector_length(b) != view.rows ||
    zero_copy_vector_length(x_out) != view.rows {
    return Err(@core.SparseError::DimensionMismatch)
  }
  workspace.reset_peak_memory()
  let before = workspace.stats()
  let aligned_before = workspace.aligned_stats()
  match zero_copy_csr_validate(view) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  match zero_copy_vector_validate_finite(b) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  let n = view.rows
  let ws = match workspace.prepare_solver_pcg(n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let x = ws.x
  let r = ws.r
  let p = ws.p
  let ap = ws.ap
  for index = 0; index < n; index = index + 1 {
    x[index] = 0.0
    let value = match zero_copy_vector_load(b, index) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    r[index] = value
    p[index] = value
  }
  let mut b_norm_sq = 0.0
  for index = 0; index < n; index = index + 1 {
    b_norm_sq = b_norm_sq + r[index] * r[index]
  }
  let b_norm = b_norm_sq.sqrt()
  let threshold = tol * (if b_norm > 1.0 { b_norm } else { 1.0 })
  let mut rz = b_norm_sq
  let mut iterations = 0
  let mut final_residual = b_norm
  let mut converged = final_residual <= threshold
  while !converged && iterations < max_iter {
    if !runtime_is_finite(rz) || rz <= 1.0e-300 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    match zero_copy_csr_spmv_array(view, p, ap) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
    let mut pap = 0.0
    for index = 0; index < n; index = index + 1 {
      pap = pap + p[index] * ap[index]
    }
    if !runtime_is_finite(pap) || pap <= 0.0 {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    let alpha = rz / pap
    let mut r_norm_sq = 0.0
    for index = 0; index < n; index = index + 1 {
      x[index] = x[index] + alpha * p[index]
      r[index] = r[index] - alpha * ap[index]
      if !runtime_is_finite(x[index]) || !runtime_is_finite(r[index]) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      r_norm_sq = r_norm_sq + r[index] * r[index]
      if !runtime_is_finite(r_norm_sq) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
    }
    iterations = iterations + 1
    final_residual = r_norm_sq.sqrt()
    if final_residual <= threshold {
      converged = true
    } else {
      let beta = r_norm_sq / rz
      for index = 0; index < n; index = index + 1 {
        p[index] = r[index] + beta * p[index]
        if !runtime_is_finite(p[index]) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
      }
      rz = r_norm_sq
    }
  }
  for index = 0; index < n; index = index + 1 {
    match zero_copy_vector_store(x_out, index, x[index]) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
  }
  let after = workspace.stats()
  let aligned_after = workspace.aligned_stats()
  let csr_copy = match csr_report {
    Some(report) => report.copy_count
    None => 0
  }
  let b_copy = match b_report {
    Some(report) => report.copy_count
    None => 0
  }
  let csr_kind = match csr_report {
    Some(report) => Some(report.source_kind)
    None => Some(zero_copy_csr_backing_kind(view))
  }
  let b_kind = match b_report {
    Some(report) => Some(report.source_kind)
    None => Some(zero_copy_vector_kind(b))
  }
  let report = zero_copy_make_operation_report(
    "pcg_solve",
    csr_kind,
    b_kind,
    x_out,
    csr_copy,
    b_copy,
    1,
    view.nnz.to_int64() * 12L + n.to_int64() * 16L,
    n.to_int64() * 8L,
    before,
    after,
    aligned_before,
    aligned_after,
    "CG solved over zero-copy CSR/vector views with Workspace Krylov vectors; solution written once into output view",
  )
  Ok(ZeroCopySolveResult::{
    report,
    converged,
    iterations,
    initial_residual_norm: b_norm,
    final_residual_norm: final_residual,
  })
}

///|
/// Wraps a JS Float64 byte view as a ZeroCopyVector destination/source without
/// copying. Validation/alignment staging happens in the dedicated import API.
pub fn zero_copy_wrap_vector_bytes(
  bytes : FixedArray[Byte],
) -> Result[ZeroCopyVector, @core.SparseError] {
  let buffer = match zero_copy_wrap_js_f64_buffer(bytes) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(ZcJsBytes(buffer))
}

///|
/// Wraps a native raw pointer as a ZeroCopyVector destination/source without
/// copying. Validation/alignment staging happens in the dedicated import API.
pub fn zero_copy_wrap_native_raw_vector(
  address : UInt64,
  length : Int32,
) -> Result[ZeroCopyVector, @core.SparseError] {
  if !zero_copy_native_available() ||
    length < 0 ||
    (length > 0 && address == 0UL) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(ZcNativeRaw(NativeRawVector::{ address, length, }))
}
