//! Arena-owned SSA IR. Handles are context-local and never reused; do not mix contexts.
//! All link mutations go through Context, keeping def/use and both CFG endpoints in sync.
pub mod deferred_uses;
pub mod dense;
pub mod ssa_construction;
mod verify;
pub use dense::{IdMap, IdSet};

/// The operands of an operation or an edge: most have up to three, kept inline.
type OperandList = SmallVec<[OperandId; 3]>;
pub use verify::LazyStr;

pub use crate::hash::{FastBuild, IdHasher};
pub type FastSet<T> = crate::hash::HashSet<T>;
pub type FastMap<K, V> = crate::hash::HashMap<K, V>;
use crate::hash::HashMap;
use smallvec::SmallVec;
use std::any::Any;
use std::borrow::Cow;
use std::collections::BTreeSet;
use std::fmt;
use std::rc::Rc;
use std::sync::{Arc, OnceLock};
pub use verify::{VerifyError, VerifyOptions};

// Store index + 1 so Option<Id> has the same size as Id. Debug and
// hashing still expose the original zero-based usize index.
macro_rules! id {
    ($name:ident) => {
        #[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
        pub struct $name(std::num::NonZeroU32);
        const _: () = assert!(std::mem::size_of::<Option<$name>>() == 4);
        impl $name {
            fn new(index: usize) -> Self {
                let raw = index
                    .checked_add(1)
                    .and_then(|n| u32::try_from(n).ok())
                    .and_then(std::num::NonZeroU32::new)
                    .expect(concat!(
                        "MIR ",
                        stringify!($name),
                        " exceeds 32-bit arena limit"
                    ));
                Self(raw)
            }
            pub fn index(self) -> usize {
                (self.0.get() - 1) as usize
            }
        }
        impl fmt::Debug for $name {
            fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.debug_tuple(stringify!($name))
                    .field(&self.index())
                    .finish()
            }
        }
        impl std::hash::Hash for $name {
            fn hash<H: std::hash::Hasher>(&self, state: &mut H) {
                state.write_usize(self.index());
            }
        }
        impl dense::DenseId for $name {
            fn index(self) -> usize {
                self.index()
            }
        }
    };
}
fn position(n: usize) -> u32 {
    u32::try_from(n).expect("MIR position exceeds 32-bit limit")
}
id!(RegionId);
id!(BlockId);
id!(OperationId);
id!(ValueId);
id!(OperandId);
id!(EdgeId);

/// A packed opcode identity, local to a Context's registry. Dialects register their
/// opcodes in a fixed order, so a dialect can map its own enum onto consecutive ids.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct OpId(u32);
impl OpId {
    pub fn index(self) -> usize {
        self.0 as usize
    }
    /// The id the `index`-th registered opcode of a registry has.
    pub fn from_index(index: usize) -> Self {
        Self(u32::try_from(index).expect("opcode index fits an OpId"))
    }
    /// [`Self::from_index`] for constants.
    pub const fn from_index_const(index: usize) -> Self {
        assert!(index <= u32::MAX as usize, "opcode index fits an OpId");
        Self(index as u32)
    }
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Trait {
    Terminator,
    Keep,
    Unscheduled,
    NoCode,
    /// Two such operations with the same operands and properties may produce different results,
    /// and so may two executions of one: CSE does not merge them, and nothing copies or
    /// rematerializes them (`ARBITRARY`).
    Distinct,
    Rematerializable,
    AsCheapAsMove,
    Clobbers,
    Custom(Cow<'static, str>),
}
/// An opcode's name and traits. The names of a dialect's own opcodes are static strings; parsed
/// MIR may bring others.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct OperationName {
    pub namespace: Option<Cow<'static, str>>,
    pub name: Cow<'static, str>,
    pub traits: BTreeSet<Trait>,
}
impl fmt::Display for OperationName {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self.namespace.as_deref() {
            Some("generic") => write!(f, "g.{}", self.name),
            Some("x86") => write!(f, "x.{}", self.name),
            _ => f.write_str(&self.name),
        }
    }
}
impl OperationName {
    pub fn new(name: impl Into<Cow<'static, str>>) -> Self {
        Self {
            namespace: None,
            name: name.into(),
            traits: BTreeSet::new(),
        }
    }
    pub fn in_namespace(mut self, namespace: impl Into<Cow<'static, str>>) -> Self {
        self.namespace = Some(namespace.into());
        self
    }
    pub fn with_trait(mut self, t: Trait) -> Self {
        self.traits.insert(t);
        self
    }
    pub fn has_trait(&self, t: &Trait) -> bool {
        self.traits.contains(t)
    }
}
impl Trait {
    /// Bit of a built-in trait in an opcode's trait mask; custom traits get theirs from the
    /// registry, after these.
    const BUILTIN: [Trait; 8] = [
        Trait::Terminator,
        Trait::Keep,
        Trait::Unscheduled,
        Trait::NoCode,
        Trait::Distinct,
        Trait::Rematerializable,
        Trait::AsCheapAsMove,
        Trait::Clobbers,
    ];
}
#[derive(Clone, Debug)]
struct OpEntry {
    name: OperationName,
    traits: u64,
}
/// A dialect's opcodes that exist for the whole process: a fixed range of ids in every context
/// that installs them, with names and traits in static tables, so that a context registers
/// nothing for them.
pub struct StaticOps {
    pub namespace: &'static str,
    pub len: usize,
    /// The name of the opcode at this index of the range.
    pub name: fn(usize) -> &'static OperationName,
    /// The index of the opcode with this name, if it is one of the range.
    pub find: fn(&str) -> Option<usize>,
    /// The first index whose opcode may be defined only later, while the program runs (x86's
    /// opcodes made on demand, Python's dynamically created `MIOperationName`s): their traits
    /// are read from their names on each query rather than once at installation.
    pub dynamic_from: usize,
}
impl fmt::Debug for StaticOps {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "StaticOps({}, {})", self.namespace, self.len)
    }
}
#[derive(Clone, Debug)]
struct Installed {
    base: usize,
    ops: &'static StaticOps,
    /// The trait mask of each opcode of the range, in this context's trait bits.
    traits: Arc<[u64]>,
}
/// Where an opcode's entry is: registered in the context, or in an installed static range.
enum Slot<'a> {
    Entry(&'a OpEntry),
    Static(&'a Installed, usize),
}
/// The opcodes a Context knows. An opcode is registered once per (namespace, name).
#[derive(Clone, Debug, Default)]
pub(crate) struct OpRegistry {
    /// The registered opcodes; those after an installed range have ids past it.
    entries: Vec<OpEntry>,
    by_name: HashMap<(Option<Cow<'static, str>>, Cow<'static, str>), OpId>,
    custom_traits: Vec<Cow<'static, str>>,
    installed: Option<Installed>,
}
impl OpRegistry {
    fn trait_bit(&mut self, t: &Trait) -> u64 {
        if let Some(index) = Trait::BUILTIN.iter().position(|known| known == t) {
            return 1 << index;
        }
        let Trait::Custom(name) = t else {
            unreachable!("every built-in trait is listed")
        };
        let index = match self.custom_traits.iter().position(|known| known == name) {
            Some(index) => index,
            None => {
                self.custom_traits.push(name.clone());
                self.custom_traits.len() - 1
            }
        };
        let bit = Trait::BUILTIN.len() + index;
        assert!(bit < 64, "too many custom operation traits");
        1 << bit
    }
    fn trait_mask(&self, t: &Trait) -> Option<u64> {
        if let Some(index) = Trait::BUILTIN.iter().position(|known| known == t) {
            return Some(1 << index);
        }
        let Trait::Custom(name) = t else { return None };
        let index = self.custom_traits.iter().position(|known| known == name)?;
        Some(1 << (Trait::BUILTIN.len() + index))
    }
    fn len(&self) -> usize {
        self.entries.len() + self.installed.as_ref().map_or(0, |i| i.ops.len)
    }
    fn slot(&self, id: OpId) -> Slot<'_> {
        let index = id.index();
        match &self.installed {
            Some(installed) if index >= installed.base => {
                let offset = index - installed.base;
                if offset < installed.ops.len {
                    Slot::Static(installed, offset)
                } else {
                    Slot::Entry(&self.entries[index - installed.ops.len])
                }
            }
            _ => Slot::Entry(&self.entries[index]),
        }
    }
    fn name(&self, id: OpId) -> &OperationName {
        match self.slot(id) {
            Slot::Entry(entry) => &entry.name,
            Slot::Static(installed, offset) => (installed.ops.name)(offset),
        }
    }
    fn traits(&self, id: OpId) -> u64 {
        match self.slot(id) {
            Slot::Entry(entry) => entry.traits,
            Slot::Static(installed, offset) => match installed.traits.get(offset) {
                Some(&traits) => traits,
                None => (installed.ops.name)(offset)
                    .traits
                    .iter()
                    .fold(0, |mask, t| mask | self.trait_mask(t).unwrap_or(0)),
            },
        }
    }
    fn find_static(&self, name: &OperationName) -> Option<OpId> {
        let installed = self.installed.as_ref()?;
        if name.namespace.as_deref() != Some(installed.ops.namespace) {
            return None;
        }
        let offset = (installed.ops.find)(&name.name)?;
        Some(OpId::from_index(installed.base + offset))
    }
    fn install(&mut self, ops: &'static StaticOps, group: impl Fn(usize) -> usize) -> OpId {
        assert!(self.installed.is_none(), "one static range per context");
        let base = self.entries.len();
        // Equal groups have equal traits. Translate the first name in each group
        // in opcode order, preserving the order that assigns custom trait bits.
        let mut masks = Vec::new();
        let traits = (0..ops.dynamic_from.min(ops.len))
            .map(|offset| {
                let index = group(offset);
                if index >= masks.len() {
                    masks.resize(index + 1, None);
                }
                *masks[index].get_or_insert_with(|| {
                    (ops.name)(offset)
                        .traits
                        .iter()
                        .fold(0, |mask, t| mask | self.trait_bit(t))
                })
            })
            .collect();
        self.installed = Some(Installed { base, ops, traits });
        OpId::from_index(base)
    }
    fn register(&mut self, name: OperationName) -> OpId {
        if let Some(id) = self.find_static(&name) {
            debug_assert_eq!(
                self.name(id).traits,
                name.traits,
                "opcode {} registered with traits other than its static ones",
                name.name
            );
            return id;
        }
        let key = (name.namespace.clone(), name.name.clone());
        if let Some(&id) = self.by_name.get(&key) {
            assert_eq!(
                self.name(id).traits,
                name.traits,
                "opcode {key:?} registered twice with different traits"
            );
            return id;
        }
        let traits = name
            .traits
            .iter()
            .fold(0, |mask, t| mask | self.trait_bit(t));
        let id = OpId::from_index(self.len());
        self.entries.push(OpEntry { name, traits });
        self.by_name.insert(key, id);
        id
    }
}
/// What `Context::add_operation` accepts as an opcode: a registered id, or a name that is
/// registered (or found) on use.
pub trait IntoOp {
    fn into_op<T, B>(self, context: &mut Context<T, B>) -> OpId;
}
impl IntoOp for OpId {
    fn into_op<T, B>(self, _: &mut Context<T, B>) -> OpId {
        self
    }
}
impl IntoOp for OperationName {
    fn into_op<T, B>(self, context: &mut Context<T, B>) -> OpId {
        context.register(self)
    }
}
impl IntoOp for &OperationName {
    fn into_op<T, B>(self, context: &mut Context<T, B>) -> OpId {
        context.register(self.clone())
    }
}
impl IntoOp for Arc<OperationName> {
    fn into_op<T, B>(self, context: &mut Context<T, B>) -> OpId {
        context.register((*self).clone())
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ValueProducer {
    Block(BlockId),
    Operation(OperationId),
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OperandOwner {
    Operation(OperationId),
    Edge(EdgeId),
}
/// Immutable type data shared by values. Field access through Value stays
/// read-only, including for dialects whose equality ignores some annotations.
#[derive(Debug)]
pub struct ValueType<T> {
    pub ty: T,
}

pub(crate) trait TypePool<T>: fmt::Debug {
    fn intern(&self, ty: T) -> Rc<ValueType<T>>;
}

impl<T> std::ops::Deref for Value<T> {
    type Target = ValueType<T>;
    fn deref(&self) -> &Self::Target {
        &self.value_type
    }
}

#[derive(Debug)]
pub struct Value<T> {
    value_type: Rc<ValueType<T>>,
    pub owner: ValueProducer,
    number: u32,
    uses: SmallVec<[OperandId; 2]>,
}
impl<T> Value<T> {
    pub fn number(&self) -> usize {
        self.number as usize
    }
    pub fn uses(&self) -> &[OperandId] {
        &self.uses
    }
}
#[derive(Debug)]
pub struct Operand {
    pub owner: OperandOwner,
    number: u32,
    pub value: Option<ValueId>,
}
impl Operand {
    pub fn number(&self) -> usize {
        self.number as usize
    }
}
/// Fixed-layout instruction. Its opcode id selects a registry entry holding its
/// identity and traits; its owned property box may contain a different concrete type for
/// each opcode.
pub struct Operation {
    pub name: OpId,
    properties: Box<dyn Any>,
    pub block: Option<BlockId>,
    operands: OperandList,
    results: SmallVec<[ValueId; 1]>,
}
impl fmt::Debug for Operation {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Operation")
            .field("name", &self.name)
            .field("block", &self.block)
            .field("operands", &self.operands)
            .field("results", &self.results)
            .finish_non_exhaustive()
    }
}
impl Operation {
    /// Checked access to the concrete property type chosen by the dialect.
    pub fn properties<P: Any>(&self) -> Option<&P> {
        self.properties.downcast_ref()
    }

    pub fn operands(&self) -> &[OperandId] {
        &self.operands
    }
    pub fn results(&self) -> &[ValueId] {
        &self.results
    }
}
#[derive(Debug)]
pub struct Block<B> {
    pub label: crate::bytes::ByteString,
    pub properties: B,
    pub parent: RegionId,
    arguments: Vec<ValueId>,
    operations: Vec<OperationId>,
    ins: SmallVec<[EdgeId; 2]>,
    outs: SmallVec<[EdgeId; 2]>,
}
impl<B> Block<B> {
    pub fn arguments(&self) -> &[ValueId] {
        &self.arguments
    }
    pub fn operations(&self) -> &[OperationId] {
        &self.operations
    }
    pub fn incoming(&self) -> &[EdgeId] {
        &self.ins
    }
    pub fn outgoing(&self) -> &[EdgeId] {
        &self.outs
    }
    pub fn terminator(&self) -> Option<OperationId> {
        self.operations.last().copied()
    }
}
#[derive(Debug)]
pub struct BlockEdge {
    pub source: BlockId,
    pub dest: BlockId,
    operands: OperandList,
}
impl BlockEdge {
    pub fn operands(&self) -> &[OperandId] {
        &self.operands
    }
}

/// A region is a block sequence, optionally nested inside an operation.
/// The Context owns all objects, including this region's blocks and their data.
#[derive(Debug)]
pub struct Region {
    blocks: Vec<BlockId>,
    pub container: Option<OperationId>,
}
impl Region {
    pub fn blocks(&self) -> &[BlockId] {
        &self.blocks
    }
}

/// T and B are dialect-owned value types and block properties.
/// Operation properties are owned, type-erased boxes, independently chosen for each opcode.
/// Removed objects retain their IDs as tombstones. Arena memory is released with the Context.
#[derive(Debug)]
pub struct Context<T, B = ()> {
    /// Shared by the contexts made from one ([`Context::with_ops_of`]): the functions of a
    /// module have a context each, and registering the x86 instructions once per function would
    /// cost more than many functions. Registering in one context copies it first.
    ops: Arc<OpRegistry>,
    regions: Vec<Region>,
    block_data: Vec<Block<B>>,
    operations: Vec<Option<Operation>>,
    /// Where each operation was last seen in its block's list: a hint, checked before use, so
    /// that finding an operation's position costs what it moved since, not the block's length.
    positions: Vec<std::cell::Cell<u32>>,
    /// Per block, the position last found in it: passes walk a block forwards, so the next
    /// operation asked for is usually just after it.
    cursors: Vec<std::cell::Cell<u32>>,
    pub(crate) type_pool: Option<Rc<dyn TypePool<T>>>,
    values: Vec<Value<T>>,
    /// Sparse SSA names, including whether a decimal spelling was numbered.
    /// Empty until the first named definition. Numbering follows print order.
    pub(crate) discard_value_names: bool,
    value_names: HashMap<ValueId, (crate::bytes::ByteString, bool)>,
    operands: Vec<Option<Operand>>,
    edges: Vec<Option<BlockEdge>>,
}
impl<T, B> Default for Context<T, B> {
    fn default() -> Self {
        Self::new()
    }
}
impl<T, B> Context<T, B> {
    pub fn new() -> Self {
        Self {
            ops: Arc::default(),
            regions: Vec::new(),
            block_data: Vec::new(),
            operations: Vec::new(),
            positions: Vec::new(),
            cursors: Vec::new(),
            type_pool: None,
            values: Vec::new(),
            discard_value_names: false,
            value_names: HashMap::default(),
            operands: Vec::new(),
            edges: Vec::new(),
        }
    }
    /// The number of block ids the arena has handed out: a bound for [`IdMap`]s of blocks.
    pub fn block_bound(&self) -> usize {
        self.block_data.len()
    }
    /// The number of value ids the arena has handed out.
    pub fn value_bound(&self) -> usize {
        self.values.len()
    }
    /// The number of operation ids the arena has handed out.
    pub fn operation_bound(&self) -> usize {
        self.operations.len()
    }
    /// An empty context that knows the opcodes of `other`, with the same ids.
    pub fn with_ops_of<U, C>(other: &Context<U, C>) -> Self {
        Self {
            ops: Arc::clone(&other.ops),
            ..Self::new()
        }
    }
    /// Share only the opcode registry across threads. The function arenas and
    /// their mutation are local to each context.
    pub(crate) fn with_cached_ops(
        cache: &OnceLock<Arc<OpRegistry>>,
        register: impl FnOnce(&mut Self),
    ) -> Self {
        let ops = cache.get_or_init(|| {
            let mut context = Self::new();
            register(&mut context);
            context.ops
        });
        Self {
            ops: Arc::clone(ops),
            ..Self::new()
        }
    }

    pub fn create_region(&mut self, container: Option<OperationId>) -> RegionId {
        if let Some(op) = container {
            let _ = self.operation(op);
        }
        let id = RegionId::new(self.regions.len());
        self.regions.push(Region {
            blocks: Vec::new(),
            container,
        });
        id
    }
    pub fn region(&self, id: RegionId) -> &Region {
        &self.regions[id.index()]
    }
    pub fn block(&self, id: BlockId) -> &Block<B> {
        &self.block_data[id.index()]
    }
    /// Whether the operation has not been deleted.
    pub fn operation_exists(&self, id: OperationId) -> bool {
        self.operations[id.index()].is_some()
    }
    pub fn operation(&self, id: OperationId) -> &Operation {
        self.operations[id.index()]
            .as_ref()
            .expect("deleted operation")
    }
    pub fn value(&self, id: ValueId) -> &Value<T> {
        &self.values[id.index()]
    }
    pub fn operand(&self, id: OperandId) -> &Operand {
        self.operands[id.index()].as_ref().expect("deleted operand")
    }
    pub fn edge(&self, id: EdgeId) -> &BlockEdge {
        self.edges[id.index()].as_ref().expect("deleted edge")
    }
    pub fn block_properties_mut(&mut self, id: BlockId) -> &mut B {
        &mut self.block_data[id.index()].properties
    }
    pub fn properties_mut<P: Any>(&mut self, id: OperationId) -> Option<&mut P> {
        self.operations[id.index()]
            .as_mut()
            .unwrap()
            .properties
            .downcast_mut()
    }
    pub fn set_operation_name(&mut self, id: OperationId, name: impl IntoOp) {
        let name = name.into_op(self);
        self.operations[id.index()].as_mut().unwrap().name = name;
    }
    /// Register an opcode, or find it if its (namespace, name) is known. Dialects register
    /// theirs in a fixed order to give them stable ids.
    pub fn register(&mut self, name: OperationName) -> OpId {
        Arc::make_mut(&mut self.ops).register(name)
    }
    /// Install a dialect's static opcodes as the next ids: the first is returned, and the
    /// others follow in the range's order.
    pub fn install_static_ops(&mut self, ops: &'static StaticOps) -> OpId {
        self.install_grouped_ops(ops, |offset| offset)
    }

    /// Like `install_static_ops`, with a small group number shared by opcodes
    /// with the same traits.
    pub(crate) fn install_grouped_ops(
        &mut self,
        ops: &'static StaticOps,
        group: impl Fn(usize) -> usize,
    ) -> OpId {
        Arc::make_mut(&mut self.ops).install(ops, group)
    }
    /// The first id of the installed static range, if any.
    pub fn static_ops_base(&self) -> Option<usize> {
        self.ops.installed.as_ref().map(|installed| installed.base)
    }
    /// The id of a registered or static opcode with this (namespace, name).
    pub fn lookup_op(&self, namespace: Option<&str>, name: &str) -> Option<OpId> {
        if let Some(installed) = &self.ops.installed
            && namespace == Some(installed.ops.namespace)
            && let Some(offset) = (installed.ops.find)(name)
        {
            return Some(OpId::from_index(installed.base + offset));
        }
        self.ops
            .by_name
            .get(&(
                namespace.map(|n| Cow::Owned(n.to_owned())),
                Cow::Owned(name.to_owned()),
            ))
            .copied()
    }
    pub fn registered_ops(&self) -> usize {
        self.ops.len()
    }
    pub fn op_name(&self, id: OpId) -> &OperationName {
        self.ops.name(id)
    }
    pub fn op_has_trait(&self, id: OpId, t: &Trait) -> bool {
        self.ops
            .trait_mask(t)
            .is_some_and(|mask| self.ops.traits(id) & mask != 0)
    }
    /// The opcode of an operation that has not been invalidated.
    pub fn try_opcode(&self, op: OperationId) -> Option<OpId> {
        self.operations[op.index()].as_ref().map(|o| o.name)
    }
    /// Whether the operation has not been invalidated.
    pub fn is_live(&self, op: OperationId) -> bool {
        self.operations[op.index()].is_some()
    }
    /// Move the operations of `from` for which `moved` holds to the end of `to`, keeping their
    /// order, in one pass over the block.
    pub fn move_operations_where(
        &mut self,
        from: BlockId,
        to: BlockId,
        moved: impl Fn(OperationId) -> bool,
    ) {
        assert_eq!(self.block(from).parent, self.block(to).parent);
        let (taken, kept): (Vec<_>, Vec<_>) =
            std::mem::take(&mut self.block_data[from.index()].operations)
                .into_iter()
                .partition(|&op| moved(op));
        self.block_data[from.index()].operations = kept;
        for &op in &taken {
            self.operations[op.index()].as_mut().unwrap().block = Some(to);
        }
        self.block_data[to.index()].operations.extend(taken);
    }
    /// Put `block` of a region directly after `after`.
    pub fn move_block_after(&mut self, block: BlockId, after: BlockId) {
        let region = self.block(after).parent;
        assert_eq!(self.block(block).parent, region);
        let blocks = &mut self.regions[region.index()].blocks;
        blocks.retain(|&b| b != block);
        let position = blocks
            .iter()
            .position(|&b| b == after)
            .expect("block of the region");
        blocks.insert(position + 1, block);
    }
    /// Put `block` of a region directly in front of `before`.
    pub fn move_block_before(&mut self, block: BlockId, before: BlockId) {
        let region = self.block(before).parent;
        assert_eq!(self.block(block).parent, region);
        let blocks = &mut self.regions[region.index()].blocks;
        blocks.retain(|&b| b != block);
        let position = blocks
            .iter()
            .position(|&b| b == before)
            .expect("block of the region");
        blocks.insert(position, block);
    }
    /// The opcode of an operation.
    pub fn opcode(&self, op: OperationId) -> OpId {
        self.operation(op).name
    }
    pub fn operation_name(&self, op: OperationId) -> &OperationName {
        self.op_name(self.opcode(op))
    }
    pub fn has_trait(&self, op: OperationId, t: &Trait) -> bool {
        self.op_has_trait(self.opcode(op), t)
    }
    pub fn set_properties<P: Any>(&mut self, id: OperationId, properties: P) {
        self.operations[id.index()].as_mut().unwrap().properties = Box::new(properties);
    }
    pub(crate) fn has_value_names(&self) -> bool {
        !self.value_names.is_empty()
    }
    pub fn value_name(&self, id: ValueId) -> Option<(&crate::bytes::ByteString, bool)> {
        self.value_names
            .get(&id)
            .map(|(name, numbered)| (name, *numbered))
    }

    pub fn copy_value_name(&mut self, from: ValueId, to: ValueId) {
        if let Some(name) = self.value_names.get(&from).cloned() {
            self.value_names.insert(to, name);
        }
    }

    pub fn set_value_name(&mut self, id: ValueId, name: impl Into<crate::bytes::ByteString>) {
        if !self.discard_value_names {
            self.value_names.insert(id, (name.into(), false));
        }
    }
    pub fn set_numbered_value_name(
        &mut self,
        id: ValueId,
        name: impl Into<crate::bytes::ByteString>,
    ) {
        let name = name.into();
        assert!(!name.is_empty() && name.iter().all(u8::is_ascii_digit));
        if !self.discard_value_names {
            self.value_names.insert(id, (name, true));
        }
    }
    fn intern_type(&self, ty: T) -> Rc<ValueType<T>> {
        match &self.type_pool {
            Some(pool) => pool.intern(ty),
            None => Rc::new(ValueType { ty }),
        }
    }
    pub fn set_value_type(&mut self, id: ValueId, ty: T) {
        self.values[id.index()].value_type = self.intern_type(ty);
    }
    pub fn set_block_label(&mut self, id: BlockId, label: impl Into<crate::bytes::ByteString>) {
        self.block_data[id.index()].label = label.into();
    }
    pub fn add_block(
        &mut self,
        region: RegionId,
        label: impl Into<crate::bytes::ByteString>,
        properties: B,
    ) -> BlockId {
        let _ = self.region(region);
        let id = BlockId::new(self.block_data.len());
        self.cursors.push(std::cell::Cell::new(0));
        self.block_data.push(Block {
            label: label.into(),
            properties,
            parent: region,
            arguments: Vec::new(),
            operations: Vec::new(),
            ins: SmallVec::new(),
            outs: SmallVec::new(),
        });
        self.regions[region.index()].blocks.push(id);
        id
    }
    /// Reorder blocks; the list must contain every block exactly once.
    /// Put the operations of a block in another order (the same operations).
    pub fn reorder_operations(&mut self, block: BlockId, order: Vec<OperationId>) {
        assert_eq!(
            order.len(),
            self.block_data[block.index()].operations.len(),
            "the same operations"
        );
        self.block_data[block.index()].operations = order;
    }
    /// Order the incoming edges of each of `blocks` by their sources, in the order of `blocks`, and
    /// by their place there. All their edges must come from `blocks`.
    pub fn sort_incoming_edges(&mut self, blocks: &[BlockId]) {
        for &block in blocks {
            self.block_data[block.index()].ins.clear();
        }
        for &block in blocks {
            for index in 0..self.block_data[block.index()].outs.len() {
                let edge = self.block_data[block.index()].outs[index];
                let dest = self.edge(edge).dest;
                self.block_data[dest.index()].ins.push(edge);
            }
        }
    }
    /// Put `block`, the last block of `region`, in front of the block before it.
    pub fn move_last_block_back(&mut self, region: RegionId, block: BlockId) {
        let blocks = &mut self.regions[region.index()].blocks;
        let last = blocks.len() - 1;
        assert_eq!(blocks[last], block, "the last block");
        blocks.swap(last - 1, last);
    }
    pub fn reorder_blocks(&mut self, region: RegionId, order: Vec<BlockId>) {
        let blocks = &self.region(region).blocks;
        let set: BTreeSet<_> = order.iter().copied().collect();
        assert_eq!(set.len(), blocks.len());
        assert_eq!(order.len(), blocks.len());
        assert_eq!(set, blocks.iter().copied().collect());
        self.regions[region.index()].blocks = order;
    }
    fn add_value(&mut self, owner: ValueProducer, number: usize, ty: T) -> ValueId {
        let id = ValueId::new(self.values.len());
        self.values.push(Value {
            value_type: self.intern_type(ty),
            owner,
            number: position(number),
            uses: SmallVec::new(),
        });
        id
    }
    pub fn add_argument(&mut self, block: BlockId, ty: T) -> ValueId {
        let id = self.add_value(
            ValueProducer::Block(block),
            self.block(block).arguments.len(),
            ty,
        );
        self.block_data[block.index()].arguments.push(id);
        id
    }
    pub fn add_operation<P: Any>(
        &mut self,
        block: BlockId,
        name: impl IntoOp,
        properties: P,
    ) -> OperationId {
        let name = name.into_op(self);
        let id = OperationId::new(self.operations.len());
        self.operations.push(Some(Operation {
            name,
            properties: Box::new(properties),
            block: Some(block),
            operands: SmallVec::new(),
            results: SmallVec::new(),
        }));
        self.positions.push(std::cell::Cell::new(position(
            self.block_data[block.index()].operations.len(),
        )));
        self.block_data[block.index()].operations.push(id);
        id
    }
    /// The position of the placed operation `op` in its block's list. The position it had when
    /// last asked for or moved is tried first, then those around it: edits near an operation
    /// shift it by little.
    pub fn operation_index(&self, op: OperationId) -> usize {
        let block = self.operation(op).block.expect("a placed operation");
        let operations = &self.block_data[block.index()].operations;
        let at = |i: usize| operations.get(i) == Some(&op);
        // Near the operation's own hint, then near the block's cursor, then the whole block.
        // The hints may lie beyond the end of a block that has shrunk since.
        let own = self.positions[op.index()].get() as usize;
        let cursor = self.cursors[block.index()].get() as usize;
        let near = |hint: usize| {
            (0..=4)
                .flat_map(move |distance| [hint + distance, hint.wrapping_sub(distance)])
                .find(|&i| at(i))
        };
        let index = near(own)
            .or_else(|| near(cursor))
            .or_else(|| operations.iter().position(|&o| o == op))
            .expect("the operation is in its block");
        self.positions[op.index()].set(position(index));
        self.cursors[block.index()].set(position(index));
        index
    }
    pub fn add_result(&mut self, op: OperationId, ty: T) -> ValueId {
        let id = self.add_value(
            ValueProducer::Operation(op),
            self.operation(op).results.len(),
            ty,
        );
        self.operations[op.index()]
            .as_mut()
            .unwrap()
            .results
            .push(id);
        id
    }
    /// Python's `operation.results.pop()`: drops the last result, which nothing may use.
    pub fn pop_result(&mut self, op: OperationId) -> ValueId {
        let id = *self.operation(op).results.last().expect("a result to pop");
        assert!(
            self.value(id).uses.is_empty(),
            "a popped result is still used"
        );
        self.operations[op.index()].as_mut().unwrap().results.pop();
        id
    }
    fn operand_list(&self, owner: OperandOwner) -> &[OperandId] {
        match owner {
            OperandOwner::Operation(o) => self.operation(o).operands(),
            OperandOwner::Edge(e) => self.edge(e).operands(),
        }
    }
    fn operand_list_mut(&mut self, owner: OperandOwner) -> &mut OperandList {
        match owner {
            OperandOwner::Operation(o) => {
                &mut self.operations[o.index()].as_mut().unwrap().operands
            }
            OperandOwner::Edge(e) => &mut self.edges[e.index()].as_mut().unwrap().operands,
        }
    }
    pub fn add_operand(&mut self, owner: OperandOwner, value: Option<ValueId>) -> OperandId {
        self.insert_operand(owner, self.operand_list(owner).len(), value)
    }
    pub fn insert_operand(
        &mut self,
        owner: OperandOwner,
        index: usize,
        value: Option<ValueId>,
    ) -> OperandId {
        assert!(index <= self.operand_list(owner).len());
        if let Some(v) = value {
            let _ = self.value(v);
        }
        let id = OperandId::new(self.operands.len());
        self.operands.push(Some(Operand {
            owner,
            number: position(index),
            value,
        }));
        self.operand_list_mut(owner).insert(index, id);
        self.renumber_operands(owner, index + 1);
        if let Some(v) = value {
            self.values[v.index()].uses.push(id);
        }
        id
    }
    /// Write the positions of the operands of `owner` from `start` on, after an edit of the list.
    fn renumber_operands(&mut self, owner: OperandOwner, start: usize) {
        for i in start..self.operand_list(owner).len() {
            let id = self.operand_list(owner)[i];
            self.operands[id.index()].as_mut().unwrap().number = position(i);
        }
    }
    pub fn set_operand(&mut self, id: OperandId, value: Option<ValueId>) {
        if let Some(v) = value {
            let _ = self.value(v);
        }
        if let Some(old) = self.operand(id).value {
            // Each operand occurs once. Clears tend to consume earlier uses,
            // replacements later ones. Keep all surviving uses in order.
            let uses = &mut self.values[old.index()].uses;
            let index = if value.is_none() {
                uses.iter().position(|&u| u == id)
            } else {
                uses.iter().rposition(|&u| u == id)
            };
            uses.remove(index.expect("operand in the old value's use list"));
        }
        self.operands[id.index()].as_mut().unwrap().value = value;
        if let Some(v) = value {
            self.values[v.index()].uses.push(id);
        }
    }
    /// Make `uses` the use list of `value`, and `value` what each of them reads: for a pass that
    /// kept the lists aside (`deferred_uses`).
    pub(crate) fn set_use_list(&mut self, value: ValueId, uses: Vec<OperandId>) {
        for &id in &uses {
            self.operands[id.index()].as_mut().unwrap().value = Some(value);
        }
        self.values[value.index()].uses = uses.into();
    }
    pub fn replace_uses_with(&mut self, old: ValueId, new: Option<ValueId>) {
        if new == Some(old) {
            return;
        }
        if let Some(v) = new {
            let _ = self.value(v);
        }
        let uses = std::mem::take(&mut self.values[old.index()].uses);
        for &id in &uses {
            self.operands[id.index()].as_mut().unwrap().value = new;
        }
        if let Some(v) = new {
            self.values[v.index()].uses.extend(uses);
        }
    }
    /// Returns old-index -> new-index mapping for dialect side tables.
    pub fn remove_operands(
        &mut self,
        owner: OperandOwner,
        start: usize,
        count: usize,
    ) -> Vec<Option<usize>> {
        let len = self.operand_list(owner).len();
        self.drop_operands(owner, start, count);
        (0..len)
            .map(|i| {
                if i < start {
                    Some(i)
                } else if i < start + count {
                    None
                } else {
                    Some(i - count)
                }
            })
            .collect()
    }
    /// [`Self::remove_operands`] without the mapping.
    fn drop_operands(&mut self, owner: OperandOwner, start: usize, count: usize) {
        let len = self.operand_list(owner).len();
        assert!(start <= len && count <= len - start);
        let removed: OperandList = self
            .operand_list_mut(owner)
            .drain(start..start + count)
            .collect();
        for id in removed {
            self.set_operand(id, None);
            self.operands[id.index()] = None;
        }
        self.renumber_operands(owner, start);
    }
    /// Detaches the argument; callers must redirect its remaining uses.
    pub fn remove_block_argument(&mut self, arg: ValueId) {
        let ValueProducer::Block(b) = self.value(arg).owner else {
            panic!("expected block argument")
        };
        let index = self.value(arg).number();
        assert_eq!(self.block(b).arguments[index], arg);
        for e in self.block(b).ins.clone() {
            self.drop_operands(OperandOwner::Edge(e), index, 1);
        }
        self.block_data[b.index()].arguments.remove(index);
        for (i, v) in self.block_data[b.index()].arguments.iter().enumerate() {
            self.values[v.index()].number = position(i);
        }
    }
    /// Take an empty block with no edges out of its region; nothing may use its arguments.
    pub fn remove_block(&mut self, block: BlockId) {
        self.check_removable(block);
        let region = self.block(block).parent;
        self.regions[region.index()].blocks.retain(|&b| b != block);
    }

    /// [`Self::remove_block`] of several blocks of `region`, with one pass over its blocks.
    pub fn remove_blocks(&mut self, region: RegionId, blocks: &crate::hash::HashSet<BlockId>) {
        for &block in blocks {
            self.check_removable(block);
            assert_eq!(self.block(block).parent, region, "a block of the region");
        }
        self.regions[region.index()]
            .blocks
            .retain(|b| !blocks.contains(b));
    }

    fn check_removable(&self, block: BlockId) {
        let data = self.block(block);
        assert!(
            data.ins.is_empty() && data.outs.is_empty() && data.operations.is_empty(),
            "remove_block needs an empty, unconnected block"
        );
        assert!(
            data.arguments
                .iter()
                .all(|&a| self.value(a).uses.is_empty()),
            "a removed block's arguments are still used"
        );
    }
    /// Put the block's outgoing edges in another order (the same edges).
    pub fn set_outgoing_order(&mut self, block: BlockId, order: Vec<EdgeId>) {
        let mut sorted = order.clone();
        sorted.sort_by_key(|e| e.0);
        let mut current = self.block(block).outs.clone();
        current.sort_by_key(|e| e.0);
        assert_eq!(sorted[..], current[..], "the same edges in another order");
        self.block_data[block.index()].outs = order.into();
    }
    pub fn add_successor(&mut self, source: BlockId, dest: BlockId, values: &[ValueId]) -> EdgeId {
        self.insert_successor(source, self.block(source).outs.len(), dest, values)
    }
    pub fn insert_successor(
        &mut self,
        source: BlockId,
        index: usize,
        dest: BlockId,
        values: &[ValueId],
    ) -> EdgeId {
        assert!(index <= self.block(source).outs.len());
        assert_eq!(
            self.block(source).parent,
            self.block(dest).parent,
            "CFG edges cannot cross regions"
        );
        for &v in values {
            let _ = self.value(v);
        }
        let id = EdgeId::new(self.edges.len());
        self.edges.push(Some(BlockEdge {
            source,
            dest,
            operands: SmallVec::new(),
        }));
        self.block_data[source.index()].outs.insert(index, id);
        self.block_data[dest.index()].ins.push(id);
        for &v in values {
            self.add_operand(OperandOwner::Edge(id), Some(v));
        }
        id
    }
    pub fn set_edge_source(&mut self, e: EdgeId, source: BlockId) {
        assert_eq!(
            self.block(source).parent,
            self.block(self.edge(e).dest).parent,
            "CFG edges cannot cross regions"
        );
        let old = self.edge(e).source;
        if old == source {
            return;
        }
        self.block_data[old.index()].outs.retain(|id| *id != e);
        self.block_data[source.index()].outs.push(e);
        self.edges[e.index()].as_mut().unwrap().source = source;
    }
    pub fn set_edge_destination(&mut self, e: EdgeId, dest: BlockId, values: Option<&[ValueId]>) {
        assert_eq!(
            self.block(dest).parent,
            self.block(self.edge(e).source).parent,
            "CFG edges cannot cross regions"
        );
        if let Some(vs) = values {
            for &v in vs {
                let _ = self.value(v);
            }
        }
        let old = self.edge(e).dest;
        if old != dest {
            self.block_data[old.index()].ins.retain(|id| *id != e);
            self.block_data[dest.index()].ins.push(e);
            self.edges[e.index()].as_mut().unwrap().dest = dest;
        }
        if let Some(values) = values {
            self.drop_operands(OperandOwner::Edge(e), 0, self.edge(e).operands.len());
            for &v in values {
                self.add_operand(OperandOwner::Edge(e), Some(v));
            }
        }
    }
    pub fn remove_edge(&mut self, e: EdgeId) {
        let (s, d) = (self.edge(e).source, self.edge(e).dest);
        self.block_data[s.index()].outs.retain(|id| *id != e);
        self.block_data[d.index()].ins.retain(|id| *id != e);
        self.drop_operands(OperandOwner::Edge(e), 0, self.edge(e).operands.len());
        self.edges[e.index()] = None;
    }
    pub fn move_operation(&mut self, op: OperationId, block: BlockId, index: usize) {
        let _ = self.block(block);
        let old = self.operation(op).block;
        if let Some(b) = old {
            assert_eq!(
                self.block(b).parent,
                self.block(block).parent,
                "operation movement is confined to a region"
            );
            let remaining = self.block(block).operations.len() - usize::from(b == block);
            assert!(index <= remaining);
            let old_index = self.operation_index(op);
            self.block_data[b.index()].operations.remove(old_index);
        }
        self.block_data[block.index()].operations.insert(index, op);
        self.positions[op.index()].set(position(index));
        self.operations[op.index()].as_mut().unwrap().block = Some(block);
    }
    /// Make the result `value` of one operation the next result of `op` instead.
    pub fn transfer_result(&mut self, value: ValueId, op: OperationId) {
        let ValueProducer::Operation(old) = self.value(value).owner else {
            panic!("a result")
        };
        self.operations[old.index()]
            .as_mut()
            .unwrap()
            .results
            .retain(|r| *r != value);
        let number = self.operation(op).results.len();
        self.operations[op.index()]
            .as_mut()
            .unwrap()
            .results
            .push(value);
        self.values[value.index()].owner = ValueProducer::Operation(op);
        self.values[value.index()].number = position(number);
    }
    pub fn invalidate_operation(&mut self, op: OperationId) {
        assert!(
            !self.regions.iter().any(|r| r.container == Some(op)),
            "remove nested regions before deleting their container"
        );
        assert!(
            self.operation(op)
                .results
                .iter()
                .all(|&v| self.value(v).uses.is_empty()),
            "operation results still used"
        );
        if let Some(b) = self.operation(op).block {
            let index = self.operation_index(op);
            self.block_data[b.index()].operations.remove(index);
        }
        self.drop_operands(
            OperandOwner::Operation(op),
            0,
            self.operation(op).operands.len(),
        );
        self.operations[op.index()] = None;
    }
    pub fn value_block(&self, v: ValueId) -> Option<BlockId> {
        match self.value(v).owner {
            ValueProducer::Block(b) => Some(b),
            ValueProducer::Operation(o) => {
                self.operations[o.index()].as_ref().and_then(|op| op.block)
            }
        }
    }
    pub fn successors(&self, b: BlockId) -> Vec<BlockId> {
        self.block(b)
            .outs
            .iter()
            .map(|&e| self.edge(e).dest)
            .collect()
    }
    pub fn predecessors(&self, b: BlockId) -> Vec<BlockId> {
        self.block(b)
            .ins
            .iter()
            .map(|&e| self.edge(e).source)
            .collect()
    }
    /// The destinations of `b`'s outgoing edges, in edge order, without building a list.
    pub fn successors_iter(&self, b: BlockId) -> impl Iterator<Item = BlockId> + '_ {
        self.block(b).outs.iter().map(|&e| self.edge(e).dest)
    }
    /// The sources of `b`'s incoming edges, in edge order, without building a list.
    pub fn predecessors_iter(&self, b: BlockId) -> impl Iterator<Item = BlockId> + '_ {
        self.block(b).ins.iter().map(|&e| self.edge(e).source)
    }
    pub fn is_critical_edge(&self, e: EdgeId) -> bool {
        self.block(self.edge(e).source).outs.len() > 1
            && self.block(self.edge(e).dest).ins.len() > 1
    }
    pub fn critical_edges(&self, region: RegionId) -> Vec<EdgeId> {
        self.region(region)
            .blocks
            .iter()
            .flat_map(|&b| self.block(b).outs.iter().copied())
            .filter(|&e| self.is_critical_edge(e))
            .collect()
    }
    /// Preserves the outgoing slot and original destination edge/operands. Caller adds a terminator.
    pub fn split_edge(
        &mut self,
        e: EdgeId,
        label: impl Into<crate::bytes::ByteString>,
        properties: B,
    ) -> BlockId {
        let source = self.edge(e).source;
        let region = self.block(source).parent;
        let b = self.split_edge_unplaced(e, label, properties);
        self.regions[region.index()].blocks.pop();
        let pos = self
            .region(region)
            .blocks
            .iter()
            .position(|&id| id == source)
            .unwrap();
        self.regions[region.index()].blocks.insert(pos + 1, b);
        b
    }

    /// [`Self::split_edge`], with the new block left last in its region: many splits are put in
    /// place at once by [`Self::place_split_blocks`].
    pub fn split_edge_unplaced(
        &mut self,
        e: EdgeId,
        label: impl Into<crate::bytes::ByteString>,
        properties: B,
    ) -> BlockId {
        let source = self.edge(e).source;
        let slot = self
            .block(source)
            .outs
            .iter()
            .position(|&id| id == e)
            .unwrap();
        let region = self.block(source).parent;
        let b = self.add_block(region, label, properties);
        self.set_edge_source(e, b);
        self.insert_successor(source, slot, b, &[]);
        b
    }

    /// Put the blocks of `splits`, (source, block) in the order [`Self::split_edge_unplaced`]
    /// made them, where [`Self::split_edge`] would have: each directly after its source, so the
    /// later of two splits of one source comes first. They are the last blocks of their region;
    /// their sources are not among them.
    pub fn place_split_blocks(&mut self, region: RegionId, splits: &[(BlockId, BlockId)]) {
        if splits.is_empty() {
            return;
        }
        let mut after: crate::hash::HashMap<BlockId, Vec<BlockId>> = Default::default();
        for &(source, block) in splits {
            after.entry(source).or_default().push(block);
        }
        let blocks = &mut self.regions[region.index()].blocks;
        let kept = blocks.len() - splits.len();
        debug_assert!(
            blocks[kept..]
                .iter()
                .zip(splits)
                .all(|(&block, &(_, split))| block == split),
            "the split blocks last, in order"
        );
        let mut order = Vec::with_capacity(blocks.len());
        for &block in &blocks[..kept] {
            order.push(block);
            if let Some(new) = after.get(&block) {
                order.extend(new.iter().rev());
            }
        }
        assert_eq!(
            order.len(),
            blocks.len(),
            "every split block after its source"
        );
        *blocks = order;
    }
}

/// The blocks and edges of all regions, each block's edges in their order.
impl<T, B> crate::graph::Graph for Context<T, B> {
    type Node = BlockId;
    fn successors(&self, node: BlockId) -> impl Iterator<Item = BlockId> {
        self.successors_iter(node)
    }
    fn predecessors(&self, node: BlockId) -> impl Iterator<Item = BlockId> {
        self.predecessors_iter(node)
    }
}

#[cfg(test)]
mod static_traits_tests {
    use super::*;
    use crate::mir::{generic, x86_instructions, x86_ops};
    use crate::x86::instructions::{INSTRUCTIONS, Opcode};

    #[test]
    fn instruction_masks_follow_registration_order() {
        for foreign in [false, true] {
            let mut context = Context::<()>::new();
            generic::register_generic_ops(&mut context);
            x86_ops::register_x86_ops(&mut context);
            if foreign {
                Arc::make_mut(&mut context.ops).trait_bit(&Trait::Custom("foreign".into()));
            }
            let mut reference = (*context.ops).clone();
            x86_instructions::install_x86_instructions(&mut context);
            // Reconstruct the old ungrouped masks from all the names.
            for i in 0..INSTRUCTIONS.len() {
                let id = Opcode::from_index(i).unwrap().op_id();
                let mask = context
                    .op_name(id)
                    .traits
                    .iter()
                    .fold(0, |bits, t| bits | reference.trait_bit(t));
                assert_eq!(context.ops.traits(id), mask, "opcode {i}");
            }
            assert_eq!(context.ops.custom_traits, reference.custom_traits);
            let traits = Trait::BUILTIN
                .into_iter()
                .chain(reference.custom_traits.into_iter().map(Trait::Custom))
                .collect::<Vec<_>>();
            for i in 0..INSTRUCTIONS.len() {
                let id = Opcode::from_index(i).unwrap().op_id();
                for t in &traits {
                    assert_eq!(
                        context.op_has_trait(id, t),
                        context.op_name(id).has_trait(t),
                        "opcode {i}, {t:?}"
                    );
                }
            }
        }
    }
}

#[cfg(test)]
mod compact_id_tests {
    use super::*;
    use std::hash::{BuildHasher, RandomState};

    #[test]
    fn handles_expose_the_original_index() {
        let state = RandomState::new();
        for i in [0, 1, u32::MAX as usize - 1] {
            let id = ValueId::new(i);
            assert_eq!(id.index(), i);
            assert_eq!(format!("{id:?}"), format!("ValueId({i})"));
            assert_eq!(state.hash_one(id), state.hash_one(i));
        }
        assert_eq!(position(u32::MAX as usize), u32::MAX);
    }

    #[test]
    #[should_panic(expected = "MIR ValueId exceeds 32-bit arena limit")]
    fn handle_overflow() {
        ValueId::new(u32::MAX as usize);
    }

    #[test]
    #[cfg(target_pointer_width = "64")]
    #[should_panic(expected = "MIR position exceeds 32-bit limit")]
    fn position_overflow() {
        position(1usize << 32);
    }
}

#[cfg(test)]
mod value_name_tests {
    use super::*;
    #[test]
    fn empty_function_storage_and_numbered_names() {
        let mut cx = Context::<()>::new();
        let region = cx.create_region(None);
        let block = cx.add_block(region, "entry", ());
        let a = cx.add_argument(block, ());
        let b = cx.add_argument(block, ());
        assert_eq!(cx.value_names.capacity(), 0);
        assert!(cx.value_name(a).is_none());
        cx.set_numbered_value_name(a, "7");
        cx.copy_value_name(a, b);
        cx.set_value_name(a, "7");
        assert!(matches!(cx.value_name(a), Some((_, false))));
        assert!(matches!(cx.value_name(b), Some((_, true))));
    }
}
