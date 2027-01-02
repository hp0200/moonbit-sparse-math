///|
/// A3 zero-GC vector and SpMV operations for the iterative solver pipeline.
/// Uses the A2 V128 vector kernels and native pool with Workspace-owned
/// scratch arrays; no helper allocates inside an iteration.

///|
const SOLVER_VECTOR_MAX_CHUNKS : Int32 = 256

///|
pub(all) struct SolverVectorScratch {
  chunk_starts : Array[Int32]
  partials : Array[Double]
  status : Array[Int32]
}

///|
pub fn solver_vector_scratch_prepare(
  workspace : Workspace,
) -> Result[SolverVectorScratch, @core.SparseError] {
  let chunk_starts = match
    workspace.temp_ints(
      "solver.vector.chunk_starts",
      SOLVER_VECTOR_MAX_CHUNKS + 1,
    ) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let partials = match
    workspace.temp_doubles("solver.vector.partials", SOLVER_VECTOR_MAX_CHUNKS) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let status = match
    workspace.temp_ints("solver.vector.status", SOLVER_VECTOR_MAX_CHUNKS) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  Ok(SolverVectorScratch::{ chunk_starts, partials, status, })
}

///|
pub struct SolverBackendUsage {
  mut used_simd : Bool
  mut used_parallel : Bool
  mut max_threads_used : Int32
}

///|
pub fn SolverBackendUsage::new() -> SolverBackendUsage {
  SolverBackendUsage::{
    used_simd: false,
    used_parallel: false,
    max_threads_used: 1,
  }
}

///|
pub fn SolverBackendUsage::backend_name(self : SolverBackendUsage) -> String {
  if self.used_simd {
    if self.used_parallel {
      "native_simd_parallel"
    } else if parallel_target_is_native() {
      "native_simd_serial"
    } else {
      "wasm_simd_serial"
    }
  } else if self.used_parallel {
    "native_scalar_parallel"
  } else {
    "portable_scalar"
  }
}

///|
fn solver_vector_chunk_starts_fill(
  scratch : SolverVectorScratch,
  n : Int32,
  threads : Int32,
) -> Int32 {
  let mut chunks = threads * 4
  if chunks > SOLVER_VECTOR_MAX_CHUNKS {
    chunks = SOLVER_VECTOR_MAX_CHUNKS
  }
  if chunks > n {
    chunks = n
  }
  if chunks < 1 {
    chunks = 1
  }
  for chunk = 0; chunk <= chunks; chunk = chunk + 1 {
    scratch.chunk_starts.unsafe_set(chunk, n * chunk / chunks)
  }
  for chunk = 0; chunk < chunks; chunk = chunk + 1 {
    scratch.status.unsafe_set(chunk, 0)
  }
  chunks
}

///|
fn solver_vector_reduce_partials(
  partials : Array[Double],
  chunks : Int32,
  deterministic : Bool,
) -> Double {
  if chunks <= 0 {
    return 0.0
  }
  if deterministic {
    let mut sum = 0.0
    for index = 0; index < chunks; index = index + 1 {
      sum = sum + partials.unsafe_get(index)
    }
    sum
  } else {
    let mut width = chunks
    while width > 1 {
      let next = (width + 1) / 2
      for index = 0; index < next; index = index + 1 {
        let left = partials.unsafe_get(index * 2)
        let right = if index * 2 + 1 < width {
          partials.unsafe_get(index * 2 + 1)
        } else {
          0.0
        }
        partials.unsafe_set(index, left + right)
      }
      width = next
    }
    partials.unsafe_get(0)
  }
}

///|
fn solver_vector_effective_threads(
  config : HeroKernelConfig,
  work : Int64,
) -> Int32 {
  if !config.allow_parallel {
    return 1
  }
  parallel_effective_threads(work, config.min_parallel_work, config.threads)
}

///|
fn solver_vector_use_simd(config : HeroKernelConfig, work : Int32) -> Bool {
  config.allow_simd && work >= config.min_simd_work
}

///|
/// Zero-allocation dot product over `x[0..n]` and `y[0..n]`. Uses serial
/// V128/scalar kernels below the parallel threshold and the native pool with
/// preallocated chunk scratch above it. `deterministic` selects ordered
/// partial summation; otherwise a deterministic pairwise tree is used.
fn solver_vector_dot(
  scratch : SolverVectorScratch,
  config : HeroKernelConfig,
  usage : SolverBackendUsage,
  x : Array[Double],
  y : Array[Double],
  n : Int32,
) -> Result[Double, @core.SparseError] {
  if n < 0 || x.length() < n || y.length() < n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if n == 0 {
    return Ok(0.0)
  }
  let use_simd = solver_vector_use_simd(config, n)
  let threads = solver_vector_effective_threads(config, n.to_int64())
  if threads > 1 && n >= 2 {
    let chunks = solver_vector_chunk_starts_fill(scratch, n, threads)
    let cb = if use_simd {
      hero_vector_dot_callback_simd()
    } else {
      hero_vector_dot_callback_scalar()
    }
    let effective = native_pool_run_vector(
      threads,
      chunks,
      scratch.chunk_starts,
      0.0,
      x,
      y,
      scratch.partials,
      scratch.status,
      cb,
    )
    if effective > 1 && hero_status_all_clear(scratch.status, chunks) {
      let value = solver_vector_reduce_partials(
        scratch.partials,
        chunks,
        config.deterministic,
      )
      if !runtime_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      if use_simd {
        usage.used_simd = true
      }
      usage.used_parallel = true
      if effective > usage.max_threads_used {
        usage.max_threads_used = effective
      }
      return Ok(value)
    }
  }
  let value = if use_simd {
    @core.kernel_dot_range_simd(x, y, 0, n)
  } else {
    @core.kernel_dot_range_scalar(x, y, 0, n)
  }
  if !runtime_is_finite(value) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  if use_simd {
    usage.used_simd = true
  }
  Ok(value)
}

///|
fn solver_vector_norm2(
  scratch : SolverVectorScratch,
  config : HeroKernelConfig,
  usage : SolverBackendUsage,
  x : Array[Double],
  n : Int32,
) -> Result[Double, @core.SparseError] {
  let squared = match solver_vector_dot(scratch, config, usage, x, x, n) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if squared < 0.0 {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let value = squared.sqrt()
  if !runtime_is_finite(value) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(value)
}

///|
/// Zero-allocation `out = y + alpha * x` over the first `n` entries. Uses the
/// A2 V128 axpy kernel and optional native pool, or the scalar kernel in
/// Portable mode.
fn solver_vector_axpy(
  scratch : SolverVectorScratch,
  config : HeroKernelConfig,
  usage : SolverBackendUsage,
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
  out : Array[Double],
  n : Int32,
) -> Result[Unit, @core.SparseError] {
  if n < 0 ||
    x.length() < n ||
    y.length() < n ||
    out.length() < n ||
    !runtime_is_finite(alpha) {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if n == 0 {
    return Ok(())
  }
  let use_simd = solver_vector_use_simd(config, n)
  let threads = solver_vector_effective_threads(config, n.to_int64())
  if threads > 1 && n >= 2 {
    let chunks = solver_vector_chunk_starts_fill(scratch, n, threads)
    let cb = if use_simd {
      hero_vector_axpy_callback_simd()
    } else {
      hero_vector_axpy_callback_scalar()
    }
    let effective = native_pool_run_vector(
      threads,
      chunks,
      scratch.chunk_starts,
      alpha,
      x,
      y,
      out,
      scratch.status,
      cb,
    )
    if effective > 1 && hero_status_all_clear(scratch.status, chunks) {
      for index = 0; index < n; index = index + 1 {
        if !runtime_is_finite(out.unsafe_get(index)) {
          return Err(@core.SparseError::NumericalBreakdown)
        }
      }
      if use_simd {
        usage.used_simd = true
      }
      usage.used_parallel = true
      if effective > usage.max_threads_used {
        usage.max_threads_used = effective
      }
      return Ok(())
    }
  }
  if use_simd {
    @core.kernel_axpy_range_simd(alpha, x, y, out, 0, n)
  } else {
    @core.kernel_axpy_range_scalar(alpha, x, y, out, 0, n)
  }
  for index = 0; index < n; index = index + 1 {
    if !runtime_is_finite(out.unsafe_get(index)) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
  }
  if use_simd {
    usage.used_simd = true
  }
  Ok(())
}

///|
/// Zero-allocation copy of `x[0..n]` into `out[0..n]`.
fn solver_vector_copy_into(
  x : Array[Double],
  out : Array[Double],
  n : Int32,
) -> Unit {
  for index = 0; index < n; index = index + 1 {
    out.unsafe_set(index, x.unsafe_get(index))
  }
}

///|
fn solver_vector_zero_into(out : Array[Double], n : Int32) -> Unit {
  for index = 0; index < n; index = index + 1 {
    out.unsafe_set(index, 0.0)
  }
}

///|
/// Zero-allocation validated SpMV into `y[0..n]`. Chooses the serial V128 CSR
/// kernel when enabled and above the SIMD threshold, otherwise a scalar row
/// loop for the Portable path. Output finiteness is checked entrywise.
fn solver_spmv_into(
  config : HeroKernelConfig,
  usage : SolverBackendUsage,
  a : @core.SparseMatrix[Double],
  x : Array[Double],
  y : Array[Double],
  n : Int32,
) -> Result[Unit, @core.SparseError] {
  if n < 0 ||
    x.length() < n ||
    y.length() < n ||
    a.row_ptr.length() != n + 1 ||
    a.cols != n {
    return Err(@core.SparseError::DimensionMismatch)
  }
  let use_simd = config.allow_simd && a.values.length() >= config.min_simd_work
  if use_simd {
    match @core.spmv_into_validated(a, x, y) {
      Ok(_) => {
        usage.used_simd = true
        return Ok(())
      }
      Err(error) => return Err(error)
    }
  }
  for row = 0; row < n; row = row + 1 {
    let start = a.row_ptr[row]
    let end = a.row_ptr[row + 1]
    if start < 0 || end < start || end > a.values.length() {
      return Err(@core.SparseError::DimensionMismatch)
    }
    let mut sum = 0.0
    for position = start; position < end; position = position + 1 {
      let col = a.col_indices[position]
      if col < 0 || col >= n {
        return Err(@core.SparseError::DimensionMismatch)
      }
      sum = sum + a.values[position] * x.unsafe_get(col)
    }
    if !runtime_is_finite(sum) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    y.unsafe_set(row, sum)
  }
  Ok(())
}

///|
/// Zero-allocation `r = b - A x` using `ax` as scratch; returns `||r||_2` and
/// checks every entry for finiteness.
fn solver_residual_norm(
  config : HeroKernelConfig,
  scratch : SolverVectorScratch,
  usage : SolverBackendUsage,
  a : @core.SparseMatrix[Double],
  b : Array[Double],
  x : Array[Double],
  ax : Array[Double],
  r : Array[Double],
  n : Int32,
) -> Result[Double, @core.SparseError] {
  match solver_spmv_into(config, usage, a, x, ax, n) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  for index = 0; index < n; index = index + 1 {
    let value = b[index] - ax[index]
    if !runtime_is_finite(value) {
      return Err(@core.SparseError::NumericalBreakdown)
    }
    r[index] = value
  }
  solver_vector_norm2(scratch, config, usage, r, n)
}
