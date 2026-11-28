//! LLVM source-name and byte-string decoding; the printers' quoting is in `llvm_ir::names`.
use crate::llvm_ir::names::plain_name;

/// Decode one LLVM name after its `%` or `@` sigil. Block definitions may
/// also have an unquoted name beginning with a digit, such as `1st:`.
pub fn decode_name(text: &str, block_definition: bool) -> Option<String> {
    if text.starts_with('"') {
        return decode_llvm_string(text).filter(|name| !name.is_empty());
    }
    if plain_name(text)
        || text.bytes().all(|byte| byte.is_ascii_digit()) && !text.is_empty()
        || block_definition
            && !text.is_empty()
            && text.bytes().all(|byte| {
                byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'$' | b'-')
            })
    {
        Some(text.to_string())
    } else {
        None
    }
}

pub fn decode_llvm_string(text: &str) -> Option<String> {
    String::from_utf8(decode_llvm_bytes(text)?).ok()
}

pub fn decode_llvm_bytes(text: &str) -> Option<Vec<u8>> {
    if let Some(body) = text
        .strip_prefix('"')
        .and_then(|text| text.strip_suffix('"'))
    {
        if body.contains('"') {
            return None;
        }
        return Some(unescape_llvm_bytes(body.as_bytes()));
    }
    None
}

pub(crate) fn unescape_llvm_bytes(source: &[u8]) -> Vec<u8> {
    let mut bytes = Vec::new();
    let mut index = 0;
    while index < source.len() {
        if source[index] == b'\\' && source.get(index + 1) == Some(&b'\\') {
            bytes.push(b'\\');
            index += 2;
        } else if source[index] == b'\\'
            && source
                .get(index + 1..index + 3)
                .is_some_and(|hex| hex.iter().all(u8::is_ascii_hexdigit))
        {
            let hi = (source[index + 1] as char).to_digit(16).unwrap();
            let lo = (source[index + 2] as char).to_digit(16).unwrap();
            bytes.push(((hi << 4) | lo) as u8);
            index += 3;
        } else {
            bytes.push(source[index]);
            index += 1;
        }
    }
    bytes
}

/// Find the next literal quote. LLVM byte escapes are decoded separately.
pub fn quoted_name_end(text: &str) -> Option<usize> {
    if !text.starts_with('"') {
        return None;
    }
    let bytes = text.as_bytes();
    let mut index = 1;
    while index < bytes.len() {
        match bytes[index] {
            b'"' => return Some(index + 1),
            _ => index += 1,
        }
    }
    None
}
