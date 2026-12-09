///|
#warnings("-alert_internal")
#cfg(any(target="native", target="wasm"))
fn external_baseline_read_text(path : String) -> Result[String, String] {
  let text : Array[String] = [""]
  let errors : Array[String] = []
  @runtime.with_event_loop(() => {
    try @fs.read_text(path) catch {
      err => errors.push(err.to_string())
    } noraise {
      content => text[0] = content
    }
  }) catch {
    err => return Err("failed to initialize file I/O: \{err}")
  }
  if errors.length() > 0 {
    Err(errors[0])
  } else {
    Ok(text[0])
  }
}

///|
#cfg(any(target="native", target="wasm"))
fn external_baseline_tolerance(expected : Double, actual : Double) -> Double {
  let scale = if expected.abs() > actual.abs() {
    expected.abs()
  } else {
    actual.abs()
  }
  1.0e-12 + 1.0e-12 * scale
}

///|
#cfg(any(target="native", target="wasm"))
test "bcsstk01 spmv matches scipy oracle within tolerance" {
  let matrix = match @core.read_mtx("test_data/bcsstk01.mtx") {
    Ok(value) => value
    Err(message) => fail("read_mtx failed: \{message}")
  }
  let oracle_text = match external_baseline_read_text("test_data/oracle.json") {
    Ok(value) => value
    Err(message) => fail("oracle read failed: \{message}")
  }
  let oracle = @json.parse(oracle_text) catch {
    err => fail("oracle parse failed: \{err}")
  }
  let (vector_json, expected_json) = match oracle {
    { "vector": Array(vector), "result": Array(result), .. } => (vector, result)
    _ => fail("oracle.json must contain vector and result arrays")
  }
  let vector : Array[Double] = @json.from_json(@json.Json::array(vector_json))
  let expected : Array[Double] = @json.from_json(
    @json.Json::array(expected_json),
  )
  let actual = match @core.spmv(matrix, vector) {
    Ok(value) => value
    Err(_) => fail("spmv failed: dimension mismatch")
  }
  if actual.length() != expected.length() {
    fail(
      "SpMV result length mismatch: expected \{expected.length()}, got \{actual.length()}",
    )
  }
  for i = 0; i < expected.length(); i = i + 1 {
    let difference = (actual[i] - expected[i]).abs()
    let tolerance = external_baseline_tolerance(expected[i], actual[i])
    if difference > tolerance {
      fail(
        "SpMV mismatch at index \{i}: expected \{expected[i]}, got \{actual[i]}, abs_diff \{difference}, tolerance \{tolerance}",
      )
    }
  }
}
