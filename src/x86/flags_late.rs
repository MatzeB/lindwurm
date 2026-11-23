//! The parts of Python's `x86/flags.py` that late combining uses: removing late register
//! comparisons whose exact flags still dominate.
use crate::ir::{BlockId, OperationId, ValueId};
use crate::mir::{Context, MIFunction};
use crate::x86::access::value_of_operand;
use crate::x86::extension::{opcode_of, property};
use crate::x86::instructions::*;
use crate::x86::regalloc::alloc::assigned_register;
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
/// including edge arguments and inline-assembly clobbers, ends the search.
fn surviving_comparison(cx: &Context, operation: OperationId, entry: BlockId) -> Option<ValueId> {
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
pub fn reuse_surviving_comparisons(cx: &mut Context, function: &MIFunction) {
    let entry = function.entry(cx).expect("an entry block");
    for block in function.blocks(cx).to_vec() {
        for operation in cx.block(block).operations().to_vec().into_iter().rev() {
            if !opcode_of(cx, operation).is_some_and(|o| REPEATABLE_COMPARISONS.contains(&o)) {
                continue;
            }
            if let Some(flags) = surviving_comparison(cx, operation, entry) {
                let result = cx.operation(operation).results()[0];
                cx.replace_uses_with(result, Some(flags));
                cx.invalidate_operation(operation);
            }
        }
    }
}
