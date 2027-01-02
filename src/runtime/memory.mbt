///|
/// Configuration for `BufferPool`.
///
/// `budget_bytes` bounds the retained (free-list) cache bytes; leases that are
/// currently checked out are tracked separately and always fit the caller's
/// requested size.  Buffers are grouped into power-of-two size classes built
/// from 64-byte (8 f64) chunks.
pub(all) struct BufferPoolConfig {
  budget_bytes : Int64
  max_cached_buffers_per_class : Int32
  alignment_bytes : Int32
}

///|
pub fn BufferPoolConfig::default() -> BufferPoolConfig {
  BufferPoolConfig::{
    budget_bytes: 64L * 1024L * 1024L,
    max_cached_buffers_per_class: 8,
    alignment_bytes: alignment_bytes_64,
  }
}

///|
pub fn BufferPoolConfig::new(
  budget_bytes : Int64,
  max_cached_buffers_per_class : Int32,
) -> BufferPoolConfig {
  BufferPoolConfig::{
    budget_bytes,
    max_cached_buffers_per_class,
    alignment_bytes: alignment_bytes_64,
  }
}

///|
/// Snapshot of pooled-buffer accounting.  `allocations` only increases when a
/// brand-new backing array is materialized; size-class reuse increments
/// `reuses` instead.
pub(all) struct BufferPoolStats {
  allocations : Int64
  allocation_bytes : Int64
  reuses : Int64
  releases : Int64
  drops : Int64
  invalid_releases : Int64
  active_leases : Int32
  live_bytes : Int64
  cached_buffers : Int32
  cached_bytes : Int64
  peak_live_bytes : Int64
  budget_bytes : Int64
  max_cached_buffers_per_class : Int32
}

///|
/// Size-classed reusable pool of `Array[Double]` buffers.
///
/// Lifecycle contract:
/// - `acquire` returns a `PooledBuffer` lease owning one checked-out buffer;
/// - `PooledBuffer::release` returns the backing array to the free list when
///   the configured budget and per-class limit allow it, otherwise drops it
///   explicitly (`drops` increments);
/// - a lease may be released only once; duplicate release returns
///   `DimensionMismatch` and increments `invalid_releases`;
/// - `trim` drops all cached free buffers; `clear` is an alias for `trim`.
///
/// Release does not clear array contents; callers must not read after release.
pub struct BufferPool {
  config : BufferPoolConfig
  buckets : Array[Array[Array[Double]]]
  mut cached_bytes : Int64
  mut live_bytes : Int64
  mut peak_live_bytes : Int64
  mut allocations : Int64
  mut allocation_bytes : Int64
  mut reuses : Int64
  mut releases : Int64
  mut drops : Int64
  mut invalid_releases : Int64
  mut active_leases : Int32
}

///|
fn buffer_pool_class_index(length : Int32) -> Int32 {
  if length <= alignment_chunk_doubles {
    0
  } else {
    let mut size = alignment_chunk_doubles
    let mut class_index = 0
    while size < length && class_index < 29 {
      size = size * 2
      class_index = class_index + 1
    }
    class_index
  }
}

///|
fn buffer_pool_class_doubles(class_index : Int32) -> Int32 {
  let mut size = alignment_chunk_doubles
  let mut index = 0
  while index < class_index {
    size = size * 2
    index = index + 1
  }
  size
}

///|
fn buffer_pool_buckets_create() -> Array[Array[Array[Double]]] {
  let buckets : Array[Array[Array[Double]]] = []
  for _index = 0; _index < 32; _index = _index + 1 {
    buckets.push([])
  }
  buckets
}

///|
pub fn BufferPool::new(
  config : BufferPoolConfig,
) -> Result[BufferPool, @core.SparseError] {
  if config.budget_bytes < 0L ||
    config.max_cached_buffers_per_class < 0 ||
    config.alignment_bytes <= 0 ||
    config.alignment_bytes % alignment_chunk_doubles != 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  Ok(BufferPool::{
    config,
    buckets: buffer_pool_buckets_create(),
    cached_bytes: 0L,
    live_bytes: 0L,
    peak_live_bytes: 0L,
    allocations: 0L,
    allocation_bytes: 0L,
    reuses: 0L,
    releases: 0L,
    drops: 0L,
    invalid_releases: 0L,
    active_leases: 0,
  })
}

///|
pub fn BufferPool::default() -> BufferPool {
  let pool = BufferPool::new(BufferPoolConfig::default()).unwrap()
  pool
}

///|
pub fn BufferPool::config(self : BufferPool) -> BufferPoolConfig {
  self.config
}

///|
fn buffer_pool_pop_free(
  self : BufferPool,
  class_index : Int32,
) -> Array[Double]? {
  let list = self.buckets[class_index]
  match list.pop() {
    Some(buffer) => {
      self.cached_bytes = self.cached_bytes - buffer.length().to_int64() * 8L
      Some(buffer)
    }
    None => None
  }
}

///|
/// Acquires a buffer with capacity at least `length` f64 elements.  The
/// returned backing array may be larger than `length` due to size-class
/// rounding; callers must only use the first `length` elements.
pub fn BufferPool::acquire(
  self : BufferPool,
  length : Int32,
) -> Result[PooledBuffer, @core.SparseError] {
  if length < 0 {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if length == 0 {
    self.active_leases = self.active_leases + 1
    return Ok(PooledBuffer::{
      pool: self,
      buffer: [],
      class_index: -1,
      requested: 0,
      released: false,
    })
  }
  let class_index = buffer_pool_class_index(length)
  let class_doubles = buffer_pool_class_doubles(class_index)
  let bytes = class_doubles.to_int64() * 8L
  let buffer = match buffer_pool_pop_free(self, class_index) {
    Some(value) => {
      self.reuses = self.reuses + 1
      value
    }
    None => {
      self.allocations = self.allocations + 1
      self.allocation_bytes = self.allocation_bytes + bytes
      Array::make(class_doubles, 0.0)
    }
  }
  self.active_leases = self.active_leases + 1
  self.live_bytes = self.live_bytes + bytes
  if self.live_bytes > self.peak_live_bytes {
    self.peak_live_bytes = self.live_bytes
  }
  Ok(PooledBuffer::{
    pool: self,
    buffer,
    class_index,
    requested: length,
    released: false,
  })
}

///|
/// Acquires a buffer and zeros the first `length` elements.
pub fn BufferPool::acquire_zeroed(
  self : BufferPool,
  length : Int32,
) -> Result[PooledBuffer, @core.SparseError] {
  let lease = match self.acquire(length) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let data = lease.data()
  for index = 0; index < length; index = index + 1 {
    data[index] = 0.0
  }
  Ok(lease)
}

///|
fn buffer_pool_return(
  self : BufferPool,
  buffer : Array[Double],
  class_index : Int32,
) -> Unit {
  self.active_leases = self.active_leases - 1
  self.releases = self.releases + 1
  if class_index < 0 {
    return ()
  }
  let bytes = buffer.length().to_int64() * 8L
  self.live_bytes = self.live_bytes - bytes
  if class_index >= self.buckets.length() {
    self.drops = self.drops + 1
    return ()
  }
  let list = self.buckets[class_index]
  if self.cached_bytes + bytes <= self.config.budget_bytes &&
    list.length() < self.config.max_cached_buffers_per_class {
    list.push(buffer)
    self.cached_bytes = self.cached_bytes + bytes
  } else {
    self.drops = self.drops + 1
  }
}

///|
/// Drops all cached free buffers.  Checked-out leases are not affected and
/// continue to own their buffers until released.
pub fn BufferPool::trim(self : BufferPool) -> Unit {
  for class_index = 0
      class_index < self.buckets.length()
      class_index = class_index + 1 {
    let list = self.buckets[class_index]
    let count = list.length()
    if count > 0 {
      self.drops = self.drops + count.to_int64()
      list.clear()
    }
  }
  self.cached_bytes = 0L
}

///|
pub fn BufferPool::clear(self : BufferPool) -> Unit {
  self.trim()
}

///|
pub fn BufferPool::cached_buffer_count(self : BufferPool) -> Int32 {
  let mut count = 0
  for class_index = 0
      class_index < self.buckets.length()
      class_index = class_index + 1 {
    count = count + self.buckets[class_index].length()
  }
  count
}

///|
pub fn BufferPool::stats(self : BufferPool) -> BufferPoolStats {
  BufferPoolStats::{
    allocations: self.allocations,
    allocation_bytes: self.allocation_bytes,
    reuses: self.reuses,
    releases: self.releases,
    drops: self.drops,
    invalid_releases: self.invalid_releases,
    active_leases: self.active_leases,
    live_bytes: self.live_bytes,
    cached_buffers: self.cached_buffer_count(),
    cached_bytes: self.cached_bytes,
    peak_live_bytes: self.peak_live_bytes,
    budget_bytes: self.config.budget_bytes,
    max_cached_buffers_per_class: self.config.max_cached_buffers_per_class,
  }
}

///|
/// Resets the peak live bytes watermark to the current live bytes. This is a
/// measurement helper for per-pipeline peak-memory gates; it does not release
/// cached or checked-out buffers.
pub fn BufferPool::reset_peak_live_bytes(self : BufferPool) -> Unit {
  self.peak_live_bytes = self.live_bytes
}

///|
/// Checked-out lease of one pooled buffer.  See `BufferPool` for lifecycle
/// rules; accessing data after release is not permitted.
pub struct PooledBuffer {
  pool : BufferPool
  buffer : Array[Double]
  class_index : Int32
  requested : Int32
  mut released : Bool
}

///|
pub fn PooledBuffer::data(self : PooledBuffer) -> Array[Double] {
  self.buffer
}

///|
pub fn PooledBuffer::length(self : PooledBuffer) -> Int32 {
  self.requested
}

///|
pub fn PooledBuffer::capacity(self : PooledBuffer) -> Int32 {
  self.buffer.length()
}

///|
pub fn PooledBuffer::class_index(self : PooledBuffer) -> Int32 {
  self.class_index
}

///|
pub fn PooledBuffer::is_released(self : PooledBuffer) -> Bool {
  self.released
}

///|
/// Returns this lease's backing array to the pool.  Releasing the same lease
/// twice returns `Err(DimensionMismatch)` and records `invalid_releases`.
pub fn PooledBuffer::release(
  self : PooledBuffer,
) -> Result[Unit, @core.SparseError] {
  if self.released {
    self.pool.invalid_releases = self.pool.invalid_releases + 1
    return Err(@core.SparseError::DimensionMismatch)
  }
  self.released = true
  buffer_pool_return(self.pool, self.buffer, self.class_index)
  Ok(())
}
