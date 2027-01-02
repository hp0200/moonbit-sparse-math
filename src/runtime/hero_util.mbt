///|
/// Small conversion/validation helpers shared by the hero kernel plans.

///|
fn hero_fixed_i32_from_array(values : Array[Int32]) -> FixedArray[Int32] {
  let n = values.length()
  let result = FixedArray::make(n, 0)
  for i = 0; i < n; i = i + 1 {
    result.unsafe_set(i, values.unsafe_get(i))
  }
  result
}

///|
fn hero_array_f64_prefix_copy(
  values : FixedArray[Double],
  length : Int32,
) -> Array[Double] {
  let result = Array::make(length, 0.0)
  for i = 0; i < length; i = i + 1 {
    result.unsafe_set(i, values.unsafe_get(i))
  }
  result
}

///|
/// Value-sensitive CSR fingerprint used as a plan-cache key: structural
/// fingerprint mixed with the raw f64 bit patterns so in-place numeric changes
/// invalidate cached SELL/BSR plans.
fn hero_csr_content_fingerprint(csr : @core.SparseMatrix[Double]) -> Int64 {
  let mut hash = runtime_matrix_structural_fingerprint(csr)
  let values = csr.values
  let count = values.length()
  for index = 0; index < count; index = index + 1 {
    let bits = values.unsafe_get(index).reinterpret_as_int64()
    hash = ((hash ^ bits) * 1099511628211L) & 0x3FFF_FFFF_FFFF_FFFFL
  }
  hash
}

///|
fn hero_measure_us(run : () -> Bool) -> Double {
  let started = @bench.monotonic_clock_start()
  let ok = run()
  let elapsed = @bench.monotonic_clock_end(started)
  if !ok {
    -1.0
  } else if elapsed < 0.0 {
    0.0
  } else {
    elapsed
  }
}

///|
fn hero_xy_valid(
  a : @core.SparseMatrix[Double],
  x : Array[Double],
) -> Result[Unit, @core.SparseError] {
  match runtime_validate_csr(a) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  if x.length() != a.cols {
    return Err(@core.SparseError::DimensionMismatch)
  }
  if !runtime_vector_is_finite(x) {
    return Err(@core.SparseError::NumericalBreakdown)
  }
  Ok(())
}

///|
fn hero_status_all_clear(status : Array[Int32], chunks : Int32) -> Bool {
  for i = 0; i < chunks; i = i + 1 {
    if status.unsafe_get(i) != 0 {
      return false
    }
  }
  true
}
