//! Target-neutral machine IR on the shared Context, with llparse `.mi` text support.
pub mod dead_code;
pub mod generic;
mod parse;
mod print;
mod scan;
mod verify;
use crate::ir::{
    self, BlockId, OperandId, OperandOwner, OperationId, RegionId, Trait, ValueId,
};
pub use generic::GenericOp;
pub use parse::{ParseError, parse_file};
pub use print::{print_file, print_function};
use std::collections::{BTreeMap, BTreeSet};
use std::fmt;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Type {
    State,
    AntiDependency,
    StackAddress,
    StackContents(String),
    /// Carrier type; None means its own integer width.
    Scalar {
        bits: u32,
        source: Option<String>,
    },
    /// Retains LLVM spelling; the LLVM type system itself is outside this phase.
    Llvm(String),
}
impl Type {
    pub fn int(bits: u32) -> Self {
        assert!(bits > 0);
        Self::Scalar { bits, source: None }
    }
    pub fn is_ordering(&self) -> bool {
        matches!(self, Self::State | Self::AntiDependency)
    }
}
impl fmt::Display for Type {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::State => write!(f, "state"),
            Self::AntiDependency => write!(f, "anti_dependency"),
            Self::StackAddress => write!(f, "stack_address"),
            Self::StackContents(s) => write!(f, "contents({})", scan::quote_name(s)),
            Self::Scalar { bits, source: None } => write!(f, "i{bits}"),
            Self::Scalar {
                bits,
                source: Some(source),
            } => write!(f, "i{bits}<{source}>"),
            Self::Llvm(s) => write!(f, "llvm<{s}>"),
        }
    }
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum DataValue {
    Null,
    Bool(bool),
    /// Exact spelling avoids truncating wide integers and floating-point encodings.
    Number(String),
    String(String),
    Symbol(String),
    Enum(String),
    Type(Type),
    List(Vec<DataValue>),
    Tuple(Vec<DataValue>),
    Object(BTreeMap<String, DataValue>),
}
impl DataValue {
    pub fn integer(value: impl ToString) -> Self {
        Self::Number(value.to_string())
    }
}
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct OperationProperties {
    pub payload: Option<DataValue>,
    pub attributes: BTreeMap<String, DataValue>,
    pub operand_constraints: Vec<Option<Type>>,
    pub successor_probabilities: Option<Vec<u32>>,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct BlockProperties {
    pub alignment: u32,
    pub landing_pad: bool,
    pub no_edge_hoist: bool,
}
impl Default for BlockProperties {
    fn default() -> Self {
        Self {
            alignment: 1,
            landing_pad: false,
            no_edge_hoist: false,
        }
    }
}
pub type Context = ir::Context<Type, BlockProperties>;
/// A context whose first registered opcodes are the generic dialect's.
pub fn new_context() -> Context {
    let mut context = Context::new();
    generic::register_generic_ops(&mut context);
    context
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MIRTarget {
    pub triple: String,
    pub data_layout: String,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum FunctionProperty {
    Scheduled,
    RegistersAssigned,
    FrameLayouted,
    FrameLowered,
    BlocksLayouted,
    DynamicStack,
}
impl FunctionProperty {
    pub fn keyword(self) -> &'static str {
        match self {
            Self::Scheduled => "scheduled",
            Self::RegistersAssigned => "registers_assigned",
            Self::FrameLayouted => "frame_layouted",
            Self::FrameLowered => "frame_lowered",
            Self::BlocksLayouted => "blocks_layouted",
            Self::DynamicStack => "dynamic_stack",
        }
    }
    pub fn parse(s: &str) -> Option<Self> {
        [
            Self::Scheduled,
            Self::RegistersAssigned,
            Self::FrameLayouted,
            Self::FrameLowered,
            Self::BlocksLayouted,
            Self::DynamicStack,
        ]
        .into_iter()
        .find(|p| p.keyword() == s)
    }
}
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum StackModel {
    #[default]
    Opaque,
    DirectAccesses,
    ContentsSSA,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StackObject {
    pub name: String,
    pub size_bytes: u64,
    pub alignment: u64,
    pub incoming_offset: Option<i64>,
    pub outgoing_offset: Option<i64>,
    pub offset: Option<i64>,
    pub does_not_escape: bool,
    pub model: StackModel,
}
impl StackObject {
    pub fn new(name: impl Into<String>, size_bytes: u64, alignment: u64) -> Self {
        Self {
            name: name.into(),
            size_bytes,
            alignment,
            incoming_offset: None,
            outgoing_offset: None,
            offset: None,
            does_not_escape: false,
            model: StackModel::Opaque,
        }
    }
}
#[derive(Debug)]
pub struct MIFunction {
    pub name: String,
    pub body: RegionId,
    pub properties: BTreeSet<FunctionProperty>,
    pub context_data: BTreeMap<String, DataValue>,
    pub stack_objects: Vec<StackObject>,
    pub frame_size: u64,
}
impl MIFunction {
    pub fn new(context: &mut Context, name: impl Into<String>) -> Self {
        Self {
            name: name.into(),
            body: context.create_region(None),
            properties: BTreeSet::new(),
            context_data: BTreeMap::new(),
            stack_objects: Vec::new(),
            frame_size: 0,
        }
    }
    pub fn blocks<'a>(&self, context: &'a Context) -> &'a [BlockId] {
        context.region(self.body).blocks()
    }
    pub fn entry(&self, context: &Context) -> Option<BlockId> {
        self.blocks(context).first().copied()
    }
    pub fn exit(&self, context: &Context) -> Option<BlockId> {
        self.blocks(context).last().copied()
    }
}
/// A `data { ... }` block: the part of the module's data in LLVM syntax that its functions
/// refer to.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct DataBlock {
    /// Line of the block's first text line in the file it was read from.
    pub line: usize,
    pub text: String,
}
#[derive(Debug)]
pub struct Module {
    pub target: MIRTarget,
    pub context: Context,
    pub data_blocks: Vec<DataBlock>,
    pub functions: Vec<MIFunction>,
}
impl Module {
    pub fn new(target: MIRTarget) -> Self {
        Self {
            target,
            context: new_context(),
            data_blocks: Vec::new(),
            functions: Vec::new(),
        }
    }
}
impl fmt::Display for Module {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&print_file(self))
    }
}

pub fn add_mi_operand(
    context: &mut Context,
    op: OperationId,
    value: Option<ValueId>,
    constraint: Option<Type>,
) -> OperandId {
    let id = context.add_operand(OperandOwner::Operation(op), value);
    context
        .properties_mut::<OperationProperties>(op)
        .expect("MIR properties")
        .operand_constraints
        .push(constraint);
    id
}
pub fn remove_mi_operands(context: &mut Context, op: OperationId, start: usize, count: usize) {
    let mapping = context.remove_operands(OperandOwner::Operation(op), start, count);
    let properties = context
        .properties_mut::<OperationProperties>(op)
        .expect("MIR properties");
    let mut next = vec![None; mapping.iter().flatten().count()];
    for (old, new) in mapping.into_iter().enumerate() {
        if let Some(new) = new {
            next[new] = properties.operand_constraints[old].clone();
        }
    }
    properties.operand_constraints = next;
}
/// Insert before an existing terminator, as the Python MIR builder does.
pub fn new_mi_operation(
    context: &mut Context,
    block: BlockId,
    name: GenericOp,
    properties: OperationProperties,
) -> OperationId {
    let before = context
        .block(block)
        .terminator()
        .filter(|&o| context.has_trait(o, &Trait::Terminator));
    let terminates = name.is_terminator();
    let op = context.add_operation(block, name.id(), properties);
    if before.is_some() && !terminates {
        let index = context.block(block).operations().len() - 2;
        context.move_operation(op, block, index);
    }
    op
}
