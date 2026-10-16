//! LLVM name spelling shared by the editable parser and printer.

/// A byte-valued debug name or a numeric assembly slot. Slots are formatting
/// information, not value identity; operand links always use ValueId handles.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum ValueName {
    Named(Vec<u8>),
    Number(u64),
}

impl ValueName {
    pub fn parse_llvm(text: &str, block_definition: bool) -> Option<Self> {
        if text.starts_with('"') {
            return decode_llvm_bytes(text).map(Self::Named);
        }
        if !text.is_empty() && text.bytes().all(|byte| byte.is_ascii_digit()) {
            return text.parse().ok().map(Self::Number);
        }
        decode_name(text, block_definition).map(|name| Self::Named(name.into_bytes()))
    }

    pub fn as_bytes(&self) -> Option<&[u8]> {
        match self {
            Self::Named(bytes) => Some(bytes),
            Self::Number(_) => None,
        }
    }

    pub fn as_str(&self) -> Option<&str> {
        self.as_bytes()
            .and_then(|bytes| std::str::from_utf8(bytes).ok())
    }

    pub fn number(&self) -> Option<u64> {
        match self {
            Self::Number(number) => Some(*number),
            Self::Named(_) => None,
        }
    }
}

impl From<String> for ValueName {
    fn from(name: String) -> Self {
        Self::Named(name.into_bytes())
    }
}

impl From<&str> for ValueName {
    fn from(name: &str) -> Self {
        Self::Named(name.as_bytes().to_vec())
    }
}

impl std::fmt::Display for ValueName {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Number(number) => write!(f, "{number}"),
            Self::Named(bytes) => {
                if let Ok(name) = std::str::from_utf8(bytes)
                    && plain_name(name)
                {
                    f.write_str(name)
                } else {
                    f.write_str(&format_llvm_bytes(bytes))
                }
            }
        }
    }
}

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
        if source.iter().enumerate().any(|(index, &byte)| {
            !(byte.is_ascii_alphanumeric() && (index > 0 || !byte.is_ascii_digit())
                || matches!(byte, b'-' | b'$' | b'.' | b'_' | b'\\'))
        }) {
            return None;
        }
        let bytes = unescape_llvm_bytes(source);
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
        if body.contains('"') {
            return None;
        }
        return Some(unescape_llvm_bytes(body.as_bytes()));
    }
    None
}

fn unescape_llvm_bytes(source: &[u8]) -> Vec<u8> {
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

/// A named LLVM type (arbitrary bytes) or a numbered type namespace entry.
/// Quoted numeric names and unquoted numbers are distinct keys.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum TypeName {
    Named(Vec<u8>),
    Number(u32),
}

impl TypeName {
    pub fn parse_llvm(text: &str) -> Option<Self> {
        let name = match ValueName::parse_llvm(text, false)? {
            ValueName::Named(bytes) => Self::Named(bytes),
            ValueName::Number(number) => Self::Number(u32::try_from(number).ok()?),
        };
        name.is_valid().then_some(name)
    }
    pub fn is_valid(&self) -> bool {
        !matches!(self, Self::Named(bytes) if bytes.contains(&0))
    }
    pub fn as_bytes(&self) -> Option<&[u8]> {
        match self {
            Self::Named(bytes) => Some(bytes),
            Self::Number(_) => None,
        }
    }
    pub fn as_str(&self) -> Option<&str> {
        self.as_bytes()
            .and_then(|bytes| std::str::from_utf8(bytes).ok())
    }
    pub fn number(&self) -> Option<u32> {
        match self {
            Self::Number(number) => Some(*number),
            _ => None,
        }
    }
    pub fn from_value_name(name: ValueName) -> Option<Self> {
        let name = match name {
            ValueName::Named(bytes) => Self::Named(bytes),
            ValueName::Number(number) => Self::Number(u32::try_from(number).ok()?),
        };
        name.is_valid().then_some(name)
    }
}
impl From<String> for TypeName {
    fn from(name: String) -> Self {
        Self::Named(name.into_bytes())
    }
}
impl From<&str> for TypeName {
    fn from(name: &str) -> Self {
        Self::Named(name.as_bytes().to_vec())
    }
}
impl From<&String> for TypeName {
    fn from(name: &String) -> Self {
        Self::from(name.as_str())
    }
}
impl From<Vec<u8>> for TypeName {
    fn from(name: Vec<u8>) -> Self {
        Self::Named(name)
    }
}
impl From<&[u8]> for TypeName {
    fn from(name: &[u8]) -> Self {
        Self::Named(name.to_vec())
    }
}
impl From<&TypeName> for TypeName {
    fn from(name: &TypeName) -> Self {
        name.clone()
    }
}
impl PartialEq<str> for TypeName {
    fn eq(&self, text: &str) -> bool {
        self.as_bytes() == Some(text.as_bytes())
    }
}
impl PartialEq<&str> for TypeName {
    fn eq(&self, text: &&str) -> bool {
        self == *text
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

/// A comdat symbol name. It has bytes but no numbered-slot namespace.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct ComdatName(Vec<u8>);
impl ComdatName {
    pub fn as_bytes(&self) -> &[u8] {
        &self.0
    }
    pub fn as_str(&self) -> Option<&str> {
        std::str::from_utf8(&self.0).ok()
    }
    pub fn is_valid(&self) -> bool {
        !self.0.contains(&0)
    }
    pub fn parse_llvm(text: &str) -> Option<Self> {
        Self::from_value_name(ValueName::parse_llvm(text, false)?)
    }
    pub fn from_value_name(name: ValueName) -> Option<Self> {
        let ValueName::Named(bytes) = name else {
            return None;
        };
        let name = Self(bytes);
        name.is_valid().then_some(name)
    }
}
impl From<String> for ComdatName {
    fn from(name: String) -> Self {
        Self(name.into_bytes())
    }
}
impl From<&str> for ComdatName {
    fn from(name: &str) -> Self {
        Self(name.as_bytes().to_vec())
    }
}
impl From<&String> for ComdatName {
    fn from(name: &String) -> Self {
        Self::from(name.as_str())
    }
}
impl From<Vec<u8>> for ComdatName {
    fn from(name: Vec<u8>) -> Self {
        Self(name)
    }
}
impl From<&[u8]> for ComdatName {
    fn from(name: &[u8]) -> Self {
        Self(name.to_vec())
    }
}
impl From<&ComdatName> for ComdatName {
    fn from(name: &ComdatName) -> Self {
        name.clone()
    }
}
impl PartialEq<str> for ComdatName {
    fn eq(&self, text: &str) -> bool {
        self.as_bytes() == text.as_bytes()
    }
}
impl PartialEq<&str> for ComdatName {
    fn eq(&self, text: &&str) -> bool {
        self == *text
    }
}
impl std::fmt::Display for ComdatName {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        display_name_bytes(&self.0, f)
    }
}

fn display_name_bytes(bytes: &[u8], f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
    if let Ok(name) = std::str::from_utf8(bytes)
        && plain_name(name)
    {
        f.write_str(name)
    } else {
        f.write_str(&format_llvm_bytes(bytes))
    }
}
