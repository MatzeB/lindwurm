//! `widen_setcc` (Python `x86/setcc.py`): after scheduling and before allocation, let each SETCC
//! whose byte is only zero-extended write a register zeroed for it instead, as LLVM's
//! X86FixupSetCC does before allocation: the `xor` goes right in front of the comparison, where
//! EFLAGS is dead since flag lifetimes do not overlap, and allocation picks a register that is
//! free across the comparison. Placement and CSE have run, so no zero is shared or hoisted,
//! which would cost a copy for the tie.
//!
//! The extension is in the SETCC's block or in a block whose only predecessor that is.

use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::mir::{Context, MIFunction, OperationProperties, Type};
use crate::x86::access::value_of_operand;
use crate::x86::access::{block_of, operand_value, owner_of};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::extension_analysis::{opcode_of, property};
use crate::x86::instructions::*;
use crate::x86::operands::PropValue;
use crate::x86::post_regalloc_liveness::RegisterLivenessQuery;
use crate::x86::regalloc::alloc::assigned_register;
use crate::x86::regalloc::support::operand_constraints;
use crate::x86::registers::*;
use crate::x86::schedule::normal::clobbered_register_units;

fn constraint_of(cx: &Context, operation: OperationId, number: usize) -> Option<Type> {
    cx.operation(operation)
        .properties::<OperationProperties>()?
        .operand_constraints
        .get(number)?
        .clone()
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
        OperandOwner::Operation(owner) => matches!(
            constraint_of(cx, owner, operand.number),
            Some(Type::Register(_))
        ),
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
            let Some(setcc) = owner_of(cx, byte) else {
                continue;
            };
            if opcode_of(cx, setcc) != Some(SETCCr)
                || cx.operation(setcc).block != Some(block)
                || cx.value(byte).uses().len() != 1
            {
                continue;
            }
            let flags = operand_value(cx, setcc, 0);
            let Some(producer) = owner_of(cx, flags) else {
                continue;
            };
            let result = cx.operation(extension).results()[0];
            // A register fixed at the comparison or for the result, such as the return value's,
            // often is the one the comparison reads: the zero would go elsewhere and cost a copy.
            // So does a result that leaves the block, which allocation tends to assign for its
            // users there rather than for the zero. The late fixup takes these where a register
            // turns out free.
            if cx.operation(producer).block != Some(block)
                || (0..cx.operation(producer).operands().len())
                    .any(|n| reads_flags(cx, producer, n))
                || fixed_registers(cx, producer)
                || cx.value(result).uses().iter().any(|&u| fixed_use(cx, u))
                || cx
                    .value(result)
                    .uses()
                    .iter()
                    .any(|&u| match cx.operand(u).owner {
                        OperandOwner::Operation(owner) => cx.operation(owner).block != Some(block),
                        OperandOwner::Edge(_) => true,
                    })
            {
                continue;
            }
            let Some(PropValue::Cond(condition)) = property(cx, setcc, "cond").cloned() else {
                continue;
            };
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

// ---------------------------------------------------------------------------------------------
// `fixup_setcc`: the late half of the widening.

fn touches(cx: &Context, operation: OperationId, ignored: ValueId) -> RegisterUnits {
    let mut units = clobbered_register_units(cx, operation);
    let values = cx.operation(operation).results().iter().copied().chain(
        cx.operation(operation)
            .operands()
            .iter()
            .map(|&o| value_of_operand(cx, o)),
    );
    for value in values {
        if value == ignored {
            continue;
        }
        if let Some(register) = assigned_register(cx, value) {
            units.insert(&register.units());
        }
    }
    units
}

/// Whether operand `number` of `operation` is tied to a result.
fn operand_is_tied(cx: &Context, operation: OperationId, number: usize) -> bool {
    let Some(opcode) = opcode_of(cx, operation) else {
        return false;
    };
    if let Some(PropValue::Asm(asm)) = property(cx, operation, "asm") {
        return asm
            .ties
            .iter()
            .any(|&(operand, _)| operand as usize == number);
    }
    opcode.info().operands().iter().any(|spec| {
        matches!(spec, crate::x86::instructions::OperandSpec::WriteRegister { tied_to: Some(t), .. } if usize::from(*t) == number)
    })
}

fn rename_candidates(cx: &Context, value: ValueId, mut candidates: Vec<Register>) -> Vec<Register> {
    let owner = owner_of(cx, value).expect("an operation result");
    let block = cx.operation(owner).block;
    for &use_ in cx.value(value).uses() {
        let operand = cx.operand(use_);
        let OperandOwner::Operation(user) = operand.owner else {
            return Vec::new();
        };
        if cx.operation(user).block != block {
            return Vec::new();
        }
        if opcode_of(cx, user) == Some(MOV64rr)
            && assigned_register(cx, cx.operation(user).results()[0])
                == assigned_register(cx, value)
        {
            // Late combining will remove this identity copy. Renaming its source would instead
            // retain a real move and cancel the saving.
            return Vec::new();
        }
        match operand_constraints(cx, user)[operand.number].clone() {
            Some(Type::Register(fixed)) => candidates.retain(|&r| r == fixed.register),
            Some(Type::Class(class)) => {
                if operand_is_tied(cx, user, operand.number) {
                    return Vec::new();
                }
                candidates.retain(|&r| class.class.contains(r));
            }
            _ => return Vec::new(),
        }
    }
    candidates
}

fn fixup(cx: &mut Context, extension: OperationId, liveness: &mut RegisterLivenessQuery) -> bool {
    let byte = operand_value(cx, extension, 0);
    let Some(setcc) = owner_of(cx, byte) else {
        return false;
    };
    if opcode_of(cx, setcc) != Some(SETCCr) {
        return false;
    }
    let block = block_of(cx, setcc);
    if cx.value(byte).uses().len() != 1 {
        return false;
    }
    let flags = operand_value(cx, setcc, 0);
    let Some(producer) = owner_of(cx, flags) else {
        return false;
    };
    if cx.operation(producer).block != Some(block) {
        return false;
    }
    if cx
        .operation(producer)
        .operands()
        .iter()
        .any(|&o| assigned_register(cx, value_of_operand(cx, o)) == Some(R_EFLAGS))
    {
        return false;
    }
    let result = cx.operation(extension).results()[0];
    let destination = assigned_register(cx, result).expect("an assigned register");
    if block_of(cx, extension) != block {
        return fixup_across(cx, extension, setcc, producer, destination);
    }
    let operations = cx.block(block).operations().to_vec();
    let at = |operation: OperationId| operations.iter().position(|&o| o == operation).unwrap();
    let (start, mut end) = (at(producer), at(extension));
    let mut touched = RegisterUnits::EMPTY;
    for &operation in &operations[start..end] {
        if operation != setcc {
            touched.insert(&touches(cx, operation, result));
        }
    }
    // Keeping the allocated destination preserves even cross-block uses. Its earlier contents
    // must be dead throughout the newly extended lifetime.
    let mut register = if !touched.intersects(&destination.units()) {
        Some(destination)
    } else {
        None
    };
    if register.is_none() {
        let reserved = crate::x86::regalloc::prelude::reserved();
        let candidates = rename_candidates(
            cx,
            result,
            CLS_GR64
                .members()
                .filter(|r| !reserved.contains(r) && *r != R_RBP)
                .collect(),
        );
        if candidates.is_empty() || cx.value(result).uses().is_empty() {
            return false;
        }
        end = cx
            .value(result)
            .uses()
            .iter()
            .filter_map(|&u| match cx.operand(u).owner {
                OperandOwner::Operation(owner) => Some(at(owner)),
                OperandOwner::Edge(_) => None,
            })
            .max()
            .expect("a use");
        liveness.reset_cursor();
        touched.insert(&liveness.live_after(cx, operations[end]));
        for &operation in &operations[start..=end] {
            if operation != setcc && operation != extension {
                touched.insert(&touches(cx, operation, result));
            }
        }
        register = candidates
            .into_iter()
            .find(|r| !r.units().intersects(&touched));
    }
    let Some(register) = register else {
        return false;
    };
    widen(cx, extension, setcc, producer, register)
}

/// Widen a SETCC whose one zero extension lies in the block after it.
///
/// Placement sinks the extension of a condition that only the back edge needs into that edge's
/// block, as in a loop stepping a pointer by a comparison. The SETCC alone would then write the
/// low byte of a register whose previous value, often the loop's last result, it waits for. Like
/// LLVM's X86FixupSetCC, which finds the extension through the use list, the zero goes in front
/// of the flags definition, into the register the extension already has. The extension's block
/// must have the SETCC's as its only predecessor, so that the register's other parts stay
/// untouched on the way exactly when nothing in the two block ends touches them.
fn fixup_across(
    cx: &mut Context,
    extension: OperationId,
    setcc: OperationId,
    producer: OperationId,
    register: Register,
) -> bool {
    let block = block_of(cx, setcc);
    let successor = block_of(cx, extension);
    let incoming = cx.block(successor).incoming();
    if incoming.len() != 1 || cx.edge(incoming[0]).source != block {
        return false;
    }
    let constraint = operand_constraints(cx, extension)[0].clone();
    if assigned_register(cx, cx.operation(setcc).results()[0]) != Some(register)
        || !matches!(&constraint, Some(Type::Class(class)) if class.subregister == Some(sub_8bit))
    {
        // The extension reads the low byte of its own register.
        return false;
    }
    let result = cx.operation(extension).results()[0];
    let operations = cx.block(block).operations().to_vec();
    let start = operations.iter().position(|&o| o == producer).unwrap();
    let mut touched = RegisterUnits::EMPTY;
    for &operation in &operations[start..] {
        if operation != setcc {
            touched.insert(&touches(cx, operation, result));
        }
    }
    for &argument in cx.block(successor).arguments() {
        if let Some(argument_register) = assigned_register(cx, argument) {
            touched.insert(&argument_register.units());
        }
    }
    for &operation in cx.block(successor).operations() {
        if operation == extension {
            break;
        }
        touched.insert(&touches(cx, operation, result));
    }
    if touched.intersects(&register.units()) {
        return false;
    }
    widen(cx, extension, setcc, producer, register)
}

/// Replace SETCC and its extension by a zero in front of `producer` and a tied SETCC32r writing
/// `register`.
fn widen(
    cx: &mut Context,
    extension: OperationId,
    setcc: OperationId,
    producer: OperationId,
    register: Register,
) -> bool {
    let block = block_of(cx, setcc);
    let flags = operand_value(cx, setcc, 0);
    let result = cx.operation(extension).results()[0];
    let zero = MachineBuilder::new(MOV32r0, block)
        .before(producer)
        .build(cx)
        .expect("a zero");
    let zero_result = zero.result("dst");
    let Type::Class(class) = cx.value(zero_result).ty.clone() else {
        panic!("a class result")
    };
    cx.set_value_type(
        zero_result,
        Type::Class(crate::mir::ClassConstraint {
            assigned: Some(register),
            ..class
        }),
    );
    let Some(PropValue::Cond(condition)) = property(cx, setcc, "cond").cloned() else {
        return false;
    };
    let wide = MachineBuilder::new(SETCC32r, block)
        .before(setcc)
        .reg("zero", Input::Now(zero_result))
        .reg("eflags", Input::Now(flags))
        .cond("cond", condition)
        .build(cx)
        .expect("a wide setcc");
    let wide_result = wide.result("dst");
    let Type::Class(class) = cx.value(wide_result).ty.clone() else {
        panic!("a class result")
    };
    cx.set_value_type(
        wide_result,
        Type::Class(crate::mir::ClassConstraint {
            assigned: Some(register),
            ..class
        }),
    );
    cx.replace_uses_with(result, Some(wide_result));
    cx.invalidate_operation(extension);
    cx.invalidate_operation(setcc);
    true
}

/// Remove byte zero extensions when a local, flags-safe zero fits.
pub fn fixup_setcc(cx: &mut Context, function: &MIFunction) {
    let mut liveness = RegisterLivenessQuery::new(CLS_GR64.members());
    for block in function.blocks(cx).to_vec() {
        for operation in cx.block(block).operations().to_vec().into_iter().rev() {
            if cx.operation_exists(operation) && opcode_of(cx, operation) == Some(MOVZX32rr8) {
                fixup(cx, operation, &mut liveness);
            }
        }
    }
}
