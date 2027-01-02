///|
/// A4 chunked streaming parsers for Matrix Market and dense CSV. The existing
/// whole-text parsers remain untouched for backward compatibility; these
/// helpers feed arbitrary chunks (including chunks split in the middle of a
/// line) through the same validation rules and error messages.

///|
priv struct MtxChunkState {
  values : Array[Double]
  row_indices : Array[Int32]
  col_indices : Array[Int32]
  mut line_number : Int32
  mut header_seen : Bool
  mut dimensions_seen : Bool
  mut rows : Int32
  mut cols : Int32
  mut expected_nnz : Int32
  mut parsed_nnz : Int32
  mut symmetric : Bool
}

///|
fn mtx_chunk_state_new() -> MtxChunkState {
  MtxChunkState::{
    values: [],
    row_indices: [],
    col_indices: [],
    line_number: 0,
    header_seen: false,
    dimensions_seen: false,
    rows: 0,
    cols: 0,
    expected_nnz: 0,
    parsed_nnz: 0,
    symmetric: false,
  }
}

///|
fn mtx_chunk_state_consume_line(
  state : MtxChunkState,
  raw_line : String,
) -> Result[Unit, String] {
  state.line_number = state.line_number + 1
  let line = raw_line.trim()
  if line.length() == 0 {
    return Ok(())
  }
  if !state.header_seen {
    let tokens = mtx_tokens(line)
    if !is_mtx_header(tokens) {
      return Err(
        mtx_line_error(
          state.line_number,
          "expected a real coordinate general or symmetric header",
        ),
      )
    }
    state.header_seen = true
    state.symmetric = is_mtx_symmetric_header(tokens)
    return Ok(())
  }
  if line.has_prefix("%") {
    return Ok(())
  }
  let tokens = mtx_tokens(line)
  if !state.dimensions_seen {
    if tokens.length() != 3 {
      return Err(
        mtx_line_error(
          state.line_number,
          "expected three integers: rows cols nnz",
        ),
      )
    }
    state.rows = @string.parse_int(tokens[0]) catch {
      _ => return Err(mtx_line_error(state.line_number, "invalid row count"))
    }
    state.cols = @string.parse_int(tokens[1]) catch {
      _ => return Err(mtx_line_error(state.line_number, "invalid column count"))
    }
    state.expected_nnz = @string.parse_int(tokens[2]) catch {
      _ => return Err(mtx_line_error(state.line_number, "invalid nnz count"))
    }
    if state.rows < 0 || state.cols < 0 || state.expected_nnz < 0 {
      return Err(
        mtx_line_error(
          state.line_number,
          "rows, columns, and nnz must be non-negative",
        ),
      )
    }
    state.dimensions_seen = true
    return Ok(())
  }
  if state.parsed_nnz >= state.expected_nnz {
    return Err(
      mtx_line_error(state.line_number, "more entries than declared nnz"),
    )
  }
  if tokens.length() != 3 {
    return Err(
      mtx_line_error(
        state.line_number,
        "expected entry triplet: row column value",
      ),
    )
  }
  let row = @string.parse_int(tokens[0]) catch {
    _ => return Err(mtx_line_error(state.line_number, "invalid row index"))
  }
  let col = @string.parse_int(tokens[1]) catch {
    _ => return Err(mtx_line_error(state.line_number, "invalid column index"))
  }
  if row < 1 || row > state.rows {
    return Err(
      mtx_line_error(
        state.line_number,
        "row index \{row} is outside 1..\{state.rows}",
      ),
    )
  }
  if col < 1 || col > state.cols {
    return Err(
      mtx_line_error(
        state.line_number,
        "column index \{col} is outside 1..\{state.cols}",
      ),
    )
  }
  let value = @string.parse_double(tokens[2]) catch {
    _ => return Err(mtx_line_error(state.line_number, "invalid matrix value"))
  }
  state.values.push(value)
  state.row_indices.push(row - 1)
  state.col_indices.push(col - 1)
  if state.symmetric && row != col {
    state.values.push(value)
    state.row_indices.push(col - 1)
    state.col_indices.push(row - 1)
  }
  state.parsed_nnz = state.parsed_nnz + 1
  Ok(())
}

///|
/// Parses Matrix Market text supplied as ordered chunks. Chunks may split
/// anywhere (including the middle of a line); no concatenated copy of the full
/// input is created. Validation and error text match `read_mtx`.
pub fn parse_mtx_chunks(
  chunks : Array[String],
) -> Result[SparseMatrix[Double], String] {
  let state = mtx_chunk_state_new()
  let mut pending = ""
  for chunk in chunks {
    if chunk.length() == 0 {
      continue
    }
    let pieces = chunk.split("\n").collect()
    let piece_count = pieces.length()
    for index = 0; index < piece_count; index = index + 1 {
      let piece = pieces[index]
      let line = if index == 0 && pending.length() > 0 {
        "\{pending}\{piece}"
      } else {
        piece.to_owned()
      }
      if index + 1 < piece_count {
        match mtx_chunk_state_consume_line(state, line) {
          Ok(_) => ()
          Err(error) => return Err(error)
        }
        pending = ""
      } else {
        pending = line
      }
    }
  }
  if pending.length() > 0 {
    match mtx_chunk_state_consume_line(state, pending) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
  }
  if !state.header_seen {
    return Err("empty Matrix Market file or missing header")
  }
  if !state.dimensions_seen {
    return Err("missing Matrix Market size line")
  }
  if state.parsed_nnz != state.expected_nnz {
    return Err(
      "expected \{state.expected_nnz} entries, but found \{state.parsed_nnz}",
    )
  }
  let coo = CooMatrix::{
    values: state.values,
    row_indices: state.row_indices,
    col_indices: state.col_indices,
    rows: state.rows,
    cols: state.cols,
  }
  Ok(from_coo(coo))
}

///|
priv struct CsvChunkState {
  values : Array[Double]
  col_indices : Array[Int32]
  row_ptr : Array[Int32]
  mut delimiter : String
  mut expected_cols : Int32
  mut rows : Int32
}

///|
fn csv_chunk_state_new() -> CsvChunkState {
  CsvChunkState::{
    values: [],
    col_indices: [],
    row_ptr: [0],
    delimiter: "",
    expected_cols: -1,
    rows: 0,
  }
}

///|
fn csv_chunk_state_consume_line(
  state : CsvChunkState,
  raw_line : String,
) -> Result[Unit, SparseError] {
  let line = raw_line.trim().to_owned()
  if line.length() == 0 || csv_is_comment(line) {
    return Ok(())
  }
  if state.delimiter.length() == 0 {
    if line.contains(";") {
      state.delimiter = ";"
    } else if line.contains(",") {
      state.delimiter = ","
    } else {
      state.delimiter = " "
    }
  }
  let tokens = csv_split_row(line, state.delimiter)
  if tokens.length() == 0 {
    return Ok(())
  }
  if state.expected_cols < 0 {
    state.expected_cols = tokens.length()
  } else if tokens.length() != state.expected_cols {
    return Err(SparseError::DimensionMismatch)
  }
  for col = 0; col < tokens.length(); col = col + 1 {
    let token = tokens[col]
    if token.length() == 0 {
      continue
    }
    let value = @string.parse_double(token) catch {
      _ => return Err(SparseError::NumericalBreakdown)
    }
    if value.is_nan() || value.is_inf() {
      return Err(SparseError::NumericalBreakdown)
    }
    if value != 0.0 {
      state.values.push(value)
      state.col_indices.push(col)
    }
  }
  state.row_ptr.push(state.values.length())
  state.rows = state.rows + 1
  Ok(())
}

///|
/// Parses dense CSV matrix text supplied as ordered chunks using the same
/// delimiter/comment/validation semantics as `read_csv_matrix`.
pub fn parse_csv_chunks(
  chunks : Array[String],
) -> Result[SparseMatrix[Double], SparseError] {
  let state = csv_chunk_state_new()
  let mut pending = ""
  for chunk in chunks {
    if chunk.length() == 0 {
      continue
    }
    let pieces = chunk.split("\n").collect()
    let piece_count = pieces.length()
    for index = 0; index < piece_count; index = index + 1 {
      let piece = pieces[index]
      let line = if index == 0 && pending.length() > 0 {
        "\{pending}\{piece}"
      } else {
        piece.to_owned()
      }
      if index + 1 < piece_count {
        match csv_chunk_state_consume_line(state, line) {
          Ok(_) => ()
          Err(error) => return Err(error)
        }
        pending = ""
      } else {
        pending = line
      }
    }
  }
  if pending.length() > 0 {
    match csv_chunk_state_consume_line(state, pending) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
  }
  if state.rows == 0 || state.expected_cols <= 0 {
    return Err(SparseError::DimensionMismatch)
  }
  Ok(SparseMatrix::{
    values: state.values,
    col_indices: state.col_indices,
    row_ptr: state.row_ptr,
    cols: state.expected_cols,
  })
}

///|
#cfg(any(target="native", target="wasm"))
async fn read_text_chunks_collect_raise(
  path : String,
  chunk_bytes : Int32,
) -> Array[String] {
  if chunk_bytes <= 0 {
    fail("chunk_bytes must be positive")
  }
  let chunks : Array[String] = []
  let lines : Array[String] = []
  let mut current_size = 0
  let file = @fs.open(path, mode=ReadOnly)
  defer file.close()
  while file.text.read_line(include_newline=true) is Some(line) {
    lines.push(line)
    current_size = current_size + line.length()
    if current_size >= chunk_bytes {
      chunks.push(lines.join(""))
      lines.clear()
      current_size = 0
    }
  }
  if current_size > 0 {
    chunks.push(lines.join(""))
  }
  chunks
}

///|
#cfg(not(any(target="native", target="wasm")))
fn read_text_file_chunks_impl(
  path : String,
  chunk_bytes : Int32,
) -> Result[Array[String], String] {
  let _ = (path, chunk_bytes)
  Err("file I/O is unavailable on this target")
}

///|
#warnings("-alert_internal")
#cfg(any(target="native", target="wasm"))
fn read_text_file_chunks_impl(
  path : String,
  chunk_bytes : Int32,
) -> Result[Array[String], String] {
  let chunks : Array[Array[String]] = []
  let errors : Array[String] = []
  @runtime.with_event_loop(() => {
    try read_text_chunks_collect_raise(path, chunk_bytes) catch {
      err => errors.push(err.to_string())
    } noraise {
      value => chunks.push(value)
    }
  }) catch {
    err => return Err("failed to initialize file I/O: \{err}")
  }
  if errors.length() > 0 {
    Err(errors[0])
  } else if chunks.length() > 0 {
    Ok(chunks[0])
  } else {
    Err("file I/O returned no chunks")
  }
}

///|
/// Reads a text file into bounded chunks aligned at line boundaries. On
/// targets without file I/O this returns an explicit error.
pub fn read_text_file_chunks(
  path : String,
  chunk_bytes : Int32,
) -> Result[Array[String], String] {
  read_text_file_chunks_impl(path, chunk_bytes)
}

///|
pub(all) struct MtxChunkVisitMeta {
  rows : Int32
  cols : Int32
  symmetric : Bool
  raw_nnz : Int32
}

///|
priv struct MtxVisitState {
  mut line_number : Int32
  mut header_seen : Bool
  mut dimensions_seen : Bool
  mut rows : Int32
  mut cols : Int32
  mut expected_nnz : Int32
  mut parsed_nnz : Int32
  mut symmetric : Bool
  mut raw_nnz : Int32
  on_entry : (Int32, Int32, Double) -> Result[Unit, String]
}

///|
fn mtx_visit_state_consume_line(
  state : MtxVisitState,
  raw_line : String,
) -> Result[Unit, String] {
  state.line_number = state.line_number + 1
  let line = raw_line.trim()
  if line.length() == 0 {
    return Ok(())
  }
  if !state.header_seen {
    let tokens = mtx_tokens(line)
    if !is_mtx_header(tokens) {
      return Err(
        mtx_line_error(
          state.line_number,
          "expected a real coordinate general or symmetric header",
        ),
      )
    }
    state.header_seen = true
    state.symmetric = is_mtx_symmetric_header(tokens)
    return Ok(())
  }
  if line.has_prefix("%") {
    return Ok(())
  }
  let tokens = mtx_tokens(line)
  if !state.dimensions_seen {
    if tokens.length() != 3 {
      return Err(
        mtx_line_error(
          state.line_number,
          "expected three integers: rows cols nnz",
        ),
      )
    }
    state.rows = @string.parse_int(tokens[0]) catch {
      _ => return Err(mtx_line_error(state.line_number, "invalid row count"))
    }
    state.cols = @string.parse_int(tokens[1]) catch {
      _ => return Err(mtx_line_error(state.line_number, "invalid column count"))
    }
    state.expected_nnz = @string.parse_int(tokens[2]) catch {
      _ => return Err(mtx_line_error(state.line_number, "invalid nnz count"))
    }
    if state.rows < 0 || state.cols < 0 || state.expected_nnz < 0 {
      return Err(
        mtx_line_error(
          state.line_number,
          "rows, columns, and nnz must be non-negative",
        ),
      )
    }
    state.dimensions_seen = true
    return Ok(())
  }
  if state.parsed_nnz >= state.expected_nnz {
    return Err(
      mtx_line_error(state.line_number, "more entries than declared nnz"),
    )
  }
  if tokens.length() != 3 {
    return Err(
      mtx_line_error(
        state.line_number,
        "expected entry triplet: row column value",
      ),
    )
  }
  let row = @string.parse_int(tokens[0]) catch {
    _ => return Err(mtx_line_error(state.line_number, "invalid row index"))
  }
  let col = @string.parse_int(tokens[1]) catch {
    _ => return Err(mtx_line_error(state.line_number, "invalid column index"))
  }
  if row < 1 || row > state.rows {
    return Err(
      mtx_line_error(
        state.line_number,
        "row index \{row} is outside 1..\{state.rows}",
      ),
    )
  }
  if col < 1 || col > state.cols {
    return Err(
      mtx_line_error(
        state.line_number,
        "column index \{col} is outside 1..\{state.cols}",
      ),
    )
  }
  let value = @string.parse_double(tokens[2]) catch {
    _ => return Err(mtx_line_error(state.line_number, "invalid matrix value"))
  }
  if value.is_nan() || value.is_inf() {
    return Err(mtx_line_error(state.line_number, "non-finite matrix value"))
  }
  match (state.on_entry)(row - 1, col - 1, value) {
    Ok(_) => ()
    Err(error) => return Err(error)
  }
  state.raw_nnz = state.raw_nnz + 1
  if state.symmetric && row != col {
    match (state.on_entry)(col - 1, row - 1, value) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
    state.raw_nnz = state.raw_nnz + 1
  }
  state.parsed_nnz = state.parsed_nnz + 1
  Ok(())
}

///|
/// Streaming Matrix Market visitor used by the A4 zero-copy pipeline. Validates
/// all lines and reports each stored (and symmetric-expanded) entry without
/// materializing a full COO/CSR copy inside the parser. Non-finite values are
/// rejected with a "non-finite matrix value" diagnostic.
pub fn mtx_visit_chunks(
  chunks : Array[String],
  on_entry : (Int32, Int32, Double) -> Result[Unit, String],
) -> Result[MtxChunkVisitMeta, String] {
  let state = MtxVisitState::{
    line_number: 0,
    header_seen: false,
    dimensions_seen: false,
    rows: 0,
    cols: 0,
    expected_nnz: 0,
    parsed_nnz: 0,
    symmetric: false,
    raw_nnz: 0,
    on_entry,
  }
  let mut pending = ""
  for chunk in chunks {
    if chunk.length() == 0 {
      continue
    }
    let pieces = chunk.split("\n").collect()
    let piece_count = pieces.length()
    for index = 0; index < piece_count; index = index + 1 {
      let piece = pieces[index]
      let line = if index == 0 && pending.length() > 0 {
        "\{pending}\{piece}"
      } else {
        piece.to_owned()
      }
      if index + 1 < piece_count {
        match mtx_visit_state_consume_line(state, line) {
          Ok(_) => ()
          Err(error) => return Err(error)
        }
        pending = ""
      } else {
        pending = line
      }
    }
  }
  if pending.length() > 0 {
    match mtx_visit_state_consume_line(state, pending) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
  }
  if !state.header_seen {
    return Err("empty Matrix Market file or missing header")
  }
  if !state.dimensions_seen {
    return Err("missing Matrix Market size line")
  }
  if state.parsed_nnz != state.expected_nnz {
    return Err(
      "expected \{state.expected_nnz} entries, but found \{state.parsed_nnz}",
    )
  }
  Ok(MtxChunkVisitMeta::{
    rows: state.rows,
    cols: state.cols,
    symmetric: state.symmetric,
    raw_nnz: state.raw_nnz,
  })
}

///|
pub(all) struct CsvChunkVisitMeta {
  rows : Int32
  cols : Int32
}

///|
priv struct CsvVisitState {
  mut delimiter : String
  mut expected_cols : Int32
  mut rows : Int32
  on_entry : (Int32, Int32, Double) -> Result[Unit, String]
}

///|
fn csv_visit_state_consume_line(
  state : CsvVisitState,
  raw_line : String,
) -> Result[Unit, String] {
  let line = raw_line.trim().to_owned()
  if line.length() == 0 || csv_is_comment(line) {
    return Ok(())
  }
  if state.delimiter.length() == 0 {
    if line.contains(";") {
      state.delimiter = ";"
    } else if line.contains(",") {
      state.delimiter = ","
    } else {
      state.delimiter = " "
    }
  }
  let tokens = csv_split_row(line, state.delimiter)
  if tokens.length() == 0 {
    return Ok(())
  }
  if state.expected_cols < 0 {
    state.expected_cols = tokens.length()
  } else if tokens.length() != state.expected_cols {
    return Err("ragged csv row: expected \{state.expected_cols} columns")
  }
  let row_index = state.rows
  for col = 0; col < tokens.length(); col = col + 1 {
    let token = tokens[col]
    if token.length() == 0 {
      continue
    }
    let value = @string.parse_double(token) catch {
      _ => return Err("invalid csv number: non-finite matrix value")
    }
    if value.is_nan() || value.is_inf() {
      return Err("non-finite matrix value")
    }
    if value != 0.0 {
      match (state.on_entry)(row_index, col, value) {
        Ok(_) => ()
        Err(error) => return Err(error)
      }
    }
  }
  state.rows = state.rows + 1
  Ok(())
}

///|
/// Streaming CSV visitor used by the A4 zero-copy pipeline.
pub fn csv_visit_chunks(
  chunks : Array[String],
  on_entry : (Int32, Int32, Double) -> Result[Unit, String],
) -> Result[CsvChunkVisitMeta, String] {
  let state = CsvVisitState::{
    delimiter: "",
    expected_cols: -1,
    rows: 0,
    on_entry,
  }
  let mut pending = ""
  for chunk in chunks {
    if chunk.length() == 0 {
      continue
    }
    let pieces = chunk.split("\n").collect()
    let piece_count = pieces.length()
    for index = 0; index < piece_count; index = index + 1 {
      let piece = pieces[index]
      let line = if index == 0 && pending.length() > 0 {
        "\{pending}\{piece}"
      } else {
        piece.to_owned()
      }
      if index + 1 < piece_count {
        match csv_visit_state_consume_line(state, line) {
          Ok(_) => ()
          Err(error) => return Err(error)
        }
        pending = ""
      } else {
        pending = line
      }
    }
  }
  if pending.length() > 0 {
    match csv_visit_state_consume_line(state, pending) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
  }
  if state.rows == 0 || state.expected_cols <= 0 {
    return Err("empty csv or zero-column csv")
  }
  Ok(CsvChunkVisitMeta::{ rows: state.rows, cols: state.expected_cols, })
}
