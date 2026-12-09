///|
test "basic sanity" {
  assert_eq(1 + 1, 2)
}

///|
test "from_dense basic sanity" {
  let dense = [[1.0, 0.0], [0.0, 2.0]]
  let csr = @core.from_dense(dense, 0.0)

  assert_eq(csr.values, [1.0, 2.0])
  assert_eq(csr.col_indices, [0, 1])
  assert_eq(csr.row_ptr, [0, 1, 2])
}

///|
test "to_dense round trip" {
  let original = [[1.0, 0.0], [0.0, 2.0]]
  let csr = @core.from_dense(original, 1.0e-10)
  let result = @core.to_dense(csr, 0.0)

  assert_eq(result, original)
}

///|
test "spmv basic" {
  let dense = [[1.0, 2.0], [0.0, 3.0]]
  let csr = @core.from_dense(dense, 1.0e-10)

  let x = [1.0, 1.0]

  let y = @core.spmv(csr, x).unwrap()
  assert_eq(y, [3.0, 3.0])
}

///|
test "diagonally dominant true" {
  let dense = [[2.0, 1.0], [1.0, 2.0]]
  let csr = @core.from_dense(dense, 1.0e-10)

  assert_eq(@algebra.is_diagonally_dominant(csr), true)
}

///|
test "diagonally dominant false" {
  let dense = [[1.0, 2.0], [1.0, 2.0]]
  let csr = @core.from_dense(dense, 1.0e-10)

  assert_eq(@algebra.is_diagonally_dominant(csr), false)
}

///|
test "transpose basic" {
  let a = [[1.0, 0.0], [2.0, 3.0]]
  let csr = @core.from_dense(a, 1.0e-10)
  let t = @core.transpose(csr)
  let result = @core.to_dense(t, 0.0)
  assert_eq(result, [[1.0, 2.0], [0.0, 3.0]])
}

///|
test "estimate_conditioning good" {
  let dense = [[3.0, 1.0], [1.0, 3.0]]
  let csr = @core.from_dense(dense, 1.0e-10)

  assert_eq(@algebra.estimate_conditioning(csr), "Good")
}

///|
test "estimate_conditioning ill-conditioned" {
  let dense = [[1.0, 0.0], [0.0, 1.0e-12]]
  let csr = @core.from_dense(dense, 0.0)

  assert_eq(@algebra.estimate_conditioning(csr), "Ill-conditioned (Warning)")
}

///|
test "estimate_conditioning moderate" {
  let dense = [[1.0e4, 0.0], [0.0, 1.0]]
  let csr = @core.from_dense(dense, 1.0e-10)

  assert_eq(@algebra.estimate_conditioning(csr), "Moderate")
}

///|
test "estimate_condition_number identity" {
  let csr = @core.from_dense([[1.0, 0.0], [0.0, 1.0]], 0.0)
  match @algebra.estimate_condition_number(csr) {
    Ok(value) => assert_true((value - 1.0).abs() < 1.0e-10)
    Err(_) => fail("condition number estimate failed")
  }
}

///|
test "estimate_condition_number diagonal" {
  let csr = @core.from_dense([[1.0, 0.0], [0.0, 1.0e-12]], 0.0)
  match @algebra.estimate_condition_number(csr) {
    Ok(value) => assert_true((value - 1.0e12).abs() / 1.0e12 < 1.0e-12)
    Err(_) => fail("condition number estimate failed")
  }
}

///|
test "estimate_condition_number known 2x2" {
  let csr = @core.from_dense([[3.0, 1.0], [1.0, 3.0]], 0.0)
  match @algebra.estimate_condition_number(csr) {
    Ok(value) => assert_true((value - 2.0).abs() < 1.0e-8)
    Err(_) => fail("condition number estimate failed")
  }
}

///|
test "estimate_condition_number rejects singular matrix" {
  let csr = @core.from_dense([[1.0, 1.0], [1.0, 1.0]], 0.0)
  match @algebra.estimate_condition_number(csr) {
    Ok(_) => fail("singular matrix must not have a finite condition number")
    Err(_) => assert_eq(true, true)
  }
}

///|
test "spmv dimension mismatch" {
  let csr = @core.from_dense([[1.0, 0.0], [0.0, 2.0]], 0.0)

  match @core.spmv(csr, [1.0]) {
    Ok(_) => panic()
    Err(@core.DimensionMismatch) => assert_eq(true, true)
    Err(_) => fail("unexpected sparse error")
  }
}

///|
test "cg_solve solves an SPD system" {
  let csr = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  let solution = match @solvers.cg_solve(csr, [6.0, 7.0], 1.0e-12) {
    Ok(value) => value
    Err(_) => fail("cg_solve failed on a well-conditioned SPD system")
  }
  assert_true((solution[0] - 1.0).abs() < 1.0e-8)
  assert_true((solution[1] - 2.0).abs() < 1.0e-8)
}

///|
test "cg_solve returns dimension mismatch without panicking" {
  let csr = @core.from_dense([[4.0, 1.0], [1.0, 3.0]], 0.0)
  match @solvers.cg_solve(csr, [1.0], 1.0e-12) {
    Ok(_) => fail("dimension mismatch must be rejected")
    Err(@core.DimensionMismatch) => assert_eq(true, true)
    Err(_) => fail("unexpected sparse error")
  }
}

///|
test "cg_solve reports structural singularity on zero matrix" {
  let csr = @core.from_dense([[0.0, 0.0], [0.0, 0.0]], 0.0)
  match @solvers.cg_solve(csr, [1.0, 1.0], 1.0e-12) {
    Ok(_) => fail("zero matrix must be rejected")
    Err(@core.StructuralSingular) => assert_eq(true, true)
    Err(_) => fail("unexpected sparse error")
  }
}

///|
test "to_csc basic" {
  let a = [[1.0, 0.0], [2.0, 3.0]]
  let csr = @core.from_dense(a, 0.0)
  let csc = @algebra.to_csc(csr)

  assert_eq(csc.values, [1.0, 2.0, 3.0])
  assert_eq(csc.col_indices, [0, 1, 1])
  assert_eq(csc.row_ptr, [0, 2, 3])
}

///|
test "spgemm matmul basic" {
  let mat_a = [[1.0, 2.0], [0.0, 3.0]]
  let mat_b = [[4.0, 0.0], [5.0, 6.0]]

  let a = @core.from_dense(mat_a, 0.0)
  let b = @core.from_dense(mat_b, 0.0)
  let result_csr = @ops.matmul(a, b).unwrap()
  let result_dense = @core.to_dense(result_csr, 0.0)

  assert_eq(result_dense, [[14.0, 12.0], [15.0, 18.0]])
}

///|
test "spgemm cancellation to zero" {
  let mat_a = [[1.0, 1.0], [0.0, 1.0]]
  let mat_b = [[1.0, 0.0], [-1.0, 1.0]]

  let res = @ops.matmul(
    @core.from_dense(mat_a, 0.0),
    @core.from_dense(mat_b, 0.0),
  ).unwrap()
  assert_eq(res.values, [1.0, -1.0, 1.0])
}

///|
test "spgemm dimension mismatch" {
  let a = @core.from_dense([[1.0, 1.0], [0.0, 1.0]], 0.0)
  let b = @core.from_dense([[1.0, 2.0]], 0.0)

  match @ops.matmul(a, b) {
    Ok(_) => panic()
    Err(@core.DimensionMismatch) => assert_eq(true, true)
    Err(_) => fail("unexpected sparse error")
  }
}

///|
test "pcg solve basic" {
  let mat_a = [[4.0, 1.0], [1.0, 3.0]]
  let csr = @core.from_dense(mat_a, 0.0)
  let b = [6.0, 7.0]

  match @solvers.pcg_solve(csr, b, 1.0e-10, 20) {
    Ok(x) => {
      assert_eq(x.length(), 2)
      assert_eq((x[0] - 1.0).abs() < 1.0e-8, true)
      assert_eq((x[1] - 2.0).abs() < 1.0e-8, true)
    }
    Err(_) => panic()
  }
}

///|
test "pcg solve singular zero diagonal" {
  let mat_a = [[0.0, 1.0], [1.0, 0.0]]
  let csr = @core.from_dense(mat_a, 0.0)
  let b = [1.0, 1.0]

  match @solvers.pcg_solve(csr, b, 1.0e-10, 100) {
    Ok(_) => panic()
    Err(message) =>
      assert_eq(message, "Matrix is singular or dimension mismatch")
  }
}

///|
test "pcg solve hilbert 3x3 ill conditioned" {
  let mat_h = [
    [1.0, 1.0 / 2.0, 1.0 / 3.0],
    [1.0 / 2.0, 1.0 / 3.0, 1.0 / 4.0],
    [1.0 / 3.0, 1.0 / 4.0, 1.0 / 5.0],
  ]
  let csr = @core.from_dense(mat_h, 0.0)
  let exact = [1.0, 1.0, 1.0]
  let b = @core.spmv(csr, exact).unwrap()

  match @solvers.pcg_solve(csr, b, 1.0e-8, 100) {
    Ok(x) => {
      let mut max_error = 0.0
      for i = 0; i < 3; i = i + 1 {
        let error = (x[i] - exact[i]).abs()
        if error > max_error {
          max_error = error
        }
      }
      assert_eq(max_error < 1.0e-3, true)
    }
    Err(message) => {
      let safe_exit = message == "Did not converge" ||
        message == "Matrix is singular or dimension mismatch"
      assert_eq(safe_exit, true)
    }
  }
}

///|
test "spmv with Int matrix" {
  let dense = [[1, 2], [0, 3]]
  let csr = @core.from_dense(dense, 0)
  let x = [4, 5]

  let y = @core.spmv(csr, x).unwrap()
  assert_eq(y, [14, 15])
}

///|
test "spmv with Float matrix" {
  let dense : Array[Array[Float]] = [[1.0, 2.0], [0.0, 3.0]]
  let csr = @core.from_dense(dense, 0.0)
  let x : Array[Float] = [4.0, 5.0]

  let y = @core.spmv(csr, x).unwrap()
  assert_eq(y, [14.0, 15.0])
}

///|
fn complex_close(
  actual : @algebra.Complex,
  expected : @algebra.Complex,
) -> Bool {
  (actual.real - expected.real).abs() < 1.0e-6 &&
  (actual.imag - expected.imag).abs() < 1.0e-6
}

///|
test "Complex[Double] satisfies field operations" {
  let a = @algebra.Complex::new(1.0, 1.0)
  let b = @algebra.Complex::new(2.0, -2.0)
  let zero = @algebra.Complex::new(0.0, 0.0)

  assert_eq(complex_close(a + b, @algebra.Complex::new(3.0, -1.0)), true)
  assert_eq(complex_close(a * b, @algebra.Complex::new(4.0, 0.0)), true)
  assert_eq(complex_close(a / b, @algebra.Complex::new(0.0, 0.5)), true)
  assert_eq(complex_close(a + zero, a), true)
  assert_eq(complex_close(a * zero, zero), true)
}

///|
test "spmv with Complex[Double] matrix" {
  let zero = @algebra.Complex::new(0.0, 0.0)
  let dense : Array[Array[@algebra.Complex]] = [
    [@algebra.Complex::new(1.0, 1.0), zero],
    [zero, @algebra.Complex::new(2.0, -2.0)],
  ]
  let csr = @core.from_dense(dense, zero)
  let x : Array[@algebra.Complex] = [
    @algebra.Complex::new(1.0, 0.0),
    @algebra.Complex::new(0.0, 1.0),
  ]

  let y = @core.spmv(csr, x).unwrap()
  assert_eq(y.length(), 2)
  assert_eq(complex_close(y[0], @algebra.Complex::new(1.0, 1.0)), true)
  assert_eq(complex_close(y[1], @algebra.Complex::new(2.0, 2.0)), true)
  assert_eq(csr.values.length(), 2)
}

///|
test "spmv simd matches scalar" {
  let dense = [
    [0.0, 0.0, 0.0, 0.0, 0.0],
    [2.0, 0.0, 0.0, 0.0, 0.0],
    [1.0, 2.0, 3.0, 0.0, 0.0],
    [1.0, 2.0, 3.0, 4.0, 0.0],
    [1.0, 2.0, 3.0, 4.0, 5.0],
  ]
  let csr = @core.from_dense(dense, 0.0)
  let x = [1.0, 2.0, 3.0, 4.0, 5.0]
  let expected = @core.spmv(csr, x).unwrap()

  assert_eq(@core.spmv_simd(csr, x), expected)
}
