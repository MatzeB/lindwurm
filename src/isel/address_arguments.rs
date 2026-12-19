//! Factor same-base pointer joins for targets with two address registers (Python's
//! `isel/address_arguments.py` and `isel/address_uses.py`).
//!
//! Only address-only pointer arguments whose incoming addresses have one common base and
//! constant displacements qualify. The common base must dominate the join, and a second address
//! register is reserved for the merged offset.
use super::generic_rewrite::{Cx, GenericExtra, value_block};
use super::masked_memory::{MaskedKind, masked_kind};
use super::rewrite::builder::Const;
use super::rewrite::{RewriteContext, matchers};
use crate::graph::dominance::compute_dominator_tree;
use crate::hash::HashSet;
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::mir::generic::Plain;
use crate::mir::{GenericOp, LlvmType, Type};
use num_bigint::BigInt;

/// The operand number of the address that an intrinsic call accesses in its address mode, as a
/// load does: a masked load or store, or a prefetch.
fn call_address_operand(
    cx: &RewriteContext<'_, GenericExtra>,
    operation: OperationId,
) -> Option<usize> {
    match masked_kind(cx, operation) {
        Some(MaskedKind::Load) => return Some(0),
        Some(MaskedKind::Store) => return Some(1),
        _ => {}
    }
    cx.callee_name(operation)
        .as_deref()
        .and_then(addressing_argument)
}

/// Whether a pointer and its constant-offset descendants only address memory. A derived pointer
/// such as p + 32 needs no register either when its only uses are addresses. The walk is bounded
/// because a shared address graph can otherwise be visited for every memory access.
pub fn only_addressed(cx: &RewriteContext<'_, GenericExtra>, value: ValueId) -> bool {
    let mut pending = vec![value];
    let mut visited: HashSet<ValueId> = HashSet::default();
    while let Some(pointer) = pending.pop() {
        if visited.contains(&pointer) {
            continue;
        }
        if visited.len() >= 64 {
            return false;
        }
        visited.insert(pointer);
        for &use_ in cx.context.value(pointer).uses() {
            let OperandOwner::Operation(user) = cx.context.operand(use_).owner else {
                return false;
            };
            let number = cx
                .context
                .operation(user)
                .operands()
                .iter()
                .position(|&o| o == use_)
                .expect("an operand");
            let opcode = GenericOp::from_id(cx.context.opcode(user));
            if (opcode == Some(GenericOp::Load) && number == 0)
                || (opcode == Some(GenericOp::Store) && number == 1)
                || call_address_operand(cx, user) == Some(number)
            {
                continue;
            }
            if opcode == Some(GenericOp::PtrAdd)
                && number == 0
                && matchers::int_constant(
                    cx.context,
                    matchers::operand_value(cx.context, cx.context.operation(user).operands()[1]),
                )
                .is_some()
            {
                pending.push(matchers::result_value(cx.context, user));
                continue;
            }
            return false;
        }
    }
    true
}

fn base_offset(
    cx: &RewriteContext<'_, GenericExtra>,
    mut value: ValueId,
) -> Option<(ValueId, i64)> {
    let mut offset = 0i64;
    for _ in 0..32 {
        let producer = matchers::defining_op(cx.context, value);
        let Some(operation) = producer.filter(|&p| cx.context.opcode(p) == GenericOp::PtrAdd.id())
        else {
            return (-(1i64 << 31)..(1i64 << 31))
                .contains(&offset)
                .then_some((value, offset));
        };
        let index =
            matchers::operand_value(cx.context, cx.context.operation(operation).operands()[1]);
        let increment = matchers::int_constant(cx.context, index)?;
        if cx.value_type(index) != LlvmType::Integer(64) {
            return None;
        }
        offset += i64::try_from(increment).ok()?;
        value = matchers::operand_value(cx.context, cx.context.operation(operation).operands()[0]);
    }
    None
}

/// Merge offsets instead of several live pointers to one object's fields.
pub fn factor_address_arguments(cx: Cx<'_, '_>) -> bool {
    if cx.layout.pointer_size_bits(0).ok() != Some(64)
        || cx.layout.index_size_bits(0).ok() != Some(64)
    {
        return false;
    }
    let blocks = cx.blocks();
    let Some(&entry) = blocks.first() else {
        return false;
    };
    let tree = {
        let context = &*cx.context;
        let predecessors = |block: BlockId| -> Vec<BlockId> {
            context
                .block(block)
                .incoming()
                .iter()
                .map(|&e| context.edge(e).source)
                .collect()
        };
        let successors = |block: BlockId| -> Vec<BlockId> {
            context
                .block(block)
                .outgoing()
                .iter()
                .map(|&e| context.edge(e).dest)
                .collect()
        };
        compute_dominator_tree(entry, predecessors, successors)
    };
    let integer = LlvmType::Integer(64);
    let mut changed = false;
    for block in blocks {
        let edges = cx.context.block(block).incoming().to_vec();
        if edges.len() < 2
            || cx.context.block(block).operations().is_empty()
            || !tree.is_reachable(block)
        {
            continue;
        }
        for argument in cx.context.block(block).arguments().to_vec() {
            if !matches!(cx.context.value(argument).ty, Type::Llvm(_)) {
                continue;
            }
            let ty = cx.value_type(argument);
            if ty != (LlvmType::Pointer { address_space: 0 })
                || cx.context.value(argument).uses().is_empty()
                || !only_addressed(cx, argument)
            {
                continue;
            }
            let number = cx.context.value(argument).number();
            let incoming: Vec<Option<(ValueId, i64)>> = edges
                .iter()
                .map(|&e| {
                    base_offset(
                        cx,
                        matchers::operand_value(cx.context, cx.context.edge(e).operands()[number]),
                    )
                })
                .collect();
            let Some(Some((base, _))) = incoming.first().copied() else {
                continue;
            };
            if incoming
                .iter()
                .any(|item| item.is_none_or(|(b, _)| b != base))
            {
                continue;
            }
            let offsets: Vec<i64> = incoming.iter().flatten().map(|&(_, o)| o).collect();
            if offsets.iter().collect::<HashSet<_>>().len() < 2 {
                continue;
            }
            let defining = value_block(cx, base);
            if !tree.is_reachable(defining) || !tree.dominates(defining, block) {
                continue;
            }
            if defining == block && !matches!(cx.context.value(base).owner, ValueProducer::Block(_))
            {
                continue;
            }
            let uses = cx.context.value(argument).uses().to_vec();
            let anchor = cx.context.block(block).operations()[0];
            let pointer = cx.build_value(
                cx.block_of(anchor),
                GenericOp::PtrAdd,
                &ty,
                &[base, argument],
                Plain,
            );
            // The uses from before the sum was built: not the sum's own.
            for use_ in uses {
                cx.context.set_operand(use_, Some(pointer));
            }
            cx.context
                .set_value_type(argument, Type::Llvm(integer.mir_text()));
            for (&edge, &offset) in edges.iter().zip(&offsets) {
                let _source = cx.context.edge(edge).source;
                let constant = crate::isel::generic_build::build_constant(
                    cx.context,
                    cx.function,
                    &Const::Int(integer.clone(), BigInt::from(offset)),
                );
                let slot = cx.context.edge(edge).operands()[number];
                cx.context.set_operand(slot, Some(constant));
            }
            changed = true;
        }
    }
    changed
}

/// The number of the argument that the instruction of an intrinsic takes as its memory operand:
/// the prefetch, and the cache-line, MXCSR and system operations of x86
/// (`x86/select/cache_state.rs`, `x86/select/system.rs`).
pub(crate) fn addressing_argument(name: &str) -> Option<usize> {
    match name {
        "llvm.prefetch.p0"
        | "llvm.x86.sse2.clflush"
        | "llvm.x86.clflushopt"
        | "llvm.x86.clwb"
        | "llvm.x86.cldemote"
        | "llvm.x86.prefetchrs"
        | "llvm.x86.sse.ldmxcsr"
        | "llvm.x86.sse.stmxcsr"
        | "llvm.x86.fxsave"
        | "llvm.x86.fxsave64"
        | "llvm.x86.fxrstor"
        | "llvm.x86.fxrstor64"
        | "llvm.x86.xsave"
        | "llvm.x86.xsave64"
        | "llvm.x86.xsavec"
        | "llvm.x86.xsavec64"
        | "llvm.x86.xsaveopt"
        | "llvm.x86.xsaveopt64"
        | "llvm.x86.xsaves"
        | "llvm.x86.xsaves64"
        | "llvm.x86.xrstor"
        | "llvm.x86.xrstor64"
        | "llvm.x86.xrstors"
        | "llvm.x86.xrstors64"
        | "llvm.x86.rstorssp"
        | "llvm.x86.clrssbsy"
        | "llvm.x86.directstore32"
        | "llvm.x86.directstore64"
        | "llvm.x86.movrsqi"
        | "llvm.x86.movrshi"
        | "llvm.x86.movrssi"
        | "llvm.x86.movrsdi"
        | "llvm.x86.aadd32"
        | "llvm.x86.aadd64"
        | "llvm.x86.aand32"
        | "llvm.x86.aand64"
        | "llvm.x86.aor32"
        | "llvm.x86.aor64"
        | "llvm.x86.axor32"
        | "llvm.x86.axor64"
        | "llvm.x86.cmpccxadd32"
        | "llvm.x86.cmpccxadd64" => Some(0),
        "llvm.x86.invpcid" | "llvm.x86.wrssd" | "llvm.x86.wrssq" | "llvm.x86.wrussd"
        | "llvm.x86.wrussq" | "llvm.x86.movdir64b" | "llvm.x86.enqcmd" | "llvm.x86.enqcmds" => {
            Some(1)
        }
        _ => None,
    }
}
