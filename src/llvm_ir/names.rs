//! Byte-valued LLVM names, independent of source spelling.

/// A byte-valued debug name or a numeric assembly slot. Slots are formatting
/// information, not value identity; operand links always use ValueId handles.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum ValueName {
    Named(Vec<u8>),
    Number(u64),
}

impl ValueName {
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

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct MetadataName(Vec<u8>);

impl MetadataName {
    pub fn as_bytes(&self) -> &[u8] {
        &self.0
    }
    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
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

/// A named LLVM type (arbitrary bytes) or a numbered type namespace entry.
/// Quoted numeric names and unquoted numbers are distinct keys.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum TypeName {
    Named(Vec<u8>),
    Number(u32),
}

impl TypeName {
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
