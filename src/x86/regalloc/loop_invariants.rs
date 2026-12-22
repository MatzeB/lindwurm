//! Carry loop invariants in a register of their own through hot loops (Python
//! `regalloc/loop_invariants.py`). Mutates the function: adds header arguments, rebuilds SSA
//! with `ir::ssa_construction::SSAConstruct`, or clones rematerializable definitions.
//!
//! Public API:
//! - `CarriedValue { value, loop_id }` (Python `CarriedValue.value` / `.loop`)
//! - `carry_loop_invariants(cx, function, &pressure, &loop_info, &frequencies, register_class,
//!   stand_in, rematerializable, rematerialize, is_constant_pool_load, fold_constant)
//!   -> (OrderedMap<ValueId, CarriedValue>, HashSet<BlockId>)`
//!   with `pressure` from `support::compute_register_pressure` (all blocks, or at least
//!   all loop blocks), and the callbacks
//!   `register_class: &dyn Fn(&Context, ValueId) -> Option<RegisterClass>`,
//!   `stand_in: &dyn Fn(&Context, ValueId, RegisterClass) -> Type` (type of the header argument),
//!   `rematerializable: &dyn Fn(&Context, ValueId) -> bool`,
//!   `rematerialize: &mut dyn FnMut(&mut Context, OperationId, ValueId) -> ValueId`,
//!   `is_constant_pool_load: &dyn Fn(&Context, OperationId) -> bool`.
//!   The returned map is keyed by the new header argument.

use super::ordered::OrderedMap;
use super::support::{RegisterPressure, bounded_weight};
use crate::graph::block_frequency::BlockFrequencyInfo;
use crate::graph::loops::{
    LoopId, LoopInfo, LoopRegion, LoopRegions, Member, loop_regions, loops_with_boundary_edges,
};
use crate::hash::{HashMap, HashSet};
use crate::ir::ssa_construction::SSAConstruct;
use crate::ir::{BlockId, OperandId, OperandOwner, OperationId, Trait, ValueId, ValueProducer};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, MIFunction, OperationProperties, Type};
use crate::x86::registers::{RegisterClass, RegisterUnits};
use crate::x86::schedule::normal::clobbered_register_units;

/// A header argument standing in for a value throughout `loop_id`: `value` is what the edge into
/// the loop passes it, holding the same bits.
#[derive(Clone, Copy, Debug)]
pub struct CarriedValue {
    pub value: ValueId,
    pub loop_id: LoopId,
}

/// Compute each loop's clobbers and bank peaks from direct members only.
fn loop_pressure(
    cx: &Context,
    info: &LoopInfo<BlockId>,
    regions: &LoopRegions<BlockId>,
    pressure: &RegisterPressure,
) -> (Vec<RegisterUnits>, Vec<Vec<i64>>) {
    let mut clobbers = vec![RegisterUnits::EMPTY; info.loops.len()];
    let mut peaks = vec![Vec::new(); info.loops.len()];
    for &id in &regions.postorder {
        if id == info.root {
            break;
        }
        let mut clobbered = RegisterUnits::EMPTY;
        let mut peak = vec![0; pressure.banks.len()];
        for member in &info.loops[id.0].members {
            match *member {
                Member::Loop(child) => {
                    clobbered.insert(&clobbers[child.0]);
                    for (count, &inner) in peak.iter_mut().zip(&peaks[child.0]) {
                        *count = (*count).max(inner);
                    }
                }
                Member::Node(block) => {
                    for &operation in cx.block(block).operations() {
                        if cx.has_trait(operation, &Trait::Clobbers) {
                            clobbered.insert(&clobbered_register_units(cx, operation));
                        }
                    }
                    for (count, block_peak) in peak.iter_mut().zip(&pressure.blocks[&block]) {
                        *count = (*count).max(block_peak.count);
                    }
                }
            }
        }
        peaks[id.0] = peak;
        clobbers[id.0] = clobbered;
    }
    (clobbers, peaks)
}

/// The block an operand is read in (the source block for an edge operand), if it is placed.
fn operand_block(cx: &Context, use_: OperandId) -> Option<BlockId> {
    match cx.operand(use_).owner {
        OperandOwner::Edge(e) => Some(cx.edge(e).source),
        OperandOwner::Operation(o) => cx.operation(o).block,
    }
}

/// The reads of `value` inside the loop, edge operands out of it included.
fn reads(cx: &Context, value: ValueId, members: &LoopRegion<BlockId>) -> Vec<OperandId> {
    cx.value(value)
        .uses()
        .iter()
        .copied()
        .filter(|&u| operand_block(cx, u).is_some_and(|b| members.contains(&b)))
        .collect()
}

/// Whether the read wants one particular register.
fn fixed(cx: &Context, use_: OperandId) -> bool {
    let operand = cx.operand(use_);
    match operand.owner {
        OperandOwner::Edge(e) => {
            let destination = cx.block(cx.edge(e).dest).arguments()[operand.number()];
            matches!(cx.value(destination).ty, Type::Register(_))
        }
        OperandOwner::Operation(o) => {
            let properties = cx
                .operation(o)
                .properties::<OperationProperties>()
                .expect("constraints");
            matches!(
                properties.operand_constraints[operand.number()],
                Some(Type::Register(_))
            )
        }
    }
}

fn is_register_value(cx: &Context, value: ValueId) -> bool {
    matches!(cx.value(value).ty, Type::Register(_) | Type::Class(_))
}

/// Split chosen invariants at their loop headers. Return the new header arguments, and the blocks
/// whose arguments or instructions changed. See the Python docstring for the selection policy.
#[allow(clippy::too_many_arguments)]
// The callback's signature is its documentation.
#[allow(clippy::type_complexity)]
pub fn carry_loop_invariants(
    cx: &mut Context,
    function: &MIFunction,
    pressure: &RegisterPressure,
    loop_info: &LoopInfo<BlockId>,
    frequencies: &BlockFrequencyInfo<BlockId>,
    register_class: &dyn Fn(&Context, ValueId) -> Option<RegisterClass>,
    stand_in: &dyn Fn(&Context, ValueId, RegisterClass) -> Type,
    rematerializable: &dyn Fn(&Context, ValueId) -> bool,
    rematerialize: &mut dyn FnMut(&mut Context, OperationId, ValueId) -> ValueId,
    is_constant_pool_load: &dyn Fn(&Context, OperationId) -> bool,
    fold_constant: Option<&dyn Fn(&mut Context, OperationId, usize, ValueId) -> bool>,
) -> (OrderedMap<ValueId, CarriedValue>, HashSet<BlockId>) {
    if crate::mir::returns_twice::dispatch_block(cx, function).is_some() {
        // A stand-in could flow along an abnormal edge into a block entered with every register
        // clobbered (doc/returns_twice.md).
        return (OrderedMap::default(), HashSet::default());
    }
    let banks = &pressure.banks;
    let liveness = super::super::schedule::pressure::compute_liveness(cx, function);
    let regions = loop_regions(loop_info);
    let entered = loops_with_boundary_edges(
        loop_info,
        &regions,
        |block| {
            cx.block(block)
                .incoming()
                .iter()
                .map(|&e| cx.edge(e).source)
        },
        true,
    );
    let (clobbers, peaks) = loop_pressure(cx, loop_info, &regions, pressure);
    let mut order: HashMap<ValueId, usize> = HashMap::default();
    for &block in function.blocks(cx) {
        let values = cx.block(block).arguments().iter().copied().chain(
            cx.block(block)
                .operations()
                .iter()
                .flat_map(|&o| cx.operation(o).results().iter().copied()),
        );
        for value in values {
            let next = order.len();
            order.insert(value, next);
        }
    }
    let mut chosen: Vec<(LoopId, ValueId)> = Vec::new();
    let mut left_out: Vec<(LoopId, ValueId)> = Vec::new();
    let mut carried_in: HashMap<LoopId, HashSet<ValueId>> = HashMap::default();

    let mut pending = vec![loop_info.root];
    while let Some(id) = pending.pop() {
        let inner: Vec<LoopId> = loop_info.loops[id.0]
            .members
            .iter()
            .filter_map(|m| {
                if let Member::Loop(l) = m {
                    Some(*l)
                } else {
                    None
                }
            })
            .collect();
        pending.extend(inner.iter().rev().copied());
        if loop_info.loops[id.0].depth == 0 {
            continue;
        }
        let loop_members = &regions[&id];
        let header = loop_info.header(id);
        let outer: HashSet<ValueId> = match loop_info.loops[id.0].parent {
            Some(parent) => carried_in.get(&parent).cloned().unwrap_or_default(),
            None => HashSet::default(),
        };
        carried_in.insert(id, outer.clone());
        if entered.contains(&id) {
            continue;
        }
        let entries: Vec<_> = cx
            .block(header)
            .incoming()
            .iter()
            .copied()
            .filter(|&edge| !loop_members.contains(&cx.edge(edge).source))
            .collect();
        if entries.len() != 1 {
            continue;
        }
        let entry_weight = bounded_weight(frequencies, cx.edge(entries[0]).source);
        if bounded_weight(frequencies, header) <= entry_weight {
            continue;
        }
        let live_through: Vec<ValueId> = liveness[&header]
            .live_in
            .iter()
            .filter(|&v| is_register_value(cx, v))
            .collect();
        let clobbered = clobbers[id.0];
        // An inner loop leaves a constant-pool load defined outside its enclosing loop in place,
        // so entering the inner loop cannot repeat the load on every outer round.
        let enclosing = loop_info.loops[id.0]
            .parent
            .filter(|&parent| loop_info.loops[parent.0].depth > 0)
            .map(|parent| &regions[&parent]);
        let mut candidates: Vec<(f64, usize, ValueId)> = Vec::new();
        for &value in &live_through {
            if outer.contains(&value) || is_arbitrary(cx, value) {
                continue;
            }
            let recipe = rematerializable(cx, value);
            if recipe
                && let Some(enclosing) = &enclosing
                && let ValueProducer::Operation(owner) = cx.value(value).owner
                && !cx
                    .operation(owner)
                    .block
                    .is_some_and(|block| enclosing.contains(&block))
                && is_constant_pool_load(cx, owner)
            {
                continue;
            }
            let Some(class) = register_class(cx, value) else {
                continue;
            };
            if recipe && class.info().units.intersects(&clobbered) {
                // The allocator keeps loop constants in registers the call does not clobber
                // already. Inline assembly that clobbers only the flags leaves the class alone,
                // as does a call that clobbers only vectors.
                continue;
            }
            let mut value_reads = reads(cx, value, loop_members);
            if recipe {
                // A read in a fixed register gets a copy or its own clone either way.
                value_reads.retain(|&u| !fixed(cx, u));
            }
            let weight = crate::graph::block_frequency::py_sum(value_reads.iter().map(|&u| {
                bounded_weight(frequencies, operand_block(cx, u).expect("a placed read"))
            }));
            if weight > entry_weight {
                candidates.push((-weight, order[&value], value));
            }
        }
        candidates.sort_by(|a, b| {
            a.0.partial_cmp(&b.0)
                .expect("finite weights")
                .then(a.1.cmp(&b.1))
        });
        for (bank_index, bank) in banks.iter().enumerate() {
            let through: Vec<ValueId> = live_through
                .iter()
                .copied()
                .filter(|&v| bank.domain(Some(&cx.value(v).ty)) != 0)
                .collect();
            let peak = peaks[id.0][bank_index];
            let mut room = bank.registers.len() as i64 - (peak - through.len() as i64);
            room -= through.iter().filter(|v| outer.contains(v)).count() as i64;
            for &(_, _, value) in &candidates {
                if bank.domain(Some(&cx.value(value).ty)) == 0 {
                    continue;
                }
                if room <= 0 {
                    if fold_constant.is_some() && rematerializable(cx, value) {
                        left_out.push((id, value));
                    }
                    continue;
                }
                chosen.push((id, value));
                carried_in.get_mut(&id).expect("an entry").insert(value);
                room -= 1;
            }
        }
    }

    let mut changed = HashSet::default();
    let mut by_value: OrderedMap<ValueId, Vec<LoopId>> = OrderedMap::new();
    for &(id, value) in &chosen {
        if rematerializable(cx, value) {
            rebuild(
                cx,
                loop_info.header(id),
                &regions[&id],
                value,
                rematerialize,
                &mut changed,
            );
        } else {
            by_value.get_or_insert_with(value, Vec::new).push(id);
        }
    }
    let mut carried = OrderedMap::new();
    for (&value, loops) in by_value.iter() {
        for (argument, carried_value) in split(
            cx,
            loop_info,
            &regions,
            value,
            loops,
            register_class,
            stand_in,
            &mut changed,
        ) {
            carried.insert(argument, carried_value);
        }
    }
    if let Some(fold_constant) = fold_constant {
        for &(id, value) in &left_out {
            let loop_members = &regions[&id];
            fold_reads(cx, value, loop_members, fold_constant, &mut changed);
        }
    }
    (carried, changed)
}

/// Read `value` from memory in each instruction of `members` that reads it and has a memory form
/// for it.
fn fold_reads(
    cx: &mut Context,
    value: ValueId,
    members: &LoopRegion<BlockId>,
    fold_constant: &dyn Fn(&mut Context, OperationId, usize, ValueId) -> bool,
    changed: &mut HashSet<BlockId>,
) {
    for use_ in cx.value(value).uses().to_vec() {
        // An earlier fold may have replaced the reader, and its operands with it.
        if !cx.value(value).uses().contains(&use_) {
            continue;
        }
        let operand = cx.operand(use_);
        let OperandOwner::Operation(owner) = operand.owner else {
            continue;
        };
        let number = operand.number();
        if let Some(block) = cx.operation(owner).block
            && members.contains(&block)
            && fold_constant(cx, owner, number, value)
        {
            changed.insert(block);
        }
    }
}

/// Have the loop read a clone of `value`'s definition made on its way in.
fn rebuild(
    cx: &mut Context,
    header: BlockId,
    loop_members: &LoopRegion<BlockId>,
    value: ValueId,
    rematerialize: &mut dyn FnMut(&mut Context, OperationId, ValueId) -> ValueId,
    changed: &mut HashSet<BlockId>,
) {
    let entries: Vec<_> = cx
        .block(header)
        .incoming()
        .iter()
        .copied()
        .filter(|&edge| !loop_members.contains(&cx.edge(edge).source))
        .collect();
    assert_eq!(entries.len(), 1);
    let source = cx.edge(entries[0]).source;
    let terminator = cx.block(source).terminator().expect("a terminator");
    changed.insert(source);
    let clone = rematerialize(cx, terminator, value);
    for u in reads(cx, value, loop_members) {
        changed.insert(operand_block(cx, u).expect("a placed read"));
        cx.set_operand(u, Some(clone));
    }
    if cx.value(value).uses().is_empty() {
        let ValueProducer::Operation(operation) = cx.value(value).owner else {
            panic!("a result")
        };
        changed.insert(cx.operation(operation).block.expect("a placed definition"));
        cx.invalidate_operation(operation);
    }
}

/// Give `value` a new definition at each loop header and rebuild SSA. Every read takes the
/// nearest definition, so after a loop the argument carries on where the loop exits, joined with
/// the value by a new argument where a path around the loop meets it.
#[allow(clippy::too_many_arguments)] // The SSA callbacks and edited blocks follow Python.
fn split(
    cx: &mut Context,
    loop_info: &LoopInfo<BlockId>,
    regions: &LoopRegions<BlockId>,
    value: ValueId,
    loops: &[LoopId],
    register_class: &dyn Fn(&Context, ValueId) -> Option<RegisterClass>,
    stand_in: &dyn Fn(&Context, ValueId, RegisterClass) -> Type,
    changed: &mut HashSet<BlockId>,
) -> Vec<(ValueId, CarriedValue)> {
    let class = register_class(cx, value).expect("a register class");
    let uses: Vec<OperandId> = cx.value(value).uses().to_vec();
    // Every write comes before the first read. Only the blocks between the definitions and the
    // reads are looked at: a function can have thousands of loops that carry a value each.
    let mut construct = SSAConstruct::new_sealed();
    let definition = cx.value_block(value).expect("a placed definition");
    construct.write(definition, 0, value);
    let mut arguments: Vec<(LoopId, ValueId)> = Vec::new();
    for &id in loops {
        let header = loop_info.header(id);
        let ty = stand_in(cx, value, class);
        changed.insert(header);
        let argument = cx.add_argument(header, ty);
        for edge in cx.block(header).incoming().to_vec() {
            assert_eq!(cx.edge(edge).operands().len(), cx.value(argument).number());
            cx.add_operand(OperandOwner::Edge(edge), None);
        }
        construct.write(header, 0, argument);
        arguments.push((id, argument));
    }
    let read = |construct: &mut SSAConstruct, cx: &mut Context, block: BlockId| -> ValueId {
        let ty = stand_in(cx, value, class);
        construct.read(cx, block, 0, ty)
    };
    for u in uses {
        let block = operand_block(cx, u).expect("a placed read");
        let replacement = read(&mut construct, cx, block);
        if cx.operand(u).value != Some(replacement) {
            changed.insert(block);
        }
        cx.set_operand(u, Some(replacement));
    }
    let mut carried = Vec::new();
    for (id, argument) in arguments {
        let ValueProducer::Block(header) = cx.value(argument).owner else {
            panic!("an argument")
        };
        let loop_members = &regions[&id];
        let mut entry: Option<ValueId> = None;
        for edge in cx.block(header).incoming().to_vec() {
            let source = cx.edge(edge).source;
            let incoming = read(&mut construct, cx, source);
            let operand = cx.edge(edge).operands()[cx.value(argument).number()];
            cx.set_operand(operand, Some(incoming));
            if incoming != argument && !loop_members.contains(&source) {
                entry = Some(incoming);
            }
        }
        carried.push((
            argument,
            CarriedValue {
                value: entry.expect("an entry value"),
                loop_id: id,
            },
        ));
    }
    carried
}
