//! LLVM name spelling shared by the editable parser and printer.

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct MetadataName(Vec<u8>);

impl MetadataName {
    pub fn as_bytes(&self) -> &[u8] {
        &self.0
    }
    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
    }

    pub fn parse_llvm(text: &str) -> Option<Self> {
        let source = text.as_bytes();
        let mut bytes = Vec::new();
        let mut index = 0;
        while index < source.len() {
            let byte = source[index];
            if byte == b'\\' {
                let hex = source.get(index + 1..index + 3)?;
                bytes.push(u8::from_str_radix(std::str::from_utf8(hex).ok()?, 16).ok()?);
                index += 3;
            } else {
                if !(byte.is_ascii_alphanumeric() && (index > 0 || !byte.is_ascii_digit())
                    || matches!(byte, b'-' | b'$' | b'.' | b'_'))
                {
                    return None;
                }
                bytes.push(byte);
                index += 1;
            }
        }
        (!bytes.is_empty()).then_some(Self(bytes))
    }
}

impl From<Vec<u8>> for MetadataName {
    fn from(bytes: Vec<u8>) -> Self {
        Self(bytes)
    }
}
impl From<String> for MetadataName {
    fn from(name: String) -> Self {
        Self(name.into_bytes())
    }
}
impl From<&str> for MetadataName {
    fn from(name: &str) -> Self {
        Self(name.as_bytes().to_vec())
    }
}

impl std::fmt::Display for MetadataName {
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

fn plain_name(name: &str) -> bool {
    let mut bytes = name.bytes();
    let Some(first) = bytes.next() else {
        return false;
    };
    (first.is_ascii_alphabetic() || matches!(first, b'_' | b'.' | b'$' | b'-'))
        && bytes
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'$' | b'-'))
}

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
        let mut bytes = Vec::new();
        let source = body.as_bytes();
        let mut index = 0;
        while index < source.len() {
            if source[index] == b'\\' {
                let hex = source.get(index + 1..index + 3)?;
                let digit = std::str::from_utf8(hex).ok()?;
                bytes.push(u8::from_str_radix(digit, 16).ok()?);
                index += 3;
            } else {
                if source[index] == b'"' {
                    return None;
                }
                bytes.push(source[index]);
                index += 1;
            }
        }
        return Some(bytes);
    }
    None
}

/// Find the end of a quoted name, including the quote. LLVM escapes use two
/// hexadecimal digits after a backslash.
pub fn quoted_name_end(text: &str) -> Option<usize> {
    if !text.starts_with('"') {
        return None;
    }
    let bytes = text.as_bytes();
    let mut index = 1;
    while index < bytes.len() {
        match bytes[index] {
            b'"' => return Some(index + 1),
            b'\\' => {
                let hex = bytes.get(index + 1..index + 3)?;
                if !hex.iter().all(u8::is_ascii_hexdigit) {
                    return None;
                }
                index += 3;
            }
            _ => index += 1,
        }
    }
    None
}

pub fn format_name(name: &str) -> String {
    if plain_name(name) || !name.is_empty() && name.bytes().all(|byte| byte.is_ascii_digit()) {
        return name.to_string();
    }
    format_llvm_string(name)
}

pub fn format_llvm_string(value: &str) -> String {
    format_llvm_bytes(value.as_bytes())
}

pub fn format_llvm_bytes(value: &[u8]) -> String {
    let mut output = String::from("\"");
    for &byte in value {
        if (0x20..0x7f).contains(&byte) && byte != b'"' && byte != b'\\' {
            output.push(byte as char);
        } else {
            use std::fmt::Write;
            write!(output, "\\{byte:02X}").unwrap();
        }
    }
    output.push('"');
    output
}
