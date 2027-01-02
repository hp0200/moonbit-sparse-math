///|
/// Low-level vector kernels shared by the solver pipeline and the A2 runtime
/// backend.  Range kernels clamp their bounds to the intersection of all input
/// and output arrays so they never panic; callers validate dimensions and
/// finiteness before invoking them.  The SIMD variants use `f64x2` (V128)
/// two-lane accumulators with a scalar tail.

///|
#warnings("-alert_experimental")
pub fn kernel_dot_range_scalar(
  x : Array[Double],
  y : Array[Double],
  start : Int32,
  end : Int32,
) -> Double {
  let limit = if x.length() < y.length() { x.length() } else { y.length() }
  let lo = if start < 0 { 0 } else { start }
  let hi = if end > limit { limit } else { end }
  let mut sum = 0.0
  for i = lo; i < hi; i = i + 1 {
    sum = sum + x.unsafe_get(i) * y.unsafe_get(i)
  }
  sum
}

///|
#warnings("-alert_experimental")
pub fn kernel_dot_range_simd(
  x : Array[Double],
  y : Array[Double],
  start : Int32,
  end : Int32,
) -> Double {
  let limit = if x.length() < y.length() { x.length() } else { y.length() }
  let lo = if start < 0 { 0 } else { start }
  let hi = if end > limit { limit } else { end }
  let zero = @simd.f64x2_const(0.0, 0.0)
  let mut acc0 = zero
  let mut acc1 = zero
  let mut i = lo
  while i + 3 < hi {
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
  while i < hi {
    sum = sum + x.unsafe_get(i) * y.unsafe_get(i)
    i = i + 1
  }
  sum
}

///|
#warnings("-alert_experimental")
pub fn kernel_dot(x : Array[Double], y : Array[Double]) -> Double {
  kernel_dot_range_simd(x, y, 0, x.length())
}

///|
#warnings("-alert_experimental")
pub fn kernel_norm2_sq_range_scalar(
  x : Array[Double],
  start : Int32,
  end : Int32,
) -> Double {
  let lo = if start < 0 { 0 } else { start }
  let hi = if end > x.length() { x.length() } else { end }
  let mut sum = 0.0
  for i = lo; i < hi; i = i + 1 {
    let value = x.unsafe_get(i)
    sum = sum + value * value
  }
  sum
}

///|
#warnings("-alert_experimental")
pub fn kernel_norm2_sq_range_simd(
  x : Array[Double],
  start : Int32,
  end : Int32,
) -> Double {
  let lo = if start < 0 { 0 } else { start }
  let hi = if end > x.length() { x.length() } else { end }
  let zero = @simd.f64x2_const(0.0, 0.0)
  let mut acc0 = zero
  let mut acc1 = zero
  let mut i = lo
  while i + 3 < hi {
    let x0 = @simd.f64x2_const(x.unsafe_get(i), x.unsafe_get(i + 1))
    let x1 = @simd.f64x2_const(x.unsafe_get(i + 2), x.unsafe_get(i + 3))
    acc0 = @simd.f64x2_add(acc0, @simd.f64x2_mul(x0, x0))
    acc1 = @simd.f64x2_add(acc1, @simd.f64x2_mul(x1, x1))
    i = i + 4
  }
  let mut sum = @simd.f64x2_extract_lane(acc0, 0) +
    @simd.f64x2_extract_lane(acc0, 1) +
    @simd.f64x2_extract_lane(acc1, 0) +
    @simd.f64x2_extract_lane(acc1, 1)
  while i < hi {
    let value = x.unsafe_get(i)
    sum = sum + value * value
    i = i + 1
  }
  sum
}

///|
#warnings("-alert_experimental")
pub fn kernel_norm2(x : Array[Double]) -> Double {
  kernel_norm2_sq_range_simd(x, 0, x.length()).sqrt()
}

///|
#warnings("-alert_experimental")
pub fn kernel_axpy_range_scalar(
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
  out : Array[Double],
  start : Int32,
  end : Int32,
) -> Unit {
  let mut limit = if x.length() < y.length() { x.length() } else { y.length() }
  if out.length() < limit {
    limit = out.length()
  }
  let lo = if start < 0 { 0 } else { start }
  let hi = if end > limit { limit } else { end }
  for i = lo; i < hi; i = i + 1 {
    out.unsafe_set(i, y.unsafe_get(i) + alpha * x.unsafe_get(i))
  }
}

///|
#warnings("-alert_experimental")
pub fn kernel_axpy_range_simd(
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
  out : Array[Double],
  start : Int32,
  end : Int32,
) -> Unit {
  let mut limit = if x.length() < y.length() { x.length() } else { y.length() }
  if out.length() < limit {
    limit = out.length()
  }
  let lo = if start < 0 { 0 } else { start }
  let hi = if end > limit { limit } else { end }
  let alpha_vec = @simd.f64x2_splat(alpha)
  let mut i = lo
  while i + 1 < hi {
    let xv = @simd.f64x2_const(x.unsafe_get(i), x.unsafe_get(i + 1))
    let yv = @simd.f64x2_const(y.unsafe_get(i), y.unsafe_get(i + 1))
    let result = @simd.f64x2_add(yv, @simd.f64x2_mul(alpha_vec, xv))
    out.unsafe_set(i, @simd.f64x2_extract_lane(result, 0))
    out.unsafe_set(i + 1, @simd.f64x2_extract_lane(result, 1))
    i = i + 2
  }
  while i < hi {
    out.unsafe_set(i, y.unsafe_get(i) + alpha * x.unsafe_get(i))
    i = i + 1
  }
}

///|
#warnings("-alert_experimental")
pub fn kernel_axpy(
  alpha : Double,
  x : Array[Double],
  y : Array[Double],
) -> Array[Double] {
  let n = if x.length() < y.length() { x.length() } else { y.length() }
  let out = Array::make(n, 0.0)
  kernel_axpy_range_simd(alpha, x, y, out, 0, n)
  out
}
