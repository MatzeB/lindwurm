//! Decode assembly names into byte-valued IR names.
use crate::bytes::ByteStrExt;
use crate::llvm_ir::{ComdatName, MetadataName, TypeName, ValueName};
use crate::llvm_text::names::unescape_llvm_bytes;
pub use crate::llvm_text::names::{decode_llvm_bytes, decode_name, quoted_name_end};

pub fn parse_value_name(text: impl AsRef<[u8]>, block_definition: bool) -> Option<ValueName> {
    let text = text.as_ref();
    if text.starts_with(b"\"") {
        return decode_llvm_bytes(text).map(ValueName::Named);
    }
    if !text.is_empty() && text.iter().all(|byte| byte.is_ascii_digit()) {
        return text.parse_ascii().ok().map(ValueName::Number);
    }
    decode_name(text, block_definition).map(ValueName::Named)
}

pub fn parse_metadata_name(text: impl AsRef<[u8]>) -> Option<MetadataName> {
    let text = text.as_ref();
    let source = text;
    if source.iter().enumerate().any(|(index, &byte)| {
        !(byte.is_ascii_alphanumeric() && (index > 0 || !byte.is_ascii_digit())
            || matches!(byte, b'-' | b'$' | b'.' | b'_' | b'\\'))
    }) {
        return None;
    }
    let bytes = unescape_llvm_bytes(source);
    (!bytes.is_empty()).then_some(MetadataName::from(bytes))
}

pub fn parse_type_name(text: impl AsRef<[u8]>) -> Option<TypeName> {
    let text = text.as_ref();
    let name = match parse_value_name(text, false)? {
        ValueName::Named(bytes) => TypeName::Named(bytes),
        ValueName::Number(number) => TypeName::Number(u32::try_from(number).ok()?),
    };
    name.is_valid().then_some(name)
}

pub fn parse_comdat_name(text: impl AsRef<[u8]>) -> Option<ComdatName> {
    let text = text.as_ref();
    ComdatName::from_value_name(parse_value_name(text, false)?)
}
