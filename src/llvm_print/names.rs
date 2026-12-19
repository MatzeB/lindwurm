//! LLVM name formatting and diagnostic Display implementations.
use crate::llvm_ir::names::plain_name;
pub use crate::llvm_ir::names::{format_llvm_bytes, format_llvm_string, format_name};
use crate::llvm_ir::{ComdatName, MetadataName, TypeName, ValueName};

impl std::fmt::Display for ValueName {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Number(number) => write!(f, "{number}"),
            Self::Named(bytes) => {
                if plain_name(bytes)
                    && let Ok(name) = std::str::from_utf8(bytes)
                {
                    f.write_str(name)
                } else {
                    f.write_str(&format_llvm_bytes(bytes))
                }
            }
        }
    }
}

impl std::fmt::Display for MetadataName {
    fn fmt(&self, out: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        AttachmentName(self.as_bytes()).fmt(out)
    }
}

pub(super) struct AttachmentName<'a>(pub &'a [u8]);
impl std::fmt::Display for AttachmentName<'_> {
    fn fmt(&self, out: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        for (index, &byte) in self.0.iter().enumerate() {
            if byte.is_ascii_alphanumeric() && (index > 0 || !byte.is_ascii_digit())
                || matches!(byte, b'-' | b'$' | b'.' | b'_')
            {
                write!(out, "{}", byte as char)?;
            } else {
                write!(out, "\\{byte:02X}")?;
            }
        }
        Ok(())
    }
}

impl std::fmt::Display for TypeName {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Number(number) => write!(f, "{number}"),
            Self::Named(bytes) => display_name_bytes(bytes, f),
        }
    }
}

impl std::fmt::Display for ComdatName {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        display_name_bytes(self.as_bytes(), f)
    }
}

fn display_name_bytes(bytes: &[u8], f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
    if plain_name(bytes)
        && let Ok(name) = std::str::from_utf8(bytes)
    {
        f.write_str(name)
    } else {
        f.write_str(&format_llvm_bytes(bytes))
    }
}
