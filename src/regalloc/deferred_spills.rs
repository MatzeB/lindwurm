//! Place stores for displaced values once the block walk and edge reconciliation
//! have recorded all spill points and block entry states.
//! Python `regalloc/deferred_spills.py`.

use super::context::{AllocState, Env, RegAllocContext, RegAllocState, SpillPoint, top_of};
use super::costs::weight;
use super::reconcile::check_shared_branch_store;
use crate::graph::block_frequency::py_sum;
use crate::graph::dominance::DominatorTree;
use crate::hash::HashSet;
use crate::ir::{BlockId, OperationId, ValueId, ValueProducer};
use crate::mir::Context;
use crate::x86::access::{block_of, value_block};
use crate::x86::regalloc::hooks;

/// The operation to insert in front of to land just after `value` is defined.
///
/// A block argument is defined by the block itself, so its store goes at the top; anything else is
/// defined by an operation and goes right behind it. Behind a terminator, which defines results
/// only for its first edge, such as the call of an invoke, is the top of that edge's block: split
/// critical edges make it the only way in.
fn after_definition(cx: &Context, value: ValueId) -> OperationId {
    match cx.value(value).owner {
        ValueProducer::Block(block) => top_of(cx, block),
        ValueProducer::Operation(operation) => {
            let block = block_of(cx, operation);
            let operations = cx.block(block).operations();
            let index = operations
                .iter()
                .position(|&o| o == operation)
                .expect("the operation")
                + 1;
            if index < operations.len() {
                return operations[index];
            }
            // Inline assembly that may jump has its results on every edge, which selection
            // passes straight on into its successors' arguments.
            assert!(
                !(crate::x86::extension_analysis::opcode_of(cx, operation).is_some_and(|opcode| {
                    opcode.info().control_flow == crate::x86::instructions::ControlFlow::AsmGoto
                }) && cx.block(block).outgoing().len() > 1),
                "a value would be stored behind the asm goto of {}",
                cx.block(block).label.escaped()
            );
            let successor = cx.edge(cx.block(block).outgoing()[0]).dest;
            assert_eq!(
                cx.block(successor).incoming().len(),
                1,
                "a value defined by a terminator has a unique successor"
            );
            top_of(cx, successor)
        }
    }
}

/// The least frequent block top that serves every point in `needs`.
///
/// Such a block dominates all of them, lies below the definition, and has `value` in its register
/// on entry, which the recorded entry state proves for every path into it: a store at its top reads
/// the right bits. Walk the dominator tree from the points' nearest common dominator up to the
/// definition's block, preferring the deepest block among equally frequent ones.
fn dominating_top(
    cx: &Context,
    ctx: &RegAllocContext,
    dominators: &DominatorTree<BlockId>,
    value: ValueId,
    needs: &[SpillPoint],
) -> Option<(OperationId, f64, ValueId)> {
    let definition = value_block(cx, value);
    let mut block = needs[0].block;
    for need in &needs[1..] {
        block = dominators.nearest_common_dominator(block, need.block);
    }
    let mut best: Option<(OperationId, f64, ValueId)> = None;
    while block != definition {
        if let Some(state) = ctx.entry_states.get(&block)
            && state.register.contains_key(&value)
            && !state.in_memory.contains(&value)
            && best.is_none_or(|b| weight(ctx, block) < b.1)
        {
            best = Some((
                top_of(cx, block),
                weight(ctx, block),
                state.representative(value),
            ));
        }
        let Some(parent) = dominators.immediate_dominator(block) else {
            break;
        };
        block = parent;
    }
    best
}

/// The needs whose block no other need's block strictly dominates: a store at the dominating one
/// has filled the slot on every path to the others.
fn first_needs(dominators: &DominatorTree<BlockId>, needs: &[SpillPoint]) -> Vec<SpillPoint> {
    needs
        .iter()
        .filter(|need| {
            !needs
                .iter()
                .any(|other| dominators.strictly_dominates(other.block, need.block))
        })
        .cloned()
        .collect()
}

/// Fill the slot of every value that was evicted, now that all points known.
///
/// The definition and recorded eviction points each retain a valid SSA representative and its
/// physical location. Arbitrary intervening positions need a separate proof of register
/// availability, even though the SSA definition dominates them. Whatever point it takes, the store
/// has to come before every eviction point and before every edge that displaced the value at a
/// boundary while it was still in its register: those are all the places its slot is first needed.
/// The least frequent of these serves:
///
/// - The one eviction point, when that is all there is.
/// - A store at each eviction point and recorded edge, when there are several.
/// - For a value only boundaries displaced, the edges into those boundaries that still had it in
///   its register, which `reconcile_edge` recorded.
/// - A store at each eviction point and recorded edge together, when a value has both, leaving out
///   those another of them dominates (`first_needs`).
/// - The top of a block below the definition that dominates all of them, where the value is still
///   in its register (`dominating_top`).
/// - The definition, which dominates every point.
///
/// On ties the later point wins, which leaves the earlier paths alone.
///
/// An eviction point whose block `keep_unused_loop_values_in_memory` later took to memory has no
/// register to store from. Where every edge into that block brings the slot filled, from a
/// predecessor that has the value in memory or across an edge need of its own, the point needs no
/// store and drops out (`entered_filled`), and the stores below the definition remain choices,
/// then only where strictly cheaper. Otherwise only the definition and the dominating top remain:
/// Lua's dispatch stored its frame base every round that way, for handlers that call.
pub(super) fn emit_deferred_spills(env: &mut Env, am: &mut crate::mir::analyses::Manager<'_>) {
    let dominators = am.get_analysis((env.cx, env.function), crate::mir::analyses::dominators);
    // Sorted, because `displaced` is a set of values.
    let mut displaced_only: Vec<ValueId> = env
        .ctx
        .displaced
        .iter()
        .filter(|v| !env.ctx.spill_points.contains_key(v) && !env.ctx.filled_on_entry.contains(v))
        .collect();
    displaced_only.sort_by_key(|v| env.ctx.value_order[v]);
    let values: Vec<ValueId> = env.ctx.spill_points.keys().chain(displaced_only).collect();
    for value in values {
        let (cx, ctx) = (&*env.cx, &env.ctx);
        let mut points: Vec<SpillPoint> = ctx.spill_points.get(&value).cloned().unwrap_or_default();
        let edges: Vec<SpillPoint> = if ctx.displaced.contains(&value) {
            ctx.displaced_edges.get(&value).cloned().unwrap_or_default()
        } else {
            Vec::new()
        };
        let mut unavailable: Vec<SpillPoint> = points
            .iter()
            .filter(|point| !point_available(cx, ctx, value, point))
            .cloned()
            .collect();
        let lifted = !unavailable.is_empty()
            && unavailable
                .iter()
                .all(|point| entered_filled(cx, ctx, value, point.block, &edges));
        if lifted {
            // Their blocks are entered with the slot filled: the needs on the way in stand for
            // them, and the store can still go where those arise rather than at a block that
            // dominates them all.
            points.retain(|point| !unavailable.contains(point));
            unavailable.clear();
        }
        let available_points = unavailable.is_empty();
        let definition = weight(ctx, value_block(cx, value));
        // Candidates as (weight, preference, insertion points); later positions prefer lower
        // numbers.
        // Python's list of tuples.
        #[allow(clippy::type_complexity)]
        let mut choices: Vec<(f64, i32, Vec<(OperationId, ValueId)>)> =
            vec![(definition, 3, vec![(after_definition(cx, value), value)])];
        // A carried argument and its entering value have identical bits. When slot coalescing
        // proved that they can share a home, filling it at the entering definition also serves
        // every eviction of the argument. Follow enclosing carried arguments as well: a nested
        // loop need not store an unchanged value on every outer iteration.
        let leader = |v: ValueId| ctx.spill_leader.get(&v).copied().unwrap_or(v);
        let mut entering = value;
        while let Some(carried) = ctx.carried.get(&entering) {
            let source = carried.value;
            if leader(source) != leader(value) {
                break;
            }
            choices.push((
                weight(ctx, value_block(cx, source)),
                3,
                vec![(after_definition(cx, source), source)],
            ));
            entering = source;
        }
        if available_points && points.len() == 1 && !ctx.displaced.contains(&value) {
            choices.push((
                weight(ctx, points[0].block),
                0,
                vec![(points[0].insertion_point(cx), points[0].value)],
            ));
        }
        if points.is_empty() && !edges.is_empty() {
            choices.push((
                py_sum(edges.iter().map(|e| weight(ctx, e.block))),
                1,
                edges
                    .iter()
                    .map(|e| (e.insertion_point(cx), e.value))
                    .collect(),
            ));
        } else if available_points && !points.is_empty() && !edges.is_empty() {
            // Below the definition only when strictly less frequent: the factor keeps sums of
            // rounded weights from beating it on a tie.
            let all: Vec<SpillPoint> = points.iter().chain(edges.iter()).cloned().collect();
            let first = first_needs(&dominators, &all);
            choices.push((
                py_sum(first.iter().map(|n| weight(ctx, n.block))) * (1.0 + 1e-9),
                4,
                first
                    .iter()
                    .map(|n| (n.insertion_point(cx), n.value))
                    .collect(),
            ));
        } else if available_points && points.len() > 1 && edges.is_empty() {
            // A store where each need arises: the cases of a dispatch that evict a value only some
            // of them need otherwise pay for a store in the dispatch, every round.
            choices.push((
                py_sum(points.iter().map(|p| weight(ctx, p.block))),
                1,
                points
                    .iter()
                    .map(|p| (p.insertion_point(cx), p.value))
                    .collect(),
            ));
        }
        // Complete: a slot is first expected full after an eviction, or at a boundary that
        // displaced the value, where an edge either records that it still had the register or
        // brings it in memory already.
        let needs: Vec<SpillPoint> = points.iter().chain(edges.iter()).cloned().collect();
        if !needs.is_empty()
            && let Some(top) = dominating_top(cx, ctx, &dominators, value, &needs)
        {
            choices.push((top.1, 2, vec![(top.0, top.2)]));
        }
        if lifted {
            // Stores below the definition and the dominating top only where strictly cheaper: a
            // split of one block's weight into the needs it covers would add a store and save
            // none.
            for choice in &mut choices {
                if matches!(choice.1, 0 | 1 | 4) {
                    choice.0 *= 1.0 + 1e-9;
                }
            }
        }
        // The first of the minimal (weight, preference).
        let mut best = 0;
        for (index, choice) in choices.iter().enumerate().skip(1) {
            let key = (choice.0, choice.1);
            let current = (choices[best].0, choices[best].1);
            if key.0 < current.0 || (key.0 == current.0 && key.1 < current.1) {
                best = index;
            }
        }
        let positions = choices.swap_remove(best).2;
        let slot = env.ctx.spill_infos[&value];
        for (at, representative) in positions {
            let block = block_of(env.cx, at);
            if env.cx.block(block).outgoing().len() > 1
                && env.cx.block(block).operations().last() == Some(&at)
            {
                check_shared_branch_store(env, block, value, value, None);
            }
            hooks::spill(env.cx, env.function, at, representative, slot);
        }
    }
}

/// Whether `point`'s representative still holds `value` in a register: a block argument does only
/// while its block's entry has the value in one, which `keep_unused_loop_values_in_memory` may
/// have taken back after the walk recorded the point.
fn point_available(
    cx: &Context,
    ctx: &RegAllocContext,
    value: ValueId,
    point: &SpillPoint,
) -> bool {
    let representative = point.value;
    match cx.value(representative).owner {
        ValueProducer::Block(block) if ctx.origin.contains_key(&representative) => {
            ctx.entry_states[&block].register.contains_key(&value)
        }
        _ => true,
    }
}

/// Whether every edge into `block` brings `value` with its slot filled: from a predecessor that
/// has it in memory, or across an edge whose need deferred placement serves (`edges`).
fn entered_filled(
    cx: &Context,
    ctx: &RegAllocContext,
    value: ValueId,
    block: BlockId,
    edges: &[SpillPoint],
) -> bool {
    let needs: HashSet<BlockId> = edges.iter().map(|need| need.block).collect();
    for &edge in cx.block(block).incoming() {
        let source = cx.edge(edge).source;
        let Some(exit_state) = ctx.exit_states.get(&source) else {
            return false;
        };
        if exit_state.in_memory.contains(&value) || needs.contains(&source) {
            continue;
        }
        return false;
    }
    !cx.block(block).incoming().is_empty()
}

/// Retain both logical identities and their current SSA definitions.
pub(super) fn snapshot(state: &RegAllocState) -> AllocState {
    AllocState {
        register: state.register.clone(),
        in_memory: state.in_memory.clone(),
        current: state.current.clone(),
    }
}
