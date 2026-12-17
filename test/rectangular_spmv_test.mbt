///|
test "spmv supports rectangular matrices and rejects invalid input lengths" {
  let csr = @core.from_dense([[1.0, 2.0, 0.0], [0.0, 3.0, 4.0]], 0.0)
  let vector = [1.0, 2.0, 3.0]

  assert_eq(@core.spmv(csr, vector).unwrap(), [5.0, 18.0])
  assert_eq(@core.spmv_simd(csr, vector), [5.0, 18.0])

  match @core.spmv(csr, [1.0, 2.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("short vector must be rejected")
    Err(_) => fail("unexpected error for short vector")
  }
  match @core.spmv(csr, [1.0, 2.0, 3.0, 4.0]) {
    Err(@core.SparseError::DimensionMismatch) => ()
    Ok(_) => fail("oversized vector must be rejected")
    Err(_) => fail("unexpected error for oversized vector")
  }
}
