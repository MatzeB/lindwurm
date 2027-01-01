//! Target-neutral machine IR on the shared Context, with llparse `.mi` text support.
pub mod analyses;
pub mod cfg_analyses;
pub mod cold_blocks;
pub mod dead_code;
pub mod definition_order;
pub mod emitted_blocks;
pub mod equal_arguments;
pub mod generic;
pub mod invoke_results;
pub mod llvm_type;
pub mod notes;
pub mod output_blocks;
pub mod pseudo_probe;
pub mod returns_twice;
pub mod state;
pub(crate) mod targets;
pub mod unreachable;
mod verify;
pub(crate) use verify::check_generic_phase;
mod verify_machine;
mod verify_quick;
pub mod verify_registers;
pub mod x86_instructions;
pub mod x86_ops;
use crate::bytes::{ByteStrExt, ByteString};
use crate::ir::{self, BlockId, OperandId, OperandOwner, OperationId, RegionId, Trait, ValueId};
pub use generic::{GenericOp, GenericProps};
pub use llvm_type::{LlvmType, ScratchType, identified_types, with_identified_types};
use std::collections::{BTreeMap, BTreeSet};
use std::fmt;

#[derive(Clone, Debug)]
pub enum Type {
    State,
    AntiDependency,
    StackAddress,
    StackContents(crate::bytes::ByteString),
    /// Carrier type; None means its own integer width. `extension` declares what the carrier
    /// holds above the source bits (no part of the type's identity).
    Scalar {
        bits: u32,
        source: Option<String>,
        extension: Option<Extension>,
    },
    /// Retains LLVM spelling; the LLVM type system itself is outside this phase.
    Llvm(String),
    /// A value the ABI puts in a fixed register: the type and the register (`x.rdi`).
    Fixed(Box<Type>, Constraint),
    /// A machine operand or result constrained to a fixed register: `x.rdi`, `x.rdi<sub_32bit>`.
    Register(FixedRegister),
    /// A machine operand or result in a register class: `x.gr64<sub_32bit>`, `x.vr128<in x.vr256>`,
    /// `x.gr64<early_clobber>[x.rax]`.
    Class(ClassConstraint),
}

/// A fixed register, or a part of it.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct FixedRegister {
    pub register: crate::x86::registers::Register,
    pub subregister: Option<crate::x86::registers::SubRegIndex>,
    /// Only for results: written before the instruction has read its operands
    /// (`x.rdx<early_clobber>`).
    pub early_clobber: bool,
}

/// A register class constraint (Python's `RegisterClassOperand` and `RegisterClassResult`).
/// `outer` is only for operands, `early_clobber` and `assigned` only for results.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct ClassConstraint {
    pub class: crate::x86::registers::RegisterClass,
    pub subregister: Option<crate::x86::registers::SubRegIndex>,
    /// The instruction reads the register of this class that contains the value's register.
    pub outer: Option<crate::x86::registers::RegisterClass>,
    /// Written before the instruction has read its operands.
    pub early_clobber: bool,
    /// The register register allocation gave the value.
    pub assigned: Option<crate::x86::registers::Register>,
}
impl ClassConstraint {
    pub fn new(class: crate::x86::registers::RegisterClass) -> Self {
        Self {
            class,
            subregister: None,
            outer: None,
            early_clobber: false,
            assigned: None,
        }
    }
}

pub use crate::isel::extensions::{Extension, ExtensionKind, constant_extension};

/// The register a value is constrained to, and the extension its bits are promised to have (not
/// part of the text, and so not of equality).
#[derive(Clone, Debug)]
pub struct Constraint {
    pub register: String,
    pub extension: Option<Extension>,
}
impl PartialEq for Constraint {
    fn eq(&self, other: &Self) -> bool {
        self.register == other.register
    }
}
impl Eq for Constraint {}
/// Equality ignores what a carrier declares of its upper bits, as Python's does.
impl PartialEq for Type {
    #[inline]
    fn eq(&self, other: &Self) -> bool {
        let equal = if matches!(other, Self::State) {
            matches!(self, Self::State)
        } else {
            self.same_type(other)
        };
        debug_assert_eq!(equal, self.same_type(other));
        equal
    }
}
impl Type {
    fn same_type(&self, other: &Self) -> bool {
        match (self, other) {
            (Self::State, Self::State)
            | (Self::AntiDependency, Self::AntiDependency)
            | (Self::StackAddress, Self::StackAddress) => true,
            (Self::StackContents(a), Self::StackContents(b)) => a == b,
            (
                Self::Scalar {
                    bits: a, source: c, ..
                },
                Self::Scalar {
                    bits: b, source: d, ..
                },
            ) => a == b && c == d,
            (Self::Llvm(a), Self::Llvm(b)) => a == b,
            (Self::Fixed(a, c), Self::Fixed(b, d)) => a == b && c == d,
            (Self::Register(a), Self::Register(b)) => a == b,
            (Self::Class(a), Self::Class(b)) => a == b,
            _ => false,
        }
    }
}
impl Eq for Type {}
impl Type {
    /// An integer's own width, or a pointer carrier's: what a value is logically computed in.
    pub fn logical_bits(&self) -> Option<u32> {
        let integer = |text: &str| {
            text.strip_prefix('i')
                .filter(|digits| !digits.is_empty() && digits.bytes().all(|b| b.is_ascii_digit()))
                .and_then(|digits| digits.parse().ok())
        };
        match self {
            Self::Scalar {
                bits, source: None, ..
            } => Some(*bits),
            Self::Scalar {
                bits,
                source: Some(source),
                ..
            } => Some(integer(source).unwrap_or(*bits)),
            Self::Llvm(text) => integer(text),
            Self::Fixed(inner, _) => inner.logical_bits(),
            _ => None,
        }
    }
    /// The type without a register constraint.
    pub fn unconstrained(&self) -> &Type {
        match self {
            Self::Fixed(inner, _) => inner.unconstrained(),
            other => other,
        }
    }
    pub fn int(bits: u32) -> Self {
        assert!(bits > 0);
        Self::Scalar {
            bits,
            source: None,
            extension: None,
        }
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
            Self::StackContents(s) => {
                write!(
                    f,
                    "contents({})",
                    crate::mir_print::format_stack_object_name(s).escaped()
                )
            }
            Self::Scalar {
                bits,
                source,
                extension,
            } => {
                write!(f, "i{bits}")?;
                if let Some(source) = source {
                    write!(f, "<{source}>")?;
                }
                if let Some(e) = extension {
                    write!(f, "[{}ext={}]", e.kind.text(), e.extent_bits)?;
                }
                Ok(())
            }
            Self::Llvm(s) => write!(f, "llvm<{s}>"),
            Self::Fixed(inner, constraint) => {
                write!(f, "{inner}[x.{}", constraint.register)?;
                if let Some(e) = constraint.extension {
                    write!(f, ",{}ext={}", e.kind.text(), e.extent_bits)?;
                }
                f.write_str("]")
            }
            Self::Register(fixed) => {
                write!(f, "x.{}", fixed.register.text_name())?;
                if let Some(sub) = fixed.subregister {
                    write!(f, "<{}>", sub.name())?;
                }
                if fixed.early_clobber {
                    f.write_str("<early_clobber>")?;
                }
                Ok(())
            }
            Self::Class(c) => {
                write!(f, "x.{}", c.class.text_name())?;
                if let Some(sub) = c.subregister {
                    write!(f, "<{}>", sub.name())?;
                }
                if let Some(outer) = c.outer {
                    write!(f, "<in x.{}>", outer.text_name())?;
                }
                if c.early_clobber {
                    f.write_str("<early_clobber>")?;
                }
                if let Some(register) = c.assigned {
                    write!(f, "[x.{}]", register.text_name())?;
                }
                Ok(())
            }
        }
    }
}
impl std::hash::Hash for Type {
    fn hash<H: std::hash::Hasher>(&self, state: &mut H) {
        // As in equality, ignore extension promises.
        std::mem::discriminant(self).hash(state);
        match self {
            Self::State | Self::AntiDependency | Self::StackAddress => {}
            Self::Scalar { bits, source, .. } => (bits, source).hash(state),
            Self::Fixed(ty, constraint) => (ty, &constraint.register).hash(state),
            Self::StackContents(name) => name.hash(state),
            Self::Llvm(text) => text.hash(state),
            Self::Register(r) => r.hash(state),
            Self::Class(c) => c.hash(state),
        }
    }
}
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum DataValue {
    Null,
    Bool(bool),
    /// Exact spelling avoids truncating wide integers and floating-point encodings.
    Number(String),
    String(ByteString),
    Symbol(ByteString),
    /// A symbol with its type spelled, as in `ptr addrspace(1) @name`.
    TypedSymbol(String, ByteString),
    Enum(String),
    Type(Type),
    /// `b"hello"`
    Bytes(Vec<u8>),
    /// A record value such as `Attribute(name="align", argument=4, is_string=false)`.
    Constructor(String, Vec<(String, DataValue)>),
    List(Vec<DataValue>),
    Tuple(Vec<DataValue>),
    Object(BTreeMap<String, DataValue>),
}
impl DataValue {
    pub fn integer(value: impl ToString) -> Self {
        Self::Number(value.to_string())
    }
}
/// The opcode selects either generic properties or the machine layout.
/// A machine call may also have a probe, ignored by equality like a generic call's.
#[derive(Clone, Debug, PartialEq)]
enum Payload {
    Generic(GenericProps),
    Machine {
        fields: Box<[crate::x86::operands::PropValue]>,
        probe: pseudo_probe::CallProbe,
    },
}

#[derive(Clone, Debug, PartialEq)]
pub struct OperationProperties {
    payload: Payload,
    pub operand_constraints: OperandConstraints,
}

impl OperationProperties {
    pub fn new(generic: impl Into<GenericProps>) -> Self {
        Self {
            payload: Payload::Generic(generic.into()),
            operand_constraints: Default::default(),
        }
    }

    pub fn generic(&self) -> &GenericProps {
        match &self.payload {
            Payload::Generic(record) => record,
            Payload::Machine { .. } => {
                static PLAIN: GenericProps = GenericProps::Plain(generic::Plain);
                &PLAIN
            }
        }
    }

    pub fn set_generic(&mut self, record: GenericProps) {
        *self.generic_mut() = record;
    }

    pub fn into_generic(self) -> GenericProps {
        let Payload::Generic(record) = self.payload else {
            panic!("machine instruction has no generic record")
        };
        record
    }

    pub fn generic_mut(&mut self) -> &mut GenericProps {
        match &mut self.payload {
            Payload::Generic(record) => record,
            Payload::Machine { .. } => panic!("machine instruction has no generic record"),
        }
    }

    /// The properties of a machine instruction: its layout's defaults.
    pub fn machine(opcode: crate::x86::instructions::Opcode) -> Self {
        let mut properties = Self::default();
        properties.set_fields(crate::x86::operands::default_properties(
            opcode.info().properties(),
        ));
        properties
    }

    pub fn fields(&self) -> &[crate::x86::operands::PropValue] {
        match &self.payload {
            Payload::Machine { fields, .. } => fields,
            Payload::Generic(_) => &[],
        }
    }

    pub fn fields_mut(&mut self) -> &mut [crate::x86::operands::PropValue] {
        self.fields_and_constraints().0
    }

    pub(crate) fn fields_and_constraints(
        &mut self,
    ) -> (&mut [crate::x86::operands::PropValue], &OperandConstraints) {
        let fields: &mut [_] = match &mut self.payload {
            Payload::Machine { fields, .. } => fields,
            Payload::Generic(_) => &mut [],
        };
        (fields, &self.operand_constraints)
    }

    pub fn set_fields(&mut self, fields: Vec<crate::x86::operands::PropValue>) {
        let probe = match &mut self.payload {
            Payload::Machine { probe, .. } => std::mem::take(probe),
            Payload::Generic(GenericProps::Plain(record)) => {
                std::mem::take(&mut record.pseudo_probe)
            }
            _ => panic!("a generic record cannot have machine fields"),
        };
        self.payload = if fields.is_empty() {
            Payload::Generic(GenericProps::Plain(generic::Plain {
                pseudo_probe: probe,
            }))
        } else {
            Payload::Machine {
                fields: fields.into_boxed_slice(),
                probe,
            }
        };
    }
}
impl Default for OperationProperties {
    fn default() -> Self {
        Self::new(generic::Plain)
    }
}
/// A block's jump table. Python refers to a table by the object itself; here an address names it
/// by `key`, which stays with the table when blocks are reordered, removed or the table moves to
/// another block. The number a table prints and is emitted with is its position among the
/// function's tables in block order (`jump_table_number`), as in Python's `jump_tables()`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct JumpTable {
    /// Unique among the tables of the function.
    pub key: usize,
    /// For each table position the number of the block's outgoing edge it takes.
    pub entries: Vec<usize>,
}

/// Remap the successor slots of the jump table of `block`, if it has one; `mapping` gives the new
/// slot of each old one, and no slot a table entry refers to may go (Python's
/// `remap_jump_table_edges`).
pub fn remap_jump_table_edges(
    context: &mut Context,
    block: ir::BlockId,
    mapping: &[Option<usize>],
) {
    let Some(table) = context
        .block_properties_mut(block)
        .cold
        .0
        .as_deref_mut()
        .and_then(|d| d.jump_table.as_mut())
    else {
        return;
    };
    for entry in &mut table.entries {
        *entry = mapping[*entry].expect("cannot remove a jump-table target");
    }
}

/// The position of the table `key` among the tables of the blocks of `region`, in block order.
pub fn jump_table_number(context: &Context, region: ir::RegionId, key: usize) -> Option<usize> {
    context
        .region(region)
        .blocks()
        .iter()
        .filter_map(|&block| context.block(block).properties.jump_table.as_ref())
        .position(|table| table.key == key)
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct BlockProperties {
    pub alignment: u32,
    /// The number of blocks, this one first, that make up a hot loop which emission keeps within
    /// as few 64-byte lines as its bytes need, padding in front only where it would cross one
    /// more; 0 for none. Block layout sets it (Python `MIBlockProperties.line_run`).
    pub line_run: u32,
    pub landing_pad: bool,
    pub no_edge_hoist: bool,
    /// Entered by a second return of a returns-twice call or through the dispatch block of the
    /// abnormal edges that lead there, with every register clobbered: what lives into the block
    /// other than its fixed arguments is in memory (doc/returns_twice.md).
    pub abnormal_entry: bool,
    /// One numerator over 2^31 per outgoing edge slot; None if unknown.
    pub successor_probabilities: Option<Vec<u32>>,
    /// The probabilities are the branch's own `!prof` weights, from a profile or
    /// `__builtin_expect`, or follow from such weights where a pass split the branch; false for
    /// the static estimate. Only with probabilities.
    pub profiled_probabilities: bool,
    pub cold: ColdBlockProperties,
}

/// Rarely used data. A missing record and an allocated default record have
/// the same meaning, including when the only difference is a probe.
#[derive(Clone, Default)]
pub struct ColdBlockProperties(Option<Box<BlockDetails>>);

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct BlockDetails {
    /// The actions of a landing pad, as written in `landing_pad(...)`.
    pub landing_pad_actions: Option<String>,
    /// The label an indirect branch lands on this block for.
    pub block_address: Option<String>,
    /// The jump table the block's dispatch (`g.jump_table`) indexes.
    pub jump_table: Option<JumpTable>,
    /// How often a profile saw control enter the block as a header of an irreducible loop, from
    /// LLVM's `!irr_loop`. It stays with the block's start when the block is split.
    pub irr_loop_weight: Option<u64>,
    pub pseudo_probes: pseudo_probe::ProbeData<Vec<pseudo_probe::PseudoProbe>>,
}

impl BlockDetails {
    const EMPTY: Self = Self {
        landing_pad_actions: None,
        block_address: None,
        jump_table: None,
        irr_loop_weight: None,
        pseudo_probes: pseudo_probe::ProbeData(Vec::new()),
    };
}
impl ColdBlockProperties {
    fn get(&self) -> &BlockDetails {
        static EMPTY: BlockDetails = BlockDetails::EMPTY;
        self.0.as_deref().unwrap_or(&EMPTY)
    }
}
impl fmt::Debug for ColdBlockProperties {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        self.get().fmt(f)
    }
}
impl PartialEq for ColdBlockProperties {
    fn eq(&self, other: &Self) -> bool {
        self.get() == other.get()
    }
}
impl Eq for ColdBlockProperties {}

impl std::ops::Deref for BlockProperties {
    type Target = BlockDetails;
    fn deref(&self) -> &Self::Target {
        self.cold.get()
    }
}
impl std::ops::DerefMut for BlockProperties {
    fn deref_mut(&mut self) -> &mut Self::Target {
        self.cold.0.get_or_insert_default()
    }
}
impl BlockProperties {
    pub(crate) fn take_jump_table(&mut self) -> Option<JumpTable> {
        self.cold.0.as_deref_mut()?.jump_table.take()
    }

    /// Selection transfers these fields only. A jump table or a loop
    /// weight alone does not require storage in the new block.
    pub(crate) fn selected_details(&self) -> ColdBlockProperties {
        if self.cold.0.is_none()
            || (self.landing_pad_actions.is_none()
                && self.block_address.is_none()
                && self.pseudo_probes.0.is_empty())
        {
            return ColdBlockProperties::default();
        }
        ColdBlockProperties(Some(Box::new(BlockDetails {
            landing_pad_actions: self.landing_pad_actions.clone(),
            block_address: self.block_address.clone(),
            pseudo_probes: self.pseudo_probes.clone(),
            ..BlockDetails::default()
        })))
    }
}

/// The block's outgoing-edge probabilities, or None if unknown (Python's
/// `successor_probabilities`).
pub fn successor_probabilities(context: &Context, block: ir::BlockId) -> Option<&[u32]> {
    context
        .block(block)
        .properties
        .successor_probabilities
        .as_deref()
}

/// Whether the second of the two successors of `block` is likelier than the first by its
/// probabilities; without those, no (Python's `prefers_second` without estimates).
pub fn prefers_second(context: &Context, block: ir::BlockId) -> bool {
    matches!(successor_probabilities(context, block), Some(&[first, second]) if second > first)
}

/// Whether the block's probabilities come from `!prof` weights rather than from the static
/// estimate (Python's `has_profiled_probabilities`).
pub fn has_profiled_probabilities(context: &Context, block: ir::BlockId) -> bool {
    context.block(block).properties.profiled_probabilities
}

/// Record one probability per outgoing edge, or forget them with None; `profiled` says they
/// come from `!prof` weights (Python's `set_successor_probabilities`).
pub fn set_successor_probabilities(
    context: &mut Context,
    block: ir::BlockId,
    probabilities: Option<Vec<u32>>,
    profiled: bool,
) {
    assert!(probabilities.is_some() || !profiled);
    let properties = context.block_properties_mut(block);
    properties.successor_probabilities = probabilities;
    properties.profiled_probabilities = profiled;
}

/// Give `destination` the probabilities of `source`, and their origin, for outgoing edges in
/// the same order (Python's `copy_successor_probabilities`).
pub fn copy_successor_probabilities(
    context: &mut Context,
    source: ir::BlockId,
    destination: ir::BlockId,
) {
    let probabilities = successor_probabilities(context, source).map(<[u32]>::to_vec);
    let profiled = has_profiled_probabilities(context, source);
    set_successor_probabilities(context, destination, probabilities, profiled);
}

/// Move edge metadata along with all of a block's outgoing edges (Python's
/// `move_successor_probabilities`).
pub fn move_successor_probabilities(
    context: &mut Context,
    source: ir::BlockId,
    destination: ir::BlockId,
) {
    copy_successor_probabilities(context, source, destination);
    set_successor_probabilities(context, source, None, false);
}
impl Default for BlockProperties {
    fn default() -> Self {
        Self {
            alignment: 1,
            cold: Default::default(),
            line_run: 0,
            landing_pad: false,
            no_edge_hoist: false,
            abnormal_entry: false,
            successor_probabilities: None,
            profiled_probabilities: false,
        }
    }
}
mod operand_constraints;
pub use operand_constraints::OperandConstraints;

mod type_pool;
pub type Context = ir::Context<Type, BlockProperties, OperationProperties>;

// The sizes of the most numerous nodes, pinned so that a change that grows them is noticed
// (doc/mir_layout.md).
#[cfg(not(debug_assertions))]
const _: () = {
    assert!(std::mem::size_of::<ir::Operation>() == 56);
    assert!(std::mem::size_of::<ir::Value<Type>>() == 48);
    assert!(std::mem::size_of::<ir::Operand>() == 16);
    assert!(std::mem::size_of::<BlockProperties>() == 48);
    assert!(std::mem::size_of::<BlockDetails>() == 120);
    assert!(std::mem::size_of::<ir::Block<BlockProperties>>() == 176);
    assert!(std::mem::size_of::<ir::BlockEdge>() == 32);
    // The tables hold erased rows as `None`: in a niche.
    assert!(std::mem::size_of::<Option<ir::Operation>>() == 56);
    assert!(std::mem::size_of::<Option<ir::Operand>>() == 16);
    assert!(std::mem::size_of::<Option<ir::BlockEdge>>() == 32);
    assert!(std::mem::size_of::<std::rc::Rc<ir::ValueType<Type>>>() == 8);
    assert!(std::mem::size_of::<Type>() == 48);
    assert!(std::mem::size_of::<OperandConstraints>() == 16);
    assert!(std::mem::size_of::<OperationProperties>() == 48);
    assert!(std::mem::size_of::<Option<ir::operations::Properties<OperationProperties>>>() == 48);
    assert!(std::mem::size_of::<GenericProps>() == 32);
    assert!(std::mem::size_of::<crate::x86::operands::PropValue>() == 64);
};

/// A context whose first registered opcodes are the generic dialect's, then the x86 ones. The
/// opcodes are registered once per process. Contexts share the registry until
/// they register an opcode of their own.
pub fn new_context() -> Context {
    context_with_types(Default::default())
}

fn context_with_types(pool: std::rc::Rc<type_pool::TypePool>) -> Context {
    static OPCODES: std::sync::OnceLock<std::sync::Arc<ir::OpRegistry>> =
        std::sync::OnceLock::new();
    let mut context = Context::with_cached_ops(&OPCODES, |context| {
        generic::register_generic_ops(context);
        x86_ops::register_x86_ops(context);
        x86_instructions::install_x86_instructions(context);
    });
    context.type_pool = Some(pool);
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
    FrameAddressTaken,
    /// The function has profile data: its LLVM function carries a `function_entry_count` above
    /// 0, so its branch weights come from a profile rather than from heuristics.
    Profiled,
    /// A zero entry count counts as profile data for the push policy.
    /// Branch weights and layout still use the static estimate.
    NeverEntered,
    /// The profile enters the function at least as often as its module's `ProfileSummary` calls
    /// hot (`module_hot_count`), as LLVM's `ProfileSummaryInfo::isFunctionEntryHot()` decides: a
    /// function called from a hot loop, or a recursion. x86 aligns the entry of a small one
    /// further (`x86_align_hot_entry`).
    HotEntry,
    /// The profile runs no block of the function more often than its module's `ProfileSummary`
    /// calls cold ([`ProfileCounts`]), as LLVM's `ProfileSummaryInfo::isFunctionColdInCallGraph()`
    /// decides: the function is compiled for size (python/doc/cold_code.md).
    Cold,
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
            Self::FrameAddressTaken => "frame_address_taken",
            Self::Profiled => "profiled",
            Self::NeverEntered => "never_entered",
            Self::HotEntry => "hot_entry",
            Self::Cold => "cold",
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
            Self::FrameAddressTaken,
            Self::Profiled,
            Self::NeverEntered,
            Self::HotEntry,
            Self::Cold,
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
    pub name: crate::bytes::ByteString,
    pub size_bytes: u64,
    pub alignment: u64,
    pub incoming_offset: Option<i64>,
    pub outgoing_offset: Option<i64>,
    pub offset: Option<i64>,
    pub does_not_escape: bool,
    /// Explicit uses are checked against balanced whole-object lifetime boundaries. Escaped
    /// pointers still obey the object's lifetime. This does not promise direct-access coverage
    /// or contents SSA.
    pub lifetime_scoped: bool,
    pub model: StackModel,
    /// The callee-saved register the slot is pushed from (`pushed=$x.rbx`).
    pub pushed: Option<crate::x86::registers::Register>,
    /// A spill slot the frame setup pushes its first store into, at the store's place, with the
    /// rest of the frame subtracted after it; its reloads stay. Frame layout decides it and puts
    /// the slot right below the pushed callee-saved registers (`pushed_store=true`).
    pub pushed_store: bool,
    /// Protected frames place small arrays (1) below large ones (2).
    pub protected_array: u8,
    /// The stack protector's copy of the guard (`llvm.stackprotector`): frame layout puts it
    /// above every other local, below the pushed registers, so that an overflowing local reaches
    /// it before the return address (`protector=true`).
    pub protector: bool,
    /// The name the slot gets when the function is first printed (`finalize_frame_names`).
    pub base_name: Option<crate::bytes::ByteString>,
}
impl StackObject {
    pub fn new(name: impl Into<crate::bytes::ByteString>, size_bytes: u64, alignment: u64) -> Self {
        Self {
            name: name.into(),
            size_bytes,
            alignment,
            incoming_offset: None,
            outgoing_offset: None,
            offset: None,
            does_not_escape: false,
            lifetime_scoped: false,
            model: StackModel::Opaque,
            pushed: None,
            pushed_store: false,
            protected_array: 0,
            protector: false,
            base_name: None,
        }
    }
}
/// A metadata node of the module's data: its handle there, once the data is read, and its
/// number, by which MIR text names it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct DebugNode {
    pub id: Option<crate::llvm_ir::MetadataId>,
    pub number: Option<u64>,
}

/// What debug information says about a function (Python `FunctionDebug`): its `DISubprogram`,
/// the `DILocalVariable`s its records name, the subprograms of which code was inlined into it,
/// and the declared subprograms it calls, each in first-use order. The nodes are in the module's
/// data.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FunctionDebug {
    pub subprogram: DebugNode,
    pub variables: Vec<DebugNode>,
    pub inlined: Vec<DebugNode>,
    pub called: Vec<DebugNode>,
}

impl FunctionDebug {
    /// The subprogram, then the variables, inlined and called subprograms.
    pub fn nodes(&self) -> impl Iterator<Item = &DebugNode> {
        std::iter::once(&self.subprogram)
            .chain(&self.variables)
            .chain(&self.inlined)
            .chain(&self.called)
    }

    pub fn nodes_mut(&mut self) -> impl Iterator<Item = &mut DebugNode> {
        std::iter::once(&mut self.subprogram)
            .chain(&mut self.variables)
            .chain(&mut self.inlined)
            .chain(&mut self.called)
    }
}

/// What a profile says about how often the function's code runs: a block that runs `f` times per
/// call (`graph::block_frequency`) ran `entry * f` times in training, and is cold at `cold` times
/// or fewer ([`cold_blocks::is_cold_frequency`]).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ProfileCounts {
    /// The function's `!prof function_entry_count`.
    pub entry: u64,
    /// The module's cold count for code, `cold_code` of `llvm_analysis::profile_summary`.
    pub cold: u64,
}

#[derive(Debug)]
pub struct MIFunction {
    /// Pipeline history only. Rewrite contexts borrow the function immutably.
    pub generic_phase: std::cell::Cell<Option<crate::isel::phases::GenericPhase>>,
    pub name: ByteString,
    /// The function's LLVM attributes, in LLVM syntax.
    pub attributes: Option<String>,
    /// The personality constant, in LLVM syntax.
    pub personality: Option<String>,
    /// The text section prefix (`hot`, `unlikely`, ...) chosen at the transfer when ELF section
    /// layout is on: `.text.PREFIX.name`.
    pub section_prefix: Option<ByteString>,
    /// None without a profile of this function or a summary of its module.
    pub profile_counts: Option<ProfileCounts>,
    /// The type infos the landing pads name by type ID (the one at index i has ID i + 1): their
    /// symbols, none for a catch-all's null. Present for a function with landing pads.
    pub type_infos: Option<Vec<Option<ByteString>>>,
    /// Labels of the blocks that indirect branches land on.
    pub block_addresses: Vec<String>,
    /// The function's subprogram and the variables its debug records name, which the
    /// transfer keeps before the definition is stripped; None without debug information.
    pub debug: Option<FunctionDebug>,
    /// The function's constant pool: LLVM global variable definitions, one per line.
    pub constant_pool: Option<String>,
    pub body: RegionId,
    pub properties: BTreeSet<FunctionProperty>,
    pub context_data: BTreeMap<String, DataValue>,
    pub stack_objects: Vec<StackObject>,
    /// Whether the slots have their final names; those selection made get them when the function
    /// is first printed.
    pub slots_named: bool,
    pub frame_size: u64,
    /// The ABI plan `plan_x86_abi` made, which `materialize_x86_abi` carries out.
    pub abi_plan: Option<crate::x86::abi::AbiPlan>,
    /// The function's x86 policy, decided once as Python's `function.policy`: its attributes, the
    /// module's triple and flags, and the driver's overrides (`X86Policy::for_function`).
    pub policy: Option<crate::x86::policy::X86Policy>,
}
impl MIFunction {
    pub fn new(context: &mut Context, name: impl Into<ByteString>) -> Self {
        Self {
            name: name.into(),
            attributes: None,
            personality: None,
            section_prefix: None,
            profile_counts: None,
            type_infos: None,
            block_addresses: Vec::new(),
            debug: None,
            constant_pool: None,
            body: context.create_region(None),
            properties: BTreeSet::new(),
            context_data: BTreeMap::new(),
            stack_objects: Vec::new(),
            slots_named: true,
            frame_size: 0,
            abi_plan: None,
            policy: None,
            generic_phase: Default::default(),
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
    pub(crate) type_pool: std::rc::Rc<type_pool::TypePool>,
    pub call_attribute_pool: generic::CallAttributePool,
    pub alias_fact_pool: crate::isel::alias_metadata::AliasFactPool,
    pub target: MIRTarget,
    /// The arena of each function, by the function's index: a function's blocks, operations
    /// and values are numbered within its function. The contexts share their opcodes.
    pub contexts: Vec<Context>,
    /// The data as text, as a file has it. It is cut down to what the functions refer to when
    /// printed. A module with `data` prints that instead.
    pub data_blocks: Vec<DataBlock>,
    /// The module's data as an LLVM module: the declarations and variables the functions
    /// refer to, and more. What prints is the part the functions refer to.
    pub data: Option<crate::llvm_ir::Module>,
    pub functions: Vec<MIFunction>,
    /// The initializers of the globals of `data` as constants, read once for all functions:
    /// only declarations and function properties change in `data` while its functions are MIR.
    /// Made anew with `data` ([`Self::set_data`]).
    pub initializers: crate::isel::simplify::context::Initializers,
    /// Whether every `DIFile` of the LLVM module had an MD5 checksum before its debug records
    /// were detached (`debuginfo::module::all_debug_files_md5`); None where not taken.
    pub debug_files_md5: Option<Result<bool, crate::debuginfo::module::UnsupportedDebugInfoError>>,
    /// `-addrsig`: the LLVM use-list snapshot of the address-significant symbols, by name, which
    /// standalone MIR keeps (`addrsig [...]`).
    pub addrsig: Option<Vec<ByteString>>,
}

impl Module {
    /// The module's data as its `data` blocks spell it, read as the driver reads them; None
    /// without blocks or where they do not parse.
    pub fn parse_data_blocks(&self) -> Option<crate::llvm_ir::Module> {
        if self.data_blocks.is_empty() {
            return None;
        }
        self.read_data_blocks().ok()
    }

    pub(crate) fn read_data_blocks(
        &self,
    ) -> Result<crate::llvm_ir::Module, crate::llvm_parse::ParseError> {
        let source: String = self.data_blocks.iter().map(|b| b.text.as_str()).collect();
        crate::llvm_parse::parse_module_unverified_with_options(
            &source,
            crate::llvm_parse::ParseOptions {
                llvm_intrinsic_attributes: false,
                python_declarations: true,
                detached_block_labels: true,
                ..Default::default()
            },
        )
    }
}
impl Module {
    pub(crate) fn new_context(&self) -> Context {
        context_with_types(self.type_pool.clone())
    }
    pub fn new(target: MIRTarget) -> Self {
        Self {
            target,
            type_pool: Default::default(),
            call_attribute_pool: Default::default(),
            alias_fact_pool: Default::default(),
            contexts: Vec::new(),
            data_blocks: Vec::new(),
            data: None,
            functions: Vec::new(),
            initializers: Default::default(),
            debug_files_md5: None,
            addrsig: None,
        }
    }
    /// Make `data` the module's data, with no initializers read from it yet.
    pub fn set_data(&mut self, data: crate::llvm_ir::Module) {
        self.data = Some(data);
        self.initializers = Default::default();
    }
}
impl Module {
    /// Add a function made in its own `context` (from [`new_context`]); its index.
    pub fn push_function(&mut self, context: Context, function: MIFunction) -> usize {
        self.contexts.push(context);
        self.functions.push(function);
        self.functions.len() - 1
    }
    /// The function at `index` with its context.
    pub fn function(&self, index: usize) -> (&Context, &MIFunction) {
        (&self.contexts[index], &self.functions[index])
    }
    /// The function at `index` with its context, both to change.
    pub fn function_mut(&mut self, index: usize) -> (&mut Context, &mut MIFunction) {
        (&mut self.contexts[index], &mut self.functions[index])
    }
    /// Keep the functions (with their contexts) for which `keep` holds.
    pub fn retain_functions(&mut self, mut keep: impl FnMut(&Context, &MIFunction) -> bool) {
        let contexts = std::mem::take(&mut self.contexts);
        let functions = std::mem::take(&mut self.functions);
        for (context, function) in contexts.into_iter().zip(functions) {
            if keep(&context, &function) {
                self.contexts.push(context);
                self.functions.push(function);
            }
        }
    }
}
impl fmt::Display for Module {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        // For messages: the MIR printer writes bytes, which this shows escaped.
        write!(f, "{}", crate::mir_print::print_file(self).escaped())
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
    let program = x86_instructions::instruction_of(context, context.opcode(op))
        .is_some_and(crate::x86::fp80_opcodes::is_expression);
    let properties = context
        .properties_mut::<OperationProperties>(op)
        .expect("MIR properties");
    for value in properties.fields_mut() {
        value.remap_operands(&mapping, program);
    }
    properties.operand_constraints.remap(&mapping);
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

/// Branch probabilities of MIR blocks, for block frequencies (Python `mir/branch_probability.py`).
pub mod branch_probability {
    use super::{Context, MIFunction};
    use crate::graph::block_frequency::BranchProbabilityInfo;
    use crate::graph::branch_probability::{
        LBH_NONTAKEN_WEIGHT, LBH_TAKEN_WEIGHT, WEIGHT_DEFAULT, WEIGHT_LOWEST_NON_ZERO,
        WEIGHT_NORETURN, WEIGHT_UNWIND,
    };
    use crate::graph::loops::{LoopId, LoopInfo, LoopRegions, loop_regions};
    use crate::hash::HashMap;
    use crate::ir::BlockId;

    const TRIP_COUNT: u64 = LBH_TAKEN_WEIGHT / LBH_NONTAKEN_WEIGHT;

    /// Whether the edge into `target` leaves `source`, the innermost loop of its source block.
    fn leaves(loops: &LoopInfo<BlockId>, source: LoopId, target: BlockId) -> bool {
        if loops.loops[source.0].depth == 0 {
            return false;
        }
        let mut current = loops.node_to_loop.get(&target).copied();
        while let Some(id) = current {
            if loops.loops[id.0].depth < loops.loops[source.0].depth {
                break;
            }
            if id == source {
                return false;
            }
            current = loops.loops[id.0].parent;
        }
        true
    }

    /// The local part of LLVM's `calcEstimatedHeuristics()` for a block without probabilities.
    fn estimated_weights(
        context: &Context,
        loops: &LoopInfo<BlockId>,
        block: BlockId,
        exit: BlockId,
    ) -> Vec<u64> {
        let source = loops.node_to_loop[&block];
        context
            .block(block)
            .outgoing()
            .iter()
            .map(|&e| {
                let target = context.edge(e).dest;
                let mut weight = if context.block(target).properties.landing_pad
                    || crate::mir::returns_twice::is_dispatch(context, target)
                {
                    WEIGHT_UNWIND
                } else if context.block(target).outgoing().is_empty() && target != exit {
                    WEIGHT_NORETURN
                } else {
                    WEIGHT_DEFAULT
                };
                if leaves(loops, source, target) {
                    weight = WEIGHT_LOWEST_NON_ZERO.max(weight / TRIP_COUNT);
                }
                weight
            })
            .collect()
    }

    /// The probabilities the block records for its successor slots, if it does.
    pub fn successor_probabilities(context: &Context, block: BlockId) -> Option<Vec<u64>> {
        super::successor_probabilities(context, block)
            .map(|p| p.iter().copied().map(u64::from).collect())
    }

    pub use super::has_profiled_probabilities;

    /// The weights of the successor slots of a block with several successors, each at least 1,
    /// which `mir_branch_probabilities` normalizes: the block's own probabilities if it has
    /// them, otherwise the estimate (Python `successor_weights`).
    pub fn successor_weights(
        context: &Context,
        loops: &LoopInfo<BlockId>,
        block: BlockId,
        exit: BlockId,
    ) -> Vec<u64> {
        successor_probabilities(context, block)
            .unwrap_or_else(|| estimated_weights(context, loops, block, exit))
            .into_iter()
            .map(|n| n.max(1))
            .collect()
    }

    /// Whether the probabilities of `block` give an edge back to the header of a loop around it
    /// zero, while another edge has some. `forward` maps a block that only jumps on to its final
    /// target, such as the block of a split back edge (Python `zero_back_edge`).
    pub fn zero_back_edge(
        context: &Context,
        loops: &LoopInfo<BlockId>,
        block: BlockId,
        forward: &HashMap<BlockId, BlockId>,
    ) -> bool {
        zero_back_edge_in(context, loops, block, forward, &mut None)
    }

    fn zero_back_edge_in(
        context: &Context,
        loops: &LoopInfo<BlockId>,
        block: BlockId,
        forward: &HashMap<BlockId, BlockId>,
        regions: &mut Option<LoopRegions<BlockId>>,
    ) -> bool {
        let Some(numerators) = super::successor_probabilities(context, block) else {
            return false;
        };
        let outs = context.block(block).outgoing();
        if numerators.len() != outs.len() || numerators.iter().all(|&n| n == 0) {
            return false;
        }
        numerators.iter().zip(outs).any(|(&numerator, &edge)| {
            if numerator != 0 {
                return false;
            }
            let dest = context.edge(edge).dest;
            let target = *forward.get(&dest).unwrap_or(&dest);
            let Some(id) = loops.node_to_loop.get(&target) else {
                return false;
            };
            loops.loops[id.0].depth > 0
                && loops.header(*id) == target
                && regions.get_or_insert_with(|| loop_regions(loops))[id].contains(&block)
        })
    }

    /// Give every block for which `zero_back_edge` holds the estimate instead of its
    /// probabilities, which are then no longer profiled. The loop vectorizer gives its loops
    /// `!{i32 1, i32 0}` from its own estimate, not from what ran: a vector loop that runs once
    /// per entry is right to sink its increments onto the back edge, but the scalar loop behind
    /// runtime checks that fail runs every iteration, and laid out by the zero it would branch out
    /// and jump back each time. Block layout calls this when nothing moves code any more, so that
    /// a wrong zero costs at most a jump out of the loop (Python `estimate_zero_back_edges`).
    pub fn estimate_zero_back_edges(
        context: &mut Context,
        function: &MIFunction,
        loops: &LoopInfo<BlockId>,
        forward: &HashMap<BlockId, BlockId>,
    ) -> bool {
        let mut changed = false;
        let mut regions = None;
        for &block in &loops.order {
            if !zero_back_edge_in(context, loops, block, forward, &mut regions) {
                continue;
            }
            let exit = function.exit(context).expect("an exit block");
            let weights = estimated_weights(context, loops, block, exit);
            let probabilities =
                crate::graph::branch_probability::probabilities_from_weights(&weights)
                    .into_iter()
                    .map(|p| u32::try_from(p).expect("a 31-bit numerator"))
                    .collect();
            super::set_successor_probabilities(context, block, Some(probabilities), false);
            changed = true;
        }
        changed
    }

    /// The probabilities of the successor slots of every block in `loops`, which must describe
    /// the function's current CFG.
    pub fn mir_branch_probabilities(
        context: &Context,
        function: &MIFunction,
        loops: &LoopInfo<BlockId>,
    ) -> BranchProbabilityInfo<BlockId> {
        let mut successors = HashMap::default();
        let mut probabilities = HashMap::default();
        let mut header_weights = HashMap::default();
        let exit = function.exit(context).expect("an exit block");
        for &block in &loops.order {
            if let Some(weight) = context.block(block).properties.irr_loop_weight {
                header_weights.insert(block, weight);
            }
            let outs = context.block(block).outgoing();
            successors.insert(
                block,
                outs.iter()
                    .map(|&e| context.edge(e).dest)
                    .collect::<Vec<_>>(),
            );
            if outs.len() < 2 {
                probabilities.insert(block, vec![1.0; outs.len()]);
                continue;
            }
            let floored = successor_weights(context, loops, block, exit);
            let total: u64 = floored.iter().sum();
            probabilities.insert(
                block,
                floored.iter().map(|&n| n as f64 / total as f64).collect(),
            );
        }
        BranchProbabilityInfo {
            order: loops.order.clone(),
            successors,
            probabilities,
            header_weights,
        }
    }
}

/// Give the slots selection made their names: in the order the printer first reaches them, `stack`,
/// `stack.0`, ... for each base name. A slot nothing refers to is dropped. (Python names a slot
/// the first time an address referring to it prints.)
pub fn finalize_frame_names(context: &mut Context, function: &mut MIFunction) {
    use crate::x86::operands::{AddressTarget, PropValue};
    if function.slots_named {
        return;
    }
    let blocks = function.blocks(context).to_vec();
    let printed = definition_order::printed_operations(context, function);
    let mut order: Vec<ByteString> = Vec::new();
    let mut seen = crate::hash::HashSet::default();
    let mut reach = |name: &ByteString| {
        if name.starts_with(b"\x01") && seen.insert(name.clone()) {
            order.push(name.clone());
        }
    };
    // The printer's order: a block's argument types, then per operation its result types, its
    // properties and its operand constraints.
    for &block in &blocks {
        for &argument in context.block(block).arguments() {
            if let Type::StackContents(name) = &context.value(argument).ty {
                reach(name);
            }
        }
        for &operation in &printed[&block] {
            for &result in context.operation(operation).results() {
                if let Type::StackContents(name) = &context.value(result).ty {
                    reach(name);
                }
            }
            let Some(properties) = context.properties::<OperationProperties>(operation) else {
                continue;
            };
            for value in properties.fields() {
                if let PropValue::TrapSlots(slots) = value {
                    for (_, name) in slots {
                        reach(name);
                    }
                    continue;
                }
                let constant = match value {
                    PropValue::Asm(asm) => {
                        for entry in &asm.entries {
                            if let Some(a) = &entry.address
                                && let Some(c) = &a.address
                                && let AddressTarget::FrameSlot(name) = &c.target
                            {
                                reach(name);
                            }
                        }
                        continue;
                    }
                    PropValue::Mem(address) => address.address.as_ref(),
                    PropValue::Address(constant) => Some(constant),
                    _ => None,
                };
                if let Some(constant) = constant
                    && let AddressTarget::FrameSlot(name) = &constant.target
                {
                    reach(name);
                }
            }
            for constraint in &properties.operand_constraints {
                if let Some(Type::StackContents(name)) = constraint {
                    reach(name);
                }
            }
        }
    }
    // The slots that have their names already (allocas, incoming arguments) keep their places in
    // front; those made since get theirs in the order the printer first reaches them.
    let originals = std::mem::take(&mut function.stack_objects);
    let (named, provisional): (Vec<StackObject>, Vec<StackObject>) = originals
        .into_iter()
        .partition(|o| !o.name.starts_with(b"\x01"));
    function.stack_objects.extend(named.iter().cloned());
    let mut objects: crate::hash::HashMap<ByteString, StackObject> = provisional
        .into_iter()
        .map(|o| (o.name.clone(), o))
        .collect();
    let mut names: crate::hash::HashMap<ByteString, ByteString> = crate::hash::HashMap::default();
    let mut taken: crate::hash::HashSet<ByteString> =
        named.iter().map(|o| o.name.clone()).collect();
    for provisional in &order {
        let Some(mut object) = objects.remove(provisional) else {
            continue;
        };
        let base = object.base_name.take().unwrap_or_else(|| "stack".into());
        let mut name = base.clone();
        let mut counter = 0;
        while taken.contains(&name) {
            name = base.with_suffix(format_args!(".{counter}"));
            counter += 1;
        }
        taken.insert(name.clone());
        names.insert(provisional.clone(), name.clone());
        object.name = name;
        function.stack_objects.push(object);
    }
    for block in blocks {
        for argument in context.block(block).arguments().to_vec() {
            if let Type::StackContents(name) = &context.value(argument).ty
                && let Some(final_name) = names.get(name)
            {
                context.set_value_type(argument, Type::StackContents(final_name.clone()));
            }
        }
        for operation in context.block(block).operations().to_vec() {
            for result in context.operation(operation).results().to_vec() {
                if let Type::StackContents(name) = &context.value(result).ty
                    && let Some(final_name) = names.get(name)
                {
                    context.set_value_type(result, Type::StackContents(final_name.clone()));
                }
            }
            let Some(properties) = context.properties_mut::<OperationProperties>(operation) else {
                continue;
            };
            for constraint in properties.operand_constraints.stored_mut() {
                if let Some(Type::StackContents(name)) = constraint
                    && let Some(final_name) = names.get(name)
                {
                    *name = final_name.clone();
                }
            }
            for value in properties.fields_mut() {
                if let PropValue::TrapSlots(slots) = value {
                    for (_, name) in slots.iter_mut() {
                        if let Some(final_name) = names.get(name) {
                            *name = final_name.clone();
                        }
                    }
                    continue;
                }
                let constant = match value {
                    PropValue::Asm(asm) => {
                        for entry in &mut asm.entries {
                            if let Some(a) = &mut entry.address
                                && let Some(c) = &a.address
                                && let AddressTarget::FrameSlot(name) = &c.target
                                && let Some(final_name) = names.get(name)
                            {
                                std::sync::Arc::make_mut(a).address.as_mut().unwrap().target =
                                    AddressTarget::FrameSlot(final_name.clone());
                            }
                        }
                        continue;
                    }
                    PropValue::Mem(address) => address.address.as_mut(),
                    PropValue::Address(constant) => Some(constant),
                    _ => None,
                };
                if let Some(constant) = constant
                    && let AddressTarget::FrameSlot(name) = &mut constant.target
                    && let Some(final_name) = names.get(name)
                {
                    *name = final_name.clone();
                }
            }
        }
    }
    function.slots_named = true;
}

#[cfg(test)]
mod operation_payload_tests {
    use super::*;
    use crate::x86::operands::PropValue;

    #[test]
    fn changing_machine_layout_preserves_probe_and_constraint() {
        let mut p = OperationProperties::default();
        p.operand_constraints.push(Some(Type::State));
        let probe = pseudo_probe::PseudoProbe::parse("7 1 0 0").unwrap();
        p.set_call_probe(Some(probe.clone()));
        p.set_fields(vec![PropValue::Int(2)]);
        assert_eq!(p.call_probe(), Some(&probe));
        let mut copy = p.clone();
        copy.set_call_probe(None);
        assert_eq!(copy, p);
        copy.fields_mut()[0] = PropValue::Int(3);
        assert_ne!(copy, p);
        p.set_fields(Vec::new());
        assert_eq!(p.call_probe(), Some(&probe));
        assert_eq!(p.operand_constraints[0], Some(Type::State));
        assert!(p.fields().is_empty());
    }
}

#[cfg(test)]
mod block_property_tests {
    use super::*;
    #[test]
    fn probe_only_storage_keeps_block_identity_and_clones_independently() {
        let empty = BlockProperties::default();
        let mut source = empty.clone();
        assert_eq!(source.take_jump_table(), None);
        assert!(source.cold.0.is_none());
        source
            .pseudo_probes
            .0
            .push(pseudo_probe::PseudoProbe::parse("7 1 0 0").unwrap());
        assert_eq!(source, empty);
        assert_eq!(format!("{source:?}"), format!("{empty:?}"));
        let selected = BlockProperties {
            cold: source.selected_details(),
            ..Default::default()
        };
        source.pseudo_probes.0.clear();
        assert_eq!(selected.pseudo_probes.0.len(), 1);
        source.irr_loop_weight = Some(4);
        assert_ne!(source, empty);
        assert!(source.selected_details().0.is_none());
    }
}
