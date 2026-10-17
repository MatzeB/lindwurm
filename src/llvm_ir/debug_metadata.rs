//! Bounded specialized metadata tags, symbols and per-kind field contracts.
use super::{IrError, MetadataValue};
use num_traits::ToPrimitive;
use std::collections::HashSet;

macro_rules! debug_tags {
    ($name:ident { $($variant:ident => $keyword:literal,)* }) => {
        #[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
        pub enum $name { $($variant,)* }
        impl $name {
            pub const ALL: &'static [Self] = &[$(Self::$variant,)*];
            pub fn from_keyword(keyword: &str) -> Option<Self> {
                match keyword { $($keyword => Some(Self::$variant),)* _ => None }
            }
            pub fn as_str(self) -> &'static str {
                match self { $(Self::$variant => $keyword,)* }
            }
        }
        impl std::fmt::Display for $name {
            fn fmt(&self, out: &mut std::fmt::Formatter<'_>) -> std::fmt::Result { out.write_str(self.as_str()) }
        }
    };
}

/// Numeric symbol domains are distinct even when their encodings coincide.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum DebugSymbolKind {
    Integer,
    Tag,
    Encoding,
    Language,
    CallingConvention,
    Virtuality,
    Macro,
    Operation,
    Flag,
    SubprogramFlag,
    Checksum,
    Emission,
    NameTable,
}

macro_rules! debug_symbols {
    ($($variant:ident => ($keyword:literal, $kind:ident, $number:expr),)*) => {
        #[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
        pub enum DebugSymbol { $($variant,)* Integer(u64) }
        impl DebugSymbol {
            /// Named spellings from the pinned LLVM definitions; integer words
            /// are represented separately and have no keyword.
            pub const ALL: &'static [Self] = &[$(Self::$variant,)*];
            pub fn from_keyword(keyword: &str) -> Option<Self> {
                match keyword { $($keyword => Some(Self::$variant),)* _ => None }
            }
            pub fn as_str(self) -> Option<&'static str> {
                match self { $(Self::$variant => Some($keyword),)* Self::Integer(_) => None }
            }
            pub fn kind(self) -> DebugSymbolKind {
                match self { $(Self::$variant => DebugSymbolKind::$kind,)* Self::Integer(_) => DebugSymbolKind::Integer }
            }
            pub fn value(self) -> u64 {
                match self { $(Self::$variant => $number,)* Self::Integer(value) => value }
            }
        }
        impl std::fmt::Display for DebugSymbol {
            fn fmt(&self, out: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                match self.as_str() { Some(keyword) => out.write_str(keyword), None => write!(out, "{}",self.value()) }
            }
        }
    };
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DebugNodeForm {
    Named,
    Expression,
    ArgumentList,
    Empty,
}

/// Field categories and their numeric bounds, independent of assembly spelling.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DebugFieldType {
    Integer,
    Unsigned(u64),
    Signed {
        min: i64,
        max: i64,
    },
    Boolean,
    String {
        allow_empty: bool,
    },
    Metadata {
        allow_null: bool,
    },
    MetadataList,
    SignedOrMetadata {
        min: i64,
        max: i64,
        allow_null: bool,
    },
    Symbols {
        kind: DebugSymbolKind,
        max: u64,
        combination: bool,
        numeric: bool,
    },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct DebugFieldSchema {
    pub field: DebugField,
    pub required: bool,
    pub value_type: DebugFieldType,
}

mod generated;
pub use generated::{DebugField, DebugNodeKind, DebugSymbol};

impl DebugFieldType {
    pub fn accepts(self, value: &MetadataValue) -> bool {
        let unsigned = |max| matches!(value, MetadataValue::Integer(integer) if integer.as_bigint().to_u64().is_some_and(|v|v<=max));
        let signed = |min, max| matches!(value, MetadataValue::Integer(integer) if integer.as_bigint().to_i64().is_some_and(|v|min<=v && v<=max));
        let metadata = |allow_null| {
            matches!(
                value,
                MetadataValue::Node(_)
                    | MetadataValue::String(_)
                    | MetadataValue::TypedValue { .. }
            ) || allow_null && matches!(value, MetadataValue::Null)
        };
        match self {
            Self::Integer => matches!(value, MetadataValue::Integer(_)),
            Self::Unsigned(max) => unsigned(max),
            Self::Signed { min, max } => signed(min, max),
            Self::Boolean => matches!(value, MetadataValue::Boolean(_)),
            Self::String { allow_empty } => {
                matches!(value,MetadataValue::FieldString(bytes) if allow_empty || !bytes.is_empty())
            }
            Self::Metadata { allow_null } => metadata(allow_null),
            Self::MetadataList => matches!(value, MetadataValue::Node(_)),
            Self::SignedOrMetadata {
                min,
                max,
                allow_null,
            } => signed(min, max) || metadata(allow_null),
            Self::Symbols {
                kind,
                max,
                combination,
                numeric,
            } => {
                if numeric && unsigned(max) {
                    return true;
                }
                matches!(value,MetadataValue::Symbols(words) if !words.is_empty() && (combination || words.len()==1) && words.iter().all(|word| (word.kind()==kind || numeric && word.kind()==DebugSymbolKind::Integer) && word.value()<=max))
            }
        }
    }
}

impl DebugNodeKind {
    pub fn field_schema(self, field: DebugField) -> Option<&'static DebugFieldSchema> {
        self.fields().iter().find(|entry| entry.field == field)
    }

    /// Validate local properties while permitting forward metadata/value links.
    /// Referent ownership, completion and local-value scope are module checks.
    pub fn validate(
        self,
        distinct: bool,
        fields: &[(Option<DebugField>, MetadataValue)],
    ) -> Result<(), IrError> {
        if self.requires_distinct() && !distinct || self == Self::ArgumentList && distinct {
            return Err(IrError::InvalidMetadata);
        }
        match self.form() {
            DebugNodeForm::Named => {
                let mut seen = HashSet::new();
                for (field, value) in fields {
                    let field = field.ok_or(IrError::InvalidMetadata)?;
                    let schema = self.field_schema(field).ok_or(IrError::InvalidMetadata)?;
                    if !seen.insert(field) || !schema.value_type.accepts(value) {
                        return Err(IrError::InvalidMetadata);
                    }
                }
                if self
                    .fields()
                    .iter()
                    .any(|field| field.required && !seen.contains(&field.field))
                {
                    return Err(IrError::InvalidMetadata);
                }
                if self == Self::File
                    && seen.contains(&DebugField::ChecksumKind)
                        != seen.contains(&DebugField::Checksum)
                {
                    return Err(IrError::InvalidMetadata);
                }
                if self == Self::Subprogram && !distinct {
                    let field = |wanted| {
                        fields
                            .iter()
                            .find(|(name, _)| *name == Some(wanted))
                            .map(|(_, value)| value)
                    };
                    // Explicit spFlags override legacy isDefinition, whose
                    // default is true in LLVM's reader.
                    let definition = match field(DebugField::SpFlags) {
                        Some(MetadataValue::Integer(value)) => {
                            value.as_bigint().to_u64().ok_or(IrError::InvalidMetadata)?
                                & DebugSymbol::SpFlagDefinition.value()
                                != 0
                        }
                        Some(MetadataValue::Symbols(words)) => {
                            words.iter().fold(0, |bits, word| bits | word.value())
                                & DebugSymbol::SpFlagDefinition.value()
                                != 0
                        }
                        None => !matches!(
                            field(DebugField::IsDefinition),
                            Some(MetadataValue::Boolean(false))
                        ),
                        _ => return Err(IrError::InvalidMetadata),
                    };
                    if definition {
                        return Err(IrError::InvalidMetadata);
                    }
                }
            }
            DebugNodeForm::Empty if !fields.is_empty() => return Err(IrError::InvalidMetadata),
            DebugNodeForm::Expression => {
                for (name, value) in fields {
                    let valid = match value {
                        MetadataValue::Integer(integer) => integer.as_bigint().to_u64().is_some(),
                        MetadataValue::Symbols(words) => {
                            words.len() == 1
                                && matches!(
                                    words[0].kind(),
                                    DebugSymbolKind::Operation
                                        | DebugSymbolKind::Encoding
                                        | DebugSymbolKind::Integer
                                )
                        }
                        _ => false,
                    };
                    if name.is_some() || !valid {
                        return Err(IrError::InvalidMetadata);
                    }
                }
            }
            DebugNodeForm::ArgumentList => {
                if fields.iter().any(|(name, value)| {
                    name.is_some() || !matches!(value, MetadataValue::TypedValue { .. })
                }) {
                    return Err(IrError::InvalidMetadata);
                }
            }
            DebugNodeForm::Empty => {}
        }
        Ok(())
    }
}
