//! Moving an ordinary load to a later state of its block (Python's `isel/mir_state.py`
//! `sink_load_state`), so that a fold can take it there, when the shared contents query
//! (`memory_disambiguate`) shows that nothing in between writes its bytes.
use super::memory_disambiguate::{
    MemoryCx, MemoryView, accesses_disjoint, load_unchanged_at, store_size, unordered_load,
};
use super::rewrite::matchers;
use crate::hash::HashSet;
use crate::ir::{OperandOwner, OperationId, ValueId, ValueProducer};
use crate::mir::generic::GenericProps;
use crate::mir::state::{join_states, optional_input_state, state_operand, state_result};
use crate::mir::{Context, GenericOp, Type};

/// Whether what `target` depends on in the load's block reads the load's value, which moving the
/// load to `target` would make a cycle; none when the walk runs out of budget. The load's own
/// state output does not count: moving the load hands its users its input state instead.
fn reads_load_after(
    context: &Context,
    target: ValueId,
    load: OperationId,
    work: i64,
) -> Option<bool> {
    let output = state_result(context, load);
    let incoming = optional_input_state(context, load);
    let block = context.operation(load).block;
    let mut pending = vec![target];
    let mut seen = HashSet::default();
    let mut remaining = work;
    while let Some(value) = pending.pop() {
        if Some(value) == incoming || !seen.insert(value) {
            continue;
        }
        remaining -= 1;
        if remaining < 0 {
            return None;
        }
        let ValueProducer::Operation(owner) = context.value(value).owner else {
            continue;
        };
        if context.operation(owner).block != block {
            continue;
        }
        if owner == load {
            if value != output {
                return Some(true);
            }
            continue;
        }
        pending.extend(
            context
                .operation(owner)
                .operands()
                .iter()
                .filter_map(|&o| context.operand(o).value),
        );
    }
    Some(false)
}

/// Whether `store` is an ordinary store the alias query keeps off the load's bytes.
fn writes_elsewhere(cx: &impl MemoryCx, store: OperationId, load: OperationId) -> bool {
    let context = cx.context();
    if context.opcode(store) != GenericOp::Store.id() {
        return false;
    }
    let GenericProps::Store(record) = matchers::generic(context, store) else {
        return false;
    };
    if record.volatile || record.ordering.is_some() {
        return false;
    }
    let inputs = matchers::data_inputs(context, store);
    let (value, destination) = (inputs[0], inputs[1]);
    let (Some(written), Some(read)) = (
        store_size(cx, &cx.value_type(value)),
        store_size(cx, &cx.value_type(cx.result(load))),
    ) else {
        return false;
    };
    let pointer = matchers::data_inputs(context, load)[0];
    accesses_disjoint(cx, pointer, read, destination, written, Some((load, store)))
}

/// Whether every user of the load's output state is something `target` waits for: walking back
/// from `target` over states reaches each one. None of the effects in between may be selected: a
/// selected load may be folded into an instruction with data inputs the generic graph does not
/// show, which the moved load could feed.
fn orders_before(
    context: &Context,
    output: ValueId,
    target: ValueId,
    load: OperationId,
    selected: &dyn Fn(OperationId) -> bool,
    work: i64,
) -> bool {
    let mut users: HashSet<OperationId> = context
        .value(output)
        .uses()
        .iter()
        .filter_map(|&u| match context.operand(u).owner {
            OperandOwner::Operation(owner) => Some(owner),
            OperandOwner::Edge(_) => None,
        })
        .collect();
    let block = context.operation(load).block;
    let mut pending = vec![target];
    let mut seen = HashSet::default();
    let mut remaining = work;
    while let Some(value) = pending.pop() {
        if value == output || !seen.insert(value) {
            continue;
        }
        remaining -= 1;
        if remaining < 0 {
            return false;
        }
        let ValueProducer::Operation(owner) = context.value(value).owner else {
            continue;
        };
        if context.operation(owner).block != block {
            continue;
        }
        if selected(owner) {
            return false;
        }
        users.remove(&owner);
        pending.extend(
            context
                .operation(owner)
                .operands()
                .iter()
                .filter_map(|&o| context.operand(o).value)
                .filter(|&v| context.value(v).ty == Type::State),
        );
    }
    users.is_empty()
}

/// Move an ordinary load to read at `target`, a later state of its block.
///
/// The load's bytes must be the same at `target` (`load_unchanged_at`), and the effects ordered
/// after the load must all come before `target`, so that the load stays after them. The users of
/// the load's output state then take its input state, and the load reads at `target`; the effects
/// that used `target` take it joined with the load's output, so that a later write of its bytes
/// still waits for the read. Readers of `target` stay parallel to the load. Effects already
/// selected (`selected`) after `target` keep their state, which only an ordinary store of other
/// bytes may; any other selected effect after `target`, a selected one before it, an edge, or a
/// data dependency of `target` on the load's value, which would be a cycle, refuses the move.
/// Returns whether the load reads at `target`.
// Python's parameters.
#[allow(clippy::too_many_arguments)]
pub fn sink_load_state(
    context: &mut Context,
    function: &crate::mir::MIFunction,
    data: Option<&crate::llvm_ir::Module>,
    layout: &crate::llvm_ir::DataLayout,
    policy: &super::memory_disambiguate::DisambiguationPolicy,
    load: OperationId,
    target: ValueId,
    selected: &dyn Fn(OperationId) -> bool,
) -> bool {
    let view = MemoryView {
        context,
        function,
        data,
        layout,
        policy: *policy,
    };
    if !unordered_load(&view, load) {
        return false;
    }
    let Some(incoming) = optional_input_state(context, load) else {
        return false;
    };
    if target == incoming {
        return true;
    }
    let output = state_result(context, load);
    if !load_unchanged_at(&view, load, target) {
        return false;
    }
    let block = context.operation(load).block;
    for &use_ in context.value(output).uses() {
        let OperandOwner::Operation(owner) = context.operand(use_).owner else {
            return false;
        };
        if context.operation(owner).block != block || selected(owner) {
            return false;
        }
    }
    let mut later = Vec::new();
    for &use_ in context.value(target).uses() {
        let OperandOwner::Operation(owner) = context.operand(use_).owner else {
            return false;
        };
        if unordered_load(&view, owner) {
            continue;
        }
        if selected(owner) {
            // Its selected instruction keeps the state it has; that is enough for a store that
            // cannot write the load's bytes.
            if !writes_elsewhere(&view, owner, load) {
                return false;
            }
            continue;
        }
        later.push(use_);
    }
    // load_unchanged_at reached the load's input on every path from `target`; an effect after
    // the load that `target` does not wait for would lose its order with the read.
    let work = policy.move_work;
    if reads_load_after(context, target, load, work) != Some(false)
        || !orders_before(context, output, target, load, selected, work)
    {
        return false;
    }
    for use_ in context.value(output).uses().to_vec() {
        context.set_operand(use_, Some(incoming));
    }
    let operand = state_operand(context, load);
    context.set_operand(operand, Some(target));
    let block = block.expect("a placed load");
    let joined = join_states(context, block, &[target, output], None);
    for use_ in later {
        context.set_operand(use_, Some(joined));
    }
    true
}
