///|
/// Fixed 64-byte alignment requirement used by the A1 runtime memory layer.
pub let alignment_bytes_64 : Int32 = 64

///|
/// Number of f64 elements in one 64-byte chunk.
pub let alignment_chunk_doubles : Int32 = 8

///|
/// Describes how an aligned scratch block was realized on the current target.
pub(all) enum AlignmentMode {
  /// Logical start address is verified to be 64-byte aligned by the native
  /// runtime probe.
  AddressAligned64
  /// Target runtime does not expose a portable pointer-address alignment
  /// proof (for example linear Wasm or JS); sizes are still rounded to whole
  /// 64-byte chunks and the fallback is reported explicitly.
  LogicalChunkFallback
}

///|
#cfg(target="native")
#borrow(ptr)
extern "C" fn runtime_native_alignment_offset(
  ptr : FixedArray[Double],
  alignment_bytes : Int32,
) -> Int32 = "mbt_runtime_alignment_offset_f64"

///|
#cfg(target="native")
#borrow(ptr)
extern "C" fn runtime_native_is_aligned(
  ptr : FixedArray[Double],
  offset : Int32,
  alignment_bytes : Int32,
) -> Int32 = "mbt_runtime_is_aligned_f64"

///|
#cfg(not(target="native"))
fn runtime_native_alignment_offset(
  _ptr : FixedArray[Double],
  _alignment_bytes : Int32,
) -> Int32 {
  0
}

///|
#cfg(not(target="native"))
fn runtime_native_is_aligned(
  _ptr : FixedArray[Double],
  _offset : Int32,
  _alignment_bytes : Int32,
) -> Int32 {
  0
}

///|
/// Returns whether the current target can verify and realize 64-byte aligned
/// logical starting addresses for `FixedArray[Double]` scratch blocks.
pub fn alignment_target_supports_pointer_alignment() -> Bool {
  match @env.get_env_var("MOONBIT_RUNTIME_FORCE_LOGICAL_ALIGNMENT") {
    Some(value) if value == "1" => false
    _ => {
      let probe = match AlignedBlock::new(8) {
        Ok(block) => block
        Err(_) => return false
      }
      probe.address_aligned()
    }
  }
}

///|
/// 64-byte aligned / chunked scratch block used by the runtime memory layer.
///
/// On native targets `storage` contains up to eight extra doubles; `offset` is
/// chosen and verified with C helpers so `storage[offset]` starts on a 64-byte
/// boundary.  On targets without a pointer-alignment probe the block uses the
/// explicitly reported `LogicalChunkFallback` (offset 0, chunk-rounded
/// capacity).  Accessors always bounds-check and never panic on bad indexes.
pub struct AlignedBlock {
  storage : FixedArray[Double]
  offset : Int32
  length : Int32
  alignment_bytes : Int32
  address_aligned : Bool
  mode : AlignmentMode
}

///|
pub fn AlignedBlock::new(
  length : Int32,
) -> Result[AlignedBlock, @core.SparseError] {
  if length < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let chunks = (length + alignment_chunk_doubles - 1) / alignment_chunk_doubles
  let rounded = chunks * alignment_chunk_doubles
  let capacity = rounded + alignment_chunk_doubles
  let storage : FixedArray[Double] = FixedArray::make(capacity, 0.0)
  let requested_offset = runtime_native_alignment_offset(
    storage, alignment_bytes_64,
  )
  let offset = if requested_offset < 0 || requested_offset > 7 {
    0
  } else {
    requested_offset
  }
  let verified = runtime_native_is_aligned(storage, offset, alignment_bytes_64) ==
    1 &&
    offset + length <= capacity
  let mode = if verified { AddressAligned64 } else { LogicalChunkFallback }
  Ok(AlignedBlock::{
    storage,
    offset,
    length,
    alignment_bytes: alignment_bytes_64,
    address_aligned: verified,
    mode,
  })
}

///|
pub fn AlignedBlock::length(self : AlignedBlock) -> Int32 {
  self.length
}

///|
pub fn AlignedBlock::capacity(self : AlignedBlock) -> Int32 {
  self.storage.length() - self.offset
}

///|
pub fn AlignedBlock::alignment_bytes(self : AlignedBlock) -> Int32 {
  self.alignment_bytes
}

///|
pub fn AlignedBlock::address_aligned(self : AlignedBlock) -> Bool {
  self.address_aligned
}

///|
pub fn AlignedBlock::mode(self : AlignedBlock) -> AlignmentMode {
  self.mode
}

///|
pub fn AlignedBlock::chunk_count(self : AlignedBlock) -> Int32 {
  (self.length + alignment_chunk_doubles - 1) / alignment_chunk_doubles
}

///|
/// Returns the logical f64 index at which `chunk_index` begins.
pub fn AlignedBlock::chunk_start(
  _self : AlignedBlock,
  chunk_index : Int32,
) -> Int32 {
  chunk_index * alignment_chunk_doubles
}

///|
pub fn AlignedBlock::get(
  self : AlignedBlock,
  index : Int32,
) -> Result[Double, @core.SparseError] {
  if index < 0 || index >= self.length {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(self.storage[self.offset + index])
}

///|
pub fn AlignedBlock::set(
  self : AlignedBlock,
  index : Int32,
  value : Double,
) -> Result[Unit, @core.SparseError] {
  if index < 0 || index >= self.length {
    return Err(@core.SparseError::DimensionMismatch)
  }
  self.storage[self.offset + index] = value
  Ok(())
}

///|
pub fn AlignedBlock::fill(
  self : AlignedBlock,
  value : Double,
) -> Result[Unit, @core.SparseError] {
  for index = 0; index < self.length; index = index + 1 {
    self.storage[self.offset + index] = value
  }
  Ok(())
}

///|
/// Copies the logical block payload into a managed `Array[Double]`.
pub fn AlignedBlock::to_array(self : AlignedBlock) -> Array[Double] {
  let result = Array::make(self.length, 0.0)
  for index = 0; index < self.length; index = index + 1 {
    result[index] = self.storage[self.offset + index]
  }
  result
}
