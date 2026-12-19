//! Narrow a load through block arguments, selects and freezes before scalar legalization.
//! Only the load changes. Other inputs of a merge keep their original bits.
use super::generic_analysis::demanded_bits::{POISON_FLAGS, drop_poison_flags, value_bits};
use super::generic_analysis::known_bits::value_known_bits_without;
use super::generic_build::build_values;
use super::generic_rewrite::Cx;
use super::rewrite::matchers;
use crate::hash::{HashMap, HashSet};
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::mir::generic::{Cast, GenericProps, Load};
use crate::mir::{Context, GenericOp, LlvmType, MIFunction, Type};

const MAX_USES: usize = 64;

/// Return the calls only if every reader of the comparison is an assume.
fn assumptions(ctx: &Context, comparison: OperationId) -> Option<Vec<OperationId>> {
    let result = matchers::result_value(ctx, comparison);
    ctx.value(result)
        .uses()
        .iter()
        .map(|&u| {
            let OperandOwner::Operation(call) = ctx.operand(u).owner else {
                return None;
            };
            (ctx.opcode(call) == GenericOp::BuiltinCall.id()
                && ctx.operation(call).results().is_empty()
                && matchers::data_inputs(ctx, call).len() == 1
                && matchers::builtin_record(ctx, call)?.callee_name == "llvm.assume")
                .then_some(call)
        })
        .collect()
}

/// Revisit a value only when a path carries more bits to it. Collect the edits
/// required to make the change safe, leaving the IR untouched if the walk fails.
fn merged_low_bits(
    ctx: &Context,
    function: &MIFunction,
    value: ValueId,
    limit: u32,
    flagged: &mut Vec<OperationId>,
    calls: &mut Vec<OperationId>,
) -> Option<u32> {
    let exit = function.exit(ctx);
    let mut followed = HashMap::default();
    let mut pending = vec![(value, value_bits(ctx, value))];
    let mut demanded = 0;
    let mut seen = 0;
    while let Some((source, bits)) = pending.pop() {
        if followed.get(&source).copied().unwrap_or(0) >= bits {
            continue;
        }
        followed.insert(source, bits);
        for &u in ctx.value(source).uses() {
            seen += 1;
            if seen > MAX_USES {
                return None;
            }
            let operand = ctx.operand(u);
            let user = match operand.owner {
                OperandOwner::Edge(edge) => {
                    let dest = ctx.edge(edge).dest;
                    if Some(dest) != exit {
                        pending.push((ctx.block(dest).arguments()[operand.number()], bits));
                    } else if bits > limit {
                        return None;
                    } else {
                        demanded = demanded.max(bits)
                    }
                    continue;
                }
                OperandOwner::Operation(op) => op,
            };
            let result = || matchers::result_value(ctx, user);
            let read = match GenericOp::from_id(ctx.opcode(user)) {
                Some(GenericOp::Freeze | GenericOp::Zext) => {
                    pending.push((result(), bits));
                    continue;
                }
                Some(GenericOp::Select) if operand.number() != 0 => {
                    pending.push((result(), bits));
                    continue;
                }
                Some(GenericOp::Trunc) => {
                    if matches!(matchers::generic(ctx,user),GenericProps::Cast(c) if c.flags.0 & POISON_FLAGS != 0)
                    {
                        flagged.push(user)
                    }
                    bits.min(value_bits(ctx, result()))
                }
                Some(GenericOp::And) => {
                    let other = matchers::operand_value(
                        ctx,
                        ctx.operation(user).operands()[1 - operand.number()],
                    );
                    value_known_bits_without(ctx, Some(function), other, value)
                        .map_or(bits, |known| bits.min(known.count_max_active_bits()))
                }
                Some(GenericOp::Icmp) if bits > limit => {
                    let uses = assumptions(ctx, user)?;
                    if uses.is_empty() {
                        return None;
                    }
                    calls.extend(uses);
                    continue;
                }
                _ if bits > limit => return None,
                _ => {
                    demanded = demanded.max(bits);
                    continue;
                }
            };
            if read <= 8 {
                demanded = demanded.max(read)
            } else {
                pending.push((result(), read))
            }
        }
    }
    Some(demanded)
}

/// Keep the state position of the load and restore its original type with zext.
pub(super) fn load_low_bits(cx: Cx<'_, '_>, operation: OperationId, bits: u32) {
    let GenericProps::Load(record) = matchers::generic(cx.context, operation) else {
        unreachable!()
    };
    let align = record.align;
    let loaded = cx.result(operation);
    let operands = cx.context.operation(operation).operands();
    let inputs: Vec<_> = operands
        .iter()
        .map(|&o| matchers::operand_value(cx.context, o))
        .collect();
    let narrow_type = LlvmType::Integer(bits);
    let block = cx.block_of(operation);
    let [value, new_state] = build_values(
        cx.context,
        block,
        GenericOp::Load,
        [Type::Llvm(narrow_type.mir_text()), Type::State],
        &inputs,
        Load {
            align,
            ..Load::new()
        },
    )[..] else {
        unreachable!("a load's value and state")
    };
    let extended = cx.build_value(
        cx.block_of(operation),
        GenericOp::Zext,
        cx.value_type(loaded),
        &[value],
        Cast::new(),
    );
    let old_state = cx.context.operation(operation).results()[1];
    cx.context.replace_uses_with(loaded, Some(extended));
    cx.context.replace_uses_with(old_state, Some(new_state));
    cx.context.invalidate_operation(operation);
}

/// A same-block variable AND can already read the operand from memory.
fn folds_into_and(ctx: &Context, load: OperationId) -> bool {
    let [u] = ctx.value(matchers::result_value(ctx, load)).uses() else {
        return false;
    };
    let operand = ctx.operand(*u);
    let OperandOwner::Operation(user) = operand.owner else {
        return false;
    };
    ctx.opcode(user) == GenericOp::And.id()
        && ctx.operation(user).block == ctx.operation(load).block
        && matchers::int_constant(
            ctx,
            matchers::operand_value(ctx, ctx.operation(user).operands()[1 - operand.number()]),
        )
        .is_none()
}

/// Preserve the common width so CSE can merge identical loads.
fn has_equal_load(ctx: &Context, load: OperationId) -> bool {
    let inputs = |op| {
        ctx.operation(op)
            .operands()
            .iter()
            .map(|&o| matchers::operand_value(ctx, o))
    };
    let address = inputs(load).next().unwrap();
    ctx.value(address).uses().iter().any(|&u| {
        let OperandOwner::Operation(other) = ctx.operand(u).owner else {
            return false;
        };
        other != load
            && ctx.opcode(other) == GenericOp::Load.id()
            && ctx.value(matchers::result_value(ctx, other)).ty
                == ctx.value(matchers::result_value(ctx, load)).ty
            && inputs(other).eq(inputs(load))
    })
}

pub(super) fn narrow_merged_load(cx: Cx<'_, '_>, load: OperationId) -> bool {
    let GenericProps::Load(p) = matchers::generic(cx.context, load) else {
        return false;
    };
    if p.volatile || p.ordering.is_some() || p.memory_bits.is_some() || p.extension.is_some() {
        return false;
    }
    let loaded = cx.result(load);
    let LlvmType::Integer(width @ (16 | 32 | 64)) = cx.value_type(loaded) else {
        return false;
    };
    if cx.context.value(loaded).uses().is_empty()
        || folds_into_and(cx.context, load)
        || has_equal_load(cx.context, load)
    {
        return false;
    }
    let mut flagged = Vec::new();
    let mut calls = Vec::new();
    let Some(demanded @ 1..) = merged_low_bits(
        cx.context,
        cx.function,
        loaded,
        width / 2,
        &mut flagged,
        &mut calls,
    ) else {
        return false;
    };
    drop_poison_flags(cx.context, &flagged);
    let mut removed = HashSet::default();
    for call in calls {
        if !removed.insert(call) {
            continue;
        }
        let condition = matchers::data_inputs(cx.context, call)[0];
        cx.context.invalidate_operation(call);
        if cx.context.value(condition).uses().is_empty() {
            let comparison = matchers::defining_op(cx.context, condition).unwrap();
            cx.context.invalidate_operation(comparison);
        }
    }
    load_low_bits(cx, load, demanded.max(8).next_power_of_two());
    true
}
