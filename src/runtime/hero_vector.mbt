///|
/// A2 hero vector kernels: dot, axpy and norm2 using Native SIMD + thread pool
/// and Wasm V128 serial execution, with deterministic/pairwise reduction order
/// and explicit tolerance configuration.

///|
fn hero_uniform_chunk_starts(
  n : Int32,
  max_chunks : Int32,
  min_items : Int32,
) -> Array[Int32] {
  if n <= 0 {
    return [0]
  }
  let min_size = if min_items < 1 { 1 } else { min_items }
  let mut chunks = if max_chunks < 1 { 1 } else { max_chunks }
  let cap = if n / min_size < 1 { 1 } else { n / min_size }
  if chunks > cap {
    chunks = cap
  }
  if chunks > n {
    chunks = n
  }
  let starts = Array::make(chunks + 1, 0)
  for c = 0; c <= chunks; c = c + 1 {
    starts.unsafe_set(c, n * c / chunks)
  }
  starts
}

///|
#warnings("-alert_experimental")
fn hero_dot_range_views_simd(
  x : ArrayView[Double],
  y : ArrayView[Double],
  start : Int32,
  end : Int32,
) -> Double {
  let zero = @simd.f64x2_const(0.0, 0.0)
  let mut acc0 = zero
  let mut acc1 = zero
  let mut i = start
  while i + 3 < end {
    let x0 = @simd.f64x2_const(x.unsafe_get(i), x.unsafe_get(i + 1))
    let y0 = @simd.f64x2_const(y.unsafe_get(i), y.unsafe_get(i + 1))
    let x1 = @simd.f64x2_const(x.unsafe_get(i + 2), x.unsafe_get(i + 3))
    let y1 = @simd.f64x2_const(y.unsafe_get(i + 2), y.unsafe_get(i + 3))
    acc0 = @simd.f64x2_add(acc0, @simd.f64x2_mul(x0, y0))
    acc1 = @simd.f64x2_add(acc1, @simd.f64x2_mul(x1, y1))
    i = i + 4
  }
  let mut sum = @simd.f64x2_extract_lane(acc0, 0) +
    @simd.f64x2_extract_lane(acc0, 1) +
    @simd.f64x2_extract_lane(acc1, 0) +
    @simd.f64x2_extract_lane(acc1, 1)
  while i < end {
    sum = sum + x.unsafe_get(i) * y.unsafe_get(i)
    i = i + 1
  }
  sum
}

///|
fn hero_dot_range_views_scalar(
  x : ArrayView[Double],
  y : ArrayView[Double],
  start : Int32,
  end : Int32,
) -> Double {
  let mut sum = 0.0
  for i = start; i < end; i = i + 1 {
    sum = sum + x.unsafe_get(i) * y.unsafe_get(i)
  }
  sum
}

///|
#warnings("-alert_experimental")
fn hero_axpy_range_views_simd(
  alpha : Double,
  x : ArrayView[Double],
  y : ArrayView[Double],
  out : FixedArray[Double],
  start : Int32,
  end : Int32,
) -> Bool {
  let alpha_vec = @simd.f64x2_splat(alpha)
  let mut finite = true
  let mut i = start
  while i + 1 < end {
    let xv = @simd.f64x2_const(x.unsafe_get(i), x.unsafe_get(i + 1))
    let yv = @simd.f64x2_const(y.unsafe_get(i), y.unsafe_get(i + 1))
    let result = @simd.f64x2_add(yv, @simd.f64x2_mul(alpha_vec, xv))
    let v0 = @simd.f64x2_extract_lane(result, 0)
    let v1 = @simd.f64x2_extract_lane(result, 1)
    out.unsafe_set(i, v0)
    out.unsafe_set(i + 1, v1)
    if !runtime_is_finite(v0) || !runtime_is_finite(v1) {
      finite = false
    }
    i = i + 2
  }
  while i < end {
    let value = y.unsafe_get(i) + alpha * x.unsafe_get(i)
    out.unsafe_set(i, value)
    if !runtime_is_finite(value) {
      finite = false
    }
    i = i + 1
  }
  finite
}

///|
fn hero_axpy_range_views_scalar(
  alpha : Double,
  x : ArrayView[Double],
  y : ArrayView[Double],
  out : FixedArray[Double],
  start : Int32,
  end : Int32,
) -> Bool {
  let mut finite = true
  for i = start; i < end; i = i + 1 {
    let value = y.unsafe_get(i) + alpha * x.unsafe_get(i)
    out.unsafe_set(i, value)
    if !runtime_is_finite(value) {
      finite = false
    }
  }
  finite
}

///|
#warnings("-alert_experimental")
fn hero_vector_dot_callback_simd() -> FuncRef[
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
] {
  fn(
    chunk : Int32,
    worker : Int32,
    start : Int32,
    end : Int32,
    x : FixedArray[Double],
    y : FixedArray[Double],
    out : FixedArray[Double],
    alpha : Double,
    status : FixedArray[Int32],
  ) {
    let _ = (worker, alpha)
    let value = hero_dot_range_views_simd(x[:], y[:], start, end)
    out.unsafe_set(chunk, value)
    if !runtime_is_finite(value) {
      status.unsafe_set(chunk, 1)
    }
  }
}

///|
fn hero_vector_dot_callback_scalar() -> FuncRef[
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
] {
  fn(
    chunk : Int32,
    worker : Int32,
    start : Int32,
    end : Int32,
    x : FixedArray[Double],
    y : FixedArray[Double],
    out : FixedArray[Double],
    alpha : Double,
    status : FixedArray[Int32],
  ) {
    let _ = (worker, alpha)
    let value = hero_dot_range_views_scalar(x[:], y[:], start, end)
    out.unsafe_set(chunk, value)
    if !runtime_is_finite(value) {
      status.unsafe_set(chunk, 1)
    }
  }
}

///|
#warnings("-alert_experimental")
fn hero_vector_axpy_callback_simd() -> FuncRef[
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
] {
  fn(
    chunk : Int32,
    worker : Int32,
    start : Int32,
    end : Int32,
    x : FixedArray[Double],
    y : FixedArray[Double],
    out : FixedArray[Double],
    alpha : Double,
    status : FixedArray[Int32],
  ) {
    let _ = worker
    let ok = hero_axpy_range_views_simd(alpha, x[:], y[:], out, start, end)
    if !ok {
      status.unsafe_set(chunk, 1)
    }
  }
}

///|
fn hero_vector_axpy_callback_scalar() -> FuncRef[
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
] {
  fn(
    chunk : Int32,
    worker : Int32,
    start : Int32,
    end : Int32,
    x : FixedArray[Double],
    y : FixedArray[Double],
    out : FixedArray[Double],
    alpha : Double,
    status : FixedArray[Int32],
  ) {
    let _ = worker
    let ok = hero_axpy_range_views_scalar(alpha, x[:], y[:], out, start, end)
    if !ok {
      status.unsafe_set(chunk, 1)
    }
  }
}

///|
fn hero_reduce_partials(
  partials : Array[Double],
  deterministic : Bool,
) -> Double {
  let n = partials.length()
  if n == 0 {
    return 0.0
  }
  if deterministic {
    let mut sum = 0.0
    for i = 0; i < n; i = i + 1 {
      sum = sum + partials.unsafe_get(i)
    }
    sum
  } else {
    let mut width = n
    while width > 1 {
      let next = (width + 1) / 2
      for i = 0; i < next; i = i + 1 {
        let left = partials.unsafe_get(i * 2)
        let right = if i * 2 + 1 < width {
          partials.unsafe_get(i * 2 + 1)
        } else {
          0.0
        }
        partials.unsafe_set(i, left + right)
      }
      width = next
    }
    partials.unsafe_get(0)
  }
}

///|
fn hero_vector_report(
  kernel : String,
  use_simd : Bool,
  use_parallel : Bool,
  effective_threads : Int32,
  chunk_count : Int32,
  deterministic : Bool,
  fallback_reason : String,
  simd_decision : String,
) -> HeroKernelReport {
  HeroKernelReport::{
    kernel,
    format: "dense_vector",
    use_simd,
    use_parallel,
    effective_threads,
    chunk_count,
    aligned: false,
    deterministic,
    fallback_reason,
    simd_decision,
  }
}

///|
fn hero_vector_simd_choice(
  n : Int32,
  config : HeroKernelConfig,
  name : String,
) -> (Bool, String) {
  if !config.allow_simd {
    (false, "\{name}: SIMD disabled by config; scalar fallback")
  } else if n < config.min_simd_work {
    (
      false,
      "\{name}: length \{n} below SIMD threshold \{config.min_simd_work}; scalar fallback",
    )
  } else {
    (true, "\{name}: SIMD enabled (length=\{n})")
  }
}

///|
fn hero_vector_reduce_dot(
  self : HeroKernelEngine,
  x : Array[Double],
  y : Array[Double],
  name : String,
) -> Result[HeroKernelResult[Double], @core.SparseError] {
  let n = x.length()
  if n != y.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !runtime_vector_is_finite(x) || !runtime_vector_is_finite(y) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let config = self.config
  if n == 0 {
    return Ok(HeroKernelResult::{
      value: 0.0,
      report: hero_vector_report(
        name,
        false,
        false,
        1,
        0,
        config.deterministic,
        "",
        "empty vector",
      ),
    })
  }
  let (use_simd, simd_decision) = hero_vector_simd_choice(n, config, name)
  let fallback = if !use_simd { "SIMD fallback: \{simd_decision}" } else { "" }
  let threads = if config.allow_parallel {
    parallel_effective_threads(
      n.to_int64(),
      config.min_parallel_work,
      config.threads,
    )
  } else {
    1
  }
  if threads > 1 && n >= 2 {
    let starts = hero_uniform_chunk_starts(n, threads * 4, 1)
    let n_chunks = starts.length() - 1
    if n_chunks > 1 {
      let partials = Array::make(n_chunks, 0.0)
      let status = Array::make(n_chunks, 0)
      let cb = if use_simd {
        hero_vector_dot_callback_simd()
      } else {
        hero_vector_dot_callback_scalar()
      }
      let effective = native_pool_run_vector(
        threads, n_chunks, starts, 0.0, x, y, partials, status, cb,
      )
      if !hero_status_all_clear(status, n_chunks) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      let value = hero_reduce_partials(partials, config.deterministic)
      if !runtime_is_finite(value) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      return Ok(HeroKernelResult::{
        value,
        report: hero_vector_report(
          if use_simd {
            "\{name}_simd_parallel"
          } else {
            "\{name}_scalar_parallel"
          },
          use_simd,
          effective > 1,
          effective,
          n_chunks,
          config.deterministic,
          fallback,
          simd_decision,
        ),
      })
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
  let mut serial_reason = fallback
  if threads <= 1 && config.allow_parallel {
    let note = "serial path (below parallel threshold or 1 thread)"
    serial_reason = if serial_reason == "" {
      note
    } else {
      "\{serial_reason}; \{note}"
    }
  }
  Ok(HeroKernelResult::{
    value,
    report: hero_vector_report(
      if use_simd {
        "\{name}_simd_serial"
      } else {
        "\{name}_scalar_serial"
      },
      use_simd,
      false,
      1,
      1,
      config.deterministic,
      serial_reason,
      simd_decision,
    ),
  })
}

///|
pub fn HeroKernelEngine::dot(
  self : HeroKernelEngine,
  x : Array[Double],
  y : Array[Double],
) -> Result[HeroKernelResult[Double], @core.SparseError] {
  hero_vector_reduce_dot(self, x, y, "dot")
}

///|
pub fn HeroKernelEngine::norm2(
  self : HeroKernelEngine,
  x : Array[Double],
) -> Result[HeroKernelResult[Double], @core.SparseError] {
  let squared = match hero_vector_reduce_dot(self, x, x, "norm2") {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if squared.value < 0.0 || !runtime_is_finite(squared.value) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let norm = squared.value.sqrt()
  if !runtime_is_finite(norm) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(HeroKernelResult::{
    value: norm,
    report: HeroKernelReport::{
      kernel: squared.report.kernel,
      format: squared.report.format,
      use_simd: squared.report.use_simd,
      use_parallel: squared.report.use_parallel,
      effective_threads: squared.report.effective_threads,
      chunk_count: squared.report.chunk_count,
      aligned: squared.report.aligned,
      deterministic: squared.report.deterministic,
      fallback_reason: squared.report.fallback_reason,
      simd_decision: squared.report.simd_decision,
    },
  })
}

///|
pub fn HeroKernelEngine::axpy(
  self : HeroKernelEngine,
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
) -> Result[HeroKernelResult[Array[Double]], @core.SparseError] {
  let n = x.length()
  if n != y.length() {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !runtime_is_finite(alpha) ||
    !runtime_vector_is_finite(x) ||
    !runtime_vector_is_finite(y) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let config = self.config
  if n == 0 {
    return Ok(HeroKernelResult::{
      value: [],
      report: hero_vector_report(
        "axpy",
        false,
        false,
        1,
        0,
        config.deterministic,
        "",
        "empty vector",
      ),
    })
  }
  let (use_simd, simd_decision) = hero_vector_simd_choice(n, config, "axpy")
  let fallback = if !use_simd { "SIMD fallback: \{simd_decision}" } else { "" }
  let threads = if config.allow_parallel {
    parallel_effective_threads(
      n.to_int64(),
      config.min_parallel_work,
      config.threads,
    )
  } else {
    1
  }
  if threads > 1 && n >= 2 {
    let starts = hero_uniform_chunk_starts(n, threads * 4, 1)
    let n_chunks = starts.length() - 1
    if n_chunks > 1 {
      let out = Array::make(n, 0.0)
      let status = Array::make(n_chunks, 0)
      let cb = if use_simd {
        hero_vector_axpy_callback_simd()
      } else {
        hero_vector_axpy_callback_scalar()
      }
      let effective = native_pool_run_vector(
        threads, n_chunks, starts, alpha, x, y, out, status, cb,
      )
      if !hero_status_all_clear(status, n_chunks) {
        return Err(@core.SparseError::NumericalBreakdown)
      }
      return Ok(HeroKernelResult::{
        value: out,
        report: hero_vector_report(
          if use_simd {
            "axpy_simd_parallel"
          } else {
            "axpy_scalar_parallel"
          },
          use_simd,
          effective > 1,
          effective,
          n_chunks,
          config.deterministic,
          fallback,
          simd_decision,
        ),
      })
    }
  }
  let out = Array::make(n, 0.0)
  if use_simd {
    @core.kernel_axpy_range_simd(alpha, x, y, out, 0, n)
  } else {
    @core.kernel_axpy_range_scalar(alpha, x, y, out, 0, n)
  }
  if !runtime_vector_is_finite(out) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  let mut serial_reason = fallback
  if threads <= 1 && config.allow_parallel {
    let note = "serial path (below parallel threshold or 1 thread)"
    serial_reason = if serial_reason == "" {
      note
    } else {
      "\{serial_reason}; \{note}"
    }
  }
  Ok(HeroKernelResult::{
    value: out,
    report: hero_vector_report(
      if use_simd {
        "axpy_simd_serial"
      } else {
        "axpy_scalar_serial"
      },
      use_simd,
      false,
      1,
      1,
      config.deterministic,
      serial_reason,
      simd_decision,
    ),
  })
}

///|
pub fn hero_dot(
  x : Array[Double],
  y : Array[Double],
) -> Result[HeroKernelResult[Double], @core.SparseError] {
  HeroKernelEngine::new().dot(x, y)
}

///|
pub fn hero_norm2(
  x : Array[Double],
) -> Result[HeroKernelResult[Double], @core.SparseError] {
  HeroKernelEngine::new().norm2(x)
}

///|
pub fn hero_axpy(
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
) -> Result[HeroKernelResult[Array[Double]], @core.SparseError] {
  HeroKernelEngine::new().axpy(alpha, x, y)
}
