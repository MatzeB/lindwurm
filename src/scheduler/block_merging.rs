//! Block merging (Python `scheduler/block_merging.py`, `x86_merge_identical_blocks` of
//! `x86/passes.py`): one copy of blocks that hold the same instructions and lead to the same
//! places.
//!
//! Runs after register allocation, frame lowering and the last pass that adds instructions to
//! blocks, before block layout. Two blocks are the same when their operations pair up in order
//! with equal opcodes, properties and result registers, read the same registers and stack
//! contents, end in terminators with the same successors and pass them the same registers. The
//! predecessors of the second go to the first and the second is removed. A value from outside
//! that both read is the same value, or two that share a home (register and subregister, a stack
//! object's contents, the state); for the latter the kept block gets an argument, which each
//! predecessor feeds with its own. Two `arbitrary` instances without a register pair up without
//! one: either read takes any bits. Merging repeats until nothing changes. Reads of such instances
//! that end up away from their instance's block, as in a shared tail, get one of their own
//! (`localize_unallocated_arbitrary`).
//!
//! The unwinder's view of the frame and of the callee-saved registers at the top of both blocks
//! must agree as well (`unwind_entry_states`). The entry, landing pads, blocks a `blockaddress`
//! names, blocks that are their own successor and blocks whose values are used outside them stay
//! as they are, as does the never-taken exit trap of an infinite loop. A predecessor that reaches
//! both blocks may use one edge when both transfers carry values from the same homes. A jump
//! table remaps its entries to the kept edge, and an ordinary conditional can become an
//! unconditional jump. Indirect jumps without tables and exception or abnormal dispatch edges
//! keep their original targets.
//!
//! With [`CommonTails`], blocks that only end the same share those instructions as well, if there
//! are at least `minimum` of them. The tail goes into a block of its own behind the block of the
//! group that runs most often, and the others jump there. Only blocks that run at most
//! `frequency` times per call of the function take that jump; a block that runs more often joins
//! only where the whole of it is the tail of the others. Whole blocks merge again afterwards,
//! since blocks in front of one tail may now be the same.
use crate::bytes::{ByteStrExt, ByteString};
use crate::graph::branch_probability::probabilities_from_weights;
use crate::hash::{HashMap, HashSet};

use crate::ir::{
    BlockId, EdgeId, OperandId, OperandOwner, OperationId, Trait, ValueId, ValueProducer,
};
use crate::mir::emitted_blocks::never_reached;
use crate::mir::generic::GenericOp;
use crate::mir::{
    BlockProperties, Context, FunctionProperty, MIFunction, OperationProperties, Type,
    has_profiled_probabilities, remap_jump_table_edges, set_successor_probabilities,
    successor_probabilities,
};
use crate::regalloc::support::{assigned_register, localize_unallocated_arbitrary};
use crate::x86::emit::unwind::{unwind_entry_states, unwind_state_after};
use crate::x86::instructions::ControlFlow;
use crate::x86::passes::{self_contained, shape};
use crate::x86::registers::{Register, SubRegIndex};

/// Where a value is: values with equal homes are the same bits in the same place, whatever
/// defined them (Python's `_home`).
#[derive(Clone, Debug, PartialEq)]
enum Home {
    Register(Register, Option<SubRegIndex>),
    Stack(crate::bytes::ByteString),
    Type(Type),
}

fn home(cx: &Context, value: ValueId) -> Home {
    let ty = &cx.value(value).ty;
    if let Some(register) = assigned_register(cx, value) {
        let subregister = match ty {
            Type::Register(fixed) => fixed.subregister,
            Type::Class(class) => class.subregister,
            _ => unreachable!("an assigned register is a register or class constraint"),
        };
        return Home::Register(register, subregister);
    }
    if let Type::StackContents(object) = ty {
        return Home::Stack(object.clone());
    }
    Home::Type(ty.clone())
}

/// Stack contents constraints all match: the operand's value says which object.
fn same_constraint(a: &Option<Type>, b: &Option<Type>) -> bool {
    match (a, b) {
        (Some(Type::StackContents(_)), Some(Type::StackContents(_))) => true,
        _ => a == b,
    }
}

/// Whether two operations of one opcode emit the same, as far as their properties say.
fn same_properties(cx: &Context, x: OperationId, y: OperationId) -> bool {
    let a = cx.properties::<OperationProperties>(x);
    let b = cx.properties::<OperationProperties>(y);
    let (Some(a), Some(b)) = (a, b) else {
        return a.is_none() && b.is_none();
    };
    a.generic() == b.generic()
        && a.fields() == b.fields()
        && a.operand_constraints.len() == b.operand_constraints.len()
        && a.operand_constraints
            .iter()
            .zip(&b.operand_constraints)
            .all(|(p, q)| same_constraint(p, q))
}

/// The type of a block argument that stands for `value` in its home: what its defining
/// instruction asked of the register.
fn argument_type(cx: &Context, value: ValueId) -> Type {
    let mut ty = cx.value(value).ty.clone();
    match &mut ty {
        Type::Class(class) => class.early_clobber = false,
        Type::Register(fixed) => fixed.early_clobber = false,
        _ => {}
    }
    ty
}

fn local(cx: &Context, use_: OperandId, block: BlockId) -> bool {
    match cx.operand(use_).owner {
        OperandOwner::Edge(edge) => cx.edge(edge).source == block,
        OperandOwner::Operation(owner) => cx.operation(owner).block == Some(block),
    }
}

/// Whether `block` ends the way another block may too.
fn ends_alike(cx: &Context, block: BlockId, entry: BlockId) -> bool {
    let data = cx.block(block);
    if block == entry || data.operations().is_empty() || data.incoming().is_empty() {
        return false;
    }
    if data.properties.landing_pad || data.properties.block_address.is_some() {
        return false;
    }
    if data.properties.abnormal_entry || never_reached(cx, block) {
        return false;
    }
    if !matches!(
        shape(cx, block),
        Some(
            ControlFlow::Jump
                | ControlFlow::Conditional
                | ControlFlow::Exit
                | ControlFlow::NoReturn
        )
    ) {
        return false;
    }
    !data
        .outgoing()
        .iter()
        .any(|&edge| cx.edge(edge).dest == block)
}

fn candidate(cx: &Context, block: BlockId, entry: BlockId) -> bool {
    ends_alike(cx, block, entry) && self_contained(cx, block)
}

#[derive(Clone, Copy, PartialEq, Eq, Hash)]
enum Signature {
    Operation(crate::ir::OpId),
    Separator,
    Destination(BlockId),
}

fn signature(cx: &Context, block: BlockId) -> Vec<Signature> {
    let data = cx.block(block);
    data.operations()
        .iter()
        .map(|&op| Signature::Operation(cx.opcode(op)))
        .chain([Signature::Separator])
        .chain(
            data.outgoing()
                .iter()
                .map(|&edge| Signature::Destination(cx.edge(edge).dest)),
        )
        .collect()
}

/// What one block reads from outside, each mapped to what the other reads in its place, in the
/// order first read (Python's dict).
#[derive(Default)]
struct Outside {
    pairs: Vec<(ValueId, ValueId)>,
    index: HashMap<ValueId, usize>,
}
impl Outside {
    fn get(&self, value: ValueId) -> Option<ValueId> {
        self.index.get(&value).map(|&i| self.pairs[i].1)
    }
    fn insert(&mut self, value: ValueId, partner: ValueId) {
        debug_assert!(!self.index.contains_key(&value));
        self.index.insert(value, self.pairs.len());
        self.pairs.push((value, partner));
    }
}

struct Matching<'a> {
    cx: &'a Context,
    positions_a: HashMap<ValueId, (usize, usize)>,
    positions_b: HashMap<ValueId, (usize, usize)>,
    outside: Outside,
}
impl Matching<'_> {
    fn same_value(&mut self, a: Option<ValueId>, b: Option<ValueId>) -> bool {
        let (a, b) = match (a, b) {
            (Some(a), Some(b)) => (a, b),
            (None, None) => return true,
            _ => return false,
        };
        let position_a = self.positions_a.get(&a);
        let position_b = self.positions_b.get(&b);
        if position_a.is_some() || position_b.is_some() {
            return position_a == position_b;
        }
        if any_bits(self.cx, a) && any_bits(self.cx, b) {
            // Either read takes any bits: the kept block's own will do, and no argument stands
            // for them, which would need a register.
            return true;
        }
        if let Some(known) = self.outside.get(a) {
            return known == b;
        }
        if a != b && home(self.cx, a) != home(self.cx, b) {
            return false;
        }
        self.outside.insert(a, b);
        true
    }
}

/// Whether `value` is an `arbitrary` that allocation gave no register: uncommitted then, so its
/// read takes any bits (`mir/arbitrary.py`).
fn any_bits(cx: &Context, value: ValueId) -> bool {
    matches!(cx.value(value).owner, ValueProducer::Operation(op) if cx.opcode(op) == GenericOp::Arbitrary.id())
        && assigned_register(cx, value).is_none()
}

/// Whether matched frame stores can use either private stack object: `a` and `b`, their results in
/// blocks `left` and `right`, are the contents of two objects at one place in the frame.
fn same_colored_stack_result(
    cx: &Context,
    function: &MIFunction,
    a: ValueId,
    b: ValueId,
    left: BlockId,
    right: BlockId,
) -> bool {
    let (Type::StackContents(first), Type::StackContents(second)) =
        (&cx.value(a).ty, &cx.value(b).ty)
    else {
        return false;
    };
    if !function
        .properties
        .contains(&FunctionProperty::FrameLowered)
    {
        return false;
    }
    let object = |name: &ByteString| {
        function
            .stack_objects
            .iter()
            .find(|object| object.name == *name)
            .expect("a stack object")
    };
    let (x, y) = (object(first), object(second));
    let read_in = |value: ValueId, block: BlockId| {
        cx.value(value).uses().iter().all(|&use_| {
            matches!(cx.operand(use_).owner, OperandOwner::Operation(owner)
                if cx.operation(owner).block == Some(block))
        })
    };
    // At this point the paired instructions' concrete memory operands already match. No use may
    // take either logical slot version outside its block.
    x.does_not_escape
        && y.does_not_escape
        && x.offset.is_some()
        && x.offset == y.offset
        && x.size_bytes == y.size_bytes
        && read_in(a, left)
        && read_in(b, right)
}

/// Check that the stack objects of `a` and `b` correspond one to one over the whole matched
/// suffix `xs` and `ys`, including what is live into it and what the edges out pass.
fn slot_mapping_agrees(
    cx: &Context,
    a: BlockId,
    b: BlockId,
    xs: &[OperationId],
    ys: &[OperationId],
) -> bool {
    let passed = |operands: &[OperandId]| -> Vec<Option<ValueId>> {
        operands.iter().map(|&o| cx.operand(o).value).collect()
    };
    let values = |block: BlockId, operations: &[OperationId]| {
        let mut values: Vec<Option<ValueId>> = Vec::new();
        for &operation in operations {
            let operation = cx.operation(operation);
            values.extend(operation.results().iter().copied().map(Some));
            values.extend(passed(operation.operands()));
        }
        for &edge in cx.block(block).outgoing() {
            values.extend(passed(cx.edge(edge).operands()));
        }
        values
    };
    let (of_a, of_b) = (values(a, xs), values(b, ys));
    assert_eq!(of_a.len(), of_b.len());
    let mut left: HashMap<&ByteString, &ByteString> = HashMap::default();
    let mut right: HashMap<&ByteString, &ByteString> = HashMap::default();
    for (x, y) in of_a.into_iter().zip(of_b) {
        let (Some(x), Some(y)) = (x, y) else { continue };
        let Type::StackContents(first) = &cx.value(x).ty else {
            continue;
        };
        let Type::StackContents(second) = &cx.value(y).ty else {
            return false;
        };
        if *left.entry(first).or_insert(second) != second
            || *right.entry(second).or_insert(first) != first
        {
            return false;
        }
    }
    true
}

/// What the last `count` operations of `a` and its edges out read from outside them, each mapped
/// to what those of `b` read in its place; if the two do not emit the same, the number of
/// operations behind the last pair that differs, which may still agree.
fn match_tails(
    cx: &Context,
    function: &MIFunction,
    a: BlockId,
    b: BlockId,
    count: usize,
) -> Result<Outside, usize> {
    let mut matching = Matching {
        cx,
        positions_a: HashMap::default(),
        positions_b: HashMap::default(),
        outside: Outside::default(),
    };
    let (ops_a, ops_b) = (cx.block(a).operations(), cx.block(b).operations());
    let xs = &ops_a[ops_a.len() - count..];
    let ys = &ops_b[ops_b.len() - count..];
    let mut colored = false;
    for (index, (&x, &y)) in xs.iter().zip(ys).enumerate() {
        let differs = Err(count - index - 1);
        if cx.opcode(x) != cx.opcode(y) || !same_properties(cx, x, y) {
            return differs;
        }
        let (x, y) = (cx.operation(x), cx.operation(y));
        if x.operands().len() != y.operands().len() || x.results().len() != y.results().len() {
            return differs;
        }
        for (&p, &q) in x.operands().iter().zip(y.operands()) {
            if !matching.same_value(cx.operand(p).value, cx.operand(q).value) {
                return differs;
            }
        }
        for (number, (&r, &s)) in x.results().iter().zip(y.results()).enumerate() {
            if cx.value(r).ty != cx.value(s).ty {
                if !same_colored_stack_result(cx, function, r, s, a, b) {
                    return differs;
                }
                colored = true;
            }
            matching.positions_a.insert(r, (index, number));
            matching.positions_b.insert(s, (index, number));
        }
    }
    let (outs_a, outs_b) = (cx.block(a).outgoing(), cx.block(b).outgoing());
    for (&e, &f) in outs_a.iter().zip(outs_b) {
        let (e, f) = (cx.edge(e), cx.edge(f));
        if e.dest != f.dest || e.operands().len() != f.operands().len() {
            return Err(0);
        }
        for (&p, &q) in e.operands().iter().zip(f.operands()) {
            if !matching.same_value(cx.operand(p).value, cx.operand(q).value) {
                return Err(0);
            }
        }
    }
    if colored && !slot_mapping_agrees(cx, a, b, xs, ys) {
        return Err(0);
    }
    Ok(matching.outside)
}

/// What `a` reads from outside, its arguments included, each mapped to what `b` reads in its
/// place; None if the two do not emit the same.
fn match_blocks(cx: &Context, function: &MIFunction, a: BlockId, b: BlockId) -> Option<Outside> {
    let count = cx.block(a).operations().len();
    if count != cx.block(b).operations().len() {
        return None;
    }
    match_tails(cx, function, a, b, count).ok()
}

fn is_argument_of(cx: &Context, value: ValueId, block: BlockId) -> bool {
    cx.value(value).owner == ValueProducer::Block(block)
}

/// For each argument of `a` that `a` does not read, an argument of `b` in the same home that `b`
/// does not read either; None if one has none.
fn unread_arguments(
    cx: &Context,
    a: BlockId,
    b: BlockId,
    outside: &Outside,
) -> Option<Vec<(ValueId, ValueId)>> {
    let read: Vec<ValueId> = outside
        .pairs
        .iter()
        .map(|&(_, partner)| partner)
        .filter(|&value| is_argument_of(cx, value, b))
        .collect();
    let mut spare: Vec<ValueId> = cx
        .block(b)
        .arguments()
        .iter()
        .copied()
        .filter(|argument| !read.contains(argument))
        .collect();
    let mut pairs = Vec::new();
    for &argument in cx.block(a).arguments() {
        if outside.index.contains_key(&argument) {
            continue;
        }
        let wanted = home(cx, argument);
        let position = spare.iter().position(|&value| home(cx, value) == wanted)?;
        pairs.push((argument, spare.remove(position)));
    }
    Some(pairs)
}

/// Appends a jump to a block without a terminator.
pub type MakeJump = fn(&mut Context, BlockId);

/// What `edge`, which leads to `block`, has for `source`: an argument of `block`, or a value from
/// further out.
fn incoming_value(cx: &Context, edge: EdgeId, block: BlockId, source: ValueId) -> ValueId {
    if !is_argument_of(cx, source, block) {
        return source;
    }
    let slot = cx.edge(edge).operands()[cx.value(source).number()];
    cx.operand(slot)
        .value
        .expect("an edge passes every argument")
}

/// Which edges into `b` duplicate edges into `a`, in the order of the edges into `b`, or None if
/// they cannot be coalesced. Compares argument and new live-in homes in the order the merged
/// block takes them.
fn shared_predecessors(
    cx: &Context,
    a: BlockId,
    b: BlockId,
    outside: &Outside,
    make_jump: Option<MakeJump>,
) -> Option<Vec<(EdgeId, EdgeId)>> {
    let mut duplicates = Vec::new();
    for &edge in cx.block(b).incoming() {
        let source = cx.edge(edge).source;
        let mut choices = cx
            .block(source)
            .outgoing()
            .iter()
            .copied()
            .filter(|&candidate| cx.edge(candidate).dest == a)
            .peekable();
        if choices.peek().is_none() {
            continue;
        }
        let terminator = *cx.block(source).operations().last().expect("a terminator");
        if cx.block(source).properties.jump_table.is_none()
            && !(make_jump.is_some()
                && shape(cx, source) == Some(ControlFlow::Conditional)
                && cx.operation(terminator).results().is_empty())
        {
            return None;
        }
        let kept = choices.find(|&kept| {
            outside.pairs.iter().all(|&(left, right)| {
                home(cx, incoming_value(cx, kept, a, left))
                    == home(cx, incoming_value(cx, edge, b, right))
            })
        })?;
        duplicates.push((edge, kept));
    }
    Some(duplicates)
}

/// Fold duplicate outgoing slots, preserving their mass and any table.
fn coalesce_edges(
    cx: &mut Context,
    source: BlockId,
    duplicates: &[(EdgeId, EdgeId)],
    make_jump: Option<MakeJump>,
) {
    let survivor = |edge: EdgeId| {
        duplicates
            .iter()
            .find(|&&(duplicate, _)| duplicate == edge)
            .map(|&(_, kept)| kept)
    };
    let edges = cx.block(source).outgoing().to_vec();
    let kept: Vec<EdgeId> = edges
        .iter()
        .copied()
        .filter(|&edge| survivor(edge).is_none())
        .collect();
    let slots: HashMap<EdgeId, usize> = kept.iter().enumerate().map(|(i, &e)| (e, i)).collect();
    let mapping: Vec<usize> = edges
        .iter()
        .map(|&edge| slots[&survivor(edge).unwrap_or(edge)])
        .collect();
    let table = cx.block(source).properties.jump_table.is_some();
    if table {
        let mapping: Vec<Option<usize>> = mapping.iter().copied().map(Some).collect();
        remap_jump_table_edges(cx, source, &mapping);
    }
    if let Some(probabilities) = successor_probabilities(cx, source).map(<[u32]>::to_vec) {
        if kept.len() == 1 {
            set_successor_probabilities(cx, source, None, false);
        } else {
            assert_eq!(mapping.len(), probabilities.len());
            let mut merged = vec![0u64; kept.len()];
            for (&slot, &probability) in mapping.iter().zip(&probabilities) {
                merged[slot] += u64::from(probability);
            }
            let merged = probabilities_from_weights(&merged)
                .into_iter()
                .map(|numerator| u32::try_from(numerator).expect("at most the denominator"))
                .collect();
            let profiled = has_profiled_probabilities(cx, source);
            set_successor_probabilities(cx, source, Some(merged), profiled);
        }
    }
    for &(edge, _) in duplicates {
        cx.remove_edge(edge);
    }
    if !table {
        assert_eq!(kept.len(), 1);
        let terminator = *cx.block(source).operations().last().expect("a terminator");
        let read = inputs(cx, terminator).collect();
        cx.invalidate_operation(terminator);
        make_jump.expect("what makes a jump")(cx, source);
        remove_unread(cx, read);
    }
}

fn inputs(cx: &Context, op: OperationId) -> impl Iterator<Item = ValueId> + '_ {
    cx.operation(op)
        .operands()
        .iter()
        .map(|&id| crate::x86::access::value_of_operand(cx, id))
}

/// Drop a dead compare and any operations that only fed it.
fn remove_unread(cx: &mut Context, mut values: Vec<ValueId>) {
    while let Some(value) = values.pop() {
        let ValueProducer::Operation(owner) = cx.value(value).owner else {
            continue;
        };
        if !cx.is_live(owner)
            || crate::mir::dead_code::has_effect(cx, owner)
            || cx
                .operation(owner)
                .results()
                .iter()
                .any(|&v| !cx.value(v).uses().is_empty())
        {
            continue;
        }
        values.extend(inputs(cx, owner));
        cx.invalidate_operation(owner);
    }
}

/// Redirect the predecessors of `b` to `a` and empty `b`. The caller removes
/// it from the layout. Each duplicate edge into `b` is paired with the edge
/// into `a` from the same block that serves for it.
fn merge(
    cx: &mut Context,
    a: BlockId,
    b: BlockId,
    outside: &Outside,
    duplicates: &[(EdgeId, EdgeId)],
    make_jump: Option<MakeJump>,
    head: Option<BlockId>,
) {
    crate::mir::pseudo_probe::merge_block_probes(cx, a, b, head);
    for i in 0..cx.block(a).operations().len() {
        crate::mir::pseudo_probe::merge_call_probes(
            cx,
            cx.block(a).operations()[i],
            cx.block(b).operations()[i],
        );
    }
    // What an edge into `a` passes, per argument of `a`, as `b` names it.
    let mut sources: Vec<ValueId> = cx
        .block(a)
        .arguments()
        .iter()
        .map(|&argument| {
            outside
                .get(argument)
                .expect("every argument of the kept block")
        })
        .collect();
    for &(value, partner) in &outside.pairs {
        if value == partner || is_argument_of(cx, value, a) {
            continue;
        }
        // Two values in one home: `a` reads whichever its predecessor has.
        let argument = cx.add_argument(a, argument_type(cx, value));
        for edge in cx.block(a).incoming().to_vec() {
            cx.add_operand(OperandOwner::Edge(edge), Some(value));
        }
        for use_ in cx.value(value).uses().to_vec() {
            if local(cx, use_, a) {
                cx.set_operand(use_, Some(argument));
            }
        }
        sources.push(partner);
    }
    // In the order of the first duplicate edge of each source (Python's dict).
    let mut by_source: Vec<(BlockId, Vec<(EdgeId, EdgeId)>)> = Vec::new();
    let mut index: HashMap<BlockId, usize> = HashMap::default();
    let kept: HashMap<EdgeId, EdgeId> = duplicates.iter().copied().collect();
    for edge in cx.block(b).incoming().to_vec() {
        if let Some(&kept) = kept.get(&edge) {
            let source = cx.edge(edge).source;
            let at = *index.entry(source).or_insert_with(|| {
                by_source.push((source, Vec::new()));
                by_source.len() - 1
            });
            by_source[at].1.push((edge, kept));
        } else {
            let values: Vec<ValueId> = sources
                .iter()
                .map(|&source| incoming_value(cx, edge, b, source))
                .collect();
            cx.set_edge_destination(edge, a, Some(&values));
        }
    }
    for (source, coalesced) in by_source {
        coalesce_edges(cx, source, &coalesced, make_jump);
    }
    crate::mir::unreachable::empty_blocks(cx, &[b]);
}

/// The expected visits of each block per call of a function.
pub type Visits = Box<dyn Fn(&Context, &MIFunction) -> HashMap<BlockId, f64>>;

/// What sharing common tails takes from its caller (Python's `CommonTails`).
pub struct CommonTails<S> {
    /// The fewest instructions a shared tail has, its terminator included; 1 acts as 2.
    pub minimum: usize,
    /// A block that runs at most this often per call of the function may end in a jump to a tail
    /// it used to hold.
    pub frequency: f64,
    /// The expected visits of each block per call of the function; infinite where the estimate
    /// has no bound, as in a loop.
    pub visits: Visits,
    /// An entry state as it is behind the given operations.
    pub state_after: fn(&Context, &S, &[OperationId]) -> S,
    pub make_jump: MakeJump,
    /// Nonzero: outside loops, tails of at least this many instructions that end in an
    /// unconditional jump are shared at any frequency, at most one more jump per call where the
    /// copy does not fall through to the old target after layout; tails that end in a return, in
    /// a function with a profile, by rare blocks. Other tails keep `minimum`.
    pub short_tails: usize,
}

fn emitted(cx: &Context, operation: OperationId) -> bool {
    !cx.has_trait(operation, &Trait::Unscheduled) && !cx.has_trait(operation, &Trait::NoCode)
}

/// What the tails of two blocks have in common at least if they are to be shared: the opcodes of
/// the last `minimum` instructions and where the block leads. None if `block` has fewer.
fn tail_signature(cx: &Context, block: BlockId, minimum: usize) -> Option<Vec<Signature>> {
    let mut names = Vec::new();
    let mut count = 0;
    for &operation in cx.block(block).operations().iter().rev() {
        names.push(Signature::Operation(cx.opcode(operation)));
        count += usize::from(emitted(cx, operation));
        if count == minimum {
            names.push(Signature::Separator);
            names.extend(
                cx.block(block)
                    .outgoing()
                    .iter()
                    .map(|&edge| Signature::Destination(cx.edge(edge).dest)),
            );
            return Some(names);
        }
    }
    None
}

/// How many operations at the ends of `a` and `b` can be one block: 0, or those of at least
/// `minimum` instructions.
fn common_tail(
    cx: &Context,
    function: &MIFunction,
    a: BlockId,
    b: BlockId,
    minimum: usize,
) -> usize {
    let (ops_a, ops_b) = (cx.block(a).operations(), cx.block(b).operations());
    let mut count = ops_a
        .iter()
        .rev()
        .zip(ops_b.iter().rev())
        .take_while(|&(&x, &y)| cx.opcode(x) == cx.opcode(y))
        .count();
    let mut outside = None;
    while count != 0 {
        match match_tails(cx, function, a, b, count) {
            Ok(matched) => {
                outside = Some(matched);
                break;
            }
            Err(behind) => count = behind,
        }
    }
    if count == 0 {
        return 0;
    }
    for block in [a, b] {
        let operations = cx.block(block).operations();
        let tail = &operations[operations.len() - count..];
        if tail.iter().filter(|&&op| emitted(cx, op)).count() < minimum {
            return 0;
        }
        if count == operations.len() {
            if !self_contained(cx, block) {
                return 0;
            }
            continue;
        }
        for &operation in tail {
            for &result in cx.operation(operation).results() {
                if !cx
                    .value(result)
                    .uses()
                    .iter()
                    .all(|&use_| local(cx, use_, block))
                {
                    return 0;
                }
            }
        }
    }
    if count == ops_a.len() {
        if count == ops_b.len() {
            // Whole blocks, which stayed apart for a reason.
            return 0;
        }
        // Nothing feeds an argument that only the kept block has.
        let outside = outside.expect("the tails matched");
        if !cx
            .block(a)
            .arguments()
            .iter()
            .all(|argument| outside.index.contains_key(argument))
        {
            return 0;
        }
    }
    count
}

/// Move the last `count` operations of `block` and its edges out into a new block behind it, to
/// which `block` jumps.
fn split<S>(
    cx: &mut Context,
    function: &MIFunction,
    block: BlockId,
    count: usize,
    tails: &CommonTails<S>,
    labels: &mut HashSet<ByteString>,
) -> BlockId {
    // Python's `set_value_name` reserves a block's name for good, also once the block is gone,
    // and adds a number to one that is taken.
    let wanted = cx.block(block).label.with_suffix("_tail");
    let mut label = wanted.clone();
    let mut index = 0;
    while labels.contains(&label) {
        label = wanted.with_suffix(format_args!(".{index}"));
        index += 1;
    }
    labels.insert(label.clone());
    let tail = cx.add_block(function.body, label, BlockProperties::default());
    cx.move_block_after(tail, block);
    let operations = cx.block(block).operations();
    let moved = operations[operations.len() - count..].to_vec();
    for (index, operation) in moved.into_iter().enumerate() {
        cx.move_operation(operation, tail, index);
    }
    for edge in cx.block(block).outgoing().to_vec() {
        cx.set_edge_source(edge, tail);
    }
    if let Some(probabilities) = successor_probabilities(cx, block).map(<[u32]>::to_vec) {
        // They are those of the edges that moved.
        let profiled = has_profiled_probabilities(cx, block);
        set_successor_probabilities(cx, tail, Some(probabilities), profiled);
        set_successor_probabilities(cx, block, None, false);
    }
    (tails.make_jump)(cx, block);
    cx.add_successor(block, tail, &[]);
    tail
}

/// What the caller says about the blocks, asked for when two blocks first look alike and kept up
/// from there.
struct Known<S, E> {
    entry_states: Option<E>,
    make_jump: Option<MakeJump>,
    states: Option<HashMap<BlockId, S>>,
    visits: Option<HashMap<BlockId, f64>>,
    /// The block names given so far, those of removed blocks included.
    labels: HashSet<ByteString>,
}
impl<S, E: FnOnce(&Context, &MIFunction) -> HashMap<BlockId, S>> Known<S, E> {
    fn states(&mut self, cx: &Context, function: &MIFunction) -> &mut HashMap<BlockId, S> {
        if self.states.is_none() {
            let entry_states = self.entry_states.take().expect("asked for once");
            self.states = Some(entry_states(cx, function));
        }
        self.states.as_mut().expect("known")
    }
}

/// The entry state in front of the last `count` operations of `block`.
fn state_before_tail<S: Clone>(
    cx: &Context,
    states: &HashMap<BlockId, S>,
    block: BlockId,
    count: usize,
    tails: &CommonTails<S>,
) -> Option<S> {
    let state = states.get(&block)?;
    let operations = cx.block(block).operations();
    if count == operations.len() {
        return Some(state.clone());
    }
    Some((tails.state_after)(
        cx,
        state,
        &operations[..operations.len() - count],
    ))
}

/// Give blocks that end in the same instructions one copy of those: the block that runs most
/// often keeps them in a block behind it, and the others, if they run rarely, jump there. Return
/// how many tails went.
fn share_tails<S: PartialEq + Clone, E: FnOnce(&Context, &MIFunction) -> HashMap<BlockId, S>>(
    cx: &mut Context,
    function: &MIFunction,
    known: &mut Known<S, E>,
    tails: &CommonTails<S>,
) -> usize {
    let Some(entry) = function.entry(cx) else {
        return 0;
    };
    // Replacing a lone jump with a jump to a shared copy leaves the original blocks eligible to
    // share another copy in the next round.
    let minimum = tails.minimum.max(2);
    let short = if tails.short_tails > 0 {
        tails.short_tails.max(2)
    } else {
        minimum
    };
    let lowest = minimum.min(short);
    let mut groups: Vec<Vec<BlockId>> = Vec::new();
    let mut keys: HashMap<Vec<Signature>, usize> = HashMap::default();
    for &block in function.blocks(cx) {
        if ends_alike(cx, block, entry)
            && let Some(key) = tail_signature(cx, block, lowest)
        {
            let index = *keys.entry(key).or_insert_with(|| {
                groups.push(Vec::new());
                groups.len() - 1
            });
            groups[index].push(block);
        }
    }
    let mut shared = 0;
    for group in groups {
        if group.len() < 2 {
            continue;
        }
        known.states(cx, function);
        if known.visits.is_none() {
            known.visits = Some((tails.visits)(cx, function));
        }
        let rare = tails.frequency;
        let shape = shape(cx, group[0]);
        let jumps = tails.short_tails > 0 && shape == Some(ControlFlow::Jump);
        // The block that keeps the tail falls into it; only its partners take a jump, to the copy
        // instead of their old target. A partner that gives up its return for a jump must be rare
        // by a profile: the static estimate can call the hot return rare.
        let returns = shape == Some(ControlFlow::Exit)
            && function.properties.contains(&FunctionProperty::Profiled);
        let splits = tails.short_tails > 0 && (jumps || returns);
        let length = if jumps || returns { short } else { minimum };
        // The one that runs most often first: layout puts the tail behind it if behind any.
        let mut left = group;
        {
            let visits = known.visits.as_ref().expect("known");
            left.sort_by(|a, b| visits[b].partial_cmp(&visits[a]).expect("no NaN"));
        }
        while left.len() > 1 {
            let mut keeper = left.remove(0);
            let visits = known.visits.as_ref().expect("known");
            let states = known.states.as_ref().expect("known");
            // One that runs often shares only what it holds as a whole: nothing says that it
            // would fall into a tail of its own.
            let whole = visits[&keeper] > rare && !(splits && visits[&keeper] < f64::INFINITY);
            let mut best = 0;
            let mut partners: Vec<BlockId> = Vec::new();
            for &block in &left {
                if visits[&block] > rare && !(jumps && visits[&block] < f64::INFINITY) {
                    continue;
                }
                let count = common_tail(cx, function, keeper, block, length);
                if count < best || count == 0 {
                    continue;
                }
                if whole && count < cx.block(keeper).operations().len() {
                    continue;
                }
                let state = state_before_tail(cx, states, keeper, count, tails);
                if state.is_none() || state != state_before_tail(cx, states, block, count, tails) {
                    continue;
                }
                if count > best {
                    best = count;
                    partners.clear();
                }
                partners.push(block);
            }
            // A block that is the tail as a whole brings its predecessors along, and none of them
            // may lead to the tail twice.
            let mut sources: HashSet<BlockId> = HashSet::default();
            if best == cx.block(keeper).operations().len() {
                sources.extend(
                    cx.block(keeper)
                        .incoming()
                        .iter()
                        .map(|&edge| cx.edge(edge).source),
                );
            }
            for block in partners.clone() {
                if best < cx.block(block).operations().len() {
                    continue;
                }
                let incoming = cx.block(block).incoming();
                let arriving: HashSet<BlockId> =
                    incoming.iter().map(|&edge| cx.edge(edge).source).collect();
                if arriving.len() < incoming.len() || !arriving.is_disjoint(&sources) {
                    let position = partners
                        .iter()
                        .position(|&p| p == block)
                        .expect("a partner");
                    partners.remove(position);
                } else {
                    sources.extend(arriving);
                }
            }
            if partners.is_empty() {
                continue;
            }
            let state = state_before_tail(cx, states, keeper, best, tails);
            if best < cx.block(keeper).operations().len() {
                let frequency = visits[&keeper];
                keeper = split(cx, function, keeper, best, tails, &mut known.labels);
                if let Some(state) = state {
                    known.states.as_mut().expect("known").insert(keeper, state);
                }
                known
                    .visits
                    .as_mut()
                    .expect("known")
                    .insert(keeper, frequency);
            }
            for block in partners {
                let position = left.iter().position(|&b| b == block).expect("left");
                left.remove(position);
                let frequency = known.visits.as_ref().expect("known")[&block];
                let head = (best < cx.block(block).operations().len()).then_some(block);
                let block = if head.is_some() {
                    split(cx, function, block, best, tails, &mut known.labels)
                } else {
                    block
                };
                let mut outside =
                    match_blocks(cx, function, keeper, block).expect("the tails match");
                let unread =
                    unread_arguments(cx, keeper, block, &outside).expect("the arguments pair up");
                for (argument, partner) in unread {
                    outside.insert(argument, partner);
                }
                merge(cx, keeper, block, &outside, &[], None, head);
                cx.remove_block(block);
                *known
                    .visits
                    .as_mut()
                    .expect("known")
                    .get_mut(&keeper)
                    .expect("known") += frequency;
                shared += 1;
            }
        }
    }
    shared
}

/// Merge the blocks of `function` that emit the same instructions and lead to the same blocks,
/// and with `tails` the ends of blocks that have those in common; return how many blocks and
/// tails went. `entry_states` gives, per block, what else has to agree at its top before two
/// blocks may share their instructions; a block it does not list stays. It is called once, when
/// the first pair of equal blocks turns up. With `make_jump`, a conditional branch whose targets
/// merge becomes a jump.
pub fn merge_identical_blocks<S: PartialEq + Clone>(
    cx: &mut Context,
    function: &MIFunction,
    entry_states: impl FnOnce(&Context, &MIFunction) -> HashMap<BlockId, S>,
    tails: Option<&CommonTails<S>>,
    make_jump: Option<MakeJump>,
) -> usize {
    let mut known = Known {
        entry_states: Some(entry_states),
        make_jump,
        states: None,
        visits: None,
        labels: function
            .blocks(cx)
            .iter()
            .map(|&block| cx.block(block).label.clone())
            .collect(),
    };
    let mut removed = merge_whole_blocks(cx, function, &mut known);
    if let Some(tails) = tails.filter(|tails| tails.minimum > 0) {
        loop {
            let shared = share_tails(cx, function, &mut known, tails);
            if shared == 0 {
                break;
            }
            removed += shared;
            // The blocks in front of a shared tail may be the same now.
            removed += merge_whole_blocks(cx, function, &mut known);
        }
    }
    if removed > 0 {
        localize_any_bits(cx, function);
    }
    removed
}

/// A read of an `arbitrary` without a register that a tail took away from its instance's block,
/// or that a kept block reads for others, gets an instance of its own; one that nothing reads any
/// more goes.
fn localize_any_bits(cx: &mut Context, function: &MIFunction) {
    localize_unallocated_arbitrary(cx, function);
    for block in function.blocks(cx).to_vec() {
        for operation in cx.block(block).operations().to_vec() {
            if cx.opcode(operation) == GenericOp::Arbitrary.id()
                && cx
                    .value(cx.operation(operation).results()[0])
                    .uses()
                    .is_empty()
            {
                cx.invalidate_operation(operation);
            }
        }
    }
}

fn merge_whole_blocks<S: PartialEq, E: FnOnce(&Context, &MIFunction) -> HashMap<BlockId, S>>(
    cx: &mut Context,
    function: &MIFunction,
    known: &mut Known<S, E>,
) -> usize {
    let Some(entry) = function.entry(cx) else {
        return 0;
    };
    let mut removed = 0;
    loop {
        let mut groups: Vec<Vec<BlockId>> = Vec::new();
        let mut keys: HashMap<Vec<Signature>, usize> = HashMap::default();
        for &block in function.blocks(cx) {
            if candidate(cx, block, entry) {
                let key = signature(cx, block);
                let index = *keys.entry(key).or_insert_with(|| {
                    groups.push(Vec::new());
                    groups.len() - 1
                });
                groups[index].push(block);
            }
        }
        // Groups partition the candidates. The first successful match has
        // already computed the entry states. From then on, matching reads
        // the updated edges and operations, and only the next round needs
        // the layout again.
        let mut discarded = HashSet::default();
        #[cfg(debug_assertions)]
        let mut expected = function.blocks(cx).to_vec();
        for group in groups {
            let mut kept: Vec<BlockId> = Vec::new();
            for block in group {
                let mut merged = false;
                for &keeper in &kept {
                    let Some(mut outside) = match_blocks(cx, function, keeper, block) else {
                        continue;
                    };
                    let Some(unread) = unread_arguments(cx, keeper, block, &outside) else {
                        continue;
                    };
                    for (argument, partner) in unread {
                        outside.insert(argument, partner);
                    }
                    let make_jump = known.make_jump;
                    let Some(duplicates) =
                        shared_predecessors(cx, keeper, block, &outside, make_jump)
                    else {
                        continue;
                    };
                    let states = known.states(cx, function);
                    match (states.get(&keeper), states.get(&block)) {
                        (Some(state), Some(other)) if state == other => {}
                        _ => continue,
                    }
                    merge(cx, keeper, block, &outside, &duplicates, make_jump, None);
                    discarded.insert(block);
                    #[cfg(debug_assertions)]
                    expected.retain(|&b| b != block);
                    merged = true;
                    break;
                }
                if !merged {
                    kept.push(block);
                }
            }
        }
        if discarded.is_empty() {
            break;
        }
        removed += discarded.len();
        cx.remove_blocks(function.body, &discarded);
        #[cfg(debug_assertions)]
        assert_eq!(function.blocks(cx), expected);
    }
    removed
}

/// How often each block runs per call of `function` by the static frequencies: at most once
/// outside loops, and unknown in them, where the estimate may be off by a trip count (Python's
/// `_block_visits`).
fn block_visits(cx: &Context, function: &MIFunction) -> HashMap<BlockId, f64> {
    let entry = function.entry(cx).expect("an entry block");
    let loops = crate::graph::loops::compute_loopinfo(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    let probabilities =
        crate::mir::branch_probability::mir_branch_probabilities(cx, function, &loops);
    let frequencies =
        crate::graph::block_frequency::compute_block_frequencies(&loops, &probabilities);
    function
        .blocks(cx)
        .iter()
        .map(|&block| {
            let visits = match loops.node_to_loop.get(&block) {
                Some(&loop_) if loops.loops[loop_.0].depth == 0 => frequencies.frequency(block),
                _ => f64::INFINITY,
            };
            (block, visits)
        })
        .collect()
}

/// Python's `make_jump` of `x86/mutate.py`: a `JMP_1` at the end of `block`.
pub fn make_jump(cx: &mut Context, block: BlockId) {
    crate::x86::builder::MachineBuilder::new(crate::x86::instructions::JMP_1, block)
        .build(cx)
        .expect("a jump");
}

/// Python's `x86_merge_identical_blocks`: keep one copy of the blocks that emit the same
/// instructions, lead to the same blocks and are described the same to the unwinder; of blocks
/// that only end the same, one copy of at least `common_tails` such instructions for those that
/// run at most `common_tail_frequency` times per call.
pub fn x86_merge_identical_blocks(
    cx: &mut Context,
    function: &mut MIFunction,
    common_tails: usize,
    common_tail_frequency: f64,
    common_short_tails: usize,
    am: &mut crate::mir::analyses::Manager<'_>,
) -> Result<(), String> {
    if !function
        .properties
        .contains(&FunctionProperty::RegistersAssigned)
    {
        return Err("merge_identical_blocks needs registers_assigned".into());
    }
    let tails = (common_tails > 0).then_some(CommonTails {
        minimum: common_tails,
        frequency: common_tail_frequency,
        visits: Box::new(block_visits),
        state_after: unwind_state_after,
        make_jump,
        short_tails: common_short_tails,
    });
    let removed = merge_identical_blocks(
        cx,
        function,
        unwind_entry_states,
        tails.as_ref(),
        Some(make_jump),
    );
    if removed == 0 {
        crate::mir::analyses::preserve_flow(am);
    }
    Ok(())
}
