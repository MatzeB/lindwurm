//! Source literals decoded into typed constants.
use crate::llvm_ir::{Constant, IntegerValue, IrError, Module, Type, ValueId};
pub use crate::llvm_text::floating::parse_floating_bits;
use num_bigint::{BigInt, BigUint};

/// Decode a decimal integer without accepting LLVM hexadecimal prefixes.
pub fn parse_decimal_integer(text: &str) -> Option<IntegerValue> {
    let digits = text.strip_prefix('-').unwrap_or(text);
    if digits.is_empty() || !digits.bytes().all(|byte| byte.is_ascii_digit()) {
        return None;
    }
    Some(IntegerValue::from(BigInt::parse_bytes(
        text.as_bytes(),
        10,
    )?))
}

pub fn parse_integer_literal(text: &str) -> Option<IntegerValue> {
    let (signed, hex) = if let Some(hex) = text.strip_prefix("s0x") {
        (true, hex)
    } else if let Some(hex) = text.strip_prefix("u0x") {
        (false, hex)
    } else {
        return parse_decimal_integer(text);
    };
    if hex.is_empty() || !hex.bytes().all(|byte| byte.is_ascii_hexdigit()) {
        return None;
    }
    let unsigned = BigUint::parse_bytes(hex.as_bytes(), 16)?;
    // LLLexer truncates the token to its active bits before applying signedness.
    // Leading zero digits do not add a sign bit: s0x080 is -128, s0x7f is -1.
    let active_bits = unsigned.bits();
    let mut value = BigInt::from(unsigned);
    if signed && active_bits != 0 {
        value -= BigInt::from(1_u8) << active_bits;
    }
    Some(IntegerValue::from_bigint(&value))
}

/// Decode an operand-free literal; expressions and symbols need a module reader.
pub fn parse_literal_constant(ty: &Type, text: &str) -> Option<Constant> {
    if text.starts_with("c\"") {
        let bytes = super::decode_llvm_bytes(&text[1..])?;
        let constant = Constant::ByteString(bytes);
        return constant.fits_type(ty).then_some(constant);
    }
    match (ty, text) {
        (_, "undef") => Some(Constant::Undef),
        (_, "poison") => Some(Constant::Poison),
        (Type::Integer(_) | Type::Byte(_), "zeroinitializer") => Some(Constant::Integer(0.into())),
        (Type::Pointer { .. } | Type::TypedPointer { .. }, "zeroinitializer") => {
            Some(Constant::Null)
        }
        (ty, "zeroinitializer") if ty.floating_bit_width().is_some() => Some(Constant::Floating(0)),
        (_, "zeroinitializer") => Constant::ZeroInitializer
            .fits_type(ty)
            .then_some(Constant::ZeroInitializer),
        (Type::Pointer { .. } | Type::TypedPointer { .. }, "null") => Some(Constant::Null),
        (Type::Token, "none") => Some(Constant::TokenNone),
        (Type::Integer(1), "true") => Some(Constant::Bool(true)),
        (Type::Integer(1), "false") => Some(Constant::Bool(false)),
        (Type::Integer(bits) | Type::Byte(bits), digits) => Some(Constant::Integer(
            parse_integer_literal(digits)?.normalized_to_bits(*bits)?,
        )),
        (ty, literal) if ty.floating_bit_width().is_some() => {
            Some(Constant::Floating(parse_floating_bits(ty, literal)?))
        }
        _ => None,
    }
}

/// Read and intern an operand-free source literal in a module.
pub fn add_literal_constant(module: &mut Module, ty: Type, text: &str) -> Result<ValueId, IrError> {
    let ty = module.prepare_type(ty)?;
    module.validate_type_structure(&ty)?;
    let constant = parse_literal_constant(&ty, text).ok_or(IrError::InvalidConstant)?;
    module.add_constant_value(ty, constant)
}
