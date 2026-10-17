//! Type testing, whole-program devirtualization and compatible-vtable summaries.
use super::SummaryReference;
use std::collections::BTreeMap;

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct TypeIdSummary {
    pub name: Vec<u8>,
    pub type_test: TypeTestResolution,
    /// Resolution keyed by byte offset from the type's address point.
    pub devirtualizations: BTreeMap<u64, DevirtualizationResolution>,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum TypeTestKind {
    #[default]
    Unknown,
    Unsatisfiable,
    ByteArray,
    Inline,
    Single,
    AllOnes,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct TypeTestResolution {
    pub kind: TypeTestKind,
    pub size_minus_one_bit_width: u32,
    pub alignment_log2: u64,
    pub size_minus_one: u64,
    pub bit_mask: u8,
    pub inline_bits: u64,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum DevirtualizationKind {
    #[default]
    Indirect,
    SingleImplementation,
    BranchFunnel,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct DevirtualizationResolution {
    pub kind: DevirtualizationKind,
    pub single_implementation: Vec<u8>,
    /// Constant arguments excluding the first ("this") argument are the key.
    pub by_arguments: BTreeMap<Vec<u64>, ArgumentResolution>,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum ArgumentResolutionKind {
    #[default]
    Indirect,
    UniformReturnValue,
    UniqueReturnValue,
    VirtualConstantPropagation,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct ArgumentResolution {
    pub kind: ArgumentResolutionKind,
    pub info: u64,
    pub byte: u32,
    pub bit: u32,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct CompatibleVTableSummary {
    pub name: Vec<u8>,
    pub vtables: Vec<CompatibleVTable>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CompatibleVTable {
    pub address_point_offset: u64,
    pub vtable: SummaryReference,
}
