//! Sink ordinary reads below rejecting guards before instruction selection (Python's
//! `isel/guarded_loads.py`).
//!
//! [`sink_guarded_loads`] moves a load into a conditional branch's unique-entry successor when
//! that successor dominates every data use. Only fixed addresses are eligible, a global's or a
//! static stack object's plus a constant offset: sinking a dynamic address can extend its live
//! inputs and add spills or copies despite removing reads. The destination cannot be entered more
//! often than the source, including when it precedes a nested loop. This never hoists a read onto
//! a path that did not execute it.
//!
//! The shared `load_unchanged_at` query proves its bytes survive the source's remaining effects.
//! At the destination, ordinary reads stay parallel while the new read precedes every subsequent
//! ordered effect and outgoing state edge. The input is unscheduled generic MIR with block-local
//! memory state passed on CFG edges, as produced by LLVM-to-MIR.
use super::memory_disambiguate::{MemoryCx, load_unchanged_at, unordered_load};
use super::rewrite::RewriteContext;
use crate::graph::dominance::{DominatorTree, compute_dominator_tree};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperandId, OperandOwner, ValueId};
use crate::mir::state::{input_state, is_arbitrary, join_states, state_operand, state_result};
use crate::mir::{Context, GenericOp, Type};

/// The block a use reads in: an operation's, or an edge's source.
fn use_block(cx: &Context, use_: OperandId) -> Option<BlockId> {
    match cx.operand(use_).owner {
        OperandOwner::Operation(owner) => cx.operation(owner).block,
        OperandOwner::Edge(edge) => Some(cx.edge(edge).source),
    }
}

/// The first ordered effects and edges reached through parallel reads and joins (Python
/// `_frontier`). This follows explicit dependencies, not operation-list order: a block can have
/// several independent state paths. Running out of `work` refuses the move.
fn frontier(
    cx: &impl MemoryCx,
    block: BlockId,
    mut work: i64,
) -> Option<(ValueId, Vec<OperandId>)> {
    let context = cx.context();
    let entries: Vec<ValueId> = context
        .block(block)
        .arguments()
        .iter()
        .copied()
        .filter(|&a| context.value(a).ty == Type::State)
        .collect();
    let [entry] = entries[..] else {
        return None;
    };
    let mut local_work = work;
    for &operation in context.block(block).operations() {
        local_work -= 1;
        if local_work < 0 {
            return None;
        }
        for &operand in context.operation(operation).operands() {
            let Some(value) = context.operand(operand).value else {
                continue;
            };
            if context.value(value).ty == Type::State
                && (is_arbitrary(context, value) || context.value_block(value) != Some(block))
            {
                // Independent state roots and predecessor references can be valid SSA but bypass
                // this block's entry frontier.
                return None;
            }
        }
    }
    let mut pending = vec![entry];
    let mut seen: HashSet<ValueId> = HashSet::from_iter([entry]);
    let mut result = Vec::new();
    while let Some(value) = pending.pop() {
        for &use_ in context.value(value).uses() {
            work -= 1;
            if work < 0 {
                return None;
            }
            match context.operand(use_).owner {
                OperandOwner::Edge(edge) => {
                    if context.edge(edge).source != block {
                        return None;
                    }
                    result.push(use_);
                }
                OperandOwner::Operation(owner) => {
                    if context.operation(owner).block != Some(block) {
                        return None;
                    }
                    if context.opcode(owner) == GenericOp::StateJoin.id()
                        || unordered_load(cx, owner)
                    {
                        let after = state_result(context, owner);
                        if seen.insert(after) {
                            pending.push(after);
                        }
                    } else {
                        result.push(use_);
                    }
                }
            }
        }
    }
    Some((entry, result))
}

/// Whether `target` dominates the block of every use; a phi input is read on its edge.
fn all_uses_below(
    cx: &Context,
    uses: &[OperandId],
    target: BlockId,
    tree: &DominatorTree<BlockId>,
) -> bool {
    uses.iter().all(|&use_| {
        let Some(block) = use_block(cx, use_) else {
            return false;
        };
        tree.is_reachable(block) && tree.dominates(target, block)
    })
}

/// A global, or a static stack object: an alloca of a constant count in the entry block, which
/// selection addresses from the frame.
fn fixed<X>(cx: &RewriteContext<'_, X>, base: crate::ir::ValueId) -> bool {
    use crate::isel::rewrite::matchers;
    if matchers::matches(cx.context, base, &[GenericOp::Global]) {
        return true;
    }
    matchers::matches(cx.context, base, &[GenericOp::Alloca])
        && matchers::defining_op(cx.context, base).is_some_and(|owner| {
            cx.context.operation(owner).block == cx.function.entry(cx.context)
                && matchers::int_constant(cx.context, matchers::data_inputs(cx.context, owner)[0])
                    .is_some()
        })
}

/// Sink reads needed only below a guard; return whether any moved (Python `sink_guarded_loads`).
pub fn sink_guarded_loads(cx: &mut RewriteContext<'_, ()>) -> bool {
    let function = cx.function;
    let Some(entry) = function.entry(cx.context) else {
        return false;
    };
    let tree = compute_dominator_tree(
        entry,
        |b| cx.context.predecessors(b),
        |b| cx.context.successors(b),
    );
    let mut changed = false;
    for &source in &tree.preorder {
        let Some(&terminator) = cx.context.block(source).operations().last() else {
            continue;
        };
        if cx.context.opcode(terminator) != GenericOp::Br.id()
            || cx.context.block(source).outgoing().len() != 2
        {
            continue;
        }
        for load in cx.context.block(source).operations().to_vec() {
            if !cx.context.operation_exists(load)
                || cx.context.operation(load).block != Some(source)
                || !unordered_load(cx, load)
                || is_arbitrary(cx.context, input_state(cx.context, load))
            {
                continue;
            }
            // A fixed symbol or stack object plus an offset can be formed at the new read without
            // carrying address inputs through the guard. Dynamic bases and indices need a
            // separate pressure/profitability decision.
            let pointer = crate::isel::rewrite::matchers::data_inputs(cx.context, load)[0];
            match crate::isel::memory_disambiguate::memory_address(cx, pointer) {
                Some(address) if address.terms.is_empty() && fixed(cx, address.base) => {}
                _ => continue,
            }
            let data = cx.context.operation(load).results()[0];
            let uses = cx.context.value(data).uses().to_vec();
            if uses.is_empty() {
                continue;
            }
            for edge in cx.context.block(source).outgoing().to_vec() {
                let target = cx.context.edge(edge).dest;
                if cx.context.block(target).incoming().len() != 1
                    || tree.dominates(target, source)
                    || !all_uses_below(cx.context, &uses, target, &tree)
                {
                    continue;
                }
                let Some((target_entry, frontier)) =
                    frontier(cx, target, cx.disambiguation.move_work)
                else {
                    continue;
                };
                let number = cx.context.value(target_entry).number();
                let incoming = cx
                    .context
                    .operand(cx.context.edge(edge).operands()[number])
                    .value
                    .expect("an edge state");
                if !load_unchanged_at(cx, load, incoming) {
                    continue;
                }
                let after = state_result(cx.context, load);
                let before = input_state(cx.context, load);
                cx.context.replace_uses_with(after, Some(before));
                crate::isel::rewrite::builder::move_to_block(cx.context, load, target);
                let operand = state_operand(cx.context, load);
                cx.context.set_operand(operand, Some(target_entry));
                let mut joined: HashMap<ValueId, ValueId> = HashMap::default();
                for use_ in frontier {
                    let previous = cx.context.operand(use_).value.expect("a state");
                    let state = match joined.get(&previous) {
                        Some(&state) => state,
                        None => {
                            let state = join_states(cx.context, target, &[previous, after], None);
                            joined.insert(previous, state);
                            state
                        }
                    };
                    cx.context.set_operand(use_, Some(state));
                }
                changed = true;
                break;
            }
        }
    }
    changed
}
