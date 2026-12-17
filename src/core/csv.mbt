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
  Ok(SparseMatrix::{ values, col_indices, row_ptr, })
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
/// The number of columns is inferred from the largest stored column index,
/// matching `to_dense` and `write_mtx`. An all-zero or empty matrix therefore
/// returns `Err(DimensionMismatch)` because dense CSV cannot infer its shape.
/// Non-finite values return `Err(NumericalBreakdown)`; file I/O failures also
/// map to `Err(NumericalBreakdown)`.
pub fn write_csv_matrix(
  csr : SparseMatrix[Double],
  path : String,
) -> Result[Unit, SparseError] {
  if csr.row_ptr.length() == 0 {
    return Err(SparseError::DimensionMismatch)
  }
  if csr.values.length() != csr.col_indices.length() {
    return Err(SparseError::DimensionMismatch)
  }
  if csr.row_ptr[0] != 0 {
    return Err(SparseError::DimensionMismatch)
  }
  let rows = csr.row_ptr.length() - 1
  if rows <= 0 {
    return Err(SparseError::DimensionMismatch)
  }
  let mut cols : Int32 = 0
  for pos = 0; pos < csr.values.length(); pos = pos + 1 {
    let col = csr.col_indices[pos]
    if col < 0 {
      return Err(SparseError::DimensionMismatch)
    }
    if col + 1 > cols {
      cols = col + 1
    }
    let value = csr.values[pos]
    if value.is_nan() || value.is_inf() {
      return Err(SparseError::NumericalBreakdown)
    }
  }
  for row = 0; row < rows; row = row + 1 {
    let start = csr.row_ptr[row]
    let end = csr.row_ptr[row + 1]
    if start < 0 || end < start || end > csr.values.length() {
      return Err(SparseError::DimensionMismatch)
    }
  }
  if csr.row_ptr[rows] != csr.values.length() || cols <= 0 {
    return Err(SparseError::DimensionMismatch)
  }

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
