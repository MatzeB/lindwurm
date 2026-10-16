//! LLVM level types and module structure. Textual spellings are retained on
//! declarations and instructions so syntax outside the typed subset survives
//! a parse/print cycle.
mod atomic;
mod attribute_effects;
mod calling_convention;
mod data_layout;
mod debug;
mod float_format;
mod names;
mod opcode;
mod summary;
mod types;
mod value_graph;
mod verify;

pub use atomic::{AtomicOrdering, AtomicRmwOperation};
pub use attribute_effects::{
    AllocationKind, CaptureClause, CaptureComponent, CaptureLocation, FpClass, FpClassMask,
    InitializationRange, MemoryAccess, MemoryEffects, MemoryLocation, UnwindTableKind,
};
pub use calling_convention::CallingConvention;
pub use data_layout::{DataLayout, LayoutError, StructLayout};
pub use debug::DebugRecordKind;
pub use float_format::{format_floating_bits, parse_floating_bits};
pub use names::{
    MetadataName, ValueName, decode_llvm_bytes, decode_llvm_string, decode_name, format_llvm_bytes,
    format_llvm_string, format_name, quoted_name_end,
};
pub use opcode::{FcmpPredicate, IcmpPredicate, Opcode};
pub use summary::{
    SummaryAccess, SummaryDefinition, SummaryEntry, SummaryField, SummaryKind, SummaryValue,
};
pub use types::{AddressSpaces, Type, TypeError, parse_type, parse_type_with_address_spaces};
pub use value_graph::MAX_ALIGNMENT;
pub(crate) use value_graph::valid_alignment;
pub use value_graph::{
    AllocaProperties, AsmDialect, AtomicAccess, AtomicRmwProperties, Attribute, AttributeGroup,
    AttributeGroupId, BlockId, BlockItem, CallProperties, CastFlags, CastProperties,
    CatchSwitchProperties, CmpXchgProperties, ComdatSelectionKind, ConstantPredicate, DebugRecord,
    DebugRecordId, DllStorage, FastMathFlags, FcmpProperties, FenceProperties, FunctionData,
    FunctionDataKind, FunctionId, FunctionProperties, GepInRange, GepProperties, GlobalId,
    GlobalProperties, GlobalSanitizer, GraphBlock, GraphConstant, GraphError, GraphFunction,
    GraphGlobal, GraphIndirectSymbol, GraphInstruction, IcmpProperties, IndirectSymbolId,
    IndirectSymbolKind, IndirectSymbolProperties, InlineAsm, InlineAsmId, InlineAsmProperties,
    InstructionData, InstructionForm, InstructionId, IntegerFlags, IntegerValue, LandingPadClause,
    LandingPadProperties, Linkage, MemoryProperties, MetadataAsValue, MetadataAsValueData,
    MetadataAsValueId, MetadataAttachment, MetadataId, MetadataNode, MetadataNodeData,
    MetadataValue, NamedComdat, NamedMetadata, NamedTypeDefinition, Operand, OperandBundle,
    OperandId, OperandOwner, SummaryId, SymbolModifierKind, SyncScopeId, TailCallKind,
    ThreadLocalMode, UnnamedAddr, UseListOrder, UseListOrderId, UseListTarget, Value, ValueId,
    ValueKind, ValueModule, ValueModuleItem, Visibility,
};
pub use verify::{VerifyError, verify_function, verify_module};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Module {
    pub module_id: Option<String>,
    pub source_filename: Option<String>,
    pub target_triple: Option<String>,
    pub data_layout: Option<String>,
    pub items: Vec<Item>,
}

impl Module {
    pub fn new() -> Self {
        Self {
            module_id: None,
            source_filename: None,
            target_triple: None,
            data_layout: None,
            items: Vec::new(),
        }
    }

    pub fn functions(&self) -> impl Iterator<Item = &Function> {
        self.items.iter().filter_map(|item| match item {
            Item::Function(function) => Some(function),
            _ => None,
        })
    }

    pub fn globals(&self) -> impl Iterator<Item = &Global> {
        self.items.iter().filter_map(|item| match item {
            Item::Global(global) => Some(global),
            _ => None,
        })
    }

    pub fn function(&self, name: &str) -> Option<&Function> {
        self.functions().find(|function| function.name == name)
    }

    pub fn global(&self, name: &str) -> Option<&Global> {
        self.globals().find(|global| global.name == name)
    }
}

impl Default for Module {
    fn default() -> Self {
        Self::new()
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Item {
    Directive(String),
    TypeDefinition(TypeDefinition),
    Global(Global),
    Function(Function),
    AttributeGroup(String),
    Metadata(String),
    Comdat(String),
    ModuleAsm(String),
    UseListOrder(String),
    Summary(String),
    /// A syntactically complete construct not yet modeled in detail.
    Other(String),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TypeDefinition {
    pub name: String,
    pub body: Option<Type>,
    pub text: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Global {
    pub name: String,
    pub kind: GlobalKind,
    pub value_type: Option<Type>,
    pub initializer: Option<Constant>,
    pub text: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GlobalKind {
    Variable,
    Constant,
    Alias,
    IFunc,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Function {
    pub name: String,
    pub return_type: Type,
    pub parameters: Vec<Parameter>,
    pub variadic: bool,
    pub declaration: bool,
    /// Includes `define`/`declare` and all function attributes.
    pub header: String,
    pub blocks: Vec<BasicBlock>,
    pub trailer: String,
}

impl Function {
    pub fn instructions(&self) -> impl Iterator<Item = &Instruction> {
        self.blocks
            .iter()
            .flat_map(|block| block.instructions.iter())
    }

    pub fn block(&self, label: &str) -> Option<&BasicBlock> {
        self.blocks
            .iter()
            .find(|block| block.label.as_deref() == Some(label))
    }

    pub fn predecessors(&self, label: &str) -> Vec<&BasicBlock> {
        self.blocks
            .iter()
            .flat_map(|block| {
                block
                    .successors()
                    .iter()
                    .filter(move |successor| *successor == label)
                    .map(move |_| block)
            })
            .collect()
    }

    pub fn uses_of(&self, name: &str) -> Vec<&Instruction> {
        self.instructions()
            .filter(|instruction| {
                instruction
                    .references
                    .iter()
                    .any(|reference| matches!(reference, ValueRef::Local(local) if local == name))
            })
            .collect()
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Parameter {
    pub name: Option<String>,
    pub ty: Type,
    pub text: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct BasicBlock {
    pub label: Option<String>,
    pub label_text: Option<String>,
    pub instructions: Vec<Instruction>,
}

impl BasicBlock {
    pub fn terminator(&self) -> Option<&Instruction> {
        self.instructions
            .iter()
            .rev()
            .find(|instruction| !instruction.is_directive())
            .filter(|instruction| instruction.terminator)
    }

    pub fn successors(&self) -> &[String] {
        self.terminator()
            .map_or(&[], |instruction| instruction.successors.as_slice())
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Instruction {
    pub result: Option<String>,
    pub opcode: Opcode,
    pub result_type: Option<Type>,
    pub references: Vec<ValueRef>,
    pub successors: Vec<String>,
    pub terminator: bool,
    pub text: String,
}

impl Instruction {
    pub fn is_directive(&self) -> bool {
        self.opcode.is_directive()
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ValueRef {
    Local(String),
    Global(String),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Constant {
    Integer {
        ty: Type,
        value: String,
    },
    Floating {
        ty: Type,
        bits_or_literal: String,
    },
    Null(Type),
    Undef(Type),
    Poison(Type),
    Zero(Type),
    Aggregate {
        ty: Type,
        elements: Vec<Constant>,
    },
    Symbol {
        ty: Type,
        name: String,
    },
    Expression {
        ty: Type,
        opcode: Opcode,
        text: String,
    },
    ByteString {
        ty: Type,
        spelling: String,
    },
    Splat {
        ty: Type,
        element: Box<Constant>,
    },
    BlockAddress {
        ty: Type,
        function: String,
        block: String,
    },
    DsoLocalEquivalent {
        ty: Type,
        name: String,
    },
    NoCfi {
        ty: Type,
        name: String,
    },
    PtrAuth {
        ty: Type,
        operands: String,
    },
    /// A constant form whose semantic structure is not yet modeled.
    Other {
        ty: Type,
        text: String,
    },
}
