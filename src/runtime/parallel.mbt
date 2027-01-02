///|
/// Native thread-pool runtime support and balanced chunk planning for the A2
/// hero kernels.  Numerical work always stays in MoonBit; the native C stub
/// only owns worker threads, synchronization and chunk dispatch.

///|
pub(all) struct ParallelPoolStats {
  target_supports_threads : Bool
  max_threads : Int32
  threads_created : Int32
  last_chunks : Int32
  last_effective_threads : Int32
  active_workers : Int32
  total_parallel_calls : Int64
  total_serial_calls : Int64
  total_chunks_executed : Int64
}

///|
#cfg(target="native")
fn parallel_target_supports_threads() -> Bool {
  true
}

///|
#cfg(not(target="native"))
fn parallel_target_supports_threads() -> Bool {
  false
}

///|
pub fn parallel_target_is_native() -> Bool {
  parallel_target_supports_threads()
}

///|
#cfg(target="native")
extern "C" fn native_pool_set_max_threads(max_threads : Int32) -> Int32 = "mbt_pool_set_max_threads"

///|
#cfg(not(target="native"))
fn native_pool_set_max_threads(_max_threads : Int32) -> Int32 {
  1
}

///|
#cfg(target="native")
extern "C" fn native_pool_get_max_threads() -> Int32 = "mbt_pool_get_max_threads"

///|
#cfg(not(target="native"))
fn native_pool_get_max_threads() -> Int32 {
  1
}

///|
#cfg(target="native")
extern "C" fn native_pool_threads_created() -> Int32 = "mbt_pool_threads_created"

///|
#cfg(not(target="native"))
fn native_pool_threads_created() -> Int32 {
  1
}

///|
#cfg(target="native")
extern "C" fn native_pool_last_chunks() -> Int32 = "mbt_pool_last_chunks"

///|
#cfg(not(target="native"))
fn native_pool_last_chunks() -> Int32 {
  0
}

///|
#cfg(target="native")
extern "C" fn native_pool_last_effective_threads() -> Int32 = "mbt_pool_last_effective_threads"

///|
#cfg(not(target="native"))
fn native_pool_last_effective_threads() -> Int32 {
  1
}

///|
#cfg(target="native")
extern "C" fn native_pool_last_worker_chunks(worker : Int32) -> Int32 = "mbt_pool_last_worker_chunks"

///|
#cfg(not(target="native"))
fn native_pool_last_worker_chunks(_worker : Int32) -> Int32 {
  0
}

///|
#cfg(target="native")
extern "C" fn native_pool_total_parallel_calls() -> Int64 = "mbt_pool_total_parallel_calls"

///|
#cfg(not(target="native"))
fn native_pool_total_parallel_calls() -> Int64 {
  0L
}

///|
#cfg(target="native")
extern "C" fn native_pool_total_serial_calls() -> Int64 = "mbt_pool_total_serial_calls"

///|
#cfg(not(target="native"))
fn native_pool_total_serial_calls() -> Int64 {
  0L
}

///|
#cfg(target="native")
extern "C" fn native_pool_total_chunks_executed() -> Int64 = "mbt_pool_total_chunks_executed"

///|
#cfg(not(target="native"))
fn native_pool_total_chunks_executed() -> Int64 {
  0L
}

///|
fn parallel_parse_positive_int(text : String) -> Int32 {
  let trimmed = text.trim()
  let value : Int32 = @string.from_str(trimmed) catch { _ => return -1 }
  if value > 0 {
    value
  } else {
    -1
  }
}

///|
/// Default maximum worker-pool threads: explicit thread env variables win,
/// otherwise at most eight logical CPUs are used on Native and the pool is
/// unavailable (one thread) on other targets.
pub fn parallel_default_max_threads() -> Int32 {
  if !parallel_target_is_native() {
    return 1
  }
  for key in ["MOONBIT_RUNTIME_THREADS", "OMP_NUM_THREADS"] {
    match @env.get_env_var(key) {
      Some(text) => {
        let parsed = parallel_parse_positive_int(text)
        if parsed > 0 {
          return if parsed > 64 { 64 } else { parsed }
        }
      }
      None => ()
    }
  }
  match @env.get_env_var("NUMBER_OF_PROCESSORS") {
    Some(text) => {
      let parsed = parallel_parse_positive_int(text)
      if parsed > 0 {
        return if parsed > 8 { 8 } else { parsed }
      }
    }
    None => ()
  }
  1
}

///|
fn parallel_ensure_configured() -> Int32 {
  if !parallel_target_is_native() {
    return 1
  }
  let current = native_pool_get_max_threads()
  if current > 0 {
    return current
  }
  native_pool_set_max_threads(parallel_default_max_threads())
}

///|
/// Sets the maximum number of native pool threads (including the calling
/// thread).  Values are clamped to `1..64`; non-native targets report 1.
pub fn parallel_set_max_threads(max_threads : Int32) -> Int32 {
  if !parallel_target_is_native() {
    return 1
  }
  native_pool_set_max_threads(max_threads)
}

///|
pub fn parallel_max_threads() -> Int32 {
  parallel_ensure_configured()
}

///|
pub fn parallel_worker_chunk_count(worker : Int32) -> Int32 {
  if !parallel_target_is_native() {
    return 0
  }
  native_pool_last_worker_chunks(worker)
}

///|
pub fn parallel_stats() -> ParallelPoolStats {
  let supported = parallel_target_is_native()
  let max_threads = parallel_ensure_configured()
  let last_effective = if supported {
    native_pool_last_effective_threads()
  } else {
    1
  }
  let mut active = 0
  if supported {
    for worker = 0; worker < 64; worker = worker + 1 {
      if native_pool_last_worker_chunks(worker) > 0 {
        active = active + 1
      }
    }
  }
  ParallelPoolStats::{
    target_supports_threads: supported,
    max_threads,
    threads_created: if supported {
      native_pool_threads_created()
    } else {
      1
    },
    last_chunks: if supported {
      native_pool_last_chunks()
    } else {
      0
    },
    last_effective_threads: last_effective,
    active_workers: active,
    total_parallel_calls: if supported {
      native_pool_total_parallel_calls()
    } else {
      0L
    },
    total_serial_calls: if supported {
      native_pool_total_serial_calls()
    } else {
      0L
    },
    total_chunks_executed: if supported {
      native_pool_total_chunks_executed()
    } else {
      0L
    },
  }
}

///|
/// Partitions `item_count` items into at most `max_chunks` non-empty chunks
/// with near-equal cumulative weight.  `cumulative` has length
/// `item_count + 1` and must be non-decreasing.  The returned array holds
/// `chunk_count + 1` boundaries starting at 0 and ending at `item_count`.
pub fn runtime_balanced_chunk_starts(
  cumulative : ArrayView[Int32],
  item_count : Int32,
  max_chunks : Int32,
  min_items_per_chunk : Int32,
) -> Array[Int32] {
  if item_count <= 0 {
    return [0]
  }
  let mut chunks = if max_chunks < 1 { 1 } else { max_chunks }
  let min_items = if min_items_per_chunk < 1 { 1 } else { min_items_per_chunk }
  let item_cap = if item_count / min_items < 1 {
    1
  } else {
    item_count / min_items
  }
  if chunks > item_cap {
    chunks = item_cap
  }
  if chunks > item_count {
    chunks = item_count
  }
  let starts = Array::make(chunks + 1, 0)
  if chunks <= 1 {
    starts[0] = 0
    starts[1] = item_count
    return starts
  }
  if cumulative.length() < item_count + 1 {
    for chunk = 0; chunk <= chunks; chunk = chunk + 1 {
      starts[chunk] = item_count * chunk / chunks
    }
    return starts
  }
  let total = cumulative.unsafe_get(item_count).to_int64() -
    cumulative.unsafe_get(0).to_int64()
  let base = cumulative.unsafe_get(0).to_int64()
  let mut cursor = 0
  for chunk = 1; chunk < chunks; chunk = chunk + 1 {
    let desired = if total > 0L {
      base + total * chunk.to_int64() / chunks.to_int64()
    } else {
      base + (item_count * chunk / chunks).to_int64()
    }
    let min_boundary = cursor + 1
    let max_boundary = item_count - (chunks - chunk)
    let mut boundary = cursor + 1
    if total > 0L {
      while boundary < max_boundary &&
            cumulative.unsafe_get(boundary).to_int64() < desired {
        boundary = boundary + 1
      }
    } else {
      boundary = item_count * chunk / chunks
    }
    if boundary < min_boundary {
      boundary = min_boundary
    }
    if boundary > max_boundary {
      boundary = max_boundary
    }
    starts.unsafe_set(chunk, boundary)
    cursor = boundary
  }
  starts.unsafe_set(chunks, item_count)
  starts[0] = 0
  starts
}

///|
/// Decides how many threads to use for a chunked operation on Native.
/// `work_items` is the number of nonzeros/elements; below
/// `min_parallel_work` execution stays serial.
pub fn parallel_effective_threads(
  work_items : Int64,
  min_parallel_work : Int64,
  requested_threads : Int32,
) -> Int32 {
  if !parallel_target_is_native() {
    return 1
  }
  if work_items < min_parallel_work || requested_threads <= 1 {
    return 1
  }
  let max_threads = parallel_ensure_configured()
  let mut effective = if requested_threads > max_threads {
    max_threads
  } else {
    requested_threads
  }
  if effective < 1 {
    effective = 1
  }
  effective
}

///|
#cfg(target="native")
#borrow(chunk_starts, row_ptr, col_indices, values, x, y, status)
extern "C" fn native_pool_run_spmv_csr(
  workers : Int32,
  n_chunks : Int32,
  chunk_starts : Array[Int32],
  row_ptr : Array[Int32],
  col_indices : Array[Int32],
  values : Array[Double],
  x : Array[Double],
  y : Array[Double],
  status : Array[Int32],
  cb : FuncRef[
    (
      Int32,
      Int32,
      Int32,
      Int32,
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Double],
      FixedArray[Double],
      FixedArray[Double],
      FixedArray[Int32],
    ) -> Unit,
  ],
) -> Int32 = "mbt_pool_run_spmv_csr"

///|
#cfg(not(target="native"))
fn native_pool_run_spmv_csr(
  _workers : Int32,
  _n_chunks : Int32,
  _chunk_starts : Array[Int32],
  _row_ptr : Array[Int32],
  _col_indices : Array[Int32],
  _values : Array[Double],
  _x : Array[Double],
  _y : Array[Double],
  _status : Array[Int32],
  _cb : FuncRef[
    (
      Int32,
      Int32,
      Int32,
      Int32,
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Double],
      FixedArray[Double],
      FixedArray[Double],
      FixedArray[Int32],
    ) -> Unit,
  ],
) -> Int32 {
  0
}

///|
#cfg(target="native")
#borrow(chunk_starts, values, col_indices, slice_lengths, slice_offsets, row_lengths, row_permutation, x, y, status)
extern "C" fn native_pool_run_spmv_sell(
  workers : Int32,
  n_chunks : Int32,
  chunk_starts : Array[Int32],
  values : FixedArray[Double],
  values_offset : Int32,
  sigma : Int32,
  col_indices : FixedArray[Int32],
  slice_lengths : FixedArray[Int32],
  slice_offsets : FixedArray[Int32],
  row_lengths : FixedArray[Int32],
  row_permutation : FixedArray[Int32],
  x : Array[Double],
  y : Array[Double],
  status : Array[Int32],
  cb : FuncRef[
    (
      Int32,
      Int32,
      Int32,
      Int32,
      FixedArray[Double],
      Int32,
      Int32,
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Double],
      FixedArray[Double],
      FixedArray[Int32],
    ) -> Unit,
  ],
) -> Int32 = "mbt_pool_run_spmv_sell"

///|
#cfg(not(target="native"))
fn native_pool_run_spmv_sell(
  _workers : Int32,
  _n_chunks : Int32,
  _chunk_starts : Array[Int32],
  _values : FixedArray[Double],
  _values_offset : Int32,
  _sigma : Int32,
  _col_indices : FixedArray[Int32],
  _slice_lengths : FixedArray[Int32],
  _slice_offsets : FixedArray[Int32],
  _row_lengths : FixedArray[Int32],
  _row_permutation : FixedArray[Int32],
  _x : Array[Double],
  _y : Array[Double],
  _status : Array[Int32],
  _cb : FuncRef[
    (
      Int32,
      Int32,
      Int32,
      Int32,
      FixedArray[Double],
      Int32,
      Int32,
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Double],
      FixedArray[Double],
      FixedArray[Int32],
    ) -> Unit,
  ],
) -> Int32 {
  0
}

///|
#cfg(target="native")
#borrow(chunk_starts, block_row_ptr, block_col_indices, values, x, y, status)
extern "C" fn native_pool_run_spmv_bsr(
  workers : Int32,
  n_chunks : Int32,
  chunk_starts : Array[Int32],
  block_row_ptr : FixedArray[Int32],
  block_col_indices : FixedArray[Int32],
  values : FixedArray[Double],
  values_offset : Int32,
  block_size : Int32,
  cols : Int32,
  rows : Int32,
  x : Array[Double],
  y : Array[Double],
  status : Array[Int32],
  cb : FuncRef[
    (
      Int32,
      Int32,
      Int32,
      Int32,
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Double],
      Int32,
      Int32,
      Int32,
      Int32,
      FixedArray[Double],
      FixedArray[Double],
      FixedArray[Int32],
    ) -> Unit,
  ],
) -> Int32 = "mbt_pool_run_spmv_bsr"

///|
#cfg(not(target="native"))
fn native_pool_run_spmv_bsr(
  _workers : Int32,
  _n_chunks : Int32,
  _chunk_starts : Array[Int32],
  _block_row_ptr : FixedArray[Int32],
  _block_col_indices : FixedArray[Int32],
  _values : FixedArray[Double],
  _values_offset : Int32,
  _block_size : Int32,
  _cols : Int32,
  _rows : Int32,
  _x : Array[Double],
  _y : Array[Double],
  _status : Array[Int32],
  _cb : FuncRef[
    (
      Int32,
      Int32,
      Int32,
      Int32,
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Double],
      Int32,
      Int32,
      Int32,
      Int32,
      FixedArray[Double],
      FixedArray[Double],
      FixedArray[Int32],
    ) -> Unit,
  ],
) -> Int32 {
  0
}

///|
#cfg(target="native")
#borrow(chunk_starts, x, y, out, status)
extern "C" fn native_pool_run_vector(
  workers : Int32,
  n_chunks : Int32,
  chunk_starts : Array[Int32],
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
  out : Array[Double],
  status : Array[Int32],
  cb : FuncRef[
    (
      Int32,
      Int32,
      Int32,
      Int32,
      FixedArray[Double],
      FixedArray[Double],
      FixedArray[Double],
      Double,
      FixedArray[Int32],
    ) -> Unit,
  ],
) -> Int32 = "mbt_pool_run_vector"

///|
#cfg(not(target="native"))
fn native_pool_run_vector(
  _workers : Int32,
  _n_chunks : Int32,
  _chunk_starts : Array[Int32],
  _alpha : Double,
  _x : Array[Double],
  _y : Array[Double],
  _out : Array[Double],
  _status : Array[Int32],
  _cb : FuncRef[
    (
      Int32,
      Int32,
      Int32,
      Int32,
      FixedArray[Double],
      FixedArray[Double],
      FixedArray[Double],
      Double,
      FixedArray[Int32],
    ) -> Unit,
  ],
) -> Int32 {
  0
}

///|
#cfg(target="native")
#borrow(chunk_starts, a_row_ptr, a_col_indices, a_values, b_row_ptr, b_col_indices, b_values, pattern_row_ptr, pattern_col_indices, acc_flat, touched_flat, scratch_values, status)
extern "C" fn native_pool_run_spgemm_rows(
  workers : Int32,
  n_chunks : Int32,
  chunk_starts : Array[Int32],
  a_row_ptr : Array[Int32],
  a_col_indices : Array[Int32],
  a_values : Array[Double],
  a_cols : Int32,
  b_row_ptr : Array[Int32],
  b_col_indices : Array[Int32],
  b_values : Array[Double],
  b_cols : Int32,
  pattern_row_ptr : Array[Int32],
  pattern_col_indices : Array[Int32],
  acc_flat : Array[Double],
  touched_flat : Array[UInt64],
  scratch_values : Array[Double],
  status : Array[Int32],
  cb : FuncRef[
    (
      Int32,
      Int32,
      Int32,
      Int32,
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Double],
      Int32,
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Double],
      Int32,
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Double],
      FixedArray[UInt64],
      FixedArray[Double],
      FixedArray[Int32],
    ) -> Unit,
  ],
) -> Int32 = "mbt_pool_run_spgemm_rows"

///|
#cfg(not(target="native"))
fn native_pool_run_spgemm_rows(
  _workers : Int32,
  _n_chunks : Int32,
  _chunk_starts : Array[Int32],
  _a_row_ptr : Array[Int32],
  _a_col_indices : Array[Int32],
  _a_values : Array[Double],
  _a_cols : Int32,
  _b_row_ptr : Array[Int32],
  _b_col_indices : Array[Int32],
  _b_values : Array[Double],
  _b_cols : Int32,
  _pattern_row_ptr : Array[Int32],
  _pattern_col_indices : Array[Int32],
  _acc_flat : Array[Double],
  _touched_flat : Array[UInt64],
  _scratch_values : Array[Double],
  _status : Array[Int32],
  _cb : FuncRef[
    (
      Int32,
      Int32,
      Int32,
      Int32,
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Double],
      Int32,
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Double],
      Int32,
      FixedArray[Int32],
      FixedArray[Int32],
      FixedArray[Double],
      FixedArray[UInt64],
      FixedArray[Double],
      FixedArray[Int32],
    ) -> Unit,
  ],
) -> Int32 {
  0
}
