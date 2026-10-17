//! Module-owned LLVM IR with typed values, operand links, and reverse uses.
//! The source-retaining migration model is available under [`syntax`].
//!
//! ```
//! use llparse::{llvm_ir::{Constant, Module, Type}, llvm_parse, llvm_print};
//!
//! let mut module: Module = llvm_parse::parse(
//!     "define i32 @id(i32 %x) {\nentry:\n  ret i32 %x\n}\n"
//! )?;
//! let argument = module.functions().next().unwrap().1.arguments()[0];
//! let seven = module.add_literal_constant(Type::Integer(32), "7")?;
//! assert!(matches!(module.value(seven)?.constant, Some(Constant::Integer(_))));
//! module.replace_all_uses(argument, seven)?;
//! module.verify()?;
//! let text = llvm_print::print_module(&module)?;
//! assert!(text.contains("ret i32 7"));
//! # Ok::<(), Box<dyn std::error::Error>>(())
//! ```
mod atomic;
mod attribute_effects;
mod attributes;
mod calling_convention;
mod data_layout;
mod debug;
mod float_format;
mod gep;
mod module;
mod names;
mod opcode;
mod operand_bundle;
mod summary;
pub mod syntax;
mod types;

pub use atomic::{AtomicOrdering, AtomicRmwOperation};
pub use attribute_effects::{
    AllocationKind, CaptureClause, CaptureComponent, CaptureLocation, FpClass, FpClassMask,
    InitializationRange, MemoryAccess, MemoryEffects, MemoryLocation, UnwindTableKind,
};
pub use attributes::{AttributeForm, AttributeKind, AttributePosition};
pub use calling_convention::CallingConvention;
pub use data_layout::{
    DataLayout, FunctionPointerAlignment, FunctionPointerAlignmentKind, LayoutError, ManglingMode,
    StructLayout, TypeSize,
};
pub use debug::DebugRecordKind;
pub use float_format::{format_floating_bits, parse_floating_bits};
pub use gep::{GepError, GepOffset, GepTerm, decompose_gep, decompose_gep_constant};
pub use module::MAX_ALIGNMENT;
pub(crate) use module::valid_alignment;
pub use module::{
    AllocaProperties, ArrayConstantForm, AsmDialect, AtomicAccess, AtomicRmwProperties, Attribute,
    AttributeGroup, AttributeGroupId, Block, BlockId, BlockItem, BranchOperands, CallBehavior,
    CallOperands, CallProperties, CastFlags, CastProperties, CatchSwitchProperties,
    CmpXchgProperties, CodeModel, ComdatId, ComdatSelectionKind, Constant, ConstantPredicate,
    ControlFlowGraph, ConvergenceControlKind, Cycle, CycleInfo, DebugRecord, DebugRecordId,
    DllStorage, DominanceInfo, FastMathFlags, FcmpProperties, FenceProperties, Function,
    FunctionData, FunctionDataKind, FunctionId, FunctionProperties, GepInRange, GepIndexKind,
    GepOperands, GepProperties, GepTypeStep, Global, GlobalId, GlobalProperties, GlobalSanitizer,
    IcmpProperties, IndirectSymbol, IndirectSymbolId, IndirectSymbolKind, IndirectSymbolProperties,
    InlineAsm, InlineAsmId, InlineAsmProperties, Instruction, InstructionData, InstructionForm,
    InstructionId, InstructionOperands, IntegerConstantFold, IntegerFlags, IntegerValue, IrError,
    LandingPadClause, LandingPadProperties, Linkage, Loop, LoopInfo, MemoryProperties,
    MetadataAsValue, MetadataAsValueData, MetadataAsValueId, MetadataAttachment, MetadataId,
    MetadataNode, MetadataNodeData, MetadataValue, Module, ModuleItem, NamedComdat, NamedMetadata,
    NamedTypeDefinition, NamedTypeId, Operand, OperandBundle, OperandId, OperandOwner, PhiIncoming,
    PhiOperands, ShuffleMaskLane, SummaryId, SwitchCase, SwitchOperands, SymbolModifierKind,
    SyncScopeId, TailCallKind, ThreadLocalMode, TypeQueryError, TypeSizeKind, UnnamedAddr,
    UnwindMode, UseListOrder, UseListOrderId, UseListTarget, Value, ValueId, ValueKind, ValueUse,
    Visibility,
};
pub use names::{
    ComdatName, MetadataName, TypeName, ValueName, decode_llvm_bytes, decode_llvm_string,
    decode_name, format_llvm_bytes, format_llvm_string, format_name, quoted_name_end,
};
pub use opcode::{FcmpPredicate, IcmpPredicate, Opcode};
pub use operand_bundle::OperandBundleKind;
pub use summary::{
    SummaryAccess, SummaryDefinition, SummaryEntry, SummaryField, SummaryKind, SummaryValue,
};
pub use types::{
    AddressSpaces, Type, TypeDisplay, TypeError, TypeValidationError, parse_type,
    parse_type_with_address_spaces,
};
