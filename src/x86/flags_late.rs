//! The parts of Python's `x86/flags.py` that late combining uses: removing late register
//! comparisons whose exact flags still dominate.
use crate::ir::{BlockId, OperationId, ValueId};
use crate::mir::{Context, MIFunction};
use crate::x86::access::value_of_operand;
use crate::x86::extension_analysis::{opcode_of, property};
use crate::x86::instructions::*;
use crate::x86::regalloc::support::assigned_register;
use crate::x86::regalloc::support::operand_constraints;
use crate::x86::registers::R_EFLAGS;
use crate::x86::schedule::normal::clobbered_register_units;

/// `COMPARISON_OF_SUBTRACTION.values()` and the byte and word comparisons and tests.
const REPEATABLE_COMPARISONS: [Opcode; 16] = [
    CMP32rr, CMP32ri, CMP64rr, CMP64ri32, CMP8rr, CMP8ri, CMP16rr, CMP16ri, TEST8rr, TEST16rr,
    TEST32rr, TEST64rr, TEST8ri, TEST16ri, TEST32ri, TEST64ri32,
];

/// Find identical flags along a bounded, unique-predecessor path.
///
/// The same SSA inputs and operand views must feed both comparisons. Do not infer equality from
/// assigned registers, traverse joins or repeat memory accesses. Every intervening EFLAGS write,
/// including edge arguments and inline-assembly clobbers, ends the search. With `captured`, the
/// flags a SETcc kept that `operation` sets again (`restored_flags`), those flags are found where
/// their producer is reached first.
fn surviving_comparison(
    cx: &Context,
    operation: OperationId,
    entry: BlockId,
    captured: Option<ValueId>,
) -> Option<ValueId> {
    let mut block = cx.operation(operation).block.expect("a placed operation");
    let mut end = cx
        .block(block)
        .operations()
        .iter()
        .position(|&o| o == operation)
        .unwrap();
    let mut seen: Vec<BlockId> = Vec::new();
    let mut budget: usize = 64;
    let opcode = opcode_of(cx, operation);
    while !seen.contains(&block) && budget > 0 {
        seen.push(block);
        let operations = cx.block(block).operations();
        for &previous in operations[end.saturating_sub(budget)..end].iter().rev() {
            if let Some(captured) = captured
                && crate::x86::access::owner_of(cx, captured) == Some(previous)
            {
                return Some(captured);
            }
            if opcode_of(cx, previous) == opcode
                && property(cx, previous, "src2") == property(cx, operation, "src2")
                && operand_constraints(cx, previous) == operand_constraints(cx, operation)
                && cx.operation(previous).operands().len()
                    == cx.operation(operation).operands().len()
                && cx
                    .operation(previous)
                    .operands()
                    .iter()
                    .zip(cx.operation(operation).operands())
                    .all(|(&left, &right)| {
                        value_of_operand(cx, left) == value_of_operand(cx, right)
                    })
            {
                return Some(cx.operation(previous).results()[0]);
            }
            if clobbered_register_units(cx, previous).intersects(&R_EFLAGS.units())
                || cx
                    .operation(previous)
                    .results()
                    .iter()
                    .any(|&r| assigned_register(cx, r) == Some(R_EFLAGS))
            {
                return None;
            }
            budget -= 1;
            if budget == 0 {
                return None;
            }
        }
        if cx
            .block(block)
            .arguments()
            .iter()
            .any(|&a| assigned_register(cx, a) == Some(R_EFLAGS))
        {
            return None;
        }
        if block == entry || cx.block(block).incoming().len() != 1 {
            return None;
        }
        block = cx.edge(cx.block(block).incoming()[0]).source;
        end = cx.block(block).operations().len();
    }
    None
}

/// Remove late register comparisons whose exact flags still dominate.
///
/// Run after allocation and SETCC fixup, before building cached liveness: removing a definition
/// extends the surviving flags' cross-block lifetime.
///
/// A comparison that sets the flags a SETcc kept in a byte again, for the condition the SETcc
/// tested (`capture_flags`, `flag_of_setcc`), goes where the SETcc's own flags survive to it: once
/// their readers before a call have been allocated, the comparison the scheduler left for them
/// right after the SETcc.
pub fn reuse_surviving_comparisons(cx: &mut Context, function: &MIFunction) {
    let entry = function.entry(cx).expect("an entry block");
    for block in function.blocks(cx).to_vec() {
        for operation in cx.block(block).operations().to_vec().into_iter().rev() {
            if !opcode_of(cx, operation).is_some_and(|o| REPEATABLE_COMPARISONS.contains(&o)) {
                continue;
            }
            let mut flags = surviving_comparison(cx, operation, entry, None);
            if flags.is_none()
                && let Some(captured) = crate::x86::schedule::flags::restored_flags(cx, operation)
            {
                flags = surviving_comparison(cx, operation, entry, Some(captured));
            }
            if let Some(flags) = flags {
                let result = cx.operation(operation).results()[0];
                cx.replace_uses_with(result, Some(flags));
                cx.invalidate_operation(operation);
            }
        }
    }
}

/// The memory comparisons late combining shares (Python `_REPEATABLE_MEMORY_COMPARISONS`).
const REPEATABLE_MEMORY_COMPARISONS: [Opcode; 4] = [CMP8mi, CMP16mi, CMP32mi, CMP64mi32];

/// Reuse an unordered memory comparison before SETCC changes flag lifetimes (Python
/// `_surviving_memory_comparison`).
///
/// Selection folds only ordinary loads into these CMP forms. Require exactly the same input
/// state, address, immediate and operand views, and an unused second output state. Stay within one
/// block and stop at writes, side effects or EFLAGS definitions.
fn surviving_memory_comparison(cx: &Context, operation: OperationId) -> Option<ValueId> {
    use crate::ir::Trait;
    use crate::mir::OperationProperties;
    let results = cx.operation(operation).results();
    if results.len() != 2 || !cx.value(results[0]).uses().is_empty() {
        return None;
    }
    let block = cx.operation(operation).block.expect("a placed operation");
    let operations = cx.block(block).operations();
    let end = operations.iter().position(|&o| o == operation).unwrap();
    let machine = |op: OperationId| {
        cx.operation(op)
            .properties::<OperationProperties>()
            .map(|p| p.fields().to_vec())
    };
    let opcode = opcode_of(cx, operation);
    for &previous in operations[end.saturating_sub(64)..end].iter().rev() {
        if opcode_of(cx, previous) == opcode
            && machine(previous) == machine(operation)
            && operand_constraints(cx, previous) == operand_constraints(cx, operation)
            && cx.operation(previous).operands().len() == cx.operation(operation).operands().len()
            && cx
                .operation(previous)
                .operands()
                .iter()
                .zip(cx.operation(operation).operands())
                .all(|(&left, &right)| value_of_operand(cx, left) == value_of_operand(cx, right))
        {
            return Some(cx.operation(previous).results()[1]);
        }
        let info = opcode_of(cx, previous).map(|o| o.info());
        if info.is_some_and(|i| {
            i.has_trait(traits::MAY_STORE) || i.has_trait(traits::HAS_SIDE_EFFECTS)
        }) || cx.has_trait(previous, &Trait::Clobbers)
            || clobbered_register_units(cx, previous).intersects(&R_EFLAGS.units())
            || cx
                .operation(previous)
                .results()
                .iter()
                .any(|&r| assigned_register(cx, r) == Some(R_EFLAGS))
        {
            break;
        }
    }
    None
}

/// Contract duplicate memory CMPs before pre-zeroing their SETCC consumers (Python
/// `reuse_surviving_memory_comparisons`).
pub fn reuse_surviving_memory_comparisons(cx: &mut Context, function: &MIFunction) {
    for block in function.blocks(cx).to_vec() {
        for operation in cx.block(block).operations().to_vec().into_iter().rev() {
            if !cx.operation_exists(operation)
                || !opcode_of(cx, operation)
                    .is_some_and(|o| REPEATABLE_MEMORY_COMPARISONS.contains(&o))
            {
                continue;
            }
            if let Some(flags) = surviving_memory_comparison(cx, operation) {
                let result = cx.operation(operation).results()[1];
                cx.replace_uses_with(result, Some(flags));
                cx.invalidate_operation(operation);
            }
        }
    }
}
