//! Blocks that several `indirectbr` enter, through one dispatch (Python's
//! `_merge_indirect_branches` in `isel/llvm2mir.py`).
//!
//! An indirect edge cannot be split: the branch lands on its target's label, so the moves into
//! the target's arguments happen in the target, and two indirect branches entering it would have
//! to leave its arguments in the same places. Clang's code never has that shape, as it routes all
//! computed gotos of a function through one `indirectbr`; other optimizers duplicate them, as
//! interpreters want. [`merge_indirect_branches`] merges the `indirectbr`s that share a target,
//! directly or through others, into one in a dispatch block of their own, as clang emits them:
//! each source jumps there with its address and, for every argument of every target of the group,
//! the value it passes, or an undefined value for a target it does not reach. The dispatch block
//! jumps indirectly, with the group's targets as its successors, in the order they first appear.
//! Post-allocation tail duplication copies the dispatch back into the sources.
//!
//! Where every source reads its target from memory as its last effect, the read moves into the
//! dispatch, and with it the pure operations that only compute its address, as far as all sources
//! compute it alike: what differs between them (the opcode) goes on the edges, what they share
//! (the table) is used in place. The dispatch then has the read next to its jump, which selection
//! makes the jump's memory operand.
use crate::graph::dominance::{DominatorTree, compute_dominator_tree};
use crate::hash::HashMap;
use crate::ir::ssa_construction::SSAConstruct;
use crate::ir::{BlockId, OpId, OperandId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::invoke_results::{invoke_result_reaches, is_invoke_result};
use crate::mir::{BlockProperties, Context, GenericOp, MIFunction, OperationProperties, Type};
use std::collections::BTreeMap;

fn plain(op: GenericOp) -> OperationProperties {
    OperationProperties::new(
        crate::mir::GenericProps::from_attributes(op.info().props, BTreeMap::new())
            .expect("default properties"),
    )
}

/// An undefined value of the MIR type `ty`, in the entry block.
fn undefined(cx: &mut Context, function: &MIFunction, ty: &Type) -> ValueId {
    let entry = function.entry(cx).expect("an entry block");
    let undef = crate::mir::new_mi_operation(cx, entry, GenericOp::Undef, plain(GenericOp::Undef));
    cx.add_result(undef, ty.clone())
}

fn terminator(cx: &Context, block: BlockId) -> OperationId {
    *cx.block(block).operations().last().expect("a terminator")
}

fn owner(cx: &Context, value: ValueId) -> Option<OperationId> {
    match cx.value(value).owner {
        ValueProducer::Operation(op) => Some(op),
        ValueProducer::Block(_) => None,
    }
}

/// Make every block that `indirectbr`s enter the target of one only; `sources` are the blocks
/// that end in one, in block order. `names` are the function's block labels.
pub fn merge_indirect_branches<N>(
    cx: &mut Context,
    function: &MIFunction,
    sources: &[BlockId],
    names: &mut N,
    unique: impl Fn(&mut N, &'static str) -> crate::bytes::ByteString,
) {
    let mut group_of: HashMap<BlockId, usize> = HashMap::default();
    let mut groups: Vec<Vec<BlockId>> = Vec::new();
    for &source in sources {
        let mut joined: Vec<usize> = cx
            .successors(source)
            .iter()
            .filter_map(|dest| group_of.get(dest).copied())
            .collect();
        joined.sort_unstable();
        joined.dedup();
        let group = if joined.is_empty() {
            groups.push(Vec::new());
            groups.len() - 1
        } else {
            for &other in &joined[1..] {
                let moved = std::mem::take(&mut groups[other]);
                groups[joined[0]].extend(moved);
            }
            joined[0]
        };
        groups[group].push(source);
        for &member in &groups[group] {
            for dest in cx.successors(member) {
                group_of.insert(dest, group);
            }
        }
    }
    let order: HashMap<BlockId, usize> = function
        .blocks(cx)
        .iter()
        .enumerate()
        .map(|(i, &b)| (b, i))
        .collect();
    let mut merged = false;
    for mut members in groups {
        if members.len() > 1 {
            members.sort_by_key(|b| order[b]);
            let label = unique(names, "indirectbr.dispatch");
            merge_group(cx, function, &members, label);
            merged = true;
        }
    }
    if merged {
        repair_dominance(cx, function);
    }
}

/// Give the values whose definitions no longer dominate their uses block arguments where the
/// paths meet again. A target that one `indirectbr` entered could use what its source's
/// dominators define without a phi; behind the dispatch block that definition may no longer
/// dominate it. Every such value is defined again, as undefined, in the entry block: a path that
/// did not pass its definition is one the program never took to that use.
fn repair_dominance(cx: &mut Context, function: &MIFunction) {
    let entry = function.entry(cx).expect("an entry block");
    let tree = {
        let cx: &Context = cx;
        compute_dominator_tree(
            entry,
            |b| cx.predecessors_iter(b),
            |b| cx.successors_iter(b),
        )
    };
    let mut order: Vec<ValueId> = Vec::new();
    let mut uses: HashMap<ValueId, Vec<(BlockId, OperandId)>> = HashMap::default();
    for &block in function.blocks(cx) {
        let mut operands: Vec<OperandId> = cx
            .block(block)
            .operations()
            .iter()
            .flat_map(|&op| cx.operation(op).operands().to_vec())
            .collect();
        for &edge in cx.block(block).outgoing() {
            operands.extend(cx.edge(edge).operands().iter().copied());
        }
        for operand in operands {
            let Some(value) = cx.operand(operand).value else {
                continue;
            };
            if cx.value(value).ty != Type::State && !dominates_use(cx, &tree, value, block) {
                uses.entry(value)
                    .or_insert_with(|| {
                        order.push(value);
                        Vec::new()
                    })
                    .push((block, operand));
            }
        }
    }
    if order.is_empty() {
        return;
    }
    let mut construct = SSAConstruct::new();
    for (index, &value) in order.iter().enumerate() {
        let ty = cx.value(value).ty.clone();
        let undef = undefined(cx, function, &ty);
        construct.write(entry, index, undef);
        let defining = defining_block(cx, function, value);
        construct.write(defining, index, value);
    }
    for block in function.blocks(cx).to_vec() {
        construct.seal_predecessors(cx, block);
    }
    for (index, &value) in order.iter().enumerate() {
        let ty = cx.value(value).ty.clone();
        for &(block, operand) in &uses[&value] {
            let read = construct.read(cx, block, index, ty.clone());
            cx.set_operand(operand, Some(read));
        }
    }
}

/// An invoke defines its result only on the normal edge. Give that edge
/// its own block if another edge also enters the normal destination.
fn defining_block(cx: &mut Context, function: &MIFunction, value: ValueId) -> BlockId {
    let block = cx.value_block(value).expect("a placed value");
    if !is_invoke_result(cx, value) {
        return block;
    }
    let edge = cx.block(block).outgoing()[0];
    let dest = cx.edge(edge).dest;
    if cx.block(dest).incoming().len() == 1 {
        return dest;
    }
    let normal = crate::x86::passes::split_edge(cx, function, edge);
    // The state goes through the new block's argument, as in every block.
    let state = cx.add_argument(normal, Type::State);
    let operand = cx
        .edge(edge)
        .operands()
        .iter()
        .copied()
        .find(|&operand| {
            let value = cx.operand(operand).value;
            value.is_some_and(|value| cx.value(value).ty == Type::State)
        })
        .expect("a state on the normal edge");
    let value = cx.operand(operand).value;
    let first = cx.block(block).outgoing()[0];
    cx.add_operand(crate::ir::OperandOwner::Edge(first), value);
    cx.set_operand(operand, Some(state));
    cx.add_operation(normal, GenericOp::Br.id(), plain(GenericOp::Br));
    normal
}

/// Whether `value` is available in `block`: defined there or in a block that dominates it.
/// Unreachable code is left alone.
fn dominates_use(
    cx: &Context,
    tree: &DominatorTree<BlockId>,
    value: ValueId,
    block: BlockId,
) -> bool {
    let Some(defining) = cx.value_block(value) else {
        return true;
    };
    if defining == block || !tree.is_reachable(defining) || !tree.is_reachable(block) {
        return true;
    }
    if is_invoke_result(cx, value) {
        return invoke_result_reaches(cx, tree, defining, block);
    }
    tree.dominates(defining, block)
}

/// A position of the target's computation that every member has: the operation of each member
/// there (the load at the root, pure operations below it), or the member values that become
/// leaves (`operations` empty).
struct Sunk {
    operations: Vec<OperationId>,
    values: Vec<ValueId>,
    children: Vec<Sunk>,
    name: Option<OpId>,
    properties: Option<OperationProperties>,
    ty: Option<Type>,
}

fn properties(cx: &Context, op: OperationId) -> OperationProperties {
    matchers::properties(cx, op).clone()
}

/// The computation of `values`, one per member, as far as the members agree. The `root` is the
/// members' target loads.
fn unify_sunk(cx: &Context, values: &[ValueId], root: bool) -> Sunk {
    let owners: Vec<Option<OperationId>> = values.iter().map(|&v| owner(cx, v)).collect();
    let leaf = || Sunk {
        operations: Vec::new(),
        values: values.to_vec(),
        children: Vec::new(),
        name: None,
        properties: None,
        ty: None,
    };
    let Some(first) = owners[0] else {
        return leaf();
    };
    if !owners
        .iter()
        .zip(values)
        .all(|(&o, &v)| sinks(cx, o, v, first, root))
    {
        return leaf();
    }
    let operations: Vec<OperationId> = owners.into_iter().flatten().collect();
    let count = cx.operation(first).operands().len();
    let arity = if root { count - 1 } else { count };
    let children = (0..arity)
        .map(|number| {
            let inputs: Vec<ValueId> = operations
                .iter()
                .map(|&op| {
                    cx.operand(cx.operation(op).operands()[number])
                        .value
                        .expect("an operand")
                })
                .collect();
            unify_sunk(cx, &inputs, false)
        })
        .collect();
    Sunk {
        operations,
        values: values.to_vec(),
        children,
        name: Some(cx.operation(first).name),
        properties: Some(properties(cx, first)),
        ty: Some(cx.value(cx.operation(first).results()[0]).ty.clone()),
    }
}

/// Whether a member's operation joins the dispatch's copy of `first`: the same operation,
/// properties, operand count and result type, and its value the operation's result. Below the
/// root, only a pure operation whose result only the position above reads, and none that reads a
/// load, which stays next to the load to be folded into it (`movslq (%r9), %rax`).
fn sinks(
    cx: &Context,
    owner_op: Option<OperationId>,
    value: ValueId,
    first: OperationId,
    root: bool,
) -> bool {
    let Some(op) = owner_op else {
        return false;
    };
    let is_load = cx.opcode(op) == GenericOp::Load.id();
    if is_load != root
        || cx.operation(op).name != cx.operation(first).name
        || properties(cx, op) != properties(cx, first)
        || cx.operation(op).operands().len() != cx.operation(first).operands().len()
        || cx.value(cx.operation(op).results()[0]).ty
            != cx.value(cx.operation(first).results()[0]).ty
        || value != cx.operation(op).results()[0]
    {
        return false;
    }
    if root {
        return true;
    }
    cx.operation(op).results().len() == 1
        && cx.value(value).uses().len() == 1
        && !cx.operation(op).operands().iter().any(|&operand| {
            let input = cx.operand(operand).value.expect("an operand");
            cx.value(input).ty == Type::State
                || owner(cx, input).is_some_and(|o| cx.opcode(o) == GenericOp::Load.id())
        })
}

/// The member values the sunk computation reads, in building order.
fn sunk_leaves(node: &Sunk, out: &mut Vec<Vec<ValueId>>) {
    if node.operations.is_empty() {
        out.push(node.values.clone());
        return;
    }
    for child in &node.children {
        sunk_leaves(child, out);
    }
}

/// The computation of `node` in `dispatch`; for the root, the load, also its state, else
/// `state` unchanged.
fn build_sunk(
    cx: &mut Context,
    dispatch: BlockId,
    node: &Sunk,
    leaves: &mut impl Iterator<Item = ValueId>,
    state: ValueId,
) -> (ValueId, ValueId) {
    if node.operations.is_empty() {
        return (leaves.next().expect("a leaf"), state);
    }
    let name = node.name.expect("an operation");
    let mut inputs = Vec::new();
    for child in &node.children {
        inputs.push(build_sunk(cx, dispatch, child, leaves, state).0);
    }
    let mut properties = node.properties.clone().expect("properties");
    // The operands are added again, each with its constraint.
    properties.operand_constraints = Default::default();
    let operation = cx.add_operation(dispatch, name, properties);
    for input in inputs {
        crate::mir::add_mi_operand(cx, operation, Some(input), None);
    }
    let result = cx.add_result(operation, node.ty.clone().expect("a type"));
    let mut state = state;
    if cx.opcode(operation) == GenericOp::Load.id() {
        crate::mir::add_mi_operand(cx, operation, Some(state), None);
        state = cx.add_result(operation, Type::State);
    }
    (result, state)
}

/// Remove the operations of `member` that the dispatch now performs.
fn remove_sunk(cx: &mut Context, node: &Sunk, member: usize) {
    if node.operations.is_empty() {
        return;
    }
    cx.invalidate_operation(node.operations[member]);
    for child in &node.children {
        remove_sunk(cx, child, member);
    }
}

/// The read of the address the `indirectbr` ending `member` jumps to, if it can move into a
/// dispatch block: a plain load in `member` whose value only the jump reads, after which nothing
/// in `member` writes (its state goes to the edges, directly or through a state join only they
/// read).
fn sinkable_target_load(cx: &Context, member: BlockId) -> Option<OperationId> {
    let jump = terminator(cx, member);
    let target = cx.operand(cx.operation(jump).operands()[0]).value?;
    let load = owner(cx, target)?;
    let operation = cx.operation(load);
    if operation.block != Some(member)
        || !crate::isel::unread_loads::unordered_load(cx, load)
        || cx.value(target).uses().len() != 1
        || operation.results().len() != 2
        || operation.operands().len() != 2
        || cx.value(operation.results()[1]).ty != Type::State
    {
        return None;
    }
    let edge_states: Vec<OperandId> = cx
        .block(member)
        .outgoing()
        .iter()
        .map(|&e| cx.edge(e).operands()[0])
        .collect();
    for &use_ in cx.value(operation.results()[1]).uses() {
        if edge_states.contains(&use_) {
            continue;
        }
        let OperandOwner::Operation(join) = cx.operand(use_).owner else {
            return None;
        };
        if cx.opcode(join) != GenericOp::StateJoin.id()
            || cx.operation(join).block != Some(member)
            || cx
                .value(cx.operation(join).results()[0])
                .uses()
                .iter()
                .any(|u| !edge_states.contains(u))
        {
            return None;
        }
    }
    Some(load)
}

/// One dispatch block for the `indirectbr`s ending `members`.
fn merge_group(
    cx: &mut Context,
    function: &MIFunction,
    members: &[BlockId],
    label: crate::bytes::ByteString,
) {
    let mut targets: Vec<BlockId> = Vec::new();
    for &member in members {
        for dest in cx.successors(member) {
            if !targets.contains(&dest) {
                targets.push(dest);
            }
        }
    }
    let dispatch = cx.add_block(function.body, label, BlockProperties::default());
    cx.move_block_after(dispatch, *members.last().expect("members"));
    let mut state = cx.add_argument(dispatch, Type::State);
    let loads: Vec<Option<OperationId>> = members
        .iter()
        .map(|&m| sinkable_target_load(cx, m))
        .collect();
    let read = match loads[0] {
        Some(first)
            if loads
                .iter()
                .all(|load| load.is_some_and(|l| properties(cx, l) == properties(cx, first))) =>
        {
            let values: Vec<ValueId> = loads
                .iter()
                .map(|l| cx.operation(l.expect("a load")).results()[0])
                .collect();
            Some(unify_sunk(cx, &values, true))
        }
        _ => None,
    };
    let leaves: Vec<Vec<ValueId>> = match &read {
        None => vec![
            members
                .iter()
                .map(|&m| {
                    let jump = terminator(cx, m);
                    cx.operand(cx.operation(jump).operands()[0])
                        .value
                        .expect("a target")
                })
                .collect(),
        ],
        Some(read) => {
            let mut leaves = Vec::new();
            sunk_leaves(read, &mut leaves);
            leaves
        }
    };
    // A leaf all members share is used as it is; any other is an argument.
    let mut leaf_values = Vec::new();
    let mut leaf_arguments = Vec::new();
    for values in &leaves {
        if values.iter().all(|&v| v == values[0]) {
            leaf_values.push(values[0]);
            leaf_arguments.push(false);
        } else {
            let ty = cx.value(values[0]).ty.clone();
            leaf_values.push(cx.add_argument(dispatch, ty));
            leaf_arguments.push(true);
        }
    }
    let mut slots: Vec<Vec<ValueId>> = Vec::new();
    for &target in &targets {
        let arguments = cx
            .block(target)
            .arguments()
            .get(1..)
            .unwrap_or(&[])
            .to_vec();
        let mut values = Vec::new();
        for argument in arguments {
            let ty = cx.value(argument).ty.clone();
            values.push(cx.add_argument(dispatch, ty));
        }
        slots.push(values);
    }
    let mut sums = vec![0u64; targets.len()];
    let (mut known, mut profiled) = (true, true);
    for (position, &member) in members.iter().enumerate() {
        let jump = terminator(cx, member);
        let outgoing = cx.block(member).outgoing().to_vec();
        match crate::mir::successor_probabilities(cx, member) {
            None => known = false,
            Some(probabilities) => {
                for (&edge, &probability) in outgoing.iter().zip(probabilities) {
                    let dest = cx.edge(edge).dest;
                    let index = targets.iter().position(|&t| t == dest).expect("a target");
                    sums[index] += u64::from(probability);
                }
            }
        }
        profiled = profiled && crate::mir::has_profiled_probabilities(cx, member);
        let first_state = cx
            .operand(cx.edge(outgoing[0]).operands()[0])
            .value
            .expect("a state");
        let mut values = vec![first_state];
        for (values_of, &is_argument) in leaves.iter().zip(&leaf_arguments) {
            if is_argument {
                values.push(values_of[position]);
            }
        }
        for &target in &targets {
            let edge = outgoing
                .iter()
                .copied()
                .find(|&e| cx.edge(e).dest == target);
            let arguments = cx
                .block(target)
                .arguments()
                .get(1..)
                .unwrap_or(&[])
                .to_vec();
            for (number, argument) in arguments.into_iter().enumerate() {
                let value = match edge {
                    Some(edge) => cx
                        .operand(cx.edge(edge).operands()[number + 1])
                        .value
                        .expect("an edge value"),
                    None => {
                        let ty = cx.value(argument).ty.clone();
                        undefined(cx, function, &ty)
                    }
                };
                values.push(value);
            }
        }
        for edge in outgoing {
            cx.remove_edge(edge);
        }
        cx.invalidate_operation(jump);
        if let (Some(read), Some(load)) = (&read, loads[position]) {
            // Nothing after the read writes: it may as well happen in the dispatch, after all of
            // the member's effects.
            let read_state = cx.operation(load).results()[1];
            let before = cx
                .operand(cx.operation(load).operands()[1])
                .value
                .expect("a state");
            cx.replace_uses_with(read_state, Some(before));
            for value in &mut values {
                if *value == read_state {
                    *value = before;
                }
            }
            remove_sunk(cx, read, position);
        }
        cx.add_operation(member, GenericOp::Br.id(), plain(GenericOp::Br));
        cx.add_successor(member, dispatch, &values);
        crate::mir::set_successor_probabilities(cx, member, None, false);
    }
    let target_address = match &read {
        None => leaf_values[0],
        Some(read) => {
            // The target's read, after the members' effects.
            let mut leaves = leaf_values.iter().copied();
            let (address, after) = build_sunk(cx, dispatch, read, &mut leaves, state);
            state = after;
            address
        }
    };
    let jump = cx.add_operation(
        dispatch,
        GenericOp::IndirectBr.id(),
        plain(GenericOp::IndirectBr),
    );
    crate::mir::add_mi_operand(cx, jump, Some(target_address), None);
    for (&target, slot) in targets.iter().zip(&slots) {
        let mut values = vec![state];
        values.extend(slot.iter().copied());
        cx.add_successor(dispatch, target, &values);
    }
    if known {
        // The sources' odds, each source counted alike.
        let count = members.len() as u64;
        let mut merged: Vec<u64> = sums.iter().map(|total| total / count).collect();
        let largest = merged
            .iter()
            .enumerate()
            .fold(0, |best, (i, &m)| if m > merged[best] { i } else { best });
        let total: u64 = merged.iter().sum();
        merged[largest] += (1u64 << 31) - total;
        crate::mir::set_successor_probabilities(
            cx,
            dispatch,
            Some(merged.into_iter().map(|p| p as u32).collect()),
            profiled,
        );
    }
}
