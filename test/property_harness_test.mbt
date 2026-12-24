///|
test "property harness small corpus has no failures" {
  let report = match @harness.execute(42, "small") {
    Ok(value) => value
    Err(message) => fail("property harness setup failed: \{message}")
  }
  assert_eq(report.total, 130)
  assert_eq(report.failed, 0)
}

///|
test "property harness corpus covers deterministic boundary categories" {
  for scale in ["small", "medium"] {
    let cases = @harness.corpus(scale, 42)
    let names : Array[String] = []
    for corpus_case in cases {
      names.push(corpus_case.name)
    }
    for
      required in [
        "rectangular", "symmetric_indefinite", "near_singular", "duplicate_coordinates",
        "empty_matrix", "empty_rows", "zero_nonzeros",
      ] {
      assert_true(names.contains(required))
    }
    let repeated = @harness.corpus(scale, 42)
    assert_eq(repeated.length(), cases.length())
    for index = 0; index < cases.length(); index = index + 1 {
      assert_eq(repeated[index].name, cases[index].name)
    }
  }
}
