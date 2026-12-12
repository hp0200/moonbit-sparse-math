///|
test "bsr block size 2 round trip preserves CSR exactly" {
  let dense = [
    [1.0, 0.0, 0.0, 0.0],
    [0.0, 2.0, 0.0, 0.0],
    [0.0, 0.0, 3.0, 0.0],
    [0.0, 0.0, 0.0, 4.0],
  ]
  let csr = @core.from_dense(dense, 0.0)
  let bsr = @core.csr_to_bsr(csr, 2)

  assert_eq(bsr.block_size, 2)
  assert_eq(bsr.block_row_ptr, [0, 1, 2])
  assert_eq(bsr.block_col_indices, [0, 1])
  assert_eq(bsr.blocks.length(), 2)
  assert_eq(bsr.blocks[0], [1.0, 0.0, 0.0, 2.0])
  assert_eq(bsr.blocks[1], [3.0, 0.0, 0.0, 4.0])

  let restored = @core.bsr_to_csr(bsr)
  assert_eq(restored.values, csr.values)
  assert_eq(restored.col_indices, csr.col_indices)
  assert_eq(restored.row_ptr, csr.row_ptr)
  assert_eq(restored.values.length(), 4)
}

///|
test "bsr block size 3 handles non-square edge blocks" {
  let dense = [
    [1.0, 0.0, 0.0, 0.0, 2.0],
    [0.0, 3.0, 0.0, 0.0, 0.0],
    [0.0, 0.0, 0.0, 4.0, 0.0],
    [0.0, 0.0, 5.0, 0.0, 6.0],
  ]
  let csr = @core.from_dense(dense, 0.0)
  let bsr = @core.csr_to_bsr(csr, 3)

  assert_eq(bsr.block_size, 3)
  assert_eq(bsr.block_row_ptr, [0, 2, 4])
  assert_eq(bsr.block_col_indices, [0, 1, 0, 1])
  assert_eq(bsr.blocks.length(), 4)
  for block in bsr.blocks {
    assert_eq(block.length(), 9)
  }
  assert_eq(bsr.blocks[0], [1.0, 0.0, 0.0, 0.0, 3.0, 0.0, 0.0, 0.0, 0.0])
  assert_eq(bsr.blocks[1], [0.0, 2.0, 0.0, 0.0, 0.0, 0.0, 4.0, 0.0, 0.0])

  let restored = @core.bsr_to_csr(bsr)
  assert_eq(restored.values, csr.values)
  assert_eq(restored.col_indices, csr.col_indices)
  assert_eq(restored.row_ptr, csr.row_ptr)
  assert_eq(restored.values.length(), 6)
}

///|
test "bsr empty matrix round trip" {
  let dense : Array[Array[Double]] = []
  let csr = @core.from_dense(dense, 0.0)
  let bsr = @core.csr_to_bsr(csr, 2)

  assert_eq(bsr.block_size, 2)
  assert_eq(bsr.block_row_ptr, [0])
  assert_eq(bsr.block_col_indices, [])
  assert_eq(bsr.blocks, [])

  let restored = @core.bsr_to_csr(bsr)
  assert_eq(restored.values, [])
  assert_eq(restored.col_indices, [])
  assert_eq(restored.row_ptr, [0])
}

///|
test "bsr drops all padding zeros from block data" {
  let csr = @core.from_dense(
    [[0.0, 7.0, 0.0], [0.0, 0.0, 0.0], [8.0, 0.0, 0.0]],
    0.0,
  )
  let bsr = @core.csr_to_bsr(csr, 2)
  let restored = @core.bsr_to_csr(bsr)
  let stored_values = bsr.blocks.length() * bsr.block_size * bsr.block_size

  assert_true(stored_values > restored.values.length())
  assert_eq(restored.values, [7.0, 8.0])
  assert_eq(restored.col_indices, [1, 0])
  assert_eq(restored.row_ptr, csr.row_ptr)
}
