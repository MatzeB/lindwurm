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

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SummaryValue {
    Null,
    Integer(IntegerValue),
    String(Vec<u8>),
    Keyword(String),
    Reference(SummaryId),
    Tuple(Vec<SummaryField>),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SummaryField {
    pub name: Option<String>,
    pub value: SummaryValue,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SummaryDefinition {
    pub kind: SummaryKind,
    pub value: SummaryValue,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SummaryEntry {
    pub number: u64,
    pub definition: Option<SummaryDefinition>,
}
