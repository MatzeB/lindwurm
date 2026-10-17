//! Structured ThinLTO summary entries and numbered cross references.
use super::{IntegerValue, SummaryId};
use std::str::FromStr;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SummaryKind {
    Module,
    GlobalValue,
    TypeId,
    CompatibleVTable,
    Flags,
    BlockCount,
}

impl SummaryKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Module => "module",
            Self::GlobalValue => "gv",
            Self::TypeId => "typeid",
            Self::CompatibleVTable => "typeidCompatibleVTable",
            Self::Flags => "flags",
            Self::BlockCount => "blockcount",
        }
    }
}

impl FromStr for SummaryKind {
    type Err = ();
    fn from_str(text: &str) -> Result<Self, ()> {
        match text {
            "module" => Ok(Self::Module),
            "gv" => Ok(Self::GlobalValue),
            "typeid" => Ok(Self::TypeId),
            "typeidCompatibleVTable" => Ok(Self::CompatibleVTable),
            "flags" => Ok(Self::Flags),
            "blockcount" => Ok(Self::BlockCount),
            _ => Err(()),
        }
    }
}

/// Access information attached to a ThinLTO global-value reference.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum SummaryAccess {
    /// No restriction on reads or writes is recorded.
    #[default]
    ReadWrite,
    ReadOnly,
    WriteOnly,
}

impl SummaryAccess {
    pub fn qualifier(self) -> Option<&'static str> {
        match self {
            Self::ReadWrite => None,
            Self::ReadOnly => Some("readonly"),
            Self::WriteOnly => Some("writeonly"),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SummaryValue {
    Null,
    Integer(IntegerValue),
    String(Vec<u8>),
    Keyword(String),
    Reference {
        target: SummaryId,
        access: SummaryAccess,
    },
    Tuple(Vec<SummaryField>),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SummaryField {
    pub name: Option<String>,
    pub value: SummaryValue,
}

/// A summary's kind determines its payload; native clients cannot combine a
/// scalar kind with a tuple or supply an oversized module hash word.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SummaryDefinition {
    Module { path: Vec<u8>, hash: [u32; 5] },
    Flags(u64),
    BlockCount(u64),
    // These families still use field trees while their schemas are migrated.
    GlobalValue(Vec<SummaryField>),
    TypeId(Vec<SummaryField>),
    CompatibleVTable(Vec<SummaryField>),
}

impl SummaryDefinition {
    pub fn kind(&self) -> SummaryKind {
        match self {
            Self::Module { .. } => SummaryKind::Module,
            Self::Flags(_) => SummaryKind::Flags,
            Self::BlockCount(_) => SummaryKind::BlockCount,
            Self::GlobalValue(_) => SummaryKind::GlobalValue,
            Self::TypeId(_) => SummaryKind::TypeId,
            Self::CompatibleVTable(_) => SummaryKind::CompatibleVTable,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SummaryEntry {
    pub number: u64,
    pub definition: Option<SummaryDefinition>,
}
