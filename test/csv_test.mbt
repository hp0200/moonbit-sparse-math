///|
#cfg(any(target="native", target="wasm"))
fn csv_error_label(error : @core.SparseError) -> String {
  match error {
    @core.SparseError::DimensionMismatch => "DimensionMismatch"
    @core.SparseError::NumericalBreakdown => "NumericalBreakdown"
    @core.SparseError::NotConverged => "NotConverged"
    @core.SparseError::StructuralSingular => "StructuralSingular"
  }
}

///|
#warnings("-alert_internal")
#cfg(any(target="native", target="wasm"))
fn csv_test_write_text(path : String, content : String) -> Result[Unit, String] {
  let errors : Array[String] = []
  @runtime.with_event_loop(() => {
    try @fs.write_text(path, content) catch {
      err => errors.push(err.to_string())
    } noraise {
      _ => ()
    }
  }) catch {
    err => return Err("failed to initialize file I/O: \{err}")
  }
  if errors.length() > 0 {
    Err(errors[0])
  } else {
    Ok(())
  }
}

///|
#cfg(any(target="native", target="wasm"))
test "csv write read round trip" {
  let dense : Array[Array[Double]] = [
    [1.5, 0.0, -2.0],
    [0.0, 3.25, 0.0],
    [4.0, 0.0, 0.5],
  ]
  let original = @core.from_dense(dense, 0.0)
  let path = "_build/csv_io_roundtrip_test.csv"
  match @core.write_csv_matrix(original, path) {
    Ok(_) => ()
    Err(error) => fail("write_csv_matrix failed: \{csv_error_label(error)}")
  }
  match @core.read_csv_matrix(path) {
    Ok(parsed) => {
      assert_eq(parsed.row_ptr, original.row_ptr)
      assert_eq(parsed.col_indices, original.col_indices)
      assert_eq(parsed.values, original.values)
    }
    Err(error) => fail("read_csv_matrix failed: \{csv_error_label(error)}")
  }
}

///|
#cfg(any(target="native", target="wasm"))
test "csv read supports semicolon comments whitespace and empty cells" {
  let path = "_build/csv_semicolon_test.csv"
  let content = "# comment line\n% matrix metadata\n\n1; ; 3\r\n 0 ; 2.5 ; \r\n"
  match csv_test_write_text(path, content) {
    Ok(_) => ()
    Err(message) => fail("failed to create CSV fixture: \{message}")
  }
  match @core.read_csv_matrix(path) {
    Ok(parsed) => {
      assert_eq(parsed.row_ptr, [0, 2, 3])
      assert_eq(parsed.col_indices, [0, 2, 1])
      assert_eq(parsed.values, [1.0, 3.0, 2.5])
    }
    Err(error) => fail("read_csv_matrix failed: \{csv_error_label(error)}")
  }
}

///|
#cfg(any(target="native", target="wasm"))
test "csv read supports whitespace separated rows" {
  let path = "_build/csv_whitespace_test.csv"
  let content = "1 0 2\n0\t3 0\n"
  match csv_test_write_text(path, content) {
    Ok(_) => ()
    Err(message) => fail("failed to create CSV fixture: \{message}")
  }
  match @core.read_csv_matrix(path) {
    Ok(parsed) => {
      assert_eq(parsed.row_ptr, [0, 2, 3])
      assert_eq(parsed.col_indices, [0, 2, 1])
      assert_eq(parsed.values, [1.0, 2.0, 3.0])
    }
    Err(error) => fail("read_csv_matrix failed: \{csv_error_label(error)}")
  }
}

///|
#cfg(any(target="native", target="wasm"))
test "csv read rejects ragged rows" {
  let path = "_build/csv_ragged_test.csv"
  match csv_test_write_text(path, "1,2,3\n4,5\n") {
    Ok(_) => ()
    Err(message) => fail("failed to create CSV fixture: \{message}")
  }
  match @core.read_csv_matrix(path) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("ragged CSV must be rejected")
    Err(error) =>
      fail("unexpected error for ragged CSV: \{csv_error_label(error)}")
  }
}

///|
#cfg(any(target="native", target="wasm"))
test "csv read rejects non-numeric and NaN tokens" {
  let path = "_build/csv_invalid_token_test.csv"
  match csv_test_write_text(path, "1,abc\n2,3\n") {
    Ok(_) => ()
    Err(message) => fail("failed to create CSV fixture: \{message}")
  }
  match @core.read_csv_matrix(path) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    Ok(_) => fail("non-numeric token must be rejected")
    Err(error) =>
      fail("unexpected error for non-numeric CSV: \{csv_error_label(error)}")
  }
  match csv_test_write_text(path, "1,NaN\n2,3\n") {
    Ok(_) => ()
    Err(message) => fail("failed to create NaN CSV fixture: \{message}")
  }
  match @core.read_csv_matrix(path) {
    Err(@core.SparseError::NumericalBreakdown) => ()
    Ok(_) => fail("NaN token must be rejected")
    Err(error) =>
      fail("unexpected error for NaN CSV: \{csv_error_label(error)}")
  }
}

///|
#cfg(any(target="native", target="wasm"))
test "csv read rejects empty input and write rejects all-zero matrix" {
  let path = "_build/csv_empty_test.csv"
  match csv_test_write_text(path, "# only comments\n\n") {
    Ok(_) => ()
    Err(message) => fail("failed to create empty CSV fixture: \{message}")
  }
  match @core.read_csv_matrix(path) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("empty CSV must be rejected")
    Err(error) =>
      fail("unexpected error for empty CSV: \{csv_error_label(error)}")
  }
  let zero = @core.from_dense([[0.0, 0.0], [0.0, 0.0]], 0.0)
  match @core.write_csv_matrix(zero, "_build/csv_zero_test.csv") {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("all-zero matrix has no inferable CSV shape")
    Err(error) =>
      fail("unexpected error for all-zero CSV: \{csv_error_label(error)}")
  }
  let non_finite = @core.SparseMatrix::{
    values: [1.0, 0.0 / 0.0],
    col_indices: [0, 1],
    row_ptr: [0, 1, 2],
    cols: 2,
  }
  match @core.write_csv_matrix(non_finite, "_build/csv_nonfinite_test.csv") {
    Err(@core.SparseError::NumericalBreakdown) => ()
    Ok(_) => fail("non-finite CSV output must be rejected")
    Err(error) =>
      fail("unexpected error for non-finite CSV: \{csv_error_label(error)}")
  }
}
