///|
fn json_io_int32_from_double(value : Double) -> Int32? {
  if value >= 0.0 &&
    value <= 2147483647.0 &&
    value.to_int().to_double() == value {
    Some(value.to_int())
  } else {
    None
  }
}

///|
fn json_io_int32_from_json(value : @json.Json) -> Int32? {
  match value {
    @json.Json::Number(number, ..) => json_io_int32_from_double(number)
    _ => None
  }
}

///|
fn json_io_append_int_array(
  builder : StringBuilder,
  values : Array[Int32],
) -> Unit {
  builder.write_string("[")
  for index = 0; index < values.length(); index = index + 1 {
    if index > 0 {
      builder.write_string(",")
    }
    builder.write_string(values[index].to_string())
  }
  builder.write_string("]")
}

///|
fn json_io_append_double_array(
  builder : StringBuilder,
  values : Array[Double],
) -> Unit {
  builder.write_string("[")
  for index = 0; index < values.length(); index = index + 1 {
    if index > 0 {
      builder.write_string(",")
    }
    builder.write_string(values[index].to_string())
  }
  builder.write_string("]")
}

///|
/// Serializes a CSR matrix to a compact JSON object.
///
/// The JSON payload contains exactly `rows`, `cols` (the explicit logical
/// column count, including zero/trailing empty columns), `row_ptr`,
/// `col_indices`, and `values`. Unlike the dense CSV writer or Matrix Market
/// coordinate format, this preserves CSR storage order, duplicate coordinates,
/// explicit zeros, and the explicit `cols` field exactly for round trips.
///
/// Malformed CSR storage returns `Err(DimensionMismatch)`; non-finite stored
/// values return `Err(NumericalBreakdown)` instead of emitting invalid JSON
/// tokens.
pub fn csr_to_json(csr : SparseMatrix[Double]) -> Result[String, SparseError] {
  if !csr_structure_valid(csr) {
    return Err(DimensionMismatch)
  }
  for value in csr.values {
    if value.is_nan() || value.is_inf() {
      return Err(NumericalBreakdown)
    }
  }
  let rows = csr.row_ptr.length() - 1
  let builder = StringBuilder()
  builder.write_string("{\"rows\":")
  builder.write_string(rows.to_string())
  builder.write_string(",\"cols\":")
  builder.write_string(csr.cols.to_string())
  builder.write_string(",\"row_ptr\":")
  json_io_append_int_array(builder, csr.row_ptr)
  builder.write_string(",\"col_indices\":")
  json_io_append_int_array(builder, csr.col_indices)
  builder.write_string(",\"values\":")
  json_io_append_double_array(builder, csr.values)
  builder.write_string("}")
  Ok(builder.to_string())
}

///|
/// Parses and validates a CSR JSON object.
///
/// Required fields are `rows`, `cols`, `row_ptr`, `col_indices`, and
/// `values`; all indices and dimensions must be non-negative integers that fit
/// `Int32`, `row_ptr` must have `rows + 1` entries and be monotonic from `0`
/// to the value count, `col_indices` must lie in `0..<cols`, and `values`
/// must be finite numbers with the same length as `col_indices`.
///
/// Malformed JSON, missing/mistyped fields, invalid shapes, or illegal column
/// counts/indices return `Err(DimensionMismatch)`. Non-finite values (for
/// example numeric overflow such as `1e400`) return
/// `Err(NumericalBreakdown)`.
pub fn csr_from_json(
  text : String,
) -> Result[SparseMatrix[Double], SparseError] {
  let parsed = @json.parse(text) catch { _ => return Err(DimensionMismatch) }
  guard parsed
    is {
      "rows": Number(rows_number, ..),
      "cols": Number(cols_number, ..),
      "row_ptr": Array(row_ptr_json),
      "col_indices": Array(col_indices_json),
      "values": Array(values_json),
      ..
    } else {
    return Err(DimensionMismatch)
  }
  let rows = match json_io_int32_from_double(rows_number) {
    Some(value) => value
    None => return Err(DimensionMismatch)
  }
  let cols = match json_io_int32_from_double(cols_number) {
    Some(value) => value
    None => return Err(DimensionMismatch)
  }
  let row_ptr : Array[Int32] = []
  for item in row_ptr_json {
    match json_io_int32_from_json(item) {
      Some(value) => row_ptr.push(value)
      None => return Err(DimensionMismatch)
    }
  }
  let col_indices : Array[Int32] = []
  for item in col_indices_json {
    match json_io_int32_from_json(item) {
      Some(value) => col_indices.push(value)
      None => return Err(DimensionMismatch)
    }
  }
  let values : Array[Double] = []
  for item in values_json {
    match item {
      @json.Json::Number(number, ..) =>
        if number.is_nan() || number.is_inf() {
          return Err(NumericalBreakdown)
        } else {
          values.push(number)
        }
      _ => return Err(DimensionMismatch)
    }
  }
  if rows.to_int64() + 1L != row_ptr.length().to_int64() {
    return Err(DimensionMismatch)
  }
  from_csr_checked(values, col_indices, row_ptr, cols)
}

///|
/// Reads a CSR JSON file and validates it with `csr_from_json`.
///
/// File I/O failures and malformed JSON/CSR content return a `SparseError`
/// (`DimensionMismatch` for malformed content/shape, `NumericalBreakdown` for
/// non-finite values or I/O failure).
pub fn read_csr_json(
  path : String,
) -> Result[SparseMatrix[Double], SparseError] {
  let content = match read_mtx_file(path) {
    Ok(value) => value
    Err(_) => return Err(NumericalBreakdown)
  }
  csr_from_json(content)
}

///|
/// Validates and writes a CSR matrix as a CSR JSON file.
///
/// Serialization (including malformed-CSR and non-finite rejection) happens
/// before the file is written, so invalid input never creates or overwrites
/// the destination file. File I/O failures map to
/// `Err(NumericalBreakdown)`.
pub fn write_csr_json(
  csr : SparseMatrix[Double],
  path : String,
) -> Result[Unit, SparseError] {
  let content = match csr_to_json(csr) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  match write_mtx_file(path, content + "\n") {
    Ok(_) => Ok(())
    Err(_) => Err(NumericalBreakdown)
  }
}
