///|
/// Local scalar arithmetic layer shared by the sparse matrix implementations.
///
/// The rc3 core already provides the operator traits `Add`, `Sub`, `Mul`, `Div`
/// and `Neg`; this file reuses them and only adds the scalar value/inverse
/// traits plus the sparse semiring/ring/field hierarchy that the core does not
/// define. Traits operate on scalar values only and carry no heap allocation,
/// trait object, closure or runtime certificate.

///|
pub(open) trait Zero {
  fn zero() -> Self
}

///|
pub(open) trait One {
  fn one() -> Self
}

///|
pub(open) trait Inverse {
  fn inv(Self) -> Self
}

///|
/// A scalar semiring: additive zero, multiplicative one, addition and
/// multiplication. Unsigned integer types implement this trait, not SparseRing.
pub(open) trait SparseSemiring: Add + Mul + Zero + One {}

///|
/// A scalar ring: a semiring with additive inverses (`Neg` and `Sub`).
pub(open) trait SparseRing: SparseSemiring + Sub + Neg {}

///|
/// A scalar field: a ring with multiplicative inverse and division.
/// Multiplication is expected to be commutative and every non-zero element is
/// expected to have an inverse; these laws are not checked by the compiler.
pub(open) trait SparseField: SparseRing + Inverse + Div {}

///|
pub impl Zero for Int16 with fn zero() -> Int16 {
  (0 : Int16)
}

///|
pub impl One for Int16 with fn one() -> Int16 {
  (1 : Int16)
}

///|
pub impl SparseSemiring for Int16

///|
pub impl SparseRing for Int16

///|
pub impl Zero for Int32 with fn zero() -> Int32 {
  0
}

///|
pub impl One for Int32 with fn one() -> Int32 {
  1
}

///|
pub impl SparseSemiring for Int32

///|
pub impl SparseRing for Int32

///|
pub impl Zero for Int64 with fn zero() -> Int64 {
  0L
}

///|
pub impl One for Int64 with fn one() -> Int64 {
  1L
}

///|
pub impl SparseSemiring for Int64

///|
pub impl SparseRing for Int64

///|
pub impl Zero for BigInt with fn zero() -> BigInt {
  BigInt::from_int(0)
}

///|
pub impl One for BigInt with fn one() -> BigInt {
  BigInt::from_int(1)
}

///|
pub impl SparseSemiring for BigInt

///|
pub impl SparseRing for BigInt

///|
pub impl Zero for UInt16 with fn zero() -> UInt16 {
  (0 : UInt16)
}

///|
pub impl One for UInt16 with fn one() -> UInt16 {
  (1 : UInt16)
}

///|
pub impl SparseSemiring for UInt16

///|
pub impl Zero for UInt32 with fn zero() -> UInt32 {
  0U
}

///|
pub impl One for UInt32 with fn one() -> UInt32 {
  1U
}

///|
pub impl SparseSemiring for UInt32

///|
pub impl Zero for UInt64 with fn zero() -> UInt64 {
  0UL
}

///|
pub impl One for UInt64 with fn one() -> UInt64 {
  1UL
}

///|
pub impl SparseSemiring for UInt64

///|
pub impl Zero for Double with fn zero() -> Double {
  0.0
}

///|
pub impl One for Double with fn one() -> Double {
  1.0
}

///|
pub impl Inverse for Double with fn inv(a) -> Double {
  guard a != 0.0 else { abort("Double::inv: division by zero") }
  1.0 / a
}

///|
pub impl SparseSemiring for Double

///|
pub impl SparseRing for Double

///|
pub impl SparseField for Double

///|
pub impl Zero for Float with fn zero() -> Float {
  0.0
}

///|
pub impl One for Float with fn one() -> Float {
  1.0
}

///|
pub impl Inverse for Float with fn inv(a) -> Float {
  guard a != 0.0 else { abort("Float::inv: division by zero") }
  1.0 / a
}

///|
pub impl SparseSemiring for Float

///|
pub impl SparseRing for Float

///|
pub impl SparseField for Float

///|
/// Scalar magnitude used by generic norm, threshold, and constructor tools.
///
/// The scalar types supported by the local arithmetic layer implement this
/// trait so generic tools can compare absolute magnitudes without requiring
/// external trait packages. A non-finite scalar normally maps to a non-finite
/// magnitude, which checked tools report as `NumericalBreakdown`.
pub(open) trait SparseMagnitude {
  fn magnitude(Self) -> Double
}

///|
pub impl SparseMagnitude for Int16 with fn magnitude(a) -> Double {
  a.to_double().abs()
}

///|
pub impl SparseMagnitude for Int32 with fn magnitude(a) -> Double {
  a.to_double().abs()
}

///|
pub impl SparseMagnitude for Int64 with fn magnitude(a) -> Double {
  a.to_double().abs()
}

///|
pub impl SparseMagnitude for BigInt with fn magnitude(a) -> Double {
  a.abs().to_double()
}

///|
pub impl SparseMagnitude for UInt16 with fn magnitude(a) -> Double {
  a.to_double().abs()
}

///|
pub impl SparseMagnitude for UInt32 with fn magnitude(a) -> Double {
  a.to_double().abs()
}

///|
pub impl SparseMagnitude for UInt64 with fn magnitude(a) -> Double {
  a.to_double().abs()
}

///|
pub impl SparseMagnitude for Double with fn magnitude(a) -> Double {
  a.abs()
}

///|
pub impl SparseMagnitude for Float with fn magnitude(a) -> Double {
  a.to_double().abs()
}
