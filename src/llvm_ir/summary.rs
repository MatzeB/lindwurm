//! Structured ThinLTO summary entries and numbered cross references.
mod function;
mod offset_range;
use super::{IntegerValue, Linkage, SummaryId, Visibility};
pub use function::{
    FunctionTypeIdInfo, SummaryAllocation, SummaryAllocationKind, SummaryCallsite,
    SummaryConstVirtualCall, SummaryMemoryProfile, SummaryParameterAccess, SummaryParameterCall,
    SummaryTypeId, SummaryVirtualFunction,
};
pub use offset_range::SummaryOffsetRange;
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

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum GlobalValueIdentity {
    Name(Vec<u8>),
    Guid(u64),
}

/// A global value may have multiple summaries, for example after combining
/// indexes from modules with definitions of the same GUID.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct GlobalValueSummary {
    pub identity: GlobalValueIdentity,
    pub summaries: Vec<GlobalSummary>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct GlobalSummary {
    pub module: SummaryId,
    pub flags: GlobalSummaryFlags,
    pub data: GlobalSummaryData,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct GlobalSummaryFlags {
    pub linkage: Linkage,
    pub visibility: Visibility,
    pub not_eligible_to_import: bool,
    pub live: bool,
    pub dso_local: bool,
    pub can_auto_hide: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum GlobalSummaryData {
    Function(FunctionSummary),
    Variable(VariableSummary),
    Alias { aliasee: SummaryReference },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SummaryReference {
    pub target: SummaryId,
    pub access: SummaryAccess,
}

impl SummaryReference {
    pub fn new(target: SummaryId) -> Self {
        Self {
            target,
            access: SummaryAccess::ReadWrite,
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct FunctionSummary {
    pub instruction_count: u32,
    pub flags: FunctionSummaryFlags,
    pub calls: Vec<SummaryCall>,
    pub references: Vec<SummaryReference>,
    /// Rare, larger type-ID data is allocated only when needed.
    pub type_id_info: Option<Box<FunctionTypeIdInfo>>,
    pub allocations: Vec<SummaryAllocation>,
    pub callsites: Vec<SummaryCallsite>,
    pub parameters: Vec<SummaryParameterAccess>,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct FunctionSummaryFlags {
    pub read_none: bool,
    pub read_only: bool,
    pub no_recurse: bool,
    pub return_does_not_alias: bool,
    pub no_inline: bool,
    pub always_inline: bool,
    pub no_unwind: bool,
    pub may_throw: bool,
    pub has_unknown_call: bool,
    pub must_be_unreachable: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SummaryCall {
    pub callee: SummaryReference,
    pub profile: SummaryCallProfile,
    pub tail: bool,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum SummaryCallHotness {
    #[default]
    Unknown,
    Cold,
    None,
    Hot,
    Critical,
}

/// LLVM permits one nonzero frequency or one known hotness on an edge.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SummaryCallProfile {
    Hotness(SummaryCallHotness),
    RelativeBlockFrequency(SummaryCallFrequency),
}

/// A fixed-point call frequency relative to function entry. LLVM stores 28
/// unsigned bits, with eight fractional bits (256 represents a frequency of 1).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SummaryCallFrequency(u32);

impl SummaryCallFrequency {
    pub const MAX: u32 = (1 << 28) - 1;
    pub const SCALE_SHIFT: u32 = 8;

    pub fn new(scaled_value: u32) -> Option<Self> {
        (scaled_value <= Self::MAX).then_some(Self(scaled_value))
    }

    pub fn scaled_value(self) -> u32 {
        self.0
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct VariableSummary {
    pub flags: VariableSummaryFlags,
    pub references: Vec<SummaryReference>,
    pub vtable_functions: Vec<SummaryVTableFunction>,
}

/// Vcall visibility currently follows LLVM's summary reader's boolean flag
/// contract, even though other IR representations have a wider visibility enum.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct VariableSummaryFlags {
    pub read_only: bool,
    pub write_only: bool,
    pub constant: bool,
    pub vcall_visibility: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SummaryVTableFunction {
    pub function: SummaryReference,
    pub offset: u64,
}

/// A summary's kind determines its payload; native clients cannot combine a
/// scalar kind with a tuple or supply an oversized module hash word.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SummaryDefinition {
    Module { path: Vec<u8>, hash: [u32; 5] },
    Flags(u64),
    BlockCount(u64),
    GlobalValue(GlobalValueSummary),
    // These families still use field trees while their schemas are migrated.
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
