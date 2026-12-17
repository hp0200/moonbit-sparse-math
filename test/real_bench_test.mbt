///|
fn real_bench_status_is_ok(matrix : @json.Json, key : String) -> Bool {
  match key {
    "spmv" =>
      match matrix {
        { "spmv": { "status": String(status), .. }, .. } => status == "ok"
        _ => false
      }
    "pcg" =>
      match matrix {
        { "pcg": { "status": String(status), .. }, .. } => status == "ok"
        _ => false
      }
    "rcm" =>
      match matrix {
        { "rcm": { "status": String(status), .. }, .. } => status == "ok"
        _ => false
      }
    "sell_simd" =>
      match matrix {
        { "sell_simd": { "status": String(status), .. }, .. } => status == "ok"
        _ => false
      }
    _ => false
  }
}

///|
test "real benchmark harness runs committed bcsstk01 smoke check" {
  let spec = @harness.RealBenchMatrixSpec::{
    id: "bcsstk01",
    category: "spd",
    local_file: "test_data/bcsstk01.mtx",
    rows: 48,
    cols: 48,
    expanded_nnz: 400,
    symmetric: true,
    positive_definite: true,
  }
  let matrix = match
    @harness.real_bench_matrix_json_from_path(spec, "test_data/bcsstk01.mtx") {
    Ok(value) => value
    Err(message) => fail("real benchmark smoke failed: \{message}")
  }
  assert_true(real_bench_status_is_ok(matrix, "spmv"))
  assert_true(real_bench_status_is_ok(matrix, "pcg"))
  assert_true(real_bench_status_is_ok(matrix, "rcm"))
  assert_true(real_bench_status_is_ok(matrix, "sell_simd"))
  let spmv_finite = match matrix {
    { "spmv": { "fingerprint": { "finite": True, .. }, .. }, .. } => true
    _ => false
  }
  assert_true(spmv_finite)
  let sell_matches = match matrix {
    { "sell_simd": { "matches_spmv": True, .. }, .. } => true
    _ => false
  }
  assert_true(sell_matches)
  let residual = match matrix {
    { "pcg": { "final_relative_residual": Number(value, ..), .. }, .. } => value
    _ => fail("missing PCG residual in benchmark output")
  }
  assert_true(residual <= 1.0e-6)
  let (before, after) = match matrix {
    {
      "rcm": {
        "bandwidth_before": Number(before, ..),
        "bandwidth_after": Number(after, ..),
        ..
      },
      ..
    } => (before, after)
    _ => fail("missing RCM bandwidths in benchmark output")
  }
  assert_true(after <= before)
}

///|
test "real benchmark skips gracefully when SuiteSparse cache is absent" {
  let path = "test_data/real/thermomech_dM.mtx"
  if !@harness.real_bench_file_exists(path) {
    println(
      "skip real benchmark: \{path} not downloaded (run tools/fetch_real_matrices.py)",
    )
    return
  }
  let specs = match
    @harness.real_bench_load_manifest("test_data/manifest_real.json") {
    Ok(value) => value
    Err(message) => fail("manifest load failed: \{message}")
  }
  let mut target : @harness.RealBenchMatrixSpec? = None
  for spec in specs {
    if spec.id == "thermomech_dM" {
      target = Some(spec)
    }
  }
  let spec = match target {
    Some(value) => value
    None => fail("thermomech_dM missing from manifest")
  }
  let matrix = match @harness.real_bench_matrix_json(spec) {
    Ok(value) => value
    Err(message) => fail("real benchmark failed: \{message}")
  }
  assert_true(real_bench_status_is_ok(matrix, "spmv"))
  assert_true(real_bench_status_is_ok(matrix, "pcg"))
  assert_true(real_bench_status_is_ok(matrix, "rcm"))
  let residual = match matrix {
    { "pcg": { "final_relative_residual": Number(value, ..), .. }, .. } => value
    _ => fail("missing PCG residual in benchmark output")
  }
  assert_true(residual <= 1.0e-6)
}
