///|
pub(all) struct A0Metrics {
  available : Bool
  reset : () -> Unit
  alloc_count : () -> Int64
  alloc_bytes : () -> Int64
  heap_peak_delta : () -> Int64
  heap_end_delta : () -> Int64
  process_peak_working_set : () -> Int64
  process_working_set : () -> Int64
  process_peak_pagefile : () -> Int64
}

///|
pub(all) struct A0Timing {
  median_ms : Double
  min_ms : Double
  max_ms : Double
  mean_ms : Double
  cv_pct : Double
  samples_ms : Array[Double]
  batch : Int32
}

///|
pub(all) struct A0Mem {
  available : Bool
  alloc_calls : Int64
  alloc_bytes : Int64
  heap_peak_delta_bytes : Int64
  heap_end_delta_bytes : Int64
  process_peak_working_set_bytes : Int64
  process_working_set_bytes : Int64
  process_peak_pagefile_bytes : Int64
}

///|
fn a0_is_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
fn a0_mem_from_metrics(metrics : A0Metrics) -> A0Mem {
  if !metrics.available {
    return A0Mem::{
      available: false,
      alloc_calls: -1L,
      alloc_bytes: -1L,
      heap_peak_delta_bytes: -1L,
      heap_end_delta_bytes: -1L,
      process_peak_working_set_bytes: -1L,
      process_working_set_bytes: -1L,
      process_peak_pagefile_bytes: -1L,
    }
  }
  A0Mem::{
    available: true,
    alloc_calls: (metrics.alloc_count)(),
    alloc_bytes: (metrics.alloc_bytes)(),
    heap_peak_delta_bytes: (metrics.heap_peak_delta)(),
    heap_end_delta_bytes: (metrics.heap_end_delta)(),
    process_peak_working_set_bytes: (metrics.process_peak_working_set)(),
    process_working_set_bytes: (metrics.process_working_set)(),
    process_peak_pagefile_bytes: (metrics.process_peak_pagefile)(),
  }
}

///|
fn[T] a0_measure_call(metrics : A0Metrics, f : () -> T) -> (T, Double, A0Mem) {
  if metrics.available {
    (metrics.reset)()
  }
  let started = @bench.monotonic_clock_start()
  let value = f()
  let elapsed_us = @bench.monotonic_clock_end(started)
  let mem = a0_mem_from_metrics(metrics)
  (value, elapsed_us / 1000.0, mem)
}

///|
fn a0_timing_from_samples(
  samples_ms : Array[Double],
  batch : Int32,
) -> A0Timing {
  let sorted = samples_ms.copy()
  sorted.sort()
  let count = sorted.length()
  let min_ms = if count > 0 { sorted[0] } else { 0.0 }
  let max_ms = if count > 0 { sorted[count - 1] } else { 0.0 }
  let median_ms = if count == 0 {
    0.0
  } else if count % 2 == 1 {
    sorted[count / 2]
  } else {
    0.5 * (sorted[count / 2 - 1] + sorted[count / 2])
  }
  let mut sum = 0.0
  for value in samples_ms {
    sum = sum + value
  }
  let mean_ms = if count > 0 { sum / count.to_double() } else { 0.0 }
  let mut squared = 0.0
  for value in samples_ms {
    let diff = value - mean_ms
    squared = squared + diff * diff
  }
  let cv_pct = if count > 1 && mean_ms > 0.0 {
    let variance = squared / (count - 1).to_double()
    let stddev = variance.sqrt()
    stddev / mean_ms * 100.0
  } else {
    0.0
  }
  A0Timing::{ median_ms, min_ms, max_ms, mean_ms, cv_pct, samples_ms, batch, }
}

///|
fn a0_bench(
  metrics : A0Metrics,
  f : () -> Unit,
  target_us : Double,
  samples_count : Int32,
) -> (A0Timing, A0Mem) {
  f()
  let started = @bench.monotonic_clock_start()
  f()
  let single_us = @bench.monotonic_clock_end(started)
  let batch = if single_us <= 0.0 {
    1000
  } else {
    let ratio = target_us / single_us
    if ratio < 1.0 {
      1
    } else if ratio > 50000.0 {
      50000
    } else {
      ratio.to_int()
    }
  }
  let samples : Array[Double] = []
  for _sample = 0; _sample < samples_count; _sample = _sample + 1 {
    let t0 = @bench.monotonic_clock_start()
    for _i = 0; _i < batch; _i = _i + 1 {
      f()
    }
    let elapsed_us = @bench.monotonic_clock_end(t0)
    samples.push(elapsed_us / 1000.0 / batch.to_double())
  }
  let timing = a0_timing_from_samples(samples, batch)
  if metrics.available {
    (metrics.reset)()
  }
  f()
  let mem = a0_mem_from_metrics(metrics)
  (timing, mem)
}

///|
fn a0_timing_json(timing : A0Timing) -> @json.Json {
  let samples : Array[@json.Json] = []
  for value in timing.samples_ms {
    samples.push(real_bench_double_json(value))
  }
  @json.Json::object({
    "median_ms": real_bench_double_json(timing.median_ms),
    "min_ms": real_bench_double_json(timing.min_ms),
    "max_ms": real_bench_double_json(timing.max_ms),
    "mean_ms": real_bench_double_json(timing.mean_ms),
    "cv_pct": real_bench_double_json(timing.cv_pct),
    "samples_ms": @json.Json::array(samples),
    "batch": real_bench_int_json(timing.batch),
  })
}

///|
fn a0_json_int64_or_null(value : Int64, available : Bool) -> @json.Json {
  if !available || value < 0L {
    @json.Json::null()
  } else {
    real_bench_int64_json(value)
  }
}

///|
fn a0_mem_json(mem : A0Mem) -> @json.Json {
  @json.Json::object({
    "allocator_available": @json.Json::boolean(mem.available),
    "alloc_calls": a0_json_int64_or_null(mem.alloc_calls, mem.available),
    "alloc_bytes": a0_json_int64_or_null(mem.alloc_bytes, mem.available),
    "heap_peak_delta_bytes": a0_json_int64_or_null(
      mem.heap_peak_delta_bytes,
      mem.available,
    ),
    "heap_end_delta_bytes": a0_json_int64_or_null(
      mem.heap_end_delta_bytes,
      mem.available,
    ),
    "process_peak_working_set_bytes": a0_json_int64_or_null(
      mem.process_peak_working_set_bytes,
      mem.available,
    ),
    "process_working_set_bytes": a0_json_int64_or_null(
      mem.process_working_set_bytes,
      mem.available,
    ),
    "process_peak_pagefile_bytes": a0_json_int64_or_null(
      mem.process_peak_pagefile_bytes,
      mem.available,
    ),
  })
}

///|
fn a0_case_json(timing : A0Timing, mem : A0Mem) -> @json.Json {
  @json.Json::object({
    "timing": a0_timing_json(timing),
    "memory": a0_mem_json(mem),
  })
}

///|
fn a0_compare_vectors(
  expected : Array[Double],
  actual : Array[Double],
) -> (Bool, Double, Double) {
  if expected.length() != actual.length() {
    return (false, 0.0, 1.0)
  }
  let mut max_abs = 0.0
  let mut diff_sq = 0.0
  let mut norm_sq = 0.0
  let mut matches = true
  for i = 0; i < expected.length(); i = i + 1 {
    let a = expected[i]
    let b = actual[i]
    if !a0_is_finite(a) || !a0_is_finite(b) {
      matches = false
      continue
    }
    let diff = (a - b).abs()
    if diff > max_abs {
      max_abs = diff
    }
    let scale = if a.abs() > 1.0 { a.abs() } else { 1.0 }
    if diff > 1.0e-9 * scale {
      matches = false
    }
    diff_sq = diff_sq + diff * diff
    norm_sq = norm_sq + a * a
  }
  let rel = if norm_sq > 0.0 {
    (diff_sq / norm_sq).sqrt()
  } else {
    diff_sq.sqrt()
  }
  (matches, max_abs, rel)
}

///|
fn a0_vector_copy(values : Array[Double]) -> Array[Double] {
  let out = Array::make(values.length(), 0.0)
  for i = 0; i < values.length(); i = i + 1 {
    out[i] = values[i]
  }
  out
}

///|
fn a0_dot(a : Array[Double], b : Array[Double]) -> Double {
  let mut sum = 0.0
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i = 0; i < n; i = i + 1 {
    sum = sum + a[i] * b[i]
  }
  sum
}

///|
fn a0_axpy(alpha : Double, x : Array[Double], y : Array[Double]) -> Unit {
  let n = if x.length() < y.length() { x.length() } else { y.length() }
  for i = 0; i < n; i = i + 1 {
    y[i] = y[i] + alpha * x[i]
  }
}
