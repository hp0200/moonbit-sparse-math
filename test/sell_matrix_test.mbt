///|
fn sell_extreme_dense() -> Array[Array[Double]] {
  let lengths : Array[Int32] = [0, 1, 11, 2, 6, 1, 9, 3, 0, 5, 7]
  let dense : Array[Array[Double]] = []
  for row = 0; row < lengths.length(); row = row + 1 {
    let entries : Array[Double] = []
    for col = 0; col < lengths[row]; col = col + 1 {
      entries.push((row + 1).to_double() + (col + 1).to_double() * 0.25)
    }
    while entries.length() < 11 {
      entries.push(0.0)
    }
    dense.push(entries)
  }
  dense
}

///|
test "sell c sigma conversion and scalar spmv match csr on extreme row lengths" {
  let csr = @core.from_dense(sell_extreme_dense(), 0.0)
  let x : Array[Double] = []
  for i = 0; i < 11; i = i + 1 {
    x.push(0.5 + i.to_double() * 0.25)
  }
  let expected = @core.spmv(csr, x).unwrap()
  let sell = @core.csr_to_sell(csr, 3)

  assert_eq(sell.rows, 11)
  assert_eq(sell.sigma, 3)
  assert_eq(sell.row_permutation, [2, 6, 10, 4, 9, 7, 3, 1, 5, 0, 8])
  assert_eq(sell.inverse_permutation, [9, 7, 0, 6, 3, 8, 1, 5, 10, 4, 2])
  assert_eq(sell.row_lengths, [11, 9, 7, 6, 5, 3, 2, 1, 1, 0, 0])
  assert_eq(sell.slice_lengths, [11, 6, 2, 0])
  assert_eq(sell.slice_offsets, [0, 33, 51, 57, 57])
  assert_eq(sell.values.length(), 57)
  assert_eq(sell.col_indices.length(), 57)
  assert_eq(sell.values[0], 3.25)
  assert_eq(sell.values[1], 7.25)
  assert_eq(sell.values[2], 11.25)
  assert_eq(sell.values[3], 3.5)
  assert_eq(sell.values[4], 7.5)
  assert_eq(sell.values[5], 11.5)
  assert_eq(sell.values[23], 0.0)
  assert_eq(sell.values[24], 5.25)
  assert_eq(sell.values[25], 9.25)
  assert_eq(sell.values[26], 0.0)
  assert_eq(sell.col_indices[23], 0)
  assert_eq(sell.col_indices[26], 0)

  for sorted_row = 0; sorted_row < sell.rows; sorted_row = sorted_row + 1 {
    let old_row = sell.row_permutation[sorted_row]
    assert_eq(sell.inverse_permutation[old_row], sorted_row)
  }

  assert_eq(@core.spmv_sell_scalar(sell, x), expected)
}

///|
test "spmv sell scalar rejects dimension mismatch" {
  let csr = @core.from_dense([[1.0, 0.0], [0.0, 2.0]], 0.0)
  let sell = @core.csr_to_sell(csr, 2)

  assert_eq(@core.spmv_sell_scalar(sell, [1.0]), [])
}
