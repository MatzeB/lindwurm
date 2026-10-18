//! Native binary floating formats and exact encodings, independent of spelling.
use super::Type;
use num_bigint::{BigInt, Sign};
use num_traits::{ToPrimitive, Zero};

#[derive(Clone, Copy)]
pub(crate) struct BinaryFormat {
    pub(crate) exponent_bits: u32,
    pub(crate) precision: u32,
    pub(crate) explicit_integer_bit: bool,
}

impl BinaryFormat {
    pub(crate) fn bits(self) -> u32 {
        1 + self.exponent_bits + self.precision - u32::from(!self.explicit_integer_bit)
    }

    pub(crate) fn field_bits(self) -> u32 {
        self.precision - u32::from(!self.explicit_integer_bit)
    }

    pub(crate) fn bias(self) -> i32 {
        (1 << (self.exponent_bits - 1)) - 1
    }

    pub(crate) fn max_exponent(self) -> u128 {
        (1 << self.exponent_bits) - 1
    }

    pub(crate) fn pack(self, negative: bool, exponent: u128, field: u128) -> u128 {
        (u128::from(negative) << (self.bits() - 1)) | (exponent << self.field_bits()) | field
    }

    pub(crate) fn infinity(self, negative: bool) -> u128 {
        let field = if self.explicit_integer_bit {
            1 << (self.precision - 1)
        } else {
            0
        };
        self.pack(negative, self.max_exponent(), field)
    }

    pub(crate) fn nan(self, negative: bool, payload: u128, signaling: bool) -> u128 {
        let quiet_bit = 1 << (self.precision - 2);
        let mut field = payload & (quiet_bit - 1);
        if signaling {
            if field == 0 {
                field = quiet_bit >> 1;
            }
        } else {
            field |= quiet_bit;
        }
        if self.explicit_integer_bit {
            field |= 1 << (self.precision - 1);
        }
        self.pack(negative, self.max_exponent(), field)
    }
}

const HALF: BinaryFormat = BinaryFormat {
    exponent_bits: 5,
    precision: 11,
    explicit_integer_bit: false,
};
const BFLOAT: BinaryFormat = BinaryFormat {
    exponent_bits: 8,
    precision: 8,
    explicit_integer_bit: false,
};
const SINGLE: BinaryFormat = BinaryFormat {
    exponent_bits: 8,
    precision: 24,
    explicit_integer_bit: false,
};
pub(crate) const DOUBLE: BinaryFormat = BinaryFormat {
    exponent_bits: 11,
    precision: 53,
    explicit_integer_bit: false,
};
const X87: BinaryFormat = BinaryFormat {
    exponent_bits: 15,
    precision: 64,
    explicit_integer_bit: true,
};
const QUAD: BinaryFormat = BinaryFormat {
    exponent_bits: 15,
    precision: 113,
    explicit_integer_bit: false,
};

pub(crate) fn binary_format(ty: &Type) -> Option<BinaryFormat> {
    match ty {
        Type::Half => Some(HALF),
        Type::BFloat => Some(BFLOAT),
        Type::Float => Some(SINGLE),
        Type::Double => Some(DOUBLE),
        Type::X86Fp80 => Some(X87),
        Type::Fp128 => Some(QUAD),
        _ => None,
    }
}

/// Match APFloat's x87 import/export: unnormals become NaNs with their sign
/// and significand preserved; pseudo-denormals use the equivalent exponent 1.
pub(crate) fn canonical_x86_fp80_bits(bits: u128) -> u128 {
    let exponent = (bits >> 64) & 0x7fff;
    let integer_bit = bits & (1_u128 << 63) != 0;
    if exponent == 0 && integer_bit {
        bits | (1_u128 << 64)
    } else if exponent != 0 && !integer_bit {
        (bits & !((0x7fff_u128) << 64)) | (0x7fff_u128 << 64)
    } else {
        bits
    }
}

/// Encode a mathematical integer only when it is exactly representable and
/// finite. No host float or textual conversion is involved. Integer zero is
/// positive zero; nonzero integers never need subnormal encodings.
pub(crate) fn exact_integer_bits(ty: &Type, value: &BigInt) -> Option<u128> {
    let format = binary_format(ty)?;
    if value.is_zero() {
        return Some(0);
    }
    let magnitude = value.magnitude();
    let width = magnitude.bits();
    let exponent = width - 1;
    let maximum_exponent = format.max_exponent() - 1 - format.bias() as u128;
    if u128::from(exponent) > maximum_exponent {
        return None;
    }
    let precision = u64::from(format.precision);
    let discarded = width.saturating_sub(precision);
    if magnitude.trailing_zeros()? < discarded {
        return None;
    }
    let significand = if width >= precision {
        magnitude >> (width - precision) as usize
    } else {
        magnitude << (precision - width) as usize
    }
    .to_u128()?;
    let field = if format.explicit_integer_bit {
        significand
    } else {
        significand & ((1_u128 << (format.precision - 1)) - 1)
    };
    Some(format.pack(
        value.sign() == Sign::Minus,
        u128::from(exponent) + format.bias() as u128,
        field,
    ))
}
