//! Block arguments that always hold what another value holds (Python `mir/equal_arguments.py`).
//!
//! [`equal_arguments`] finds them and [`merge_equal_arguments`] replaces each by the value it
//! equals, its leader, and removes it with the edge operands that fed it.
//!
//! An argument that every edge passes the same value is that value, and two arguments of one
//! block that receive the same on every edge are one value. "The same" counts the arguments
//! found equal so far, so the relation follows cycles of them. The numbering is optimistic
//! (Simpson's RPO algorithm): an edge not visited yet does not speak against the others, and the
//! walk repeats until nothing changes.
//!
//! The leader is the value passed, or the first of the arguments of a block. Its definition
//! dominates the block of every argument it stands for.
//!
//! Only arguments in a register class take part, each with a leader in the same class and of
//! the same bits. An argument that some edge passes an uncommitted `arbitrary` value is left
//! alone because it is undefined on that edge. Keep a terminator result
//! behind its block argument too. Otherwise placement can hoist its
//! readers before the terminator that produces it.
use crate::hash::{HashMap, HashSet};

use crate::graph::dfs::postorder;
use crate::ir::{BlockId, Trait, ValueId, ValueProducer};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, MIFunction, Type};

/// The walks allowed beyond one per block before the numbering counts as not settling.
const SPARE_WALKS: usize = 16;

/// Whether two values are the same bits of registers of one class, so that one holding what the
/// other holds holds all of it.
pub fn same_register_kind(cx: &Context, first: ValueId, second: ValueId) -> bool {
    match (&cx.value(first).ty, &cx.value(second).ty) {
        (Type::Class(a), Type::Class(b)) => a.class == b.class && a.subregister == b.subregister,
        _ => false,
    }
}

fn edge_value(cx: &Context, edge: crate::ir::EdgeId, position: usize) -> ValueId {
    cx.operand(cx.edge(edge).operands()[position])
        .value
        .expect("a resolved edge operand")
}

fn takes_part(cx: &Context, argument: ValueId, block: BlockId) -> bool {
    let position = cx.value(argument).number();
    matches!(cx.value(argument).ty, Type::Class(_))
        && !cx
            .block(block)
            .incoming()
            .iter()
            .any(|&edge| {
                let value = edge_value(cx, edge, position);
                is_arbitrary(cx, value) || matches!(cx.value(value).owner, ValueProducer::Operation(op) if cx.has_trait(op, &Trait::Terminator))
            })
}

/// The block arguments of `function` that hold what another value holds wherever they are read,
/// each with that value, its leader, in the order the numbering first met them. Arguments that
/// `eligible` rejects keep to themselves; they can still lead others.
pub fn equal_arguments(
    cx: &Context,
    function: &MIFunction,
    eligible: &dyn Fn(&Context, ValueId) -> bool,
) -> Vec<(ValueId, ValueId)> {
    let entry = function.entry(cx).expect("an entry block");
    let mut order = postorder([entry], |block| cx.successors_iter(block));
    order.reverse();
    let reachable: HashSet<BlockId> = order.iter().copied().collect();
    let mut joined: Vec<(BlockId, Vec<ValueId>)> = Vec::new();
    for &block in &order {
        if cx.block(block).incoming().is_empty() {
            continue;
        }
        let arguments: Vec<ValueId> = cx
            .block(block)
            .arguments()
            .iter()
            .copied()
            .filter(|&argument| takes_part(cx, argument, block) && eligible(cx, argument))
            .collect();
        if !arguments.is_empty() {
            joined.push((block, arguments));
        }
    }
    let tracked: HashSet<ValueId> = joined
        .iter()
        .flat_map(|(_, arguments)| arguments.iter().copied())
        .collect();
    // The numbers in the order of their first assignment, as Python's dict has them.
    let mut numbered: Vec<ValueId> = Vec::new();
    let mut numbers: HashMap<ValueId, ValueId> = HashMap::default();
    for _ in 0..order.len() + SPARE_WALKS {
        let mut changed = false;
        for (block, arguments) in &joined {
            let edges: Vec<_> = cx
                .block(*block)
                .incoming()
                .iter()
                .copied()
                .filter(|&edge| reachable.contains(&cx.edge(edge).source))
                .collect();
            // What the edges pass (none for an edge not visited yet), with the arguments that
            // receive it.
            let mut joins: Vec<(Vec<Option<ValueId>>, Vec<ValueId>)> = Vec::new();
            for &argument in arguments {
                let position = cx.value(argument).number();
                let mut incoming: Vec<Option<ValueId>> = Vec::new();
                let mut first: Option<ValueId> = None;
                let mut agree = true;
                for &edge in &edges {
                    let value = edge_value(cx, edge, position);
                    let number = if tracked.contains(&value) {
                        numbers.get(&value).copied()
                    } else {
                        Some(value)
                    };
                    incoming.push(number);
                    let Some(number) = number else {
                        continue;
                    };
                    match first {
                        None => first = Some(number),
                        Some(first) if first != number => agree = false,
                        Some(_) => {}
                    }
                }
                let leader = match first {
                    Some(first) if agree && same_register_kind(cx, first, argument) => first,
                    _ => {
                        let at = match joins.iter().position(|(key, _)| *key == incoming) {
                            Some(at) => at,
                            None => {
                                joins.push((incoming, Vec::new()));
                                joins.len() - 1
                            }
                        };
                        let same = &mut joins[at].1;
                        match same
                            .iter()
                            .copied()
                            .find(|&other| same_register_kind(cx, other, argument))
                        {
                            Some(other) => other,
                            None => {
                                same.push(argument);
                                argument
                            }
                        }
                    }
                };
                match numbers.insert(argument, leader) {
                    None => {
                        numbered.push(argument);
                        changed = true;
                    }
                    Some(old) => changed |= old != leader,
                }
            }
        }
        if !changed {
            return numbered
                .into_iter()
                .map(|argument| (argument, numbers[&argument]))
                .filter(|&(argument, leader)| leader != argument)
                .collect();
        }
    }
    // A numbering that does not settle proves nothing.
    Vec::new()
}

/// Replace every block argument of `function` that equals another value by that value and
/// remove it; return how many went. `eligible` says which arguments may go. What only fed a
/// removed argument is left without a use, for the caller's dead code removal.
pub fn merge_equal_arguments(
    cx: &mut Context,
    function: &MIFunction,
    eligible: &dyn Fn(&Context, ValueId) -> bool,
) -> usize {
    let leaders = equal_arguments(cx, function, eligible);
    for &(argument, leader) in &leaders {
        cx.replace_uses_with(argument, Some(leader));
    }
    for &(argument, _) in &leaders {
        cx.remove_block_argument(argument);
    }
    leaders.len()
}
