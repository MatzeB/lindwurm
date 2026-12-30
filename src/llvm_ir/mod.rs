//! Module-owned LLVM IR with typed values, operand links, and reverse uses.
//!
//! ```
//! use llparse::{llvm_ir::{Constant, InstructionData, Module, Opcode, Type}, llvm_print};
//!
//! let mut module = Module::new();
//! let function = module.add_function_with_type("id", Type::Integer(32))?;
//! let argument = module.add_argument(function, Type::Integer(32), Some("x".into()))?;
//! let entry = module.append_block(function, Some("entry".into()))?;
//! module.append_instruction_with_operands(
//!     entry, Opcode::Ret, None, InstructionData::Plain, &[argument],
//! )?;
//! let seven = module.add_integer_constant(Type::Integer(32), 7)?;
//! assert!(matches!(module.value(seven)?.constant(), Some(Constant::Integer(_))));
//! module.replace_all_uses(argument, seven)?;
//! module.verify()?;
//! let text = llvm_print::print_module(&module)?;
//! assert!(text.contains("ret i32 7"));
//! # Ok::<(), Box<dyn std::error::Error>>(())
//! ```
//!
//! Borrow all context-owned values and follow ordered operand slots without
//! matching every value or owner variant. Container membership is separate.
//!
//! ```
//! use llparse::{llvm_ir::ValueKind, llvm_parse};
//!
//! let module = llvm_parse::parse_module(
//!     "define i32 @twice(i32 %x) {\nentry:\n %y = add i32 %x, %x\n ret i32 %y\n}\n"
//! )?;
//! let (result, _) = module.values()
//!     .find(|(_, value)| matches!(value.kind, ValueKind::Instruction(_))).unwrap();
//! let inputs: Vec<_> = module.value_operands(result)?.collect();
//! assert_eq!(inputs.len(), 2);
//! assert_ne!(inputs[0], inputs[1]);
//! assert_eq!(module.operand(inputs[0])?.value, module.operand(inputs[1])?.value);
//! // Collect handles before editing: borrowed iterators hold an immutable borrow.
//! let worklist: Vec<_> = module.values().map(|(id, _)| id).collect();
//! assert!(worklist.contains(&result));
//! # Ok::<(), Box<dyn std::error::Error>>(())
//! ```
mod atomic;
mod attribute_effects;
mod attributes;
mod calling_convention;
mod data_layout;
mod debug;
mod debug_expression;
mod debug_metadata;
pub(crate) mod floating;
mod gep;
mod integer_range;
mod integer_value;
mod intrinsic_attributes;
mod intrinsic_immargs;
pub mod keywords;
pub mod metadata_kinds;
mod module;
pub mod names;
mod opcode;
mod operand_bundle;
mod summary;
mod type_table;
mod types;
pub mod verify;

pub use atomic::{AtomicOrdering, AtomicRmwOperation};
pub use attribute_effects::{
    AllocationKind, CaptureClause, CaptureComponent, CaptureLocation, FpClass, FpClassMask,
    InitializationRange, MemoryAccess, MemoryEffects, MemoryLocation, UnwindTableKind,
};
pub use attributes::{AttributeForm, AttributeKind, AttributePosition};
pub use calling_convention::CallingConvention;
pub use data_layout::{
    Alignment, DataLayout, FunctionPointerAlignment, FunctionPointerAlignmentKind, LayoutError,
    ManglingMode, PointerLayout, StructLayout, TypeSize,
};
pub use debug::DebugRecordKind;
pub use debug_expression::{
    DebugExpression, DebugExpressionError, DebugExpressionFragment, DebugExpressionOperation,
};
pub use debug_metadata::{
    DebugField, DebugFieldDefault, DebugFieldSchema, DebugFieldType, DebugFieldValue,
    DebugNodeForm, DebugNodeKind, DebugSymbol, DebugSymbolKind,
};
pub use gep::{GepError, GepOffset, GepTerm, decompose_gep, decompose_gep_constant};
pub use integer_range::{IntegerRangeError, IntegerRangeSet};
pub use integer_value::IntegerValue;
pub use intrinsic_attributes::IntrinsicAttributes;
pub use intrinsic_immargs::IntrinsicImmediateParameters;
pub use module::AlignmentQueryError;
pub use module::BlockAddressTargets;
pub use module::BlockClone;
pub use module::BranchWeightProfile;
pub use module::FunctionEntryProfile;
pub use module::MAX_ALIGNMENT;
pub use module::NoAliasScopeConflict;
pub use module::NoAliasScopeDeclaration;
pub use module::PYTHON_DECLARATIONS;
pub use module::PointerResultMetadata;
pub use module::PostDominanceInfo;
pub use module::RegionClone;
pub use module::{AliasScope, AliasScopeAttachments, AliasScopeDomain, AliasScopeIdentity};
pub use module::{
    AllocaProperties, ArrayConstantForm, AsmDialect, AtomicAccess, AtomicRmwProperties, Attribute,
    AttributeGroup, AttributeGroupId, Block, BlockId, BlockItem, BranchOperands, CallAttributes,
    CallBehavior, CallGraphProfileEntry, CallOperands, CallProperties, CastFlags, CastProperties,
    CatchSwitchProperties, CmpXchgProperties, CodeModel, ComdatId, ComdatSelectionKind, Constant,
    ConstantPredicate, ControlFlowGraph, ConvergenceControlKind, Cycle, CycleInfo, DebugRecord,
    DebugRecordId, DllStorage, DominanceInfo, FastMathFlags, FcmpProperties, FenceProperties,
    Function, FunctionData, FunctionDataKind, FunctionId, FunctionProperties, GepInRange,
    GepIndexKind, GepOperands, GepProperties, GepTypeStep, Global, GlobalId, GlobalProperties,
    GlobalSanitizer, HeldGraph, IcmpProperties, IndirectSymbol, IndirectSymbolId,
    IndirectSymbolKind, IndirectSymbolProperties, InlineAsm, InlineAsmId, InlineAsmProperties,
    Instruction, InstructionData, InstructionForm, InstructionId, InstructionOperands,
    InstructionRef, IntegerConstantFold, IntegerFlags, IrError, LandingPadClause,
    LandingPadProperties, Linkage, Loop, LoopInfo, MemoryProperties, MetadataAsValue,
    MetadataAsValueData, MetadataAsValueId, MetadataAttachment, MetadataId, MetadataNode,
    MetadataNodeData, MetadataValue, Module, ModuleFlag, ModuleFlagBehavior, ModuleFlagRequirement,
    ModuleFlagValue, ModuleItem, NamedComdat, NamedMetadata, NamedMetadataId, NamedTypeDefinition,
    NamedTypeId, Operand, OperandBundle, OperandId, OperandOwner, PhiIncoming, PhiOperands,
    ScalarConstantFold, ShuffleMaskLane, SummaryId, SwitchCase, SwitchOperands, SymbolModifierKind,
    SyncScopeId, TailCallKind, ThreadLocalMode, TypeQueryError, TypeSizeKind, UnnamedAddr,
    UnwindMode, UseListOrder, UseListOrderId, UseListTarget, Value, ValueId, ValueKind, ValueRef,
    ValueUse, Visibility,
};
pub use module::{AssumeFact, AssumeStringAttribute};
pub use module::{CycleLoops, KeptGraph};
pub(crate) use module::{GroupUsers, InstructionChecks, valid_alignment};
pub use module::{LandingPadSplit, PhiIncomingEdge};
pub use module::{MetadataClass, MetadataUse, MetadataUseOwner};
pub use module::{PointerDereferenceability, PointerQueryError};
pub use names::{ComdatName, MetadataName, TypeName, ValueName};
pub use opcode::{FcmpPredicate, IcmpPredicate, Opcode, ParseOpcodeError};
pub use operand_bundle::OperandBundleKind;
pub use summary::{
    ArgumentResolution, ArgumentResolutionKind, CompatibleVTable, CompatibleVTableSummary,
    DevirtualizationKind, DevirtualizationResolution, FunctionSummary, FunctionSummaryFlags,
    FunctionTypeIdInfo, GlobalSummary, GlobalSummaryData, GlobalSummaryFlags, GlobalValueIdentity,
    GlobalValueSummary, SummaryAccess, SummaryAllocation, SummaryAllocationKind, SummaryCall,
    SummaryCallFrequency, SummaryCallHotness, SummaryCallProfile, SummaryCallsite,
    SummaryConstVirtualCall, SummaryDefinition, SummaryEntry, SummaryKind, SummaryMemoryProfile,
    SummaryOffsetRange, SummaryParameterAccess, SummaryParameterCall, SummaryReference,
    SummaryTypeId, SummaryVTableFunction, SummaryVirtualFunction, TypeIdSummary, TypeTestKind,
    TypeTestResolution, VariableSummary, VariableSummaryFlags,
};
pub use type_table::{IntoTypeRef, LayoutType, OwnedType, TypeIndex, TypeLike, TypeRef, TypeTable};
pub use types::{TargetExtensionInfo, Type, TypeValidationError};
pub mod fact_attributes;
