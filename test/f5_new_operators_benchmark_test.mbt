///|
fn f5_bench_close(
  actual : Double,
  expected : Double,
  tolerance : Double,
) -> Bool {
  (actual - expected).abs() <= tolerance * (1.0 + expected.abs())
}

///|
fn f5_bench_vector(length : Int32) -> Array[Double] {
  let vector = Array::make(length, 0.0)
  for index = 0; index < length; index = index + 1 {
    vector[index] = (index % 7 - 3).to_double() / 2.0
  }
  vector
}

///|
fn f5_bench_dense_frobenius(dense : Array[Array[Double]]) -> Double {
  let mut sum = 0.0
  for row in dense {
    for value in row {
      sum = sum + value * value
    }
  }
  sum.sqrt()
}

///|
fn f5_bench_dense_infinity(dense : Array[Array[Double]]) -> Double {
  let mut maximum = 0.0
  for row in dense {
    let mut row_sum = 0.0
    for value in row {
      row_sum = row_sum + value.abs()
    }
    if row_sum > maximum {
      maximum = row_sum
    }
  }
  maximum
}

///|
fn f5_bench_dense_max_abs(dense : Array[Array[Double]]) -> Double {
  let mut maximum = 0.0
  for row in dense {
    for value in row {
      if value.abs() > maximum {
        maximum = value.abs()
      }
    }
  }
  maximum
}

///|
fn f5_bench_assert_close(
  actual : Double,
  expected : Double,
  label : String,
) -> Unit raise {
  if !f5_bench_close(actual, expected, 1.0e-9) {
    fail("\{label}: expected \{expected}, got \{actual}")
  }
}

///|
fn f5_bench_dense_spmv(
  dense : Array[Array[Double]],
  x : Array[Double],
) -> Array[Double] {
  let rows = dense.length()
  let cols = if rows > 0 { dense[0].length() } else { 0 }
  let y = Array::make(rows, 0.0)
  for row = 0; row < rows; row = row + 1 {
    for col = 0; col < cols; col = col + 1 {
      y[row] = y[row] + dense[row][col] * x[col]
    }
  }
  y
}

///|
fn f5_bench_dense_transpose_mul(
  dense : Array[Array[Double]],
  x : Array[Double],
) -> Array[Double] {
  let rows = dense.length()
  let cols = if rows > 0 { dense[0].length() } else { 0 }
  let y = Array::make(cols, 0.0)
  for row = 0; row < rows; row = row + 1 {
    for col = 0; col < cols; col = col + 1 {
      y[col] = y[col] + dense[row][col] * x[row]
    }
  }
  y
}

///|
test "benchmark F5-3 F1 norms small matrix and vector" (b : @bench.T) {
  let matrix = @core.random_sparse_matrix(128, 128, 512, 5101L).unwrap()
  let dense = @core.to_dense(matrix, 0.0)
  let vector = f5_bench_vector(512)

  f5_bench_assert_close(
    @core.matrix_frobenius_norm(matrix).unwrap(),
    f5_bench_dense_frobenius(dense),
    "frobenius norm correctness",
  )
  f5_bench_assert_close(
    @core.matrix_infinity_norm(matrix).unwrap(),
    f5_bench_dense_infinity(dense),
    "infinity norm correctness",
  )
  f5_bench_assert_close(
    @core.matrix_max_abs_element(matrix).unwrap(),
    f5_bench_dense_max_abs(dense),
    "max abs correctness",
  )
  let mut l1 = 0.0
  let mut l2 = 0.0
  let mut linf = 0.0
  for value in vector {
    l1 = l1 + value.abs()
    l2 = l2 + value * value
    if value.abs() > linf {
      linf = value.abs()
    }
  }
  f5_bench_assert_close(
    @core.vector_l1_norm(vector).unwrap(),
    l1,
    "vector l1 correctness",
  )
  f5_bench_assert_close(
    @core.vector_l2_norm(vector).unwrap(),
    l2.sqrt(),
    "vector l2 correctness",
  )
  f5_bench_assert_close(
    @core.vector_infinity_norm(vector).unwrap(),
    linf,
    "vector infinity correctness",
  )

  b.bench(name="f1_matrix_frobenius_norm_128", fn() {
    b.keep(@core.matrix_frobenius_norm(matrix).unwrap())
  })
  b.bench(name="f1_matrix_infinity_norm_128", fn() {
    b.keep(@core.matrix_infinity_norm(matrix).unwrap())
  })
  b.bench(name="f1_matrix_max_abs_element_128", fn() {
    b.keep(@core.matrix_max_abs_element(matrix).unwrap())
  })
  b.bench(name="f1_vector_l1_norm_512", fn() {
    b.keep(@core.vector_l1_norm(vector).unwrap())
  })
  b.bench(name="f1_vector_l2_norm_512", fn() {
    b.keep(@core.vector_l2_norm(vector).unwrap())
  })
  b.bench(name="f1_vector_infinity_norm_512", fn() {
    b.keep(@core.vector_infinity_norm(vector).unwrap())
  })
}

///|
test "benchmark F5-3 F1 pattern set operations on sparse matrices" (
  b : @bench.T,
) {
  let left_small = @core.from_dense([[1.0, 0.0, 2.0], [0.0, 3.0, 0.0]], 0.0)
  let right_small = @core.from_dense([[0.0, 4.0, 2.0], [5.0, 0.0, 0.0]], 0.0)
  let union_small = @core.pattern_union(left_small, right_small, false).unwrap()
  let intersection_small = @core.pattern_intersection(
    left_small, right_small, false,
  ).unwrap()
  let difference_small = @core.pattern_difference(
    left_small, right_small, false,
  ).unwrap()
  assert_eq(union_small.values, [1.0, 1.0, 1.0, 1.0, 1.0])
  assert_eq(union_small.col_indices, [0, 1, 2, 0, 1])
  assert_eq(intersection_small.values, [1.0])
  assert_eq(intersection_small.col_indices, [2])
  assert_eq(difference_small.values, [1.0, 1.0])
  assert_eq(difference_small.col_indices, [0, 1])

  let left = @core.random_sparse_matrix(128, 128, 640, 5201L).unwrap()
  let right = @core.random_sparse_matrix(128, 128, 640, 5202L).unwrap()
  let union = @core.pattern_union(left, right, false).unwrap()
  let intersection = @core.pattern_intersection(left, right, false).unwrap()
  let difference = @core.pattern_difference(left, right, false).unwrap()
  assert_eq(union.cols, 128)
  assert_eq(intersection.cols, 128)
  assert_eq(difference.cols, 128)
  assert_true(union.values.length() >= intersection.values.length())
  assert_true(union.values.length() >= difference.values.length())

  b.bench(name="f1_pattern_union_128x128", fn() {
    b.keep(@core.pattern_union(left, right, false).unwrap())
  })
  b.bench(name="f1_pattern_intersection_128x128", fn() {
    b.keep(@core.pattern_intersection(left, right, false).unwrap())
  })
  b.bench(name="f1_pattern_difference_128x128", fn() {
    b.keep(@core.pattern_difference(left, right, false).unwrap())
  })
}

///|
test "benchmark F5-3 F2 Kronecker product small matrices" (b : @bench.T) {
  let left_small = @core.from_dense([[1.0, 2.0], [0.0, 3.0]], 0.0)
  let right_small = @core.from_dense([[2.0, 0.0], [1.0, 4.0]], 0.0)
  let kron_small = @core.kronecker_product(left_small, right_small).unwrap()
  assert_eq(@core.to_dense(kron_small, 0.0), [
    [2.0, 0.0, 4.0, 0.0],
    [1.0, 4.0, 2.0, 8.0],
    [0.0, 0.0, 6.0, 0.0],
    [0.0, 0.0, 3.0, 12.0],
  ])
  let left = @core.random_sparse_matrix(8, 8, 20, 5301L).unwrap()
  let right = @core.random_sparse_matrix(8, 8, 20, 5302L).unwrap()
  let kron = @core.kronecker_product(left, right).unwrap()
  assert_eq(kron.cols, 64)
  assert_eq(kron.row_ptr.length(), 65)

  b.bench(name="f2_kronecker_product_8x8_x_8x8", fn() {
    b.keep(@core.kronecker_product(left, right).unwrap())
  })
}

///|
test "benchmark F5-3 F2 transpose elementwise and slice operators" (
  b : @bench.T,
) {
  let matrix = @core.random_sparse_matrix(96, 64, 384, 5401L).unwrap()
  let other = @core.random_sparse_matrix(96, 64, 384, 5402L).unwrap()
  let x_rows = f5_bench_vector(96)
  let x_cols = f5_bench_vector(64)
  let dense = @core.to_dense(matrix, 0.0)
  let reference_t = f5_bench_dense_transpose_mul(dense, x_rows)
  let actual_t = @core.transpose_mul(matrix, x_rows).unwrap()
  assert_eq(actual_t.length(), 64)
  for index = 0; index < 64; index = index + 1 {
    assert_true((actual_t[index] - reference_t[index]).abs() < 1.0e-9)
  }
  let ata = @core.transpose_ata_mul(matrix, x_cols).unwrap()
  let reference_ata = f5_bench_dense_transpose_mul(
    dense,
    f5_bench_dense_spmv(dense, x_cols),
  )
  assert_eq(ata.length(), 64)
  for index = 0; index < 64; index = index + 1 {
    assert_true((ata[index] - reference_ata[index]).abs() < 1.0e-9)
  }
  let divided = @core.elementwise_div(matrix, other).unwrap()
  assert_eq(divided.cols, 64)
  let sliced = @core.slice_matrix(matrix, 8, 40, 4, 36).unwrap()
  assert_eq(sliced.row_ptr.length(), 33)
  assert_eq(sliced.cols, 32)

  b.bench(name="f2_transpose_mul_96x64", fn() {
    b.keep(@core.transpose_mul(matrix, x_rows).unwrap())
  })
  b.bench(name="f2_transpose_ata_mul_96x64", fn() {
    b.keep(@core.transpose_ata_mul(matrix, x_cols).unwrap())
  })
  b.bench(name="f2_elementwise_div_96x64", fn() {
    b.keep(@core.elementwise_div(matrix, other).unwrap())
  })
  b.bench(name="f2_slice_matrix_96x64", fn() {
    b.keep(@core.slice_matrix(matrix, 8, 40, 4, 36).unwrap())
  })
}
