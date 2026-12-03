//! Mark/sweep over operation operands and incoming block-argument values, including dead cycles.
use super::*;
use crate::hash::HashSet;
use crate::ir::ValueProducer;

pub fn has_effect(c: &Context, o: OperationId) -> bool {
    let op = c.operation(o);
    if op.results().is_empty()
        || [
            Trait::Terminator,
            Trait::Keep,
            Trait::Unscheduled,
            Trait::Clobbers,
        ]
        .iter()
        .any(|t| c.op_has_trait(op.name, t))
    {
        return true;
    }
    for &id in op.operands() {
        if let Some(v) = c.operand(id).value
            && c.value(v).ty.is_ordering()
        {
            let ignored = match c.value(v).owner {
                ValueProducer::Operation(o) => matches!(
                    GenericOp::from_id(c.operation(o).name),
                    Some(GenericOp::ArbitraryState | GenericOp::Arbitrary | GenericOp::FrameSetup)
                ),
                _ => false,
            };
            if !ignored {
                return true;
            }
        }
    }
    let ordering: Vec<_> = op
        .results()
        .iter()
        .filter(|&&v| c.value(v).ty.is_ordering())
        .collect();
    ordering.len() == op.results().len() || ordering.iter().any(|&&v| !c.value(v).uses().is_empty())
}
fn mark_operation(
    c: &Context,
    o: OperationId,
    live: &mut HashSet<OperationId>,
    pending: &mut Vec<ValueId>,
) {
    if live.insert(o) {
        pending.extend(
            c.operation(o)
                .operands()
                .iter()
                .filter_map(|&id| c.operand(id).value),
        );
    }
}
pub fn remove_dead_code(c: &mut Context, f: &MIFunction) -> bool {
    remove_dead_code_with(c, f, None)
}

/// The one state operand of a load that has one state result.
fn state_input(c: &Context, o: OperationId) -> ValueId {
    let states: Vec<ValueId> = c
        .operation(o)
        .operands()
        .iter()
        .filter_map(|&id| c.operand(id).value)
        .filter(|&v| c.value(v).ty == Type::State)
        .collect();
    let results = c
        .operation(o)
        .results()
        .iter()
        .filter(|&&v| c.value(v).ty.is_ordering())
        .count();
    assert!(
        states.len() == 1 && results == 1,
        "unordered load needs one state"
    );
    states[0]
}

/// Drop the inputs of a state join that repeat or that another input's producer reads; one left
/// replaces the join.
fn merge_join_inputs(c: &mut Context, join: OperationId) {
    let mut implied: HashSet<ValueId> = HashSet::default();
    for &id in c.operation(join).operands() {
        if let Some(v) = c.operand(id).value
            && let ValueProducer::Operation(owner) = c.value(v).owner
        {
            implied.extend(
                c.operation(owner)
                    .operands()
                    .iter()
                    .filter_map(|&r| c.operand(r).value)
                    .filter(|&r| c.value(r).ty.is_ordering()),
            );
        }
    }
    let mut seen: HashSet<ValueId> = HashSet::default();
    let mut index = 0;
    while index < c.operation(join).operands().len() {
        let value = c
            .operand(c.operation(join).operands()[index])
            .value
            .expect("a join input");
        if seen.contains(&value) || implied.contains(&value) {
            remove_mi_operands(c, join, index, 1);
        } else {
            seen.insert(value);
            index += 1;
        }
    }
    if c.operation(join).operands().len() == 1 {
        let only = c.operand(c.operation(join).operands()[0]).value;
        let result = c.operation(join).results()[0];
        c.replace_uses_with(result, only);
        let operand = c.operation(join).operands()[0];
        c.set_operand(operand, None);
        c.invalidate_operation(join);
    }
}

/// Remove what nothing with an effect needs; return whether MIR changed. `unordered` says which
/// loads may go when their data is unread: such a load is no root, and where only its state
/// result is needed, that state stands for the load's state input instead.
// The callback's signature is its documentation.
#[allow(clippy::type_complexity)]
pub fn remove_dead_code_with(
    c: &mut Context,
    f: &MIFunction,
    unordered: Option<&dyn Fn(&Context, OperationId) -> bool>,
) -> bool {
    let mut live_ops = HashSet::default();
    let mut live_args = HashSet::default();
    let mut pending = Vec::new();
    let mut forwarded: crate::hash::HashMap<OperationId, ValueId> = Default::default();
    for &b in f.blocks(c) {
        for &arg in c.block(b).arguments() {
            if Some(b) == f.entry(c) || Some(b) == f.exit(c) || c.value(arg).ty.is_ordering() {
                pending.push(arg);
            }
        }
        for &o in c.block(b).operations() {
            if unordered.is_some_and(|u| u(c, o)) {
                forwarded.insert(o, state_input(c, o));
            } else if has_effect(c, o) {
                mark_operation(c, o, &mut live_ops, &mut pending);
            }
        }
    }
    while let Some(v) = pending.pop() {
        match c.value(v).owner {
            ValueProducer::Operation(o) => match forwarded.get(&o) {
                Some(&input) if c.value(v).ty == Type::State => pending.push(input),
                _ => mark_operation(c, o, &mut live_ops, &mut pending),
            },
            ValueProducer::Block(b) => {
                if live_args.insert(v) {
                    pending.extend(
                        c.block(b).incoming().iter().filter_map(|&e| {
                            c.operand(c.edge(e).operands()[c.value(v).number]).value
                        }),
                    );
                }
            }
        }
    }
    let mut dead_args: Vec<_> = f
        .blocks(c)
        .iter()
        .flat_map(|&b| c.block(b).arguments().iter().copied())
        .filter(|v| !live_args.contains(v))
        .collect();
    let dead_ops: Vec<_> = f
        .blocks(c)
        .iter()
        .flat_map(|&b| c.block(b).operations().iter().copied())
        .filter(|o| !live_ops.contains(o))
        .collect();
    dead_args.sort_by_key(|&v| std::cmp::Reverse(c.value(v).number));
    for &v in &dead_args {
        c.remove_block_argument(v);
    }
    // A dead load's state users that live take its state input instead, which a join may now
    // have twice.
    let mut joins: Vec<OperationId> = Vec::new();
    for &o in &dead_ops {
        if forwarded.contains_key(&o) {
            let state = *c
                .operation(o)
                .results()
                .iter()
                .find(|&&r| c.value(r).ty.is_ordering())
                .expect("a state result");
            for &u in c.value(state).uses() {
                if let crate::ir::OperandOwner::Operation(user) = c.operand(u).owner
                    && c.opcode(user) == GenericOp::StateJoin.id()
                    && live_ops.contains(&user)
                    && !joins.contains(&user)
                {
                    joins.push(user);
                }
            }
            // The input now: an earlier dead load of the chain has given it its own.
            let input = state_input(c, o);
            c.replace_uses_with(state, Some(input));
        }
    }
    for &o in &dead_ops {
        for id in c.operation(o).operands().to_vec() {
            c.set_operand(id, None);
        }
    }
    for &o in &dead_ops {
        c.invalidate_operation(o);
    }
    for join in joins {
        merge_join_inputs(c, join);
    }
    !dead_args.is_empty() || !dead_ops.is_empty()
}
pub fn remove_unused_block_arguments(c: &mut Context, f: &MIFunction) -> bool {
    // Removing an argument takes away only the uses its incoming edges made, so what is removed
    // in the end, and what stays in which order, does not depend on the order of removal. An
    // argument becomes unused only when one it feeds is removed: those are looked at again,
    // instead of every argument after each removal.
    let (entry, exit) = (f.entry(c), f.exit(c));
    let removable = |c: &Context, v: ValueId| {
        let ValueProducer::Block(b) = c.value(v).owner else {
            return false;
        };
        c.block(b).parent == f.body
            && Some(b) != entry
            && Some(b) != exit
            && c.block(b).arguments().get(c.value(v).number) == Some(&v)
            && c.value(v).ty != Type::State
            && c.value(v).uses().is_empty()
    };
    let mut pending: Vec<ValueId> = f
        .blocks(c)
        .iter()
        .flat_map(|&b| c.block(b).arguments().iter().copied())
        .collect();
    pending.reverse();
    let mut changed = false;
    while let Some(v) = pending.pop() {
        if !removable(c, v) {
            continue;
        }
        let ValueProducer::Block(b) = c.value(v).owner else {
            unreachable!()
        };
        let number = c.value(v).number;
        let fed: Vec<ValueId> = c
            .block(b)
            .incoming()
            .iter()
            .filter_map(|&e| c.operand(c.edge(e).operands()[number]).value)
            .collect();
        c.remove_block_argument(v);
        changed = true;
        pending.extend(fed);
    }
    changed
}
