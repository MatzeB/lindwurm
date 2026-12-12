//! The integers of constants and metadata: of any width, without an allocation where they fit a
//! word, as nearly all do.
use num_bigint::{BigInt, Sign};
use num_traits::{Signed, ToPrimitive};

/// Signed integer of arbitrary precision. Module builders apply LLVM type widths.
#[derive(Clone, PartialEq, Eq, Hash)]
pub struct IntegerValue(Repr);

#[derive(Clone, PartialEq, Eq, Hash)]
enum Repr {
    Small(i64),
    /// A number that does not fit [`Repr::Small`]: each number has one representation.
    Big(Box<BigInt>),
}

impl IntegerValue {
    /// Return the signed arbitrary-precision integer, without a width conversion.
    pub fn to_bigint(&self) -> BigInt {
        match &self.0 {
            Repr::Small(value) => BigInt::from(*value),
            Repr::Big(value) => BigInt::clone(value),
        }
    }

    /// Construct an arbitrary-precision integer; module builders apply type widths.
    pub fn from_bigint(value: &BigInt) -> Self {
        Self(match value.to_i64() {
            Some(value) => Repr::Small(value),
            None => Repr::Big(Box::new(value.clone())),
        })
    }

    pub fn is_zero(&self) -> bool {
        matches!(self.0, Repr::Small(0))
    }

    pub fn is_negative(&self) -> bool {
        match &self.0 {
            Repr::Small(value) => *value < 0,
            Repr::Big(value) => value.sign() == Sign::Minus,
        }
    }

    pub(crate) fn fits_bits(&self, bits: u32) -> bool {
        if bits == 0 {
            return false;
        }
        match &self.0 {
            // Two's complement for a negative number, no sign bit for another.
            Repr::Small(value) if *value < 0 => 65 - value.leading_ones() <= bits,
            Repr::Small(value) => 64 - value.leading_zeros() <= bits,
            Repr::Big(value) if value.is_negative() => {
                **value >= -(BigInt::from(1_u8) << (bits - 1))
            }
            Repr::Big(value) => value.bits() <= u64::from(bits),
        }
    }

    pub(crate) fn normalized_to_bits(&self, bits: u32) -> Option<Self> {
        match &self.0 {
            Repr::Small(_) if bits >= 64 => Some(self.clone()),
            Repr::Small(value) if bits > 0 => {
                let unused = 64 - bits;
                Some(Self(Repr::Small(value << unused >> unused)))
            }
            Repr::Small(_) => None,
            Repr::Big(value) => Self::normalize_bigint(BigInt::clone(value), bits).map(Self::from),
        }
    }

    pub(crate) fn normalize_bigint(value: BigInt, bits: u32) -> Option<BigInt> {
        if bits == 0 {
            return None;
        }
        // A value of fewer than `bits - 1` significant bits is its own representative: the
        // usual case, without the modulus.
        if value.bits() + 1 < u64::from(bits) {
            return Some(value);
        }
        let modulus = BigInt::from(1_u8) << bits;
        let mut wrapped = value % &modulus;
        if wrapped < BigInt::from(0_u8) {
            wrapped += &modulus;
        }
        if wrapped >= (&modulus >> 1) {
            wrapped -= &modulus;
        }
        Some(wrapped)
    }

    pub fn to_usize(&self) -> Option<usize> {
        ToPrimitive::to_usize(self)
    }
}

impl ToPrimitive for IntegerValue {
    fn to_i64(&self) -> Option<i64> {
        match &self.0 {
            Repr::Small(value) => Some(*value),
            Repr::Big(_) => None,
        }
    }
    fn to_u64(&self) -> Option<u64> {
        match &self.0 {
            Repr::Small(value) => value.to_u64(),
            Repr::Big(value) => value.to_u64(),
        }
    }
    fn to_i128(&self) -> Option<i128> {
        match &self.0 {
            Repr::Small(value) => Some(i128::from(*value)),
            Repr::Big(value) => value.to_i128(),
        }
    }
    fn to_u128(&self) -> Option<u128> {
        match &self.0 {
            Repr::Small(value) => value.to_u128(),
            Repr::Big(value) => value.to_u128(),
        }
    }
}

impl Ord for IntegerValue {
    fn cmp(&self, other: &Self) -> std::cmp::Ordering {
        match (&self.0, &other.0) {
            (Repr::Small(a), Repr::Small(b)) => a.cmp(b),
            (Repr::Big(a), Repr::Big(b)) => a.cmp(b),
            // A number past a word is below or above all that fit one, by its sign.
            (Repr::Small(_), Repr::Big(b)) => 0.cmp(&b.signum().to_i32().unwrap_or(0)),
            (Repr::Big(a), Repr::Small(_)) => a.signum().to_i32().unwrap_or(0).cmp(&0),
        }
    }
}

impl PartialOrd for IntegerValue {
    fn partial_cmp(&self, other: &Self) -> Option<std::cmp::Ordering> {
        Some(self.cmp(other))
    }
}

macro_rules! integer_value_from {
    ($($ty:ty),+ $(,)?) => {
        $(impl From<$ty> for IntegerValue {
            fn from(value: $ty) -> Self {
                Self(match i64::try_from(value) {
                    Ok(value) => Repr::Small(value),
                    Err(_) => Repr::Big(Box::new(BigInt::from(value))),
                })
            }
        })+
    };
}
integer_value_from!(
    i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize
);

impl From<BigInt> for IntegerValue {
    fn from(value: BigInt) -> Self {
        Self(match value.to_i64() {
            Some(value) => Repr::Small(value),
            None => Repr::Big(Box::new(value)),
        })
    }
}

impl From<&BigInt> for IntegerValue {
    fn from(value: &BigInt) -> Self {
        Self::from_bigint(value)
    }
}

impl std::fmt::Display for IntegerValue {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match &self.0 {
            Repr::Small(value) => std::fmt::Display::fmt(value, f),
            Repr::Big(value) => std::fmt::Display::fmt(value, f),
        }
    }
}

impl std::fmt::Debug for IntegerValue {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "IntegerValue({self})")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn samples() -> Vec<BigInt> {
        let mut samples = Vec::new();
        for bits in [0_u32, 1, 2, 7, 8, 31, 32, 62, 63, 64, 65, 127, 128, 200] {
            for delta in -2..=2 {
                let power = BigInt::from(1_u8) << bits;
                samples.push(&power + delta);
                samples.push(-power + delta);
            }
        }
        samples
    }

    #[test]
    fn the_inline_form_agrees_with_the_big_one() {
        for a in samples() {
            let value = IntegerValue::from(&a);
            assert_eq!(value, IntegerValue::from(a.clone()));
            assert_eq!(value.to_bigint(), a);
            assert_eq!(value.to_string(), a.to_string());
            assert_eq!(value.is_zero(), a == BigInt::from(0));
            assert_eq!(value.is_negative(), a < BigInt::from(0));
            assert_eq!(value.to_i64(), a.to_i64());
            assert_eq!(value.to_u64(), a.to_u64());
            assert_eq!(value.to_i128(), a.to_i128());
            assert_eq!(value.to_u128(), a.to_u128());
            assert_eq!(value.to_usize(), a.to_usize());
            assert_eq!(value.to_u16(), a.to_u16());
            for bits in [0, 1, 2, 8, 31, 32, 63, 64, 65, 128, 129] {
                assert_eq!(
                    value
                        .normalized_to_bits(bits)
                        .map(|value| value.to_bigint()),
                    IntegerValue::normalize_bigint(a.clone(), bits),
                    "{a} to {bits} bits"
                );
                let fits = bits > 0
                    && if a < BigInt::from(0) {
                        a >= -(BigInt::from(1) << (bits - 1))
                    } else {
                        a.bits() <= u64::from(bits)
                    };
                assert_eq!(value.fits_bits(bits), fits, "{a} in {bits} bits");
            }
            for b in samples() {
                assert_eq!(value.cmp(&IntegerValue::from(&b)), a.cmp(&b), "{a} and {b}");
            }
        }
    }
}
