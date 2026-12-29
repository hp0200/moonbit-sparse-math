///|
fn[T : @core.SparseRing + Eq] ring_laws(a : T, b : T, c : T) -> Bool {
  let zero : T = @core.Zero::zero()
  let one : T = @core.One::one()
  a + zero == a &&
  one * a == a &&
  a + b == b + a &&
  a * b == b * a &&
  a + b + c == a + (b + c) &&
  a * b * c == a * (b * c) &&
  a * (b + c) == a * b + a * c &&
  a - a == zero &&
  -a + a == zero &&
  one == one
}

///|
fn[T : @core.SparseSemiring + Eq] semiring_laws(a : T, b : T, c : T) -> Bool {
  let zero : T = @core.Zero::zero()
  let one : T = @core.One::one()
  a + zero == a &&
  one * a == a &&
  a + b == b + a &&
  a * b == b * a &&
  a + b + c == a + (b + c) &&
  a * b * c == a * (b * c) &&
  a * (b + c) == a * b + a * c &&
  one == one
}

///|
test "local Zero and One instances" {
  let z16 : Int16 = @core.Zero::zero()
  let o16 : Int16 = @core.One::one()
  assert_eq(z16, 0)
  assert_eq(o16, 1)

  let z32 : Int32 = @core.Zero::zero()
  let o32 : Int32 = @core.One::one()
  assert_eq(z32, 0)
  assert_eq(o32, 1)

  let z64 : Int64 = @core.Zero::zero()
  let o64 : Int64 = @core.One::one()
  assert_eq(z64, 0L)
  assert_eq(o64, 1L)

  let zu16 : UInt16 = @core.Zero::zero()
  let ou16 : UInt16 = @core.One::one()
  assert_eq(zu16, (0 : UInt16))
  assert_eq(ou16, (1 : UInt16))

  let zu32 : UInt32 = @core.Zero::zero()
  let ou32 : UInt32 = @core.One::one()
  assert_eq(zu32, 0U)
  assert_eq(ou32, 1U)

  let zu64 : UInt64 = @core.Zero::zero()
  let ou64 : UInt64 = @core.One::one()
  assert_eq(zu64, 0UL)
  assert_eq(ou64, 1UL)

  let zf : Float = @core.Zero::zero()
  let of : Float = @core.One::one()
  assert_eq(zf, (0.0 : Float))
  assert_eq(of, (1.0 : Float))

  let zd : Double = @core.Zero::zero()
  let od : Double = @core.One::one()
  assert_eq(zd, 0.0)
  assert_eq(od, 1.0)

  let zb : @bigint.BigInt = @core.Zero::zero()
  let ob : @bigint.BigInt = @core.One::one()
  assert_true(zb == @bigint.BigInt::from_int(0))
  assert_true(ob == @bigint.BigInt::from_int(1))
}

///|
test "signed integer sparse ring instances satisfy ring laws" {
  let a16 : Int16 = 2
  let b16 : Int16 = 3
  let c16 : Int16 = -4
  assert_true(ring_laws(a16, b16, c16))

  let a32 : Int32 = 2
  let b32 : Int32 = 3
  let c32 : Int32 = -4
  assert_true(ring_laws(a32, b32, c32))

  let a64 : Int64 = 2L
  let b64 : Int64 = 3L
  let c64 : Int64 = -4L
  assert_true(ring_laws(a64, b64, c64))

  let ab = @bigint.BigInt::from_int(2)
  let bb = @bigint.BigInt::from_int(3)
  let cb = @bigint.BigInt::from_int(-4)
  assert_true(ring_laws(ab, bb, cb))
}

///|
test "unsigned integer sparse semiring instances satisfy semiring laws" {
  let a16 : UInt16 = 3
  let b16 : UInt16 = 5
  let c16 : UInt16 = 7
  assert_true(semiring_laws(a16, b16, c16))

  let a32 : UInt32 = 3
  let b32 : UInt32 = 5
  let c32 : UInt32 = 7
  assert_true(semiring_laws(a32, b32, c32))

  let a64 : UInt64 = 3UL
  let b64 : UInt64 = 5UL
  let c64 : UInt64 = 7UL
  assert_true(semiring_laws(a64, b64, c64))
}

///|
test "Float and Double sparse field laws and inverse" {
  let a_f : Float = 1.5
  let b_f : Float = -2.0
  let c_f : Float = 0.5
  assert_true(ring_laws(a_f, b_f, c_f))
  let one_f : Float = @core.One::one()
  let inv_f : Float = @core.Inverse::inv(a_f)
  assert_true((a_f * inv_f - one_f).abs() < (1.0e-6 : Float))
  assert_true(semiring_laws(a_f, b_f, c_f))

  let a_d : Double = 1.5
  let b_d : Double = -2.25
  let c_d : Double = 0.75
  assert_true(ring_laws(a_d, b_d, c_d))
  let one_d : Double = @core.One::one()
  let inv_d : Double = @core.Inverse::inv(a_d)
  assert_true((a_d * inv_d - one_d).abs() < 1.0e-12)
  assert_true((a_d / b_d - a_d * @core.Inverse::inv(b_d)).abs() < 1.0e-12)
}

///|
fn arith_complex_close(
  actual : @algebra.Complex,
  expected : @algebra.Complex,
) -> Bool {
  (actual.real - expected.real).abs() < 1.0e-6 &&
  (actual.imag - expected.imag).abs() < 1.0e-6
}

///|
test "Complex field samples and inverse" {
  let a = @algebra.Complex::new(1.0, 2.0)
  let b = @algebra.Complex::new(-3.0, 0.5)
  let c = @algebra.Complex::new(0.25, -1.5)
  let one = @algebra.Complex::one()

  assert_true(arith_complex_close(a + b, b + a))
  assert_true(arith_complex_close(a * b, b * a))
  assert_true(arith_complex_close(a + b + c, a + (b + c)))
  assert_true(arith_complex_close(a * b * c, a * (b * c)))
  assert_true(arith_complex_close(a * (b + c), a * b + a * c))
  assert_true(arith_complex_close(a * @algebra.Complex::inv(a), one))
  assert_true(
    arith_complex_close(
      @algebra.Complex::new(-3.0, 0.5) * @algebra.Complex::inv(b),
      one,
    ),
  )
}

///|
test "Double SpMV uses local arithmetic path" {
  let dense = [[2.0, 0.0], [1.0, -3.0]]
  let csr = @core.from_dense(dense, 0.0)
  let x = [4.0, -2.0]

  let y = @core.spmv(csr, x).unwrap()
  assert_eq(y, [8.0, 10.0])
}

///|
test "Complex SpMV uses existing Complex operations" {
  let zero = @algebra.Complex::new(0.0, 0.0)
  let dense : Array[Array[@algebra.Complex]] = [
    [@algebra.Complex::new(1.0, 1.0), zero],
    [zero, @algebra.Complex::new(0.0, 1.0)],
  ]
  let csr = @core.from_dense(dense, zero)
  let x : Array[@algebra.Complex] = [
    @algebra.Complex::new(1.0, 0.0),
    @algebra.Complex::new(2.0, 1.0),
  ]

  let y = @core.spmv(csr, x).unwrap()
  assert_eq(y.length(), 2)
  assert_true(arith_complex_close(y[0], @algebra.Complex::new(1.0, 1.0)))
  assert_true(arith_complex_close(y[1], @algebra.Complex::new(-1.0, 2.0)))
}

///|
test "SpGEMM behavior unchanged with local arithmetic layer" {
  let mat_a = [[1.0, 2.0], [0.0, 3.0]]
  let mat_b = [[4.0, 0.0], [5.0, 6.0]]

  let a = @core.from_dense(mat_a, 0.0)
  let b = @core.from_dense(mat_b, 0.0)
  let result = @ops.matmul(a, b).unwrap()
  let dense = @core.to_dense(result, 0.0)
  assert_eq(dense, [[14.0, 12.0], [15.0, 18.0]])
}
