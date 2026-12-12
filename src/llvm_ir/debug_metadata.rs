//! Bounded specialized metadata tags, symbols and per-kind field contracts.
use super::{IrError, MetadataValue};
use num_traits::ToPrimitive;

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

/// State supplied for an omitted optional field by the pinned LLVM reader.
/// This is independent of spelling and does not allocate nodes or value slots.
/// It is not a complete canonical node key: constructors can combine fields
/// (notably legacy DISubprogram flags) or interpret numeric sentinels.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DebugFieldDefault {
    Integer(i128),
    Boolean(bool),
    Symbol(DebugSymbol),
    Null,
    EmptyString,
    EmptyList,
    /// Presence is meaningful: LLVM does not use the numeric initialization
    /// placeholder of an unseen checksum or signed-or-metadata field.
    Unspecified,
}

/// A debug field supplied explicitly or obtained from its omission contract.
/// Explicit values retain their native operand/node identities and field order.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DebugFieldValue<'a> {
    Explicit(&'a MetadataValue),
    Default(DebugFieldDefault),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct DebugFieldSchema {
    pub field: DebugField,
    pub required: bool,
    pub value_type: DebugFieldType,
    /// None for required fields; Some for every optional field. A default is
    /// not necessarily legal when explicitly supplied (e.g. an empty name).
    pub default: Option<DebugFieldDefault>,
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
                const _: () = assert!(DebugField::ALL.len() <= u128::BITS as usize);
                let mut seen = 0_u128;
                for (field, value) in fields {
                    let field = field.ok_or(IrError::InvalidMetadata)?;
                    let schema = self.field_schema(field).ok_or(IrError::InvalidMetadata)?;
                    let bit = 1 << field as u32;
                    if seen & bit != 0 || !schema.value_type.accepts(value) {
                        return Err(IrError::InvalidMetadata);
                    }
                    seen |= bit;
                }
                if self
                    .fields()
                    .iter()
                    .any(|field| field.required && seen & 1 << field.field as u32 == 0)
                {
                    return Err(IrError::InvalidMetadata);
                }
                // A `DIFile` with only one of `checksumkind` and `checksum`, which LLVM refuses,
                // is read as Python does; the debug writer refuses it (`invalid checksum`).
                if self == Self::Subprogram && !distinct {
                    let definition = subprogram_flags(fields)?
                        & DebugSymbol::SpFlagDefinition.value() as u32
                        != 0;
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

/// Shared legacy conversion used by native queries and the distinctness check.
pub(super) fn subprogram_flags(
    fields: &[(Option<DebugField>, MetadataValue)],
) -> Result<u32, IrError> {
    let field = |wanted| {
        fields
            .iter()
            .find(|(name, _)| *name == Some(wanted))
            .map(|(_, value)| value)
    };
    let numeric = |value: &MetadataValue| -> Result<u32, IrError> {
        match value {
            MetadataValue::Integer(integer) => {
                integer.as_bigint().to_u32().ok_or(IrError::InvalidMetadata)
            }
            MetadataValue::Symbols(words) => {
                u32::try_from(words.iter().fold(0, |mask, word| mask | word.value()))
                    .map_err(|_| IrError::InvalidMetadata)
            }
            _ => Err(IrError::InvalidMetadata),
        }
    };
    if let Some(value) = field(DebugField::SpFlags) {
        return numeric(value);
    }
    let boolean = |wanted| -> Result<bool, IrError> {
        match field(wanted) {
            Some(MetadataValue::Boolean(value)) => Ok(*value),
            None => match DebugNodeKind::Subprogram
                .field_schema(wanted)
                .and_then(|schema| schema.default)
            {
                Some(DebugFieldDefault::Boolean(value)) => Ok(value),
                _ => Err(IrError::InvalidMetadata),
            },
            _ => Err(IrError::InvalidMetadata),
        }
    };
    let mut flags = match field(DebugField::Virtuality) {
        Some(value) => numeric(value)?,
        None => 0,
    };
    for (field, flag) in [
        (DebugField::IsLocal, DebugSymbol::SpFlagLocalToUnit),
        (DebugField::IsDefinition, DebugSymbol::SpFlagDefinition),
        (DebugField::IsOptimized, DebugSymbol::SpFlagOptimized),
    ] {
        if boolean(field)? {
            flags |= flag.value() as u32;
        }
    }
    Ok(flags)
}
