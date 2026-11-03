//! `widen_setcc` (Python `x86/setcc.py`): after scheduling and before allocation, let each SETCC
//! whose byte is only zero-extended write a register zeroed for it instead, as LLVM's
//! X86FixupSetCC does before allocation: the `xor` goes right in front of the comparison, where
//! EFLAGS is dead since flag lifetimes do not overlap, and allocation picks a register that is
//! free across the comparison. Placement and CSE have run, so no zero is shared or hoisted,
//! which would cost a copy for the tie.

use crate::ir::{OperandOwner, OperationId};
use crate::mir::{Context, MIFunction, OperationProperties, Type};
use crate::x86::access::{block_of, operand_value, owner_of};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::extension::{opcode_of, property};
use crate::x86::instructions::*;
use crate::x86::operands::PropValue;
use crate::x86::registers::R_EFLAGS;

fn constraint_of(cx: &Context, operation: OperationId, number: usize) -> Option<Type> {
    cx.operation(operation).properties::<OperationProperties>()?.operand_constraints.get(number)?.clone()
}

/// Whether an operand is a flags value: the producer must not read the flags the zeroing
/// clobbers.
fn reads_flags(cx: &Context, operation: OperationId, number: usize) -> bool {
    matches!(constraint_of(cx, operation, number), Some(Type::Register(fixed)) if fixed.register == R_EFLAGS)
}

/// Whether an operation reads or writes a fixed register besides flags, as `mul` and `div` do.
fn fixed_registers(cx: &Context, operation: OperationId) -> bool {
    let operands = cx.operation(operation).operands().len();
    (0..operands).any(|n| matches!(constraint_of(cx, operation, n), Some(Type::Register(f)) if f.register != R_EFLAGS))
        || cx
            .operation(operation)
            .results()
            .iter()
            .any(|&r| matches!(&cx.value(r).ty, Type::Register(f) if f.register != R_EFLAGS))
}

/// Whether a use wants its value in a fixed register: an operand so constrained, or an edge to
/// such a block argument (a return value).
fn fixed_use(cx: &Context, use_: crate::ir::OperandId) -> bool {
    let operand = cx.operand(use_);
    match operand.owner {
        OperandOwner::Operation(owner) => matches!(constraint_of(cx, owner, operand.number), Some(Type::Register(_))),
        OperandOwner::Edge(edge) => {
            let argument = cx.block(cx.edge(edge).dest).arguments()[operand.number];
            matches!(cx.value(argument).ty, Type::Register(_))
        }
    }
}

/// Let each SETCC whose byte is only zero-extended write a register zeroed for it.
pub fn widen_setcc(cx: &mut Context, function: &MIFunction) -> bool {
    let mut changed = false;
    for block in function.blocks(cx).to_vec() {
        for extension in cx.block(block).operations().to_vec() {
            if !cx.operation_exists(extension) || opcode_of(cx, extension) != Some(MOVZX32rr8) {
                continue;
            }
            let byte = operand_value(cx, extension, 0);
            let Some(setcc) = owner_of(cx, byte) else { continue };
            if opcode_of(cx, setcc) != Some(SETCCr) || cx.operation(setcc).block != Some(block) || cx.value(byte).uses().len() != 1 {
                continue;
            }
            let flags = operand_value(cx, setcc, 0);
            let Some(producer) = owner_of(cx, flags) else { continue };
            let result = cx.operation(extension).results()[0];
            // A register fixed at the comparison or for the result, such as the return value's,
            // often is the one the comparison reads: the zero would go elsewhere and cost a copy.
            // So does a result that leaves the block, which allocation tends to assign for its
            // users there rather than for the zero. The late fixup takes these where a register
            // turns out free.
            if cx.operation(producer).block != Some(block)
                || (0..cx.operation(producer).operands().len()).any(|n| reads_flags(cx, producer, n))
                || fixed_registers(cx, producer)
                || cx.value(result).uses().iter().any(|&u| fixed_use(cx, u))
                || cx.value(result).uses().iter().any(|&u| match cx.operand(u).owner {
                    OperandOwner::Operation(owner) => cx.operation(owner).block != Some(block),
                    OperandOwner::Edge(_) => true,
                })
            {
                continue;
            }
            let Some(PropValue::Cond(condition)) = property(cx, setcc, "cond").cloned() else { continue };
            let zero = MachineBuilder::new(MOV32r0, block_of(cx, producer))
                .before(producer)
                .build(cx)
                .expect("a zero");
            let wide = MachineBuilder::new(SETCC32r, block)
                .before(setcc)
                .reg("zero", Input::Now(zero.result("dst")))
                .reg("eflags", Input::Now(flags))
                .cond("cond", condition)
                .build(cx)
                .expect("a wide setcc");
            cx.replace_uses_with(result, Some(wide.result("dst")));
            cx.invalidate_operation(extension);
            cx.invalidate_operation(setcc);
            changed = true;
        }
    }
    changed
}
