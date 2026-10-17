//! Bit-exact LLVM floating constants. Values retain their encoding, including
//! signed zero and NaN payloads; decimal spellings are converted with integer
//! arithmetic and round-to-nearest-even.
use crate::llvm_ir::{Type, floating::canonical_x86_fp80_bits};
use num_bigint::BigUint;
use num_traits::{One, ToPrimitive, Zero};

#[derive(Clone, Copy)]
struct Format {
    exponent_bits: u32,
    precision: u32,
    explicit_integer_bit: bool,
}

impl Format {
    fn bits(self) -> u32 {
        1 + self.exponent_bits + self.precision - u32::from(!self.explicit_integer_bit)
    }

    fn field_bits(self) -> u32 {
        self.precision - u32::from(!self.explicit_integer_bit)
    }

    fn bias(self) -> i32 {
        (1 << (self.exponent_bits - 1)) - 1
    }

    fn max_exponent(self) -> u128 {
        (1 << self.exponent_bits) - 1
    }

    fn pack(self, negative: bool, exponent: u128, field: u128) -> u128 {
        (u128::from(negative) << (self.bits() - 1)) | (exponent << self.field_bits()) | field
    }

    fn infinity(self, negative: bool) -> u128 {
        let field = if self.explicit_integer_bit {
            1 << (self.precision - 1)
        } else {
            0
        };
        self.pack(negative, self.max_exponent(), field)
    }

    fn nan(self, negative: bool, payload: u128, signaling: bool) -> u128 {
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

const HALF: Format = Format {
    exponent_bits: 5,
    precision: 11,
    explicit_integer_bit: false,
};
const BFLOAT: Format = Format {
    exponent_bits: 8,
    precision: 8,
    explicit_integer_bit: false,
};
const SINGLE: Format = Format {
    exponent_bits: 8,
    precision: 24,
    explicit_integer_bit: false,
};
const DOUBLE: Format = Format {
    exponent_bits: 11,
    precision: 53,
    explicit_integer_bit: false,
};
const X87: Format = Format {
    exponent_bits: 15,
    precision: 64,
    explicit_integer_bit: true,
};
const QUAD: Format = Format {
    exponent_bits: 15,
    precision: 113,
    explicit_integer_bit: false,
};

fn format(ty: &Type) -> Option<Format> {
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

fn binary_ratio(
    mut numerator: BigUint,
    mut denominator: BigUint,
    shift: i32,
) -> (BigUint, BigUint) {
    if shift >= 0 {
        numerator <<= shift as usize;
    } else {
        denominator <<= (-shift) as usize;
    }
    (numerator, denominator)
}

fn round_ratio(numerator: &BigUint, denominator: &BigUint) -> (BigUint, bool) {
    let quotient = numerator / denominator;
    let remainder = numerator % denominator;
    let doubled = &remainder << 1;
    let round_up = doubled > *denominator
        || (doubled == *denominator && (&quotient & BigUint::one()) == BigUint::one());
    (
        if round_up { quotient + 1u8 } else { quotient },
        remainder.is_zero(),
    )
}

fn encode(
    fmt: Format,
    negative: bool,
    numerator: BigUint,
    denominator: BigUint,
) -> Option<(u128, bool)> {
    if numerator.is_zero() {
        return Some((fmt.pack(negative, 0, 0), true));
    }
    let mut exponent =
        i32::try_from(numerator.bits()).ok()? - i32::try_from(denominator.bits()).ok()?;
    let (a, b) = binary_ratio(numerator.clone(), denominator.clone(), -exponent);
    if a < b {
        exponent -= 1;
    }
    exponent = exponent.max(1 - fmt.bias());
    let (scaled_numerator, scaled_denominator) =
        binary_ratio(numerator, denominator, fmt.precision as i32 - 1 - exponent);
    let (mut significand, exact) = round_ratio(&scaled_numerator, &scaled_denominator);
    if significand.bits() > u64::from(fmt.precision) {
        significand >>= 1;
        exponent += 1;
    }
    if exponent > fmt.bias() {
        return None;
    }
    if significand.is_zero() {
        return None;
    }
    let normal = significand.bits() >= u64::from(fmt.precision);
    let biased = if normal {
        (exponent + fmt.bias()) as u128
    } else {
        0
    };
    let field = significand.to_u128()?;
    let field = if fmt.explicit_integer_bit {
        field
    } else {
        field & ((1u128 << (fmt.precision - 1)) - 1)
    };
    Some((fmt.pack(negative, biased, field), exact))
}

enum Value {
    Finite {
        negative: bool,
        numerator: BigUint,
        denominator: BigUint,
    },
    Infinity {
        negative: bool,
    },
    Nan {
        negative: bool,
        payload: u128,
        signaling: bool,
    },
}

fn decode(fmt: Format, bits: u128) -> Value {
    let negative = (bits >> (fmt.bits() - 1)) != 0;
    let exponent = (bits >> fmt.field_bits()) & fmt.max_exponent();
    let field = bits & ((1u128 << fmt.field_bits()) - 1);
    let fraction = field & ((1u128 << (fmt.precision - 1)) - 1);
    if exponent == fmt.max_exponent() {
        if fraction == 0 {
            return Value::Infinity { negative };
        }
        let quiet_bit = 1 << (fmt.precision - 2);
        return Value::Nan {
            negative,
            payload: fraction & (quiet_bit - 1),
            signaling: fraction & quiet_bit == 0,
        };
    }
    let significand = if fmt.explicit_integer_bit {
        field
    } else if exponent == 0 {
        fraction
    } else {
        fraction | (1 << (fmt.precision - 1))
    };
    let power = (exponent as i32).max(1) - fmt.bias() - (fmt.precision as i32 - 1);
    let (numerator, denominator) = binary_ratio(BigUint::from(significand), BigUint::one(), power);
    Value::Finite {
        negative,
        numerator,
        denominator,
    }
}

fn encode_value(fmt: Format, value: Value) -> Option<(u128, bool)> {
    match value {
        Value::Finite {
            negative,
            numerator,
            denominator,
        } => encode(fmt, negative, numerator, denominator),
        Value::Infinity { negative } => Some((fmt.infinity(negative), true)),
        Value::Nan {
            negative,
            payload,
            signaling,
        } => Some((fmt.nan(negative, payload, signaling), true)),
    }
}

fn convert(bits: u128, source: Format, target: Format) -> Option<(u128, bool)> {
    if source.bits() == target.bits()
        && source.precision == target.precision
        && source.exponent_bits == target.exponent_bits
    {
        return Some((bits, true));
    }
    let value = match decode(source, bits) {
        Value::Nan {
            negative,
            payload,
            signaling,
        } => {
            let shift = target.precision as i32 - source.precision as i32;
            let payload = if shift >= 0 {
                payload.checked_shl(shift as u32)?
            } else {
                payload >> (-shift as u32)
            };
            Value::Nan {
                negative,
                payload,
                signaling,
            }
        }
        value => value,
    };
    encode_value(target, value)
}

fn parse_value(text: &str) -> Option<Value> {
    let (negative, text) = match text.as_bytes().first() {
        Some(b'-') => (true, &text[1..]),
        Some(b'+') => (false, &text[1..]),
        _ => (false, text),
    };
    if text == "inf" {
        return Some(Value::Infinity { negative });
    }
    if text == "qnan" {
        return Some(Value::Nan {
            negative,
            payload: 0,
            signaling: false,
        });
    }
    for (prefix, signaling) in [("nan(0x", false), ("snan(0x", true)] {
        if let Some(hex) = text
            .strip_prefix(prefix)
            .and_then(|text| text.strip_suffix(')'))
        {
            return Some(Value::Nan {
                negative,
                payload: u128::from_str_radix(hex, 16).ok()?,
                signaling,
            });
        }
    }
    if let Some(hex) = text.strip_prefix("0x") {
        let (mantissa, exponent) = hex.split_once(['p', 'P'])?;
        let (integer, fraction) = mantissa.split_once('.')?;
        if integer.is_empty()
            || !integer.bytes().all(|byte| byte.is_ascii_hexdigit())
            || !fraction.bytes().all(|byte| byte.is_ascii_hexdigit())
        {
            return None;
        }
        let digits = format!("{integer}{fraction}");
        let numerator = BigUint::parse_bytes(digits.as_bytes(), 16)?;
        let power = exponent
            .parse::<i32>()
            .ok()?
            .checked_sub(i32::try_from(fraction.len()).ok()?.checked_mul(4)?)?;
        if power.unsigned_abs() > 100_000 {
            return None;
        }
        let (numerator, denominator) = binary_ratio(numerator, BigUint::one(), power);
        return Some(Value::Finite {
            negative,
            numerator,
            denominator,
        });
    }
    let (mantissa, exponent) = text
        .split_once(['e', 'E'])
        .map_or((text, "0"), |(a, b)| (a, b));
    let (integer, fraction) = mantissa.split_once('.')?;
    if integer.is_empty()
        || !integer.bytes().all(|byte| byte.is_ascii_digit())
        || !fraction.bytes().all(|byte| byte.is_ascii_digit())
    {
        return None;
    }
    let digits = format!("{integer}{fraction}");
    let numerator = BigUint::parse_bytes(digits.as_bytes(), 10)?;
    let power = exponent
        .parse::<i32>()
        .ok()?
        .checked_sub(i32::try_from(fraction.len()).ok()?)?;
    if power.unsigned_abs() > 100_000 {
        return None;
    }
    let (numerator, denominator) = if power >= 0 {
        (
            numerator * BigUint::from(10u8).pow(power as u32),
            BigUint::one(),
        )
    } else {
        (numerator, BigUint::from(10u8).pow((-power) as u32))
    };
    Some(Value::Finite {
        negative,
        numerator,
        denominator,
    })
}

fn parse_bits(text: &str, width: u32) -> Option<u128> {
    if text.is_empty() || !text.bytes().all(|byte| byte.is_ascii_hexdigit()) {
        return None;
    }
    let bits = u128::from_str_radix(text, 16).ok()?;
    (bits < (1u128.checked_shl(width).unwrap_or(0)) || width == 128).then_some(bits)
}

/// Parse a scalar floating literal into the exact encoding of its LLVM type.
pub fn parse_floating_bits(ty: &Type, text: &str) -> Option<u128> {
    if let Some(hex) = text.strip_prefix("0xK") {
        if *ty != Type::X86Fp80
            || hex.is_empty()
            || hex.len() > 20
            || !hex.bytes().all(|byte| byte.is_ascii_hexdigit())
        {
            return None;
        }
        // LLLexer::FP80HexToIntPair consumes up to four exponent/sign
        // hexits first, then up to sixteen significand hexits, without padding.
        let (high, low) = hex.split_at(hex.len().min(4));
        let high = parse_bits(high, 16)?;
        let low = if low.is_empty() {
            0
        } else {
            parse_bits(low, 64)?
        };
        return Some(canonical_x86_fp80_bits((high << 64) | low));
    }
    if let Some((hex, required)) = text
        .strip_prefix("0xL")
        .map(|hex| (hex, Type::Fp128))
        .or_else(|| text.strip_prefix("0xM").map(|hex| (hex, Type::PpcFp128)))
    {
        if *ty != required
            || hex.is_empty()
            || hex.len() > 32
            || !hex.bytes().all(|byte| byte.is_ascii_hexdigit())
        {
            return None;
        }
        // LLLexer::HexToIntPair fills the low word only when at least
        // sixteen hexits are present. Remaining hexits fill the high word.
        let (low, high) = if hex.len() >= 16 {
            hex.split_at(16)
        } else {
            ("", hex)
        };
        let low = if low.is_empty() {
            0
        } else {
            parse_bits(low, 64)?
        };
        let high = if high.is_empty() {
            0
        } else {
            parse_bits(high, 64)?
        };
        return Some(low | (high << 64));
    }
    if let Some(hex) = text.strip_prefix("0xH") {
        return (*ty == Type::Half).then(|| parse_bits(hex, 16)).flatten();
    }
    if let Some(hex) = text.strip_prefix("0xR") {
        return (*ty == Type::BFloat).then(|| parse_bits(hex, 16)).flatten();
    }
    if let Some(hex) = text.strip_prefix("f0x") {
        return (*ty == Type::Float).then(|| parse_bits(hex, 32)).flatten();
    }
    if text.starts_with("0x") && !text.contains(['p', 'P', '.']) {
        let double_bits = parse_bits(&text[2..], 64)?;
        let target = format(ty)?;
        if target.bits() > 64 {
            return None;
        }
        let (bits, exact) = convert(double_bits, DOUBLE, target)?;
        return exact.then_some(bits);
    }
    let value = parse_value(text)?;
    if *ty == Type::PpcFp128 {
        return encode_ppc(value);
    }
    encode_value(format(ty)?, value).map(|(bits, _)| bits)
}

fn encode_ppc(value: Value) -> Option<u128> {
    let (high, _) = encode_value(
        DOUBLE,
        match &value {
            Value::Finite {
                negative,
                numerator,
                denominator,
            } => Value::Finite {
                negative: *negative,
                numerator: numerator.clone(),
                denominator: denominator.clone(),
            },
            Value::Infinity { negative } => Value::Infinity {
                negative: *negative,
            },
            Value::Nan {
                negative,
                payload,
                signaling,
            } => Value::Nan {
                negative: *negative,
                payload: *payload,
                signaling: *signaling,
            },
        },
    )?;
    let Value::Finite {
        negative,
        numerator,
        denominator,
    } = value
    else {
        return Some(high);
    };
    let Value::Finite {
        numerator: high_numerator,
        denominator: high_denominator,
        ..
    } = decode(DOUBLE, high)
    else {
        return None;
    };
    let source = numerator * &high_denominator;
    let rounded = high_numerator * &denominator;
    let (residual_negative, residual_numerator) = if source == rounded {
        (false, BigUint::zero())
    } else if source > rounded {
        (negative, source - rounded)
    } else {
        (!negative, rounded - source)
    };
    let residual_denominator = denominator * high_denominator;
    let (low, _) = encode(
        DOUBLE,
        residual_negative,
        residual_numerator,
        residual_denominator,
    )?;
    Some(high | (low << 64))
}

/// Print the canonical LLVM spelling of a stored floating encoding.
pub fn format_floating_bits(ty: &Type, bits: u128) -> Option<String> {
    match ty {
        Type::X86Fp80 => return Some(format!("0xK{:020X}", canonical_x86_fp80_bits(bits))),
        Type::Fp128 | Type::PpcFp128 => {
            let prefix = if *ty == Type::Fp128 { 'L' } else { 'M' };
            return Some(format!(
                "0x{prefix}{:016X}{:016X}",
                bits as u64,
                (bits >> 64) as u64
            ));
        }
        _ => {}
    }
    let fmt = format(ty)?;
    let (double_bits, _) = convert(bits, fmt, DOUBLE)?;
    if matches!(decode(fmt, bits), Value::Finite { .. }) {
        let value = f64::from_bits(double_bits as u64);
        let scientific = format!("{value:.6e}");
        let (mantissa, exponent) = scientific.split_once('e')?;
        let exponent = exponent.parse::<i32>().ok()?;
        let decimal = format!("{mantissa}e{exponent:+03}");
        if encode_value(DOUBLE, parse_value(&decimal)?)?.0 == double_bits {
            return Some(decimal);
        }
    }
    Some(format!("0x{double_bits:016X}"))
}
