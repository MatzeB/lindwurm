//! Debug records are ordered block items, not executable instructions.
use std::str::FromStr;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DebugRecordKind {
    Value,
    Declare,
    Assign,
    Label,
}

impl DebugRecordKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Value => "dbg_value",
            Self::Declare => "dbg_declare",
            Self::Assign => "dbg_assign",
            Self::Label => "dbg_label",
        }
    }
    pub fn argument_count(self) -> usize {
        match self {
            Self::Value | Self::Declare => 4,
            Self::Assign => 7,
            Self::Label => 2,
        }
    }
}

impl FromStr for DebugRecordKind {
    type Err = ();
    fn from_str(text: &str) -> Result<Self, ()> {
        match text {
            "dbg_value" => Ok(Self::Value),
            "dbg_declare" => Ok(Self::Declare),
            "dbg_assign" => Ok(Self::Assign),
            "dbg_label" => Ok(Self::Label),
            _ => Err(()),
        }
    }
}
