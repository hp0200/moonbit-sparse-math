///|
fn csv_split_row(line : String, delimiter : String) -> Array[StringView] {
  let tokens : Array[StringView] = []
  if delimiter == " " {
    let normalized = line.replace_all(old="\t", new=" ")
    for token in normalized.split(" ") {
      let trimmed = token.trim()
      if trimmed.length() > 0 {
        tokens.push(trimmed)
      }
    }
  } else {
    for token in line.split(delimiter) {
      tokens.push(token.trim())
    }
  }
  tokens
}

///|
fn csv_is_comment(line : String) -> Bool {
  line.has_prefix("#") || line.has_prefix("%")
}

///|
fn parse_csv_text(
  content : String,
) -> Result[SparseMatrix[Double], SparseError] {
  let values : Array[Double] = []
  let col_indices : Array[Int32] = []
  let row_ptr : Array[Int32] = [0]
  let mut delimiter : String = ""
  let mut expected_cols : Int32 = -1
  let mut rows : Int32 = 0

  for raw_line in content.split("\n") {
    let line = raw_line.trim().to_owned()
    if line.length() == 0 || csv_is_comment(line) {
      continue
    }
    if delimiter.length() == 0 {
      if line.contains(";") {
        delimiter = ";"
      } else if line.contains(",") {
        delimiter = ","
      } else {
        delimiter = " "
      }
    }
    let tokens = csv_split_row(line, delimiter)
    if tokens.length() == 0 {
      continue
    }
    if expected_cols < 0 {
      expected_cols = tokens.length()
    } else if tokens.length() != expected_cols {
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
        values.push(value)
        col_indices.push(col)
      }
    }
    row_ptr.push(values.length())
    rows = rows + 1
  }

  if rows == 0 || expected_cols <= 0 {
    return Err(SparseError::DimensionMismatch)
  }
  Ok(SparseMatrix::{ values, col_indices, row_ptr, cols: expected_cols, })
}

///|
/// Reads a dense CSV matrix from `path` into CSR format.
///
/// The delimiter is auto-detected from the first data row: `;`, `,`, or
/// whitespace. Blank lines and lines starting with `#` or `%` are ignored;
/// surrounding whitespace and empty cells are treated as `0.0`. Ragged rows
/// return `Err(DimensionMismatch)`, while malformed numbers and `NaN` / `Inf`
/// return `Err(NumericalBreakdown)`; file I/O failures also map to
/// `Err(NumericalBreakdown)`.
pub fn read_csv_matrix(
  path : String,
) -> Result[SparseMatrix[Double], SparseError] {
  let content = match read_mtx_file(path) {
    Ok(content) => content
    Err(_) => return Err(SparseError::NumericalBreakdown)
  }
  parse_csv_text(content)
}

///|
/// Writes a CSR matrix as a dense comma-separated CSV file.
///
/// The column width is taken from the explicit `csr.cols` field, preserving
/// trailing empty and all-zero columns. All-zero matrices with no stored values
/// (as well as empty or 0-column matrices) still return
/// `Err(DimensionMismatch)` to preserve the historical dense-CSV contract.
/// Non-finite values return `Err(NumericalBreakdown)`; file I/O failures also
/// map to `Err(NumericalBreakdown)`.
pub fn write_csv_matrix(
  csr : SparseMatrix[Double],
  path : String,
) -> Result[Unit, SparseError] {
  if !csr_structure_valid(csr) {
    return Err(SparseError::DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  if rows <= 0 || csr.cols <= 0 || csr.values.length() == 0 {
    return Err(SparseError::DimensionMismatch)
  }
  for value in csr.values {
    if value.is_nan() || value.is_inf() {
      return Err(SparseError::NumericalBreakdown)
    }
  }
  let cols = csr.cols

  let builder = StringBuilder()
  let row_values = Array::make(cols, 0.0)
  for row = 0; row < rows; row = row + 1 {
    for col = 0; col < cols; col = col + 1 {
      row_values[col] = 0.0
    }
    for pos = csr.row_ptr[row]; pos < csr.row_ptr[row + 1]; pos = pos + 1 {
      row_values[csr.col_indices[pos]] = csr.values[pos]
    }
    for col = 0; col < cols; col = col + 1 {
      if col > 0 {
        builder.write_string(",")
      }
      let value = row_values[col]
      if value != 0.0 {
        builder.write_string(value.to_string())
      } else {
        builder.write_string("0")
      }
    }
    builder.write_string("\n")
  }
  match write_mtx_file(path, builder.to_string()) {
    Ok(_) => Ok(())
    Err(_) => Err(SparseError::NumericalBreakdown)
  }
}
