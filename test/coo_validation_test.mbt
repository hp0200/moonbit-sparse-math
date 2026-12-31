///|
fn coo_validation_assert_rejected(coo : @core.CooMatrix[Double]) -> Unit raise {
  match @core.from_coo_checked(coo) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("invalid COO input must be rejected")
    Err(_) => fail("unexpected error for invalid COO input")
  }
}

///|
fn coo_validation_assert_matches_legacy(
  coo : @core.CooMatrix[Double],
) -> Unit raise {
  let expected = @core.from_coo(coo)
  match @core.from_coo_checked(coo) {
    Ok(actual) => {
      assert_eq(actual.values, expected.values)
      assert_eq(actual.col_indices, expected.col_indices)
      assert_eq(actual.row_ptr, expected.row_ptr)
    }
    Err(_) => fail("valid COO input must be accepted")
  }
}

///|
test "from_coo_checked rejects negative row and column indices" {
  let negative_row : @core.CooMatrix[Double] = @core.CooMatrix::{
    values: [1.0],
    row_indices: [-1],
    col_indices: [0],
    rows: 2,
    cols: 2,
  }
  coo_validation_assert_rejected(negative_row)

  let negative_col : @core.CooMatrix[Double] = @core.CooMatrix::{
    values: [1.0],
    row_indices: [0],
    col_indices: [-1],
    rows: 2,
    cols: 2,
  }
  coo_validation_assert_rejected(negative_col)
}

///|
test "from_coo_checked rejects out-of-range row and column indices" {
  let row_out_of_range : @core.CooMatrix[Double] = @core.CooMatrix::{
    values: [1.0],
    row_indices: [2],
    col_indices: [0],
    rows: 2,
    cols: 2,
  }
  coo_validation_assert_rejected(row_out_of_range)

  let col_out_of_range : @core.CooMatrix[Double] = @core.CooMatrix::{
    values: [1.0],
    row_indices: [0],
    col_indices: [2],
    rows: 2,
    cols: 2,
  }
  coo_validation_assert_rejected(col_out_of_range)
}

///|
test "from_coo_checked rejects invalid dimensions and mismatched arrays" {
  let negative_rows : @core.CooMatrix[Double] = @core.CooMatrix::{
    values: [],
    row_indices: [],
    col_indices: [],
    rows: -1,
    cols: 2,
  }
  coo_validation_assert_rejected(negative_rows)

  let negative_cols : @core.CooMatrix[Double] = @core.CooMatrix::{
    values: [],
    row_indices: [],
    col_indices: [],
    rows: 2,
    cols: -1,
  }
  coo_validation_assert_rejected(negative_cols)

  let mismatched : @core.CooMatrix[Double] = @core.CooMatrix::{
    values: [1.0, 2.0],
    row_indices: [0],
    col_indices: [0, 1],
    rows: 2,
    cols: 2,
  }
  coo_validation_assert_rejected(mismatched)

  let mismatched_cols : @core.CooMatrix[Double] = @core.CooMatrix::{
    values: [1.0],
    row_indices: [0],
    col_indices: [],
    rows: 2,
    cols: 2,
  }
  coo_validation_assert_rejected(mismatched_cols)
}

///|
test "from_coo_checked preserves duplicate coordinate merging" {
  let coo : @core.CooMatrix[Double] = @core.CooMatrix::{
    values: [2.0, 1.0, 3.0, 4.0],
    row_indices: [1, 0, 0, 1],
    col_indices: [2, 1, 0, 2],
    rows: 3,
    cols: 3,
  }
  coo_validation_assert_matches_legacy(coo)
  match @core.from_coo_checked(coo) {
    Ok(csr) => {
      assert_eq(csr.values, [3.0, 1.0, 6.0])
      assert_eq(csr.col_indices, [0, 1, 2])
      assert_eq(csr.row_ptr, [0, 2, 3, 3])
    }
    Err(_) => fail("duplicate coordinates must be merged")
  }
}

///|
test "from_coo_checked accepts valid rectangular and trailing-empty-col COO" {
  let coo : @core.CooMatrix[Double] = @core.CooMatrix::{
    values: [2.0, 3.0],
    row_indices: [0, 1],
    col_indices: [0, 0],
    rows: 2,
    cols: 4,
  }
  coo_validation_assert_matches_legacy(coo)
  match @core.from_coo_checked(coo) {
    Ok(csr) => {
      assert_eq(csr.values, [2.0, 3.0])
      assert_eq(csr.col_indices, [0, 0])
      assert_eq(csr.row_ptr, [0, 1, 2])
    }
    Err(_) => fail("valid rectangular COO must be accepted")
  }
}

///|
test "from_coo_checked accepts an empty COO matrix" {
  let coo : @core.CooMatrix[Double] = @core.CooMatrix::{
    values: [],
    row_indices: [],
    col_indices: [],
    rows: 2,
    cols: 3,
  }
  coo_validation_assert_matches_legacy(coo)
  match @core.from_coo_checked(coo) {
    Ok(csr) => {
      assert_eq(csr.values.length(), 0)
      assert_eq(csr.col_indices.length(), 0)
      assert_eq(csr.row_ptr, [0, 0, 0])
    }
    Err(_) => fail("empty COO matrix must be accepted")
  }
}
