use super::{ParseError, error, sigil_name, split_top_level};
use crate::llvm_ir::syntax::Constant;
use crate::llvm_ir::{Opcode, Type, parse_type};

/// Parse a constant against an expected LLVM type. Numeric spellings are kept
/// exactly, including integer widths beyond Rust's native integer types.
pub fn parse_constant(ty: &Type, text: &str) -> Result<Constant, ParseError> {
    let text = text.trim();
    if text.is_empty() {
        return Err(error(1, "expected constant"));
    }
    match text {
        "zeroinitializer" => return Ok(Constant::Zero(ty.clone())),
        "undef" => return Ok(Constant::Undef(ty.clone())),
        "poison" => return Ok(Constant::Poison(ty.clone())),
        "null" if matches!(ty, Type::Pointer { .. } | Type::TypedPointer { .. }) => {
            return Ok(Constant::Null(ty.clone()));
        }
        "true" | "false" if *ty == Type::Integer(1) => {
            return Ok(Constant::Integer {
                ty: ty.clone(),
                value: (text == "true").to_string(),
            });
        }
        _ => {}
    }
    if matches!(ty, Type::Integer(_) | Type::Byte(_)) && integer_spelling(text) {
        return Ok(Constant::Integer {
            ty: ty.clone(),
            value: text.to_string(),
        });
    }
    if matches!(
        ty,
        Type::Half
            | Type::BFloat
            | Type::Float
            | Type::Double
            | Type::X86Fp80
            | Type::Fp128
            | Type::PpcFp128
    ) && floating_spelling(text)
    {
        return Ok(Constant::Floating {
            ty: ty.clone(),
            bits_or_literal: text.to_string(),
        });
    }
    if text.starts_with('@') {
        let (name, end) = sigil_name(text, 0).ok_or_else(|| error(1, "invalid symbol name"))?;
        if end == text.len() {
            return Ok(Constant::Symbol {
                ty: ty.clone(),
                name,
            });
        }
    }
    for (prefix, make) in [("dso_local_equivalent ", 0), ("no_cfi ", 1)] {
        if let Some(symbol) = text.strip_prefix(prefix)
            && let Some((name, end)) = sigil_name(symbol, 0)
            && end == symbol.len()
        {
            return Ok(if make == 0 {
                Constant::DsoLocalEquivalent {
                    ty: ty.clone(),
                    name,
                }
            } else {
                Constant::NoCfi {
                    ty: ty.clone(),
                    name,
                }
            });
        }
    }
    if let Some(operands) = text
        .strip_prefix("ptrauth (")
        .and_then(|s| s.strip_suffix(')'))
    {
        return Ok(Constant::PtrAuth {
            ty: ty.clone(),
            operands: operands.to_string(),
        });
    }
    if text.starts_with("c\"") && text.ends_with('"') {
        return Ok(Constant::ByteString {
            ty: ty.clone(),
            spelling: text.to_string(),
        });
    }
    if let Some(inner) = text
        .strip_prefix("splat (")
        .and_then(|s| s.strip_suffix(')'))
    {
        let (element_type, length) = parse_type(inner).map_err(|e| error(1, e.to_string()))?;
        let element = parse_constant(&element_type, &inner[length..])?;
        return Ok(Constant::Splat {
            ty: ty.clone(),
            element: Box::new(element),
        });
    }
    if let Some(inner) = text
        .strip_prefix("blockaddress(")
        .and_then(|s| s.strip_suffix(')'))
    {
        let fields = split_top_level(inner, ',');
        if fields.len() == 2 {
            let function = fields[0].trim();
            let block = fields[1].trim();
            if function.starts_with('@') && block.starts_with('%') {
                return Ok(Constant::BlockAddress {
                    ty: ty.clone(),
                    function: function[1..].into(),
                    block: block[1..].into(),
                });
            }
        }
    }
    if let Some(inner) = text.strip_prefix("<{").and_then(|s| s.strip_suffix("}>")) {
        return aggregate(ty, inner);
    }
    if let Some(inner) = text.strip_prefix('[').and_then(|s| s.strip_suffix(']')) {
        return aggregate(ty, inner);
    }
    if let Some(inner) = text.strip_prefix('{').and_then(|s| s.strip_suffix('}')) {
        return aggregate(ty, inner);
    }
    if let Some(inner) = text.strip_prefix('<').and_then(|s| s.strip_suffix('>')) {
        return aggregate(ty, inner);
    }
    if let Some(spelling) = text.split_whitespace().next()
        && matches!(
            Opcode::from(spelling),
            Opcode::GetElementPtr
                | Opcode::PtrToInt
                | Opcode::IntToPtr
                | Opcode::BitCast
                | Opcode::AddrSpaceCast
                | Opcode::Trunc
                | Opcode::ZExt
                | Opcode::SExt
                | Opcode::FPTrunc
                | Opcode::FPExt
                | Opcode::FPToUI
                | Opcode::FPToSI
                | Opcode::UIToFP
                | Opcode::SIToFP
                | Opcode::Add
                | Opcode::Sub
                | Opcode::Mul
                | Opcode::Xor
                | Opcode::And
                | Opcode::Or
                | Opcode::Shl
                | Opcode::LShr
                | Opcode::AShr
                | Opcode::ExtractElement
                | Opcode::InsertElement
                | Opcode::ShuffleVector
                | Opcode::PtrAdd
        )
    {
        return Ok(Constant::Expression {
            ty: ty.clone(),
            opcode: Opcode::from(spelling),
            text: text.to_string(),
        });
    }
    Err(error(1, format!("invalid constant {text:?} for {ty}")))
}

fn aggregate(ty: &Type, contents: &str) -> Result<Constant, ParseError> {
    let mut elements = Vec::new();
    for field in split_top_level(contents, ',') {
        let field = field.trim();
        if field.is_empty() {
            continue;
        }
        let (element_type, length) = parse_type(field).map_err(|e| error(1, e.to_string()))?;
        let element = parse_constant(&element_type, &field[length..])?;
        elements.push(element);
    }
    match ty {
        Type::Array { count, element } | Type::Vector { count, element, .. } => {
            if usize::try_from(*count).ok() != Some(elements.len()) {
                return Err(error(1, "aggregate element count does not match type"));
            }
            if elements
                .iter()
                .any(|value| constant_type(value) != element.as_ref())
            {
                return Err(error(1, "aggregate element type does not match"));
            }
        }
        Type::Struct { fields, packed: _ } => {
            if fields.len() != elements.len() {
                return Err(error(1, "struct field count does not match type"));
            }
            if fields
                .iter()
                .zip(&elements)
                .any(|(field, value)| field != constant_type(value))
            {
                return Err(error(1, "struct field type does not match"));
            }
        }
        Type::Named(_) => {}
        _ => return Err(error(1, "aggregate constant requires aggregate type")),
    }
    Ok(Constant::Aggregate {
        ty: ty.clone(),
        elements,
    })
}

pub fn constant_type(value: &Constant) -> &Type {
    match value {
        Constant::Integer { ty, .. }
        | Constant::Floating { ty, .. }
        | Constant::Aggregate { ty, .. }
        | Constant::Symbol { ty, .. }
        | Constant::Expression { ty, .. }
        | Constant::ByteString { ty, .. }
        | Constant::Splat { ty, .. }
        | Constant::BlockAddress { ty, .. }
        | Constant::DsoLocalEquivalent { ty, .. }
        | Constant::NoCfi { ty, .. }
        | Constant::PtrAuth { ty, .. }
        | Constant::Other { ty, .. }
        | Constant::Null(ty)
        | Constant::Undef(ty)
        | Constant::Poison(ty)
        | Constant::Zero(ty) => ty,
    }
}

fn integer_spelling(text: &str) -> bool {
    let unsigned = text.strip_prefix('-').unwrap_or(text);
    if let Some(hex) = unsigned
        .strip_prefix("u0x")
        .or_else(|| unsigned.strip_prefix("s0x"))
    {
        return !hex.is_empty() && hex.bytes().all(|b| b.is_ascii_hexdigit());
    }
    !unsigned.is_empty() && unsigned.bytes().all(|b| b.is_ascii_digit())
}

fn floating_spelling(text: &str) -> bool {
    if text.starts_with("0x") || text.starts_with("f0x") {
        return text.len() > 2;
    }
    if matches!(
        text,
        "+inf" | "-inf" | "+qnan" | "-qnan" | "+snan" | "-snan"
    ) {
        return true;
    }
    if text.contains("nan(") {
        return text.ends_with(')');
    }
    text.parse::<f64>().is_ok()
}
