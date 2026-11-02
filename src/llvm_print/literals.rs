//! Spelling of operand-free constants.
use crate::llvm_ir::Constant;
pub use crate::llvm_text::floating::{format_floating_bits, format_value_literal};

pub fn literal_spelling(constant: &Constant) -> Option<String> {
    match constant {
        Constant::Integer(value) => Some(value.to_string()),
        Constant::Floating(_) => None,
        Constant::Bool(true) => Some("true".into()),
        Constant::Bool(false) => Some("false".into()),
        Constant::Null => Some("null".into()),
        Constant::TokenNone => Some("none".into()),
        Constant::Undef => Some("undef".into()),
        Constant::Poison => Some("poison".into()),
        Constant::ZeroInitializer => Some("zeroinitializer".into()),
        Constant::Aggregate(_) => None,
        Constant::Splat(_) => None,
        Constant::ByteString(bytes) => {
            let mut spelling = String::from("c\"");
            for &byte in bytes {
                if (0x20..=0x7e).contains(&byte) && byte != b'"' && byte != b'\\' {
                    spelling.push(byte as char);
                } else {
                    use std::fmt::Write;
                    write!(spelling, "\\{byte:02X}").unwrap();
                }
            }
            spelling.push('"');
            Some(spelling)
        }
        Constant::GetElementPtr { .. } => None,
        Constant::Cast { .. } => None,
        Constant::Binary { .. } => None,
        Constant::Compare { .. } => None,
        Constant::VectorOperation { .. } => None,
        Constant::SymbolModifier { .. } | Constant::PtrAuth(_) => None,
        Constant::BlockAddress(_) => None,
    }
}
