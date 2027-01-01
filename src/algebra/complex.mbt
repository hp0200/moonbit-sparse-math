///|
/// A double-precision complex number.
#derive(Eq, Debug)
pub(all) struct Complex {
  real : Double
  imag : Double
}

///|
pub extend Complex with Eq::{equal, not_equal}

///|
pub extend Complex with Debug::{to_repr}

///|
pub extend Complex with Add::{add}

///|
pub extend Complex with Sub::{sub}

///|
pub extend Complex with Neg::{neg}

///|
pub extend Complex with Mul::{mul}

///|
pub extend Complex with Div::{div}

///|
pub extend Complex with @core.Inverse::{inv}

///|
pub extend Complex with @core.Zero::{zero}

///|
pub extend Complex with @core.One::{one}

///|
pub fn Complex::new(real : Double, imag : Double) -> Complex {
  Complex::{ real, imag, }
}

///|
pub impl Add for Complex with fn add(self, other) -> Complex {
  Complex::new(self.real + other.real, self.imag + other.imag)
}

///|
pub impl Sub for Complex with fn sub(self, other) -> Complex {
  Complex::new(self.real - other.real, self.imag - other.imag)
}

///|
pub impl Neg for Complex with fn neg(self) -> Complex {
  Complex::new(-self.real, -self.imag)
}

///|
pub impl Mul for Complex with fn mul(self, other) -> Complex {
  Complex::new(
    self.real * other.real - self.imag * other.imag,
    self.real * other.imag + self.imag * other.real,
  )
}

///|
pub impl Div for Complex with fn div(self, other) -> Complex {
  let denominator = other.real * other.real + other.imag * other.imag
  let inverse = @core.Inverse::inv(denominator)
  Complex::new(
    (self.real * other.real + self.imag * other.imag) * inverse,
    (self.imag * other.real - self.real * other.imag) * inverse,
  )
}

///|
pub impl @core.Inverse for Complex with fn inv(self) -> Complex {
  let denominator = self.real * self.real + self.imag * self.imag
  let inverse = @core.Inverse::inv(denominator)
  Complex::new(self.real * inverse, -self.imag * inverse)
}

///|
pub impl @core.Zero for Complex with fn zero() -> Complex {
  Complex::new(0.0, 0.0)
}

///|
pub impl @core.One for Complex with fn one() -> Complex {
  Complex::new(1.0, 0.0)
}

///|
pub impl @core.SparseSemiring for Complex

///|
pub impl @core.SparseRing for Complex

///|
pub impl @core.SparseField for Complex

///|
pub impl @core.SparseMagnitude for Complex with fn magnitude(self) -> Double {
  (self.real * self.real + self.imag * self.imag).sqrt()
}
