//! The caller's values of callee-saved registers, for pushing and popping them (Python
//! `regalloc/callee_saves.py`).
//!
//! The allocator treats what a callee-saved register held on entry like any other value: it stays
//! in its register until pressure spills it, and a reload brings it back before a return. Where a
//! spill slot only ever holds that value, the prologue can push the register instead and every
//! epilogue pop it, which fills and empties the slot and moves the stack pointer at once.
//!
//! This module finds such slots ([`callee_saves`]), and once the pushes and pops are in place
//! removes the spills, reloads and copies they replace ([`remove_spills`], [`remove_unused`]).
//! Frame layout (`x86/frame.rs`) decides which slots are pushed; prologue/epilogue lowering emits
//! the instructions. Slots are indices into `MIFunction::stack_objects`.
use crate::hash::{HashMap, HashSet};
use crate::ir::{OperandOwner, OperationId, ValueId, ValueProducer};
use crate::mir::{Context, MIFunction};
use crate::regalloc::ordered::OrderedMap;
use crate::regalloc::support::assigned_register;
use crate::x86::access::{operand_value, value_of_operand};
use crate::x86::callee_saves::{
    reloaded_value, state_operand, state_result, stored_value, whole_register,
};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::{MOV64mr, MOV64rr};
use crate::x86::registers::Register;

/// The spills filling a slot and the reloads reading it.
#[derive(Clone, Debug, Default)]
pub struct SpillSlot {
    pub stores: Vec<OperationId>,
    pub loads: Vec<OperationId>,
}

/// A callee-saved register, the slot the allocator saves its caller's value in, and every value
/// holding that caller's value.
#[derive(Clone, Debug)]
pub struct CalleeSave {
    pub register: Register,
    /// Index into `MIFunction::stack_objects`.
    pub slot: usize,
    pub values: HashSet<ValueId>,
    pub contents: Option<ValueId>,
}

/// Whether the register `value` was assigned shares a unit with `register`.
pub fn overlaps(cx: &Context, value: ValueId, register: Register) -> bool {
    assigned_register(cx, value)
        .is_some_and(|assigned| assigned.units().intersects(&register.units()))
}

#[derive(Clone, Copy, PartialEq, Eq, Hash)]
enum CopyNode {
    Value(ValueId),
    Slot(usize),
}

/// Each reload depends on one slot, which in turn depends on all its stores.
/// A missing edge operand is represented by None.
fn value_inputs(
    cx: &Context,
    function: &MIFunction,
    slots: &OrderedMap<usize, SpillSlot>,
) -> OrderedMap<CopyNode, Vec<Option<CopyNode>>> {
    let mut inputs: OrderedMap<CopyNode, Vec<Option<CopyNode>>> = OrderedMap::new();
    let entry = function.entry(cx).expect("an entry block");
    for &block in function.blocks(cx) {
        if block != entry {
            for (number, &argument) in cx.block(block).arguments().iter().enumerate() {
                if whole_register(cx, argument) {
                    let sources = cx
                        .block(block)
                        .incoming()
                        .iter()
                        .map(|&edge| {
                            cx.edge(edge)
                                .operands()
                                .get(number)
                                .map(|&o| CopyNode::Value(value_of_operand(cx, o)))
                        })
                        .collect();
                    inputs.insert(CopyNode::Value(argument), sources);
                }
            }
        }
        for &operation in cx.block(block).operations() {
            if opcode_of(cx, operation) == Some(MOV64rr)
                && whole_register(cx, cx.operation(operation).results()[0])
            {
                inputs.insert(
                    CopyNode::Value(cx.operation(operation).results()[0]),
                    vec![Some(CopyNode::Value(operand_value(cx, operation, 0)))],
                );
            }
        }
    }
    for (&index, slot) in slots.iter() {
        if slot.loads.is_empty() {
            continue;
        }
        let node = CopyNode::Slot(index);
        let sources = slot
            .stores
            .iter()
            .map(|&store| Some(CopyNode::Value(stored_value(cx, store))))
            .collect();
        inputs.insert(node, sources);
        for &load in &slot.loads {
            inputs.insert(CopyNode::Value(reloaded_value(cx, load)), vec![Some(node)]);
        }
    }
    inputs
}

/// The registers in save order that the exit block takes back.
pub fn saved_registers(cx: &Context, function: &MIFunction, order: &[Register]) -> Vec<Register> {
    let exit = function.exit(cx).expect("an exit block");
    let kept: Vec<Register> = cx
        .block(exit)
        .arguments()
        .iter()
        .filter_map(|&argument| assigned_register(cx, argument))
        .collect();
    order
        .iter()
        .copied()
        .filter(|register| kept.contains(register))
        .collect()
}

/// For each callee-saved register, the values holding what it held on entry: the entry argument,
/// copies of such values, block arguments every edge feeds one, and reloads of slots only such
/// values are stored to.
///
/// Found optimistically -- every candidate qualifies until one of its inputs does not -- so that
/// a value carried round a loop, through a block argument the back edge feeds itself, qualifies
/// too.
pub fn incoming_values(
    cx: &Context,
    function: &MIFunction,
    slots: &OrderedMap<usize, SpillSlot>,
    order: &[Register],
) -> Vec<(Register, HashSet<ValueId>)> {
    let inputs = value_inputs(cx, function, slots);
    let mut users: HashMap<CopyNode, Vec<CopyNode>> = HashMap::default();
    for (&value, sources) in inputs.iter() {
        for source in sources.iter().flatten() {
            users.entry(*source).or_default().push(value);
        }
    }
    let mut result: Vec<(Register, HashSet<ValueId>)> = Vec::new();
    let entry = function.entry(cx).expect("an entry block");
    let saved = saved_registers(cx, function, order);
    for &argument in cx.block(entry).arguments() {
        let Some(register) = assigned_register(cx, argument) else {
            continue;
        };
        if !saved.contains(&register) {
            continue;
        }
        // Every copy-like value starts in, whichever register it is in.
        let mut members: HashSet<CopyNode> = inputs.keys().collect();
        members.insert(CopyNode::Value(argument));
        let mut worklist: Vec<CopyNode> = inputs
            .iter()
            .filter(|(_, sources)| {
                sources.is_empty()
                    || sources
                        .iter()
                        .any(|s| s.is_none_or(|s| !members.contains(&s)))
            })
            .map(|(&value, _)| value)
            .collect();
        while let Some(value) = worklist.pop() {
            if !members.remove(&value) {
                continue;
            }
            if let Some(dependents) = users.get(&value) {
                worklist.extend(dependents.iter().copied());
            }
        }
        let members = members
            .into_iter()
            .filter_map(|node| match node {
                CopyNode::Value(value) => Some(value),
                CopyNode::Slot(_) => None,
            })
            .collect();
        match result.iter_mut().find(|(r, _)| *r == register) {
            Some(entry) => entry.1 = members,
            None => result.push((register, members)),
        }
    }
    result
}

/// The callee-saved registers, in push order, with the one slot the allocator stores nothing but
/// their caller's value to.
pub fn callee_saves(
    cx: &Context,
    function: &MIFunction,
    slots: &OrderedMap<usize, SpillSlot>,
    order: &[Register],
) -> Vec<CalleeSave> {
    let values = incoming_values(cx, function, slots, order);
    let mut result = Vec::new();
    for &register in order {
        let Some((_, members)) = values.iter().find(|(r, _)| *r == register) else {
            continue;
        };
        if members.is_empty() {
            continue;
        }
        let owned: Vec<usize> = slots
            .iter()
            .filter(|(_, spill)| {
                !spill.stores.is_empty()
                    && spill
                        .stores
                        .iter()
                        .all(|&store| members.contains(&stored_value(cx, store)))
            })
            .map(|(&slot, _)| slot)
            .collect();
        if owned.len() == 1 {
            result.push(CalleeSave {
                register,
                slot: owned[0],
                values: members.clone(),
                contents: None,
            });
        }
    }
    result
}

/// The value holding the caller's value of `save.register` in that very register, among the
/// values `live` at some point; None when another value occupies it or none does.
pub fn saved_value(
    cx: &Context,
    save: &CalleeSave,
    live: impl IntoIterator<Item = ValueId>,
) -> Option<ValueId> {
    let occupants: Vec<ValueId> = live
        .into_iter()
        .filter(|&value| overlaps(cx, value, save.register))
        .collect();
    if occupants.is_empty() || occupants.iter().any(|value| !save.values.contains(value)) {
        return None;
    }
    Some(occupants[0])
}

/// Delete the stores filling a slot the prologue now pushes into.
pub fn remove_spills(cx: &mut Context, slot: &SpillSlot) {
    for &store in &slot.stores {
        let result = cx.operation(store).results()[state_result(MOV64mr)];
        let state = operand_value(cx, store, state_operand(MOV64mr));
        cx.replace_uses_with(result, Some(state));
        cx.invalidate_operation(store);
    }
}

/// Delete the reloads, copies and block arguments among `values` that nothing needs once the pops
/// restore the registers at the returns.
///
/// Needed is what an instruction other than such a copy reads, what an edge feeds to a block
/// argument outside the set or to the exit, and what feeds something needed. Block arguments
/// carrying the value round a loop keep each other alive otherwise. The arguments of the entry
/// and the exit are the ABI's and stay.
pub fn remove_unused(cx: &mut Context, function: &MIFunction, values: &HashSet<ValueId>) {
    let entry = function.entry(cx).expect("an entry block");
    let exit = function.exit(cx).expect("an exit block");
    let removable: HashSet<ValueId> = values
        .iter()
        .copied()
        .filter(|&value| !matches!(cx.value(value).owner, ValueProducer::Block(b) if b == entry || b == exit))
        .collect();
    let mut needed: HashSet<ValueId> = HashSet::default();
    let mut worklist: Vec<ValueId> = Vec::new();
    let need = |value: ValueId, needed: &mut HashSet<ValueId>, worklist: &mut Vec<ValueId>| {
        if removable.contains(&value) && needed.insert(value) {
            worklist.push(value);
        }
    };
    for &value in &removable {
        if let ValueProducer::Operation(owner) = cx.value(value).owner
            && cx
                .operation(owner)
                .results()
                .iter()
                .any(|&r| r != value && !cx.value(r).uses().is_empty())
        {
            need(value, &mut needed, &mut worklist);
        }
        for &use_ in cx.value(value).uses() {
            let operand = cx.operand(use_);
            match operand.owner {
                OperandOwner::Operation(owner) => {
                    let is_copy = opcode_of(cx, owner) == Some(MOV64rr)
                        && removable.contains(&cx.operation(owner).results()[0]);
                    if !is_copy {
                        need(value, &mut needed, &mut worklist);
                    }
                }
                OperandOwner::Edge(edge) => {
                    let arguments = cx.block(cx.edge(edge).dest).arguments();
                    if operand.number() >= arguments.len()
                        || !removable.contains(&arguments[operand.number()])
                    {
                        need(value, &mut needed, &mut worklist);
                    }
                }
            }
        }
    }
    while let Some(value) = worklist.pop() {
        match cx.value(value).owner {
            ValueProducer::Block(block) => {
                for &edge in cx.block(block).incoming() {
                    let operand = cx.edge(edge).operands()[cx.value(value).number()];
                    need(value_of_operand(cx, operand), &mut needed, &mut worklist);
                }
            }
            ValueProducer::Operation(owner) => {
                if opcode_of(cx, owner) == Some(MOV64rr) {
                    need(operand_value(cx, owner, 0), &mut needed, &mut worklist);
                }
            }
        }
    }
    let dead: Vec<ValueId> = removable
        .iter()
        .copied()
        .filter(|v| !needed.contains(v))
        .collect();
    for &value in &dead {
        if matches!(cx.value(value).owner, ValueProducer::Block(_)) {
            cx.remove_block_argument(value);
        }
    }
    let mut pending: Vec<OperationId> = Vec::new();
    for &value in &dead {
        if let ValueProducer::Operation(owner) = cx.value(value).owner
            && !pending.contains(&owner)
        {
            pending.push(owner);
        }
    }
    while !pending.is_empty() {
        let unused: Vec<OperationId> = pending
            .iter()
            .copied()
            .filter(|&op| {
                cx.operation(op)
                    .results()
                    .iter()
                    .all(|&r| cx.value(r).uses().is_empty())
            })
            .collect();
        assert!(!unused.is_empty(), "dead copies still in use");
        for &op in &unused {
            cx.invalidate_operation(op);
        }
        pending.retain(|op| !unused.contains(op));
    }
}

/// Drop saves for registers that only ever hold the caller's value. A spill
/// can survive even if its intended replacement ended up in another register.
/// The unwinder and second returns can restore registers behind our back.
pub(crate) fn drop_unwritten(
    cx: &mut Context,
    function: &mut MIFunction,
    mut saves: Vec<CalleeSave>,
    slots: &OrderedMap<usize, SpillSlot>,
) -> Vec<CalleeSave> {
    if saves.is_empty()
        || function
            .blocks(cx)
            .iter()
            .any(|&b| cx.block(b).properties.landing_pad)
        || crate::mir::returns_twice::dispatch_block(cx, function).is_some()
    {
        return saves;
    }
    let mut removed = Vec::new();
    saves.retain(|save| {
        let slot = &slots[&save.slot];
        if !unwritten(cx, function, save, slot) {
            return true;
        }
        fold_into_entry(cx, function, save, slot);
        removed.push(save.slot);
        false
    });
    // Symbolic addresses name slots. Only the saves themselves carry
    // indices past this point. Frame layout refreshes its reference list.
    removed.sort_unstable();
    for &slot in removed.iter().rev() {
        function.stack_objects.remove(slot);
    }
    for save in &mut saves {
        save.slot -= removed.partition_point(|&i| i < save.slot);
    }
    saves
}

fn unwritten(cx: &Context, function: &MIFunction, save: &CalleeSave, slot: &SpillSlot) -> bool {
    let units = save.register.units();
    let other = |&v: &ValueId| overlaps(cx, v, save.register) && !save.values.contains(&v);
    for &block in function.blocks(cx) {
        if cx.block(block).arguments().iter().any(other) {
            return false;
        }
        for &op in cx.block(block).operations() {
            if cx.has_trait(op, &crate::ir::Trait::Clobbers)
                && crate::scheduler::normal::clobbered_register_units(cx, op).intersects(&units)
            {
                return false;
            }
            if cx.operation(op).results().iter().any(other) {
                return false;
            }
        }
    }
    // A live reload into another register would need a copy. Only
    // these reloads may use the slot contents defined by the stores.
    let loads: HashSet<_> = slot.loads.iter().copied().collect();
    slot.loads.iter().all(|&load| {
        cx.operation(load).results().iter().all(|&v| {
            cx.value(v).ty == crate::mir::Type::State
                || cx.value(v).uses().is_empty()
                || overlaps(cx, v, save.register)
        })
    }) && slot.stores.iter().all(|&store| {
        cx.operation(store).results().iter().all(|&v| {
            cx.value(v).ty == crate::mir::Type::State || cx.value(v).uses().iter().all(|&u| {
            matches!(cx.operand(u).owner, OperandOwner::Operation(op) if loads.contains(&op))
        })
        })
    })
}

/// The entry argument stays in its register all the way to the exit.
fn fold_into_entry(cx: &mut Context, function: &MIFunction, save: &CalleeSave, slot: &SpillSlot) {
    let entry = function.entry(cx).unwrap();
    let exit = function.exit(cx).unwrap();
    let mut inputs = cx
        .block(entry)
        .arguments()
        .iter()
        .copied()
        .filter(|&v| assigned_register(cx, v) == Some(save.register));
    let incoming = inputs.next().expect("callee-saved entry argument");
    assert!(inputs.next().is_none());
    // Preserve definition order when appending uses to the entry
    // argument. Collect first, since folding removes those definitions.
    let mut defined = Vec::new();
    for &block in function.blocks(cx) {
        let block = cx.block(block);
        let values = block.arguments().iter().chain(
            block
                .operations()
                .iter()
                .flat_map(|&op| cx.operation(op).results()),
        );
        defined.extend(values.filter(|v| save.values.contains(v)).copied());
    }
    for value in defined {
        if value == incoming || !overlaps(cx, value, save.register) {
            continue;
        }
        match cx.value(value).owner {
            ValueProducer::Block(b) if b == exit => continue,
            ValueProducer::Block(_) => {
                cx.replace_uses_with(value, Some(incoming));
                cx.remove_block_argument(value);
            }
            ValueProducer::Operation(op) => {
                cx.replace_uses_with(value, Some(incoming));
                if let Some(state) = crate::mir::state::optional_input_state(cx, op) {
                    cx.replace_uses_with(crate::mir::state::state_result(cx, op), Some(state));
                }
                cx.invalidate_operation(op);
            }
        }
    }
    remove_spills(cx, slot);
}
