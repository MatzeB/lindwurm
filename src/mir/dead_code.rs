//! Mark/sweep over operation operands and incoming block-argument values, including dead cycles.
use super::*;
use crate::ir::ValueProducer;
use std::collections::HashSet;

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
                    Some(GenericOp::Arbitrary | GenericOp::FrameSetup)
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
    let mut live_ops = HashSet::new();
    let mut live_args = HashSet::new();
    let mut pending = Vec::new();
    for &b in f.blocks(c) {
        for &arg in c.block(b).arguments() {
            if Some(b) == f.entry(c) || Some(b) == f.exit(c) || c.value(arg).ty.is_ordering() {
                pending.push(arg);
            }
        }
        for &o in c.block(b).operations() {
            if has_effect(c, o) {
                mark_operation(c, o, &mut live_ops, &mut pending);
            }
        }
    }
    while let Some(v) = pending.pop() {
        match c.value(v).owner {
            ValueProducer::Operation(o) => mark_operation(c, o, &mut live_ops, &mut pending),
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
    for &o in &dead_ops {
        for id in c.operation(o).operands().to_vec() {
            c.set_operand(id, None);
        }
    }
    for &o in &dead_ops {
        c.invalidate_operation(o);
    }
    !dead_args.is_empty() || !dead_ops.is_empty()
}
pub fn remove_unused_block_arguments(c: &mut Context, f: &MIFunction) -> bool {
    let mut changed = false;
    loop {
        let candidate = f
            .blocks(c)
            .iter()
            .copied()
            .filter(|&b| Some(b) != f.entry(c) && Some(b) != f.exit(c))
            .flat_map(|b| c.block(b).arguments().iter().copied())
            .find(|&v| c.value(v).ty != Type::State && c.value(v).uses().is_empty());
        let Some(v) = candidate else {
            break;
        };
        c.remove_block_argument(v);
        changed = true;
    }
    changed
}
