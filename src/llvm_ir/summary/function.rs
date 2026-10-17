//! Nested semantic data for ThinLTO function summaries.
use super::{SummaryId, SummaryOffsetRange, SummaryReference};

/// A type identity can be a linked summary or a GUID whose name is unavailable.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SummaryTypeId {
    Reference(SummaryId),
    Guid(u64),
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct FunctionTypeIdInfo {
    pub type_tests: Vec<SummaryTypeId>,
    pub type_test_assume_vcalls: Vec<SummaryVirtualFunction>,
    pub type_checked_load_vcalls: Vec<SummaryVirtualFunction>,
    pub type_test_assume_const_vcalls: Vec<SummaryConstVirtualCall>,
    pub type_checked_load_const_vcalls: Vec<SummaryConstVirtualCall>,
}

impl FunctionTypeIdInfo {
    pub fn is_empty(&self) -> bool {
        self.type_tests.is_empty()
            && self.type_test_assume_vcalls.is_empty()
            && self.type_checked_load_vcalls.is_empty()
            && self.type_test_assume_const_vcalls.is_empty()
            && self.type_checked_load_const_vcalls.is_empty()
    }

    /// Linked or GUID type identities in semantic field order, including
    /// repeated identities on distinct virtual calls.
    pub fn type_ids(&self) -> impl Iterator<Item = SummaryTypeId> + '_ {
        self.type_tests
            .iter()
            .copied()
            .chain(self.type_test_assume_vcalls.iter().map(|call| call.type_id))
            .chain(
                self.type_checked_load_vcalls
                    .iter()
                    .map(|call| call.type_id),
            )
            .chain(
                self.type_test_assume_const_vcalls
                    .iter()
                    .map(|call| call.function.type_id),
            )
            .chain(
                self.type_checked_load_const_vcalls
                    .iter()
                    .map(|call| call.function.type_id),
            )
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SummaryVirtualFunction {
    pub type_id: SummaryTypeId,
    pub offset: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SummaryConstVirtualCall {
    pub function: SummaryVirtualFunction,
    pub arguments: Vec<u64>,
}

/// The individual allocation classifications supported by LLVM summary text.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SummaryAllocationKind {
    None,
    NotCold,
    Cold,
    Hot,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SummaryAllocation {
    pub versions: Vec<SummaryAllocationKind>,
    pub contexts: Vec<SummaryMemoryProfile>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SummaryMemoryProfile {
    pub kind: SummaryAllocationKind,
    /// Actual stack IDs, not indexes into an external bitcode table.
    pub stack_ids: Vec<u64>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SummaryCallsite {
    /// Distributed indexes may omit the target while retaining profile data.
    pub callee: Option<SummaryReference>,
    pub clones: Vec<u32>,
    pub stack_ids: Vec<u64>,
}

/// Direct parameter accesses and the offsets passed to callee parameters.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SummaryParameterAccess {
    pub parameter: u64,
    pub offsets: SummaryOffsetRange,
    pub calls: Vec<SummaryParameterCall>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SummaryParameterCall {
    pub callee: SummaryReference,
    pub parameter: u64,
    pub offsets: SummaryOffsetRange,
}
