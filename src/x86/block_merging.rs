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
//! predecessor feeds with its own. Merging repeats until nothing changes.
//!
//! The unwinder's view of the frame and of the callee-saved registers at the top of both blocks
//! must agree as well (`unwind_entry_states`). The entry, landing pads, blocks a `blockaddress`
//! names, blocks that are their own successor and blocks whose values are used outside them stay
//! as they are; so does a block whose predecessor already leads to the kept one, and the trap
//! behind the never-taken exit of an infinite loop.
use crate::hash::HashMap;

use crate::ir::{BlockId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::mir::{Context, FunctionProperty, MIFunction, OperationProperties, Type};
use crate::x86::emit::unwind::unwind_entry_states;
use crate::x86::instructions::ControlFlow;
use crate::x86::passes::{remove_block, self_contained, shape};
use crate::x86::regalloc::support::assigned_register;
use crate::x86::registers::{Register, SubRegIndex};
use crate::x86::tail_duplication::never_reached;

/// Where a value is: values with equal homes are the same bits in the same place, whatever
/// defined them (Python's `_home`).
#[derive(Clone, Debug, PartialEq)]
enum Home {
    Register(Register, Option<SubRegIndex>),
    Stack(String),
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
    let a = cx.operation(x).properties::<OperationProperties>();
    let b = cx.operation(y).properties::<OperationProperties>();
    let (Some(a), Some(b)) = (a, b) else {
        return a.is_none() && b.is_none();
    };
    a.generic == b.generic
        && a.machine == b.machine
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
    if let Type::Class(class) = &mut ty {
        class.early_clobber = false;
    }
    ty
}

fn local(cx: &Context, use_: crate::ir::OperandId, block: BlockId) -> bool {
    match cx.operand(use_).owner {
        OperandOwner::Edge(edge) => cx.edge(edge).source == block,
        OperandOwner::Operation(owner) => cx.operation(owner).block == Some(block),
    }
}

fn candidate(cx: &Context, block: BlockId, entry: BlockId) -> bool {
    let data = cx.block(block);
    if block == entry || data.operations().is_empty() || data.incoming().is_empty() {
        return false;
    }
    if data.properties.landing_pad || data.properties.block_address.is_some() {
        return false;
    }
    if never_reached(cx, block) {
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
    if data
        .outgoing()
        .iter()
        .any(|&edge| cx.edge(edge).dest == block)
    {
        return false;
    }
    self_contained(cx, block)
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

/// What `a` reads from outside, its arguments included, each mapped to what `b` reads in its
/// place; None if the two do not emit the same.
fn match_blocks(cx: &Context, a: BlockId, b: BlockId) -> Option<Outside> {
    let mut matching = Matching {
        cx,
        positions_a: HashMap::default(),
        positions_b: HashMap::default(),
        outside: Outside::default(),
    };
    let (ops_a, ops_b) = (cx.block(a).operations(), cx.block(b).operations());
    if ops_a.len() != ops_b.len() {
        return None;
    }
    for (index, (&x, &y)) in ops_a.iter().zip(ops_b).enumerate() {
        if cx.opcode(x) != cx.opcode(y) || !same_properties(cx, x, y) {
            return None;
        }
        let (x, y) = (cx.operation(x), cx.operation(y));
        if x.operands().len() != y.operands().len() || x.results().len() != y.results().len() {
            return None;
        }
        for (&p, &q) in x.operands().iter().zip(y.operands()) {
            if !matching.same_value(cx.operand(p).value, cx.operand(q).value) {
                return None;
            }
        }
        for (number, (&r, &s)) in x.results().iter().zip(y.results()).enumerate() {
            if cx.value(r).ty != cx.value(s).ty {
                return None;
            }
            matching.positions_a.insert(r, (index, number));
            matching.positions_b.insert(s, (index, number));
        }
    }
    let (outs_a, outs_b) = (cx.block(a).outgoing(), cx.block(b).outgoing());
    if outs_a.len() != outs_b.len() {
        return None;
    }
    for (&e, &f) in outs_a.iter().zip(outs_b) {
        let (e, f) = (cx.edge(e), cx.edge(f));
        if e.dest != f.dest || e.operands().len() != f.operands().len() {
            return None;
        }
        for (&p, &q) in e.operands().iter().zip(f.operands()) {
            if !matching.same_value(cx.operand(p).value, cx.operand(q).value) {
                return None;
            }
        }
    }
    Some(matching.outside)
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

/// Send the predecessors of `b` to `a` and remove `b`.
fn merge(cx: &mut Context, a: BlockId, b: BlockId, outside: &Outside) {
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
    for edge in cx.block(b).incoming().to_vec() {
        let values: Vec<ValueId> = sources
            .iter()
            .map(|&source| {
                if is_argument_of(cx, source, b) {
                    let slot = cx.edge(edge).operands()[cx.value(source).number];
                    cx.operand(slot)
                        .value
                        .expect("an edge passes every argument")
                } else {
                    source
                }
            })
            .collect();
        cx.set_edge_destination(edge, a, Some(&values));
    }
    for argument in cx.block(b).arguments().to_vec().into_iter().rev() {
        cx.remove_block_argument(argument);
    }
    remove_block(cx, b);
}

/// Merge the blocks of `function` that emit the same instructions and lead to the same blocks;
/// return how many went. `entry_states` gives, per block, what else has to agree at its top
/// before two blocks may share their instructions; a block it does not list stays. It is called
/// once, when the first pair of equal blocks turns up.
pub fn merge_identical_blocks<S: PartialEq>(
    cx: &mut Context,
    function: &MIFunction,
    entry_states: impl FnOnce(&Context, &MIFunction) -> HashMap<BlockId, S>,
) -> usize {
    let Some(entry) = function.entry(cx) else {
        return 0;
    };
    let mut entry_states = Some(entry_states);
    let mut states: Option<HashMap<BlockId, S>> = None;
    let mut removed = 0;
    let mut changed = true;
    while changed {
        changed = false;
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
        for group in groups {
            let mut kept: Vec<BlockId> = Vec::new();
            for block in group {
                let mut merged = false;
                for &keeper in &kept {
                    let Some(mut outside) = match_blocks(cx, keeper, block) else {
                        continue;
                    };
                    let Some(unread) = unread_arguments(cx, keeper, block, &outside) else {
                        continue;
                    };
                    if cx.block(block).incoming().iter().any(|&edge| {
                        cx.successors_iter(cx.edge(edge).source)
                            .any(|successor| successor == keeper)
                    }) {
                        continue;
                    }
                    let states = states.get_or_insert_with(|| {
                        (entry_states.take().expect("called once"))(cx, function)
                    });
                    match (states.get(&keeper), states.get(&block)) {
                        (Some(state), Some(other)) if state == other => {}
                        _ => continue,
                    }
                    for (argument, partner) in unread {
                        outside.insert(argument, partner);
                    }
                    merge(cx, keeper, block, &outside);
                    removed += 1;
                    changed = true;
                    merged = true;
                    break;
                }
                if !merged {
                    kept.push(block);
                }
            }
        }
    }
    removed
}

/// Python's `x86_merge_identical_blocks`: keep one copy of the blocks that emit the same
/// instructions, lead to the same blocks and are described the same to the unwinder.
pub fn x86_merge_identical_blocks(
    cx: &mut Context,
    function: &mut MIFunction,
) -> Result<(), String> {
    if !function
        .properties
        .contains(&FunctionProperty::RegistersAssigned)
    {
        return Err("merge_identical_blocks needs registers_assigned".into());
    }
    merge_identical_blocks(cx, function, unwind_entry_states);
    Ok(())
}
