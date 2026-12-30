//! Module-owned LLVM values and reciprocal operand/use links.
use crate::llvm_ir::metadata_kinds::*;
mod alias_queries;
mod alias_scope_cloning;
mod alias_scopes;
mod alignment_queries;
mod amdgpu_upgrade;
mod assumptions;
mod attribute_validation;
pub(crate) use attribute_validation::GroupUsers;
mod block_address_targets;
mod block_cloning;
mod block_erasure;
mod block_merging;
mod block_order;
mod payloads;
mod use_pool;
use crate::llvm_ir::{IntegerValue, TypeLike};
pub use block_address_targets::BlockAddressTargets;
mod bundle_validation;
mod call_edits;
mod call_immediates;
mod call_queries;
mod cfg_edits;
mod cfg_queries;
mod cloning;
mod comdats;
mod constant_cloning;
mod constant_erasure;
mod constant_inputs;
mod constant_queries;
mod construction;
mod convergence;
mod cycle_queries;
mod debug_argument_lists;
mod debug_expressions;
mod declaration_erasure;
mod deposit_extract_upgrade;
mod dominance_queries;
mod effect_queries;
mod floating_constants;
mod function_definitions;
mod function_profiles;
mod function_queries;
mod gep_queries;
mod global_edits;
mod global_queries;
mod inalloca;
mod indirect_queries;
mod instruction_comparison;
mod integer_folding;
mod intrinsic_attributes;
mod intrinsic_upgrade;
mod intrinsic_uses;
mod landingpad_splitting;
mod loop_queries;
mod memory_queries;
mod metadata_classes;
mod metadata_cloning;
mod metadata_contracts;
mod metadata_edits;
mod metadata_payload_edits;
mod metadata_scopes;
mod metadata_uses;
mod module_flags;
mod movement;
mod named_metadata;
mod noalias_declarations;
mod noalias_dominance;
mod operand_views;
mod parameter_edits;
pub use landingpad_splitting::LandingPadSplit;
mod phi_edges;
mod phi_edits;
mod pointer_facts;
mod pointer_metadata;
mod pointer_queries;
mod poison_flags;
mod post_dominance;
mod preallocated;
mod preallocated_protocol;
mod predecessor_splitting;
mod profile_weights;
mod range_metadata;
mod return_edits;
mod rewrites;
mod shuffle_queries;
mod signature_attributes;
mod special_function_types;
mod storage_contracts;
mod summary_edits;
mod swift_error;
mod symbol_erasure;
mod tail_calls;
#[cfg(test)]
mod target_extension_tests;
mod trailing_intrinsic_upgrade;
mod traversal;
pub use phi_edges::PhiIncomingEdge;
mod type_aliases;
mod type_binding;
mod type_queries;
mod use_queries;
use super::{
    AtomicOrdering, AtomicRmwOperation, AttributeForm, AttributeKind, AttributePosition,
    CallingConvention, CaptureClause, CaptureComponent, ComdatName, DebugRecordKind, FcmpPredicate,
    IcmpPredicate, InitializationRange, IntoTypeRef, MemoryEffects, MetadataName, Opcode,
    OperandBundleKind, SummaryDefinition, SummaryEntry, Type, TypeName, TypeRef, TypeTable,
};
use crate::graph::dominance::DominatorTree;
use crate::hash::{HashMap, HashSet};
pub use alias_scopes::{AliasScope, AliasScopeAttachments, AliasScopeDomain, AliasScopeIdentity};
pub use alignment_queries::AlignmentQueryError;
pub use assumptions::{AssumeFact, AssumeStringAttribute};
pub use block_cloning::{BlockClone, RegionClone};
pub use call_immediates::ScalarConstantFold;
pub use cfg_queries::{ControlFlowGraph, HeldGraph, KeptGraph};
pub use constant_queries::ArrayConstantForm;
pub use convergence::ConvergenceControlKind;
pub use cycle_queries::{Cycle, CycleInfo};
pub use dominance_queries::DominanceInfo;
pub use effect_queries::{CallBehavior, UnwindMode};
pub use function_profiles::FunctionEntryProfile;
pub use gep_queries::{GepIndexKind, GepTypeStep};
pub use integer_folding::IntegerConstantFold;
pub use loop_queries::{CycleLoops, Loop, LoopInfo};
pub use metadata_classes::MetadataClass;
pub use metadata_uses::{MetadataUse, MetadataUseOwner};
pub use module_flags::{
    CallGraphProfileEntry, ModuleFlag, ModuleFlagBehavior, ModuleFlagRequirement, ModuleFlagValue,
};
pub use noalias_declarations::NoAliasScopeDeclaration;
pub use noalias_dominance::NoAliasScopeConflict;
use num_bigint::{BigInt, Sign};
use num_traits::{ToPrimitive, Zero};
pub use operand_views::{
    BranchOperands, CallOperands, GepOperands, InstructionOperands, PhiIncoming, PhiOperands,
    SwitchCase, SwitchOperands,
};
use payloads::{MetadataRange, OperandRange, Payload, Payloads};
pub use pointer_facts::{PointerDereferenceability, PointerQueryError};
pub use pointer_metadata::PointerResultMetadata;
pub use post_dominance::PostDominanceInfo;
pub use profile_weights::BranchWeightProfile;
pub use shuffle_queries::ShuffleMaskLane;
use signature_attributes::SignatureAttributeContext;
use smallvec::{SmallVec, smallvec};
use std::sync::atomic::{AtomicU64, Ordering};
use storage_contracts::StorageContractView;
pub use type_queries::{TypeQueryError, TypeSizeKind};
use use_pool::{Use, UsePool};
pub use use_queries::ValueUse;

static NEXT_MODULE: AtomicU64 = AtomicU64::new(1);

/// LLVM permits instruction and global alignment through 2^32 bytes.
pub const MAX_ALIGNMENT: u64 = 1 << 32;

pub(crate) fn valid_alignment(value: u64) -> bool {
    value.is_power_of_two() && value <= MAX_ALIGNMENT
}

// The sizes of the most numerous nodes, pinned so that a change that grows them is noticed
// (doc/llvm_ir_layout.md). Debug builds add a module tag to every handle.
#[cfg(not(debug_assertions))]
const _: () = {
    assert!(std::mem::size_of::<CallAttributes>() == 96);
    assert!(std::mem::size_of::<CallProperties>() == 88);
    assert!(std::mem::size_of::<Instruction>() == 48);
    assert!(std::mem::size_of::<MetadataRange>() == 8);
    assert!(std::mem::size_of::<Value>() == 32);
    assert!(std::mem::size_of::<MetadataValue>() == 24);
    assert!(std::mem::size_of::<IntegerValue>() == 16);
    // An operand is stored as a 20-byte `Use` (use_pool.rs); `Operand` is the view of one.
    assert!(std::mem::size_of::<Use>() == 20);
    assert!(std::mem::size_of::<Constant>() == 64);
    assert!(std::mem::size_of::<ValueId>() == 4);
};

/// The row of a handle in its module's table. Switching to `u64` is this one line.
pub type Index = u32;

/// What every handle of a module offers (Python has none; its objects are their own handles).
pub(crate) trait Handle: Copy {
    /// Whether the handle belongs to the module `module`. Release builds keep no module tag
    /// and take every handle for the module's own.
    fn belongs_to(self, module: u64) -> bool;
}

/// A 32-bit handle into one of a module's tables. Debug builds also keep the module it belongs
/// to, which catches handles of another module (`IrError::ForeignHandle`); release builds
/// cannot tell them apart. Hashing covers the row only, so that the order of a hash map of
/// handles is the same in both builds.
macro_rules! handle {
    ($name:ident) => {
        #[derive(Clone, Copy, Debug, PartialEq, Eq)]
        pub struct $name {
            #[cfg(debug_assertions)]
            module: u64,
            slot: Index,
        }

        impl $name {
            /// The handle of row `slot` of a table of module `module`.
            #[inline]
            #[cfg_attr(not(debug_assertions), allow(unused_variables))]
            pub(crate) fn new(module: u64, slot: usize) -> Self {
                Self {
                    #[cfg(debug_assertions)]
                    module,
                    slot: Index::try_from(slot)
                        .expect(concat!(stringify!($name), " table overflow")),
                }
            }

            /// The row in the module's table.
            #[inline]
            pub(crate) fn slot(self) -> usize {
                usize::try_from(self.slot).expect("an index fits usize")
            }
        }

        impl Handle for $name {
            #[inline]
            #[cfg_attr(not(debug_assertions), allow(unused_variables))]
            fn belongs_to(self, module: u64) -> bool {
                #[cfg(debug_assertions)]
                {
                    self.module == module
                }
                #[cfg(not(debug_assertions))]
                {
                    true
                }
            }
        }

        impl std::hash::Hash for $name {
            fn hash<H: std::hash::Hasher>(&self, state: &mut H) {
                self.slot.hash(state);
            }
        }
    };
}

handle!(FunctionId);
handle!(GlobalId);
handle!(BlockId);

handle!(InstructionId);

impl InstructionId {
    /// Instructions are numbered in the order they were created.
    pub(crate) fn creation_index(self) -> usize {
        self.slot()
    }
}
handle!(ValueId);

impl ValueId {
    /// Values are numbered in the order they were created.
    pub(crate) fn creation_index(self) -> usize {
        self.slot()
    }
}
handle!(OperandId);
handle!(MetadataId);

impl MetadataId {
    /// Metadata nodes are numbered in the order they were created.
    pub(crate) fn creation_index(self) -> usize {
        self.slot()
    }
}
handle!(NamedMetadataId);
handle!(AttributeGroupId);
handle!(IndirectSymbolId);
handle!(InlineAsmId);
handle!(MetadataAsValueId);
handle!(SyncScopeId);
handle!(DebugRecordId);
handle!(UseListOrderId);
handle!(SummaryId);
handle!(NamedTypeId);

impl NamedTypeId {
    /// Named types are numbered in the order they were defined.
    pub(crate) fn definition_index(self) -> usize {
        self.slot()
    }
}
handle!(ComdatId);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UseListTarget {
    Value(ValueId),
    Block(BlockId),
}

#[derive(Debug)]
pub struct UseListOrder {
    pub scope: Option<FunctionId>,
    pub target: Option<UseListTarget>,
    pub indices: Vec<u32>,
    uses: Vec<OperandId>,
    discarded: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum MetadataAsValueData {
    Null,
    String(Vec<u8>),
    Node(MetadataId),
    Value { ty: TypeRef, operand: OperandId },
}

#[derive(Debug)]
pub struct MetadataAsValue {
    pub value: ValueId,
    data: MetadataAsValueData,
    scope: Option<FunctionId>,
}

impl MetadataAsValue {
    pub fn data(&self) -> &MetadataAsValueData {
        &self.data
    }
    pub fn scope(&self) -> Option<FunctionId> {
        self.scope
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum AsmDialect {
    #[default]
    Att,
    Intel,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct InlineAsmProperties {
    pub assembly: Vec<u8>,
    pub constraints: Vec<u8>,
    pub side_effects: bool,
    pub align_stack: bool,
    pub dialect: AsmDialect,
    pub can_unwind: bool,
}

#[derive(Debug)]
pub struct InlineAsm {
    pub value: ValueId,
    pub function_type: TypeRef,
    pub properties: InlineAsmProperties,
}

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum Attribute {
    Flag(AttributeKind),
    String {
        name: Vec<u8>,
        value: Option<Vec<u8>>,
    },
    Integer {
        kind: AttributeKind,
        value: u64,
    },
    Type {
        kind: AttributeKind,
        ty: TypeRef,
    },
    AllocationSize {
        element_size_argument: u32,
        number_of_elements_argument: Option<u32>,
    },
    VScaleRange {
        minimum: u32,
        /// None means no upper bound. A single written argument means a fixed range.
        maximum: Option<u32>,
    },
    Memory(MemoryEffects),
    Captures(Vec<CaptureClause>),
    Initializes(Vec<InitializationRange>),
    AllocationKind(Vec<super::AllocationKind>),
    NoFpClass(super::FpClassMask),
    UnwindTable(super::UnwindTableKind),
    Range {
        bit_width: u32,
        lower: IntegerValue,
        upper: IntegerValue,
    },
    /// An attribute of LLVM 23 the parser has no structure for (Python's `ATTRIBUTE_WORDS`):
    /// its name and its argument, if any, as written.
    Written {
        name: String,
        argument: Option<Vec<u8>>,
    },
}

impl Attribute {
    /// Built-in kind, distinct from the quoted string-attribute namespace.
    pub fn kind(&self) -> Option<AttributeKind> {
        Some(match self {
            Self::String { .. } | Self::Written { .. } => return None,
            Self::Flag(kind) | Self::Integer { kind, .. } | Self::Type { kind, .. } => *kind,
            Self::AllocationSize { .. } => AttributeKind::AllocSize,
            Self::VScaleRange { .. } => AttributeKind::VScaleRange,
            Self::Memory(_) => AttributeKind::Memory,
            Self::Captures(_) => AttributeKind::Captures,
            Self::Initializes(_) => AttributeKind::Initializes,
            Self::AllocationKind(_) => AttributeKind::AllocKind,
            Self::NoFpClass(_) => AttributeKind::NoFPClass,
            Self::UnwindTable(_) => AttributeKind::UWTable,
            Self::Range { .. } => AttributeKind::Range,
        })
    }

    /// Structural payload validation, independent of attribute placement.
    pub fn is_well_formed(&self) -> bool {
        match self {
            Self::Flag(kind) => {
                kind.form() == AttributeForm::Flag
                    || matches!(
                        kind,
                        AttributeKind::ByVal | AttributeKind::StructRet | AttributeKind::InAlloca
                    )
            }
            Self::Integer { kind, value } => match kind {
                AttributeKind::Alignment => valid_alignment(*value),
                AttributeKind::StackAlignment => value.is_power_of_two() && *value <= 256,
                AttributeKind::Dereferenceable | AttributeKind::DereferenceableOrNull => {
                    *value != 0
                }
                // `dead_on_return(N)`: the first N bytes the callee may not rely on being kept;
                // the bare flag means all of the pointee.
                AttributeKind::DeadOnReturn => *value != 0,
                _ => false,
            },
            Self::AllocationSize {
                element_size_argument,
                number_of_elements_argument,
            } => number_of_elements_argument.is_none_or(|count| count != *element_size_argument),
            Self::VScaleRange { minimum, maximum } => {
                minimum.is_power_of_two()
                    && maximum
                        .is_none_or(|maximum| maximum.is_power_of_two() && maximum >= *minimum)
            }
            // The type itself is checked as the module takes it (`prepare_attribute`).
            Self::Type { kind, .. } => kind.form() == AttributeForm::Type,
            Self::Memory(_) => true,
            Self::NoFpClass(mask) => !mask.is_empty(),
            Self::AllocationKind(kinds) => {
                use super::AllocationKind::*;
                kinds
                    .iter()
                    .filter(|kind| matches!(kind, Allocate | Reallocate | Free))
                    .count()
                    == 1
                    && (!kinds.contains(&Free) || kinds.len() == 1)
                    && !(kinds.contains(&Uninitialized) && kinds.contains(&Zeroed))
            }
            Self::Captures(clauses) => {
                !clauses.is_empty()
                    && clauses.len() <= 2
                    && (clauses.len() < 2
                        || clauses[0].location == super::CaptureLocation::Other
                            && clauses[1].location == super::CaptureLocation::Return)
                    && clauses.iter().all(|clause| {
                        !clause.components.is_empty()
                            && (clause.components.len() == 1
                                || !clause.components.contains(&CaptureComponent::None))
                    })
            }
            Self::Initializes(ranges) => {
                !ranges.is_empty()
                    && ranges.iter().all(|range| range.lower < range.upper)
                    && ranges.windows(2).all(|pair| pair[0].upper < pair[1].lower)
            }
            Self::Range {
                bit_width,
                lower,
                upper,
            } => {
                (1..=Type::MAX_INTEGER_BITS).contains(bit_width)
                    && lower.fits_bits(*bit_width)
                    && upper.fits_bits(*bit_width)
                    && lower
                        .normalized_to_bits(*bit_width)
                        .zip(upper.normalized_to_bits(*bit_width))
                        .is_some_and(|(lower, upper)| lower != upper)
            }
            _ => true,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AttributeGroup {
    pub number: u64,
    pub attributes: Option<Vec<Attribute>>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum MetadataValue {
    Null,
    String(Box<[u8]>),
    FieldString(Box<[u8]>),
    Integer(IntegerValue),
    Boolean(bool),
    Symbols(Box<[super::DebugSymbol]>),
    Node(MetadataId),
    TypedValue { ty: TypeRef, operand: OperandId },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum MetadataNodeData {
    Tuple {
        operands: Vec<MetadataValue>,
    },
    Specialized {
        kind: super::DebugNodeKind,
        fields: Vec<(Option<super::DebugField>, MetadataValue)>,
    },
}

impl MetadataNodeData {
    /// LLVM ordinary metadata nodes and local argument lists have distinct
    /// publication and operand rules, even though both use context handles.
    pub fn class(&self) -> MetadataClass {
        if matches!(
            self,
            Self::Specialized {
                kind: super::DebugNodeKind::ArgumentList,
                ..
            }
        ) {
            MetadataClass::ArgumentList
        } else {
            MetadataClass::Node
        }
    }
    /// Values in field order, including scalar properties and metadata-node
    /// edges. Typed LLVM value inputs occupy sparse positions in this sequence.
    pub fn values(&self) -> impl DoubleEndedIterator<Item = &MetadataValue> {
        let (tuple, fields): (&[_], &[_]) = match self {
            Self::Tuple { operands, .. } => (operands.as_slice(), &[]),
            Self::Specialized { fields, .. } => (&[], fields.as_slice()),
        };
        tuple.iter().chain(fields.iter().map(|(_, value)| value))
    }

    fn values_mut(&mut self) -> impl DoubleEndedIterator<Item = &mut MetadataValue> {
        let (tuple, fields): (&mut [_], &mut [_]) = match self {
            Self::Tuple { operands } => (operands.as_mut_slice(), &mut []),
            Self::Specialized { fields, .. } => (&mut [], fields.as_mut_slice()),
        };
        tuple
            .iter_mut()
            .chain(fields.iter_mut().map(|(_, value)| value))
    }

    pub fn debug_kind(&self) -> Option<super::DebugNodeKind> {
        match self {
            Self::Specialized { kind, .. } => Some(*kind),
            _ => None,
        }
    }
    pub fn debug_field(&self, field: super::DebugField) -> Option<&MetadataValue> {
        match self {
            Self::Specialized { fields, .. } => fields
                .iter()
                .find(|(name, _)| *name == Some(field))
                .map(|(_, value)| value),
            _ => None,
        }
    }
    /// Read a named debug field, retaining whether it was supplied explicitly.
    /// Omitted optional fields use the generated reader omission contract;
    /// missing required and unsupported fields return None. This does not
    /// synthesize metadata nodes, resolve links, or prove node validity.
    pub fn debug_field_or_default(
        &self,
        field: super::DebugField,
    ) -> Option<super::DebugFieldValue<'_>> {
        let schema = self.debug_kind()?.field_schema(field)?;
        if let Some(value) = self.debug_field(field) {
            Some(super::DebugFieldValue::Explicit(value))
        } else {
            schema.default.map(super::DebugFieldValue::Default)
        }
    }

    /// Effective DISubprogram flags, including legacy boolean/virtuality
    /// conversion and explicit spFlags precedence. Other node kinds return
    /// None. Checks local field contracts, not referent classes or scope.
    pub fn debug_subprogram_flags(&self) -> Result<Option<u32>, IrError> {
        let Self::Specialized {
            kind: super::DebugNodeKind::Subprogram,
            fields,
        } = self
        else {
            return Ok(None);
        };
        super::DebugNodeKind::Subprogram.validate(true, fields)?;
        super::debug_metadata::subprogram_flags(fields).map(Some)
    }

    fn validate_debug(&self, distinct: bool) -> Result<(), IrError> {
        if let Self::Specialized { kind, fields } = self {
            kind.validate(distinct, fields)?;
        }
        Ok(())
    }

    fn validate_types(&self, types: &TypeTable) -> Result<(), IrError> {
        for value in self.values() {
            if let MetadataValue::TypedValue { ty, .. } = value {
                types[*ty]
                    .validate(types)
                    .map_err(|_| IrError::InvalidType)?;
            }
        }
        Ok(())
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MetadataNode {
    pub number: Option<u64>,
    pub distinct: bool,
    pub data: Option<MetadataNodeData>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MetadataAttachment {
    pub kind: MetadataKind,
    pub node: MetadataId,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NamedMetadata {
    pub name: MetadataName,
    pub operands: Vec<MetadataId>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ValueKind {
    Erased,
    Global(GlobalId),
    Function(FunctionId),
    IndirectSymbol(IndirectSymbolId),
    InlineAsm(InlineAsmId),
    MetadataAsValue(MetadataAsValueId),
    Constant,
    Argument { function: FunctionId, index: u32 },
    Block(BlockId),
    Instruction(InstructionId),
}

impl ValueKind {
    /// The argument `index` of `function`.
    pub(crate) fn argument(function: FunctionId, index: usize) -> Self {
        let index = u32::try_from(index).expect("fewer than 2^32 arguments");
        ValueKind::Argument { function, index }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Constant {
    Integer(IntegerValue),
    Floating(u128),
    Bool(bool),
    Null,
    TokenNone,
    Undef,
    Poison,
    ZeroInitializer,
    Aggregate(Vec<OperandId>),
    /// One scalar repeated over a runtime-sized scalable vector.
    Splat(OperandId),
    ByteString(Vec<u8>),
    GetElementPtr {
        properties: GepProperties,
        operands: Vec<OperandId>,
    },
    Cast {
        opcode: Opcode,
        operand: OperandId,
    },
    Binary {
        opcode: Opcode,
        flags: IntegerFlags,
        operands: [OperandId; 2],
    },
    Compare {
        predicate: ConstantPredicate,
        operands: [OperandId; 2],
    },
    VectorOperation {
        opcode: Opcode,
        operands: Vec<OperandId>,
    },
    SymbolModifier {
        kind: SymbolModifierKind,
        operand: OperandId,
    },
    PtrAuth(Vec<OperandId>),
    BlockAddress([OperandId; 2]),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum ConstantPredicate {
    Integer(IcmpPredicate),
    Floating(FcmpPredicate),
}

impl ConstantPredicate {
    pub const fn inverse(self) -> Self {
        match self {
            Self::Integer(predicate) => Self::Integer(predicate.inverse()),
            Self::Floating(predicate) => Self::Floating(predicate.inverse()),
        }
    }

    pub const fn swapped(self) -> Self {
        match self {
            Self::Integer(predicate) => Self::Integer(predicate.swapped()),
            Self::Floating(predicate) => Self::Floating(predicate.swapped()),
        }
    }

    pub fn opcode(self) -> Opcode {
        match self {
            Self::Integer(_) => Opcode::ICmp,
            Self::Floating(_) => Opcode::FCmp,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Integer(predicate) => predicate.as_str(),
            Self::Floating(predicate) => predicate.as_str(),
        }
    }

    pub fn result_type(self, types: &TypeTable, operand: &Type) -> Option<Type> {
        match self {
            Self::Integer(_) => comparison_result_type(types, operand),
            Self::Floating(_) => float_comparison_result_type(types, operand),
        }
    }
}

/// Constants without operand slots are immutable and can share value identity.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
enum LiteralConstantKey {
    Integer(IntegerValue),
    Floating(u128),
    Bool(bool),
    Null,
    TokenNone,
    Undef,
    Poison,
    ZeroInitializer,
    ByteString(Vec<u8>),
}

impl LiteralConstantKey {
    fn new(constant: &Constant) -> Option<Self> {
        Some(match constant {
            Constant::Integer(value) => Self::Integer(value.clone()),
            Constant::Floating(value) => Self::Floating(*value),
            Constant::Bool(value) => Self::Bool(*value),
            Constant::Null => Self::Null,
            Constant::TokenNone => Self::TokenNone,
            Constant::Undef => Self::Undef,
            Constant::Poison => Self::Poison,
            Constant::ZeroInitializer => Self::ZeroInitializer,
            Constant::ByteString(value) => Self::ByteString(value.clone()),
            _ => return None,
        })
    }
}

impl Constant {
    /// Ordered operand slots owned by this constant, with no synthetic uses.
    pub fn operands(&self) -> &[OperandId] {
        match self {
            Self::Aggregate(operands)
            | Self::GetElementPtr { operands, .. }
            | Self::VectorOperation { operands, .. }
            | Self::PtrAuth(operands) => operands,
            Self::Cast { operand, .. }
            | Self::SymbolModifier { operand, .. }
            | Self::Splat(operand) => std::slice::from_ref(operand),
            Self::Binary { operands, .. }
            | Self::Compare { operands, .. }
            | Self::BlockAddress(operands) => operands,
            _ => &[],
        }
    }

    pub fn fits_type(&self, types: &TypeTable, ty: &Type) -> bool {
        match self {
            Self::Integer(_) => matches!(ty, Type::Integer(_) | Type::Byte(_)),
            Self::Floating(bits) => ty
                .floating_bit_width()
                .is_some_and(|width| width == 128 || *bits < (1_u128 << width)),
            Self::Bool(_) => *ty == Type::Integer(1),
            Self::Null => matches!(ty, Type::Pointer { .. } | Type::TypedPointer { .. }),
            Self::TokenNone => *ty == Type::Token,
            Self::ZeroInitializer => {
                ty.is_first_class()
                    && !matches!(ty, Type::Label)
                    && ty
                        .target_extension_info()
                        .is_none_or(|info| info.has_zero_initializer)
            }
            Self::Undef | Self::Poison => ty.is_first_class() && !matches!(ty, Type::Label),
            Self::Aggregate(_) => matches!(
                ty,
                Type::Array { .. }
                    | Type::Vector { .. }
                    | Type::Struct { .. }
                    | Type::Named(_)
                    | Type::Identified(_)
            ),
            Self::Splat(_) => {
                matches!(ty, Type::Vector { count, scalable: true, .. } if *count > 0)
            }
            Self::ByteString(bytes) => matches!(ty, Type::Array { count, element }
                if *count == bytes.len() as u64 && matches!(types[*element], Type::Integer(8) | Type::Byte(8))),
            Self::GetElementPtr { .. } => gep_pointer_shape(types, ty).is_some(),
            Self::Cast { .. } => true,
            Self::Binary { .. } => integer_type(types, ty),
            Self::Compare { .. } => comparison_result_type(types, ty).as_ref() == Some(ty),
            Self::VectorOperation { .. } => true,
            Self::SymbolModifier { .. } => {
                matches!(ty, Type::Pointer { .. } | Type::TypedPointer { .. })
            }
            Self::PtrAuth(_) => *ty == Type::Pointer { address_space: 0 },
            Self::BlockAddress(_) => matches!(ty, Type::Pointer { .. }),
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct IntegerFlags {
    pub nuw: bool,
    pub nsw: bool,
    pub exact: bool,
    pub disjoint: bool,
}

fn integer_type(types: &TypeTable, ty: &Type) -> bool {
    match ty {
        Type::Integer(_) => true,
        Type::Vector { element, .. } => matches!(types[*element], Type::Integer(_)),
        _ => false,
    }
}

fn valid_instruction_result_type(opcode: &Opcode, ty: &Type) -> bool {
    ty.is_first_class()
        && (*ty != Type::Metadata || matches!(opcode, Opcode::Call | Opcode::Invoke))
        && (*ty != Type::Token || !matches!(opcode, Opcode::Phi | Opcode::Select))
}

fn valid_integer_flags(opcode: &Opcode, flags: IntegerFlags) -> bool {
    match opcode {
        Opcode::Add | Opcode::Sub | Opcode::Mul | Opcode::Shl => !flags.exact && !flags.disjoint,
        Opcode::UDiv | Opcode::SDiv | Opcode::LShr | Opcode::AShr => {
            !flags.nuw && !flags.nsw && !flags.disjoint
        }
        Opcode::Or => !flags.nuw && !flags.nsw && !flags.exact,
        _ => flags == IntegerFlags::default(),
    }
}

#[derive(Debug)]
pub struct Value {
    pub ty: TypeRef,
    pub kind: ValueKind,
    /// Its row in the module's table of constants; [`ValueRef::constant`] reads it.
    constant_row: ConstantRow,
    uses: UseList,
}

/// A row of [`Module::constants`], or none: most values are no literal and no expression.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct ConstantRow(Index);

impl ConstantRow {
    const NONE: ConstantRow = ConstantRow(Index::MAX);

    /// The row as a table index; that of `NONE` is past the end of every table.
    fn slot(self) -> usize {
        usize::try_from(self.0).expect("an index fits usize")
    }
}

/// A value together with the module's table of constants: what [`Module::value`] gives. It
/// reads as the [`Value`] it points to, and [`ValueRef::constant`] borrows from the module, not
/// from the view.
#[derive(Clone, Copy, Debug)]
pub struct ValueRef<'a> {
    value: &'a Value,
    constants: &'a [Option<Constant>],
}

impl std::ops::Deref for ValueRef<'_> {
    type Target = Value;
    fn deref(&self) -> &Value {
        self.value
    }
}

impl<'a> ValueRef<'a> {
    /// The literal or the expression the value stands for, if it is one.
    pub fn constant(self) -> Option<&'a Constant> {
        self.constants.get(self.value.constant_row.slot())?.as_ref()
    }
}

/// The ends and length of a value's use list, whose members are linked through their
/// [`Operand`]s (doc/llvm_ir_layout.md). The order is the order uses were added in, with
/// removed ones unlinked in place, as the `Vec` it replaces kept it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct UseList {
    first: Link,
    last: Link,
    len: Index,
}

impl Default for UseList {
    fn default() -> Self {
        UseList {
            first: Link::NONE,
            last: Link::NONE,
            len: 0,
        }
    }
}

/// A use-list link: the row of an operand, or none. The module tag of a debug build's handle
/// is the list's own module, so a link keeps only the row.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Link(Index);

impl Link {
    const NONE: Link = Link(Index::MAX);

    fn to(slot: Option<OperandId>) -> Link {
        slot.map_or(Link::NONE, |slot| Link(slot.slot))
    }

    fn get(self, module: u64) -> Option<OperandId> {
        (self != Link::NONE).then(|| OperandId::new(module, self.0 as usize))
    }
}

impl UseList {
    fn is_empty(&self) -> bool {
        self.len == 0
    }

    fn len(&self) -> usize {
        usize::try_from(self.len).expect("a use count fits usize")
    }
}

/// The uses of a value, first to last: an iterator over its use list.
#[derive(Clone)]
pub struct Uses<'a> {
    operands: &'a UsePool,
    module: u64,
    front: Option<OperandId>,
    back: Option<OperandId>,
    len: usize,
}

impl Uses<'_> {
    pub fn is_empty(&self) -> bool {
        self.len == 0
    }

    pub fn contains(&self, slot: &OperandId) -> bool {
        self.clone().any(|use_| use_ == *slot)
    }

    pub fn to_vec(&self) -> Vec<OperandId> {
        self.clone().collect()
    }

    fn links(&self, slot: OperandId) -> &Use {
        self.operands
            .row(slot.slot())
            .expect("a use list links live operands")
    }
}

impl Iterator for Uses<'_> {
    type Item = OperandId;

    fn next(&mut self) -> Option<OperandId> {
        if self.len == 0 {
            return None;
        }
        let slot = self.front?;
        self.len -= 1;
        self.front = self.links(slot).next.get(self.module);
        Some(slot)
    }

    fn size_hint(&self) -> (usize, Option<usize>) {
        (self.len, Some(self.len))
    }
}

impl DoubleEndedIterator for Uses<'_> {
    fn next_back(&mut self) -> Option<OperandId> {
        if self.len == 0 {
            return None;
        }
        let slot = self.back?;
        self.len -= 1;
        self.back = self.links(slot).prev.get(self.module);
        Some(slot)
    }
}

impl ExactSizeIterator for Uses<'_> {}

impl std::fmt::Debug for Uses<'_> {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_list().entries(self.clone()).finish()
    }
}

impl PartialEq<[OperandId]> for Uses<'_> {
    fn eq(&self, other: &[OperandId]) -> bool {
        self.len == other.len() && self.clone().eq(other.iter().copied())
    }
}

impl PartialEq<&[OperandId]> for Uses<'_> {
    fn eq(&self, other: &&[OperandId]) -> bool {
        *self == **other
    }
}

impl<const N: usize> PartialEq<[OperandId; N]> for Uses<'_> {
    fn eq(&self, other: &[OperandId; N]) -> bool {
        *self == other[..]
    }
}

impl<const N: usize> PartialEq<&[OperandId; N]> for Uses<'_> {
    fn eq(&self, other: &&[OperandId; N]) -> bool {
        *self == other[..]
    }
}

impl PartialEq<Vec<OperandId>> for Uses<'_> {
    fn eq(&self, other: &Vec<OperandId>) -> bool {
        *self == other[..]
    }
}

impl PartialEq<&Vec<OperandId>> for Uses<'_> {
    fn eq(&self, other: &&Vec<OperandId>) -> bool {
        *self == other[..]
    }
}

/// Where an unlinked use was, for [`Module::relink_use`].
#[derive(Clone, Copy, Debug)]
struct UnlinkedUse {
    value: ValueId,
    slot: OperandId,
    prev: Link,
    next: Link,
}

/// A value's use list as it was, for [`Module::restore_uses`] after a failed edit.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct SavedUses {
    value: ValueId,
    list: UseList,
    links: Vec<(OperandId, Link, Link)>,
}

impl Value {
    /// LLVM's Constant category, including global/function/alias/ifunc
    /// addresses. The `constant` payload exists only on literal/expression
    /// values; this query is independent of a global's storage mutability.
    pub fn is_constant(&self) -> bool {
        matches!(
            self.kind,
            ValueKind::Constant
                | ValueKind::Global(_)
                | ValueKind::Function(_)
                | ValueKind::IndirectSymbol(_)
        )
    }

    /// The number of uses.
    pub fn use_count(&self) -> usize {
        self.uses.len()
    }

    /// Whether the value has no uses.
    pub fn has_no_uses(&self) -> bool {
        self.uses.is_empty()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Operand {
    pub owner: OperandOwner,
    pub index: usize,
    pub value: Option<ValueId>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum OperandOwner {
    Instruction(InstructionId),
    Global(GlobalId),
    Function(FunctionId),
    IndirectSymbol(IndirectSymbolId),
    Constant(ValueId),
    Metadata(MetadataId),
    MetadataAsValue(MetadataAsValueId),
    DebugRecord(DebugRecordId),
}

#[derive(Debug)]
pub struct Instruction {
    pub opcode: Opcode,
    pub parent: BlockId,
    operands: OperandRange,
    pub result: Option<ValueId>,
    data: Payload,
    metadata: MetadataRange,
}

/// An instruction together with the module tables its data may live in: what
/// [`Module::instruction`] gives. It reads as the [`Instruction`] it points to, and its
/// accessors return borrows of the module, not of the view.
#[derive(Clone, Copy, Debug)]
pub struct InstructionRef<'a> {
    instruction: &'a Instruction,
    payloads: &'a Payloads,
}

impl<'a> std::ops::Deref for InstructionRef<'a> {
    type Target = Instruction;
    fn deref(&self) -> &Instruction {
        self.instruction
    }
}

impl<'a> InstructionRef<'a> {
    /// The instruction itself.
    pub fn get(self) -> &'a Instruction {
        self.instruction
    }

    pub fn operands(self) -> &'a [OperandId] {
        self.payloads.operands(self.instruction.operands)
    }

    pub fn metadata(self) -> &'a [MetadataAttachment] {
        self.payloads.metadata(self.instruction.metadata)
    }

    pub fn bundle_inputs(self, index: usize) -> Option<&'a [OperandId]> {
        self.operands()
            .get(self.call_properties()?.bundle_operand_range(index)?)
    }

    pub fn call_destinations(self) -> Option<&'a [OperandId]> {
        if !matches!(self.opcode, Opcode::Invoke | Opcode::CallBr) {
            return None;
        }
        Some(self.call_operands()?.destinations)
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum InstructionData {
    Plain,
    IntegerArithmetic(IntegerFlags),
    FloatingArithmetic(FastMathFlags),
    Phi(FastMathFlags),
    Cast(CastProperties),
    Select(FastMathFlags),
    IntegerCompare(Option<IcmpProperties>),
    FloatingCompare(Option<FcmpProperties>),
    GetElementPtr(Option<GepProperties>),
    AggregateIndices(Option<Vec<u64>>),
    Alloca(Option<AllocaProperties>),
    Memory(MemoryProperties),
    Fence(Option<FenceProperties>),
    CmpXchg(Option<CmpXchgProperties>),
    AtomicRmw(Option<AtomicRmwProperties>),
    LandingPad(Option<LandingPadProperties>),
    CatchSwitch(Option<CatchSwitchProperties>),
    Call(Option<CallProperties>),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CallProperties {
    pub return_type: TypeRef,
    pub argument_types: Vec<TypeRef>,
    pub fast_math: FastMathFlags,
    pub tail_kind: TailCallKind,
    pub calling_convention: CallingConvention,
    pub address_space: u32,
    pub function_type: Option<TypeRef>,
    pub forward_varargs: bool,
    pub operand_bundles: Vec<OperandBundle>,
    pub call_attributes: std::sync::Arc<CallAttributes>,
}

/// Ordered call-site attributes. A group reference stays a reference, and
/// an empty list for an argument still occupies its position.
#[derive(Clone, Debug, Default, PartialEq, Eq, Hash)]
pub struct CallAttributes {
    pub return_attributes: Vec<Attribute>,
    pub argument_attributes: Vec<Vec<Attribute>>,
    pub attributes: Vec<Attribute>,
    pub attribute_groups: Vec<AttributeGroupId>,
}

impl std::ops::Deref for CallProperties {
    type Target = CallAttributes;
    fn deref(&self) -> &Self::Target {
        &self.call_attributes
    }
}
impl std::ops::DerefMut for CallProperties {
    fn deref_mut(&mut self) -> &mut Self::Target {
        std::sync::Arc::make_mut(&mut self.call_attributes)
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct OperandBundle {
    pub tag: Vec<u8>,
    pub input_types: Vec<TypeRef>,
}

impl OperandBundle {
    /// Construct a built-in bundle; its input values occupy ordinary operand
    /// slots in the containing call, in this type order.
    pub fn new(kind: OperandBundleKind, input_types: Vec<TypeRef>) -> Self {
        Self {
            tag: kind.tag().to_vec(),
            input_types,
        }
    }

    /// Classify a built-in tag. Unknown extension tags retain their exact bytes.
    pub fn kind(&self) -> Option<OperandBundleKind> {
        OperandBundleKind::from_tag(&self.tag)
    }
}

impl CallProperties {
    /// Properties for an ordinary C call in address space zero, without
    /// attributes or operand bundles.
    /// Module construction and edits validate the supplied types and callee.
    pub fn new(return_type: TypeRef, argument_types: Vec<TypeRef>) -> Self {
        let argument_attributes = vec![Vec::new(); argument_types.len()];
        Self {
            return_type,
            argument_types,
            call_attributes: CallAttributes {
                argument_attributes,
                ..Default::default()
            }
            .into(),
            fast_math: FastMathFlags::default(),
            tail_kind: TailCallKind::None,
            calling_convention: CallingConvention::C,
            address_space: 0,
            function_type: None,
            forward_varargs: false,
            operand_bundles: Vec::new(),
        }
    }

    pub fn input_types(&self) -> impl Iterator<Item = &TypeRef> {
        self.argument_types.iter().chain(
            self.operand_bundles
                .iter()
                .flat_map(|bundle| bundle.input_types.iter()),
        )
    }

    pub fn bundle_operand_range(&self, index: usize) -> Option<std::ops::Range<usize>> {
        let bundle = self.operand_bundles.get(index)?;
        let start = 1
            + self.argument_types.len()
            + self.operand_bundles[..index]
                .iter()
                .map(|bundle| bundle.input_types.len())
                .sum::<usize>();
        Some(start..start + bundle.input_types.len())
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum TailCallKind {
    #[default]
    None,
    Tail,
    MustTail,
    NoTail,
}

impl TailCallKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::None => "",
            Self::Tail => "tail",
            Self::MustTail => "musttail",
            Self::NoTail => "notail",
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct CastFlags {
    pub nuw: bool,
    pub nsw: bool,
    pub nneg: bool,
    pub nonnull: bool,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct CastProperties {
    pub flags: CastFlags,
    pub fast_math: FastMathFlags,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct IcmpProperties {
    pub predicate: IcmpPredicate,
    pub samesign: bool,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct FastMathFlags {
    pub reassoc: bool,
    pub nnan: bool,
    pub ninf: bool,
    pub nsz: bool,
    pub arcp: bool,
    pub contract: bool,
    pub afn: bool,
}

impl FastMathFlags {
    pub fn fast() -> Self {
        Self {
            reassoc: true,
            nnan: true,
            ninf: true,
            nsz: true,
            arcp: true,
            contract: true,
            afn: true,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct FcmpProperties {
    pub predicate: FcmpPredicate,
    pub flags: FastMathFlags,
}

fn float_type(types: &TypeTable, ty: &Type) -> bool {
    match ty {
        Type::Vector { element, .. } => float_width(&types[*element]).is_some(),
        _ => float_width(ty).is_some(),
    }
}

fn supports_fast_math_type(types: &TypeTable, ty: &Type) -> bool {
    match ty {
        Type::Array { element, .. } => supports_fast_math_type(types, &types[*element]),
        Type::Struct { fields, .. }
            if !fields.is_empty() && fields.iter().all(|field| field == &fields[0]) =>
        {
            supports_fast_math_type(types, &types[fields[0]])
        }
        _ => float_type(types, ty),
    }
}

fn float_comparison_result_type(types: &TypeTable, operand: &Type) -> Option<Type> {
    match operand {
        Type::Vector {
            count,
            scalable,
            element,
        } if float_width(&types[*element]).is_some() => Some(Type::Vector {
            count: *count,
            scalable: *scalable,
            element: TypeRef::I1,
        }),
        ty if float_width(ty).is_some() => Some(Type::Integer(1)),
        _ => None,
    }
}

fn gep_pointer_shape(types: &TypeTable, ty: &Type) -> Option<(u32, Option<(u64, bool)>)> {
    match ty {
        Type::Pointer { address_space } => Some((*address_space, None)),
        Type::Vector {
            count,
            scalable,
            element,
        } => match types[*element] {
            Type::Pointer { address_space } => Some((address_space, Some((*count, *scalable)))),
            _ => None,
        },
        _ => None,
    }
}

fn gep_integer_shape(types: &TypeTable, ty: &Type) -> Option<Option<(u64, bool)>> {
    match ty {
        Type::Integer(_) => Some(None),
        Type::Vector {
            count,
            scalable,
            element,
        } if matches!(types[*element], Type::Integer(_)) => Some(Some((*count, *scalable))),
        _ => None,
    }
}

fn comparison_result_type(types: &TypeTable, operand: &Type) -> Option<Type> {
    let integer_or_pointer = |ty: &Type| {
        matches!(
            ty,
            Type::Integer(_) | Type::Pointer { .. } | Type::TypedPointer { .. }
        )
    };
    match operand {
        ty if integer_or_pointer(ty) => Some(Type::Integer(1)),
        Type::Vector {
            count,
            scalable,
            element,
        } if integer_or_pointer(&types[*element]) => Some(Type::Vector {
            count: *count,
            scalable: *scalable,
            element: TypeRef::I1,
        }),
        _ => None,
    }
}

fn valid_select_condition(condition: &Type, result: &Type) -> bool {
    if *condition == Type::Integer(1) {
        return true;
    }
    matches!((condition, result),
        (Type::Vector { count: a, scalable: sa, element }, Type::Vector { count: b, scalable: sb, .. })
        if a == b && sa == sb && *element == TypeRef::I1)
}

fn valid_cast_flags(opcode: &Opcode, flags: CastFlags) -> bool {
    match opcode {
        Opcode::Trunc => !flags.nneg && !flags.nonnull,
        Opcode::ZExt | Opcode::UIToFP => !flags.nuw && !flags.nsw && !flags.nonnull,
        Opcode::AddrSpaceCast => !flags.nuw && !flags.nsw && !flags.nneg,
        _ => flags == CastFlags::default(),
    }
}

fn valid_cast_fast_math(opcode: &Opcode, flags: FastMathFlags) -> bool {
    flags == FastMathFlags::default()
        || matches!(
            opcode,
            Opcode::FPTrunc | Opcode::FPExt | Opcode::UIToFP | Opcode::SIToFP
        )
}

fn float_width(ty: &Type) -> Option<u32> {
    match ty {
        Type::Half | Type::BFloat => Some(16),
        Type::Float => Some(32),
        Type::Double => Some(64),
        Type::X86Fp80 => Some(80),
        Type::Fp128 | Type::PpcFp128 => Some(128),
        _ => None,
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct MemoryProperties {
    pub volatile: bool,
    pub alignment: Option<u64>,
    pub atomic: Option<AtomicAccess>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct AtomicAccess {
    pub ordering: AtomicOrdering,
    pub sync_scope: Option<SyncScopeId>,
    pub elementwise: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct FenceProperties {
    pub ordering: AtomicOrdering,
    pub sync_scope: Option<SyncScopeId>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CmpXchgProperties {
    pub weak: bool,
    pub volatile: bool,
    pub success: AtomicOrdering,
    pub failure: AtomicOrdering,
    pub sync_scope: Option<SyncScopeId>,
    pub alignment: Option<u64>,
}

impl CmpXchgProperties {
    /// An ordering covering both outcomes, or None for invalid outcome orderings.
    pub fn merged_ordering(self) -> Option<AtomicOrdering> {
        self.success.cmpxchg_merged_ordering(self.failure)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct AtomicRmwProperties {
    pub operation: AtomicRmwOperation,
    pub volatile: bool,
    pub atomic: AtomicAccess,
    pub alignment: Option<u64>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LandingPadClause {
    Catch,
    Filter,
}

impl LandingPadClause {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Catch => "catch",
            Self::Filter => "filter",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LandingPadProperties {
    pub cleanup: bool,
    pub clauses: Vec<LandingPadClause>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CatchSwitchProperties {
    pub unwind_to_caller: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AllocaProperties {
    pub allocated_type: TypeRef,
    pub inalloca: bool,
    pub swifterror: bool,
    pub alignment: Option<u64>,
    pub address_space: u32,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum GepInRange {
    /// Legacy marker on one index, numbered from zero after the base pointer.
    Index(usize),
    /// Modern byte bounds relative to the result pointer.
    Range {
        start: IntegerValue,
        end: IntegerValue,
    },
}

impl GepInRange {
    fn valid_for_indices(&self, count: usize) -> bool {
        match self {
            Self::Index(index) => *index < count,
            Self::Range { start, end } => start < end,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct GepProperties {
    pub source_element_type: TypeRef,
    pub inbounds: bool,
    pub nusw: bool,
    pub nuw: bool,
    /// Only constant expressions may have an inrange constraint.
    pub inrange: Option<GepInRange>,
    /// A byte-offset add made by a pass (Python's `PtrAdd`), not a GEP written in the
    /// input; both print as `getelementptr i8` but become different generic operations.
    pub ptr_add: bool,
}

/// Operand layout of the instruction forms currently accepted by the editable
/// graph. The opcode and operand count determine the form for overloaded
/// terminators such as `ret` and `br`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum InstructionForm {
    ReturnVoid,
    ReturnValue,
    Branch,
    ConditionalBranch,
    Switch,
    IndirectBranch,
    Phi,
    IntegerBinary,
    FloatingNegate,
    FloatingBinary,
    IntegerCompare,
    FloatingCompare,
    Select,
    Freeze,
    VAArg,
    Cast,
    ExtractValue,
    InsertValue,
    ExtractElement,
    InsertElement,
    ShuffleVector,
    Alloca,
    Unreachable,
    GetElementPtr,
    Load,
    Store,
    Fence,
    CmpXchg,
    AtomicRmw,
    Call,
    Invoke,
    CallBr,
    LandingPad,
    Resume,
    CatchSwitch,
    CatchPad,
    CleanupPad,
    CatchRet,
    CleanupRet,
}

impl InstructionForm {
    // Shared structural classification; result/operand types are checked by
    // for_signature and the module's semantic validators.
    fn for_operands(opcode: &Opcode, operand_count: usize) -> Result<Self, IrError> {
        Ok(match (opcode, operand_count) {
            (Opcode::Ret, 0) => Self::ReturnVoid,
            (Opcode::Ret, 1) => Self::ReturnValue,
            (Opcode::Br, 1) => Self::Branch,
            (Opcode::Br, 3) => Self::ConditionalBranch,
            (Opcode::Switch, count) if count >= 2 && count % 2 == 0 => Self::Switch,
            (Opcode::IndirectBr, count) if count >= 1 => Self::IndirectBranch,
            (Opcode::Phi, count) if count % 2 == 0 => Self::Phi,
            (Opcode::ICmp, 2) => Self::IntegerCompare,
            (Opcode::FCmp, 2) => Self::FloatingCompare,
            (Opcode::FNeg, 1) => Self::FloatingNegate,
            (Opcode::Select, 3) => Self::Select,
            (Opcode::Freeze, 1) => Self::Freeze,
            (Opcode::VAArg, 1) => Self::VAArg,
            (Opcode::ExtractValue, 1) => Self::ExtractValue,
            (Opcode::InsertValue, 2) => Self::InsertValue,
            (Opcode::ExtractElement, 2) => Self::ExtractElement,
            (Opcode::InsertElement, 3) => Self::InsertElement,
            (Opcode::ShuffleVector, 3) => Self::ShuffleVector,
            (Opcode::Alloca, 0 | 1) => Self::Alloca,
            (_, 1) if opcode.is_cast() => Self::Cast,
            (Opcode::Unreachable, 0) => Self::Unreachable,
            (Opcode::GetElementPtr, count) if count >= 1 => Self::GetElementPtr,
            (Opcode::Load, 1) => Self::Load,
            (Opcode::Store, 2) => Self::Store,
            (Opcode::Fence, 0) => Self::Fence,
            (Opcode::CmpXchg, 3) => Self::CmpXchg,
            (Opcode::AtomicRmw, 2) => Self::AtomicRmw,
            (Opcode::Call, count) if count >= 1 => Self::Call,
            (Opcode::Invoke, count) if count >= 3 => Self::Invoke,
            (Opcode::CallBr, count) if count >= 2 => Self::CallBr,
            (Opcode::LandingPad, _) => Self::LandingPad,
            (Opcode::Resume, 1) => Self::Resume,
            (Opcode::CatchSwitch, count) if count >= 2 => Self::CatchSwitch,
            (Opcode::CatchPad, count) if count >= 1 => Self::CatchPad,
            (Opcode::CleanupPad, count) if count >= 1 => Self::CleanupPad,
            (Opcode::CatchRet, 2) => Self::CatchRet,
            (Opcode::CleanupRet, 1 | 2) => Self::CleanupRet,
            (_, 2) if opcode.is_integer_binary_operator() => Self::IntegerBinary,
            (_, 2) if opcode.is_floating_binary_operator() => Self::FloatingBinary,
            (
                Opcode::Ret
                | Opcode::Br
                | Opcode::Switch
                | Opcode::IndirectBr
                | Opcode::Phi
                | Opcode::ICmp
                | Opcode::FCmp
                | Opcode::FNeg
                | Opcode::Select
                | Opcode::Freeze
                | Opcode::VAArg
                | Opcode::Resume
                | Opcode::CatchSwitch
                | Opcode::CatchPad
                | Opcode::CleanupPad
                | Opcode::CatchRet
                | Opcode::CleanupRet
                | Opcode::ExtractValue
                | Opcode::InsertValue
                | Opcode::ExtractElement
                | Opcode::InsertElement
                | Opcode::ShuffleVector
                | Opcode::Alloca
                | Opcode::Trunc
                | Opcode::ZExt
                | Opcode::SExt
                | Opcode::FPTrunc
                | Opcode::FPExt
                | Opcode::FPToUI
                | Opcode::FPToSI
                | Opcode::UIToFP
                | Opcode::SIToFP
                | Opcode::IntToPtr
                | Opcode::PtrToInt
                | Opcode::PtrToAddr
                | Opcode::BitCast
                | Opcode::AddrSpaceCast
                | Opcode::Unreachable,
                _,
            )
            | (
                Opcode::Add
                | Opcode::Sub
                | Opcode::Mul
                | Opcode::UDiv
                | Opcode::SDiv
                | Opcode::URem
                | Opcode::SRem
                | Opcode::Shl
                | Opcode::LShr
                | Opcode::AShr
                | Opcode::And
                | Opcode::Or
                | Opcode::Xor,
                _,
            )
            | (
                Opcode::GetElementPtr
                | Opcode::Load
                | Opcode::Store
                | Opcode::Call
                | Opcode::Invoke
                | Opcode::CallBr
                | Opcode::Fence
                | Opcode::CmpXchg
                | Opcode::AtomicRmw,
                _,
            ) => {
                return Err(IrError::InvalidOperandCount);
            }
            (Opcode::FAdd | Opcode::FSub | Opcode::FMul | Opcode::FDiv | Opcode::FRem, _) => {
                return Err(IrError::InvalidOperandCount);
            }
            _ => return Err(IrError::UnsupportedOpcode),
        })
    }

    fn for_signature(
        types: &TypeTable,
        opcode: &Opcode,
        result_type: Option<&Type>,
        operand_count: usize,
    ) -> Result<Self, IrError> {
        if result_type.is_some_and(|ty| !valid_instruction_result_type(opcode, ty)) {
            return Err(IrError::TypeMismatch);
        }
        let form = Self::for_operands(opcode, operand_count)?;
        match form {
            Self::ReturnVoid
            | Self::ReturnValue
            | Self::Branch
            | Self::ConditionalBranch
            | Self::Switch
            | Self::IndirectBranch
            | Self::Unreachable
            | Self::Resume
            | Self::CatchRet
            | Self::CleanupRet
                if result_type.is_some() =>
            {
                Err(IrError::TypeMismatch)
            }
            Self::Phi if result_type.is_none() => Err(IrError::TypeMismatch),
            Self::IntegerBinary if !result_type.is_some_and(|ty| integer_type(types, ty)) => {
                Err(IrError::TypeMismatch)
            }
            Self::FloatingNegate | Self::FloatingBinary
                if !result_type.is_some_and(|ty| float_type(types, ty)) =>
            {
                Err(IrError::TypeMismatch)
            }
            Self::IntegerCompare
                if !result_type.is_some_and(|ty| {
                    *ty == Type::Integer(1)
                        || matches!(ty, Type::Vector { element, .. } if *element == TypeRef::I1)
                }) =>
            {
                Err(IrError::TypeMismatch)
            }
            Self::FloatingCompare
                if !result_type.is_some_and(|ty| {
                    *ty == Type::Integer(1)
                        || matches!(ty, Type::Vector { element, .. } if *element == TypeRef::I1)
                }) =>
            {
                Err(IrError::TypeMismatch)
            }
            Self::Select
            | Self::Freeze
            | Self::ExtractValue
            | Self::InsertValue
            | Self::ExtractElement
            | Self::InsertElement
            | Self::ShuffleVector
                if result_type.is_none() =>
            {
                Err(IrError::TypeMismatch)
            }
            Self::Cast if result_type.is_none() => Err(IrError::TypeMismatch),
            Self::Alloca if !matches!(result_type, Some(Type::Pointer { .. })) => {
                Err(IrError::TypeMismatch)
            }
            Self::GetElementPtr
                if result_type.is_none_or(|ty| gep_pointer_shape(types, ty).is_none()) =>
            {
                Err(IrError::TypeMismatch)
            }
            Self::Load if result_type.is_none() => Err(IrError::TypeMismatch),
            Self::Load
                if result_type.is_some_and(|ty| {
                    matches!(
                        ty,
                        Type::Void
                            | Type::Label
                            | Type::Metadata
                            | Type::Token
                            | Type::Function { .. }
                    )
                }) =>
            {
                Err(IrError::TypeMismatch)
            }
            Self::Store | Self::Fence if result_type.is_some() => Err(IrError::TypeMismatch),
            Self::CmpXchg if !matches!(result_type, Some(Type::Struct { fields, packed: false }) if fields.len() == 2 && fields[1] == TypeRef::I1) => {
                Err(IrError::TypeMismatch)
            }
            Self::AtomicRmw if result_type.is_none() => Err(IrError::TypeMismatch),
            Self::LandingPad
                if result_type.is_none_or(|ty| {
                    matches!(
                        ty,
                        Type::Void | Type::Label | Type::Metadata | Type::Function { .. }
                    )
                }) =>
            {
                Err(IrError::TypeMismatch)
            }
            Self::CatchSwitch | Self::CatchPad | Self::CleanupPad
                if result_type != Some(&Type::Token) =>
            {
                Err(IrError::TypeMismatch)
            }
            Self::VAArg
                if result_type.is_none_or(|ty| {
                    matches!(
                        ty,
                        Type::Void
                            | Type::Label
                            | Type::Metadata
                            | Type::Token
                            | Type::Function { .. }
                    )
                }) =>
            {
                Err(IrError::TypeMismatch)
            }
            _ => Ok(form),
        }
    }
}

impl<'a> InstructionRef<'a> {
    /// Conservative removal eligibility when the result has no semantic uses.
    /// Calls, synchronization, volatile memory, exception pads, and control
    /// flow require preservation. Ordinary unused loads may be removed.
    /// Module::instruction_is_removable_if_unused additionally uses linked
    /// call contracts and memory ordering to make a contextual decision.
    pub fn is_removable_if_unused(self) -> bool {
        match self.opcode {
            Opcode::FNeg
            | Opcode::Add
            | Opcode::FAdd
            | Opcode::Sub
            | Opcode::FSub
            | Opcode::Mul
            | Opcode::FMul
            | Opcode::UDiv
            | Opcode::SDiv
            | Opcode::FDiv
            | Opcode::URem
            | Opcode::SRem
            | Opcode::FRem
            | Opcode::Shl
            | Opcode::LShr
            | Opcode::AShr
            | Opcode::And
            | Opcode::Or
            | Opcode::Xor
            | Opcode::Alloca
            | Opcode::GetElementPtr
            | Opcode::PtrAdd
            | Opcode::Trunc
            | Opcode::ZExt
            | Opcode::SExt
            | Opcode::FPTrunc
            | Opcode::FPExt
            | Opcode::FPToUI
            | Opcode::FPToSI
            | Opcode::UIToFP
            | Opcode::SIToFP
            | Opcode::PtrToInt
            | Opcode::IntToPtr
            | Opcode::BitCast
            | Opcode::AddrSpaceCast
            | Opcode::PtrToAddr
            | Opcode::ICmp
            | Opcode::FCmp
            | Opcode::Phi
            | Opcode::Select
            | Opcode::Freeze
            | Opcode::ExtractElement
            | Opcode::InsertElement
            | Opcode::ShuffleVector
            | Opcode::ExtractValue
            | Opcode::InsertValue => true,
            Opcode::Load => self
                .memory_properties()
                .is_some_and(|properties| !properties.volatile && properties.atomic.is_none()),
            _ => false,
        }
    }

    pub fn fence_properties(self) -> Option<FenceProperties> {
        match self.instruction.data {
            Payload::Fence(properties) => properties,
            _ => None,
        }
    }
    pub fn cmpxchg_properties(self) -> Option<CmpXchgProperties> {
        self.payloads.cmpxchg(&self.instruction.data)
    }
    pub fn atomic_rmw_properties(self) -> Option<AtomicRmwProperties> {
        self.payloads.atomic_rmw(&self.instruction.data)
    }

    /// The instruction's data, assembled from its inline part or its row.
    pub fn data(self) -> InstructionData {
        self.payloads.load(&self.instruction.data)
    }

    /// Whether the two instructions, of one module, have equal data.
    pub fn same_data(self, other: InstructionRef<'_>) -> bool {
        self.payloads
            .equal(&self.instruction.data, &other.instruction.data)
    }

    /// The data of a kind stored inline (flags, casts, compares, fences), without copying a
    /// table row; `None` for the kinds with a row of their own.
    pub fn small_data(self) -> Option<InstructionData> {
        self.instruction
            .data
            .is_inline()
            .then(|| self.payloads.load(&self.instruction.data))
    }

    pub fn landing_pad_properties(self) -> Option<&'a LandingPadProperties> {
        self.payloads.landing_pad(&self.instruction.data)
    }

    pub fn catch_switch_properties(self) -> Option<CatchSwitchProperties> {
        match self.instruction.data {
            Payload::CatchSwitch(properties) => properties,
            _ => None,
        }
    }

    pub fn catch_switch_handlers(self) -> Option<&'a [OperandId]> {
        match self.operand_roles()? {
            InstructionOperands::CatchSwitch { handlers, .. } => Some(handlers),
            _ => None,
        }
    }

    pub fn integer_flags(self) -> Option<IntegerFlags> {
        match self.instruction.data {
            Payload::IntegerArithmetic(flags) => Some(flags),
            _ => None,
        }
    }

    pub fn cast_flags(self) -> Option<CastFlags> {
        self.cast_properties().map(|properties| properties.flags)
    }

    pub fn cast_properties(self) -> Option<CastProperties> {
        match self.instruction.data {
            Payload::Cast(properties) => Some(properties),
            _ => None,
        }
    }

    pub fn icmp_predicate(self) -> Option<IcmpPredicate> {
        self.icmp_properties()
            .map(|properties| properties.predicate)
    }

    pub fn icmp_properties(self) -> Option<IcmpProperties> {
        match self.instruction.data {
            Payload::IntegerCompare(properties) => properties,
            _ => None,
        }
    }

    pub fn fast_math_flags(self) -> Option<FastMathFlags> {
        match self.instruction.data {
            Payload::FloatingArithmetic(flags) | Payload::Select(flags) | Payload::Phi(flags) => {
                Some(flags)
            }
            Payload::Cast(properties) => Some(properties.fast_math),
            Payload::Call(_) => self
                .call_properties()
                .map(|properties| properties.fast_math),
            Payload::FloatingCompare(Some(properties)) => Some(properties.flags),
            _ => None,
        }
    }

    pub fn fcmp_properties(self) -> Option<FcmpProperties> {
        match self.instruction.data {
            Payload::FloatingCompare(properties) => properties,
            _ => None,
        }
    }

    pub fn fcmp_predicate(self) -> Option<FcmpPredicate> {
        self.fcmp_properties()
            .map(|properties| properties.predicate)
    }

    pub fn gep_properties(self) -> Option<&'a GepProperties> {
        self.payloads.gep(&self.instruction.data)
    }

    pub fn aggregate_indices(self) -> Option<&'a [u64]> {
        self.payloads.aggregate_indices(&self.instruction.data)
    }

    pub fn alloca_properties(self) -> Option<&'a AllocaProperties> {
        self.payloads.alloca(&self.instruction.data)
    }

    pub fn memory_properties(self) -> Option<MemoryProperties> {
        self.payloads.memory(&self.instruction.data)
    }

    pub fn call_properties(self) -> Option<&'a CallProperties> {
        self.payloads.call(&self.instruction.data)
    }
}

#[derive(Debug)]
pub struct Block {
    pub parent: FunctionId,
    pub value: ValueId,
    instructions: Vec<InstructionId>,
    items: Vec<BlockItem>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum BlockItem {
    Instruction(InstructionId),
    DebugRecord(DebugRecordId),
}

#[derive(Debug)]
pub struct DebugRecord {
    pub parent: BlockId,
    pub kind: DebugRecordKind,
    operands: Vec<OperandId>,
}

impl DebugRecord {
    pub fn operands(&self) -> &[OperandId] {
        &self.operands
    }
}

impl Block {
    pub fn items(&self) -> &[BlockItem] {
        &self.items
    }
    pub fn instructions(&self) -> &[InstructionId] {
        &self.instructions
    }
}

#[derive(Debug)]
pub struct Function {
    pub value: ValueId,
    pub return_type: TypeRef,
    pub variadic: bool,
    pub declaration: bool,
    /// A definition whose body [`Module::strip_definition`] dropped after its transfer: a
    /// declaration from then on, but still defined in the module (Python's
    /// `definition_stripped`).
    pub definition_stripped: bool,
    pub calling_convention: CallingConvention,
    properties: FunctionProperties,
    data: Vec<FunctionData>,
    metadata: Vec<MetadataAttachment>,
    attributes: Vec<Attribute>,
    return_attributes: Vec<Attribute>,
    argument_attributes: Vec<Vec<Attribute>>,
    attribute_groups: Vec<AttributeGroupId>,
    arguments: Vec<ValueId>,
    blocks: Vec<BlockId>,
    use_list_orders: Vec<UseListOrderId>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct FunctionProperties {
    pub linkage: Linkage,
    pub visibility: Visibility,
    pub dll_storage: DllStorage,
    pub dso_local: bool,
    pub unnamed_addr: UnnamedAddr,
    pub address_space: u32,
    pub section: Option<Vec<u8>>,
    pub partition: Option<Vec<u8>>,
    pub comdat: Option<ComdatId>,
    pub alignment: Option<u64>,
    /// `prefalign(N)`: the alignment the code generator gives the function when it optimizes for
    /// speed, in place of the target's default; none if the input does not say. The minimum,
    /// `align N`, is `alignment`.
    pub preferred_alignment: Option<u64>,
    pub gc: Option<Vec<u8>>,
}

impl FunctionProperties {
    pub fn implicit_dso_local(&self) -> bool {
        self.linkage.is_local()
            || self.visibility != Visibility::Default && self.linkage != Linkage::ExternWeak
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FunctionDataKind {
    Prefix,
    Prologue,
    Personality,
}

impl FunctionDataKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Prefix => "prefix",
            Self::Prologue => "prologue",
            Self::Personality => "personality",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FunctionData {
    pub kind: FunctionDataKind,
    pub ty: TypeRef,
    pub operand: OperandId,
}

#[derive(Debug)]
pub struct Global {
    pub value: ValueId,
    pub value_type: TypeRef,
    pub constant: bool,
    pub initializer: Option<OperandId>,
    pub alignment: Option<u64>,
    properties: GlobalProperties,
    metadata: Vec<MetadataAttachment>,
    attribute_groups: Vec<AttributeGroupId>,
    attributes: Vec<Attribute>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IndirectSymbolKind {
    Alias,
    IFunc,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SymbolModifierKind {
    DsoLocalEquivalent,
    NoCfi,
}

impl SymbolModifierKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::DsoLocalEquivalent => "dso_local_equivalent",
            Self::NoCfi => "no_cfi",
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct IndirectSymbolProperties {
    pub linkage: Linkage,
    pub visibility: Visibility,
    pub dll_storage: DllStorage,
    pub dso_local: bool,
    pub unnamed_addr: UnnamedAddr,
    pub thread_local: Option<ThreadLocalMode>,
    pub partition: Option<Vec<u8>>,
}

#[derive(Debug)]
pub struct IndirectSymbol {
    pub value: ValueId,
    pub kind: IndirectSymbolKind,
    pub value_type: TypeRef,
    pub target: OperandId,
    pub properties: IndirectSymbolProperties,
    metadata: Vec<MetadataAttachment>,
}

impl IndirectSymbol {
    pub fn metadata(&self) -> &[MetadataAttachment] {
        &self.metadata
    }
}

impl Global {
    pub fn properties(&self) -> &GlobalProperties {
        &self.properties
    }

    pub fn metadata(&self) -> &[MetadataAttachment] {
        &self.metadata
    }

    pub fn attribute_groups(&self) -> &[AttributeGroupId] {
        &self.attribute_groups
    }

    pub fn attributes(&self) -> &[Attribute] {
        &self.attributes
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Linkage {
    Private,
    Internal,
    Weak,
    WeakOdr,
    LinkOnce,
    LinkOnceOdr,
    AvailableExternally,
    Appending,
    Common,
    ExternWeak,
    #[default]
    External,
}

impl Linkage {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Private => "private",
            Self::Internal => "internal",
            Self::Weak => "weak",
            Self::WeakOdr => "weak_odr",
            Self::LinkOnce => "linkonce",
            Self::LinkOnceOdr => "linkonce_odr",
            Self::AvailableExternally => "available_externally",
            Self::Appending => "appending",
            Self::Common => "common",
            Self::ExternWeak => "extern_weak",
            Self::External => "external",
        }
    }

    pub fn is_local(self) -> bool {
        matches!(self, Self::Private | Self::Internal)
    }
}

impl std::str::FromStr for Linkage {
    type Err = ();

    fn from_str(value: &str) -> Result<Self, Self::Err> {
        Ok(match value {
            "private" => Self::Private,
            "internal" => Self::Internal,
            "weak" => Self::Weak,
            "weak_odr" => Self::WeakOdr,
            "linkonce" => Self::LinkOnce,
            "linkonce_odr" => Self::LinkOnceOdr,
            "available_externally" => Self::AvailableExternally,
            "appending" => Self::Appending,
            "common" => Self::Common,
            "extern_weak" => Self::ExternWeak,
            "external" => Self::External,
            _ => return Err(()),
        })
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Visibility {
    #[default]
    Default,
    Hidden,
    Protected,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum DllStorage {
    #[default]
    Default,
    Import,
    Export,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ThreadLocalMode {
    GeneralDynamic,
    LocalDynamic,
    InitialExec,
    LocalExec,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum UnnamedAddr {
    #[default]
    None,
    Global,
    Local,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GlobalSanitizer {
    NoAddress,
    NoHardwareAddress,
    MemoryTag,
    AddressDynamicInit,
}

impl GlobalSanitizer {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::NoAddress => "no_sanitize_address",
            Self::NoHardwareAddress => "no_sanitize_hwaddress",
            Self::MemoryTag => "sanitize_memtag",
            Self::AddressDynamicInit => "sanitize_address_dyninit",
        }
    }
}

/// The code models accepted by LLVM IR's global code_model property.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum CodeModel {
    Tiny,
    Small,
    Kernel,
    Medium,
    Large,
}
impl CodeModel {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Tiny => "tiny",
            Self::Small => "small",
            Self::Kernel => "kernel",
            Self::Medium => "medium",
            Self::Large => "large",
        }
    }
}
impl std::str::FromStr for CodeModel {
    type Err = ();
    fn from_str(value: &str) -> Result<Self, Self::Err> {
        Ok(match value {
            "tiny" => Self::Tiny,
            "small" => Self::Small,
            "kernel" => Self::Kernel,
            "medium" => Self::Medium,
            "large" => Self::Large,
            _ => return Err(()),
        })
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct GlobalProperties {
    pub linkage: Linkage,
    pub visibility: Visibility,
    pub dll_storage: DllStorage,
    pub dso_local: bool,
    pub thread_local: Option<ThreadLocalMode>,
    pub unnamed_addr: UnnamedAddr,
    pub address_space: u32,
    pub externally_initialized: bool,
    pub section: Option<Vec<u8>>,
    pub partition: Option<Vec<u8>>,
    pub code_model: Option<CodeModel>,
    pub comdat: Option<ComdatId>,
    pub sanitizers: Vec<GlobalSanitizer>,
}

impl GlobalProperties {
    pub fn implicit_dso_local(&self) -> bool {
        self.linkage.is_local()
            || self.visibility != Visibility::Default && self.linkage != Linkage::ExternWeak
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NamedTypeDefinition {
    pub name: TypeName,
    pub body: Option<TypeRef>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ComdatSelectionKind {
    Any,
    ExactMatch,
    Largest,
    NoDeduplicate,
    SameSize,
}

impl ComdatSelectionKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Any => "any",
            Self::ExactMatch => "exactmatch",
            Self::Largest => "largest",
            Self::NoDeduplicate => "nodeduplicate",
            Self::SameSize => "samesize",
        }
    }
}

impl std::str::FromStr for ComdatSelectionKind {
    type Err = ();

    fn from_str(value: &str) -> Result<Self, Self::Err> {
        Ok(match value {
            "any" => Self::Any,
            "exactmatch" => Self::ExactMatch,
            "largest" => Self::Largest,
            "nodeduplicate" => Self::NoDeduplicate,
            "samesize" => Self::SameSize,
            _ => return Err(()),
        })
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NamedComdat {
    pub name: ComdatName,
    pub selection_kind: Option<ComdatSelectionKind>,
}

thread_local! {
    /// `ParseOptions::python_declarations` of the parse in progress: intrinsic declarations are
    /// kept as written.
    pub static PYTHON_DECLARATIONS: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ModuleItem {
    SourceFilename,
    TargetDataLayout,
    TargetTriple,
    ModuleAsm(usize),
    Comdat(ComdatId),
    TypeDefinition(NamedTypeId),
    Function(FunctionId),
    Global(GlobalId),
    IndirectSymbol(IndirectSymbolId),
    NamedMetadata(NamedMetadataId),
    Metadata(MetadataId),
    AttributeGroup(AttributeGroupId),
    UseListOrder(UseListOrderId),
    Summary(SummaryId),
}

impl Function {
    /// Whether the module defines the function, now or before
    /// [`Module::strip_definition`] dropped its body (Python's `defined_in_module`).
    pub fn defined_in_module(&self) -> bool {
        !self.declaration || self.definition_stripped
    }

    pub fn use_list_orders(&self) -> &[UseListOrderId] {
        &self.use_list_orders
    }
    pub fn properties(&self) -> &FunctionProperties {
        &self.properties
    }
    pub fn data(&self) -> &[FunctionData] {
        &self.data
    }
    pub fn metadata(&self) -> &[MetadataAttachment] {
        &self.metadata
    }
    pub fn attributes(&self) -> &[Attribute] {
        &self.attributes
    }
    pub fn return_attributes(&self) -> &[Attribute] {
        &self.return_attributes
    }
    pub fn argument_attributes(&self, index: usize) -> Option<&[Attribute]> {
        self.argument_attributes.get(index).map(Vec::as_slice)
    }
    pub fn attribute_groups(&self) -> &[AttributeGroupId] {
        &self.attribute_groups
    }
    pub fn arguments(&self) -> &[ValueId] {
        &self.arguments
    }

    pub fn blocks(&self) -> &[BlockId] {
        &self.blocks
    }

    /// The position used in a blockaddress symbol, independent of all local names.
    pub(crate) fn block_address_labels(&self) -> impl Iterator<Item = (BlockId, u64)> + '_ {
        self.blocks
            .iter()
            .enumerate()
            .map(|(index, &block)| (block, index as u64))
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IrError {
    ForeignHandle,
    InvalidHandle,
    TypeMismatch,
    InvalidType,
    InvalidTypeDefinition,
    UnsizedType,
    CrossFunction,
    LiveUses,
    BrokenLink,
    MissingName,
    InvalidName,
    InvalidComdat,
    UnsupportedOpcode,
    InvalidConstant,
    InvalidFlags,
    InvalidInstructionData,
    InvalidInstructionRewrite,
    InvalidOperandCount,
    ConflictingOperandAssignment,
    ConflictingReturnAssignment,
    ConflictingValueMapping,
    InvalidPredicate,
    InvalidPhi,
    NonDominatingUse,
    InvalidDominanceUse,
    InvalidSsaDefinition,
    InvalidLcssa,
    InvalidConvergence,
    InvalidGep,
    InvalidAggregateIndex,
    InvalidShuffleMask,
    InvalidAlloca,
    InvalidSwiftError,
    InvalidInAlloca,
    InvalidPreallocated,
    InvalidIntrinsicUse,
    InvalidAssumption,
    InvalidSwitch,
    InvalidBlockAddress,
    DuplicateName,
    InvalidAlignment,
    InvalidDeclaration,
    InvalidEntryBlock,
    InvalidBlockOrder,
    InvalidCall,
    InvalidInlineAsmUse,
    InvalidGlobalProperties,
    InvalidGlobalValue,
    InvalidMetadata,
    ConflictingMetadataAssignment,
    InvalidModuleFlag,
    InvalidAttribute,
    InvalidIndirectSymbol,
    InterposableAlias,
    InvalidFunctionProperties,
    InvalidArgumentList,
    InvalidAtomic,
    InvalidException,
    InvalidDebugRecord,
    InvalidUseListOrder,
    InvalidSummary,
    InvalidBlockSplit,
    InvalidEdgeSplit,
    InvalidEdgeSelection,
    InvalidRangeMetadata,
    InvalidPointerMetadata,
    InvalidAliasScope,
    InvalidNoAliasScopeDeclaration,
    InvalidNoAliasScopeDomination,
    InvalidBranchWeights,
    InvalidFunctionProfile,
}

impl std::fmt::Display for IrError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(formatter, "{self:?}")
    }
}

impl std::error::Error for IrError {}

/// Conservative markers for storage contracts. Failed edits can set them,
/// so comparisons of the graph across rollback must ignore their values.
#[derive(Default)]
struct StorageSeen {
    inalloca: bool,
    swift_error: bool,
}

impl std::fmt::Debug for StorageSeen {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("StorageSeen")
    }
}

impl StorageSeen {
    fn record(&mut self, attribute: &Attribute) {
        match attribute.kind() {
            Some(AttributeKind::InAlloca) => self.inalloca = true,
            Some(AttributeKind::SwiftError) => self.swift_error = true,
            _ => {}
        }
    }
}

/// The semantic value graph for one LLVM module. Handles from another graph
/// are rejected, including when their slot numbers happen to match.
#[derive(Debug)]
pub struct Module {
    id: u64,
    items: Vec<ModuleItem>,
    source_filename: Option<Vec<u8>>,
    target_data_layout: Option<super::DataLayout>,
    /// The directive as written, printed back while the layout is unchanged.
    target_data_layout_text: Option<String>,
    target_triple: Option<Vec<u8>>,
    module_asm: Vec<Vec<u8>>,
    module_asm_options: Vec<Vec<(Vec<u8>, Vec<u8>)>>,
    comdats: Vec<NamedComdat>,
    comdat_indices: HashMap<ComdatName, ComdatId>,
    named_types: Vec<NamedTypeDefinition>,
    /// Bumped by every change to `named_types` (a definition added, renamed, given or bound
    /// a body), so that tables derived from them can be cached (`named_types_stamp`).
    named_types_version: u64,
    type_indices: HashMap<TypeName, usize>,
    /// Every type of the module, once each; the module's records hold refs into it.
    types: TypeTable,
    storage_seen: StorageSeen,
    defer_type_binding: bool,
    defer_instruction_metadata_contracts: bool,
    /// While recording, the values that lost a read, in order (`record_released_values`).
    released_values: Option<Vec<ValueId>>,
    /// A node being filled by the builder that reserved it, which nothing refers to yet: no
    /// instruction or call can depend on it, so its edits skip `check_metadata_contract_users`
    /// and the module-wide scans it does (`rewrite_fresh_metadata_data`).
    unreferenced_metadata: Option<MetadataId>,
    /// Fresh-reader construction: the function-local values in metadata are checked once, at
    /// the end (`check_metadata_scopes`), not as each operand or wrapper is added.
    defer_metadata_scopes: bool,
    functions: Vec<Option<Function>>,
    globals: Vec<Option<Global>>,
    indirect_symbols: Vec<Option<IndirectSymbol>>,
    inline_asm: Vec<InlineAsm>,
    metadata_values: Vec<Option<MetadataAsValue>>,
    sync_scopes: Vec<Vec<u8>>,
    /// Declarations made for a call that had none.
    implicit_functions: HashSet<FunctionId>,
    sync_scope_ids: HashMap<Vec<u8>, SyncScopeId>,
    debug_records: Vec<Option<DebugRecord>>,
    use_list_orders: Vec<UseListOrder>,
    summaries: Vec<SummaryEntry>,
    summary_numbers: HashMap<u64, SummaryId>,
    blocks: Vec<Option<Block>>,
    instructions: Vec<Option<Instruction>>,
    /// The data of the large instruction kinds, by kind.
    payloads: Payloads,
    values: Vec<Value>,
    /// What the constants among the values stand for; `None` for an erased one.
    constants: Vec<Option<Constant>>,
    // Type binding reinserts these in table order when aliases collapse.
    literal_constants: crate::hash::PreviousMap<(TypeRef, LiteralConstantKey), ValueId>,
    names: HashMap<ValueId, super::ValueName>,
    pub(crate) discard_value_names: bool,
    global_names: HashMap<Vec<u8>, ValueId>,
    operands: UsePool,
    pub metadata_kinds: MetadataKinds,
    metadata_nodes: Vec<MetadataNode>,
    metadata_numbers: HashMap<u64, MetadataId>,
    named_metadata: Vec<Option<NamedMetadata>>,
    attribute_groups: Vec<AttributeGroup>,
    attribute_group_numbers: HashMap<u64, AttributeGroupId>,
    /// Control flow analyses kept between requests; not part of the module's state.
    analyses: cfg_queries::AnalysisCache,
    /// See [`Module::set_python_constant_pooling`].
    python_constant_pooling: bool,
    /// The definitions [`Module::strip_definition`] has stripped: a strip changes names and
    /// leaves the arenas as long as they were (`arena_lengths`).
    stripped_definitions: u64,
}

/// See [`Module::shrink_tables`].
fn shrink_table<T>(table: &mut Vec<T>) {
    table.shrink_to(table.len() + table.len() / 8);
}

impl Default for Module {
    fn default() -> Self {
        Self::new()
    }
}

/// Shared only while filling or verifying a single instruction in operand
/// order. Neither operation changes the opcode, result type or arity.
#[derive(Default)]
pub(crate) struct InstructionChecks {
    form: Option<(InstructionId, InstructionForm)>,
    cases: HashSet<IntegerValue>,
}

enum OperandChecks<'a> {
    Single,
    InOrder(&'a mut InstructionChecks),
    // A batch can visit any subset in any order. Count all installed cases
    // once per switch, but report a duplicate only at a visited case.
    Batch(&'a mut HashMap<InstructionId, HashMap<IntegerValue, usize>>),
}

impl Module {
    pub fn new() -> Self {
        let id = NEXT_MODULE.fetch_add(1, Ordering::Relaxed);
        Self {
            id,
            items: Vec::new(),
            source_filename: None,
            target_data_layout: None,
            target_data_layout_text: None,
            target_triple: None,
            module_asm: Vec::new(),
            module_asm_options: Vec::new(),
            comdats: Vec::new(),
            comdat_indices: HashMap::default(),
            named_types: Vec::new(),
            named_types_version: 0,
            type_indices: HashMap::default(),
            types: TypeTable::new(),
            storage_seen: Default::default(),
            defer_type_binding: false,
            defer_instruction_metadata_contracts: false,
            released_values: None,
            unreferenced_metadata: None,
            defer_metadata_scopes: false,
            functions: Vec::new(),
            globals: Vec::new(),
            indirect_symbols: Vec::new(),
            inline_asm: Vec::new(),
            metadata_values: Vec::new(),
            sync_scopes: Vec::new(),
            implicit_functions: HashSet::default(),
            sync_scope_ids: HashMap::default(),
            debug_records: Vec::new(),
            use_list_orders: Vec::new(),
            summaries: Vec::new(),
            summary_numbers: HashMap::default(),
            blocks: Vec::new(),
            instructions: Vec::new(),
            payloads: Payloads::default(),
            values: Vec::new(),
            constants: Vec::new(),
            literal_constants: Default::default(),
            names: HashMap::default(),
            discard_value_names: false,
            global_names: HashMap::default(),
            operands: UsePool::new(id),
            metadata_kinds: MetadataKinds::default(),
            metadata_nodes: Vec::new(),
            metadata_numbers: HashMap::default(),
            named_metadata: Vec::new(),
            attribute_groups: Vec::new(),
            attribute_group_numbers: HashMap::default(),
            analyses: cfg_queries::AnalysisCache::default(),
            python_constant_pooling: false,
            stripped_definitions: 0,
        }
    }

    /// Share constants the way Python's constant pool does: a constant with operands is one
    /// shared value only where all its operands are pooled constants themselves. An expression
    /// over a global, a function or a block is then a value of its own each time it is made,
    /// so each place the IR text writes `getelementptr (i8, ptr @g, i64 8)` is another value.
    /// Passes tell values apart by identity (strength reduction takes them for different
    /// bases), so a compiler that is to produce what Python produces reads its input this way.
    /// Off (the default), structurally equal constants are always one value.
    pub fn set_python_constant_pooling(&mut self, enabled: bool) {
        self.python_constant_pooling = enabled;
    }

    fn check(&self, handle: impl Handle) -> Result<(), IrError> {
        if handle.belongs_to(self.id) {
            Ok(())
        } else {
            Err(IrError::ForeignHandle)
        }
    }

    pub fn items(&self) -> &[ModuleItem] {
        &self.items
    }

    pub fn use_list_order(&self, id: UseListOrderId) -> Result<&UseListOrder, IrError> {
        self.check(id)?;
        self.use_list_orders
            .get(id.slot())
            .ok_or(IrError::InvalidHandle)
    }

    pub fn reserve_use_list_order(
        &mut self,
        scope: Option<FunctionId>,
        indices: Vec<u32>,
    ) -> Result<UseListOrderId, IrError> {
        if let Some(scope) = scope {
            self.function(scope)?;
        }
        let id = UseListOrderId::new(self.id, self.use_list_orders.len());
        self.use_list_orders.push(UseListOrder {
            scope,
            target: None,
            indices,
            uses: Vec::new(),
            discarded: false,
        });
        if let Some(scope) = scope {
            self.functions[scope.slot()]
                .as_mut()
                .unwrap()
                .use_list_orders
                .push(id);
        } else {
            self.items.push(ModuleItem::UseListOrder(id));
        }
        Ok(id)
    }

    fn valid_use_list_indices(indices: &[u32]) -> bool {
        indices.len() >= 2
            && !indices.iter().any(|&index| index as usize >= indices.len())
            && indices.iter().copied().collect::<HashSet<_>>().len() == indices.len()
            && indices
                .iter()
                .enumerate()
                .any(|(position, &index)| position != index as usize)
    }

    fn use_list_target_value(&self, target: UseListTarget) -> Result<ValueId, IrError> {
        match target {
            UseListTarget::Value(value) => {
                self.value(value)?;
                Ok(value)
            }
            UseListTarget::Block(block) => Ok(self.block(block)?.value),
        }
    }

    /// LLVM User operands, excluding metadata/debug references and PHI incoming
    /// block links. Value::uses includes all of these auxiliary graph links so
    /// transformations can find and replace every reference.
    pub fn ordinary_uses(&self, value: ValueId) -> Result<Vec<OperandId>, IrError> {
        let mut uses = Vec::new();
        for slot in self.uses(value)? {
            let operand = self.operand(slot)?;
            match operand.owner {
                OperandOwner::Metadata(_)
                | OperandOwner::MetadataAsValue(_)
                | OperandOwner::DebugRecord(_) => continue,
                OperandOwner::Instruction(id)
                    if self.instruction(id)?.opcode == Opcode::Phi && operand.index % 2 == 1 =>
                {
                    continue;
                }
                _ => uses.push(slot),
            }
        }
        Ok(uses)
    }

    pub fn set_use_list_target(
        &mut self,
        id: UseListOrderId,
        target: UseListTarget,
    ) -> Result<(), IrError> {
        let order = self.use_list_order(id)?;
        if order.target.is_some() {
            return Err(IrError::InvalidUseListOrder);
        }
        let value = self.use_list_target_value(target)?;
        let current = self.uses(value)?.to_vec();
        let previous: Vec<_> = self
            .use_list_orders
            .iter()
            .enumerate()
            .filter_map(|(slot, entry)| {
                if entry
                    .target
                    .and_then(|target| self.use_list_target_value(target).ok())
                    == Some(value)
                    && entry.uses == current
                {
                    Some(slot)
                } else {
                    None
                }
            })
            .collect();
        if matches!(target, UseListTarget::Value(_))
            && self
                .value_function(value)?
                .is_some_and(|scope| Some(scope) != order.scope)
        {
            return Err(IrError::CrossFunction);
        }
        if matches!(target, UseListTarget::Block(_)) && order.scope.is_some() {
            return Err(IrError::InvalidUseListOrder);
        }
        let ordinary = self.ordinary_uses(value)?;
        if Self::valid_use_list_indices(&order.indices) && order.indices.len() == ordinary.len() {
            let mut ranked: Vec<_> = order
                .indices
                .iter()
                .copied()
                .zip(ordinary.iter().copied())
                .collect();
            ranked.sort_by_key(|&(rank, _)| rank);
            let mut reordered = ranked.into_iter().map(|(_, operand)| operand);
            let ordinary: HashSet<_> = ordinary.into_iter().collect();
            let mut uses = current;
            for slot in &mut uses {
                if ordinary.contains(slot) {
                    *slot = reordered.next().unwrap();
                }
            }
            self.set_uses(value, &uses);
        }
        let uses = self.uses(value)?.to_vec();
        for slot in previous {
            self.use_list_orders[slot].uses = uses.clone();
        }
        self.use_list_orders[id.slot()].uses = uses;
        self.use_list_orders[id.slot()].target = Some(target);
        Ok(())
    }

    pub fn use_list_order_is_active(&self, id: UseListOrderId) -> Result<bool, IrError> {
        let order = self.use_list_order(id)?;
        if order.discarded {
            return Ok(false);
        }
        let Some(target) = order.target else {
            return Err(IrError::InvalidUseListOrder);
        };
        Ok(self
            .use_list_target_value(target)
            .ok()
            .and_then(|value| self.uses(value).ok())
            .is_some_and(|uses| uses.eq(order.uses.iter().copied())))
    }

    /// Use-order directives describe the original assembly traversal. Operand,
    /// ordering, and root-visibility edits can invalidate them transitively
    /// even when a target's arena use list itself has not changed.
    fn discard_use_list_orders(&mut self) {
        for order in &mut self.use_list_orders {
            if order.target.is_some() {
                order.discarded = true;
            }
        }
    }

    pub fn intern_sync_scope(&mut self, name: Vec<u8>) -> SyncScopeId {
        if let Some(&id) = self.sync_scope_ids.get(&name) {
            return id;
        }
        let id = SyncScopeId::new(self.id, self.sync_scopes.len());
        self.sync_scopes.push(name.clone());
        self.sync_scope_ids.insert(name, id);
        id
    }

    pub fn sync_scope(&self, id: SyncScopeId) -> Result<&[u8], IrError> {
        self.check(id)?;
        self.sync_scopes
            .get(id.slot())
            .map(Vec::as_slice)
            .ok_or(IrError::InvalidHandle)
    }

    /// Whether the declaration was made for a call of a function the module did not declare.
    pub fn is_implicit_declaration(&self, function: FunctionId) -> bool {
        self.implicit_functions.contains(&function)
    }

    pub fn attribute_group(&self, id: AttributeGroupId) -> Result<&AttributeGroup, IrError> {
        self.check(id)?;
        self.attribute_groups
            .get(id.slot())
            .ok_or(IrError::InvalidHandle)
    }

    pub fn attribute_group_reference(&mut self, number: u64) -> AttributeGroupId {
        if let Some(&id) = self.attribute_group_numbers.get(&number) {
            return id;
        }
        let id = AttributeGroupId::new(self.id, self.attribute_groups.len());
        self.attribute_groups.push(AttributeGroup {
            number,
            attributes: None,
        });
        self.attribute_group_numbers.insert(number, id);
        id
    }

    /// LLVM's reader treats references with no source definition as empty.
    /// Native builders retain None for unresolved groups until explicitly defined.
    pub(crate) fn resolve_missing_attribute_groups(&mut self) {
        for group in &mut self.attribute_groups {
            if group.attributes.is_none() {
                group.attributes = Some(Vec::new());
            }
        }
    }

    pub fn define_attribute_group(
        &mut self,
        number: u64,
        attributes: Vec<Attribute>,
    ) -> Result<AttributeGroupId, IrError> {
        self.define_attribute_group_with_users(number, attributes, None)
    }

    pub(crate) fn define_attribute_group_with_users(
        &mut self,
        number: u64,
        attributes: Vec<Attribute>,
        users: Option<&[GroupUsers]>,
    ) -> Result<AttributeGroupId, IrError> {
        let attributes = self.prepare_attributes(attributes)?;
        if attributes.is_empty()
            || attributes
                .iter()
                .any(|attribute| !attribute.is_well_formed())
        {
            return Err(IrError::InvalidAttribute);
        }
        if let Some(&id) = self.attribute_group_numbers.get(&number) {
            let mut proposed = self.attribute_groups[id.slot()]
                .attributes
                .clone()
                .unwrap_or_default();
            proposed.extend(attributes);
            let replacement = Some((id, proposed.as_slice()));
            // An existing group can be extended before its first use.
            // Only native edits without the parser index require a full scan.
            let empty = GroupUsers::default();
            let indexed = users.map(|u| u.get(id.slot()).unwrap_or(&empty));
            let checked = self.check_indexed_attribute_uses(replacement, indexed);
            debug_assert_eq!(checked, self.check_attribute_uses(replacement));
            checked?;
            if !self.items.contains(&ModuleItem::AttributeGroup(id)) {
                self.items.push(ModuleItem::AttributeGroup(id));
            }
            self.attribute_groups[id.slot()].attributes = Some(proposed);
            return Ok(id);
        }
        let id = self.attribute_group_reference(number);
        self.attribute_groups[id.slot()].attributes = Some(attributes);
        self.items.push(ModuleItem::AttributeGroup(id));
        Ok(id)
    }

    pub fn add_global_attribute_group(
        &mut self,
        global: GlobalId,
        group: AttributeGroupId,
    ) -> Result<(), IrError> {
        let data = self.global(global)?;
        let mut groups = data.attribute_groups.clone();
        groups.push(group);
        self.check_global_attribute_set(&data.attributes, &groups, None)?;
        self.globals[global.slot()]
            .as_mut()
            .unwrap()
            .attribute_groups
            .push(group);
        Ok(())
    }

    pub fn add_global_attribute(
        &mut self,
        global: GlobalId,
        attribute: Attribute,
    ) -> Result<(), IrError> {
        let attribute = self.prepare_attribute(attribute)?;
        let data = self.global(global)?;
        let mut attributes = data.attributes.clone();
        attributes.push(attribute);
        self.check_global_attribute_set(&attributes, &data.attribute_groups, None)?;
        self.globals[global.slot()].as_mut().unwrap().attributes = attributes;
        Ok(())
    }

    pub fn metadata_node(&self, id: MetadataId) -> Result<&MetadataNode, IrError> {
        self.check(id)?;
        self.metadata_nodes
            .get(id.slot())
            .ok_or(IrError::InvalidHandle)
    }

    /// Context-owned metadata nodes in allocation order, including forward
    /// shells. Collect handles before editing; iteration borrows the arena.
    pub fn metadata_nodes(&self) -> impl DoubleEndedIterator<Item = (MetadataId, &MetadataNode)> {
        self.metadata_nodes
            .iter()
            .enumerate()
            .map(|(slot, node)| (MetadataId::new(self.id, slot), node))
    }

    /// The numbered node `!number`, if the module defines it.
    pub fn numbered_metadata(&self, number: u64) -> Option<MetadataId> {
        let id = *self.metadata_numbers.get(&number)?;
        self.metadata_nodes[id.slot()].data.is_some().then_some(id)
    }

    pub fn metadata_reference(&mut self, number: u64) -> MetadataId {
        if let Some(&id) = self.metadata_numbers.get(&number) {
            return id;
        }
        let id = MetadataId::new(self.id, self.metadata_nodes.len());
        self.metadata_nodes.push(MetadataNode {
            number: Some(number),
            distinct: false,
            data: None,
        });
        self.metadata_numbers.insert(number, id);
        id
    }

    pub fn define_metadata(
        &mut self,
        number: u64,
        distinct: bool,
        data: MetadataNodeData,
    ) -> Result<MetadataId, IrError> {
        if data.class() != MetadataClass::Node {
            return Err(IrError::InvalidMetadata);
        }
        let data = self.prepare_metadata_data(data)?;
        data.validate_types(&self.types)?;
        data.validate_debug(distinct)?;
        let owner = self
            .metadata_numbers
            .get(&number)
            .copied()
            .unwrap_or(MetadataId::new(self.id, self.metadata_nodes.len()));
        self.check_metadata_inputs(owner, &data)?;
        let id = self.metadata_reference(number);
        if self.metadata_nodes[id.slot()].data.is_some() {
            return Err(IrError::InvalidMetadata);
        }
        self.discard_use_list_orders();
        self.metadata_nodes[id.slot()].distinct = distinct;
        self.metadata_nodes[id.slot()].data = Some(data);
        self.items.push(ModuleItem::Metadata(id));
        Ok(id)
    }

    pub fn add_inline_metadata(
        &mut self,
        distinct: bool,
        data: MetadataNodeData,
    ) -> Result<MetadataId, IrError> {
        let data = self.prepare_metadata_data(data)?;
        data.validate_types(&self.types)?;
        data.validate_debug(distinct)?;
        let id = MetadataId::new(self.id, self.metadata_nodes.len());
        self.check_metadata_inputs(id, &data)?;
        self.metadata_nodes.push(MetadataNode {
            number: None,
            distinct,
            data: Some(data),
        });
        Ok(id)
    }

    pub fn reserve_inline_metadata(&mut self, distinct: bool) -> MetadataId {
        let id = MetadataId::new(self.id, self.metadata_nodes.len());
        self.metadata_nodes.push(MetadataNode {
            number: None,
            distinct,
            data: None,
        });
        id
    }

    /// Fill a reserved inline node or replace an installed payload without
    /// changing node identity. Numbered shells are first filled by define_metadata.
    /// Use rewrite_metadata_data to change typed inputs and their links jointly.
    pub fn set_metadata_data(
        &mut self,
        id: MetadataId,
        distinct: bool,
        data: MetadataNodeData,
    ) -> Result<(), IrError> {
        self.rewrite_metadata_data(id, distinct, data, &[])
    }

    pub fn add_named_metadata(
        &mut self,
        name: MetadataName,
        operands: Vec<MetadataId>,
    ) -> Result<NamedMetadataId, IrError> {
        if name.is_empty() {
            return Err(IrError::InvalidMetadata);
        }
        if self
            .named_metadata
            .iter()
            .flatten()
            .any(|entry| entry.name == name)
        {
            return Err(IrError::DuplicateName);
        }
        for &operand in &operands {
            self.check_metadata_node_class(operand, true)?;
            self.check_metadata_attachment_scope(operand, None)?;
        }
        let id = NamedMetadataId::new(self.id, self.named_metadata.len());
        self.discard_use_list_orders();
        self.named_metadata
            .push(Some(NamedMetadata { name, operands }));
        self.items.push(ModuleItem::NamedMetadata(id));
        Ok(id)
    }

    pub fn add_metadata_value_operand(
        &mut self,
        node: MetadataId,
        index: usize,
    ) -> Result<OperandId, IrError> {
        self.metadata_node(node)?;
        let id = OperandId::new(self.id, self.operands.len());
        self.operands.push(Some(Operand {
            owner: OperandOwner::Metadata(node),
            index,
            value: None,
        }));
        Ok(id)
    }

    pub fn attach_global_metadata(
        &mut self,
        global: GlobalId,
        kind: MetadataKind,
        node: MetadataId,
    ) -> Result<(), IrError> {
        if !self.metadata_kinds.valid(kind) {
            return Err(IrError::InvalidMetadata);
        }
        self.check_metadata_node_class(node, true)?;
        self.check_metadata_attachment_scope(node, None)?;
        self.global(global)?;
        self.discard_use_list_orders();
        self.globals[global.slot()]
            .as_mut()
            .unwrap()
            .metadata
            .push(MetadataAttachment { kind, node });
        Ok(())
    }

    pub fn attach_instruction_metadata(
        &mut self,
        instruction: InstructionId,
        kind: MetadataKind,
        node: MetadataId,
    ) -> Result<(), IrError> {
        let present = self.instruction(instruction)?.metadata();
        let mut metadata = Vec::with_capacity(present.len() + 1);
        metadata.extend_from_slice(present);
        metadata.push(MetadataAttachment { kind, node });
        self.set_instruction_metadata(instruction, metadata)
    }

    /// [`Self::attach_instruction_metadata`] of an attachment `source` has: where `source` is in
    /// the function of `instruction`, the node's scope is not walked again, as it was for
    /// `source` (with debug information, that walk reaches the whole compile unit).
    pub fn attach_instruction_metadata_of(
        &mut self,
        instruction: InstructionId,
        source: InstructionId,
        attachment: &MetadataAttachment,
    ) -> Result<(), IrError> {
        let function = self.block(self.instruction(instruction)?.parent)?.parent;
        let source = self.instruction(source)?;
        if self.block(source.parent)?.parent != function || !source.metadata().contains(attachment)
        {
            return self.attach_instruction_metadata(instruction, attachment.kind, attachment.node);
        }
        let present = self.instruction(instruction)?.metadata();
        let mut metadata = Vec::with_capacity(present.len() + 1);
        metadata.extend_from_slice(present);
        metadata.push(attachment.clone());
        self.set_instruction_metadata_scoped(instruction, metadata)
    }

    /// The lengths of the module's arenas of values, metadata nodes, items and instructions,
    /// and its named types' version: what grows when the module gains something, for caches
    /// of what a reader worked out about the module.
    pub(crate) fn arena_lengths(&self) -> [u64; 6] {
        [
            self.stripped_definitions,
            self.values.len() as u64,
            self.metadata_nodes.len() as u64,
            self.items.len() as u64,
            self.instructions.len() as u64,
            self.named_types_version,
        ]
    }

    pub fn source_filename(&self) -> Option<&[u8]> {
        self.source_filename.as_deref()
    }

    pub fn target_data_layout(&self) -> Option<&super::DataLayout> {
        self.target_data_layout.as_ref()
    }

    /// Borrow the target properties, using LLVM defaults when no directive exists.
    /// This contains no module type-context snapshot; use DataLayout::for_module
    /// for queries involving named/identified type bodies.
    pub fn data_layout(&self) -> &super::DataLayout {
        self.target_data_layout
            .as_ref()
            .unwrap_or_else(|| super::DataLayout::default_ref())
    }

    /// Remove an explicit layout and its module directive. Other item order is unchanged.
    pub fn clear_target_data_layout(&mut self) -> Option<super::DataLayout> {
        let old = self.target_data_layout.take();
        self.target_data_layout_text = None;
        self.items
            .retain(|item| !matches!(item, ModuleItem::TargetDataLayout));
        old
    }

    pub fn target_triple(&self) -> Option<&[u8]> {
        self.target_triple.as_deref()
    }

    /// The options of each `module asm` entry, parallel to [`Self::module_asm`].
    pub fn module_asm_options(&self) -> &[Vec<(Vec<u8>, Vec<u8>)>] {
        &self.module_asm_options
    }

    pub fn module_asm(&self) -> &[Vec<u8>] {
        &self.module_asm
    }

    pub fn set_source_filename(&mut self, value: Vec<u8>) {
        if self.source_filename.is_none() {
            self.items.push(ModuleItem::SourceFilename);
        }
        self.source_filename = Some(value);
    }

    pub fn set_target_data_layout(&mut self, value: super::DataLayout) {
        if self.target_data_layout.is_none() {
            self.items.push(ModuleItem::TargetDataLayout);
        }
        self.target_data_layout = Some(value.into_target_layout());
        self.target_data_layout_text = None;
    }

    /// Set the layout together with the specification it was parsed from, which
    /// the printer writes back verbatim, as LLVM does, until the layout changes.
    pub fn set_target_data_layout_with_text(&mut self, value: super::DataLayout, text: String) {
        self.set_target_data_layout(value);
        self.target_data_layout_text = Some(text);
    }

    /// The layout specification as it was read, if the layout is unchanged since.
    pub fn target_data_layout_text(&self) -> Option<&str> {
        self.target_data_layout_text.as_deref()
    }

    pub fn set_target_triple(&mut self, value: Vec<u8>) {
        if self.target_triple.is_none() {
            self.items.push(ModuleItem::TargetTriple);
        }
        self.target_triple = Some(value);
    }

    pub fn add_module_asm(&mut self, value: Vec<u8>) {
        self.add_module_asm_with_options(value, Vec::new());
    }

    /// Adds `module asm(key: "value", ...) "..."`; the options are those a
    /// newer LLVM writes, such as `target_features` and `target_cpu`.
    pub fn add_module_asm_with_options(
        &mut self,
        value: Vec<u8>,
        options: Vec<(Vec<u8>, Vec<u8>)>,
    ) {
        let index = self.module_asm.len();
        self.module_asm.push(value);
        self.module_asm_options.push(options);
        self.items.push(ModuleItem::ModuleAsm(index));
    }

    pub fn named_types(&self) -> &[NamedTypeDefinition] {
        &self.named_types
    }

    /// Identifies the module's named types as they are now: no other module made by this
    /// process, nor this one after a change to its named types, has the same stamp.
    pub(crate) fn named_types_stamp(&self) -> (u64, u64) {
        (self.id, self.named_types_version)
    }

    pub fn type_definition(&self, name: impl Into<TypeName>) -> Option<&NamedTypeDefinition> {
        self.type_indices
            .get(&name.into())
            .map(|&index| &self.named_types[index])
    }

    pub fn named_type_id(&self, name: impl Into<TypeName>) -> Option<NamedTypeId> {
        self.type_indices
            .get(&name.into())
            .map(|&slot| NamedTypeId::new(self.id, slot))
    }

    pub fn named_type(&self, id: NamedTypeId) -> Result<&NamedTypeDefinition, IrError> {
        self.check(id)?;
        self.named_types
            .get(id.slot())
            .ok_or(IrError::InvalidHandle)
    }

    /// A nominal struct reference or the semantic type of a transparent alias.
    pub fn named_type_ref(&mut self, id: NamedTypeId) -> Result<TypeRef, IrError> {
        self.named_type(id)?;
        self.bind_type(Type::Identified(id))
    }

    pub fn declare_struct(&mut self, name: impl Into<TypeName>) -> Result<NamedTypeId, IrError> {
        self.add_type_definition(name, None::<TypeRef>)
    }

    /// Fill an opaque identified struct once. Referenced declarations must
    /// exist, but may still be opaque. Defining the body can change sizedness
    /// and make staged memory uses valid; callers verify the completed module.
    pub fn define_struct_body(
        &mut self,
        id: NamedTypeId,
        fields: Vec<impl IntoTypeRef>,
        packed: bool,
    ) -> Result<(), IrError> {
        let fields = fields
            .into_iter()
            .map(|ty| {
                let ty = ty.into_type_ref(&mut self.types);
                self.prepare_type(ty)
            })
            .collect::<Result<Vec<_>, _>>()?;
        if self.named_type(id)?.body.is_some() {
            return Err(IrError::InvalidTypeDefinition);
        }
        let body = Type::Struct { fields, packed };
        self.validate_type(&body)
            .map_err(|_| IrError::InvalidType)?;
        let body = self.types.intern(body);
        self.named_types[id.slot()].body = Some(body);
        self.named_types_version += 1;
        Ok(())
    }

    pub fn add_type_definition(
        &mut self,
        name: impl Into<TypeName>,
        body: Option<impl IntoTypeRef>,
    ) -> Result<NamedTypeId, IrError> {
        let body = body
            .map(|ty| {
                let ty = ty.into_type_ref(&mut self.types);
                self.prepare_type(ty)
            })
            .transpose()?;
        if let Some(ty) = body {
            self.check_type_structure(&self.types[ty])?;
        }
        let name = name.into();
        if !name.is_valid() {
            return Err(IrError::InvalidName);
        }
        if self.type_indices.contains_key(&name) {
            return Err(IrError::DuplicateName);
        }
        let index = self.named_types.len();
        self.named_types_version += 1;
        self.named_types.push(NamedTypeDefinition {
            name: name.clone(),
            body,
        });
        self.type_indices.insert(name, index);
        let id = NamedTypeId::new(self.id, index);
        self.items.push(ModuleItem::TypeDefinition(id));
        if !self.defer_type_binding {
            // New declarations resolve any earlier staged references. Every
            // type handle was checked before storage; unknown names may remain.
            self.bind_known_type_names()
                .expect("stored type handles are module-owned");
        }
        Ok(id)
    }

    pub fn function(&self, id: FunctionId) -> Result<&Function, IrError> {
        self.check(id)?;
        self.functions
            .get(id.slot())
            .and_then(Option::as_ref)
            .ok_or(IrError::InvalidHandle)
    }

    pub fn set_function_calling_convention(
        &mut self,
        id: FunctionId,
        convention: CallingConvention,
    ) -> Result<(), IrError> {
        self.function(id)?;
        self.functions[id.slot()]
            .as_mut()
            .unwrap()
            .calling_convention = convention;
        Ok(())
    }

    pub fn set_function_properties(
        &mut self,
        id: FunctionId,
        properties: FunctionProperties,
    ) -> Result<(), IrError> {
        let value = self.function(id)?.value;
        // A stripped definition is still defined in the module: its properties stay those of a
        // definition (internal linkage, a comdat), which a pass may change as before.
        let function = self.function(id)?;
        let declaration = function.declaration && !function.definition_stripped;
        self.check_function_property_assignment(id, declaration, &properties)?;
        let ty = self.types.intern(Type::Pointer {
            address_space: properties.address_space,
        });
        self.values[value.slot()].ty = ty;
        self.functions[id.slot()].as_mut().unwrap().properties = properties;
        Ok(())
    }

    pub fn add_function_data(
        &mut self,
        function: FunctionId,
        kind: FunctionDataKind,
        ty: impl IntoTypeRef,
    ) -> Result<OperandId, IrError> {
        let ty = ty.into_type_ref(&mut self.types);
        let ty = self.prepare_type(ty)?;
        self.check_type_structure(&self.types[ty])?;
        if self
            .function(function)?
            .data
            .iter()
            .any(|entry| entry.kind == kind)
        {
            return Err(IrError::InvalidFunctionProperties);
        }
        let index = self.functions[function.slot()].as_mut().unwrap().data.len();
        let operand = OperandId::new(self.id, self.operands.len());
        self.operands.push(Some(Operand {
            owner: OperandOwner::Function(function),
            index,
            value: None,
        }));
        self.functions[function.slot()]
            .as_mut()
            .unwrap()
            .data
            .push(FunctionData { kind, ty, operand });
        Ok(operand)
    }

    pub fn set_function_attributes(
        &mut self,
        function: FunctionId,
        attributes: Vec<Attribute>,
    ) -> Result<(), IrError> {
        let attributes = self.prepare_attributes(attributes)?;
        let data = self.function(function)?;
        let parameters = self.function_parameter_refs(function)?;
        self.check_function_attribute_set(
            &attributes,
            &data.attribute_groups,
            (!self.defer_type_binding).then_some(parameters.as_slice()),
            true,
            None,
        )?;
        self.functions[function.slot()].as_mut().unwrap().attributes = attributes;
        Ok(())
    }

    pub fn set_return_attributes(
        &mut self,
        function: FunctionId,
        attributes: Vec<Attribute>,
    ) -> Result<(), IrError> {
        let attributes = self.prepare_attributes(attributes)?;
        let data = self.function(function)?;
        self.check_value_attributes(
            &attributes,
            AttributePosition::Return,
            &self.types[data.return_type],
        )?;
        self.functions[function.slot()]
            .as_mut()
            .unwrap()
            .return_attributes = attributes;
        Ok(())
    }

    pub fn set_argument_attributes(
        &mut self,
        function: FunctionId,
        index: usize,
        attributes: Vec<Attribute>,
    ) -> Result<(), IrError> {
        let attributes = self.prepare_attributes(attributes)?;
        let data = self.function(function)?;
        let argument = *data.arguments.get(index).ok_or(IrError::InvalidHandle)?;
        if self
            .intrinsic_immediate_parameters(function)?
            .is_some_and(|facts| facts.requires_immediate(index))
            && !PYTHON_DECLARATIONS.with(std::cell::Cell::get)
            && !attributes
                .iter()
                .any(|a| a.kind() == Some(AttributeKind::ImmArg))
        {
            return Err(IrError::InvalidAttribute);
        }
        self.check_value_attributes(
            &attributes,
            AttributePosition::Parameter,
            self.value_type(argument)?,
        )?;
        self.check_function_signature_attributes(function, Some((index, &attributes)))?;
        if !self.defer_instruction_metadata_contracts {
            let view = StorageContractView {
                parameter: Some((function, index, &attributes)),
                ..StorageContractView::default()
            };
            self.check_swift_error_users(argument, view)?;
            // A declaration's parameter attributes also constrain matching
            // direct call sites which inherit the changed attribute.
            self.check_swift_error_users(data.value, view)?;
            let affects_provenance = [AttributeKind::InAlloca, AttributeKind::Returned]
                .into_iter()
                .any(|kind| {
                    data.argument_attributes(index)
                        .unwrap()
                        .iter()
                        .any(|attribute| attribute.kind() == Some(kind))
                        != attributes
                            .iter()
                            .any(|attribute| attribute.kind() == Some(kind))
                });
            if affects_provenance {
                self.check_inalloca_users(data.value, view)?;
            }
            if data
                .argument_attributes(index)
                .unwrap()
                .iter()
                .any(|a| a.kind() == Some(AttributeKind::Preallocated))
                != attributes
                    .iter()
                    .any(|a| a.kind() == Some(AttributeKind::Preallocated))
            {
                self.check_preallocated_users(data.value, view)?;
            }
        }
        let entry = self.functions[function.slot()]
            .as_mut()
            .unwrap()
            .argument_attributes
            .get_mut(index)
            .ok_or(IrError::InvalidHandle)?;
        *entry = attributes;
        Ok(())
    }

    pub fn add_function_attribute_group(
        &mut self,
        function: FunctionId,
        group: AttributeGroupId,
    ) -> Result<(), IrError> {
        let data = self.function(function)?;
        let mut groups = data.attribute_groups.clone();
        groups.push(group);
        let parameters = self.function_parameter_refs(function)?;
        self.check_function_attribute_set(
            &data.attributes,
            &groups,
            (!self.defer_type_binding).then_some(parameters.as_slice()),
            true,
            None,
        )?;
        self.functions[function.slot()]
            .as_mut()
            .unwrap()
            .attribute_groups
            .push(group);
        Ok(())
    }

    pub fn attach_function_metadata(
        &mut self,
        function: FunctionId,
        kind: MetadataKind,
        node: MetadataId,
    ) -> Result<(), IrError> {
        if !self.metadata_kinds.valid(kind) {
            return Err(IrError::InvalidMetadata);
        }
        self.function(function)?;
        self.check_metadata_node_class(node, true)?;
        self.check_metadata_attachment_scope(node, Some(function))?;
        self.discard_use_list_orders();
        self.functions[function.slot()]
            .as_mut()
            .unwrap()
            .metadata
            .push(MetadataAttachment { kind, node });
        Ok(())
    }

    pub fn functions(&self) -> impl Iterator<Item = (FunctionId, &Function)> {
        self.functions
            .iter()
            .enumerate()
            .filter_map(|(slot, function)| {
                function
                    .as_ref()
                    .map(|function| (FunctionId::new(self.id, slot), function))
            })
    }

    pub fn global(&self, id: GlobalId) -> Result<&Global, IrError> {
        self.check(id)?;
        self.globals
            .get(id.slot())
            .and_then(Option::as_ref)
            .ok_or(IrError::InvalidHandle)
    }

    pub fn globals(&self) -> impl Iterator<Item = (GlobalId, &Global)> {
        self.globals
            .iter()
            .enumerate()
            .filter_map(|(slot, global)| {
                global
                    .as_ref()
                    .map(|global| (GlobalId::new(self.id, slot), global))
            })
    }

    pub fn metadata_as_value(&self, id: MetadataAsValueId) -> Result<&MetadataAsValue, IrError> {
        self.check(id)?;
        self.metadata_values
            .get(id.slot())
            .and_then(Option::as_ref)
            .ok_or(IrError::InvalidHandle)
    }

    pub fn add_metadata_as_value(
        &mut self,
        scope: Option<FunctionId>,
        data: MetadataAsValueData,
    ) -> Result<MetadataAsValueId, IrError> {
        if let Some(scope) = scope {
            self.function(scope)?;
        }
        match &data {
            MetadataAsValueData::Node(node) => {
                self.metadata_node(*node)?;
                if !self.defer_metadata_scopes {
                    self.check_metadata_attachment_scope(*node, scope)?;
                }
            }
            MetadataAsValueData::Value { .. } => return Err(IrError::InvalidMetadata),
            _ => {}
        }
        let id = MetadataAsValueId::new(self.id, self.metadata_values.len());
        let value = self.add_value(Type::Metadata, None, ValueKind::MetadataAsValue(id));
        self.metadata_values
            .push(Some(MetadataAsValue { value, data, scope }));
        Ok(id)
    }

    pub fn add_value_as_metadata(&mut self, target: ValueId) -> Result<MetadataAsValueId, IrError> {
        let target_value = self.value(target)?;
        let ty = target_value.ty;
        if matches!(target_value.kind, ValueKind::InlineAsm(_))
            || matches!(
                self.types[ty],
                Type::Void | Type::Metadata | Type::Function { .. }
            )
        {
            return Err(IrError::InvalidMetadata);
        }
        let scope = self.value_function(target)?;
        let id = MetadataAsValueId::new(self.id, self.metadata_values.len());
        let value = self.add_value(Type::Metadata, None, ValueKind::MetadataAsValue(id));
        let operand = OperandId::new(self.id, self.operands.len());
        self.operands.push(Some(Operand {
            owner: OperandOwner::MetadataAsValue(id),
            index: 0,
            value: None,
        }));
        self.metadata_values.push(Some(MetadataAsValue {
            value,
            data: MetadataAsValueData::Value { ty, operand },
            scope,
        }));
        self.set_operand(operand, target)?;
        Ok(id)
    }

    pub fn erase_metadata_as_value(&mut self, id: MetadataAsValueId) -> Result<(), IrError> {
        let wrapper = self.metadata_as_value(id)?;
        let value = wrapper.value;
        if !self.uses(value)?.is_empty() {
            return Err(IrError::LiveUses);
        }
        if let MetadataAsValueData::Value { operand, .. } = wrapper.data {
            if let Some(linked) = self
                .operands
                .get(operand.slot())
                .and_then(|operand| operand.value)
            {
                self.unlink_use(linked, operand);
            }
            self.operands.set(operand.slot(), None);
        }
        self.discard_use_list_orders();
        self.metadata_values[id.slot()] = None;
        self.values[value.slot()].kind = ValueKind::Erased;
        Ok(())
    }

    pub fn inline_asm(&self, id: InlineAsmId) -> Result<&InlineAsm, IrError> {
        self.check(id)?;
        self.inline_asm.get(id.slot()).ok_or(IrError::InvalidHandle)
    }

    pub fn add_inline_asm(
        &mut self,
        function_type: impl IntoTypeRef,
        address_space: u32,
        properties: InlineAsmProperties,
    ) -> Result<InlineAsmId, IrError> {
        let function_type = function_type.into_type_ref(&mut self.types);
        let function_type = self.prepare_type(function_type)?;
        self.check_type_structure(&self.types[function_type])?;
        Type::Pointer { address_space }
            .validate(&self.types)
            .map_err(|_| IrError::InvalidType)?;
        if !matches!(self.types[function_type], Type::Function { .. }) {
            return Err(IrError::InvalidCall);
        }
        let id = InlineAsmId::new(self.id, self.inline_asm.len());
        let value = self.add_value(
            Type::Pointer { address_space },
            None,
            ValueKind::InlineAsm(id),
        );
        self.inline_asm.push(InlineAsm {
            value,
            function_type,
            properties,
        });
        Ok(id)
    }

    pub fn indirect_symbol(&self, id: IndirectSymbolId) -> Result<&IndirectSymbol, IrError> {
        self.check(id)?;
        self.indirect_symbols
            .get(id.slot())
            .and_then(Option::as_ref)
            .ok_or(IrError::InvalidHandle)
    }

    pub fn indirect_symbols(&self) -> impl Iterator<Item = (IndirectSymbolId, &IndirectSymbol)> {
        self.indirect_symbols
            .iter()
            .enumerate()
            .filter_map(|(slot, symbol)| {
                symbol
                    .as_ref()
                    .map(|symbol| (IndirectSymbolId::new(self.id, slot), symbol))
            })
    }

    pub fn add_indirect_symbol(
        &mut self,
        name: impl Into<super::ValueName>,
        kind: IndirectSymbolKind,
        value_type: impl IntoTypeRef,
        target_type: impl IntoTypeRef,
        properties: IndirectSymbolProperties,
    ) -> Result<IndirectSymbolId, IrError> {
        let value_type = value_type.into_type_ref(&mut self.types);
        let target_type = target_type.into_type_ref(&mut self.types);
        let value_type = self.prepare_type(value_type)?;
        let target_type = self.prepare_type(target_type)?;
        self.check_type_structure(&self.types[value_type])?;
        self.check_type_structure(&self.types[target_type])?;
        if !matches!(self.types[target_type], Type::Pointer { .. }) {
            return Err(IrError::InvalidIndirectSymbol);
        }
        self.check_indirect_symbol_properties(kind, &properties)?;
        let id = IndirectSymbolId::new(self.id, self.indirect_symbols.len());
        let value = self.add_value(
            target_type,
            Some(name.into()),
            ValueKind::IndirectSymbol(id),
        );
        let target = OperandId::new(self.id, self.operands.len());
        self.operands.push(Some(Operand {
            owner: OperandOwner::IndirectSymbol(id),
            index: 0,
            value: None,
        }));
        self.indirect_symbols.push(Some(IndirectSymbol {
            value,
            kind,
            value_type,
            target,
            properties,
            metadata: Vec::new(),
        }));
        self.items.push(ModuleItem::IndirectSymbol(id));
        Ok(id)
    }

    /// Edit alias/ifunc properties without changing its value or target slot.
    /// Alias target and dependent alias/ifunc constraints use the proposed
    /// properties. Failure restores prior properties without changing links,
    /// identities, use ordering or hints; unfilled targets permit staged edits.
    pub fn set_indirect_symbol_properties(
        &mut self,
        id: IndirectSymbolId,
        properties: IndirectSymbolProperties,
    ) -> Result<(), IrError> {
        self.check_indirect_symbol_properties(self.indirect_symbol(id)?.kind, &properties)?;
        if self.indirect_symbol(id)?.properties == properties {
            return Ok(());
        }
        let previous = std::mem::replace(
            &mut self.indirect_symbols[id.slot()]
                .as_mut()
                .unwrap()
                .properties,
            properties,
        );
        let validation = (|| {
            let symbol = self.indirect_symbol(id)?;
            if symbol.kind == IndirectSymbolKind::Alias {
                self.check_alias_target(id, self.operand(symbol.target)?.value, true)?;
            }
            self.check_dependent_value_uses(std::iter::once(symbol.value))
        })();
        if let Err(error) = validation {
            self.indirect_symbols[id.slot()]
                .as_mut()
                .unwrap()
                .properties = previous;
            return Err(error);
        }
        Ok(())
    }

    fn check_indirect_symbol_properties(
        &self,
        kind: IndirectSymbolKind,
        properties: &IndirectSymbolProperties,
    ) -> Result<(), IrError> {
        if kind == IndirectSymbolKind::IFunc
            && (properties.thread_local.is_some()
                || properties.linkage == Linkage::AvailableExternally)
        {
            return Err(IrError::InvalidIndirectSymbol);
        }
        if !matches!(
            properties.linkage,
            Linkage::External
                | Linkage::Private
                | Linkage::Internal
                | Linkage::Weak
                | Linkage::WeakOdr
                | Linkage::LinkOnce
                | Linkage::LinkOnceOdr
                | Linkage::AvailableExternally
        ) {
            return Err(IrError::InvalidIndirectSymbol);
        }
        Ok(())
    }

    pub fn attach_indirect_symbol_metadata(
        &mut self,
        symbol: IndirectSymbolId,
        kind: MetadataKind,
        node: MetadataId,
    ) -> Result<(), IrError> {
        if !self.metadata_kinds.valid(kind) {
            return Err(IrError::InvalidMetadata);
        }
        self.check_metadata_node_class(node, true)?;
        self.check_metadata_attachment_scope(node, None)?;
        if self.indirect_symbol(symbol)?.kind != IndirectSymbolKind::IFunc {
            return Err(IrError::InvalidMetadata);
        }
        self.discard_use_list_orders();
        self.indirect_symbols[symbol.slot()]
            .as_mut()
            .unwrap()
            .metadata
            .push(MetadataAttachment { kind, node });
        Ok(())
    }

    pub fn block(&self, id: BlockId) -> Result<&Block, IrError> {
        self.check(id)?;
        self.blocks
            .get(id.slot())
            .and_then(Option::as_ref)
            .ok_or(IrError::InvalidHandle)
    }

    pub fn debug_record(&self, id: DebugRecordId) -> Result<&DebugRecord, IrError> {
        self.check(id)?;
        self.debug_records
            .get(id.slot())
            .and_then(Option::as_ref)
            .ok_or(IrError::InvalidHandle)
    }

    pub fn append_debug_record(
        &mut self,
        block: BlockId,
        kind: DebugRecordKind,
    ) -> Result<DebugRecordId, IrError> {
        let position = self.block(block)?.items.len();
        self.allocate_debug_record(block, position, kind)
    }

    pub fn insert_debug_record_before(
        &mut self,
        instruction: InstructionId,
        kind: DebugRecordKind,
    ) -> Result<DebugRecordId, IrError> {
        let block = self.instruction(instruction)?.parent;
        let position = self
            .block(block)?
            .items
            .iter()
            .position(|item| *item == BlockItem::Instruction(instruction))
            .ok_or(IrError::BrokenLink)?;
        self.allocate_debug_record(block, position, kind)
    }

    fn allocate_debug_record(
        &mut self,
        block: BlockId,
        position: usize,
        kind: DebugRecordKind,
    ) -> Result<DebugRecordId, IrError> {
        self.block(block)?;
        let id = DebugRecordId::new(self.id, self.debug_records.len());
        let operands = (0..kind.argument_count())
            .map(|index| {
                let slot = OperandId::new(self.id, self.operands.len());
                self.operands.push(Some(Operand {
                    owner: OperandOwner::DebugRecord(id),
                    index,
                    value: None,
                }));
                slot
            })
            .collect();
        self.debug_records.push(Some(DebugRecord {
            parent: block,
            kind,
            operands,
        }));
        self.blocks[block.slot()]
            .as_mut()
            .unwrap()
            .items
            .insert(position, BlockItem::DebugRecord(id));
        Ok(id)
    }

    /// Erase debug records and instructions without uses in a batch: each block is compacted
    /// once and each affected use list filtered once, keeping the order of what remains (Python
    /// `drop_debug_instructions`).
    pub fn erase_block_items(&mut self, items: &[BlockItem]) -> Result<(), IrError> {
        let mut removed_operands: HashSet<OperandId> = HashSet::default();
        let mut blocks: Vec<BlockId> = Vec::new();
        let mut removed: HashSet<BlockItem> = HashSet::default();
        for &item in items {
            let (parent, operands) = match item {
                BlockItem::DebugRecord(id) => {
                    let record = self.debug_record(id)?;
                    (record.parent, record.operands.clone())
                }
                BlockItem::Instruction(id) => {
                    let instruction = self.instruction(id)?;
                    if instruction
                        .result
                        .is_some_and(|result| !self.values[result.slot()].uses.is_empty())
                    {
                        return Err(IrError::LiveUses);
                    }
                    (instruction.parent, instruction.operands().to_vec())
                }
            };
            if removed.insert(item) && blocks.last() != Some(&parent) {
                blocks.push(parent);
            }
            removed_operands.extend(operands);
        }
        if removed.is_empty() {
            return Ok(());
        }
        self.discard_use_list_orders();
        let mut values: Vec<ValueId> = Vec::new();
        let mut seen: HashSet<ValueId> = HashSet::default();
        // Unlink each removed operand where it is before dropping it, which leaves the lists
        // as removing the operands from each list in one sweep did.
        for &operand in &removed_operands {
            if let Some(value) = self
                .operands
                .get(operand.slot())
                .and_then(|operand| operand.value)
            {
                self.unlink_use(value, operand);
                if seen.insert(value) {
                    values.push(value);
                }
            }
            self.operands.set(operand.slot(), None);
        }
        // A value a record describes, `metadata i32 %x`, is the operand of the record's wrapper:
        // once nothing reads the wrapper, its use goes as well, or passes that count uses would
        // see the record still (`_only_counts()` of strength reduction kept a counter alive with
        // `-g`).
        let mut wrappers: Vec<MetadataAsValueId> = Vec::new();
        for &value in &values {
            if let ValueKind::MetadataAsValue(id) = self.values[value.slot()].kind
                && self.values[value.slot()].uses.is_empty()
            {
                let describes = match self.metadata_values[id.slot()].as_ref().map(|w| &w.data) {
                    Some(MetadataAsValueData::Value { .. }) => true,
                    // The values of `!DIArgList(ptr %p, i64 %i)` are the operands of the list,
                    // which only the records of its function can name.
                    Some(&MetadataAsValueData::Node(node)) => self.release_argument_list(node),
                    _ => false,
                };
                if describes {
                    wrappers.push(id);
                }
            }
        }
        for id in wrappers {
            self.erase_metadata_as_value(id)?;
        }
        for &item in &removed {
            match item {
                BlockItem::DebugRecord(id) => self.debug_records[id.slot()] = None,
                BlockItem::Instruction(id) => {
                    if let Some(result) = self.instructions[id.slot()]
                        .as_ref()
                        .and_then(|instruction| instruction.result)
                    {
                        self.values[result.slot()].kind = ValueKind::Erased;
                        self.names.remove(&result);
                    }
                    self.instructions[id.slot()] = None;
                }
            }
        }
        for block in blocks {
            let block = self.blocks[block.slot()].as_mut().unwrap();
            block
                .instructions
                .retain(|&instruction| !removed.contains(&BlockItem::Instruction(instruction)));
            block.items.retain(|item| !removed.contains(item));
        }
        Ok(())
    }

    pub fn erase_debug_record(&mut self, id: DebugRecordId) -> Result<(), IrError> {
        let record = self.debug_record(id)?;
        let parent = record.parent;
        let operands = record.operands.clone();
        self.discard_use_list_orders();
        for slot in operands {
            if let Some(value) = self
                .operands
                .get(slot.slot())
                .and_then(|operand| operand.value)
            {
                self.unlink_use(value, slot);
            }
            self.operands.set(slot.slot(), None);
        }
        self.blocks[parent.slot()]
            .as_mut()
            .unwrap()
            .items
            .retain(|item| *item != BlockItem::DebugRecord(id));
        self.debug_records[id.slot()] = None;
        Ok(())
    }

    pub fn instruction(&self, id: InstructionId) -> Result<InstructionRef<'_>, IrError> {
        self.check(id)?;
        self.instructions
            .get(id.slot())
            .and_then(Option::as_ref)
            .map(|instruction| self.instruction_ref(instruction))
            .ok_or(IrError::InvalidHandle)
    }

    /// The operand handles of instruction `id`, which exists.
    fn instruction_operands(&self, id: InstructionId) -> &[OperandId] {
        let instruction = self.instructions[id.slot()].as_ref().unwrap();
        self.payloads.operands(instruction.operands)
    }

    /// Append `operands` to the operand handles of instruction `id`.
    fn push_instruction_operands(
        &mut self,
        id: InstructionId,
        operands: &[OperandId],
    ) -> Result<(), IrError> {
        let instruction = self
            .instructions
            .get_mut(id.slot())
            .and_then(Option::as_mut)
            .ok_or(IrError::InvalidHandle)?;
        self.payloads
            .push_operands(&mut instruction.operands, operands);
        Ok(())
    }

    /// Make `operands` the operand handles of instruction `id`, returning the old ones.
    fn replace_instruction_operands(
        &mut self,
        id: InstructionId,
        operands: &[OperandId],
    ) -> Result<Vec<OperandId>, IrError> {
        let instruction = self
            .instructions
            .get_mut(id.slot())
            .and_then(Option::as_mut)
            .ok_or(IrError::InvalidHandle)?;
        let old = self.payloads.operands(instruction.operands).to_vec();
        self.payloads
            .replace_operands(&mut instruction.operands, operands);
        Ok(old)
    }

    /// Remove the operand handles at `positions` of instruction `id`, returning them.
    fn drain_instruction_operands(
        &mut self,
        id: InstructionId,
        positions: std::ops::Range<usize>,
    ) -> Result<Vec<OperandId>, IrError> {
        let mut operands = self.instruction(id)?.operands().to_vec();
        let removed = operands.drain(positions).collect();
        self.replace_instruction_operands(id, &operands)?;
        Ok(removed)
    }

    /// Replace the data of instruction `id`, in its table row where the kind stays the same.
    fn set_instruction_data(
        &mut self,
        id: InstructionId,
        data: InstructionData,
    ) -> Result<(), IrError> {
        let instruction = self
            .instructions
            .get_mut(id.slot())
            .and_then(Option::as_mut)
            .ok_or(IrError::InvalidHandle)?;
        self.payloads.replace(&mut instruction.data, data);
        Ok(())
    }

    /// The view of `instruction`, one of the module's.
    pub(crate) fn instruction_ref<'a>(
        &'a self,
        instruction: &'a Instruction,
    ) -> InstructionRef<'a> {
        InstructionRef {
            instruction,
            payloads: &self.payloads,
        }
    }

    pub fn value(&self, id: ValueId) -> Result<ValueRef<'_>, IrError> {
        self.check(id)?;
        self.values
            .get(id.slot())
            .filter(|value| value.kind != ValueKind::Erased)
            .map(|value| self.value_ref(value))
            .ok_or(IrError::InvalidHandle)
    }

    /// The view of `value`, one of the module's own values.
    fn value_ref<'a>(&'a self, value: &'a Value) -> ValueRef<'a> {
        ValueRef {
            value,
            constants: &self.constants,
        }
    }

    /// Give the value `id`, which has none yet, its constant.
    fn set_constant(&mut self, id: ValueId, constant: Constant) {
        let value = &mut self.values[id.slot()];
        debug_assert_eq!(value.constant_row, ConstantRow::NONE);
        value.constant_row = ConstantRow(
            Index::try_from(self.constants.len()).expect("fewer than 2^32 constants in a module"),
        );
        self.constants.push(Some(constant));
    }

    fn constant_mut(&mut self, id: ValueId) -> Option<&mut Constant> {
        let row = self.values[id.slot()].constant_row;
        self.constants.get_mut(row.slot())?.as_mut()
    }

    /// Drop the constant of an erased value. Its row stays unused.
    fn clear_constant(&mut self, id: ValueId) {
        let row = std::mem::replace(&mut self.values[id.slot()].constant_row, ConstantRow::NONE);
        if let Some(constant) = self.constants.get_mut(row.slot()) {
            *constant = None;
        }
    }

    /// The whole state as text, with the names in the order of their values: the hash map lists
    /// equal names in an order that depends on what else it has held.
    #[cfg(test)]
    pub(crate) fn state_text(&mut self) -> String {
        let names = std::mem::take(&mut self.names);
        let mut ordered: Vec<_> = names.iter().collect();
        ordered.sort_by_key(|(value, _)| value.slot());
        let text = format!("{self:?} {ordered:?}");
        self.names = names;
        text
    }

    /// Drop the values from row `count` on, which a failed edit added, and their constants: a
    /// constant's row is taken when its value is made, so theirs are the last ones.
    fn truncate_values(&mut self, count: usize) {
        let added = self.values.get(count..).unwrap_or_default();
        if let Some(first) = added.iter().map(|value| value.constant_row.slot()).min() {
            self.constants.truncate(first);
        }
        self.values.truncate(count);
    }

    /// The uses of value `id`, in use-list order.
    pub fn uses(&self, id: ValueId) -> Result<Uses<'_>, IrError> {
        let list = self.value(id)?.uses;
        Ok(self.use_list(list))
    }

    fn use_list(&self, list: UseList) -> Uses<'_> {
        Uses {
            operands: &self.operands,
            module: self.id,
            front: list.first.get(self.id),
            back: list.last.get(self.id),
            len: list.len(),
        }
    }

    fn operand_links_mut(&mut self, slot: OperandId) -> &mut Use {
        self.operands
            .row_mut(slot.slot())
            .expect("a use list links live operands")
    }

    /// Append `slot` to the use list of `value`; the slot is in no list.
    fn link_use(&mut self, value: ValueId, slot: OperandId) {
        let list = &mut self.values[value.slot()].uses;
        let last = std::mem::replace(&mut list.last, Link::to(Some(slot)));
        if list.first == Link::NONE {
            list.first = Link::to(Some(slot));
        }
        list.len += 1;
        if let Some(last) = last.get(self.id) {
            self.operand_links_mut(last).next = Link::to(Some(slot));
        }
        let operand = self.operand_links_mut(slot);
        operand.prev = last;
        operand.next = Link::NONE;
    }

    /// Whether `slot` reads `value` and is in its use list. The slot's own links answer it, so
    /// the check does not walk the list, which for a small constant holds its uses in the whole
    /// module.
    fn is_use_of(&self, value: ValueId, slot: OperandId) -> Result<bool, IrError> {
        self.value(value)?;
        Ok(self.operand(slot)?.value == Some(value) && self.links_use(value, slot))
    }

    /// Whether `slot`, which is in the use list of `value` or in none, is in it.
    fn links_use(&self, value: ValueId, slot: OperandId) -> bool {
        let Some(operand) = self.operands.row(slot.slot()) else {
            return false;
        };
        let list = self.values[value.slot()].uses;
        let this = Link::to(Some(slot));
        let neighbor = |link: Link| {
            link.get(self.id)
                .and_then(|slot| self.operands.row(slot.slot()))
        };
        let after_prev = match operand.prev {
            Link::NONE => list.first == this,
            prev => neighbor(prev).is_some_and(|prev| prev.next == this),
        };
        let before_next = match operand.next {
            Link::NONE => list.last == this,
            next => neighbor(next).is_some_and(|next| next.prev == this),
        };
        after_prev && before_next
    }

    /// Remove `slot` from the use list of `value`, where it is, if it is in it.
    fn unlink_use(&mut self, value: ValueId, slot: OperandId) {
        let Some(&operand) = self.operands.row(slot.slot()) else {
            return;
        };
        if !self.links_use(value, slot) {
            return;
        }
        let (prev, next) = (operand.prev.get(self.id), operand.next.get(self.id));
        match prev {
            Some(prev) => self.operand_links_mut(prev).next = operand.next,
            None => self.values[value.slot()].uses.first = operand.next,
        }
        match next {
            Some(next) => self.operand_links_mut(next).prev = operand.prev,
            None => self.values[value.slot()].uses.last = operand.prev,
        }
        self.values[value.slot()].uses.len -= 1;
        let operand = self.operand_links_mut(slot);
        operand.prev = Link::NONE;
        operand.next = Link::NONE;
        if let Some(released) = &mut self.released_values {
            released.push(value);
        }
    }

    /// Record the values that lose a read from now on, for [`Self::take_released_values`]; or
    /// stop doing so. A pass that rewrites a small part of a function finds what it made dead
    /// among them without a walk over the function.
    pub(crate) fn record_released_values(&mut self, record: bool) {
        self.released_values = record.then(Vec::new);
    }

    /// The values that lost a read since the recording began or since the last call, perhaps
    /// several times, and perhaps erased since or read again.
    pub(crate) fn take_released_values(&mut self) -> Vec<ValueId> {
        self.released_values
            .as_mut()
            .map(std::mem::take)
            .unwrap_or_default()
    }

    /// As [`Self::unlink_use`], returning where the slot was, for [`Self::relink_use`].
    fn unlink_use_logged(&mut self, value: ValueId, slot: OperandId) -> Option<UnlinkedUse> {
        let operand = *self.operands.row(slot.slot())?;
        let before = self.values[value.slot()].uses.len;
        self.unlink_use(value, slot);
        (self.values[value.slot()].uses.len != before).then_some(UnlinkedUse {
            value,
            slot,
            prev: operand.prev,
            next: operand.next,
        })
    }

    /// Put an unlinked use back where it was. Undoing edits in reverse order makes its old
    /// neighbors its neighbors again.
    fn relink_use(&mut self, unlinked: UnlinkedUse) {
        let UnlinkedUse {
            value,
            slot,
            prev,
            next,
        } = unlinked;
        let this = Link::to(Some(slot));
        match prev.get(self.id) {
            Some(prev) => self.operand_links_mut(prev).next = this,
            None => self.values[value.slot()].uses.first = this,
        }
        match next.get(self.id) {
            Some(next) => self.operand_links_mut(next).prev = this,
            None => self.values[value.slot()].uses.last = this,
        }
        self.values[value.slot()].uses.len += 1;
        let operand = self.operand_links_mut(slot);
        operand.prev = prev;
        operand.next = next;
    }

    /// Unlink the uses of `value` that `keep` rejects, as `Vec::retain` on the list.
    fn retain_uses(&mut self, value: ValueId, mut keep: impl FnMut(&OperandId) -> bool) {
        let slots: Vec<_> = self.use_list(self.values[value.slot()].uses).collect();
        for slot in slots {
            if !keep(&slot) {
                self.unlink_use(value, slot);
            }
        }
    }

    /// The uses of `value` as [`Self::uses`], for edits that validate before they change
    /// anything: a broken list is `IrError::BrokenLink` instead of a shorter walk.
    pub(crate) fn checked_uses(&self, value: ValueId) -> Result<Vec<OperandId>, IrError> {
        self.checked_use_list(self.value(value)?.uses)
    }

    /// The members of `list`, checking its links instead of trusting them: every member is a
    /// live operand whose `prev` is the member before, and the walk ends at `last` after `len`
    /// members.
    fn checked_use_list(&self, list: UseList) -> Result<Vec<OperandId>, IrError> {
        let mut slots = Vec::with_capacity(list.len());
        self.walk_checked_use_list(list, |slot, _| {
            slots.push(slot);
            Ok(())
        })?;
        Ok(slots)
    }

    /// Call `visit` on each member of `list` with its operand, checking the links as
    /// [`Self::checked_use_list`] does, without collecting them.
    fn walk_checked_use_list(
        &self,
        list: UseList,
        mut visit: impl FnMut(OperandId, Operand) -> Result<(), IrError>,
    ) -> Result<(), IrError> {
        let mut count = 0;
        let mut prev = Link::NONE;
        let mut next = list.first.get(self.id);
        while let Some(slot) = next {
            if count == list.len() {
                return Err(IrError::BrokenLink);
            }
            let (Some(&links), Some(operand)) = (
                self.operands.row(slot.slot()),
                self.operands.get(slot.slot()),
            ) else {
                return Err(IrError::BrokenLink);
            };
            if links.prev != prev {
                return Err(IrError::BrokenLink);
            }
            visit(slot, operand)?;
            count += 1;
            prev = Link::to(Some(slot));
            next = links.next.get(self.id);
        }
        if count != list.len() || prev != list.last {
            return Err(IrError::BrokenLink);
        }
        Ok(())
    }

    /// Empty the use list of `value`, unlinking every member.
    fn clear_uses(&mut self, value: ValueId) {
        let slots: Vec<_> = self.use_list(self.values[value.slot()].uses).collect();
        for slot in slots {
            let operand = self.operand_links_mut(slot);
            operand.prev = Link::NONE;
            operand.next = Link::NONE;
        }
        self.values[value.slot()].uses = UseList::default();
        if let Some(released) = &mut self.released_values {
            released.push(value);
        }
    }

    /// Make `slots` the use list of `value`, in that order; each slot is in no other list.
    fn set_uses(&mut self, value: ValueId, slots: &[OperandId]) {
        self.clear_uses(value);
        for &slot in slots {
            self.link_use(value, slot);
        }
    }

    /// The use list of `value` as it is, for [`Self::restore_uses`].
    fn save_uses(&self, value: ValueId) -> SavedUses {
        let list = self.values[value.slot()].uses;
        SavedUses {
            value,
            list,
            links: self
                .use_list(list)
                .map(|slot| {
                    let operand = self.operands.row(slot.slot()).unwrap();
                    (slot, operand.next, operand.prev)
                })
                .collect(),
        }
    }

    /// Put back a use list saved before a failed edit: its ends and the links of its members.
    /// The edit's new operands are dropped or restored by the caller, so that every list is
    /// as it was however the restores are ordered.
    fn restore_uses(&mut self, saved: SavedUses) {
        self.values[saved.value.slot()].uses = saved.list;
        for (slot, next, prev) in saved.links {
            if let Some(operand) = self.operands.row_mut(slot.slot()) {
                operand.next = next;
                operand.prev = prev;
            }
        }
    }

    /// The type of value `id`.
    pub fn value_type(&self, id: ValueId) -> Result<&Type, IrError> {
        Ok(&self.types[self.value(id)?.ty])
    }

    /// The module's types.
    pub fn types(&self) -> &TypeTable {
        &self.types
    }

    /// The type `r` of this module.
    pub fn ty(&self, r: TypeRef) -> &Type {
        &self.types[r]
    }

    /// The ref of `ty` in this module, added to its types if new.
    pub fn intern(&mut self, ty: impl IntoTypeRef) -> TypeRef {
        ty.into_type_ref(&mut self.types)
    }

    /// The module's types, to intern new ones: a reader parses its types straight into them.
    /// Interning only adds types, so every ref handed out stays valid.
    pub fn types_mut(&mut self) -> &mut TypeTable {
        &mut self.types
    }

    /// The name's bytes, when it has one; numeric assembly slots are available through
    /// `value_name`.
    pub fn name(&self, id: ValueId) -> Result<Option<&crate::bytes::ByteStr>, IrError> {
        Ok(self.value_name(id)?.and_then(super::ValueName::as_bytes))
    }

    /// The name as text, when it has one and that is UTF-8: what the code from the transfer on
    /// reads until its names are bytes as well.
    pub fn name_str(&self, id: ValueId) -> Result<Option<&str>, IrError> {
        Ok(self.value_name(id)?.and_then(super::ValueName::as_str))
    }

    pub fn value_name(&self, id: ValueId) -> Result<Option<&super::ValueName>, IrError> {
        self.value(id)?;
        Ok(self.names.get(&id))
    }

    /// Look up a named global variable, function, alias, or ifunc by its actual
    /// byte-valued symbol name. Numeric assembly slots are not symbol names.
    pub fn named_global(&self, name: &[u8]) -> Option<ValueId> {
        self.global_names.get(name).copied()
    }

    pub(crate) fn finish_value_names(&mut self, discard: bool, detached_block_labels: bool) {
        self.discard_value_names = discard;
        self.names.retain(|id, name| match name {
            super::ValueName::Named(_) => {
                !discard
                    || !matches!(
                        self.values[id.slot()].kind,
                        ValueKind::Argument { .. } | ValueKind::Instruction(_)
                    )
            }
            // In MIR data a detached block's number is its address label.
            super::ValueName::Number(_) => {
                detached_block_labels
                    && matches!(self.values[id.slot()].kind, ValueKind::Block(b)
                    if self.functions[self.blocks[b.slot()].as_ref().unwrap().parent.slot()]
                        .as_ref().unwrap().declaration)
            }
        });
        // Numeric slots can account for nearly every entry in a large module.
        // The remaining names stay with the module through code generation.
        self.names.shrink_to_fit();
    }

    pub fn set_name(&mut self, id: ValueId, name: Option<String>) -> Result<(), IrError> {
        self.set_value_name(id, name.map(Into::into))
    }

    /// Assign a debug name, or an actual symbol name for globals/functions.
    /// Global symbols share one unique namespace; collisions acquire a numeric
    /// suffix. Local debug names may repeat: printing chooses unique assembly
    /// names without changing this map. Empty names clear the assignment.
    pub fn set_value_name(
        &mut self,
        id: ValueId,
        name: Option<super::ValueName>,
    ) -> Result<(), IrError> {
        let kind = self.value(id)?.kind;
        if self.discard_value_names
            && matches!(kind, ValueKind::Argument { .. } | ValueKind::Instruction(_))
        {
            return Ok(());
        }
        let symbol = matches!(
            kind,
            ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_)
        );
        let mut name = name.filter(|name| name.as_bytes() != Some(&[][..]));
        if symbol && let Some(super::ValueName::Named(requested)) = &mut name {
            let occupied = |name: &[u8]| {
                self.global_names
                    .get(name)
                    .is_some_and(|&owner| owner != id)
            };
            if occupied(requested) {
                let base = requested.clone();
                let mut serial = 1_u64;
                loop {
                    let mut candidate = base.clone();
                    candidate.extend_from_slice(format!(".{serial}").as_bytes());
                    if !occupied(&candidate) {
                        *requested = candidate;
                        break;
                    }
                    serial += 1;
                }
            }
        }
        self.check_function_name_change(id, name.as_ref())?;
        if symbol {
            if let Some(super::ValueName::Named(previous)) = self.names.get(&id) {
                self.global_names.remove(previous);
            }
            if let Some(super::ValueName::Named(requested)) = &name {
                self.global_names.insert(requested.clone(), id);
            }
        }
        if let Some(name) = name {
            self.names.insert(id, name);
        } else {
            self.names.remove(&id);
        }
        Ok(())
    }

    pub fn operand(&self, id: OperandId) -> Result<Operand, IrError> {
        self.check(id)?;
        self.operands.get(id.slot()).ok_or(IrError::InvalidHandle)
    }

    /// Room for so many more instructions, values and operands, as a reader expects them, so that
    /// the arenas need not grow (and copy) as it adds them.
    pub fn reserve(&mut self, instructions: usize, values: usize, operands: usize) {
        self.instructions.reserve(instructions);
        self.values.reserve(values);
        self.operands.reserve(operands);
    }

    /// Give back the room the arenas of a module just read have beyond their rows, which is more
    /// than the rows take where a reader's estimate (`reserve`) was high or an arena doubled
    /// last. The arenas live as long as the module. An eighth stays for what the passes add.
    pub fn shrink_tables(&mut self) {
        macro_rules! shrink {
            ($($table:ident),*) => { $(shrink_table(&mut self.$table);)* };
        }
        // The smaller ones first: a table that moves exists twice meanwhile.
        shrink!(
            blocks,
            constants,
            debug_records,
            instructions,
            metadata_nodes,
            values,
            metadata_values
        );
        self.payloads.shrink();
        self.operands.shrink();
    }

    fn add_value(
        &mut self,
        ty: impl IntoTypeRef,
        name: Option<super::ValueName>,
        kind: ValueKind,
    ) -> ValueId {
        let id = ValueId::new(self.id, self.values.len());
        let ty = ty.into_type_ref(&mut self.types);
        self.values.push(Value {
            ty,
            kind,
            constant_row: ConstantRow::NONE,
            uses: UseList::default(),
        });
        self.set_value_name(id, name)
            .expect("a newly allocated value has a valid handle");
        id
    }

    pub fn add_function(&mut self, name: impl Into<super::ValueName>) -> FunctionId {
        self.add_function_with_type(name, Type::Void)
            .expect("void is a valid return type")
    }

    pub fn add_function_with_type(
        &mut self,
        name: impl Into<super::ValueName>,
        return_type: impl IntoTypeRef,
    ) -> Result<FunctionId, IrError> {
        let return_type = self.prepare_type(return_type)?;
        self.add_function_signature(name, return_type, false, false)
    }

    pub fn add_function_signature(
        &mut self,
        name: impl Into<super::ValueName>,
        return_type: impl IntoTypeRef,
        variadic: bool,
        declaration: bool,
    ) -> Result<FunctionId, IrError> {
        let return_type = return_type.into_type_ref(&mut self.types);
        let name = name.into();
        if !declaration
            && !self.defer_instruction_metadata_contracts
            && intrinsic_uses::intrinsic_name(Some(&name))
        {
            return Err(IrError::InvalidIntrinsicUse);
        }
        let return_type = self.prepare_type(return_type)?;
        self.check_type_structure(&self.types[return_type])?;
        if !self.types[return_type].is_valid_return_type() {
            return Err(IrError::InvalidType);
        }
        if !self.defer_instruction_metadata_contracts {
            self.check_special_function_signature(Some(&name), &self.types[return_type], &[])?;
        }
        let schema = name
            .as_str()
            .and_then(super::IntrinsicAttributes::lookup)
            .filter(|_| !PYTHON_DECLARATIONS.with(std::cell::Cell::get));
        let attributes = schema.map(|s| s.function_attributes()).unwrap_or_default();
        let return_attributes = schema
            .map(|s| s.return_attributes(&self.types, &self.types[return_type]))
            .transpose()?
            .unwrap_or_default();
        self.check_value_attributes(
            &return_attributes,
            AttributePosition::Return,
            &self.types[return_type],
        )?;
        let id = FunctionId::new(self.id, self.functions.len());
        self.items.push(ModuleItem::Function(id));
        let value = self.add_value(
            Type::Pointer { address_space: 0 },
            Some(name.clone()),
            ValueKind::Function(id),
        );
        self.functions.push(Some(Function {
            value,
            return_type,
            variadic,
            declaration,
            definition_stripped: false,
            calling_convention: CallingConvention::C,
            properties: FunctionProperties::default(),
            data: Vec::new(),
            metadata: Vec::new(),
            attributes,
            return_attributes,
            argument_attributes: Vec::new(),
            attribute_groups: Vec::new(),
            arguments: Vec::new(),
            blocks: Vec::new(),
            use_list_orders: Vec::new(),
        }));
        Ok(id)
    }

    pub(crate) fn add_implicit_function_signature(
        &mut self,
        name: super::ValueName,
        return_type: impl IntoTypeRef,
        variadic: bool,
    ) -> Result<FunctionId, IrError> {
        let return_type = self.prepare_type(return_type)?;
        let function = self.add_function_signature(name, return_type, variadic, true)?;
        self.implicit_functions.insert(function);
        self.items.pop();
        let position = self
            .items
            .iter()
            .rposition(|item| {
                matches!(
                    item,
                    ModuleItem::Function(_) | ModuleItem::Global(_) | ModuleItem::IndirectSymbol(_)
                )
            })
            .map(|index| index + 1)
            .unwrap_or_else(|| {
                self.items
                    .iter()
                    .position(|item| {
                        matches!(
                            item,
                            ModuleItem::AttributeGroup(_)
                                | ModuleItem::NamedMetadata(_)
                                | ModuleItem::Metadata(_)
                        )
                    })
                    .unwrap_or(self.items.len())
            });
        self.items.insert(position, ModuleItem::Function(function));
        Ok(function)
    }

    pub fn add_global_definition(
        &mut self,
        name: impl Into<super::ValueName>,
        value_type: impl IntoTypeRef,
        constant: bool,
    ) -> Result<GlobalId, IrError> {
        let value_type = self.prepare_type(value_type)?;
        self.add_global_with_properties(
            name,
            value_type,
            constant,
            true,
            GlobalProperties::default(),
        )
    }

    pub fn add_global_declaration(
        &mut self,
        name: impl Into<super::ValueName>,
        value_type: impl IntoTypeRef,
        constant: bool,
    ) -> Result<GlobalId, IrError> {
        let value_type = self.prepare_type(value_type)?;
        self.add_global_with_properties(
            name,
            value_type,
            constant,
            false,
            GlobalProperties::default(),
        )
    }

    pub fn add_global_with_properties(
        &mut self,
        name: impl Into<super::ValueName>,
        value_type: impl IntoTypeRef,
        constant: bool,
        definition: bool,
        properties: GlobalProperties,
    ) -> Result<GlobalId, IrError> {
        let value_type = self.prepare_type(value_type)?;
        self.check_type_structure(&self.types[value_type])?;
        if matches!(
            self.types[value_type],
            Type::Void
                | Type::Label
                | Type::Metadata
                | Type::Token
                | Type::Function { .. }
                | Type::X86Amx
        ) {
            return Err(IrError::InvalidType);
        }
        if self.types[value_type]
            .target_extension_info()
            .is_some_and(|info| !info.can_be_global)
        {
            return Err(IrError::InvalidType);
        }
        Type::Pointer {
            address_space: properties.address_space,
        }
        .validate(&self.types)
        .map_err(|_| IrError::InvalidType)?;
        self.check_global_properties(&properties, definition, &self.types[value_type], constant)?;
        Ok(self.add_global(name.into(), value_type, constant, definition, properties))
    }

    fn add_global(
        &mut self,
        name: super::ValueName,
        value_type: TypeRef,
        constant: bool,
        definition: bool,
        properties: GlobalProperties,
    ) -> GlobalId {
        let id = GlobalId::new(self.id, self.globals.len());
        let value = self.add_value(
            Type::Pointer {
                address_space: properties.address_space,
            },
            Some(name),
            ValueKind::Global(id),
        );
        let initializer = definition.then(|| {
            let slot = OperandId::new(self.id, self.operands.len());
            self.operands.push(Some(Operand {
                owner: OperandOwner::Global(id),
                index: 0,
                value: None,
            }));
            slot
        });
        self.globals.push(Some(Global {
            value,
            value_type,
            constant,
            initializer,
            alignment: None,
            properties,
            metadata: Vec::new(),
            attribute_groups: Vec::new(),
            attributes: Vec::new(),
        }));
        self.items.push(ModuleItem::Global(id));
        id
    }

    fn check_global_properties(
        &self,
        properties: &GlobalProperties,
        definition: bool,
        value_type: &Type,
        constant: bool,
    ) -> Result<(), IrError> {
        if let Some(comdat) = properties.comdat {
            self.named_comdat(comdat)?;
        }
        Type::Pointer {
            address_space: properties.address_space,
        }
        .validate(&self.types)
        .map_err(|_| IrError::InvalidType)?;
        if !definition && !matches!(properties.linkage, Linkage::External | Linkage::ExternWeak)
            || properties.linkage.is_local()
                && (properties.visibility != Visibility::Default
                    || properties.dll_storage != DllStorage::Default)
            || properties.dso_local && properties.dll_storage == DllStorage::Import
            || properties
                .sanitizers
                .iter()
                .enumerate()
                .any(|(index, flag)| properties.sanitizers[..index].contains(flag))
        {
            return Err(IrError::InvalidGlobalProperties);
        }
        if properties.linkage == Linkage::Common && (constant || properties.comdat.is_some())
            || (!definition || properties.linkage == Linkage::AvailableExternally)
                && properties.comdat.is_some()
            || properties.linkage == Linkage::Appending
                && self
                    .attribute_type(value_type)?
                    .is_some_and(|ty| !matches!(ty, Type::Array { .. }))
        {
            return Err(IrError::InvalidGlobalProperties);
        }
        Ok(())
    }

    pub fn set_global_properties(
        &mut self,
        id: GlobalId,
        properties: GlobalProperties,
    ) -> Result<(), IrError> {
        let global = self.global(id)?;
        self.check_global_properties(
            &properties,
            global.initializer.is_some(),
            &self.types[global.value_type],
            global.constant,
        )?;
        if let Some(slot) = global.initializer
            && let Some(input) = self.operand(slot)?.value
        {
            self.check_global_initializer_linkage(&properties, input)?;
        }
        if *self.value_type(global.value)?
            != (Type::Pointer {
                address_space: properties.address_space,
            })
        {
            return Err(IrError::TypeMismatch);
        }
        if global.properties.linkage != properties.linkage {
            self.check_alias_definition_change(
                global.value,
                properties.linkage,
                global.initializer.is_none(),
            )?;
        }
        self.globals[id.slot()].as_mut().unwrap().properties = properties;
        Ok(())
    }

    pub fn set_global_alignment(
        &mut self,
        id: GlobalId,
        alignment: Option<u64>,
    ) -> Result<(), IrError> {
        if alignment.is_some_and(|align| !valid_alignment(align)) {
            return Err(IrError::InvalidAlignment);
        }
        self.global(id)?;
        self.globals[id.slot()].as_mut().unwrap().alignment = alignment;
        Ok(())
    }

    /// Return the shared undef constant, rejecting invalid or non-value types.
    pub fn add_constant(&mut self, ty: impl IntoTypeRef) -> Result<ValueId, IrError> {
        let ty = self.prepare_type(ty)?;
        self.add_constant_value(ty, Constant::Undef)
    }

    /// Return the module's shared value for an immutable literal constant.
    /// Integer values wrap to their bit width; scalar zero and i1 spellings
    /// normalize before interning. Constants with operands use separate builders.
    /// x87 encodings normalize through APFloat's unnormal/pseudo-denormal rules.
    pub fn add_constant_value(
        &mut self,
        ty: impl IntoTypeRef,
        constant: Constant,
    ) -> Result<ValueId, IrError> {
        let ty = self.prepare_type(ty)?;
        self.check_type_structure(&self.types[ty])?;
        if !self.constant_fits_type(&constant, &self.types[ty]) {
            return Err(IrError::InvalidConstant);
        }
        let constant = match (&self.types[ty], constant) {
            (Type::X86Fp80, Constant::Floating(bits)) => {
                Constant::Floating(super::floating::canonical_x86_fp80_bits(bits))
            }
            (Type::Integer(_) | Type::Byte(_), Constant::ZeroInitializer) => {
                Constant::Integer(0.into())
            }
            (Type::Pointer { .. } | Type::TypedPointer { .. }, Constant::ZeroInitializer) => {
                Constant::Null
            }
            (ty, Constant::ZeroInitializer) if ty.floating_bit_width().is_some() => {
                Constant::Floating(0)
            }
            (_, constant) => constant,
        };
        let constant = match (&self.types[ty], constant) {
            (Type::Integer(bits) | Type::Byte(bits), Constant::Integer(value)) => {
                let value = value
                    .normalized_to_bits(*bits)
                    .ok_or(IrError::InvalidConstant)?;
                if ty == TypeRef::I1 {
                    Constant::Bool(!value.is_zero())
                } else {
                    Constant::Integer(value)
                }
            }
            (_, constant) => constant,
        };
        let key = (
            ty,
            LiteralConstantKey::new(&constant).ok_or(IrError::InvalidConstant)?,
        );
        if let Some(&id) = self.literal_constants.get(&key) {
            return Ok(id);
        }
        let id = self.add_value(ty, None, ValueKind::Constant);
        self.set_constant(id, constant);
        self.literal_constants.insert(key, id);
        Ok(id)
    }

    fn constant_fits_type(&self, constant: &Constant, ty: &Type) -> bool {
        // Named reader input may precede its definition. Once resolved, target
        // extension zero legality must not be bypassed by the named-type leaf.
        if matches!(constant, Constant::ZeroInitializer)
            && let Ok(resolved) = self.resolve_type(ty)
            && let Some(info) = resolved.target_extension_info()
        {
            return info.has_zero_initializer;
        }
        if constant.fits_type(&self.types, ty) {
            return true;
        }
        if !matches!(ty, Type::Named(_) | Type::Identified(_)) {
            return false;
        }
        self.resolve_named_type(ty)
            .is_ok_and(|resolved| constant.fits_type(&self.types, resolved))
    }

    /// Intern a scalar integer, wrapping its signed or unsigned value to the
    /// requested type width. i1 values canonicalize to boolean constants.
    /// Non-integer types are rejected by the ordinary typed constant checks.
    pub fn add_integer_constant(
        &mut self,
        ty: impl IntoTypeRef,
        value: impl Into<IntegerValue>,
    ) -> Result<ValueId, IrError> {
        let ty = ty.into_type_ref(&mut self.types);
        self.add_constant_value(ty, Constant::Integer(value.into()))
    }

    /// Rebuild a constant with new inputs, preserving its type and properties.
    /// The original and its users are unchanged. Structurally identical results
    /// share identity through the ordinary constant builders.
    pub fn rebuild_constant(
        &mut self,
        original: ValueId,
        values: &[ValueId],
    ) -> Result<ValueId, IrError> {
        let original_value = self.value(original)?;
        let constant = original_value
            .constant()
            .cloned()
            .ok_or(IrError::InvalidConstant)?;
        let ty = self.types[original_value.ty].clone();
        if constant.operands().len() != values.len() {
            return Err(IrError::InvalidOperandCount);
        }
        for &value in values {
            self.value(value)?;
        }
        if constant
            .operands()
            .iter()
            .zip(values)
            .all(|(&slot, &value)| {
                self.operand(slot)
                    .is_ok_and(|operand| operand.value == Some(value))
            })
        {
            return Ok(original);
        }
        match constant {
            Constant::Aggregate(_) => self.add_aggregate_constant(ty, values.to_vec()),
            Constant::Splat(_) => self.add_splat_constant(ty, values[0]),
            Constant::GetElementPtr { properties, .. } => {
                self.add_gep_constant(ty, properties, values.to_vec())
            }
            Constant::Cast { opcode, .. } => self.add_cast_constant(ty, opcode, values[0]),
            Constant::Binary { opcode, flags, .. } => {
                self.add_binary_constant(ty, opcode, flags, [values[0], values[1]])
            }
            Constant::Compare { predicate, .. } => {
                if predicate
                    .result_type(&self.types, self.value_type(values[0])?)
                    .as_ref()
                    != Some(&ty)
                {
                    return Err(IrError::TypeMismatch);
                }
                self.add_compare_constant(predicate, [values[0], values[1]])
            }
            Constant::VectorOperation { opcode, .. } => {
                self.add_vector_operation_constant(ty, opcode, values.to_vec())
            }
            Constant::SymbolModifier { kind, .. } => {
                if *self.value_type(values[0])? != ty {
                    return Err(IrError::TypeMismatch);
                }
                self.add_symbol_modifier_constant(kind, values[0])
            }
            Constant::PtrAuth(_) => self.add_ptrauth_constant(values.to_vec()),
            Constant::BlockAddress(_) => {
                let ValueKind::Function(function) = self.value(values[0])?.kind else {
                    return Err(IrError::InvalidBlockAddress);
                };
                let ValueKind::Block(block) = self.value(values[1])?.kind else {
                    return Err(IrError::InvalidBlockAddress);
                };
                if *self.value_type(values[0])? != ty {
                    return Err(IrError::TypeMismatch);
                }
                self.add_block_address_constant(function, block)
            }
            // Operand-free constants returned through the identity path above.
            Constant::Integer(_)
            | Constant::Floating(_)
            | Constant::Bool(_)
            | Constant::Null
            | Constant::TokenNone
            | Constant::Undef
            | Constant::Poison
            | Constant::ZeroInitializer
            | Constant::ByteString(_) => Ok(original),
        }
    }

    /// Whether `value` is a constant that Python's pool would own: a literal, or a constant
    /// whose operands all are.
    fn is_pooled_constant(&self, value: ValueId) -> Result<bool, IrError> {
        let mut pending: SmallVec<[_; 8]> = smallvec![value];
        while let Some(value) = pending.pop() {
            let data = self.value(value)?;
            if data.kind != ValueKind::Constant {
                return Ok(false);
            }
            if let Some(constant) = data.constant() {
                for &slot in constant.operands() {
                    pending.push(self.operand(slot)?.value.ok_or(IrError::BrokenLink)?);
                }
            }
        }
        Ok(true)
    }

    /// Whether `a` and `b` are the same value, counting structurally identical constants as
    /// one: an expression over a global is a value of its own each time the text writes it,
    /// so a phi's repeated entries for one predecessor can hold distinct but equal copies.
    pub(crate) fn same_value(&self, a: ValueId, b: ValueId) -> Result<bool, IrError> {
        if a == b {
            return Ok(true);
        }
        let (left, right) = (self.value(a)?, self.value(b)?);
        if left.kind != ValueKind::Constant
            || right.kind != ValueKind::Constant
            || left.ty != right.ty
        {
            return Ok(false);
        }
        let (Some(x), Some(y)) = (left.constant(), right.constant()) else {
            return Ok(false);
        };
        let same_properties = match (x, y) {
            (
                Constant::GetElementPtr { properties: p, .. },
                Constant::GetElementPtr { properties: q, .. },
            ) => p == q,
            (Constant::Cast { opcode: p, .. }, Constant::Cast { opcode: q, .. })
            | (
                Constant::VectorOperation { opcode: p, .. },
                Constant::VectorOperation { opcode: q, .. },
            ) => p == q,
            (
                Constant::Binary {
                    opcode: p,
                    flags: f,
                    ..
                },
                Constant::Binary {
                    opcode: q,
                    flags: g,
                    ..
                },
            ) => p == q && f == g,
            (Constant::Compare { predicate: p, .. }, Constant::Compare { predicate: q, .. }) => {
                p == q
            }
            (
                Constant::SymbolModifier { kind: p, .. },
                Constant::SymbolModifier { kind: q, .. },
            ) => p == q,
            (Constant::Aggregate(_), Constant::Aggregate(_))
            | (Constant::Splat(_), Constant::Splat(_))
            | (Constant::PtrAuth(_), Constant::PtrAuth(_))
            | (Constant::BlockAddress(_), Constant::BlockAddress(_)) => true,
            _ => return Ok(x.operands().is_empty() && x == y),
        };
        if !same_properties || x.operands().len() != y.operands().len() {
            return Ok(false);
        }
        for (&p, &q) in x.operands().iter().zip(y.operands()) {
            let p = self.operand(p)?.value.ok_or(IrError::BrokenLink)?;
            let q = self.operand(q)?.value.ok_or(IrError::BrokenLink)?;
            if !self.same_value(p, q)? {
                return Ok(false);
            }
        }
        Ok(true)
    }

    /// Find a structurally identical operand-bearing constant. Reverse uses
    /// provide an index that stays current across edits, including RAUW and
    /// temporary operand disconnection. Choose the least used input to bound
    /// searches involving common constants such as integer zero.
    fn find_operand_constant(
        &self,
        ty: &Type,
        values: &[ValueId],
        same_properties: impl Fn(&Constant) -> bool,
    ) -> Result<Option<ValueId>, IrError> {
        // Python's constant pool shares a constant with operands only where all of them are
        // constants of the pool themselves: an expression over a global, a function or a block
        // is a value of its own each time it is made (each place the IR text writes it).
        // Passes tell values apart by identity, so the same has to hold here.
        if self.python_constant_pooling {
            for &value in values {
                if !self.is_pooled_constant(value)? {
                    return Ok(None);
                }
            }
        }
        let matches = |id| -> Result<bool, IrError> {
            let candidate = self.value(id)?;
            let Some(constant) = candidate.constant() else {
                return Ok(false);
            };
            if self.types[candidate.ty] != *ty || !same_properties(constant) {
                return Ok(false);
            }
            let slots = constant.operands();
            if slots.len() != values.len() {
                return Ok(false);
            }
            for (&slot, &value) in slots.iter().zip(values) {
                if self.operand(slot)?.value != Some(value) {
                    return Ok(false);
                }
            }
            Ok(true)
        };
        let mut least_used: Option<Uses<'_>> = None;
        for &value in values {
            let uses = self.uses(value)?;
            if least_used
                .as_ref()
                .is_none_or(|previous| uses.len() < previous.len())
            {
                least_used = Some(uses);
            }
        }
        if let Some(uses) = least_used {
            for slot in uses {
                if let OperandOwner::Constant(owner) = self.operand(slot)?.owner
                    && matches(owner)?
                {
                    return Ok(Some(owner));
                }
            }
        } else {
            // Empty aggregates have no input whose reverse uses can index them.
            for (slot, value) in self.values.iter().enumerate() {
                let id = ValueId::new(self.id, slot);
                if value.kind == ValueKind::Constant && matches(id)? {
                    return Ok(Some(id));
                }
            }
        }
        Ok(None)
    }

    /// Repeat a scalar over a vector. Fixed vectors use ordinary aggregate
    /// element slots; scalable vectors retain one linked scalar operand.
    pub fn add_splat_constant(
        &mut self,
        ty: impl IntoTypeRef,
        element: ValueId,
    ) -> Result<ValueId, IrError> {
        let ty = self.prepare_type(ty)?;
        self.check_type_structure(&self.types[ty])?;
        let resolved = self
            .resolve_named_type(&self.types[ty])
            .map_err(|_| IrError::InvalidConstant)?;
        let Type::Vector {
            count,
            scalable,
            element: element_type,
        } = resolved
        else {
            return Err(IrError::TypeMismatch);
        };
        if *count == 0 || self.value(element)?.ty != *element_type {
            return Err(IrError::TypeMismatch);
        }
        self.check_constant_input(element)?;
        if !scalable {
            let count = usize::try_from(*count).map_err(|_| IrError::InvalidConstant)?;
            return self.add_aggregate_constant(ty, vec![element; count]);
        }
        if let Some(id) = self.find_operand_constant(&self.types[ty], &[element], |constant| {
            matches!(constant, Constant::Splat(_))
        })? {
            return Ok(id);
        }
        let id = self.add_value(ty, None, ValueKind::Constant);
        let operand = OperandId::new(self.id, self.operands.len());
        self.operands.push(Some(Operand {
            owner: OperandOwner::Constant(id),
            index: 0,
            value: None,
        }));
        self.set_constant(id, Constant::Splat(operand));
        self.set_operand(operand, element)?;
        Ok(id)
    }

    pub fn add_aggregate_constant(
        &mut self,
        ty: impl IntoTypeRef,
        elements: Vec<ValueId>,
    ) -> Result<ValueId, IrError> {
        let ty = self.prepare_type(ty)?;
        self.check_type_structure(&self.types[ty])?;
        let expected = self.aggregate_element_types(&self.types[ty], elements.len())?;
        for (&element, ty) in elements.iter().zip(&expected) {
            if self.value(element)?.ty != *ty {
                return Err(IrError::TypeMismatch);
            }
            self.check_constant_input(element)?;
        }
        if let Some(id) = self.find_operand_constant(&self.types[ty], &elements, |constant| {
            matches!(constant, Constant::Aggregate(_))
        })? {
            return Ok(id);
        }
        let id = self.add_value(ty, None, ValueKind::Constant);
        let slots: Vec<_> = (0..elements.len())
            .map(|index| {
                let slot = OperandId::new(self.id, self.operands.len());
                self.operands.push(Some(Operand {
                    owner: OperandOwner::Constant(id),
                    index,
                    value: None,
                }));
                slot
            })
            .collect();
        self.set_constant(id, Constant::Aggregate(slots.clone()));
        for (slot, element) in slots.into_iter().zip(elements) {
            self.set_operand(slot, element)?;
        }
        Ok(id)
    }

    pub fn add_gep_constant(
        &mut self,
        ty: impl IntoTypeRef,
        properties: GepProperties,
        values: Vec<ValueId>,
    ) -> Result<ValueId, IrError> {
        let ty = self.prepare_type(ty)?;
        let mut properties = properties;
        properties.source_element_type = self.prepare_type(properties.source_element_type)?;
        self.check_type_structure(&self.types[ty])?;
        self.types[properties.source_element_type]
            .validate(&self.types)
            .map_err(|_| IrError::InvalidType)?;
        if gep_pointer_shape(&self.types, &self.types[ty]).is_none()
            || values.is_empty()
            || properties
                .inrange
                .as_ref()
                .is_some_and(|inrange| !inrange.valid_for_indices(values.len() - 1))
        {
            return Err(IrError::InvalidGep);
        }
        let (address_space, result_shape) =
            gep_pointer_shape(&self.types, &self.types[ty]).ok_or(IrError::InvalidGep)?;
        let mut observed_shape = None;
        for (index, &value) in values.iter().enumerate() {
            let candidate = self.value(value)?;
            let shape = if index == 0 {
                let (candidate_address_space, shape) =
                    gep_pointer_shape(&self.types, &self.types[candidate.ty])
                        .ok_or(IrError::TypeMismatch)?;
                if candidate_address_space != address_space {
                    return Err(IrError::TypeMismatch);
                }
                shape
            } else {
                gep_integer_shape(&self.types, &self.types[candidate.ty])
                    .ok_or(IrError::TypeMismatch)?
            };
            if let Some(shape) = shape {
                if observed_shape.is_some_and(|observed| observed != shape) {
                    return Err(IrError::TypeMismatch);
                }
                observed_shape = Some(shape);
            }
            self.check_constant_input(value)?;
        }
        if observed_shape != result_shape {
            return Err(IrError::TypeMismatch);
        }
        self.check_gep_path_values(&properties, &values[1..])?;
        if let Some(id) = self.find_operand_constant(&self.types[ty], &values, |constant| matches!(constant, Constant::GetElementPtr { properties: existing, .. } if *existing == properties))? {
            return Ok(id);
        }
        let id = self.add_value(ty, None, ValueKind::Constant);
        let slots: Vec<_> = (0..values.len())
            .map(|index| {
                let slot = OperandId::new(self.id, self.operands.len());
                self.operands.push(Some(Operand {
                    owner: OperandOwner::Constant(id),
                    index,
                    value: None,
                }));
                slot
            })
            .collect();
        self.set_constant(
            id,
            Constant::GetElementPtr {
                properties,
                operands: slots.clone(),
            },
        );
        for (slot, value) in slots.into_iter().zip(values) {
            self.set_operand(slot, value)?;
        }
        Ok(id)
    }

    pub fn add_vector_operation_constant(
        &mut self,
        ty: impl IntoTypeRef,
        opcode: Opcode,
        values: Vec<ValueId>,
    ) -> Result<ValueId, IrError> {
        let ty = self.prepare_type(ty)?;
        self.check_type_structure(&self.types[ty])?;
        self.check_vector_constant_operands(&self.types[ty], opcode, &values)?;
        for &value in &values {
            self.check_constant_input(value)?;
        }
        if let Some(id) = self.find_operand_constant(&self.types[ty], &values, |constant| matches!(constant, Constant::VectorOperation { opcode: existing, .. } if *existing == opcode))? {
            return Ok(id);
        }
        let id = self.add_value(ty, None, ValueKind::Constant);
        let operands: Vec<_> = values
            .iter()
            .enumerate()
            .map(|(index, _)| {
                let slot = OperandId::new(self.id, self.operands.len());
                self.operands.push(Some(Operand {
                    owner: OperandOwner::Constant(id),
                    index,
                    value: None,
                }));
                slot
            })
            .collect();
        self.set_constant(
            id,
            Constant::VectorOperation {
                opcode,
                operands: operands.clone(),
            },
        );
        for (slot, value) in operands.into_iter().zip(values) {
            self.set_operand(slot, value)?;
        }
        Ok(id)
    }

    fn check_vector_constant_operands(
        &self,
        ty: &Type,
        opcode: Opcode,
        values: &[ValueId],
    ) -> Result<(), IrError> {
        match (opcode, values) {
            (Opcode::ExtractElement, [vector, index]) => {
                let Type::Vector { element, .. } = self.value_type(*vector)? else {
                    return Err(IrError::TypeMismatch);
                };
                if self.types[*element] != *ty
                    || !matches!(*self.value_type(*index)?, Type::Integer(_))
                {
                    return Err(IrError::TypeMismatch);
                }
            }
            (Opcode::InsertElement, [vector, element, index]) => {
                let Type::Vector {
                    element: expected, ..
                } = ty
                else {
                    return Err(IrError::TypeMismatch);
                };
                if *self.value_type(*vector)? != *ty
                    || self.value(*element)?.ty != *expected
                    || !matches!(*self.value_type(*index)?, Type::Integer(_))
                {
                    return Err(IrError::TypeMismatch);
                }
            }
            (Opcode::ShuffleVector, [left, right, mask]) => {
                let Type::Vector {
                    count,
                    scalable,
                    element,
                } = ty
                else {
                    return Err(IrError::TypeMismatch);
                };
                let source = self.value_type(*left)?;
                let Type::Vector {
                    element: source_element,
                    ..
                } = source
                else {
                    return Err(IrError::TypeMismatch);
                };
                if *self.value_type(*right)? != *source || source_element != element {
                    return Err(IrError::TypeMismatch);
                }
                if *self.value_type(*mask)?
                    != (Type::Vector {
                        count: *count,
                        scalable: *scalable,
                        element: TypeRef::I32,
                    })
                {
                    return Err(IrError::TypeMismatch);
                }
                self.check_shuffle_mask(*mask, source)?;
            }
            _ => return Err(IrError::UnsupportedOpcode),
        }
        Ok(())
    }

    pub fn add_symbol_modifier_constant(
        &mut self,
        kind: SymbolModifierKind,
        target: ValueId,
    ) -> Result<ValueId, IrError> {
        if !self.valid_symbol_modifier_target(kind, target)? {
            return Err(IrError::InvalidConstant);
        }
        let ty = self.value_type(target)?.clone();
        if let Some(id) = self.find_operand_constant(&ty, &[target], |constant| matches!(constant, Constant::SymbolModifier { kind: existing, .. } if *existing == kind))? {
            return Ok(id);
        }
        let id = self.add_value(ty, None, ValueKind::Constant);
        let operand = OperandId::new(self.id, self.operands.len());
        self.operands.push(Some(Operand {
            owner: OperandOwner::Constant(id),
            index: 0,
            value: None,
        }));
        self.set_constant(id, Constant::SymbolModifier { kind, operand });
        self.set_operand(operand, target)?;
        Ok(id)
    }

    fn valid_symbol_modifier_target(
        &self,
        kind: SymbolModifierKind,
        target: ValueId,
    ) -> Result<bool, IrError> {
        Ok(match self.value(target)?.kind {
            ValueKind::Function(_) => true,
            ValueKind::Global(_) => kind == SymbolModifierKind::NoCfi,
            ValueKind::IndirectSymbol(symbol) => {
                kind == SymbolModifierKind::NoCfi
                    || matches!(
                        self.types[self.indirect_symbol(symbol)?.value_type],
                        Type::Function { .. }
                    )
            }
            _ => false,
        })
    }

    pub fn add_ptrauth_constant(&mut self, values: Vec<ValueId>) -> Result<ValueId, IrError> {
        self.check_ptrauth_operands(&values)?;
        let ty = Type::Pointer { address_space: 0 };
        if let Some(id) = self.find_operand_constant(&ty, &values, |constant| {
            matches!(constant, Constant::PtrAuth(_))
        })? {
            return Ok(id);
        }
        let id = self.add_value(ty, None, ValueKind::Constant);
        let operands: Vec<_> = values
            .iter()
            .enumerate()
            .map(|(index, _)| {
                let slot = OperandId::new(self.id, self.operands.len());
                self.operands.push(Some(Operand {
                    owner: OperandOwner::Constant(id),
                    index,
                    value: None,
                }));
                slot
            })
            .collect();
        self.set_constant(id, Constant::PtrAuth(operands.clone()));
        for (slot, value) in operands.into_iter().zip(values) {
            self.set_operand(slot, value)?;
        }
        Ok(id)
    }

    fn check_ptrauth_operands(&self, values: &[ValueId]) -> Result<(), IrError> {
        if !matches!(values.len(), 2 | 4) {
            return Err(IrError::InvalidOperandCount);
        }
        for (index, &value) in values.iter().enumerate() {
            let ty = self.value_type(value)?;
            let expected = match index {
                0 | 3 => Type::Pointer { address_space: 0 },
                1 => Type::Integer(32),
                2 => Type::Integer(64),
                _ => unreachable!(),
            };
            if *ty != expected {
                return Err(IrError::TypeMismatch);
            }
            self.check_constant_input(value)?;
        }
        Ok(())
    }

    pub fn add_cast_constant(
        &mut self,
        ty: impl IntoTypeRef,
        opcode: Opcode,
        source: ValueId,
    ) -> Result<ValueId, IrError> {
        let ty = self.prepare_type(ty)?;
        self.check_type_structure(&self.types[ty])?;
        let source_type = self.value_type(source)?;
        self.check_constant_input(source)?;
        if !matches!(
            opcode,
            Opcode::Trunc
                | Opcode::BitCast
                | Opcode::AddrSpaceCast
                | Opcode::IntToPtr
                | Opcode::PtrToInt
                | Opcode::PtrToAddr
        ) || !self.valid_cast_types(&opcode, source_type, &self.types[ty])
        {
            return Err(IrError::InvalidConstant);
        }
        if let Some(id) = self.find_operand_constant(&self.types[ty], &[source], |constant| matches!(constant, Constant::Cast { opcode: existing, .. } if *existing == opcode))? {
            return Ok(id);
        }
        let id = self.add_value(ty, None, ValueKind::Constant);
        let operand = OperandId::new(self.id, self.operands.len());
        self.operands.push(Some(Operand {
            owner: OperandOwner::Constant(id),
            index: 0,
            value: None,
        }));
        self.set_constant(id, Constant::Cast { opcode, operand });
        self.set_operand(operand, source)?;
        Ok(id)
    }

    pub fn add_binary_constant(
        &mut self,
        ty: impl IntoTypeRef,
        opcode: Opcode,
        flags: IntegerFlags,
        values: [ValueId; 2],
    ) -> Result<ValueId, IrError> {
        let ty = self.prepare_type(ty)?;
        if !integer_type(&self.types, &self.types[ty])
            || !matches!(
                opcode,
                Opcode::Add | Opcode::Sub | Opcode::Mul | Opcode::Shl | Opcode::Xor
            )
            || !valid_integer_flags(&opcode, flags)
        {
            return Err(IrError::InvalidConstant);
        }
        for &value in &values {
            if self.value(value)?.ty != ty {
                return Err(IrError::TypeMismatch);
            }
            self.check_constant_input(value)?;
        }
        if let Some(id) = self.find_operand_constant(&self.types[ty], &values, |constant| matches!(constant, Constant::Binary { opcode: existing_opcode, flags: existing_flags, .. } if *existing_opcode == opcode && *existing_flags == flags))? {
            return Ok(id);
        }
        let id = self.add_value(ty, None, ValueKind::Constant);
        let operands = [0, 1].map(|index| {
            let slot = OperandId::new(self.id, self.operands.len());
            self.operands.push(Some(Operand {
                owner: OperandOwner::Constant(id),
                index,
                value: None,
            }));
            slot
        });
        self.set_constant(
            id,
            Constant::Binary {
                opcode,
                flags,
                operands,
            },
        );
        for (slot, value) in operands.into_iter().zip(values) {
            self.set_operand(slot, value)?;
        }
        Ok(id)
    }

    pub fn add_compare_constant(
        &mut self,
        predicate: ConstantPredicate,
        values: [ValueId; 2],
    ) -> Result<ValueId, IrError> {
        let ty = predicate
            .result_type(&self.types, self.value_type(values[0])?)
            .ok_or(IrError::TypeMismatch)?;
        if self.value(values[0])?.ty != self.value(values[1])?.ty {
            return Err(IrError::TypeMismatch);
        }
        for value in values {
            self.check_constant_input(value)?;
        }
        if let Some(id) = self.find_operand_constant(&ty, &values, |constant| matches!(constant, Constant::Compare { predicate: existing, .. } if *existing == predicate))? {
            return Ok(id);
        }
        let id = self.add_value(ty, None, ValueKind::Constant);
        let operands = [0, 1].map(|index| {
            let slot = OperandId::new(self.id, self.operands.len());
            self.operands.push(Some(Operand {
                owner: OperandOwner::Constant(id),
                index,
                value: None,
            }));
            slot
        });
        self.set_constant(
            id,
            Constant::Compare {
                predicate,
                operands,
            },
        );
        for (slot, value) in operands.into_iter().zip(values) {
            self.set_operand(slot, value)?;
        }
        Ok(id)
    }

    pub fn set_constant_comparison_predicate(
        &mut self,
        id: ValueId,
        predicate: ConstantPredicate,
    ) -> Result<(), IrError> {
        let value = self.value(id)?;
        let Some(Constant::Compare {
            operands,
            predicate: previous,
        }) = value.constant()
        else {
            return Err(IrError::InvalidConstant);
        };
        let previous = *previous;
        let operand = self
            .operand(operands[0])?
            .value
            .ok_or(IrError::BrokenLink)?;
        if predicate
            .result_type(&self.types, self.value_type(operand)?)
            .as_ref()
            != Some(&self.types[value.ty])
        {
            return Err(IrError::TypeMismatch);
        }
        if previous == predicate {
            return Ok(());
        }
        if let Some(Constant::Compare {
            predicate: stored, ..
        }) = self.constant_mut(id)
        {
            *stored = predicate;
        }
        if let Err(error) = self.check_dependent_value_uses(std::iter::once(id)) {
            if let Some(Constant::Compare {
                predicate: stored, ..
            }) = self.constant_mut(id)
            {
                *stored = previous;
            }
            return Err(error);
        }
        self.discard_use_list_orders();
        Ok(())
    }

    pub fn add_block_address_constant(
        &mut self,
        function: FunctionId,
        block: BlockId,
    ) -> Result<ValueId, IrError> {
        let function_value = self.function(function)?.value;
        let target = self.block(block)?;
        if target.parent != function {
            return Err(IrError::InvalidBlockAddress);
        }
        let block_value = target.value;
        let ty = self.value_type(function_value)?.clone();
        if let Some(id) =
            self.find_operand_constant(&ty, &[function_value, block_value], |constant| {
                matches!(constant, Constant::BlockAddress(_))
            })?
        {
            return Ok(id);
        }
        let id = self.add_value(ty, None, ValueKind::Constant);
        let operands = [0, 1].map(|index| {
            let slot = OperandId::new(self.id, self.operands.len());
            self.operands.push(Some(Operand {
                owner: OperandOwner::Constant(id),
                index,
                value: None,
            }));
            slot
        });
        self.set_constant(id, Constant::BlockAddress(operands));
        self.set_operand(operands[0], function_value)?;
        self.set_operand(operands[1], block_value)?;
        Ok(id)
    }

    fn valid_cast_types(&self, opcode: &Opcode, source: &Type, dest: &Type) -> bool {
        if *opcode == Opcode::BitCast {
            return Self::valid_bitcast_types(&self.types, source, dest);
        }
        if let (
            Type::Vector {
                count: source_count,
                scalable: source_scalable,
                element: source_element,
            },
            Type::Vector {
                count: dest_count,
                scalable: dest_scalable,
                element: dest_element,
            },
        ) = (source, dest)
        {
            if source_count != dest_count || source_scalable != dest_scalable {
                return false;
            }
            return self.valid_cast_types(
                opcode,
                &self.types[*source_element],
                &self.types[*dest_element],
            );
        }
        let pointer = |ty: &Type| matches!(ty, Type::Pointer { .. } | Type::TypedPointer { .. });
        match opcode {
            Opcode::Trunc => {
                matches!((source, dest), (Type::Integer(a), Type::Integer(b)) if a > b)
            }
            Opcode::ZExt | Opcode::SExt => {
                matches!((source, dest), (Type::Integer(a), Type::Integer(b)) if a < b)
            }
            Opcode::FPTrunc => float_width(source)
                .zip(float_width(dest))
                .is_some_and(|(a, b)| a > b),
            Opcode::FPExt => float_width(source)
                .zip(float_width(dest))
                .is_some_and(|(a, b)| a < b),
            Opcode::FPToUI | Opcode::FPToSI => {
                float_width(source).is_some() && matches!(dest, Type::Integer(_))
            }
            Opcode::UIToFP | Opcode::SIToFP => {
                matches!(source, Type::Integer(_)) && float_width(dest).is_some()
            }
            Opcode::IntToPtr => matches!(source, Type::Integer(_)) && pointer(dest),
            Opcode::PtrToInt | Opcode::PtrToAddr => {
                pointer(source) && matches!(dest, Type::Integer(_))
            }
            Opcode::AddrSpaceCast => pointer(source) && pointer(dest) && source != dest,
            _ => false,
        }
    }

    fn valid_bitcast_types(types: &TypeTable, source: &Type, dest: &Type) -> bool {
        let pointer_lanes = |ty: &Type| -> Option<(u32, u64, bool)> {
            match ty {
                Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                    Some((*address_space, 1, false))
                }
                Type::Vector {
                    count,
                    scalable,
                    element,
                } => match types[*element] {
                    Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                        Some((address_space, *count, *scalable))
                    }
                    _ => None,
                },
                _ => None,
            }
        };
        fn primitive_width(ty: &Type) -> Option<u128> {
            match ty {
                Type::Integer(bits) | Type::Byte(bits) => Some(u128::from(*bits)),
                _ => float_width(ty).map(u128::from),
            }
        }
        let numeric_width = |ty: &Type| -> Option<(u128, bool)> {
            match ty {
                Type::X86Mmx => Some((64, false)),
                Type::X86Amx => Some((8192, false)),
                Type::Vector {
                    count,
                    scalable,
                    element,
                } => Some((
                    primitive_width(&types[*element])?.checked_mul(u128::from(*count))?,
                    *scalable,
                )),
                _ => Some((primitive_width(ty)?, false)),
            }
        };
        match (pointer_lanes(source), pointer_lanes(dest)) {
            (Some(source), Some(dest)) => source == dest,
            (Some(_), None) | (None, Some(_)) => false,
            (None, None) => numeric_width(source)
                .zip(numeric_width(dest))
                .is_some_and(|(source, dest)| source == dest),
        }
    }

    fn constant_reaches(&self, start: ValueId, target: ValueId) -> Result<bool, IrError> {
        if start == target {
            return Ok(true);
        }
        let constant = self.value(start)?.constant();
        if constant.is_none_or(|constant| constant.operands().is_empty()) {
            return Ok(false);
        }
        let mut pending = vec![start];
        let mut seen = HashSet::default();
        while let Some(value) = pending.pop() {
            if value == target {
                return Ok(true);
            }
            if !seen.insert(value) {
                continue;
            }
            let slots = self
                .value(value)?
                .constant()
                .map_or(&[][..], Constant::operands);
            for &slot in slots {
                if let Some(child) = self.operand(slot)?.value {
                    pending.push(child);
                }
            }
        }
        Ok(false)
    }

    /// The element types of an aggregate (or vector) type with `count` elements: the shape,
    /// without building a list of types.
    fn aggregate_shape<'a>(
        &'a self,
        ty: &'a Type,
        count: usize,
    ) -> Result<AggregateShape<'a>, IrError> {
        let ty = self
            .resolve_named_type(ty)
            .map_err(|_| IrError::InvalidConstant)?;
        match ty {
            Type::Array {
                count: size,
                element,
            }
            | Type::Vector {
                count: size,
                scalable: false,
                element,
            } if usize::try_from(*size).ok() == Some(count) => {
                Ok(AggregateShape::Uniform(*element))
            }
            Type::Struct { fields, .. } if fields.len() == count => {
                Ok(AggregateShape::Fields(fields))
            }
            _ => Err(IrError::InvalidConstant),
        }
    }

    fn aggregate_element_types(&self, ty: &Type, count: usize) -> Result<Vec<TypeRef>, IrError> {
        Ok(match self.aggregate_shape(ty, count)? {
            AggregateShape::Uniform(element) => vec![element; count],
            AggregateShape::Fields(fields) => fields.to_vec(),
        })
    }

    /// The type of element `index` of an aggregate with `count` elements.
    fn aggregate_element_type(
        &self,
        ty: &Type,
        count: usize,
        index: usize,
    ) -> Result<TypeRef, IrError> {
        match self.aggregate_shape(ty, count)? {
            AggregateShape::Uniform(element) => Ok(element),
            AggregateShape::Fields(fields) => {
                fields.get(index).cloned().ok_or(IrError::InvalidConstant)
            }
        }
    }

    /// Add a typed parameter. Known intrinsic immediate positions receive an
    /// explicit ImmArg attribute, just as imported intrinsic declarations do.
    pub fn add_argument(
        &mut self,
        function: FunctionId,
        ty: impl IntoTypeRef,
        name: Option<super::ValueName>,
    ) -> Result<ValueId, IrError> {
        let ty = self.prepare_type(ty)?;
        self.check_type_structure(&self.types[ty])?;
        if !self.types[ty].is_first_class() {
            return Err(IrError::InvalidType);
        }
        let index = self.function(function)?.arguments.len();
        let initial_attributes = self
            .intrinsic_attributes(function)?
            .filter(|_| !PYTHON_DECLARATIONS.with(std::cell::Cell::get))
            .map(|s| s.parameter_attributes(&self.types, index, &self.types[ty]))
            .transpose()?
            .unwrap_or_default();
        self.check_value_attributes(
            &initial_attributes,
            AttributePosition::Parameter,
            &self.types[ty],
        )?;
        if !self.defer_type_binding {
            let data = self.function(function)?;
            let mut parameters = self.function_parameter_types(function)?;
            parameters.push(&self.types[ty]);
            let mut attributes: Vec<_> =
                data.argument_attributes.iter().map(Vec::as_slice).collect();
            attributes.push(&initial_attributes);
            self.check_parameter_attribute_signature(
                &self.types[data.return_type],
                &parameters,
                &attributes,
                SignatureAttributeContext::Function,
            )?;
        }
        if !self.defer_instruction_metadata_contracts {
            let data = self.function(function)?;
            let mut parameters = self.function_parameter_types(function)?;
            parameters.push(&self.types[ty]);
            self.check_special_function_signature(
                self.value_name(data.value)?,
                &self.types[data.return_type],
                &parameters,
            )?;
        }
        let value = self.add_value(ty, name, ValueKind::argument(function, index));
        self.functions[function.slot()]
            .as_mut()
            .unwrap()
            .arguments
            .push(value);
        self.functions[function.slot()]
            .as_mut()
            .unwrap()
            .argument_attributes
            .push(initial_attributes);
        Ok(value)
    }

    pub fn append_block(
        &mut self,
        function: FunctionId,
        name: Option<super::ValueName>,
    ) -> Result<BlockId, IrError> {
        if self.function(function)?.declaration {
            return Err(IrError::InvalidDeclaration);
        }
        if !self.defer_instruction_metadata_contracts && self.is_intrinsic_function(function)? {
            return Err(IrError::InvalidIntrinsicUse);
        }
        Ok(self.allocate_function_block(function, name))
    }

    /// A block of a declared function that only gives a `blockaddress` its label (MIR's `data`
    /// blocks, whose functions are defined as MIR): the function stays a declaration.
    pub fn add_detached_block_label(
        &mut self,
        function: FunctionId,
        name: super::ValueName,
    ) -> Result<BlockId, IrError> {
        if !self.function(function)?.declaration {
            return Err(IrError::InvalidDeclaration);
        }
        Ok(self.allocate_function_block(function, Some(name)))
    }

    fn allocate_function_block(
        &mut self,
        function: FunctionId,
        name: Option<super::ValueName>,
    ) -> BlockId {
        let id = BlockId::new(self.id, self.blocks.len());
        let value = self.add_value(Type::Label, name.clone(), ValueKind::Block(id));
        self.blocks.push(Some(Block {
            parent: function,
            value,
            instructions: Vec::new(),
            items: Vec::new(),
        }));
        self.functions[function.slot()]
            .as_mut()
            .unwrap()
            .blocks
            .push(id);
        id
    }

    /// Allocate an instruction and its operand slots. Slots can be filled
    /// after all definitions exist, including backedges and forward uses.
    pub fn append_instruction(
        &mut self,
        block: BlockId,
        opcode: Opcode,
        result: Option<(TypeRef, Option<super::ValueName>)>,
        operand_count: usize,
    ) -> Result<InstructionId, IrError> {
        let result = result
            .map(|(ty, name)| self.prepare_type(ty).map(|ty| (ty, name)))
            .transpose()?;
        self.block(block)?;
        let position = self.block(block)?.instructions.len();
        self.insert_instruction_at(block, position, opcode, result, operand_count)
    }

    /// Insert immediately before an existing instruction, including a block
    /// terminator. The new result and operand handles stay stable as other
    /// instructions are inserted or erased.
    pub fn insert_instruction_before(
        &mut self,
        anchor: InstructionId,
        opcode: Opcode,
        result: Option<(TypeRef, Option<super::ValueName>)>,
        operand_count: usize,
    ) -> Result<InstructionId, IrError> {
        let result = result
            .map(|(ty, name)| self.prepare_type(ty).map(|ty| (ty, name)))
            .transpose()?;
        let block = self.instruction(anchor)?.parent;
        let position = self
            .block(block)?
            .instructions
            .iter()
            .position(|&id| id == anchor)
            .ok_or(IrError::BrokenLink)?;
        self.insert_instruction_at(block, position, opcode, result, operand_count)
    }

    /// Move an existing instruction without changing its result or operand
    /// handles. Movement stays within a function. The caller is responsible
    /// for restoring SSA dominance and terminator/PHI placement before verify.
    /// Debug records remain at their existing positions.
    pub fn move_instruction_before(
        &mut self,
        instruction: InstructionId,
        anchor: InstructionId,
    ) -> Result<(), IrError> {
        let target = self.instruction(anchor)?.parent;
        self.move_instruction_at(instruction, target, Some(anchor))
    }

    pub fn move_instruction_to_end(
        &mut self,
        instruction: InstructionId,
        target: BlockId,
    ) -> Result<(), IrError> {
        self.move_instruction_at(instruction, target, None)
    }

    fn move_instruction_at(
        &mut self,
        instruction: InstructionId,
        target: BlockId,
        anchor: Option<InstructionId>,
    ) -> Result<(), IrError> {
        let source = self.instruction(instruction)?.parent;
        if self.block(source)?.parent != self.block(target)?.parent {
            return Err(IrError::CrossFunction);
        }
        let source_index = self
            .block(source)?
            .instructions
            .iter()
            .position(|&id| id == instruction)
            .ok_or(IrError::BrokenLink)?;
        let source_item = self
            .block(source)?
            .items
            .iter()
            .position(|&item| item == BlockItem::Instruction(instruction))
            .ok_or(IrError::BrokenLink)?;
        if let Some(anchor) = anchor {
            if !self.block(target)?.instructions.contains(&anchor)
                || !self
                    .block(target)?
                    .items
                    .contains(&BlockItem::Instruction(anchor))
            {
                return Err(IrError::BrokenLink);
            }
            if instruction == anchor {
                return Ok(());
            }
        }
        self.discard_use_list_orders();
        self.blocks[source.slot()]
            .as_mut()
            .unwrap()
            .instructions
            .remove(source_index);
        self.blocks[source.slot()]
            .as_mut()
            .unwrap()
            .items
            .remove(source_item);
        let block = self.blocks[target.slot()].as_mut().unwrap();
        let index = anchor.map_or(block.instructions.len(), |anchor| {
            block
                .instructions
                .iter()
                .position(|&id| id == anchor)
                .unwrap()
        });
        let item = anchor.map_or(block.items.len(), |anchor| {
            block
                .items
                .iter()
                .position(|&item| item == BlockItem::Instruction(anchor))
                .unwrap()
        });
        block.instructions.insert(index, instruction);
        block
            .items
            .insert(item, BlockItem::Instruction(instruction));
        self.instructions[instruction.slot()]
            .as_mut()
            .unwrap()
            .parent = target;
        Ok(())
    }

    /// Split after a call, moving the suffix and repairing successor PHIs
    /// through the same checked edit as a split before the next instruction.
    pub fn split_after(
        &mut self,
        call: InstructionId,
        name: Option<super::ValueName>,
    ) -> Result<BlockId, IrError> {
        let block = self.instruction(call)?.parent;
        let instructions = self.block(block)?.instructions();
        let index = instructions
            .iter()
            .position(|&id| id == call)
            .ok_or(IrError::BrokenLink)?;
        let next = *instructions
            .get(index + 1)
            .ok_or(IrError::InvalidBlockSplit)?;
        self.split_block_before(next, name)
    }

    /// Split a terminated block before an instruction, inserting a
    /// branch and a new block immediately after the original.
    /// The suffix (including debug records and the terminator) retains its
    /// handles. Every successor PHI edge from the original block is redirected
    /// to the new block, including repeated edges and self-loop backedges.
    /// Splitting before a PHI/exception pad or within a musttail return
    /// sequence is rejected.
    pub fn split_block_before(
        &mut self,
        anchor: InstructionId,
        name: Option<super::ValueName>,
    ) -> Result<BlockId, IrError> {
        let instruction = self.instruction(anchor)?;
        if matches!(
            instruction.opcode,
            Opcode::Phi
                | Opcode::LandingPad
                | Opcode::CatchPad
                | Opcode::CleanupPad
                | Opcode::CatchSwitch
        ) {
            return Err(IrError::InvalidBlockSplit);
        }
        let source = instruction.parent;
        let block = self.block(source)?;
        let function = block.parent;
        let source_value = block.value;
        let index = block
            .instructions
            .iter()
            .position(|&id| id == anchor)
            .ok_or(IrError::BrokenLink)?;
        let item_index = block
            .items
            .iter()
            .position(|&item| item == BlockItem::Instruction(anchor))
            .ok_or(IrError::BrokenLink)?;
        let block_index = self
            .function(function)?
            .blocks
            .iter()
            .position(|&id| id == source)
            .ok_or(IrError::BrokenLink)?;
        let item_instructions: Vec<_> = block
            .items
            .iter()
            .filter_map(|item| match *item {
                BlockItem::Instruction(id) => Some(id),
                _ => None,
            })
            .collect();
        if item_instructions != block.instructions {
            return Err(IrError::BrokenLink);
        }
        for (position, &id) in block.instructions.iter().enumerate() {
            let instruction = self.instruction(id)?;
            if instruction.parent != source {
                return Err(IrError::BrokenLink);
            }
            if position < index
                && instruction
                    .call_properties()
                    .is_some_and(|properties| properties.tail_kind == TailCallKind::MustTail)
            {
                return Err(IrError::InvalidBlockSplit);
            }
            if instruction.opcode.is_terminator() != (position + 1 == block.instructions.len()) {
                return Err(IrError::InvalidBlockSplit);
            }
        }
        for item in &block.items {
            if let BlockItem::DebugRecord(id) = *item
                && self.debug_record(id)?.parent != source
            {
                return Err(IrError::BrokenLink);
            }
        }
        let mut phi_labels = Vec::new();
        let mut seen = HashSet::default();
        for successor in self.successors(source)? {
            if !seen.insert(successor) {
                continue;
            }
            for &id in self.block(successor)?.instructions() {
                let phi = self.instruction(id)?;
                if phi.opcode != Opcode::Phi {
                    break;
                }
                for &slot in phi.operands().iter().skip(1).step_by(2) {
                    if self.operand(slot)?.value == Some(source_value) {
                        self.check_operand_assignment(slot, source_value)?;
                        phi_labels.push(slot);
                    }
                }
            }
        }
        let target = self.append_block(function, name)?;
        self.functions[function.slot()]
            .as_mut()
            .unwrap()
            .blocks
            .pop();
        self.functions[function.slot()]
            .as_mut()
            .unwrap()
            .blocks
            .insert(block_index + 1, target);
        let instructions = self.blocks[source.slot()]
            .as_mut()
            .unwrap()
            .instructions
            .split_off(index);
        let items = self.blocks[source.slot()]
            .as_mut()
            .unwrap()
            .items
            .split_off(item_index);
        for &id in &instructions {
            self.instructions[id.slot()].as_mut().unwrap().parent = target;
        }
        for item in &items {
            if let BlockItem::DebugRecord(id) = *item {
                self.debug_records[id.slot()].as_mut().unwrap().parent = target;
            }
        }
        self.blocks[target.slot()].as_mut().unwrap().instructions = instructions;
        self.blocks[target.slot()].as_mut().unwrap().items = items;
        let branch = self.append_instruction(source, Opcode::Br, None, 1)?;
        let target_value = self.block(target)?.value;
        self.set_operand(self.instruction(branch)?.operands()[0], target_value)?;
        for slot in phi_labels {
            self.set_operand(slot, target_value)?;
        }
        Ok(target)
    }

    /// The arguments, blocks and instruction results of a function.
    pub(crate) fn local_values(&self, function: FunctionId) -> Result<Vec<ValueId>, IrError> {
        let function = self.function(function)?;
        let mut values = function.arguments.clone();
        for &block in function.blocks() {
            let block = self.block(block)?;
            values.push(block.value);
            for &id in block.instructions() {
                values.extend(self.instruction(id)?.result);
            }
        }
        Ok(values)
    }

    /// Split one successor occurrence, inserting a branch block after source
    /// and repairing one matching incoming label in every destination PHI.
    /// Successor indices follow successors(), including parallel edges. The
    /// source CFG and destination PHIs must be complete. Branch/switch edges
    /// and the normal/default edge of invoke/callbr are supported; indirect
    /// destinations and unwind edges require specialized transformations.
    pub fn split_edge(
        &mut self,
        source: BlockId,
        successor_index: usize,
        name: Option<super::ValueName>,
    ) -> Result<BlockId, IrError> {
        let block = self.block(source)?;
        let function = block.parent;
        let source_value = block.value;
        let terminator = *block.instructions.last().ok_or(IrError::InvalidEdgeSplit)?;
        for (index, &id) in block.instructions.iter().enumerate() {
            let instruction = self.instruction(id)?;
            if instruction.parent != source
                || instruction.opcode.is_terminator() != (index + 1 == block.instructions.len())
            {
                return Err(IrError::InvalidEdgeSplit);
            }
        }
        let instruction = self.instruction(terminator)?;
        let edge = match self.instruction_form(terminator)? {
            InstructionForm::Branch if successor_index == 0 => instruction.operands()[0],
            InstructionForm::ConditionalBranch if successor_index < 2 => {
                instruction.operands()[successor_index + 1]
            }
            InstructionForm::Switch => *instruction
                .operands()
                .iter()
                .skip(1)
                .step_by(2)
                .nth(successor_index)
                .ok_or(IrError::InvalidEdgeSplit)?,
            InstructionForm::Invoke | InstructionForm::CallBr if successor_index == 0 => {
                *instruction
                    .call_destinations()
                    .and_then(|slots| slots.first())
                    .ok_or(IrError::InvalidEdgeSplit)?
            }
            _ => return Err(IrError::InvalidEdgeSplit),
        };
        let successors = self.successors(source)?;
        let target = *successors
            .get(successor_index)
            .ok_or(IrError::InvalidEdgeSplit)?;
        let occurrence = successors[..successor_index]
            .iter()
            .filter(|&&block| block == target)
            .count();
        let multiplicity = successors.iter().filter(|&&block| block == target).count();
        let target_value = self.block(target)?.value;
        let first = self.instruction(self.first_non_phi(target)?)?;
        if matches!(
            first.opcode,
            Opcode::LandingPad | Opcode::CatchPad | Opcode::CleanupPad | Opcode::CatchSwitch
        ) {
            return Err(IrError::InvalidEdgeSplit);
        }
        if let Some(candidate) = name
            .as_ref()
            .filter(|name| name.as_bytes().is_some_and(|bytes| !bytes.is_empty()))
        {
            for value in self.local_values(function)? {
                if self.names.get(&value) == Some(candidate) {
                    return Err(IrError::DuplicateName);
                }
            }
        }
        let position = self
            .function(function)?
            .blocks
            .iter()
            .position(|&block| block == source)
            .ok_or(IrError::BrokenLink)?;
        let debug: Vec<_> = instruction
            .metadata()
            .iter()
            .filter(|attachment| attachment.kind == MD_DBG)
            .cloned()
            .collect();
        let mut phi_labels = Vec::new();
        for &id in self.block(target)?.instructions() {
            let phi = self.instruction(id)?;
            if phi.opcode != Opcode::Phi {
                break;
            }
            self.instruction_form(id)?;
            let mut labels = Vec::new();
            let mut common = None;
            for pair in phi.operands().chunks_exact(2) {
                if self.operand(pair[1])?.value == Some(source_value) {
                    let value = self.operand(pair[0])?.value.ok_or(IrError::BrokenLink)?;
                    if let Some(previous) = common
                        && !self.same_value(previous, value)?
                    {
                        return Err(IrError::InvalidPhi);
                    }
                    common = Some(value);
                    self.check_operand_assignment(pair[1], source_value)?;
                    labels.push(pair[1]);
                }
            }
            if labels.len() != multiplicity {
                return Err(IrError::InvalidPhi);
            }
            phi_labels.push(labels[occurrence]);
        }
        let split = self.append_block(function, name)?;
        self.functions[function.slot()]
            .as_mut()
            .unwrap()
            .blocks
            .pop();
        self.functions[function.slot()]
            .as_mut()
            .unwrap()
            .blocks
            .insert(position + 1, split);
        let branch = self.append_instruction(split, Opcode::Br, None, 1)?;
        self.set_operand(self.instruction(branch)?.operands()[0], target_value)?;
        for attachment in debug {
            self.attach_instruction_metadata(branch, attachment.kind, attachment.node)?;
        }
        let split_value = self.block(split)?.value;
        let assignments: Vec<_> = std::iter::once(edge)
            .chain(phi_labels)
            .map(|slot| (slot, split_value))
            .collect();
        self.set_operands(&assignments)?;
        Ok(split)
    }

    fn insert_instruction_at(
        &mut self,
        block: BlockId,
        position: usize,
        opcode: Opcode,
        result: Option<(TypeRef, Option<super::ValueName>)>,
        operand_count: usize,
    ) -> Result<InstructionId, IrError> {
        let result = result
            .map(|(ty, name)| self.prepare_type(ty).map(|ty| (ty, name)))
            .transpose()?;
        // `prepare_type` checked the type's structure.
        if let Some((ty, _)) = &result {
            self.check_instruction_result_type(&opcode, &self.types[*ty])?;
        }
        InstructionForm::for_signature(
            &self.types,
            &opcode,
            result.as_ref().map(|(ty, _)| &self.types[*ty]),
            operand_count,
        )?;
        let id = InstructionId::new(self.id, self.instructions.len());
        let result = result.map(|(ty, name)| self.add_value(ty, name, ValueKind::Instruction(id)));
        let operands = (0..operand_count)
            .map(|index| {
                let operand = OperandId::new(self.id, self.operands.len());
                self.operands.push(Some(Operand {
                    owner: OperandOwner::Instruction(id),
                    index,
                    value: None,
                }));
                operand
            })
            .collect::<SmallVec<[_; 4]>>();
        let operands = self.payloads.store_operands(operands);
        let data = Self::default_instruction_data(&opcode);
        let data = self.payloads.store(data);
        self.instructions.push(Some(Instruction {
            opcode,
            parent: block,
            operands,
            result,
            data,
            metadata: MetadataRange::default(),
        }));
        let block = self.blocks[block.slot()].as_mut().unwrap();
        block.instructions.insert(position, id);
        let item_position = block
            .instructions
            .get(position + 1)
            .and_then(|next| {
                block
                    .items
                    .iter()
                    .position(|item| *item == BlockItem::Instruction(*next))
            })
            .unwrap_or(block.items.len());
        block
            .items
            .insert(item_position, BlockItem::Instruction(id));
        Ok(id)
    }

    fn default_instruction_data(opcode: &Opcode) -> InstructionData {
        match opcode {
            Opcode::Add
            | Opcode::Sub
            | Opcode::Mul
            | Opcode::Shl
            | Opcode::UDiv
            | Opcode::SDiv
            | Opcode::LShr
            | Opcode::AShr
            | Opcode::Or => InstructionData::IntegerArithmetic(IntegerFlags::default()),
            Opcode::Trunc
            | Opcode::ZExt
            | Opcode::SExt
            | Opcode::FPTrunc
            | Opcode::FPExt
            | Opcode::FPToUI
            | Opcode::FPToSI
            | Opcode::UIToFP
            | Opcode::SIToFP
            | Opcode::IntToPtr
            | Opcode::PtrToInt
            | Opcode::PtrToAddr
            | Opcode::BitCast
            | Opcode::AddrSpaceCast => InstructionData::Cast(CastProperties::default()),
            Opcode::Select => InstructionData::Select(FastMathFlags::default()),
            Opcode::Phi => InstructionData::Phi(FastMathFlags::default()),
            Opcode::ICmp => InstructionData::IntegerCompare(None),
            Opcode::FCmp => InstructionData::FloatingCompare(None),
            Opcode::FNeg
            | Opcode::FAdd
            | Opcode::FSub
            | Opcode::FMul
            | Opcode::FDiv
            | Opcode::FRem => InstructionData::FloatingArithmetic(FastMathFlags::default()),
            Opcode::GetElementPtr => InstructionData::GetElementPtr(None),
            Opcode::ExtractValue | Opcode::InsertValue => InstructionData::AggregateIndices(None),
            Opcode::Alloca => InstructionData::Alloca(None),
            Opcode::Load | Opcode::Store => InstructionData::Memory(MemoryProperties::default()),
            Opcode::Fence => InstructionData::Fence(None),
            Opcode::CmpXchg => InstructionData::CmpXchg(None),
            Opcode::AtomicRmw => InstructionData::AtomicRmw(None),
            Opcode::LandingPad => InstructionData::LandingPad(None),
            Opcode::CatchSwitch => InstructionData::CatchSwitch(None),
            Opcode::Call | Opcode::Invoke | Opcode::CallBr => InstructionData::Call(None),
            _ => InstructionData::Plain,
        }
    }

    /// Successor edges in terminator operand order. Duplicate targets remain
    /// duplicate edges, which matters for phi incoming multiplicity.
    pub fn successors(&self, block: BlockId) -> Result<Vec<BlockId>, IrError> {
        let mut targets = Vec::new();
        self.each_successor(block, |target| targets.push(target))?;
        Ok(targets)
    }

    /// The targets of [`Module::successors`], given to `visit` one by one instead of collected.
    /// On an error, `visit` may have seen some of them.
    pub(crate) fn each_successor(
        &self,
        block: BlockId,
        mut visit: impl FnMut(BlockId),
    ) -> Result<(), IrError> {
        let block = self.block(block)?;
        let terminator = *block.instructions.last().ok_or(IrError::BrokenLink)?;
        let instruction = self.instruction(terminator)?;
        // The common terminators by their opcode and operand count, without classifying the
        // instruction's whole form (as `instruction_form` would, the same way).
        let quick: Option<&[usize]> = match (
            instruction.opcode,
            instruction.operands().len(),
            instruction.result,
        ) {
            (Opcode::Br, 1, None) => Some(&[0]),
            (Opcode::Br, 3, None) => Some(&[1, 2]),
            (Opcode::Ret, 0 | 1, None) | (Opcode::Unreachable, 0, None) => Some(&[]),
            _ => None,
        };
        let indices: &[usize] = match quick {
            Some(indices) => indices,
            None => match self.instruction_form(terminator)? {
                InstructionForm::Branch => &[0],
                InstructionForm::ConditionalBranch => &[1, 2],
                InstructionForm::Switch => {
                    for slot in instruction
                        .switch_operands()
                        .ok_or(IrError::InvalidSwitch)?
                        .destinations()
                    {
                        let operand = self.operand(slot)?;
                        let value = self.value(operand.value.ok_or(IrError::BrokenLink)?)?;
                        let ValueKind::Block(target) = value.kind else {
                            return Err(IrError::TypeMismatch);
                        };
                        if self.block(target)?.parent != block.parent {
                            return Err(IrError::CrossFunction);
                        }
                        visit(target);
                    }
                    return Ok(());
                }
                InstructionForm::IndirectBranch
                | InstructionForm::Invoke
                | InstructionForm::CallBr
                | InstructionForm::CatchSwitch
                | InstructionForm::CatchRet
                | InstructionForm::CleanupRet => {
                    let operands = if matches!(
                        instruction.opcode,
                        Opcode::IndirectBr
                            | Opcode::CatchSwitch
                            | Opcode::CatchRet
                            | Opcode::CleanupRet
                    ) {
                        &instruction.operands()[1..]
                    } else {
                        instruction
                            .call_destinations()
                            .ok_or(IrError::InvalidCall)?
                    };
                    for &slot in operands {
                        let operand = self.operand(slot)?;
                        let value = self.value(operand.value.ok_or(IrError::BrokenLink)?)?;
                        let ValueKind::Block(target) = value.kind else {
                            return Err(IrError::TypeMismatch);
                        };
                        if self.block(target)?.parent != block.parent {
                            return Err(IrError::CrossFunction);
                        }
                        visit(target);
                    }
                    return Ok(());
                }
                InstructionForm::ReturnVoid
                | InstructionForm::ReturnValue
                | InstructionForm::Unreachable => &[],
                InstructionForm::Resume => &[],
                _ => return Err(IrError::BrokenLink),
            },
        };
        for &index in indices {
            let operand = self.operand(instruction.operands()[index])?;
            let value = self.value(operand.value.ok_or(IrError::BrokenLink)?)?;
            let ValueKind::Block(target) = value.kind else {
                return Err(IrError::TypeMismatch);
            };
            if self.block(target)?.parent != block.parent {
                return Err(IrError::CrossFunction);
            }
            visit(target);
        }
        Ok(())
    }

    /// Predecessor edges in function block order, preserving repeated edges.
    pub fn predecessors(&self, block: BlockId) -> Result<Vec<BlockId>, IrError> {
        let function = self.block(block)?.parent;
        let mut predecessors = Vec::new();
        for &candidate in self.function(function)?.blocks() {
            for target in self.successors(candidate)? {
                if target == block {
                    predecessors.push(candidate);
                }
            }
        }
        Ok(predecessors)
    }

    /// Dominators of reachable blocks in a function. A declaration has no
    /// entry block and returns `None`.
    pub fn dominator_tree(
        &self,
        function: FunctionId,
    ) -> Result<Option<DominatorTree<BlockId>>, IrError> {
        Ok(self.control_flow_graph(function)?.dominator_tree().cloned())
    }

    fn first_non_phi(&self, block: BlockId) -> Result<InstructionId, IrError> {
        self.block(block)?
            .instructions()
            .iter()
            .copied()
            .find(|&id| {
                self.instruction(id)
                    .is_ok_and(|instruction| instruction.opcode != Opcode::Phi)
            })
            .ok_or(IrError::InvalidException)
    }

    fn verify_exception_pads(&self, function: FunctionId) -> Result<(), IrError> {
        let owner = self.function(function)?;
        let mut exception_type = None;
        for &block in owner.blocks() {
            let instructions = self.block(block)?.instructions();
            for (index, &id) in instructions.iter().enumerate() {
                let instruction = self.instruction(id)?;
                let is_pad = matches!(
                    instruction.opcode,
                    Opcode::LandingPad
                        | Opcode::CatchSwitch
                        | Opcode::CatchPad
                        | Opcode::CleanupPad
                );
                if is_pad
                    || matches!(
                        instruction.opcode,
                        Opcode::Resume | Opcode::CatchRet | Opcode::CleanupRet
                    )
                {
                    if !owner
                        .data()
                        .iter()
                        .any(|data| data.kind == FunctionDataKind::Personality)
                    {
                        return Err(IrError::InvalidException);
                    }
                    if is_pad
                        && instructions[..index].iter().any(|&previous| {
                            self.instruction(previous)
                                .is_ok_and(|previous| previous.opcode != Opcode::Phi)
                        })
                    {
                        return Err(IrError::InvalidException);
                    }
                }
                if matches!(
                    instruction.opcode,
                    Opcode::CatchSwitch | Opcode::CatchPad | Opcode::CleanupPad
                ) {
                    if instruction.opcode == Opcode::CatchSwitch {
                        for &slot in instruction
                            .catch_switch_handlers()
                            .ok_or(IrError::InvalidException)?
                        {
                            let target = self.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                            let ValueKind::Block(block) = self.value(target)?.kind else {
                                return Err(IrError::InvalidException);
                            };
                            let pad = self.instruction(self.first_non_phi(block)?)?;
                            if pad.opcode != Opcode::CatchPad
                                || self.operand(pad.operands()[0])?.value != instruction.result
                            {
                                return Err(IrError::InvalidException);
                            }
                        }
                        if !instruction
                            .catch_switch_properties()
                            .ok_or(IrError::InvalidException)?
                            .unwind_to_caller
                        {
                            let target = self
                                .operand(
                                    *instruction
                                        .operands()
                                        .last()
                                        .ok_or(IrError::InvalidException)?,
                                )?
                                .value
                                .ok_or(IrError::BrokenLink)?;
                            let ValueKind::Block(block) = self.value(target)?.kind else {
                                return Err(IrError::InvalidException);
                            };
                            if !matches!(
                                self.instruction(self.first_non_phi(block)?)?.opcode,
                                Opcode::CatchSwitch | Opcode::CleanupPad
                            ) {
                                return Err(IrError::InvalidException);
                            }
                        }
                    }
                    let mut seen = HashSet::default();
                    let mut current = id;
                    loop {
                        if !seen.insert(current) {
                            return Err(IrError::InvalidException);
                        }
                        let parent = self
                            .operand(self.instruction(current)?.operands()[0])?
                            .value
                            .ok_or(IrError::BrokenLink)?;
                        if let ValueKind::Instruction(parent) = self.value(parent)?.kind {
                            current = parent;
                        } else {
                            break;
                        }
                    }
                }
                let ty = match instruction.opcode {
                    Opcode::LandingPad => {
                        self.value_type(instruction.result.ok_or(IrError::InvalidException)?)?
                    }
                    Opcode::Resume => self.value_type(
                        self.operand(instruction.operands()[0])?
                            .value
                            .ok_or(IrError::BrokenLink)?,
                    )?,
                    _ => continue,
                };
                if exception_type.is_some_and(|existing| existing != ty) {
                    return Err(IrError::TypeMismatch);
                }
                exception_type = Some(ty);
            }
        }
        Ok(())
    }

    fn verify_dominance(&self, cfg: &ControlFlowGraph<'_>) -> Result<(), IrError> {
        let dominance = cfg.dominance_info()?;
        for &block in cfg.blocks() {
            for &user in self.block(block)?.instructions() {
                let instruction = self.instruction(user)?;
                for (index, &slot) in instruction.operands().iter().enumerate() {
                    if instruction.opcode == Opcode::Phi && index % 2 == 1 {
                        continue;
                    }
                    let value = self.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                    if !dominance.value_dominates_use(value, slot)? {
                        return Err(IrError::NonDominatingUse);
                    }
                }
            }
        }
        Ok(())
    }

    pub fn set_integer_flags(
        &mut self,
        id: InstructionId,
        flags: IntegerFlags,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        if !matches!(
            instruction.opcode,
            Opcode::Add
                | Opcode::Sub
                | Opcode::Mul
                | Opcode::Shl
                | Opcode::UDiv
                | Opcode::SDiv
                | Opcode::LShr
                | Opcode::AShr
                | Opcode::Or
        ) || !valid_integer_flags(&instruction.opcode, flags)
        {
            return Err(IrError::InvalidFlags);
        }
        self.set_instruction_data(id, InstructionData::IntegerArithmetic(flags))?;
        Ok(())
    }

    pub fn set_cast_flags(&mut self, id: InstructionId, flags: CastFlags) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        if self.instruction_form(id)? != InstructionForm::Cast
            || !valid_cast_flags(&instruction.opcode, flags)
        {
            return Err(IrError::InvalidFlags);
        }
        let mut properties = instruction.cast_properties().ok_or(IrError::InvalidFlags)?;
        properties.flags = flags;
        self.set_instruction_data(id, InstructionData::Cast(properties))?;
        Ok(())
    }

    pub fn set_icmp_predicate(
        &mut self,
        id: InstructionId,
        predicate: IcmpPredicate,
    ) -> Result<(), IrError> {
        if self.instruction(id)?.opcode != Opcode::ICmp {
            return Err(IrError::InvalidPredicate);
        }
        let samesign = self
            .instruction(id)?
            .icmp_properties()
            .is_some_and(|properties| properties.samesign);
        self.set_instruction_data(
            id,
            InstructionData::IntegerCompare(Some(IcmpProperties {
                predicate,
                samesign,
            })),
        )?;
        Ok(())
    }

    pub fn set_icmp_properties(
        &mut self,
        id: InstructionId,
        properties: IcmpProperties,
    ) -> Result<(), IrError> {
        if self.instruction(id)?.opcode != Opcode::ICmp {
            return Err(IrError::InvalidPredicate);
        }
        self.set_instruction_data(id, InstructionData::IntegerCompare(Some(properties)))?;
        Ok(())
    }

    pub fn set_fast_math_flags(
        &mut self,
        id: InstructionId,
        flags: FastMathFlags,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        let data = match instruction.opcode {
            Opcode::FCmp => {
                let mut properties = instruction
                    .fcmp_properties()
                    .ok_or(IrError::InvalidPredicate)?;
                properties.flags = flags;
                InstructionData::FloatingCompare(Some(properties))
            }
            Opcode::FNeg
            | Opcode::FAdd
            | Opcode::FSub
            | Opcode::FMul
            | Opcode::FDiv
            | Opcode::FRem => InstructionData::FloatingArithmetic(flags),
            Opcode::Select
                if flags == FastMathFlags::default()
                    || instruction.result.is_some_and(|result| {
                        self.value(result).is_ok_and(|value| {
                            supports_fast_math_type(&self.types, &self.types[value.ty])
                        })
                    }) =>
            {
                InstructionData::Select(flags)
            }
            Opcode::Phi
                if flags == FastMathFlags::default()
                    || instruction.result.is_some_and(|result| {
                        self.value(result).is_ok_and(|value| {
                            supports_fast_math_type(&self.types, &self.types[value.ty])
                        })
                    }) =>
            {
                InstructionData::Phi(flags)
            }
            _ if instruction.cast_properties().is_some()
                && valid_cast_fast_math(&instruction.opcode, flags) =>
            {
                let mut properties = instruction.cast_properties().ok_or(IrError::InvalidFlags)?;
                properties.fast_math = flags;
                InstructionData::Cast(properties)
            }
            Opcode::Call | Opcode::Invoke | Opcode::CallBr => {
                let mut properties = instruction
                    .call_properties()
                    .ok_or(IrError::InvalidCall)?
                    .clone();
                if flags != FastMathFlags::default()
                    && !supports_fast_math_type(&self.types, &self.types[properties.return_type])
                {
                    return Err(IrError::InvalidFlags);
                }
                properties.fast_math = flags;
                InstructionData::Call(Some(properties))
            }
            _ => return Err(IrError::InvalidFlags),
        };
        self.set_instruction_data(id, data)?;
        Ok(())
    }

    pub fn set_fcmp_properties(
        &mut self,
        id: InstructionId,
        properties: FcmpProperties,
    ) -> Result<(), IrError> {
        if self.instruction(id)?.opcode != Opcode::FCmp {
            return Err(IrError::InvalidPredicate);
        }
        self.set_instruction_data(id, InstructionData::FloatingCompare(Some(properties)))?;
        Ok(())
    }

    pub fn set_fcmp_predicate(
        &mut self,
        id: InstructionId,
        predicate: FcmpPredicate,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        if instruction.opcode != Opcode::FCmp {
            return Err(IrError::InvalidPredicate);
        }
        let flags = instruction
            .fcmp_properties()
            .map(|properties| properties.flags)
            .unwrap_or_default();
        self.set_fcmp_properties(id, FcmpProperties { predicate, flags })
    }

    /// Complement a comparison's predicate. Existing users keep the same result
    /// handle and observe the complemented condition. Other properties survive.
    pub fn invert_comparison(&mut self, id: InstructionId) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        let data = match instruction.opcode {
            Opcode::ICmp => {
                let mut properties = instruction
                    .icmp_properties()
                    .ok_or(IrError::InvalidPredicate)?;
                properties.predicate = properties.predicate.inverse();
                InstructionData::IntegerCompare(Some(properties))
            }
            Opcode::FCmp => {
                let mut properties = instruction
                    .fcmp_properties()
                    .ok_or(IrError::InvalidPredicate)?;
                properties.predicate = properties.predicate.inverse();
                InstructionData::FloatingCompare(Some(properties))
            }
            _ => return Err(IrError::InvalidPredicate),
        };
        self.set_instruction_data(id, data)?;
        Ok(())
    }

    /// Exchange comparison inputs and swap its predicate to preserve the
    /// condition. Result/operand handles, flags, and metadata remain stable.
    pub fn swap_comparison_operands(&mut self, id: InstructionId) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        let data = match instruction.opcode {
            Opcode::ICmp => {
                let mut properties = instruction
                    .icmp_properties()
                    .ok_or(IrError::InvalidPredicate)?;
                properties.predicate = properties.predicate.swapped();
                InstructionData::IntegerCompare(Some(properties))
            }
            Opcode::FCmp => {
                let mut properties = instruction
                    .fcmp_properties()
                    .ok_or(IrError::InvalidPredicate)?;
                properties.predicate = properties.predicate.swapped();
                InstructionData::FloatingCompare(Some(properties))
            }
            _ => return Err(IrError::InvalidPredicate),
        };
        let slots = [instruction.operands()[0], instruction.operands()[1]];
        let left = self.operand(slots[0])?.value.ok_or(IrError::BrokenLink)?;
        let right = self.operand(slots[1])?.value.ok_or(IrError::BrokenLink)?;
        self.set_operands(&[(slots[0], right), (slots[1], left)])?;
        self.set_instruction_data(id, data)?;
        Ok(())
    }

    /// Replace GEP properties after checking the existing complete operand
    /// path. Unfilled slots remain supported during staged construction.
    pub fn set_gep_properties(
        &mut self,
        id: InstructionId,
        properties: GepProperties,
    ) -> Result<(), IrError> {
        let mut properties = properties;
        properties.source_element_type = self.prepare_type(properties.source_element_type)?;
        self.types[properties.source_element_type]
            .validate(&self.types)
            .map_err(|_| IrError::InvalidType)?;
        let instruction = self.instruction(id)?;
        if instruction.opcode != Opcode::GetElementPtr || properties.inrange.is_some() {
            return Err(IrError::InvalidGep);
        }
        let values = instruction
            .operands()
            .iter()
            .map(|&slot| self.operand(slot).map(|operand| operand.value))
            .collect::<Result<Option<Vec<_>>, _>>()?;
        if let Some(values) = values {
            self.verify_gep_source_type(&self.types[properties.source_element_type])?;
            self.check_gep_path_values(&properties, &values[1..])?;
        }
        if !self.defer_instruction_metadata_contracts
            && let Some(result) = instruction.result
        {
            self.check_inalloca_users(
                result,
                StorageContractView {
                    gep: Some((id, &properties)),
                    ..StorageContractView::default()
                },
            )?;
        }
        self.set_instruction_data(id, InstructionData::GetElementPtr(Some(properties)))?;
        Ok(())
    }

    /// Change a GEP's properties and all inputs against their final state.
    /// Failure restores the old properties, links, reverse-use ordering, and
    /// use-list directives. The result and operand handles remain stable.
    /// As with set_operands, the caller repairs SSA dominance before verify.
    pub fn set_gep_properties_and_operands(
        &mut self,
        id: InstructionId,
        properties: GepProperties,
        values: &[ValueId],
    ) -> Result<(), IrError> {
        let mut properties = properties;
        properties.source_element_type = self.prepare_type(properties.source_element_type)?;
        let instruction = self.instruction(id)?;
        if instruction.opcode != Opcode::GetElementPtr || properties.inrange.is_some() {
            return Err(IrError::InvalidGep);
        }
        if instruction.operands().len() != values.len() {
            return Err(IrError::InvalidOperandCount);
        }
        self.verify_gep_source_type(&self.types[properties.source_element_type])?;
        let assignments: Vec<_> = instruction
            .operands()
            .iter()
            .copied()
            .zip(values.iter().copied())
            .collect();
        let old_data = self.instruction(id)?.data();
        self.set_instruction_data(id, InstructionData::GetElementPtr(Some(properties)))?;
        if let Err(error) = self.set_operands(&assignments) {
            self.set_instruction_data(id, old_data)?;
            return Err(error);
        }
        Ok(())
    }

    /// Set the constant path into an aggregate. The path is stored as
    /// instruction data; aggregate and inserted values remain operand links.
    pub fn set_aggregate_indices(
        &mut self,
        id: InstructionId,
        indices: Vec<u64>,
    ) -> Result<(), IrError> {
        if indices.is_empty() {
            return Err(IrError::InvalidAggregateIndex);
        }
        let instruction = self.instruction(id)?;
        let form = self.instruction_form(id)?;
        if !matches!(
            form,
            InstructionForm::ExtractValue | InstructionForm::InsertValue
        ) {
            return Err(IrError::UnsupportedOpcode);
        }
        let result = instruction.result.ok_or(IrError::TypeMismatch)?;
        let result_type = self.value_type(result)?;
        let aggregate_type = if form == InstructionForm::InsertValue {
            result_type
        } else if let Some(aggregate) = self.operand(instruction.operands()[0])?.value {
            self.value_type(aggregate)?
        } else {
            self.set_instruction_data(id, InstructionData::AggregateIndices(Some(indices)))?;
            return Ok(());
        };
        let member = self.aggregate_member_type(aggregate_type, &indices)?;
        if form == InstructionForm::ExtractValue && self.types[member] != *result_type {
            return Err(IrError::TypeMismatch);
        }
        if form == InstructionForm::InsertValue
            && let Some(inserted) = self.operand(instruction.operands()[1])?.value
            && self.value(inserted)?.ty != member
        {
            return Err(IrError::TypeMismatch);
        }
        self.set_instruction_data(id, InstructionData::AggregateIndices(Some(indices)))?;
        Ok(())
    }

    pub fn set_alloca_properties(
        &mut self,
        id: InstructionId,
        properties: AllocaProperties,
    ) -> Result<(), IrError> {
        self.storage_seen.inalloca |= properties.inalloca;
        self.storage_seen.swift_error |= properties.swifterror;
        let mut properties = properties;
        properties.allocated_type = self.prepare_type(properties.allocated_type)?;
        self.types[properties.allocated_type]
            .validate(&self.types)
            .map_err(|_| IrError::InvalidType)?;
        Type::Pointer {
            address_space: properties.address_space,
        }
        .validate(&self.types)
        .map_err(|_| IrError::InvalidType)?;
        let instruction = self.instruction(id)?;
        if instruction.opcode != Opcode::Alloca
            || properties
                .alignment
                .is_some_and(|align| !valid_alignment(align))
            || matches!(
                self.types[properties.allocated_type],
                Type::Void | Type::Label | Type::Metadata | Type::Token | Type::Function { .. }
            )
        {
            return Err(IrError::InvalidAlloca);
        }
        let result = instruction.result.ok_or(IrError::TypeMismatch)?;
        if *self.value_type(result)?
            != (Type::Pointer {
                address_space: properties.address_space,
            })
        {
            return Err(IrError::TypeMismatch);
        }
        if let Some(&slot) = instruction.operands().first()
            && let Some(count) = self.operand(slot)?.value
            && !matches!(*self.value_type(count)?, Type::Integer(_))
        {
            return Err(IrError::TypeMismatch);
        }
        if !self.defer_instruction_metadata_contracts {
            let view = StorageContractView {
                alloca: Some((id, &properties)),
                ..StorageContractView::default()
            };
            self.check_swift_error_instruction(id, view, true)?;
            self.check_swift_error_users(result, view)?;
            self.check_inalloca_users(result, view)?;
        }
        self.set_instruction_data(id, InstructionData::Alloca(Some(properties)))?;
        Ok(())
    }

    pub fn set_catch_switch_properties(
        &mut self,
        id: InstructionId,
        properties: CatchSwitchProperties,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        if instruction.opcode != Opcode::CatchSwitch {
            return Err(IrError::UnsupportedOpcode);
        }
        if instruction.operands().len() < if properties.unwind_to_caller { 2 } else { 3 } {
            return Err(IrError::InvalidException);
        }
        self.set_instruction_data(id, InstructionData::CatchSwitch(Some(properties)))?;
        Ok(())
    }

    pub fn set_landing_pad_properties(
        &mut self,
        id: InstructionId,
        properties: LandingPadProperties,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        if instruction.opcode != Opcode::LandingPad {
            return Err(IrError::UnsupportedOpcode);
        }
        if properties.clauses.len() != instruction.operands().len()
            || !properties.cleanup && properties.clauses.is_empty()
        {
            return Err(IrError::InvalidException);
        }
        self.set_instruction_data(id, InstructionData::LandingPad(Some(properties)))?;
        Ok(())
    }

    pub fn set_memory_properties(
        &mut self,
        id: InstructionId,
        properties: MemoryProperties,
    ) -> Result<(), IrError> {
        self.check_memory_properties(self.instruction(id)?, properties)?;
        self.set_instruction_data(id, InstructionData::Memory(properties))?;
        Ok(())
    }

    fn check_atomic_scope_alignment(
        &self,
        scope: Option<SyncScopeId>,
        alignment: Option<u64>,
    ) -> Result<(), IrError> {
        if let Some(scope) = scope {
            self.sync_scope(scope)?;
        }
        if alignment.is_some_and(|align| !valid_alignment(align)) {
            return Err(IrError::InvalidAlignment);
        }
        Ok(())
    }

    fn atomic_element_type<'a>(
        types: &'a TypeTable,
        ty: &'a Type,
        elementwise: bool,
    ) -> Option<&'a Type> {
        if elementwise {
            if let Type::Vector { element, .. } = ty {
                Some(&types[*element])
            } else {
                None
            }
        } else if matches!(ty, Type::Vector { .. }) {
            None
        } else {
            Some(ty)
        }
    }

    /// Validate an atomic access type and return its scalar access size in bits.
    /// Elementwise operations require a vector and check its element type.
    /// Pointer sizes use this module's current data layout and address space.
    pub fn atomic_access_size_bits(
        &self,
        ty: &(impl TypeLike + ?Sized),
        elementwise: bool,
    ) -> Result<u64, IrError> {
        let ty = ty.get_in(&self.types);
        // As `bind_type` would: the type must bind, and aliases are looked through.
        self.bound_shape(ty)?;
        let ty = self.resolve_type(ty).map_err(|_| IrError::InvalidType)?;
        let element = Self::atomic_element_type(&self.types, ty, elementwise)
            .ok_or(IrError::InvalidAtomic)?;
        let element = self
            .resolve_type(element)
            .map_err(|_| IrError::InvalidType)?;
        let bits = match element {
            Type::Integer(bits) | Type::Byte(bits) => u64::from(*bits),
            Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => self
                .data_layout()
                .pointer_size_bits(*address_space)
                .map_err(|_| IrError::InvalidAtomic)?,
            ty => u64::from(float_width(ty).ok_or(IrError::InvalidAtomic)?),
        };
        if bits < 8 || !bits.is_power_of_two() {
            return Err(IrError::InvalidAtomic);
        }
        Ok(bits)
    }

    fn check_memory_properties(
        &self,
        instruction: InstructionRef<'_>,
        properties: MemoryProperties,
    ) -> Result<(), IrError> {
        if !matches!(instruction.opcode, Opcode::Load | Opcode::Store) {
            return Err(IrError::UnsupportedOpcode);
        }
        self.check_atomic_scope_alignment(
            properties.atomic.and_then(|access| access.sync_scope),
            properties.alignment,
        )?;
        if let Some(access) = properties.atomic {
            if !(if instruction.opcode == Opcode::Load {
                access.ordering.valid_load()
            } else {
                access.ordering.valid_store()
            }) {
                return Err(IrError::InvalidAtomic);
            }
            let value = if instruction.opcode == Opcode::Load {
                instruction.result
            } else {
                self.operand(instruction.operands()[0])?.value
            };
            if let Some(value) = value {
                self.atomic_access_size_bits(self.value_type(value)?, access.elementwise)?;
            }
        }
        Ok(())
    }

    pub fn set_fence_properties(
        &mut self,
        id: InstructionId,
        properties: FenceProperties,
    ) -> Result<(), IrError> {
        if self.instruction(id)?.opcode != Opcode::Fence {
            return Err(IrError::UnsupportedOpcode);
        }
        self.check_fence_properties(properties)?;
        self.set_instruction_data(id, InstructionData::Fence(Some(properties)))?;
        Ok(())
    }

    fn check_fence_properties(&self, properties: FenceProperties) -> Result<(), IrError> {
        self.check_atomic_scope_alignment(properties.sync_scope, None)?;
        if !properties.ordering.valid_fence() {
            return Err(IrError::InvalidAtomic);
        }
        Ok(())
    }

    pub fn set_cmpxchg_properties(
        &mut self,
        id: InstructionId,
        properties: CmpXchgProperties,
    ) -> Result<(), IrError> {
        if self.instruction(id)?.opcode != Opcode::CmpXchg {
            return Err(IrError::UnsupportedOpcode);
        }
        self.check_cmpxchg_properties(self.instruction(id)?, properties)?;
        self.set_instruction_data(id, InstructionData::CmpXchg(Some(properties)))?;
        Ok(())
    }

    fn check_cmpxchg_properties(
        &self,
        instruction: InstructionRef<'_>,
        properties: CmpXchgProperties,
    ) -> Result<(), IrError> {
        self.check_atomic_scope_alignment(properties.sync_scope, properties.alignment)?;
        if !properties.success.permits_failure(properties.failure) {
            return Err(IrError::InvalidAtomic);
        }
        let result = self.value(instruction.result.ok_or(IrError::TypeMismatch)?)?;
        let Type::Struct {
            fields,
            packed: false,
        } = &self.types[result.ty]
        else {
            return Err(IrError::TypeMismatch);
        };
        if fields.len() != 2
            || fields[1] != TypeRef::I1
            || !matches!(
                self.types[fields[0]],
                Type::Integer(_) | Type::Pointer { .. } | Type::TypedPointer { .. }
            )
        {
            return Err(IrError::TypeMismatch);
        }
        self.atomic_access_size_bits(&self.types[fields[0]], false)?;
        Ok(())
    }

    pub fn set_atomic_rmw_properties(
        &mut self,
        id: InstructionId,
        properties: AtomicRmwProperties,
    ) -> Result<(), IrError> {
        if self.instruction(id)?.opcode != Opcode::AtomicRmw {
            return Err(IrError::UnsupportedOpcode);
        }
        self.check_atomic_rmw_properties(self.instruction(id)?, properties)?;
        self.set_instruction_data(id, InstructionData::AtomicRmw(Some(properties)))?;
        Ok(())
    }

    fn check_atomic_rmw_properties(
        &self,
        instruction: InstructionRef<'_>,
        properties: AtomicRmwProperties,
    ) -> Result<(), IrError> {
        self.check_atomic_scope_alignment(properties.atomic.sync_scope, properties.alignment)?;
        if !properties.atomic.ordering.valid_rmw() {
            return Err(IrError::InvalidAtomic);
        }
        let ty = self.value_type(instruction.result.ok_or(IrError::TypeMismatch)?)?;
        let element = Self::atomic_element_type(&self.types, ty, properties.atomic.elementwise)
            .ok_or(IrError::InvalidAtomic)?;
        let valid = if properties.operation == AtomicRmwOperation::Xchg {
            matches!(
                element,
                Type::Integer(_) | Type::Pointer { .. } | Type::TypedPointer { .. }
            ) || float_type(&self.types, element)
        } else if properties.operation.is_floating() {
            float_type(&self.types, element)
        } else {
            matches!(element, Type::Integer(_))
        };
        if !valid {
            return Err(IrError::TypeMismatch);
        }
        self.atomic_access_size_bits(ty, properties.atomic.elementwise)?;
        Ok(())
    }

    /// Intern only after type binding and intrinsic upgrades. The parser's
    /// pool can then be dropped, leaving just the calls owning the entries.
    pub(crate) fn share_call_attributes(&mut self) {
        self.payloads.share_call_attributes();
    }

    pub fn set_call_properties(
        &mut self,
        id: InstructionId,
        properties: CallProperties,
    ) -> Result<(), IrError> {
        let properties = self.prepare_call_properties(properties)?;
        let instruction = self.instruction(id)?;
        self.check_call_properties(instruction, &properties)?;
        if !matches!(
            instruction.opcode,
            Opcode::Call | Opcode::Invoke | Opcode::CallBr
        ) {
            return Err(IrError::InvalidCall);
        }
        let result_type = instruction
            .result
            .map(|value| self.value(value).map(|value| &self.types[value.ty]))
            .transpose()?;
        if (properties.return_type == TypeRef::VOID && result_type.is_some())
            || (properties.return_type != TypeRef::VOID
                && result_type != Some(&self.types[properties.return_type]))
        {
            return Err(IrError::TypeMismatch);
        }
        if properties.fast_math != FastMathFlags::default()
            && !supports_fast_math_type(&self.types, &self.types[properties.return_type])
        {
            return Err(IrError::InvalidFlags);
        }
        if let Some(callee) = self.operand(instruction.operands()[0])?.value {
            self.check_call_target(callee, &properties)?;
        }
        for (&slot, expected) in instruction
            .operands()
            .iter()
            .skip(1)
            .zip(properties.input_types())
        {
            if let Some(value) = self.operand(slot)?.value
                && self.value(value)?.ty != *expected
            {
                return Err(IrError::TypeMismatch);
            }
        }
        if !self.defer_instruction_metadata_contracts {
            self.check_swift_error_instruction(
                id,
                StorageContractView {
                    call: Some((id, &properties)),
                    ..StorageContractView::default()
                },
                true,
            )?;
            let view = StorageContractView {
                call: Some((id, &properties)),
                ..StorageContractView::default()
            };
            self.check_inalloca_call(id, view, true)?;
            self.check_preallocated_instruction(id, view)?;
            self.check_intrinsic_instruction(id, view)?;
            if let Some(result) = instruction.result
                && self.is_storage_pointer(result)?
            {
                self.check_inalloca_users(result, view)?;
            }
        }
        self.set_instruction_data(id, InstructionData::Call(Some(properties)))?;
        Ok(())
    }

    fn verify_call_signature(&self, instruction: InstructionRef<'_>) -> Result<(), IrError> {
        let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
        let result_type = instruction
            .result
            .map(|value| self.value(value).map(|value| &self.types[value.ty]))
            .transpose()?;
        if (properties.return_type == TypeRef::VOID && result_type.is_some())
            || (properties.return_type != TypeRef::VOID
                && result_type != Some(&self.types[properties.return_type]))
        {
            return Err(IrError::TypeMismatch);
        }
        self.check_call_properties(instruction, properties)?;
        if properties.fast_math != FastMathFlags::default()
            && !supports_fast_math_type(&self.types, &self.types[properties.return_type])
        {
            return Err(IrError::InvalidFlags);
        }
        let callee = self
            .operand(instruction.operands()[0])?
            .value
            .ok_or(IrError::BrokenLink)?;
        self.check_call_target(callee, properties)?;
        self.verify_immediate_call_arguments(instruction)?;
        self.verify_call_bundles(instruction)?;
        self.verify_musttail_call(instruction)
    }

    fn check_call_properties(
        &self,
        instruction: InstructionRef<'_>,
        properties: &CallProperties,
    ) -> Result<(), IrError> {
        self.types[properties.return_type]
            .validate(&self.types)
            .map_err(|_| IrError::InvalidType)?;
        if !self.types[properties.return_type].is_valid_return_type() {
            return Err(IrError::InvalidType);
        }
        Type::Pointer {
            address_space: properties.address_space,
        }
        .validate(&self.types)
        .map_err(|_| IrError::InvalidType)?;
        for ty in properties
            .input_types()
            .chain(properties.function_type.iter())
        {
            self.check_type_structure(&self.types[*ty])?;
        }
        let input_count = properties.input_types().count() + 1;
        if properties
            .attributes
            .iter()
            .chain(&properties.return_attributes)
            .chain(properties.argument_attributes.iter().flatten())
            .any(|attribute| !attribute.is_well_formed())
        {
            return Err(IrError::InvalidAttribute);
        }
        let count_valid = match instruction.opcode {
            Opcode::Call => instruction.operands().len() == input_count,
            Opcode::Invoke => instruction.operands().len() == input_count + 2,
            Opcode::CallBr => instruction.operands().len() > input_count,
            _ => false,
        };
        if !count_valid
            || properties.argument_attributes.len() != properties.argument_types.len()
            || instruction.opcode != Opcode::Call && properties.tail_kind != TailCallKind::None
        {
            return Err(IrError::InvalidCall);
        }
        self.check_call_attributes(properties, None)?;
        if properties.tail_kind == TailCallKind::MustTail {
            let caller = self.function(self.block(instruction.parent)?.parent)?;
            if caller.calling_convention != properties.calling_convention {
                return Err(IrError::InvalidCall);
            }
        }
        for &group in &properties.attribute_groups {
            self.attribute_group(group)?;
        }
        if let Some(function_type) = properties.function_type {
            let Type::Function {
                result,
                parameters,
                variadic,
            } = &self.types[function_type]
            else {
                return Err(IrError::InvalidCall);
            };
            if *result != properties.return_type
                || parameters.len() > properties.argument_types.len()
                || !variadic && parameters.len() != properties.argument_types.len()
            {
                return Err(IrError::InvalidCall);
            }
            if parameters
                .iter()
                .zip(&properties.argument_types)
                .any(|(expected, actual)| expected != actual)
            {
                return Err(IrError::TypeMismatch);
            }
            if properties.forward_varargs && !variadic {
                return Err(IrError::InvalidCall);
            }
        } else if properties.forward_varargs {
            return Err(IrError::InvalidCall);
        }
        if properties.forward_varargs {
            let parent = self.block(instruction.parent)?.parent;
            if properties.tail_kind != TailCallKind::MustTail || !self.function(parent)?.variadic {
                return Err(IrError::InvalidCall);
            }
        }
        Ok(())
    }

    fn check_call_target(
        &self,
        callee: ValueId,
        properties: &CallProperties,
    ) -> Result<(), IrError> {
        let address_space = match self.value_type(callee)? {
            Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                *address_space
            }
            _ => return Err(IrError::TypeMismatch),
        };
        if address_space != properties.address_space {
            return Err(IrError::TypeMismatch);
        }
        if let ValueKind::InlineAsm(id) = self.value(callee)?.kind {
            let Type::Function {
                result,
                parameters,
                variadic,
            } = &self.types[self.inline_asm(id)?.function_type]
            else {
                return Err(IrError::InvalidCall);
            };
            if *result != properties.return_type
                || parameters.len() > properties.argument_types.len()
                || !variadic && parameters.len() != properties.argument_types.len()
                || parameters
                    .iter()
                    .zip(&properties.argument_types)
                    .any(|(expected, actual)| expected != actual)
            {
                return Err(IrError::InvalidCall);
            }
        }
        let statepoint = self
            .constant_identity_if_ready(callee)?
            .map(|callee| {
                Ok(matches!(self.value(callee)?.kind, ValueKind::Function(_))
                    && signature_attributes::is_statepoint_name(self.value_name(callee)?))
            })
            .transpose()?;
        self.check_call_signature_attributes(properties, statepoint)?;
        // Opaque pointers do not carry the declaration's prototype. The call
        // site owns its signature, checked by check_call_properties, even when
        // its callee happens to be a Function with a different prototype.
        Ok(())
    }

    /// Defining function of a local value, or a metadata wrapper's declared
    /// function scope. Global values and constants have no local function.
    pub fn value_function(&self, id: ValueId) -> Result<Option<FunctionId>, IrError> {
        Ok(match self.value(id)?.kind {
            ValueKind::Erased => return Err(IrError::InvalidHandle),
            ValueKind::Global(_)
            | ValueKind::Function(_)
            | ValueKind::IndirectSymbol(_)
            | ValueKind::InlineAsm(_)
            | ValueKind::Constant => None,
            ValueKind::MetadataAsValue(id) => self.metadata_as_value(id)?.scope,
            ValueKind::Argument { function, .. } => Some(function),
            ValueKind::Block(block) => Some(self.block(block)?.parent),
            ValueKind::Instruction(instruction) => {
                Some(self.block(self.instruction(instruction)?.parent)?.parent)
            }
        })
    }

    pub fn instruction_form(&self, id: InstructionId) -> Result<InstructionForm, IrError> {
        let instruction = self.instruction(id)?;
        let result_type = instruction
            .result
            .map(|result| self.value(result).map(|value| &self.types[value.ty]))
            .transpose()?;
        if let Some(ty) = result_type {
            self.check_instruction_result_type(&instruction.opcode, ty)?;
        }
        InstructionForm::for_signature(
            &self.types,
            &instruction.opcode,
            result_type,
            instruction.operands().len(),
        )
    }

    fn check_instruction_result_type(&self, opcode: &Opcode, ty: &Type) -> Result<(), IrError> {
        let resolved = match self.resolve_type(ty) {
            Ok(resolved) => resolved,
            // Forward references remain available for staged construction.
            // Module verification requires every referenced name to resolve.
            Err(TypeQueryError::UnknownName(_)) => ty,
            Err(_) => return Err(IrError::InvalidType),
        };
        if !valid_instruction_result_type(opcode, resolved) {
            return Err(IrError::TypeMismatch);
        }
        Ok(())
    }

    fn switch_case_integer(&self, value: ValueId) -> Result<IntegerValue, IrError> {
        self.value(value)?;
        match self.fold_integer_constant(value) {
            Ok(IntegerConstantFold::Value(integer)) => Ok(integer),
            _ => Err(IrError::InvalidSwitch),
        }
    }

    fn check_operand_type(
        &self,
        id: OperandId,
        value: ValueId,
        mut checks: OperandChecks<'_>,
    ) -> Result<(), IrError> {
        let operand = self.operand(id)?;
        let OperandOwner::Instruction(owner) = operand.owner else {
            return Err(IrError::BrokenLink);
        };
        let instruction = self.instruction(owner)?;
        let function = self.block(instruction.parent)?.parent;
        let candidate = self.value(value)?;
        let candidate_type = &self.types[candidate.ty];
        if matches!(candidate.kind, ValueKind::InlineAsm(_))
            && !(instruction.opcode.is_call_like()
                && operand.index == 0
                && instruction.operands().first() == Some(&id))
        {
            return Err(IrError::InvalidInlineAsmUse);
        }
        let result_type = instruction
            .result
            .map(|result| self.value(result).map(|value| &self.types[value.ty]))
            .transpose()?;
        // Ask at the original check point on the first operand. Earlier
        // errors (including a bad inline assembly use) still take precedence.
        let form = match &mut checks {
            OperandChecks::InOrder(state) => match state.form {
                Some((id, form)) if id == owner => {
                    debug_assert_eq!(self.instruction_form(owner), Ok(form));
                    form
                }
                _ => {
                    let form = self.instruction_form(owner)?;
                    state.form = Some((owner, form));
                    form
                }
            },
            _ => self.instruction_form(owner)?,
        };
        let expected = match form {
            InstructionForm::ReturnVoid | InstructionForm::Unreachable | InstructionForm::Fence => {
                return Err(IrError::InvalidOperandCount);
            }
            InstructionForm::ReturnValue => &self.types[self.function(function)?.return_type],
            InstructionForm::Branch => &Type::Label,
            InstructionForm::ConditionalBranch => {
                if operand.index == 0 {
                    &Type::Integer(1)
                } else {
                    &Type::Label
                }
            }
            InstructionForm::Switch => {
                if operand.index % 2 == 1 {
                    &Type::Label
                } else if operand.index == 0 {
                    if !matches!(*candidate_type, Type::Integer(_)) {
                        return Err(IrError::TypeMismatch);
                    }
                    for &slot in instruction.operands().iter().skip(2).step_by(2) {
                        if let Some(case) = self.operand(slot)?.value
                            && *self.value_type(case)? != *candidate_type
                        {
                            return Err(IrError::TypeMismatch);
                        }
                    }
                    candidate_type
                } else {
                    let condition_type = self
                        .operand(instruction.operands()[0])?
                        .value
                        .map(|value| self.value(value).map(|value| &self.types[value.ty]))
                        .transpose()?;
                    let candidate_integer = self.switch_case_integer(value)?;
                    match checks {
                        OperandChecks::InOrder(state) => {
                            if !state.cases.insert(candidate_integer) {
                                return Err(IrError::InvalidSwitch);
                            }
                        }
                        OperandChecks::Batch(cache) => {
                            use std::collections::hash_map::Entry;
                            let counts = match cache.entry(owner) {
                                Entry::Occupied(entry) => entry.into_mut(),
                                Entry::Vacant(entry) => {
                                    let mut counts = HashMap::default();
                                    for &slot in instruction.operands().iter().skip(2).step_by(2) {
                                        if let Some(other) = self.operand(slot)?.value {
                                            *counts
                                                .entry(self.switch_case_integer(other)?)
                                                .or_default() += 1;
                                        }
                                    }
                                    entry.insert(counts)
                                }
                            };
                            if counts[&candidate_integer] > 1 {
                                return Err(IrError::InvalidSwitch);
                            }
                        }
                        OperandChecks::Single => {
                            // An edit can replace any case, including one before a duplicate.
                            for &case_slot in instruction.operands().iter().skip(2).step_by(2) {
                                if case_slot != id
                                    && let Some(other) = self.operand(case_slot)?.value
                                    && self.switch_case_integer(other)? == candidate_integer
                                {
                                    return Err(IrError::InvalidSwitch);
                                }
                            }
                        }
                    }
                    condition_type.unwrap_or(candidate_type)
                }
            }
            InstructionForm::IndirectBranch => {
                if operand.index == 0 {
                    if !matches!(
                        *candidate_type,
                        Type::Pointer { .. } | Type::TypedPointer { .. }
                    ) {
                        return Err(IrError::TypeMismatch);
                    }
                    candidate_type
                } else {
                    &Type::Label
                }
            }
            InstructionForm::Phi => {
                if operand.index % 2 == 0 {
                    result_type.ok_or(IrError::TypeMismatch)?
                } else {
                    &Type::Label
                }
            }
            InstructionForm::IntegerBinary => result_type.ok_or(IrError::TypeMismatch)?,
            InstructionForm::FloatingNegate | InstructionForm::FloatingBinary => {
                result_type.ok_or(IrError::TypeMismatch)?
            }
            InstructionForm::IntegerCompare => {
                if comparison_result_type(&self.types, candidate_type).as_ref() != result_type {
                    return Err(IrError::TypeMismatch);
                }
                let other = instruction.operands()[1 - operand.index];
                if let Some(other_value) = self.operand(other)?.value
                    && *self.value_type(other_value)? != *candidate_type
                {
                    return Err(IrError::TypeMismatch);
                }
                candidate_type
            }
            InstructionForm::FloatingCompare => {
                if float_comparison_result_type(&self.types, candidate_type).as_ref() != result_type
                {
                    return Err(IrError::TypeMismatch);
                }
                let other = instruction.operands()[1 - operand.index];
                if let Some(other_value) = self.operand(other)?.value
                    && *self.value_type(other_value)? != *candidate_type
                {
                    return Err(IrError::TypeMismatch);
                }
                candidate_type
            }
            InstructionForm::Select => {
                if operand.index == 0 {
                    if !valid_select_condition(
                        candidate_type,
                        result_type.ok_or(IrError::TypeMismatch)?,
                    ) {
                        return Err(IrError::TypeMismatch);
                    }
                    candidate_type
                } else {
                    result_type.ok_or(IrError::TypeMismatch)?
                }
            }
            InstructionForm::Freeze => result_type.ok_or(IrError::TypeMismatch)?,
            InstructionForm::ExtractValue => {
                let indices = instruction
                    .aggregate_indices()
                    .ok_or(IrError::InvalidAggregateIndex)?;
                let member = self.aggregate_member_type(candidate_type, indices)?;
                if Some(&self.types[member]) != result_type {
                    return Err(IrError::TypeMismatch);
                }
                candidate_type
            }
            InstructionForm::InsertValue => {
                let aggregate = result_type.ok_or(IrError::TypeMismatch)?;
                let indices = instruction
                    .aggregate_indices()
                    .ok_or(IrError::InvalidAggregateIndex)?;
                let member = self.aggregate_member_type(aggregate, indices)?;
                if operand.index == 0 {
                    aggregate
                } else {
                    if *candidate_type != self.types[member] {
                        return Err(IrError::TypeMismatch);
                    }
                    candidate_type
                }
            }
            InstructionForm::ExtractElement => {
                if operand.index == 0 {
                    match candidate_type {
                        Type::Vector { element, .. }
                            if Some(&self.types[*element]) == result_type =>
                        {
                            candidate_type
                        }
                        _ => return Err(IrError::TypeMismatch),
                    }
                } else {
                    if !matches!(*candidate_type, Type::Integer(_)) {
                        return Err(IrError::TypeMismatch);
                    }
                    candidate_type
                }
            }
            InstructionForm::InsertElement => {
                let vector = result_type.ok_or(IrError::TypeMismatch)?;
                let Type::Vector { element, .. } = vector else {
                    return Err(IrError::TypeMismatch);
                };
                match operand.index {
                    0 => vector,
                    1 => &self.types[*element],
                    _ => {
                        if !matches!(*candidate_type, Type::Integer(_)) {
                            return Err(IrError::TypeMismatch);
                        }
                        candidate_type
                    }
                }
            }
            InstructionForm::ShuffleVector => {
                let Type::Vector {
                    count,
                    scalable,
                    element: result_element,
                } = result_type.ok_or(IrError::TypeMismatch)?
                else {
                    return Err(IrError::TypeMismatch);
                };
                if operand.index == 2 {
                    let mask = Type::Vector {
                        count: *count,
                        scalable: *scalable,
                        element: TypeRef::I32,
                    };
                    if *candidate_type != mask {
                        return Err(IrError::TypeMismatch);
                    }
                    if let Some(source) = self.operand(instruction.operands()[0])?.value {
                        self.check_shuffle_mask(value, self.value_type(source)?)?;
                    }
                } else {
                    if !matches!(candidate_type, Type::Vector { element, scalable: source_scalable, .. }
                        if element == result_element && source_scalable == scalable)
                    {
                        return Err(IrError::TypeMismatch);
                    }
                    let other = instruction.operands()[1 - operand.index];
                    if let Some(other_value) = self.operand(other)?.value
                        && *self.value_type(other_value)? != *candidate_type
                    {
                        return Err(IrError::TypeMismatch);
                    }
                    if let Some(mask) = self.operand(instruction.operands()[2])?.value {
                        self.check_shuffle_mask(mask, candidate_type)?;
                    }
                }
                candidate_type
            }
            InstructionForm::Alloca => {
                if !matches!(*candidate_type, Type::Integer(_)) {
                    return Err(IrError::TypeMismatch);
                }
                candidate_type
            }
            InstructionForm::Cast => {
                if !self.valid_cast_types(
                    &instruction.opcode,
                    candidate_type,
                    result_type.ok_or(IrError::TypeMismatch)?,
                ) {
                    return Err(IrError::TypeMismatch);
                }
                candidate_type
            }
            InstructionForm::GetElementPtr => {
                let result = result_type.ok_or(IrError::TypeMismatch)?;
                let (result_address_space, result_shape) =
                    gep_pointer_shape(&self.types, result).ok_or(IrError::TypeMismatch)?;
                let mut observed_shape = None;
                let mut complete = true;
                for (index, &slot) in instruction.operands().iter().enumerate() {
                    let ty = if slot == id {
                        candidate_type
                    } else if let Some(value) = self.operand(slot)?.value {
                        self.value_type(value)?
                    } else {
                        complete = false;
                        continue;
                    };
                    let shape = if index == 0 {
                        gep_pointer_shape(&self.types, ty)
                            .ok_or(IrError::TypeMismatch)?
                            .1
                    } else {
                        gep_integer_shape(&self.types, ty).ok_or(IrError::TypeMismatch)?
                    };
                    if let Some(shape) = shape {
                        if observed_shape.is_some_and(|observed| observed != shape) {
                            return Err(IrError::TypeMismatch);
                        }
                        observed_shape = Some(shape);
                    }
                }
                if complete && observed_shape != result_shape {
                    return Err(IrError::TypeMismatch);
                }
                if complete && let Some(properties) = instruction.gep_properties() {
                    let indices = instruction
                        .operands()
                        .iter()
                        .skip(1)
                        .map(|&slot| {
                            if slot == id {
                                Ok(value)
                            } else {
                                self.operand(slot)?.value.ok_or(IrError::BrokenLink)
                            }
                        })
                        .collect::<Result<SmallVec<[_; 4]>, IrError>>()?;
                    self.check_gep_path_values(properties, &indices)?;
                }
                if operand.index == 0 {
                    let (address_space, shape) = gep_pointer_shape(&self.types, candidate_type)
                        .ok_or(IrError::TypeMismatch)?;
                    if address_space != result_address_space
                        || shape.is_some_and(|shape| Some(shape) != result_shape)
                    {
                        return Err(IrError::TypeMismatch);
                    }
                    candidate_type
                } else {
                    let shape = gep_integer_shape(&self.types, candidate_type)
                        .ok_or(IrError::TypeMismatch)?;
                    if shape.is_some_and(|shape| Some(shape) != result_shape) {
                        return Err(IrError::TypeMismatch);
                    }
                    candidate_type
                }
            }
            InstructionForm::CatchSwitch
            | InstructionForm::CatchPad
            | InstructionForm::CleanupPad => {
                if operand.index == 0 {
                    let parent = if let ValueKind::Instruction(parent) = candidate.kind {
                        Some(&self.instruction(parent)?.opcode)
                    } else {
                        None
                    };
                    let valid = if instruction.opcode == Opcode::CatchPad {
                        parent == Some(&Opcode::CatchSwitch)
                    } else {
                        matches!(candidate.constant(), Some(Constant::TokenNone))
                            || matches!(parent, Some(Opcode::CatchPad | Opcode::CleanupPad))
                    };
                    if *candidate_type != Type::Token || !valid {
                        return Err(IrError::InvalidException);
                    }
                    &Type::Token
                } else if instruction.opcode == Opcode::CatchSwitch {
                    &Type::Label
                } else {
                    candidate_type
                }
            }
            InstructionForm::CatchRet | InstructionForm::CleanupRet => {
                if operand.index == 0 {
                    let expected = if instruction.opcode == Opcode::CatchRet {
                        Opcode::CatchPad
                    } else {
                        Opcode::CleanupPad
                    };
                    let ValueKind::Instruction(pad) = candidate.kind else {
                        return Err(IrError::InvalidException);
                    };
                    if self.instruction(pad)?.opcode != expected {
                        return Err(IrError::InvalidException);
                    }
                    &Type::Token
                } else {
                    &Type::Label
                }
            }
            InstructionForm::Resume => candidate_type,
            InstructionForm::LandingPad => {
                let properties = instruction
                    .landing_pad_properties()
                    .ok_or(IrError::InvalidException)?;
                match properties
                    .clauses
                    .get(operand.index)
                    .ok_or(IrError::BrokenLink)?
                {
                    LandingPadClause::Catch => {
                        if !matches!(
                            *candidate_type,
                            Type::Pointer { .. } | Type::TypedPointer { .. }
                        ) || !matches!(
                            candidate.kind,
                            ValueKind::Constant
                                | ValueKind::Global(_)
                                | ValueKind::Function(_)
                                | ValueKind::IndirectSymbol(_)
                        ) {
                            return Err(IrError::InvalidException);
                        }
                    }
                    LandingPadClause::Filter => {
                        let form = self
                            .array_constant_form(value)
                            .map_err(|_| IrError::InvalidException)?;
                        if !matches!(
                            form,
                            ArrayConstantForm::Elements
                                | ArrayConstantForm::Zero
                                | ArrayConstantForm::Unevaluated
                        ) {
                            return Err(IrError::InvalidException);
                        }
                    }
                }
                candidate_type
            }
            InstructionForm::VAArg => {
                if !matches!(
                    *candidate_type,
                    Type::Pointer { .. } | Type::TypedPointer { .. }
                ) {
                    return Err(IrError::TypeMismatch);
                }
                candidate_type
            }
            InstructionForm::Load => {
                let result_type = result_type.ok_or(IrError::TypeMismatch)?;
                match candidate_type {
                    Type::Pointer { .. } => candidate_type,
                    Type::TypedPointer { pointee, .. } if self.types[*pointee] == *result_type => {
                        candidate_type
                    }
                    _ => return Err(IrError::TypeMismatch),
                }
            }
            InstructionForm::Store => {
                if operand.index == 0 {
                    if let Some(atomic) = instruction
                        .memory_properties()
                        .and_then(|properties| properties.atomic)
                    {
                        self.atomic_access_size_bits(candidate_type, atomic.elementwise)?;
                    }
                    if matches!(
                        *candidate_type,
                        Type::Void
                            | Type::Label
                            | Type::Metadata
                            | Type::Token
                            | Type::Function { .. }
                    ) {
                        return Err(IrError::TypeMismatch);
                    }
                    if let Some(pointer) = self.operand(instruction.operands()[1])?.value
                        && let Type::TypedPointer { pointee, .. } = self.value_type(pointer)?
                        && self.types[*pointee] != *candidate_type
                    {
                        return Err(IrError::TypeMismatch);
                    }
                    candidate_type
                } else {
                    let stored = self.operand(instruction.operands()[0])?.value;
                    match candidate_type {
                        Type::Pointer { .. } => candidate_type,
                        Type::TypedPointer { pointee, .. }
                            if stored.is_none_or(|value| {
                                self.value(value).is_ok_and(|value| value.ty == *pointee)
                            }) =>
                        {
                            candidate_type
                        }
                        _ => return Err(IrError::TypeMismatch),
                    }
                }
            }
            InstructionForm::CmpXchg | InstructionForm::AtomicRmw => {
                let result = result_type.ok_or(IrError::TypeMismatch)?;
                let memory_type = if instruction.opcode == Opcode::CmpXchg {
                    let Type::Struct { fields, .. } = result else {
                        return Err(IrError::TypeMismatch);
                    };
                    &self.types[fields[0]]
                } else {
                    result
                };
                if operand.index == 0 {
                    match candidate_type {
                        Type::Pointer { .. } => candidate_type,
                        Type::TypedPointer { pointee, .. }
                            if self.types[*pointee] == *memory_type =>
                        {
                            candidate_type
                        }
                        _ => return Err(IrError::TypeMismatch),
                    }
                } else {
                    memory_type
                }
            }
            InstructionForm::Call | InstructionForm::Invoke | InstructionForm::CallBr => {
                if operand.index == 0 {
                    if !matches!(
                        *candidate_type,
                        Type::Pointer { .. } | Type::TypedPointer { .. }
                    ) {
                        return Err(IrError::TypeMismatch);
                    }
                    self.check_call_target(
                        value,
                        instruction.call_properties().ok_or(IrError::InvalidCall)?,
                    )?;
                    candidate_type
                } else {
                    let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
                    if let Some(ty) = properties.input_types().nth(operand.index - 1) {
                        &self.types[*ty]
                    } else if matches!(instruction.opcode, Opcode::Invoke | Opcode::CallBr) {
                        &Type::Label
                    } else {
                        return Err(IrError::InvalidCall);
                    }
                }
            }
        };
        if *candidate_type != *expected {
            return Err(IrError::TypeMismatch);
        }
        if *expected == Type::Label && !matches!(candidate.kind, ValueKind::Block(_)) {
            return Err(IrError::TypeMismatch);
        }
        Ok(())
    }

    fn resolve_named_type<'a>(&'a self, mut ty: &'a Type) -> Result<&'a Type, IrError> {
        ty = self.resolve_type(ty).map_err(|_| IrError::InvalidGep)?;
        if matches!(ty, Type::Named(_) | Type::Identified(_)) {
            return Err(IrError::InvalidGep);
        }
        Ok(ty)
    }

    pub fn aggregate_member_type(
        &self,
        aggregate: &(impl TypeLike + ?Sized),
        indices: &[u64],
    ) -> Result<TypeRef, IrError> {
        let aggregate = aggregate.get_in(&self.types);
        let mut current = aggregate;
        let mut member = Err(IrError::InvalidAggregateIndex);
        for &index in indices {
            let resolved = self
                .resolve_named_type(current)
                .map_err(|_| IrError::InvalidAggregateIndex)?;
            let next = match resolved {
                Type::Array { count, element } if index < *count => *element,
                Type::Struct { fields, .. } => *fields
                    .get(usize::try_from(index).map_err(|_| IrError::InvalidAggregateIndex)?)
                    .ok_or(IrError::InvalidAggregateIndex)?,
                _ => return Err(IrError::InvalidAggregateIndex),
            };
            member = Ok(next);
            current = &self.types[next];
        }
        member
    }

    fn check_gep_path_values(
        &self,
        properties: &GepProperties,
        indices: &[ValueId],
    ) -> Result<(), IrError> {
        self.walk_gep_types(
            &self.types[properties.source_element_type],
            indices,
            |_, _, _, _| {},
        )
    }

    fn verify_gep_path(
        &self,
        properties: &GepProperties,
        operands: &[OperandId],
    ) -> Result<(), IrError> {
        self.types[properties.source_element_type]
            .validate(&self.types)
            .map_err(|_| IrError::InvalidType)?;
        let indices = operands
            .iter()
            .skip(1)
            .map(|&slot| self.operand(slot)?.value.ok_or(IrError::BrokenLink))
            .collect::<Result<SmallVec<[_; 4]>, _>>()?;
        self.check_gep_path_values(properties, &indices)
    }

    fn metadata_reaches(
        &self,
        start: MetadataId,
        target: MetadataId,
        seen: &mut HashSet<MetadataId>,
    ) -> Result<bool, IrError> {
        let mut pending = vec![start];
        while let Some(current) = pending.pop() {
            if current == target {
                return Ok(true);
            }
            if !seen.insert(current) {
                continue;
            }
            let Some(data) = self.metadata_node(current)?.data.as_ref() else {
                continue;
            };
            // Reverse push retains the original depth-first field order and
            // early-return/error behavior without using the Rust call stack.
            pending.extend(data.values().rev().filter_map(|value| match value {
                MetadataValue::Node(child) => Some(*child),
                _ => None,
            }));
        }
        Ok(false)
    }

    fn metadata_local_scope(
        &self,
        target: MetadataId,
        function: FunctionId,
    ) -> Result<bool, IrError> {
        // One seen set for all roots: a node a root reached without finding `target` does not
        // reach it from another root either.
        let seen = &mut HashSet::default();
        for wrapper in self.metadata_values.iter().flatten() {
            if let MetadataAsValueData::Node(node) = wrapper.data
                && wrapper.scope != Some(function)
                && self.metadata_reaches(node, target, seen)?
            {
                return Ok(false);
            }
        }
        for named in self.named_metadata.iter().flatten() {
            for &node in &named.operands {
                if self.metadata_reaches(node, target, seen)? {
                    return Ok(false);
                }
            }
        }
        // Numbered definitions are emitted at module scope even without a
        // named-metadata/attachment consumer. They cannot contain local values.
        for item in &self.items {
            if let ModuleItem::Metadata(node) = *item
                && self.metadata_reaches(node, target, seen)?
            {
                return Ok(false);
            }
        }
        for global in self.globals.iter().flatten() {
            for attachment in &global.metadata {
                if self.metadata_reaches(attachment.node, target, seen)? {
                    return Ok(false);
                }
            }
        }
        for symbol in self.indirect_symbols.iter().flatten() {
            for attachment in symbol.metadata() {
                if self.metadata_reaches(attachment.node, target, seen)? {
                    return Ok(false);
                }
            }
        }
        for instruction in self
            .instructions
            .iter()
            .flatten()
            .map(|i| self.instruction_ref(i))
        {
            for attachment in self.payloads.metadata(instruction.metadata) {
                if self.block(instruction.parent)?.parent != function
                    && self.metadata_reaches(attachment.node, target, seen)?
                {
                    return Ok(false);
                }
            }
        }
        for (id, owner) in self.functions() {
            for attachment in owner.metadata() {
                if id != function && self.metadata_reaches(attachment.node, target, seen)? {
                    return Ok(false);
                }
            }
        }
        // Anonymous context-owned nodes may be temporarily unrooted after an
        // attachment edit. Scope is enforced again when they are published.
        Ok(true)
    }

    /// Whether every function-local value the metadata `node` reaches belongs to `function`:
    /// the values of the nodes reachable from it, not a scan of the module's operands.
    fn check_metadata_attachment_scope(
        &self,
        node: MetadataId,
        function: Option<FunctionId>,
    ) -> Result<(), IrError> {
        // Most attachments have no value in reach and no nodes below them.
        let links = |value: &MetadataValue| {
            matches!(
                value,
                MetadataValue::Node(_) | MetadataValue::TypedValue { .. }
            )
        };
        match &self.metadata_node(node)?.data {
            Some(data) if data.values().any(links) => {}
            _ => return Ok(()),
        }
        let mut pending = vec![node];
        let mut seen = HashSet::default();
        while let Some(current) = pending.pop() {
            if !seen.insert(current) {
                continue;
            }
            let Some(data) = self.metadata_node(current)?.data.as_ref() else {
                continue;
            };
            for value in data.values() {
                match value {
                    MetadataValue::Node(child) => pending.push(*child),
                    MetadataValue::TypedValue { operand, .. } => {
                        let operand = self.operand(*operand)?;
                        if operand.owner != OperandOwner::Metadata(current) {
                            continue;
                        }
                        let Some(value) = operand.value else { continue };
                        if let Some(local) = self.value_function(value)?
                            && function != Some(local)
                        {
                            return Err(IrError::CrossFunction);
                        }
                    }
                    _ => {}
                }
            }
        }
        Ok(())
    }

    fn check_operand_assignment(&self, id: OperandId, value: ValueId) -> Result<(), IrError> {
        self.check_operand_assignment_impl(id, value, true, false, OperandChecks::Single)
    }

    /// An operand as verification finds it: its value is already installed. Verification checks
    /// the consumers separately: shuffle masks, and each instruction's metadata attachments
    /// (`verify_instruction_data`). Rechecking them per operand is quadratic, in mask width and
    /// in the instructions scanned for each metadata operand. Mutation paths still check the
    /// hypothetical replacement's consumers.
    fn check_installed_operand(&self, id: OperandId, value: ValueId) -> Result<(), IrError> {
        self.check_operand_assignment_impl(id, value, false, false, OperandChecks::Single)
    }

    fn check_installed_constant_operand(&self, id: OperandId) -> Result<(), IrError> {
        let value = self.operand(id)?.value.ok_or(IrError::BrokenLink)?;
        self.check_operand_assignment_impl(id, value, false, false, OperandChecks::Single)
    }

    fn check_operand_assignment_impl(
        &self,
        id: OperandId,
        value: ValueId,
        check_consumers: bool,
        scope_preserved: bool,
        checks: OperandChecks<'_>,
    ) -> Result<(), IrError> {
        let operand = self.operand(id)?;
        let candidate = self.value(value)?;
        match operand.owner {
            OperandOwner::Instruction(owner) => {
                let instruction = self.instruction(owner)?;
                let function = self.block(instruction.parent)?.parent;
                if self
                    .value_function(value)?
                    .is_some_and(|owner| owner != function)
                {
                    return Err(IrError::CrossFunction);
                }
                self.check_operand_type(id, value, checks)?;
                if !self.defer_instruction_metadata_contracts {
                    self.check_swift_error_operand(
                        id,
                        value,
                        StorageContractView::default(),
                        true,
                    )?;
                    self.read_noalias_scope_declaration(instruction, true, Some((id, value)))?;
                    if operand.index == 0
                        || self.types[candidate.ty] == Type::Token
                        || self
                            .preallocated_call_kind(owner, StorageContractView::default())?
                            .is_some()
                        || instruction.result.is_some_and(|result| {
                            self.types[self.values[result.slot()].ty] == Type::Token
                        })
                    {
                        self.check_preallocated_instruction(
                            owner,
                            StorageContractView {
                                operand: Some((id, value)),
                                ..StorageContractView::default()
                            },
                        )?;
                    }
                    if operand.index == 0 {
                        self.check_intrinsic_instruction(
                            owner,
                            StorageContractView {
                                operand: Some((id, value)),
                                ..StorageContractView::default()
                            },
                        )?;
                    }
                    self.check_assume_call(
                        owner,
                        StorageContractView {
                            operand: Some((id, value)),
                            ..StorageContractView::default()
                        },
                        true,
                    )?;
                }
                Ok(())
            }
            OperandOwner::DebugRecord(owner) => {
                let record = self.debug_record(owner)?;
                if record.operands.get(operand.index) != Some(&id) {
                    return Err(IrError::BrokenLink);
                }
                if self.types[candidate.ty] != Type::Metadata {
                    return Err(IrError::TypeMismatch);
                }
                let function = self.block(record.parent)?.parent;
                if self
                    .value_function(value)?
                    .is_some_and(|scope| scope != function)
                {
                    return Err(IrError::CrossFunction);
                }
                Ok(())
            }
            OperandOwner::Global(owner) => {
                let global = self.global(owner)?;
                if global.initializer != Some(id) {
                    return Err(IrError::BrokenLink);
                }
                self.check_global_initializer_value(&self.types[global.value_type], value)?;
                self.check_global_initializer_linkage(&global.properties, value)
            }
            OperandOwner::Function(owner) => {
                self.check_constant_input(value)?;
                let data = self
                    .function(owner)?
                    .data
                    .get(operand.index)
                    .ok_or(IrError::BrokenLink)?;
                if data.operand != id {
                    return Err(IrError::BrokenLink);
                }
                if data.ty != candidate.ty {
                    return Err(IrError::TypeMismatch);
                }
                Ok(())
            }
            OperandOwner::IndirectSymbol(owner) => {
                self.check_constant_input(value)?;
                let symbol = self.indirect_symbol(owner)?;
                if symbol.target != id || operand.index != 0 {
                    return Err(IrError::BrokenLink);
                }
                if candidate.ty != self.value(symbol.value)?.ty {
                    return Err(IrError::TypeMismatch);
                }
                if symbol.kind == IndirectSymbolKind::IFunc {
                    self.check_ifunc_target(Some(value), true)?;
                } else {
                    self.check_alias_target(owner, Some(value), true)?;
                }
                Ok(())
            }
            OperandOwner::Metadata(owner) => {
                if matches!(candidate.kind, ValueKind::InlineAsm(_)) {
                    return Err(IrError::InvalidMetadata);
                }
                let node = self.metadata_node(owner)?;
                let data = node.data.as_ref().ok_or(IrError::InvalidMetadata)?;
                data.validate_debug(node.distinct)?;
                let field = match data {
                    MetadataNodeData::Tuple { operands, .. } => operands.get(operand.index),
                    MetadataNodeData::Specialized { fields, .. } => {
                        fields.get(operand.index).map(|(_, value)| value)
                    }
                };
                let Some(MetadataValue::TypedValue { ty, operand: slot }) = field else {
                    return Err(IrError::BrokenLink);
                };
                if *slot != id || candidate.ty != *ty {
                    return Err(IrError::TypeMismatch);
                }
                // Verification and fresh readers check every node at once
                // (`check_metadata_scopes`), not a graph walk per local value.
                // `scope_preserved`: the slot previously held a local of the same function, so
                // the node already passed this check and the edit adds no metadata edges.
                if check_consumers
                    && !self.defer_metadata_scopes
                    && !scope_preserved
                    && let Some(function) = self.value_function(value)?
                    && !self.metadata_local_scope(owner, function)?
                {
                    return Err(IrError::CrossFunction);
                }
                if check_consumers && matches!(data, MetadataNodeData::Tuple { .. }) {
                    self.check_metadata_contract_users(owner, Some(data), Some((id, value)))?;
                }
                Ok(())
            }
            OperandOwner::MetadataAsValue(owner) => {
                if matches!(candidate.kind, ValueKind::InlineAsm(_)) {
                    return Err(IrError::InvalidMetadata);
                }
                let wrapper = self.metadata_as_value(owner)?;
                let MetadataAsValueData::Value { ty, operand: slot } = &wrapper.data else {
                    return Err(IrError::BrokenLink);
                };
                if *slot != id || operand.index != 0 {
                    return Err(IrError::BrokenLink);
                }
                if candidate.ty != *ty {
                    return Err(IrError::TypeMismatch);
                }
                if self
                    .value_function(value)?
                    .is_some_and(|scope| Some(scope) != wrapper.scope)
                {
                    return Err(IrError::CrossFunction);
                }
                Ok(())
            }
            OperandOwner::Constant(owner) => {
                let constant = self.value(owner)?;
                if let Some(Constant::BlockAddress(operands)) = constant.constant() {
                    if operands.get(operand.index) != Some(&id) {
                        return Err(IrError::BrokenLink);
                    }
                    if self.constant_reaches(value, owner)? {
                        return Err(IrError::InvalidConstant);
                    }
                    let function = if operand.index == 0 {
                        match candidate.kind {
                            ValueKind::Function(function) => function,
                            _ => return Err(IrError::InvalidBlockAddress),
                        }
                    } else {
                        let other = self.operand(operands[0])?.value;
                        match other
                            .map(|id| self.value(id).map(|value| value.kind))
                            .transpose()?
                        {
                            Some(ValueKind::Function(function)) => function,
                            None => match candidate.kind {
                                ValueKind::Block(block) => self.block(block)?.parent,
                                _ => return Err(IrError::InvalidBlockAddress),
                            },
                            _ => return Err(IrError::InvalidBlockAddress),
                        }
                    };
                    if self.value(self.function(function)?.value)?.ty != constant.ty {
                        return Err(IrError::TypeMismatch);
                    }
                    if operand.index == 0 {
                        if let Some(block_value) = self.operand(operands[1])?.value {
                            let ValueKind::Block(block) = self.value(block_value)?.kind else {
                                return Err(IrError::InvalidBlockAddress);
                            };
                            if self.block(block)?.parent != function {
                                return Err(IrError::InvalidBlockAddress);
                            }
                        }
                    } else {
                        let ValueKind::Block(block) = candidate.kind else {
                            return Err(IrError::InvalidBlockAddress);
                        };
                        if self.block(block)?.parent != function {
                            return Err(IrError::InvalidBlockAddress);
                        }
                    }
                    return Ok(());
                }
                self.check_constant_input(value)?;
                if self.constant_reaches(value, owner)? {
                    return Err(IrError::InvalidConstant);
                }
                match constant.constant() {
                    Some(Constant::Splat(slot)) => {
                        if operand.index != 0 || *slot != id {
                            return Err(IrError::BrokenLink);
                        }
                        let Type::Vector {
                            element,
                            scalable: true,
                            ..
                        } = self.resolve_named_type(&self.types[constant.ty])?
                        else {
                            return Err(IrError::InvalidConstant);
                        };
                        if candidate.ty != *element {
                            return Err(IrError::TypeMismatch);
                        }
                        if check_consumers {
                            self.check_shuffle_mask_users_with_replacement(owner, id, value)?;
                        }
                    }
                    Some(Constant::Aggregate(slots)) => {
                        if slots.get(operand.index) != Some(&id) {
                            return Err(IrError::BrokenLink);
                        }
                        let element = self.aggregate_element_type(
                            &self.types[constant.ty],
                            slots.len(),
                            operand.index,
                        )?;
                        if candidate.ty != element {
                            return Err(IrError::TypeMismatch);
                        }
                        if check_consumers {
                            self.check_shuffle_mask_users_with_replacement(owner, id, value)?;
                        }
                    }
                    Some(Constant::GetElementPtr {
                        properties,
                        operands,
                    }) => {
                        if operands.get(operand.index) != Some(&id) {
                            return Err(IrError::BrokenLink);
                        }
                        let (result_address_space, result_shape) =
                            gep_pointer_shape(&self.types, &self.types[constant.ty])
                                .ok_or(IrError::InvalidGep)?;
                        let shape = if operand.index == 0 {
                            let (address_space, shape) =
                                gep_pointer_shape(&self.types, &self.types[candidate.ty])
                                    .ok_or(IrError::TypeMismatch)?;
                            if address_space != result_address_space {
                                return Err(IrError::TypeMismatch);
                            }
                            shape
                        } else {
                            gep_integer_shape(&self.types, &self.types[candidate.ty])
                                .ok_or(IrError::TypeMismatch)?
                        };
                        if shape.is_some_and(|shape| Some(shape) != result_shape) {
                            return Err(IrError::TypeMismatch);
                        }
                        let indices = operands
                            .iter()
                            .skip(1)
                            .map(|&slot| {
                                if slot == id {
                                    Ok(Some(value))
                                } else {
                                    Ok(self.operand(slot)?.value)
                                }
                            })
                            .collect::<Result<Option<Vec<_>>, IrError>>()?;
                        if let Some(indices) = indices {
                            self.check_gep_path_values(properties, &indices)?;
                        }
                    }
                    Some(Constant::VectorOperation { opcode, operands }) => {
                        if operands.get(operand.index) != Some(&id) {
                            return Err(IrError::BrokenLink);
                        }
                        let values = operands
                            .iter()
                            .map(|&slot| {
                                if slot == id {
                                    Some(value)
                                } else {
                                    self.operand(slot).ok()?.value
                                }
                            })
                            .collect::<Option<Vec<_>>>();
                        if let Some(values) = values {
                            self.check_vector_constant_operands(
                                &self.types[constant.ty],
                                *opcode,
                                &values,
                            )?;
                        }
                    }
                    Some(Constant::SymbolModifier {
                        kind,
                        operand: slot,
                    }) => {
                        if operand.index != 0 || *slot != id {
                            return Err(IrError::BrokenLink);
                        }
                        if candidate.ty != constant.ty {
                            return Err(IrError::TypeMismatch);
                        }
                        if !self.valid_symbol_modifier_target(*kind, value)? {
                            return Err(IrError::InvalidConstant);
                        }
                    }
                    Some(Constant::PtrAuth(operands)) => {
                        if operands.get(operand.index) != Some(&id) {
                            return Err(IrError::BrokenLink);
                        }
                        let expected = match operand.index {
                            0 | 3 => Type::Pointer { address_space: 0 },
                            1 => Type::Integer(32),
                            2 => Type::Integer(64),
                            _ => return Err(IrError::InvalidOperandCount),
                        };
                        if self.types[candidate.ty] != expected {
                            return Err(IrError::TypeMismatch);
                        }
                        let values = operands
                            .iter()
                            .map(|&slot| {
                                if slot == id {
                                    Some(value)
                                } else {
                                    self.operand(slot).ok()?.value
                                }
                            })
                            .collect::<Option<Vec<_>>>();
                        if let Some(values) = values {
                            self.check_ptrauth_operands(&values)?;
                        }
                    }
                    Some(Constant::Cast {
                        opcode,
                        operand: slot,
                    }) => {
                        if operand.index != 0 || *slot != id {
                            return Err(IrError::BrokenLink);
                        }
                        if !self.valid_cast_types(
                            opcode,
                            &self.types[candidate.ty],
                            &self.types[constant.ty],
                        ) {
                            return Err(IrError::InvalidConstant);
                        }
                    }
                    Some(Constant::Binary { operands, .. }) => {
                        if operands.get(operand.index) != Some(&id) {
                            return Err(IrError::BrokenLink);
                        }
                        if candidate.ty != constant.ty {
                            return Err(IrError::TypeMismatch);
                        }
                    }
                    Some(Constant::Compare {
                        predicate,
                        operands,
                    }) => {
                        if operands.get(operand.index) != Some(&id) {
                            return Err(IrError::BrokenLink);
                        }
                        if predicate
                            .result_type(&self.types, &self.types[candidate.ty])
                            .as_ref()
                            != Some(&self.types[constant.ty])
                        {
                            return Err(IrError::TypeMismatch);
                        }
                        for &other in operands {
                            if other != id
                                && let Some(value) = self.operand(other)?.value
                                && self.value(value)?.ty != candidate.ty
                            {
                                return Err(IrError::TypeMismatch);
                            }
                        }
                    }
                    _ => return Err(IrError::InvalidConstant),
                }
                Ok(())
            }
        }?;
        if !self.defer_instruction_metadata_contracts {
            self.check_intrinsic_operand_use(id, value, StorageContractView::default(), true)?;
        }
        Ok(())
    }

    pub fn set_operand(&mut self, id: OperandId, value: ValueId) -> Result<(), IrError> {
        self.set_operand_impl(id, value, None)
    }

    /// The parser fills a fresh instruction in order. Its set contains every
    /// case already installed on this switch. Forward references cannot be
    /// integer constants and go through the ordinary setter later.
    pub(crate) fn set_initial_operand(
        &mut self,
        id: OperandId,
        value: ValueId,
        checks: &mut InstructionChecks,
    ) -> Result<(), IrError> {
        debug_assert!(self.operand(id)?.value.is_none());
        self.set_operand_impl(id, value, Some(checks))
    }

    fn set_operand_impl(
        &mut self,
        id: OperandId,
        value: ValueId,
        checks: Option<&mut InstructionChecks>,
    ) -> Result<(), IrError> {
        let old = self.operand(id)?;
        if old.value != Some(value)
            && !self.defer_instruction_metadata_contracts
            && matches!(old.owner, OperandOwner::Instruction(_))
            && self.is_storage_pointer(value)?
        {
            return self.set_operands(&[(id, value)]);
        }
        if old.value != Some(value) && matches!(old.owner, OperandOwner::IndirectSymbol(_)) {
            return self.set_operands(&[(id, value)]);
        }
        if old.value != Some(value)
            && let OperandOwner::Constant(owner) = old.owner
            && !self.uses(owner)?.is_empty()
        {
            return self.set_operands(&[(id, value)]);
        }
        self.check_operand_assignment_impl(
            id,
            value,
            true,
            false,
            checks.map_or(OperandChecks::Single, OperandChecks::InOrder),
        )?;
        if old.value == Some(value) {
            return Ok(());
        }
        self.discard_use_list_orders();
        if let Some(previous) = old.value {
            self.unlink_use(previous, id);
        }
        self.operands.get(id.slot()).ok_or(IrError::InvalidHandle)?;
        self.operands.set_value(id.slot(), Some(value));
        self.link_use(value, id);
        Ok(())
    }

    /// Assign related operands against their final state. Failed validation
    /// restores all operand links, reverse-use ordering, and formatting hints.
    /// Identical duplicate assignments are ignored; conflicting ones fail.
    /// CFG/dominance repair still belongs to the transformation, as with
    /// set_operand. This also supports construction with unfilled inputs.
    pub fn set_operands(&mut self, assignments: &[(OperandId, ValueId)]) -> Result<(), IrError> {
        self.set_operands_checked(assignments, OperandVerification::Staged)
    }

    /// Assign a batch against its final state and verify the complete module
    /// before committing. Unlike set_operands, this requires a completed graph
    /// and checks dominance, PHIs and cross-instruction contracts as well.
    /// Failure restores exact operand links, reverse-use order and use hints.
    pub fn set_operands_and_verify(
        &mut self,
        assignments: &[(OperandId, ValueId)],
    ) -> Result<(), IrError> {
        self.set_operands_checked(assignments, OperandVerification::Module)
    }

    /// As [`Module::set_operands_and_verify`] for operands of instructions and debug records
    /// inside `function`, in a module that was valid before the function's body was edited: it
    /// verifies the function ([`Module::verify_function`]) instead of the whole module, which is
    /// what a pass that commits many edits of one function needs. Operands with other owners
    /// (constants, globals, metadata) make it verify the whole module.
    pub fn set_function_operands_and_verify(
        &mut self,
        function: FunctionId,
        assignments: &[(OperandId, ValueId)],
    ) -> Result<(), IrError> {
        let mut local = true;
        for &(slot, _) in assignments {
            let block = match self.operand(slot)?.owner {
                OperandOwner::Instruction(id) => self.instruction(id)?.parent,
                OperandOwner::DebugRecord(id) => self.debug_record(id)?.parent,
                _ => {
                    local = false;
                    break;
                }
            };
            if self.block(block)?.parent != function {
                local = false;
                break;
            }
        }
        self.set_operands_checked(
            assignments,
            if local {
                OperandVerification::Function(function)
            } else {
                OperandVerification::Module
            },
        )
    }

    /// As [`Module::set_function_operands_and_verify`] for a function that verified
    /// ([`Module::verify_function`]) before `inserted` were inserted into it: only what these
    /// insertions and the assignments can change is verified, in time independent of the size
    /// of the function for all but the use-list orders and the function's dominance scan.
    /// Neither an instruction was moved or erased nor the CFG changed since then.
    ///
    /// The checks are those of `verify_function` on the instructions whose operands change, on
    /// the inserted ones, and on the instructions that define a value that gains or loses a
    /// use; where one of them is an exception pad, has operand bundles, or a token is involved
    /// (the contracts across instructions: funclets, convergence), the whole function is
    /// verified. A pass that applies a solution to each of many loops of a large function
    /// otherwise spends most of its time verifying the same unchanged instructions.
    pub fn set_function_operands_and_verify_edit(
        &mut self,
        function: FunctionId,
        assignments: &[(OperandId, ValueId)],
        inserted: &[InstructionId],
    ) -> Result<(), IrError> {
        for &(slot, _) in assignments {
            let local = match self.operand(slot)?.owner {
                OperandOwner::Instruction(id) => {
                    self.block(self.instruction(id)?.parent)?.parent == function
                }
                _ => false,
            };
            if !local {
                return self.set_function_operands_and_verify(function, assignments);
            }
        }
        self.set_operands_checked(assignments, OperandVerification::Edit(function, inserted))
    }

    fn verify_function_edit(
        &self,
        function: FunctionId,
        changes: &[(OperandId, Option<ValueId>, ValueId)],
        inserted: &[InstructionId],
    ) -> Result<(), IrError> {
        let data = self.function(function)?;
        let mut scope = Vec::new();
        let mut seen = HashSet::default();
        let mut whole = false;
        for &id in inserted {
            if seen.insert(id) {
                scope.push(id);
            }
        }
        for &(slot, previous, value) in changes {
            let OperandOwner::Instruction(owner) = self.operand(slot)?.owner else {
                whole = true;
                break;
            };
            if seen.insert(owner) {
                scope.push(owner);
            }
            for involved in previous.into_iter().chain(std::iter::once(value)) {
                let involved = self.value(involved)?;
                whole |= self.types[involved.ty] == Type::Token;
                if let ValueKind::Instruction(definition) = involved.kind
                    && seen.insert(definition)
                {
                    scope.push(definition);
                }
            }
        }
        for &id in &scope {
            let instruction = self.instruction(id)?;
            whole |= self.block(instruction.parent)?.parent != function
                || matches!(
                    instruction.opcode,
                    Opcode::LandingPad
                        | Opcode::CatchPad
                        | Opcode::CleanupPad
                        | Opcode::CatchSwitch
                        | Opcode::CatchRet
                        | Opcode::CleanupRet
                )
                || instruction
                    .call_properties()
                    .is_some_and(|properties| !properties.operand_bundles.is_empty())
                || match instruction.result {
                    Some(result) => self.value(result)?.ty == TypeRef::TOKEN,
                    None => false,
                };
        }
        if whole {
            return self.verify_function(function);
        }
        self.verify_use_list_orders()?;
        let cfg = self.control_flow_graph(function)?;
        let mut blocks = HashSet::default();
        for &id in &scope {
            let block_id = self.instruction(id)?.parent;
            if !blocks.insert(block_id) {
                continue;
            }
            let block = self.block(block_id)?;
            let mut past_terminator = false;
            for item in block.items() {
                match item {
                    BlockItem::Instruction(id) => {
                        past_terminator |= self.instruction(*id)?.opcode.is_terminator();
                    }
                    BlockItem::DebugRecord(_) if past_terminator => {
                        return Err(IrError::InvalidDebugRecord);
                    }
                    _ => {}
                }
            }
            let Some(&last) = block.instructions().last() else {
                return Err(IrError::BrokenLink);
            };
            if !self.instruction(last)?.opcode.is_terminator() {
                return Err(IrError::BrokenLink);
            }
            self.verify_block_phis(&cfg, data, block_id)?;
        }
        let dominance = cfg.dominance_info()?;
        for &id in &scope {
            let instruction = self.instruction(id)?;
            if let Some(properties) = instruction.call_properties() {
                self.check_call_attributes(properties, None)?;
            }
            for attachment in self.payloads.metadata(instruction.metadata) {
                self.metadata_node(attachment.node)?
                    .data
                    .as_ref()
                    .ok_or(IrError::InvalidMetadata)?;
            }
            let block_id = instruction.parent;
            let index = self
                .block(block_id)?
                .instructions()
                .iter()
                .position(|&other| other == id)
                .ok_or(IrError::BrokenLink)?;
            self.verify_body_instruction(data, block_id, index, id)?;
            for (index, &slot) in instruction.operands().iter().enumerate() {
                let value = self.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                if !(instruction.opcode == Opcode::Phi && index % 2 == 1
                    || dominance.value_dominates_use(value, slot)?)
                {
                    return Err(IrError::NonDominatingUse);
                }
                self.check_intrinsic_operand_use(
                    slot,
                    value,
                    StorageContractView::default(),
                    false,
                )?;
            }
            if instruction.opcode.is_call_like()
                && let Some(properties) = instruction.call_properties()
            {
                let callee = self
                    .operand(instruction.operands()[0])?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                self.check_special_call_types(properties, callee)?;
            }
            self.check_assume_call(id, StorageContractView::default(), false)?;
        }
        Ok(())
    }

    fn set_operands_checked(
        &mut self,
        assignments: &[(OperandId, ValueId)],
        verify: OperandVerification<'_>,
    ) -> Result<(), IrError> {
        let mut requested = HashMap::default();
        let mut normalized = Vec::new();
        for &(slot, value) in assignments {
            self.operand(slot)?;
            self.value(value)?;
            if let Some(previous) = requested.insert(slot, value) {
                if previous != value {
                    return Err(IrError::ConflictingOperandAssignment);
                }
            } else {
                normalized.push((slot, value));
            }
        }
        let mut changes = Vec::new();
        let mut dependent_roots = HashSet::default();
        for &(slot, value) in &normalized {
            let operand = self.operand(slot)?;
            if operand.value == Some(value) {
                continue;
            }
            match operand.owner {
                OperandOwner::Constant(owner) => {
                    dependent_roots.insert(owner);
                }
                OperandOwner::IndirectSymbol(owner) => {
                    dependent_roots.insert(self.indirect_symbol(owner)?.value);
                }
                _ => {}
            }
            changes.push((slot, operand.value, value));
        }
        let mut unlinked = Vec::new();
        for &(slot, previous, _) in &changes {
            if let Some(previous) = previous {
                unlinked.extend(self.unlink_use_logged(previous, slot));
            }
        }
        for &(slot, _, value) in &changes {
            self.operands.set_value(slot.slot(), Some(value));
            self.link_use(value, slot);
        }
        let previous: HashMap<_, _> = changes
            .iter()
            .map(|&(slot, previous, _)| (slot, previous))
            .collect();
        let validation = (|| {
            let mut instructions = HashSet::default();
            let mut switches = HashMap::default();
            for &(slot, value) in &normalized {
                let scope_preserved = previous.get(&slot).copied().flatten().is_some_and(|old| {
                    self.value_function(old)
                        .ok()
                        .flatten()
                        .is_some_and(|function| {
                            self.value_function(value).ok().flatten() == Some(function)
                        })
                });
                self.check_operand_assignment_impl(
                    slot,
                    value,
                    true,
                    scope_preserved,
                    OperandChecks::Batch(&mut switches),
                )?;
                if !self.defer_instruction_metadata_contracts
                    && self.is_storage_pointer(value)?
                    && let OperandOwner::Instruction(id) = self.operand(slot)?.owner
                {
                    instructions.insert(id);
                }
            }
            for id in instructions {
                self.check_inalloca_call(id, StorageContractView::default(), true)?;
                if let Some(result) = self.instruction(id)?.result
                    && self.is_storage_pointer(result)?
                {
                    self.check_inalloca_users(result, StorageContractView::default())?;
                }
            }
            self.check_dependent_value_uses(dependent_roots)?;
            match verify {
                OperandVerification::Staged => Ok(()),
                OperandVerification::Module => self.verify(),
                OperandVerification::Function(function) => self.verify_function(function),
                OperandVerification::Edit(function, inserted) => {
                    self.verify_function_edit(function, &changes, inserted)
                }
            }
        })();
        if let Err(error) = validation {
            // Undo the links in reverse: the appended uses come off the tails, then the removed
            // ones go back between their old neighbors.
            for &(slot, previous, value) in changes.iter().rev() {
                self.unlink_use(value, slot);
                self.operands.set_value(slot.slot(), previous);
            }
            for removed in unlinked.into_iter().rev() {
                self.relink_use(removed);
            }
            return Err(error);
        }
        if !changes.is_empty() {
            self.discard_use_list_orders();
        }
        Ok(())
    }

    fn check_dependent_value_uses(
        &self,
        roots: impl IntoIterator<Item = ValueId>,
    ) -> Result<(), IrError> {
        self.check_dependent_value_uses_impl(roots, false)
    }

    /// `scope_preserved`: the uses linked the same values, of the same function, before the edit.
    fn check_dependent_value_uses_impl(
        &self,
        roots: impl IntoIterator<Item = ValueId>,
        scope_preserved: bool,
    ) -> Result<(), IrError> {
        let mut pending: Vec<_> = roots.into_iter().collect();
        let mut seen = HashSet::default();
        while let Some(value) = pending.pop() {
            if !seen.insert(value) {
                continue;
            }
            for slot in self.uses(value)? {
                self.check_operand_assignment_impl(
                    slot,
                    value,
                    true,
                    scope_preserved,
                    OperandChecks::Single,
                )?;
                match self.operand(slot)?.owner {
                    OperandOwner::Constant(owner) => pending.push(owner),
                    OperandOwner::IndirectSymbol(owner) => {
                        let symbol = self.indirect_symbol(owner)?;
                        if symbol.kind == IndirectSymbolKind::Alias {
                            pending.push(symbol.value);
                        }
                    }
                    _ => {}
                }
            }
        }
        Ok(())
    }

    /// Disconnect an operand while retaining its slot and owner. This is a
    /// construction/teardown operation: links remain reciprocal, but semantic
    /// verification requires the slot to be filled or its owner erased.
    pub fn clear_operand(&mut self, id: OperandId) -> Result<Option<ValueId>, IrError> {
        let previous = self.operand(id)?.value;
        if let Some(value) = previous {
            self.value(value)?;
            self.discard_use_list_orders();
            self.unlink_use(value, id);
            self.operands.set_value(id.slot(), None);
        }
        Ok(previous)
    }

    /// Disconnect an instruction's inputs without changing any handles.
    pub fn drop_instruction_references(&mut self, id: InstructionId) -> Result<(), IrError> {
        let slots = self.instruction(id)?.operands().to_vec();
        for slot in slots {
            self.clear_operand(slot)?;
        }
        Ok(())
    }

    /// Erase a set of instructions, including mutually dependent SSA cycles.
    /// Every result use must be owned by an instruction in the set. Repeated
    /// IDs are ignored, and validation precedes all mutation. CFG/PHI repair
    /// beyond the erased operand links remains the transformation's job.
    pub fn erase_instructions(&mut self, ids: &[InstructionId]) -> Result<(), IrError> {
        let mut selected = HashSet::default();
        let mut ordered = Vec::new();
        for &id in ids {
            self.instruction(id)?;
            if selected.insert(id) {
                ordered.push(id);
            }
        }
        for &id in &ordered {
            if let Some(result) = self.instruction(id)?.result {
                for slot in self.uses(result)? {
                    if !matches!(self.operand(slot)?.owner, OperandOwner::Instruction(user) if selected.contains(&user))
                    {
                        return Err(IrError::LiveUses);
                    }
                }
            }
        }
        for &id in &ordered {
            self.drop_instruction_references(id)?;
        }
        for id in ordered {
            self.erase_instruction(id)?;
        }
        Ok(())
    }

    /// Add a phi incoming value and predecessor as two linked operand slots.
    pub fn append_phi_incoming(
        &mut self,
        phi: InstructionId,
        value: ValueId,
        predecessor: BlockId,
    ) -> Result<[OperandId; 2], IrError> {
        let instruction = self.instruction(phi)?;
        if instruction.opcode != Opcode::Phi {
            return Err(IrError::UnsupportedOpcode);
        }
        let function = self.block(instruction.parent)?.parent;
        if self.block(predecessor)?.parent != function
            || self
                .value_function(value)?
                .is_some_and(|owner| owner != function)
        {
            return Err(IrError::CrossFunction);
        }
        let result = instruction.result.ok_or(IrError::TypeMismatch)?;
        if self.value(result)?.ty != self.value(value)?.ty {
            return Err(IrError::TypeMismatch);
        }
        if !self.defer_instruction_metadata_contracts && self.is_swift_error_value(value)? {
            return Err(IrError::InvalidSwiftError);
        }
        let label = self.block(predecessor)?.value;
        let start = self.instruction(phi)?.operands().len();
        let slots = [0, 1].map(|offset| {
            let id = OperandId::new(self.id, self.operands.len());
            self.operands.push(Some(Operand {
                owner: OperandOwner::Instruction(phi),
                index: start + offset,
                value: None,
            }));
            id
        });
        self.push_instruction_operands(phi, &slots)?;
        self.set_operand(slots[0], value)?;
        self.set_operand(slots[1], label)?;
        Ok(slots)
    }

    /// Remove one phi incoming pair. Remaining operand handles keep their
    /// identity while their operand positions are updated.
    pub fn remove_phi_incoming(
        &mut self,
        phi: InstructionId,
        pair_index: usize,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(phi)?;
        if instruction.opcode != Opcode::Phi {
            return Err(IrError::UnsupportedOpcode);
        }
        let start = pair_index
            .checked_mul(2)
            .ok_or(IrError::InvalidOperandCount)?;
        if instruction.operands().len() <= 2 || start + 1 >= instruction.operands().len() {
            return Err(IrError::InvalidOperandCount);
        }
        let removed = self.drain_instruction_operands(phi, start..start + 2)?;
        for slot in removed {
            if let Some(value) = self
                .operands
                .get(slot.slot())
                .and_then(|operand| operand.value)
            {
                self.unlink_use(value, slot);
            }
            self.operands.set(slot.slot(), None);
        }
        let remaining = self.instruction(phi)?.operands().to_vec();
        for (index, slot) in remaining.into_iter().enumerate() {
            self.operands.get(slot.slot()).ok_or(IrError::BrokenLink)?;
            self.operands.set_index(slot.slot(), index);
        }
        Ok(())
    }

    pub fn replace_all_uses(&mut self, old: ValueId, new: ValueId) -> Result<(), IrError> {
        if self.value(old)?.ty != self.value(new)?.ty {
            return Err(IrError::TypeMismatch);
        }
        if old == new {
            return Ok(());
        }
        let assignments: Vec<_> = self.uses(old)?.map(|slot| (slot, new)).collect();
        self.set_operands(&assignments)
    }

    pub fn erase_instruction(&mut self, id: InstructionId) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        if instruction
            .result
            .is_some_and(|result| !self.values[result.slot()].uses.is_empty())
        {
            return Err(IrError::LiveUses);
        }
        let block = instruction.parent;
        let operands = instruction.operands().to_vec();
        self.discard_use_list_orders();
        for operand in operands {
            if let Some(value) = self
                .operands
                .get(operand.slot())
                .and_then(|operand| operand.value)
            {
                self.unlink_use(value, operand);
            }
            self.operands.set(operand.slot(), None);
        }
        if let Some(result) = self.instructions[id.slot()]
            .as_ref()
            .and_then(|instruction| instruction.result)
        {
            self.values[result.slot()].kind = ValueKind::Erased;
            self.names.remove(&result);
        }
        self.blocks[block.slot()]
            .as_mut()
            .unwrap()
            .instructions
            .retain(|&instruction| instruction != id);
        self.blocks[block.slot()]
            .as_mut()
            .unwrap()
            .items
            .retain(|item| *item != BlockItem::Instruction(id));
        self.instructions[id.slot()] = None;
        Ok(())
    }

    pub fn verify_links(&self) -> Result<(), IrError> {
        self.verify_named_metadata_links()?;
        self.verify_comdat_links()?;
        if self.type_indices.len() != self.named_types.len() {
            return Err(IrError::BrokenLink);
        }
        let mut type_items = HashSet::default();
        for item in &self.items {
            if let ModuleItem::TypeDefinition(id) = item {
                self.named_type(*id)?;
                if !type_items.insert(*id) {
                    return Err(IrError::BrokenLink);
                }
            }
        }
        for (slot, definition) in self.named_types.iter().enumerate() {
            if self.type_indices.get(&definition.name) != Some(&slot)
                || !type_items.contains(&NamedTypeId::new(self.id, slot))
            {
                return Err(IrError::BrokenLink);
            }
        }
        for (name, &value) in &self.global_names {
            if self.value_name(value)?.and_then(super::ValueName::as_bytes) != Some(name.as_slice())
                || !matches!(
                    self.value(value)?.kind,
                    ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_)
                )
            {
                return Err(IrError::BrokenLink);
            }
        }
        for (&value, name) in &self.names {
            if matches!(
                self.values[value.slot()].kind,
                ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_)
            ) && let super::ValueName::Named(name) = name
                && self.global_names.get(name) != Some(&value)
            {
                return Err(IrError::BrokenLink);
            }
        }
        let mut record_items = HashSet::default();
        for (slot, block) in self.blocks.iter().enumerate() {
            let Some(block) = block else {
                continue;
            };
            let id = BlockId::new(self.id, slot);
            let instructions = block.items.iter().filter_map(|item| {
                if let BlockItem::Instruction(id) = item {
                    Some(*id)
                } else {
                    None
                }
            });
            if !instructions.eq(block.instructions.iter().copied()) {
                return Err(IrError::BrokenLink);
            }
            for item in &block.items {
                if let BlockItem::DebugRecord(record) = item
                    && (self.debug_record(*record)?.parent != id || !record_items.insert(*record))
                {
                    return Err(IrError::BrokenLink);
                }
            }
        }
        for (slot, record) in self.debug_records.iter().enumerate() {
            if record.is_some() && !record_items.contains(&DebugRecordId::new(self.id, slot)) {
                return Err(IrError::BrokenLink);
            }
        }
        let mut listed = vec![0u32; self.operands.len()];
        for (slot, value) in self.values.iter().enumerate() {
            if value.kind == ValueKind::Erased {
                if !value.uses.is_empty() {
                    return Err(IrError::BrokenLink);
                }
                continue;
            }
            let id = ValueId::new(self.id, slot);
            self.walk_checked_use_list(value.uses, |use_id, operand| {
                if operand.value != Some(id) {
                    return Err(IrError::BrokenLink);
                }
                // Each use list entry points back at its value (above), so an operand appears only
                // in its value's list: counting entries per operand checks "exactly once" without
                // scanning a long use list per operand.
                listed[use_id.slot()] += 1;
                Ok(())
            })?;
        }
        for (slot, operand) in self.operands.iter().enumerate() {
            let Some(operand) = operand else { continue };
            let id = OperandId::new(self.id, slot);
            match operand.owner {
                OperandOwner::Instruction(owner) => {
                    if self.instruction(owner)?.operands().get(operand.index) != Some(&id) {
                        return Err(IrError::BrokenLink);
                    }
                }
                OperandOwner::DebugRecord(owner) => {
                    if self.debug_record(owner)?.operands.get(operand.index) != Some(&id) {
                        return Err(IrError::BrokenLink);
                    }
                }
                OperandOwner::Global(owner) => {
                    if operand.index != 0 || self.global(owner)?.initializer != Some(id) {
                        return Err(IrError::BrokenLink);
                    }
                }
                OperandOwner::Function(owner) => {
                    if self
                        .function(owner)?
                        .data
                        .get(operand.index)
                        .map(|data| data.operand)
                        != Some(id)
                    {
                        return Err(IrError::BrokenLink);
                    }
                }
                OperandOwner::IndirectSymbol(owner) => {
                    if operand.index != 0 || self.indirect_symbol(owner)?.target != id {
                        return Err(IrError::BrokenLink);
                    }
                }
                OperandOwner::Metadata(owner) => {
                    let node = self.metadata_node(owner)?;
                    let field = match node.data.as_ref().ok_or(IrError::InvalidMetadata)? {
                        MetadataNodeData::Tuple { operands, .. } => operands.get(operand.index),
                        MetadataNodeData::Specialized { fields, .. } => {
                            fields.get(operand.index).map(|(_, value)| value)
                        }
                    };
                    if !matches!(field, Some(MetadataValue::TypedValue { operand: slot, .. }) if *slot == id)
                    {
                        return Err(IrError::BrokenLink);
                    }
                }
                OperandOwner::MetadataAsValue(owner) => {
                    if operand.index != 0
                        || !matches!(self.metadata_as_value(owner)?.data, MetadataAsValueData::Value { operand: slot, .. } if slot == id)
                    {
                        return Err(IrError::BrokenLink);
                    }
                }
                OperandOwner::Constant(owner) => {
                    let slots = self
                        .value(owner)?
                        .constant()
                        .ok_or(IrError::BrokenLink)?
                        .operands();
                    if slots.get(operand.index) != Some(&id) {
                        return Err(IrError::BrokenLink);
                    }
                }
            }
            if operand.value.is_some() && listed[slot] != 1 {
                return Err(IrError::BrokenLink);
            }
        }
        Ok(())
    }

    /// Validate the initialized property schema for one instruction.
    fn verify_instruction_data(
        &self,
        instruction: InstructionRef<'_>,
        allow_pending_metadata: bool,
    ) -> Result<(), IrError> {
        self.check_instruction_metadata_contracts(
            instruction,
            instruction.metadata(),
            allow_pending_metadata,
        )?;
        if !self.defer_instruction_metadata_contracts {
            self.read_noalias_scope_declaration(instruction, allow_pending_metadata, None)?;
        }
        // The other kinds' data is small; a call's is not copied for this.
        if instruction.opcode.is_call_like() && instruction.call_properties().is_some() {
            return self.verify_call_signature(instruction);
        }
        let data = instruction.data();
        if std::mem::discriminant(&data)
            != std::mem::discriminant(&Self::default_instruction_data(&instruction.opcode))
        {
            return Err(IrError::InvalidInstructionData);
        }
        match (&instruction.opcode, &data) {
            (
                Opcode::Add
                | Opcode::Sub
                | Opcode::Mul
                | Opcode::Shl
                | Opcode::UDiv
                | Opcode::SDiv
                | Opcode::LShr
                | Opcode::AShr
                | Opcode::Or,
                InstructionData::IntegerArithmetic(flags),
            ) if valid_integer_flags(&instruction.opcode, *flags) => {}
            (Opcode::ICmp, InstructionData::IntegerCompare(Some(_))) => {}
            (Opcode::FCmp, InstructionData::FloatingCompare(Some(_))) => {}
            (Opcode::FCmp, _) => return Err(IrError::InvalidPredicate),
            (
                Opcode::FNeg
                | Opcode::FAdd
                | Opcode::FSub
                | Opcode::FMul
                | Opcode::FDiv
                | Opcode::FRem,
                InstructionData::FloatingArithmetic(_),
            ) => {}
            (
                Opcode::FNeg
                | Opcode::FAdd
                | Opcode::FSub
                | Opcode::FMul
                | Opcode::FDiv
                | Opcode::FRem,
                _,
            ) => return Err(IrError::InvalidFlags),
            (
                Opcode::Trunc
                | Opcode::ZExt
                | Opcode::SExt
                | Opcode::FPTrunc
                | Opcode::FPExt
                | Opcode::FPToUI
                | Opcode::FPToSI
                | Opcode::UIToFP
                | Opcode::SIToFP
                | Opcode::IntToPtr
                | Opcode::PtrToInt
                | Opcode::PtrToAddr
                | Opcode::BitCast
                | Opcode::AddrSpaceCast,
                InstructionData::Cast(properties),
            ) if valid_cast_flags(&instruction.opcode, properties.flags)
                && valid_cast_fast_math(&instruction.opcode, properties.fast_math) => {}
            (Opcode::Select, InstructionData::Select(flags))
                if *flags == FastMathFlags::default()
                    || instruction.result.is_some_and(|result| {
                        self.value(result).is_ok_and(|value| {
                            supports_fast_math_type(&self.types, &self.types[value.ty])
                        })
                    }) => {}
            (Opcode::Select, _) => return Err(IrError::InvalidFlags),
            (Opcode::Phi, InstructionData::Phi(flags))
                if *flags == FastMathFlags::default()
                    || instruction.result.is_some_and(|result| {
                        self.value(result).is_ok_and(|value| {
                            supports_fast_math_type(&self.types, &self.types[value.ty])
                        })
                    }) => {}
            (Opcode::Phi, _) => return Err(IrError::InvalidFlags),
            (
                Opcode::Trunc
                | Opcode::ZExt
                | Opcode::SExt
                | Opcode::FPTrunc
                | Opcode::FPExt
                | Opcode::FPToUI
                | Opcode::FPToSI
                | Opcode::UIToFP
                | Opcode::SIToFP
                | Opcode::IntToPtr
                | Opcode::PtrToInt
                | Opcode::PtrToAddr
                | Opcode::BitCast
                | Opcode::AddrSpaceCast,
                _,
            ) => return Err(IrError::InvalidFlags),
            (Opcode::ICmp, _) => return Err(IrError::InvalidPredicate),
            (Opcode::GetElementPtr, InstructionData::GetElementPtr(Some(properties))) => {
                if properties.inrange.is_some() {
                    return Err(IrError::InvalidGep);
                }
                self.verify_gep_path(properties, instruction.operands())?;
                let base = self
                    .operand(instruction.operands()[0])?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                let (address_space, mut shape) =
                    gep_pointer_shape(&self.types, self.value_type(base)?)
                        .ok_or(IrError::InvalidGep)?;
                for &slot in instruction.operands().iter().skip(1) {
                    let index = self.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                    if let Some(index_shape) =
                        gep_integer_shape(&self.types, self.value_type(index)?)
                            .ok_or(IrError::InvalidGep)?
                    {
                        if shape.is_some_and(|shape| shape != index_shape) {
                            return Err(IrError::InvalidGep);
                        }
                        shape = Some(index_shape);
                    }
                }
                let pointer = Type::Pointer { address_space };
                let result = instruction.result.ok_or(IrError::BrokenLink)?;
                let result_type = self.value_type(result)?;
                let expected = match shape {
                    Some((count, scalable)) => matches!(
                        result_type,
                        Type::Vector { count: lanes, scalable: lanes_scalable, element }
                            if *lanes == count
                                && *lanes_scalable == scalable
                                && self.types[*element] == pointer
                    ),
                    None => *result_type == pointer,
                };
                if !expected {
                    return Err(IrError::TypeMismatch);
                }
            }
            (Opcode::GetElementPtr, _) => return Err(IrError::InvalidGep),
            (
                Opcode::ExtractValue | Opcode::InsertValue,
                InstructionData::AggregateIndices(Some(indices)),
            ) if !indices.is_empty() => {}
            (Opcode::ExtractValue | Opcode::InsertValue, _) => {
                return Err(IrError::InvalidAggregateIndex);
            }
            (Opcode::Alloca, InstructionData::Alloca(Some(properties))) => {
                if properties
                    .alignment
                    .is_some_and(|align| !valid_alignment(align))
                    || matches!(
                        self.types[properties.allocated_type],
                        Type::Void
                            | Type::Label
                            | Type::Metadata
                            | Type::Token
                            | Type::Function { .. }
                    )
                    || instruction.result.is_none_or(|id| {
                        !self.value(id).is_ok_and(|value| {
                            self.types[value.ty]
                                == (Type::Pointer {
                                    address_space: properties.address_space,
                                })
                        })
                    })
                {
                    return Err(IrError::InvalidAlloca);
                }
            }
            (Opcode::Alloca, _) => return Err(IrError::InvalidAlloca),
            (Opcode::Load | Opcode::Store, InstructionData::Memory(properties)) => {
                self.check_memory_properties(instruction, *properties)?;
            }
            (Opcode::Fence, InstructionData::Fence(Some(properties))) => {
                self.check_fence_properties(*properties)?
            }
            (Opcode::CmpXchg, InstructionData::CmpXchg(Some(properties))) => {
                self.check_cmpxchg_properties(instruction, *properties)?
            }
            (Opcode::AtomicRmw, InstructionData::AtomicRmw(Some(properties))) => {
                self.check_atomic_rmw_properties(instruction, *properties)?
            }
            (Opcode::Fence | Opcode::CmpXchg | Opcode::AtomicRmw, _) => {
                return Err(IrError::InvalidAtomic);
            }
            (Opcode::Call | Opcode::Invoke | Opcode::CallBr, _) => {
                return Err(IrError::InvalidCall);
            }
            (Opcode::LandingPad, InstructionData::LandingPad(Some(properties))) => {
                if properties.clauses.len() != instruction.operands().len()
                    || !properties.cleanup && properties.clauses.is_empty()
                {
                    return Err(IrError::InvalidException);
                }
            }
            (Opcode::LandingPad, _) => return Err(IrError::InvalidException),
            (Opcode::CatchSwitch, InstructionData::CatchSwitch(Some(properties))) => {
                if instruction.operands().len() < if properties.unwind_to_caller { 2 } else { 3 } {
                    return Err(IrError::InvalidException);
                }
            }
            (Opcode::CatchSwitch, _) => return Err(IrError::InvalidException),
            (_, InstructionData::Plain) => {}
            (_, InstructionData::IntegerArithmetic(_)) => {
                return Err(IrError::InvalidFlags);
            }
            _ => return Err(IrError::BrokenLink),
        }
        Ok(())
    }

    /// Check complete operand links and the supported opcode contracts.
    pub fn verify(&self) -> Result<(), IrError> {
        self.verify_links()?;
        self.verify_noalias_scope_intrinsic_signatures()?;
        for (function, data) in self.functions() {
            self.check_intrinsic_immediate_parameters(function, self.value_name(data.value)?)?;
        }
        if self
            .attribute_groups
            .iter()
            .any(|group| group.attributes.is_none())
        {
            return Err(IrError::InvalidAttribute);
        }
        if self
            .comdats
            .iter()
            .any(|comdat| comdat.selection_kind.is_none())
        {
            return Err(IrError::InvalidComdat);
        }
        // Each distinct type once: every failure is the same error.
        let mut checked = HashSet::default();
        for ty in self
            .values
            .iter()
            .filter(|value| value.kind != ValueKind::Erased)
            .map(|value| value.ty)
            .chain(
                self.named_types
                    .iter()
                    .filter_map(|definition| definition.body),
            )
            .chain(
                self.globals
                    .iter()
                    .flatten()
                    .map(|global| global.value_type),
            )
            .chain(
                self.indirect_symbols
                    .iter()
                    .flatten()
                    .map(|symbol| symbol.value_type),
            )
            .chain(
                self.inline_asm
                    .iter()
                    .map(|assembly| assembly.function_type),
            )
            .chain(
                self.functions
                    .iter()
                    .flatten()
                    .map(|function| function.return_type),
            )
            .chain(
                self.functions
                    .iter()
                    .flatten()
                    .flat_map(|function| function.data.iter().map(|data| data.ty)),
            )
        {
            if checked.insert(ty) {
                self.validate_type(&self.types[ty])
                    .map_err(|_| IrError::InvalidType)?;
            }
        }
        self.verify_type_annotations()?;
        self.check_attribute_uses(None)?;
        for entry in &self.summaries {
            self.check_summary_definition(
                entry.definition.as_ref().ok_or(IrError::InvalidSummary)?,
                true,
            )?;
        }
        self.verify_use_list_orders()?;
        for record in self.debug_records.iter().flatten() {
            if record.operands.len() != record.kind.argument_count() {
                return Err(IrError::InvalidDebugRecord);
            }
            for &slot in &record.operands {
                self.check_installed_operand(
                    slot,
                    self.operand(slot)?.value.ok_or(IrError::BrokenLink)?,
                )?;
            }
        }
        for (slot, wrapper) in self.metadata_values.iter().enumerate() {
            let Some(wrapper) = wrapper else { continue };
            let id = MetadataAsValueId::new(self.id, slot);
            if self.value(wrapper.value)?.kind != ValueKind::MetadataAsValue(id)
                || self.value(wrapper.value)?.ty != TypeRef::METADATA
            {
                return Err(IrError::BrokenLink);
            }
            if let Some(scope) = wrapper.scope {
                self.function(scope)?;
            }
            match &wrapper.data {
                MetadataAsValueData::Node(node) => {
                    self.metadata_node(*node)?
                        .data
                        .as_ref()
                        .ok_or(IrError::InvalidMetadata)?;
                }
                MetadataAsValueData::Value { operand, .. } => {
                    self.check_installed_operand(
                        *operand,
                        self.operand(*operand)?.value.ok_or(IrError::BrokenLink)?,
                    )?;
                }
                _ => {}
            }
        }
        // The module items defining each metadata node, counted once rather than per node.
        let mut definitions: HashMap<MetadataId, usize> = HashMap::default();
        for item in &self.items {
            if let ModuleItem::Metadata(node) = *item {
                *definitions.entry(node).or_default() += 1;
            }
        }
        for node in &self.metadata_nodes {
            let data = node.data.as_ref().ok_or(IrError::InvalidMetadata)?;
            data.validate_debug(node.distinct)?;
            if let Some(number) = node.number {
                let id = self
                    .metadata_numbers
                    .get(&number)
                    .ok_or(IrError::InvalidMetadata)?;
                if definitions.get(id) != Some(&1) {
                    return Err(IrError::InvalidMetadata);
                }
            }
            for value in data.values() {
                match value {
                    MetadataValue::Node(id) => {
                        self.metadata_node(*id)?
                            .data
                            .as_ref()
                            .ok_or(IrError::InvalidMetadata)?;
                    }
                    MetadataValue::TypedValue { operand, ty } => {
                        self.validate_type(&self.types[*ty])
                            .map_err(|_| IrError::InvalidType)?;
                        self.check_installed_operand(
                            *operand,
                            self.operand(*operand)?.value.ok_or(IrError::BrokenLink)?,
                        )?;
                    }
                    _ => {}
                }
            }
        }
        for named in self.named_metadata.iter().flatten() {
            for &id in &named.operands {
                self.metadata_node(id)?
                    .data
                    .as_ref()
                    .ok_or(IrError::InvalidMetadata)?;
                self.check_metadata_attachment_scope(id, None)?;
            }
        }
        self.verify_metadata_classes()?;
        self.check_metadata_scopes()?;
        self.check_module_flags()?;
        for global in self.globals.iter().flatten() {
            let ty = self
                .resolve_type(&self.types[global.value_type])
                .map_err(|_| IrError::InvalidType)?;
            if matches!(
                ty,
                Type::Void
                    | Type::Label
                    | Type::Metadata
                    | Type::Token
                    | Type::Function { .. }
                    | Type::X86Amx
            ) || ty
                .target_extension_info()
                .is_some_and(|info| !info.can_be_global)
                || self
                    .contains_scalable_type(&self.types[global.value_type])
                    .map_err(|_| IrError::InvalidType)?
            {
                return Err(IrError::InvalidType);
            }
            for attachment in &global.metadata {
                self.metadata_node(attachment.node)?
                    .data
                    .as_ref()
                    .ok_or(IrError::InvalidMetadata)?;
            }
        }
        for instruction in self
            .instructions
            .iter()
            .flatten()
            .map(|i| self.instruction_ref(i))
        {
            for attachment in self.payloads.metadata(instruction.metadata) {
                self.metadata_node(attachment.node)?
                    .data
                    .as_ref()
                    .ok_or(IrError::InvalidMetadata)?;
            }
        }
        for (slot, value) in self.values.iter().enumerate() {
            let value = self.value_ref(value);
            if value.kind == ValueKind::Constant {
                let ty = self
                    .resolve_type(&self.types[value.ty])
                    .map_err(|_| IrError::InvalidType)?;
                if !ty.is_first_class() || matches!(ty, Type::Label) {
                    return Err(IrError::InvalidConstant);
                }
            }
            if value.kind == ValueKind::Constant
                && !value.constant().is_some_and(|constant| {
                    self.constant_fits_type(constant, &self.types[value.ty])
                })
            {
                return Err(IrError::InvalidConstant);
            }
            if let Some(Constant::Aggregate(elements)) = value.constant() {
                let owner = ValueId::new(self.id, slot);
                self.aggregate_shape(&self.types[value.ty], elements.len())?;
                for &element in elements {
                    if self.operand(element)?.owner != OperandOwner::Constant(owner) {
                        return Err(IrError::BrokenLink);
                    }
                    self.check_installed_constant_operand(element)?;
                }
            }
            if let Some(Constant::GetElementPtr {
                properties,
                operands,
            }) = value.constant()
            {
                if operands.is_empty()
                    || properties
                        .inrange
                        .as_ref()
                        .is_some_and(|inrange| !inrange.valid_for_indices(operands.len() - 1))
                {
                    return Err(IrError::InvalidGep);
                }
                let owner = ValueId::new(self.id, slot);
                for &operand in operands {
                    if self.operand(operand)?.owner != OperandOwner::Constant(owner) {
                        return Err(IrError::BrokenLink);
                    }
                    self.check_installed_operand(
                        operand,
                        self.operand(operand)?.value.ok_or(IrError::BrokenLink)?,
                    )?;
                }
                self.verify_gep_path(properties, operands)?;
                if operands.len() > 1
                    && !self
                        .is_type_sized(&self.types[properties.source_element_type])
                        .map_err(|_| IrError::InvalidType)?
                {
                    return Err(IrError::UnsizedType);
                }
            }
            if let Some(Constant::Cast { operand, .. } | Constant::Splat(operand)) =
                value.constant()
            {
                let owner = ValueId::new(self.id, slot);
                if self.operand(*operand)?.owner != OperandOwner::Constant(owner) {
                    return Err(IrError::BrokenLink);
                }
                self.check_installed_constant_operand(*operand)?;
            }
            if let Some(Constant::VectorOperation { opcode, operands }) = value.constant() {
                let owner = ValueId::new(self.id, slot);
                let mut values = Vec::new();
                for &operand in operands {
                    if self.operand(operand)?.owner != OperandOwner::Constant(owner) {
                        return Err(IrError::BrokenLink);
                    }
                    let linked = self.operand(operand)?.value.ok_or(IrError::BrokenLink)?;
                    self.check_installed_operand(operand, linked)?;
                    values.push(linked);
                }
                self.check_vector_constant_operands(&self.types[value.ty], *opcode, &values)?;
            }
            if let Some(Constant::SymbolModifier { operand, .. }) = value.constant() {
                let owner = ValueId::new(self.id, slot);
                if self.operand(*operand)?.owner != OperandOwner::Constant(owner) {
                    return Err(IrError::BrokenLink);
                }
                self.check_installed_operand(
                    *operand,
                    self.operand(*operand)?.value.ok_or(IrError::BrokenLink)?,
                )?;
            }
            if let Some(Constant::PtrAuth(operands)) = value.constant() {
                let owner = ValueId::new(self.id, slot);
                let mut values = Vec::new();
                for &operand in operands {
                    if self.operand(operand)?.owner != OperandOwner::Constant(owner) {
                        return Err(IrError::BrokenLink);
                    }
                    let linked = self.operand(operand)?.value.ok_or(IrError::BrokenLink)?;
                    self.check_installed_operand(operand, linked)?;
                    values.push(linked);
                }
                self.check_ptrauth_operands(&values)?;
            }
            if let Some(Constant::Binary {
                opcode,
                flags,
                operands,
            }) = value.constant()
            {
                if !integer_type(&self.types, &self.types[value.ty])
                    || !matches!(
                        opcode,
                        Opcode::Add | Opcode::Sub | Opcode::Mul | Opcode::Shl | Opcode::Xor
                    )
                    || !valid_integer_flags(opcode, *flags)
                {
                    return Err(IrError::InvalidConstant);
                }
                let owner = ValueId::new(self.id, slot);
                for &operand in operands {
                    if self.operand(operand)?.owner != OperandOwner::Constant(owner) {
                        return Err(IrError::BrokenLink);
                    }
                    self.check_installed_operand(
                        operand,
                        self.operand(operand)?.value.ok_or(IrError::BrokenLink)?,
                    )?;
                }
            }
            if let Some(Constant::BlockAddress(operands) | Constant::Compare { operands, .. }) =
                value.constant()
            {
                let owner = ValueId::new(self.id, slot);
                for &operand in operands {
                    if self.operand(operand)?.owner != OperandOwner::Constant(owner) {
                        return Err(IrError::BrokenLink);
                    }
                    self.check_installed_operand(
                        operand,
                        self.operand(operand)?.value.ok_or(IrError::BrokenLink)?,
                    )?;
                }
            }
        }
        for (_, global) in self.globals() {
            self.check_global_properties(
                global.properties(),
                global.initializer.is_some(),
                &self.types[global.value_type],
                global.constant,
            )?;
            if *self.value_type(global.value)?
                != (Type::Pointer {
                    address_space: global.properties.address_space,
                })
            {
                return Err(IrError::TypeMismatch);
            }
            if global
                .alignment
                .is_some_and(|align| !valid_alignment(align))
            {
                return Err(IrError::InvalidAlignment);
            }
            if let Some(slot) = global.initializer {
                self.check_installed_operand(
                    slot,
                    self.operand(slot)?.value.ok_or(IrError::BrokenLink)?,
                )?;
            }
        }
        for (_, symbol) in self.indirect_symbols() {
            self.check_indirect_symbol_properties(symbol.kind, &symbol.properties)?;
            if !matches!(self.value(symbol.value)?.kind, ValueKind::IndirectSymbol(_))
                || symbol.kind == IndirectSymbolKind::IFunc
                    && symbol.properties.thread_local.is_some()
            {
                return Err(IrError::InvalidIndirectSymbol);
            }
            self.check_installed_operand(
                symbol.target,
                self.operand(symbol.target)?
                    .value
                    .ok_or(IrError::BrokenLink)?,
            )?;
        }
        self.check_ifunc_resolvers(false)?;
        self.check_aliases(false)?;
        for (function_id, function) in self.functions() {
            self.verify_function_definition(function_id, function)?;
        }
        self.verify_intrinsic_uses()?;
        self.verify_special_function_types()?;
        self.verify_assumptions()?;
        Ok(())
    }

    /// The use-list orders agree with the uses of their values.
    fn verify_use_list_orders(&self) -> Result<(), IrError> {
        for (slot, order) in self.use_list_orders.iter().enumerate() {
            let id = UseListOrderId::new(self.id, slot);
            if self.use_list_order_is_active(id)? {
                let target = order.target.ok_or(IrError::InvalidUseListOrder)?;
                let value = self.use_list_target_value(target)?;
                if !Self::valid_use_list_indices(&order.indices)
                    || order.indices.len() != self.ordinary_uses(value)?.len()
                {
                    return Err(IrError::InvalidUseListOrder);
                }
            }
        }
        Ok(())
    }

    /// The checks of [`Module::verify`] on one function's signature and body.
    fn verify_function_definition(
        &self,
        function_id: FunctionId,
        function: &Function,
    ) -> Result<(), IrError> {
        self.verify_preallocated_function(function_id, StorageContractView::default())?;
        if !self
            .resolve_type(&self.types[function.return_type])
            .map_err(|_| IrError::InvalidType)?
            .is_valid_return_type()
        {
            return Err(IrError::InvalidType);
        }
        for &argument in function.arguments() {
            if !self
                .resolve_type(self.value_type(argument)?)
                .map_err(|_| IrError::InvalidType)?
                .is_first_class()
            {
                return Err(IrError::InvalidType);
            }
        }
        if *self.value_type(function.value)?
            != (Type::Pointer {
                address_space: function.properties.address_space,
            })
        {
            return Err(IrError::TypeMismatch);
        }
        // A stripped definition keeps the properties of a definition.
        let declaration = function.declaration && !function.definition_stripped;
        self.check_function_properties(declaration, &function.properties)?;
        if function.argument_attributes.len() != function.arguments.len() {
            return Err(IrError::BrokenLink);
        }
        for data in function.data() {
            self.check_operand_assignment(
                data.operand,
                self.operand(data.operand)?
                    .value
                    .ok_or(IrError::BrokenLink)?,
            )?;
        }
        for attachment in function.metadata() {
            self.metadata_node(attachment.node)?
                .data
                .as_ref()
                .ok_or(IrError::InvalidMetadata)?;
        }
        for &group in function.attribute_groups() {
            self.attribute_group(group)?;
        }
        if function.declaration {
            // The blocks of a stripped definition are the labels a `blockaddress` names.
            if !function.blocks().is_empty() && !function.definition_stripped {
                return Err(IrError::InvalidDeclaration);
            }
            return Ok(());
        }
        if function.blocks().is_empty() {
            return Err(IrError::InvalidDeclaration);
        }
        for &block_id in function.blocks() {
            let block = self.block(block_id)?;
            if block.parent != function_id {
                return Err(IrError::BrokenLink);
            }
            let mut past_terminator = false;
            for item in block.items() {
                match item {
                    BlockItem::Instruction(id) => {
                        past_terminator |= self.instruction(*id)?.opcode.is_terminator();
                    }
                    BlockItem::DebugRecord(_) if past_terminator => {
                        return Err(IrError::InvalidDebugRecord);
                    }
                    _ => {}
                }
            }
            let Some(&last) = block.instructions().last() else {
                return Err(IrError::BrokenLink);
            };
            if !self.instruction(last)?.opcode.is_terminator() {
                return Err(IrError::BrokenLink);
            }
            for (index, &id) in block.instructions().iter().enumerate() {
                self.verify_body_instruction(function, block_id, index, id)?;
            }
        }
        let cfg = self.control_flow_graph(function_id)?;
        for &block_id in cfg.blocks() {
            self.verify_block_phis(&cfg, function, block_id)?;
        }
        self.verify_exception_pads(function_id)?;
        self.verify_dominance(&cfg)?;
        self.verify_convergence(&cfg)?;
        Ok(())
    }

    /// The checks of [`Module::verify_function_definition`] on one instruction of a block.
    fn verify_body_instruction(
        &self,
        function: &Function,
        block_id: BlockId,
        index: usize,
        id: InstructionId,
    ) -> Result<(), IrError> {
        let block = self.block(block_id)?;
        let instruction = self.instruction(id)?;
        let form = self.instruction_form(id)?;
        self.verify_instruction_sizedness(instruction)?;
        self.verify_instruction_data(instruction, false)?;
        // Calls also inspect the callee and stores check for a missing
        // address. Keep these errors at the same point even in a module
        // without swifterror. Hypothetical edits always run the full check.
        if self.storage_seen.swift_error
            || instruction.opcode.is_call_like()
            || instruction.opcode == Opcode::Store
        {
            self.check_swift_error_instruction(id, StorageContractView::default(), false)?;
        } else {
            debug_assert_eq!(
                self.check_swift_error_instruction(id, StorageContractView::default(), false),
                Ok(())
            );
        }
        self.check_inalloca_call(id, StorageContractView::default(), false)?;
        self.check_preallocated_call(id, StorageContractView::default(), false)?;
        if instruction.parent != block_id
            || (instruction.opcode.is_terminator() && index + 1 != block.instructions().len())
        {
            return Err(IrError::BrokenLink);
        }
        if matches!(form, InstructionForm::ReturnVoid) && function.return_type != TypeRef::VOID {
            return Err(IrError::TypeMismatch);
        }
        let mut checks = InstructionChecks {
            form: Some((id, form)),
            ..Default::default()
        };
        for &operand in instruction.operands() {
            self.check_operand_type(
                operand,
                self.operand(operand)?.value.ok_or(IrError::BrokenLink)?,
                OperandChecks::InOrder(&mut checks),
            )?;
        }
        Ok(())
    }

    /// The checks of [`Module::verify_function_definition`] on the place of a block in the CFG
    /// and on its PHIs.
    fn verify_block_phis(
        &self,
        cfg: &ControlFlowGraph<'_>,
        function: &Function,
        block_id: BlockId,
    ) -> Result<(), IrError> {
        {
            let block = self.block(block_id)?;
            let predecessors = cfg.predecessors(block_id)?;
            if function.blocks().first() == Some(&block_id) && !predecessors.is_empty() {
                return Err(IrError::InvalidEntryBlock);
            }
            if function.blocks().first() == Some(&block_id) {
                self.check_entry_block_constraints(block_id)?;
            }
            let mut past_phis = false;
            // The edges into the block by source, counted at its first PHI, and those of one PHI.
            let mut incoming_edges = HashMap::<BlockId, usize>::default();
            let mut incoming = HashMap::<BlockId, usize>::default();
            let mut incoming_values = HashMap::default();
            for &id in block.instructions() {
                let instruction = self.instruction(id)?;
                if instruction.opcode != Opcode::Phi {
                    past_phis = true;
                    continue;
                }
                if past_phis {
                    return Err(IrError::InvalidPhi);
                }
                if incoming_edges.is_empty() {
                    for &predecessor in predecessors {
                        *incoming_edges.entry(predecessor).or_default() += 1;
                    }
                }
                incoming.clear();
                incoming_values.clear();
                for pair in instruction.operands().chunks_exact(2) {
                    let value = self.operand(pair[1])?.value.ok_or(IrError::BrokenLink)?;
                    let ValueKind::Block(predecessor) = self.value(value)?.kind else {
                        return Err(IrError::InvalidPhi);
                    };
                    let incoming_value = self.operand(pair[0])?.value.ok_or(IrError::BrokenLink)?;
                    if let Some(previous) = incoming_values.insert(predecessor, incoming_value)
                        && !self.same_value(previous, incoming_value)?
                    {
                        return Err(IrError::InvalidPhi);
                    }
                    *incoming.entry(predecessor).or_default() += 1;
                }
                if incoming != incoming_edges {
                    return Err(IrError::InvalidPhi);
                }
            }
        }
        Ok(())
    }

    /// The whole module, or what an edit inside one function can change.
    pub(super) fn verify_scope(&self, function: Option<FunctionId>) -> Result<(), IrError> {
        match function {
            Some(function) => self.verify_function(function),
            None => self.verify(),
        }
    }

    /// Verify what an edit inside `function` can change: the checks of [`Module::verify`] on the
    /// function's body (instruction contracts, PHIs, dominance, exception pads, convergence), on
    /// its instructions' and debug records' operands (intrinsic uses, special calls, assumptions,
    /// call attributes, metadata attachments), and the use-list orders, as the uses of values
    /// change. It takes time in the size of the function, not of the module. What an edit of the
    /// function's body cannot change is not checked: the types, the constants, the globals, the
    /// metadata graph, the other functions and the links between the arenas.
    pub fn verify_function(&self, function: FunctionId) -> Result<(), IrError> {
        let data = self.function(function)?;
        self.verify_use_list_orders()?;
        for &block in data.blocks() {
            for item in self.block(block)?.items() {
                match item {
                    BlockItem::DebugRecord(record) => {
                        let record = self.debug_record(*record)?;
                        if record.operands.len() != record.kind.argument_count() {
                            return Err(IrError::InvalidDebugRecord);
                        }
                        for &slot in &record.operands {
                            self.check_operand_assignment(
                                slot,
                                self.operand(slot)?.value.ok_or(IrError::BrokenLink)?,
                            )?;
                        }
                    }
                    BlockItem::Instruction(id) => {
                        let instruction = self.instruction(*id)?;
                        if let Some(properties) = instruction.call_properties() {
                            self.check_call_attributes(properties, None)?;
                        }
                        for attachment in self.payloads.metadata(instruction.metadata) {
                            self.metadata_node(attachment.node)?
                                .data
                                .as_ref()
                                .ok_or(IrError::InvalidMetadata)?;
                        }
                    }
                }
            }
        }
        self.verify_function_definition(function, data)?;
        for &block in data.blocks() {
            for item in self.block(block)?.items() {
                let slots = match item {
                    BlockItem::DebugRecord(record) => &self.debug_record(*record)?.operands,
                    BlockItem::Instruction(id) => self.instruction(*id)?.operands(),
                };
                for &slot in slots {
                    if let Some(value) = self.operand(slot)?.value {
                        self.check_intrinsic_operand_use(
                            slot,
                            value,
                            StorageContractView::default(),
                            false,
                        )?;
                    }
                }
            }
        }
        for &block in data.blocks() {
            for &id in self.block(block)?.instructions() {
                let instruction = self.instruction(id)?;
                if instruction.opcode.is_call_like()
                    && let Some(properties) = instruction.call_properties()
                {
                    let callee = self
                        .operand(instruction.operands()[0])?
                        .value
                        .ok_or(IrError::BrokenLink)?;
                    self.check_special_call_types(properties, callee)?;
                }
            }
        }
        for &block in data.blocks() {
            for &id in self.block(block)?.instructions() {
                self.check_assume_call(id, StorageContractView::default(), false)?;
            }
        }
        Ok(())
    }
}

/// What [`Module::set_operands_checked`] verifies before it commits.
#[derive(Clone, Copy)]
enum OperandVerification<'a> {
    /// The operand contracts alone: the graph may be under construction.
    Staged,
    /// The whole module.
    Module,
    /// One function, whose instructions own the operands.
    Function(FunctionId),
    /// One function that was valid before these instructions were inserted into it and the
    /// operands were assigned: what the insertions and assignments can change.
    Edit(FunctionId, &'a [InstructionId]),
}

/// The element types of an aggregate type: all one type, or one per field.
enum AggregateShape<'a> {
    Uniform(TypeRef),
    Fields(&'a [TypeRef]),
}
