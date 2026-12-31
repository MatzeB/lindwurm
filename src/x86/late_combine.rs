//! `x86_late_combine` (Python `x86/late_combine.py`, with `regalloc/post_regalloc_liveness.py`):
//! combine allocated x86 instructions with bounded local zero-move hoisting.
//!
//! Run after register allocation and prologue/epilogue lowering. Coalesced 32/64-bit LEAs become
//! ADD/SUB, or INC/DEC when policy permits, a scaled index alone becomes SHL, and a plain 64-bit
//! base with no displacement becomes MOV. `movl $0` becomes MOV32r0. Zero moves can move before
//! a local flags definition. Identity copies are removed, an addition of a negation becomes a
//! subtraction, as does a LEA that sums one, made in a copy, with another register, shared LEAs
//! fold into memory users, repeated constants and repeated copies of a value reuse the earlier one
//! in the same register, widened SETCCs get a pre-zeroed register, and an adjustment of RSP by one
//! slot becomes a push or pop.
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::mir::{ClassConstraint, Context, MIFunction, OperationProperties, Type, add_mi_operand};
use crate::regalloc::post_regalloc_liveness::RegisterLivenessQuery;
use crate::regalloc::support::assigned_register;
use crate::regalloc::support::{new_arbitrary, operand_constraints};
use crate::scheduler::normal::clobbered_register_units;
use crate::x86::access::{block_of, operand_value, owner_of, value_of_operand};
use crate::x86::builder::{Built, MachineBuilder};
use crate::x86::extension_analysis::{ExtensionKind, KnownExtensions};
use crate::x86::extension_analysis::{
    immediate_number, memory_property, opcode_of, property, x86_extension_rule,
};
use crate::x86::flags_late::reuse_surviving_comparisons;
use crate::x86::instructions::AddressKind;
use crate::x86::instructions::*;
use crate::x86::operands::{AddressTarget, CondCode, PropValue, Relocation};
use crate::x86::policy::X86Policy;
use crate::x86::regalloc::hooks::operand_bits;
use crate::x86::registers::*;
use crate::x86::setcc::fixup_setcc;

const SLOT_SIZE: i64 = 8;

/// The registers a pop may write: those of LLVM's findDeadCallerSavedReg() (GR64_TC) in its
/// order, then R10, which a static chain may need but liveness shows when it does.
const POP_REGISTERS: [Register; 9] = [R_RAX, R_RCX, R_RDX, R_RSI, R_RDI, R_R8, R_R9, R_R11, R_R10];

struct Replacement {
    opcode: Opcode,
    sources: Vec<ValueId>,
    immediate: Option<i128>,
}

fn units_of(cx: &Context, value: ValueId) -> RegisterUnits {
    assigned_register(cx, value).map_or(RegisterUnits::EMPTY, |r| r.units())
}

fn assign(cx: &mut Context, value: ValueId, register: Option<Register>) {
    let Type::Class(class) = cx.value(value).ty.clone() else {
        panic!("a result in a register class")
    };
    cx.set_value_type(
        value,
        Type::Class(ClassConstraint {
            assigned: register,
            ..class
        }),
    );
}

/// The units written by `operation`: its clobbers and the registers of its results.
fn written_units(cx: &Context, operation: OperationId) -> RegisterUnits {
    let mut written = clobbered_register_units(cx, operation);
    for &result in cx.operation(operation).results() {
        written.insert(&units_of(cx, result));
    }
    written
}

fn built(result: Result<Built, String>) -> Built {
    result.expect("a late combine instruction")
}

fn position(cx: &Context, operation: OperationId) -> usize {
    let block = block_of(cx, operation);
    cx.block(block)
        .operations()
        .iter()
        .position(|&o| o == operation)
        .expect("an operation in its block")
}

fn incdec(wide: bool, amount: i128) -> Opcode {
    match (wide, amount == 1) {
        (true, true) => INC64r,
        (false, true) => INC32r,
        (true, false) => DEC64r,
        (false, false) => DEC32r,
    }
}

/// The displacement of a three-input LEA with an encodable immediate and no state operands
/// (Python's `_slow_lea_offset`).
fn slow_lea_offset(cx: &Context, operation: OperationId) -> Option<i64> {
    let address = memory_property(cx, operation, "src")?;
    let constant = address.address.as_ref()?;
    if cx.operation(operation).operands().len() != 2
        || cx.operation(operation).results().len() != 1
        || address.base < 0
        || address.index < 0
        || address.base == address.index
        || address.segment.is_some()
        || constant.relocation != Relocation::Absolute
        || constant.target != AddressTarget::None
        || constant.offset == 0
        || !(-(1i64 << 31)..1i64 << 31).contains(&constant.offset)
    {
        return None;
    }
    Some(constant.offset)
}

/// Rewrite a three-input LEA whose output can reuse its assigned register (Python's
/// `_split_slow_lea`).
///
/// As in LLVM's X86FixupLEAs, avoid RBP and R13 as the base of the new two-register LEA. With a
/// scaled index, keep the displacement on the index and add the base separately if the
/// assignment permits it.
fn split_slow_lea(cx: &mut Context, operation: OperationId, amount: i64, use_inc_dec: bool) {
    let wide = opcode_of(cx, operation) == Some(LEA64r);
    let lea = if wide { LEA64r } else { LEA64_32r };
    let address = memory_property(cx, operation, "src")
        .expect("an address")
        .clone();
    let base = operand_value(cx, operation, address.base as usize);
    let mut index = operand_value(cx, operation, address.index as usize);
    let dest = assigned_register(cx, cx.operation(operation).results()[0]).expect("assigned");
    let (Some(base_reg), Some(index_reg)) =
        (assigned_register(cx, base), assigned_register(cx, index))
    else {
        return; // An uncommitted `arbitrary` has no register to choose by.
    };
    let mut scale = address.scale;
    let mut add_base = false;
    let (prefix_base, displacement, suffix);
    if scale == 0 && base_reg == index_reg {
        // x + x + amount uses a single scaled term.
        prefix_base = None;
        scale = 1;
        displacement = address.address.clone();
        suffix = None;
    } else {
        let mut chosen_base = Some(base);
        let mut chosen_displacement = None;
        if matches!(base_reg, R_RBP | R_R13) {
            if scale == 0 && !matches!(index_reg, R_RBP | R_R13) {
                chosen_base = Some(index);
                index = base;
            } else if wide && dest != base_reg {
                chosen_base = None;
                chosen_displacement = address.address.clone();
                add_base = true;
            } else {
                return;
            }
        }
        prefix_base = chosen_base;
        displacement = chosen_displacement;
        suffix = Some(if add_base {
            ADD64rr
        } else if use_inc_dec && matches!(amount, -1 | 1) {
            incdec(wide, i128::from(amount))
        } else if wide {
            ADD64ri32
        } else {
            ADD32ri
        });
    }
    let block = block_of(cx, operation);
    let prefix = built(
        MachineBuilder::new(lea, block)
            .before(operation)
            .address(
                "src",
                crate::x86::builder::Address {
                    constant: displacement,
                    base: prefix_base.map(crate::x86::builder::Input::Now),
                    index: Some(crate::x86::builder::Input::Now(index)),
                    scale,
                    segment: None,
                },
            )
            .build(cx),
    );
    let result = prefix.result("dst");
    assign(cx, result, Some(dest));
    match suffix {
        None => {
            let old = cx.operation(operation).results()[0];
            cx.replace_uses_with(old, Some(result));
            cx.invalidate_operation(operation);
        }
        Some(opcode) if add_base => {
            replace(
                cx,
                operation,
                Replacement {
                    opcode,
                    sources: vec![result, base],
                    immediate: None,
                },
            );
        }
        Some(opcode) => {
            let immediate = matches!(opcode, ADD64ri32 | ADD32ri).then_some(i128::from(amount));
            replace(
                cx,
                operation,
                Replacement {
                    opcode,
                    sources: vec![result],
                    immediate,
                },
            );
        }
    }
}

fn only_state_or_base(cx: &Context, operation: OperationId, base: usize) -> bool {
    operand_constraints(cx, operation)
        .iter()
        .enumerate()
        .all(|(index, constraint)| index == base || matches!(constraint, Some(Type::State)))
}

fn match_lea(
    cx: &Context,
    operation: OperationId,
    use_inc_dec: bool,
    flags: &mut RegisterLivenessQuery,
) -> Option<Replacement> {
    if cx.operation(operation).results().len() != 1 {
        return None;
    }
    let address = memory_property(cx, operation, "src")
        .expect("an address")
        .clone();
    let constant = address.address.as_ref();
    if let Some(constant) = constant
        && (constant.relocation != Relocation::Absolute || constant.target != AddressTarget::None)
    {
        return None;
    }
    let amount = constant.map_or(0, |c| c.offset);
    let mut indexes: Vec<i32> = Vec::new();
    if address.base >= 0 {
        indexes.push(address.base);
    }
    if address.index >= 0 {
        if address.scale == 0 {
            indexes.push(address.index);
        } else if address.scale == 1 && address.base == -1 {
            indexes.push(address.index);
            indexes.push(address.index);
        } else if address.base == -1 && amount == 0 {
            return match_scale(cx, operation, address.index, address.scale, flags);
        } else {
            return None;
        }
    }
    let operand_count = cx.operation(operation).operands().len() as i32;
    let distinct: std::collections::BTreeSet<i32> = indexes.iter().copied().collect();
    if indexes.is_empty() || distinct != (0..operand_count).collect() {
        return None;
    }
    let mut sources: Vec<ValueId> = indexes
        .iter()
        .map(|&i| operand_value(cx, operation, i as usize))
        .collect();
    let register = assigned_register(cx, cx.operation(operation).results()[0])?;
    if assigned_register(cx, sources[0]) != Some(register) {
        if sources.len() != 2 || assigned_register(cx, sources[1]) != Some(register) {
            return None;
        }
        sources.reverse();
    }
    let wide = opcode_of(cx, operation) == Some(LEA64r);
    if sources.len() == 2 {
        if amount != 0 || !flags.live_after(cx, operation).is_empty() {
            return None;
        }
        return Some(Replacement {
            opcode: if wide { ADD64rr } else { ADD32rr },
            sources,
            immediate: None,
        });
    }
    if amount == 0 || !(-(1i64 << 31)..(1i64 << 31)).contains(&amount) {
        return None;
    }
    if !flags.live_after(cx, operation).is_empty() {
        return None;
    }
    if (amount == -1 || amount == 1) && use_inc_dec {
        return Some(Replacement {
            opcode: incdec(wide, amount as i128),
            sources,
            immediate: None,
        });
    }
    if -(1i64 << 31) < amount && amount < 0 {
        return Some(Replacement {
            opcode: if wide { SUB64ri32 } else { SUB32ri },
            sources,
            immediate: Some(-amount as i128),
        });
    }
    Some(Replacement {
        opcode: if wide { ADD64ri32 } else { ADD32ri },
        sources,
        immediate: Some(amount as i128),
    })
}

/// `lea (,%r,4)` into its own index register is `shl $2, %r`.
fn match_scale(
    cx: &Context,
    operation: OperationId,
    index: i32,
    shift: u8,
    flags: &mut RegisterLivenessQuery,
) -> Option<Replacement> {
    if cx.operation(operation).operands().len() != 1 || index != 0 {
        return None;
    }
    let source = operand_value(cx, operation, 0);
    let register = assigned_register(cx, cx.operation(operation).results()[0])?;
    if assigned_register(cx, source) != Some(register) {
        return None;
    }
    if !flags.live_after(cx, operation).is_empty() {
        return None;
    }
    let wide = opcode_of(cx, operation) == Some(LEA64r);
    Some(Replacement {
        opcode: if wide { SHL64ri } else { SHL32ri },
        sources: vec![source],
        immediate: Some(shift as i128),
    })
}

/// Whether the readers of an addition's or subtraction's `flags` get the same from INC/DEC, which
/// preserve carry. ZF/SF/OF/PF agree with +/-1 arithmetic. AF can also differ for ADD -1 / SUB -1,
/// but no condition below reads it; unknown consumers (e.g. LAHF) and edge uses veto the rewrite.
fn carry_unread(cx: &Context, flags: ValueId) -> bool {
    for &use_ in cx.value(flags).uses() {
        let OperandOwner::Operation(owner) = cx.operand(use_).owner else {
            return false;
        };
        let Some(PropValue::Cond(condition)) = property(cx, owner, "cond") else {
            return false;
        };
        if [
            CondCode::BELOW,
            CondCode::ABOVE_EQUAL,
            CondCode::BELOW_EQUAL,
            CondCode::ABOVE,
        ]
        .contains(condition)
        {
            return false;
        }
    }
    true
}

/// An addition to memory or a subtraction from it, with the INC and DEC that replace it for +1
/// and -1 and the bits of its immediate.
fn memory_incdec_forms(opcode: Opcode) -> Option<(Opcode, Opcode, u32)> {
    Some(match opcode {
        ADD8mi => (INC8m, DEC8m, 8),
        ADD16mi => (INC16m, DEC16m, 16),
        ADD32mi => (INC32m, DEC32m, 32),
        ADD64mi32 => (INC64m, DEC64m, 32),
        SUB8mi => (DEC8m, INC8m, 8),
        SUB16mi => (DEC16m, INC16m, 16),
        SUB32mi => (DEC32m, INC32m, 32),
        SUB64mi32 => (DEC64m, INC64m, 32),
        _ => return None,
    })
}

/// `incl mem` for `addl $1, mem`, one byte less; the operation as it is now (Python's
/// `_memory_incdec`).
fn memory_incdec(cx: &mut Context, operation: OperationId) -> OperationId {
    let Some((increment, decrement, bits)) = opcode_of(cx, operation).and_then(memory_incdec_forms)
    else {
        return operation;
    };
    if cx.operation(operation).results().len() != 2 {
        return operation;
    }
    if !carry_unread(cx, cx.operation(operation).results()[1]) {
        return operation;
    }
    // Selection represents negative immediates by their unsigned bits too.
    let half = 1i128 << (bits - 1);
    let Some(immediate) = immediate_number(cx, operation, "src2") else {
        return operation;
    };
    let amount = (immediate + half).rem_euclid(1i128 << bits) - half;
    if amount != 1 && amount != -1 {
        return operation;
    }
    let opcode = if amount == 1 { increment } else { decrement };
    let old = cx
        .properties::<OperationProperties>(operation)
        .expect("MIR properties")
        .clone();
    let source = property(cx, operation, "src1")
        .cloned()
        .expect("a memory destination");
    let mut properties = OperationProperties::machine(opcode);
    let position = opcode
        .info()
        .properties()
        .iter()
        .position(|field| field.name == "src1")
        .expect("INC/DEC have a memory operand");
    properties.fields_mut()[position] = source;
    let block = block_of(cx, operation);
    let id = crate::mir::x86_instructions::instruction_op(cx, opcode);
    let replacement = cx.add_operation(block, id, properties);
    let index = cx.operation_index(operation);
    cx.move_operation(replacement, block, index);
    // The state and the registers of the address, in the same places.
    let operands = cx.operation(operation).operands().to_vec();
    for (&operand, constraint) in operands.iter().zip(old.operand_constraints) {
        let value = cx.operand(operand).value;
        add_mi_operand(cx, replacement, value, constraint);
    }
    let results = cx.operation(operation).results().to_vec();
    let state = cx.add_result(replacement, Type::State);
    let flags_type = cx.value(results[1]).ty.clone();
    let flags = cx.add_result(replacement, flags_type);
    cx.replace_uses_with(results[0], Some(state));
    cx.replace_uses_with(results[1], Some(flags));
    cx.invalidate_operation(operation);
    replacement
}

fn match_incdec(cx: &Context, operation: OperationId) -> Option<Replacement> {
    let opcode = opcode_of(cx, operation)?;
    if ![ADD32ri, ADD64ri32, SUB32ri, SUB64ri32].contains(&opcode) {
        return None;
    }
    if cx.operation(operation).operands().len() != 1 || cx.operation(operation).results().len() != 2
    {
        return None;
    }
    if !carry_unread(cx, cx.operation(operation).results()[1]) {
        return None;
    }
    // Selection represents 32-bit negative immediates by their unsigned bits.
    let src2 = immediate_number(cx, operation, "src2")?;
    let mut amount = (src2 + (1 << 31)).rem_euclid(1 << 32) - (1 << 31);
    if opcode == SUB32ri || opcode == SUB64ri32 {
        amount = -amount;
    }
    if amount != -1 && amount != 1 {
        return None;
    }
    let source = operand_value(cx, operation, 0);
    let register = assigned_register(cx, cx.operation(operation).results()[0])?;
    if assigned_register(cx, source) != Some(register) {
        return None;
    }
    let wide = opcode == ADD64ri32 || opcode == SUB64ri32;
    Some(Replacement {
        opcode: incdec(wide, amount),
        sources: vec![source],
        immediate: None,
    })
}

fn replace(cx: &mut Context, operation: OperationId, replacement: Replacement) -> OperationId {
    let block = block_of(cx, operation);
    let mut builder = MachineBuilder::new(replacement.opcode, block).before(operation);
    if let Some(&source) = replacement.sources.first() {
        builder = builder.reg("src1", source);
    }
    if let Some(&source) = replacement.sources.get(1) {
        builder = builder.reg("src2", source);
    }
    if let Some(immediate) = replacement.immediate {
        builder = builder.imm("src2", immediate);
    }
    let new = built(builder.build(cx));
    let result = new.result("dst");
    let register = assigned_register(cx, cx.operation(operation).results()[0]);
    assign(cx, result, register);
    let old_results = cx.operation(operation).results().to_vec();
    cx.replace_uses_with(old_results[0], Some(result));
    if old_results.len() == 2 {
        cx.replace_uses_with(old_results[1], Some(new.result("eflags")));
    }
    cx.invalidate_operation(operation);
    new.op
}

/// The NEG in `block` that defines `value` for one reader, and whose flags nobody reads.
fn negation(cx: &Context, value: ValueId, opcode: Opcode, block: BlockId) -> Option<OperationId> {
    let negation = owner_of(cx, value)?;
    if opcode_of(cx, negation) != Some(opcode)
        || cx.operation(negation).block != Some(block)
        || cx.value(value).uses().len() != 1
        || !cx
            .value(cx.operation(negation).results()[1])
            .uses()
            .is_empty()
    {
        return None;
    }
    Some(negation)
}

/// Whether nothing between `start` and `end` in their block writes the register of `source`.
fn keeps_register(cx: &Context, source: ValueId, start: OperationId, end: OperationId) -> bool {
    let Some(register) = assigned_register(cx, source) else {
        return false;
    };
    let block = block_of(cx, start);
    let operations = cx.block(block).operations();
    let from = operations.iter().position(|&o| o == start).unwrap();
    let to = operations.iter().position(|&o| o == end).unwrap();
    for &between in &operations[from + 1..to] {
        if written_units(cx, between).intersects(&register.units()) {
            return false;
        }
    }
    true
}

/// Remove a contents-SSA reload back into its still-unchanged register (Python
/// `_fold_unchanged_private_reload`).
///
/// SETCC pre-zeroing can move a temporary out of the register whose value allocation preserved
/// with this spill/reload pair. Keep the spill: later paths may still need its version. A dword
/// reload also clears the upper half, so require that fact already or only narrow readers.
fn fold_unchanged_private_reload(
    cx: &mut Context,
    operation: OperationId,
    extensions: &mut KnownExtensions,
) {
    let Some(opcode) = opcode_of(cx, operation) else {
        return;
    };
    if !matches!(opcode, MOV32rm | MOV64rm) || cx.operation(operation).results().len() != 2 {
        return;
    }
    let operands: Vec<ValueId> = cx
        .operation(operation)
        .operands()
        .iter()
        .map(|&o| value_of_operand(cx, o))
        .collect();
    if operands
        .iter()
        .filter(|&&v| cx.value(v).ty == Type::State)
        .count()
        != 1
    {
        return; // Retain additional ABI/frame ordering dependencies.
    }
    let versions: Vec<ValueId> = operands
        .iter()
        .copied()
        .filter(|&v| matches!(cx.value(v).ty, Type::StackContents(_)))
        .collect();
    let [version] = versions[..] else {
        return;
    };
    let Some(store) = owner_of(cx, version) else {
        return;
    };
    let expected = if opcode == MOV32rm { MOV32mr } else { MOV64mr };
    if opcode_of(cx, store) != Some(expected) || block_of(cx, store) != block_of(cx, operation) {
        return;
    }
    let block = block_of(cx, operation);
    let operations = cx.block(block).operations();
    let distance = operations.iter().position(|&o| o == operation).unwrap() as i64
        - operations.iter().position(|&o| o == store).unwrap() as i64;
    if !(0 < distance && distance <= 64) {
        return;
    }
    let (Some(load_address), Some(store_address)) = (
        memory_property(cx, operation, "src").cloned(),
        memory_property(cx, store, "dst").cloned(),
    ) else {
        return;
    };
    if load_address.address != store_address.address
        || load_address.scale != store_address.scale
        || load_address.segment != store_address.segment
    {
        return;
    }
    for (a, b) in [
        (load_address.base, store_address.base),
        (load_address.index, store_address.index),
    ] {
        if (a < 0) != (b < 0)
            || (a >= 0
                && operand_value(cx, operation, a as usize) != operand_value(cx, store, b as usize))
        {
            return;
        }
    }
    let source = operand_value(cx, store, 1);
    let result = cx.operation(operation).results()[1];
    if assigned_register(cx, source) != assigned_register(cx, result) {
        return;
    }
    if !keeps_register(cx, source, store, operation) {
        return;
    }
    if opcode == MOV32rm
        && !(cx.value(result).uses().iter().all(|&use_| {
            matches!(cx.operand(use_).owner, OperandOwner::Operation(user)
                if operand_bits(cx, user, cx.operand(use_).number()).is_some())
        }) || extensions.is_extended(cx, source, 32, ExtensionKind::Zero, 64))
    {
        return;
    }
    cx.replace_uses_with(result, Some(source));
    let state = crate::mir::state::input_state(cx, operation);
    let old_state = cx.operation(operation).results()[0];
    cx.replace_uses_with(old_state, Some(state));
    cx.invalidate_operation(operation);
}

/// Drop a whole-register copy back to an unchanged original register.
///
/// Tail duplication can expose an edge permutation immediately followed by its inverse. The
/// intermediate copy may disappear too when no other use needs it. Partial-register writes and
/// calls are checked by their complete written-register units in [`keeps_register`].
fn fold_round_trip_copy(cx: &mut Context, operation: OperationId) {
    if opcode_of(cx, operation) != Some(MOV64rr) || cx.operation(operation).operands().len() != 1 {
        return;
    }
    let Some(previous) = owner_of(cx, operand_value(cx, operation, 0)) else {
        return;
    };
    if opcode_of(cx, previous) != Some(MOV64rr)
        || cx.operation(previous).operands().len() != 1
        || cx.operation(previous).block != cx.operation(operation).block
    {
        return;
    }
    let original = operand_value(cx, previous, 0);
    let result = cx.operation(operation).results()[0];
    if assigned_register(cx, result) != assigned_register(cx, original) {
        return;
    }
    if !keeps_register(cx, original, previous, operation) {
        return;
    }
    cx.replace_uses_with(result, Some(original));
    cx.invalidate_operation(operation);
    let copied = cx.operation(previous).results()[0];
    if cx.value(copied).uses().is_empty() {
        cx.invalidate_operation(previous);
    }
}

/// Replace `operation`, an addition, with `minuend - source` in its register.
fn subtraction(
    cx: &mut Context,
    operation: OperationId,
    subtract: Opcode,
    minuend: ValueId,
    source: ValueId,
) {
    let block = block_of(cx, operation);
    let new = built(
        MachineBuilder::new(subtract, block)
            .before(operation)
            .reg("src1", minuend)
            .reg("src2", source)
            .build(cx),
    );
    let result = new.result("dst");
    let register = assigned_register(cx, cx.operation(operation).results()[0]);
    assign(cx, result, register);
    let old = cx.operation(operation).results()[0];
    cx.replace_uses_with(old, Some(result));
    cx.invalidate_operation(operation);
}

/// An addition of a negation that nothing else reads, where neither reads flags, is a
/// subtraction. `mov %x, %r; neg %r; add %b, %r` is `mov %b, %r; sub %x, %r`, and `mov %x, %r;
/// neg %r; lea (%b, %r), %d` likewise `mov %b, %d; sub %x, %d`, or `sub %x, %d` alone where `%b`
/// is in `%d`, when the flags are dead after the LEA.
fn fold_negation(
    cx: &mut Context,
    operation: OperationId,
    extensions: &mut KnownExtensions,
    flags: &mut RegisterLivenessQuery,
) -> bool {
    if let Some((mut first, mut second)) = negated_lea(cx, operation) {
        let mut found = copied_negation(cx, first, operation, extensions);
        if found.is_none() {
            (first, second) = (second, first);
            found = copied_negation(cx, first, operation, extensions);
        }
        let Some(found) = found else {
            return false;
        };
        if !flags.live_after(cx, operation).is_empty() {
            return false;
        }
        subtract_copied(cx, operation, second, found);
        return true;
    }
    let (negation_opcode, subtract) = match opcode_of(cx, operation) {
        Some(ADD64rr) => (NEG64r, SUB64rr),
        Some(ADD32rr) => (NEG32r, SUB32rr),
        _ => return false,
    };
    if !cx
        .value(cx.operation(operation).results()[1])
        .uses()
        .is_empty()
    {
        return false;
    }
    let block = block_of(cx, operation);
    if let Some(neg) = negation(cx, operand_value(cx, operation, 1), negation_opcode, block) {
        let source = operand_value(cx, neg, 0);
        // An uncommitted `arbitrary` has no register.
        debug_assert!(assigned_register(cx, source).is_none_or(|register| {
            assigned_register(cx, cx.operation(neg).results()[0]) == Some(register)
        }));
        let minuend = operand_value(cx, operation, 0);
        subtraction(cx, operation, subtract, minuend, source);
        cx.invalidate_operation(neg);
        return true;
    }
    if opcode_of(cx, operation) != Some(ADD64rr) {
        return false;
    }
    let Some(found) = copied_negation(cx, operand_value(cx, operation, 0), operation, extensions)
    else {
        return false;
    };
    let minuend = operand_value(cx, operation, 1);
    subtract_copied(cx, operation, minuend, found);
    true
}

/// The NEG64r of `value` in `mov %x, %r; neg %r` that only `operation` reads, the copy, and `%x`,
/// where `%x` keeps its register up to `operation`, which writes another one. The copy may be
/// `movl` where the upper half of `%x` is zero (`extensions`) (Python `_copied_negation`).
fn copied_negation(
    cx: &Context,
    value: ValueId,
    operation: OperationId,
    extensions: &mut KnownExtensions,
) -> Option<(OperationId, OperationId, ValueId)> {
    let block = block_of(cx, operation);
    let neg = negation(cx, value, NEG64r, block)?;
    let copy = owner_of(cx, operand_value(cx, neg, 0))?;
    let copy_opcode = opcode_of(cx, copy);
    if (copy_opcode != Some(MOV64rr) && copy_opcode != Some(MOV32rr))
        || cx.operation(copy).block != Some(block)
        || cx.value(cx.operation(copy).results()[0]).uses().len() != 1
    {
        return None;
    }
    let source = operand_value(cx, copy, 0);
    if copy_opcode == Some(MOV32rr)
        && !extensions.is_extended(cx, source, 32, ExtensionKind::Zero, 64)
    {
        return None;
    }
    if assigned_register(cx, source) == assigned_register(cx, cx.operation(operation).results()[0])
        || !keeps_register(cx, source, copy, operation)
    {
        return None;
    }
    Some((neg, copy, source))
}

/// Replace `operation`, which adds the negation of `found` to `minuend`, with `mov %minuend, %d;
/// sub %x, %d` in its register `%d` (Python `_subtract_copied`).
fn subtract_copied(
    cx: &mut Context,
    operation: OperationId,
    mut minuend: ValueId,
    (neg, copy, source): (OperationId, OperationId, ValueId),
) {
    let register = assigned_register(cx, cx.operation(operation).results()[0]);
    if assigned_register(cx, minuend) != register {
        let block = block_of(cx, operation);
        let move_ = built(
            MachineBuilder::new(MOV64rr, block)
                .before(operation)
                .reg("src", minuend)
                .build(cx),
        );
        minuend = move_.result("dst");
        assign(cx, minuend, register);
    }
    subtraction(cx, operation, SUB64rr, minuend, source);
    cx.invalidate_operation(neg);
    cx.invalidate_operation(copy);
}

/// The two summands of `lea (%b, %i), %d`, a 64-bit sum of two registers with no displacement,
/// or none (Python `_negated_lea`).
fn negated_lea(cx: &Context, operation: OperationId) -> Option<(ValueId, ValueId)> {
    if opcode_of(cx, operation) != Some(LEA64r) || cx.operation(operation).operands().len() != 2 {
        return None;
    }
    let address = memory_property(cx, operation, "src").expect("an address");
    let mut registers = [address.base, address.index];
    registers.sort();
    if address.address.is_some()
        || address.segment.is_some()
        || address.scale != 0
        || registers != [0, 1]
    {
        return None;
    }
    Some((
        operand_value(cx, operation, 0),
        operand_value(cx, operation, 1),
    ))
}

/// `movl $0, %r`, which MOV32r0 (`xorl %r, %r`) does in fewer bytes.
fn match_zero(
    cx: &mut Context,
    operation: OperationId,
    flags: &mut RegisterLivenessQuery,
) -> Option<Replacement> {
    if opcode_of(cx, operation) != Some(MOV32ri)
        || immediate_number(cx, operation, "src") != Some(0)
    {
        return None;
    }
    let mut live = flags.live_after(cx, operation);
    if !live.is_empty() {
        let register = assigned_register(cx, cx.operation(operation).results()[0])
            .expect("an assigned register");
        let block = block_of(cx, operation);
        let end = position(cx, operation);
        // Moving the constant extends its physical-register lifetime. No crossed instruction may
        // read, write, or clobber that register. Stop at the nearest point with dead incoming
        // flags, within a bounded local window; flags live into the block cannot be erased.
        let mut moved = false;
        for index in (end.saturating_sub(32)..end).rev() {
            let previous = cx.block(block).operations()[index];
            let mut touched = clobbered_register_units(cx, previous);
            for &value in cx.operation(previous).results() {
                touched.insert(&units_of(cx, value));
            }
            for &operand in cx.operation(previous).operands() {
                touched.insert(&units_of(cx, value_of_operand(cx, operand)));
            }
            if touched.intersects(&register.units()) {
                return None;
            }
            live = crate::scheduler::edge_moves::step_backward(cx, previous, live);
            live = and(live, R_EFLAGS.units());
            if live.is_empty() {
                cx.move_operation(operation, block, index);
                flags.reset_cursor();
                moved = true;
                break;
            }
        }
        if !moved {
            return None;
        }
    }
    Some(Replacement {
        opcode: MOV32r0,
        sources: Vec::new(),
        immediate: None,
    })
}

fn and(a: RegisterUnits, b: RegisterUnits) -> RegisterUnits {
    let mut result = a;
    for (x, y) in result.0.iter_mut().zip(&b.0) {
        *x &= y;
    }
    result
}

/// By how much `operation` moves the frame's stack pointer if it is by one slot: `subq $8, %rsp`
/// or `addq $8, %rsp`, or the `leaq -8(%rsp), %rsp` or `leaq 8(%rsp), %rsp` of a frame set up
/// where flags are live; 0 for anything else.
fn slot_adjustment(cx: &Context, operation: OperationId) -> i64 {
    let results = cx.operation(operation).results();
    let size = match opcode_of(cx, operation) {
        Some(opcode @ (ADD64ri32 | SUB64ri32)) => {
            if results.len() != 3 {
                return 0;
            }
            if immediate_number(cx, operation, "src2") != Some(SLOT_SIZE as i128)
                || !cx.value(results[1]).uses().is_empty()
            {
                return 0;
            }
            if opcode == ADD64ri32 {
                SLOT_SIZE
            } else {
                -SLOT_SIZE
            }
        }
        Some(LEA64r) => {
            let address = memory_property(cx, operation, "src").expect("an address");
            let Some(constant) = &address.address else {
                return 0;
            };
            if results.len() != 2
                || cx.operation(operation).operands().len() != 2
                || address.base != 0
                || address.index != -1
                || address.segment.is_some()
                || constant.relocation != Relocation::Absolute
                || constant.target != AddressTarget::None
                || constant.offset.abs() != SLOT_SIZE
            {
                return 0;
            }
            constant.offset
        }
        _ => return 0,
    };
    if assigned_register(cx, results[0]) == Some(R_RSP)
        && assigned_register(cx, operand_value(cx, operation, 0)) == Some(R_RSP)
    {
        return size;
    }
    0
}

fn replace_adjustment(
    cx: &mut Context,
    adjustment: OperationId,
    stack_pointer: ValueId,
    state: ValueId,
) {
    let results = cx.operation(adjustment).results().to_vec();
    cx.replace_uses_with(results[0], Some(stack_pointer));
    cx.replace_uses_with(*results.last().unwrap(), Some(state));
    cx.invalidate_operation(adjustment);
}

/// Allocate the slot with a push of bits nobody reads; emission names the first register of the
/// class, `pushq %rax`, as LLVM does.
fn push_slot(cx: &mut Context, sub: OperationId) {
    let block = block_of(cx, sub);
    let state = operand_value(cx, sub, 1);
    let sp = operand_value(cx, sub, 0);
    let arbitrary = new_arbitrary(cx, block, CLS_GR64, Some(sub));
    let push = built(
        MachineBuilder::new(PUSH64r, block)
            .before(sub)
            .state(state)
            .reg("rsp", sp)
            .reg("reg", arbitrary)
            .build(cx),
    );
    let (new_sp, new_state) = (push.result("rsp"), push.state().expect("a state result"));
    replace_adjustment(cx, sub, new_sp, new_state);
}

/// Release the slot with a pop into a register dead after `add`.
fn pop_slot(cx: &mut Context, add: OperationId, liveness: &mut RegisterLivenessQuery) {
    let live = liveness.live_after(cx, add);
    let Some(register) = POP_REGISTERS
        .iter()
        .copied()
        .find(|r| !r.units().intersects(&live))
    else {
        return;
    };
    let block = block_of(cx, add);
    let state = operand_value(cx, add, 1);
    let sp = operand_value(cx, add, 0);
    let pop = built(
        MachineBuilder::new(POP64r, block)
            .before(add)
            .state(state)
            .reg("rsp", sp)
            .build(cx),
    );
    let value = pop.result("reg");
    assign(cx, value, Some(register));
    let (new_sp, new_state) = (pop.result("rsp"), pop.state().expect("a state result"));
    replace_adjustment(cx, add, new_sp, new_state);
}

/// The index shifts of the two LEAs `lea (x,x,f-1), t; lea (x,t,2**s), r` that compute a
/// multiplication by 1 + f * 2**s, f a LEA factor (3, 5, 9) and 2**s an index scale: 7, 11, 13,
/// 19, 21, 37, 41 and 73. 25 (1 + 3 * 8) is 5 * 5 to selection and never reaches here as `imul`.
fn sum_factor_shifts(factor: i128) -> Option<(u8, u8)> {
    [3i128, 5, 9].into_iter().find_map(|f| {
        (1..=3u8)
            .find_map(|shift| (1 + (f << shift) == factor).then(|| ((f - 1).ilog2() as u8, shift)))
    })
}

/// The index shifts of the two LEAs that compute `imul $c, %x, %r` (`sum_factor_shifts`), if its
/// flags are unread and the CPU's LEAs are fast (LLVM's TuningSlowLEA).
fn sum_factor(cx: &Context, operation: OperationId, policy: &X86Policy) -> Option<(u8, u8)> {
    if !matches!(opcode_of(cx, operation), Some(IMUL64rri32 | IMUL32rri)) {
        return None;
    }
    if policy
        .features
        .contains(crate::x86::gen_tables::features::TuningSlowLEA)
        || !cx
            .value(cx.operation(operation).results()[1])
            .uses()
            .is_empty()
    {
        return None;
    }
    sum_factor_shifts(immediate_number(cx, operation, "src2")?)
}

/// Replace `imul $c, %x, %r` by `lea (x,x,f-1), scratch` and `lea (x,scratch,2**s), r`.
fn split_multiply(cx: &mut Context, operation: OperationId, shifts: (u8, u8), scratch: Register) {
    let lea = if opcode_of(cx, operation) == Some(IMUL64rri32) {
        LEA64r
    } else {
        LEA64_32r
    };
    let block = block_of(cx, operation);
    let source = operand_value(cx, operation, 0);
    let product = cx.operation(operation).results()[0];
    let registers = [Some(scratch), assigned_register(cx, product)];
    let mut value = source;
    for (shift, register) in [shifts.0, shifts.1].into_iter().zip(registers) {
        let step = built(
            MachineBuilder::new(lea, block)
                .before(operation)
                .address(
                    "src",
                    crate::x86::builder::Address {
                        constant: None,
                        base: Some(source.into()),
                        index: Some(value.into()),
                        scale: shift,
                        segment: None,
                    },
                )
                .build(cx),
        );
        value = step.result("dst");
        assign(cx, value, register);
    }
    cx.replace_uses_with(product, Some(value));
    cx.invalidate_operation(operation);
}

/// A register for the first LEA of `split_multiply` that holds nothing the LEAs or later code
/// read: a caller-saved one dead after `imul $c, %x, %x`, as `pop_slot` takes.
fn multiply_scratch(
    cx: &Context,
    operation: OperationId,
    liveness: &mut RegisterLivenessQuery,
) -> Option<Register> {
    let source =
        assigned_register(cx, operand_value(cx, operation, 0)).expect("an assigned source");
    let live = liveness.live_after(cx, operation).union(&source.units());
    POP_REGISTERS
        .iter()
        .copied()
        .find(|register| !register.units().intersects(&live))
}

/// Put an already local, dying MOVABS in RAX instead of copying x there.
fn place_multiply_constant(cx: &mut Context, operation: OperationId) {
    if !matches!(opcode_of(cx, operation), Some(IMUL64r | MUL64r))
        || cx.operation(operation).operands().len() != 2
    {
        return;
    }
    let copied = operand_value(cx, operation, 0);
    let constant = operand_value(cx, operation, 1);
    let (Some(move_), Some(immediate)) = (owner_of(cx, copied), owner_of(cx, constant)) else {
        return;
    };
    let block = block_of(cx, operation);
    if opcode_of(cx, move_) != Some(MOV64rr)
        || cx.operation(move_).operands().len() != 1
        || cx.operation(move_).results().len() != 1
        || cx.value(copied).uses().len() != 1
        || opcode_of(cx, immediate) != Some(MOV64ri)
        || !cx.operation(immediate).operands().is_empty()
        || cx.operation(immediate).results().len() != 1
        || cx.value(constant).uses().len() != 1
        || cx.operation(move_).block != Some(block)
        || cx.operation(immediate).block != Some(block)
    {
        return;
    }
    let variable = operand_value(cx, move_, 0);
    let Some(register) = assigned_register(cx, variable) else {
        return; // An uncommitted `arbitrary`.
    };
    if register.units().intersects(&R_RAX.units()) {
        return; // Materializing the constant would overwrite the variable.
    }
    let end = position(cx, operation);
    let start = end.saturating_sub(8);
    let window: Vec<OperationId> = cx.block(block).operations()[start..end].to_vec();
    let (Some(move_at), Some(immediate_at)) = (
        window.iter().position(|&o| o == move_),
        window.iter().position(|&o| o == immediate),
    ) else {
        return;
    };
    if immediate_at < move_at {
        return; // An earlier MOVABS could overwrite a still-live old RAX.
    }
    // Removing the copy and retargeting MOVABS may expose x's old register. Ignore those two
    // writes, but reject every other overlapping definition.
    for &between in &window[move_at + 1..] {
        if between == immediate {
            continue;
        }
        if written_units(cx, between).intersects(&register.units()) {
            return;
        }
    }
    assign(cx, constant, Some(R_RAX));
    let operands = cx.operation(operation).operands().to_vec();
    cx.set_operand(operands[0], Some(constant));
    cx.set_operand(operands[1], Some(variable));
    cx.invalidate_operation(move_);
}

fn is_vector_zero(opcode: Opcode) -> bool {
    [V_SET0, AVX_SET0, AVX512_128_SET0, AVX512_256_SET0].contains(&opcode)
}

/// What a constant materialization leaves in its register: a kind and the bits, equal for
/// instructions that leave the same contents in registers of the same view, none for anything
/// else. MOV32r0, which late combining makes of `movl $0`, holds what that held.
fn constant_contents(cx: &Context, operation: OperationId) -> Option<(Opcode, u64)> {
    let opcode = opcode_of(cx, operation)?;
    if is_vector_zero(opcode) {
        return Some((opcode, 0));
    }
    if opcode == MOV32r0 {
        return Some((MOV32ri, 0));
    }
    if opcode == MOV32ri {
        return immediate_number(cx, operation, "src").map(|s| (MOV32ri, (s as u64) & 0xFFFF_FFFF));
    }
    if opcode == MOV64ri32 || opcode == MOV64ri {
        return immediate_number(cx, operation, "src").map(|s| (opcode, s as u64));
    }
    None
}

/// What `operation` leaves in its register, for finding an earlier instruction that left the same: a
/// constant (`constant_contents`), or a copy of a value. A copy into a register that still holds the
/// copied value is repeated where hoisting edge moves put the same copy in front of two branches
/// one after the other.
fn repeated_contents(
    cx: &Context,
    operation: OperationId,
) -> Option<(Opcode, u64, Option<ValueId>)> {
    if let Some((opcode, bits)) = constant_contents(cx, operation) {
        return Some((opcode, bits, None));
    }
    let opcode = opcode_of(cx, operation)?;
    (matches!(opcode, MOV64rr | MOV32rr) && cx.operation(operation).operands().len() == 1)
        .then(|| (opcode, 0, Some(operand_value(cx, operation, 0))))
}

fn same_view(cx: &Context, a: ValueId, b: ValueId) -> bool {
    match (&cx.value(a).ty, &cx.value(b).ty) {
        (Type::Class(a), Type::Class(b)) => a.class == b.class && a.subregister == b.subregister,
        _ => false,
    }
}

/// A dominating materialization of the same constant, or copy of the same value, whose assigned
/// register still holds it here. The copied value is still in its own register, as `operation` reads
/// it there.
///
/// Block arguments are writes on edges, including copies implicit in the edge transfer. Stop
/// there rather than inferring their incoming values. A unique-predecessor walk cannot cross a
/// join or a loop's entry.
fn previous_constant(cx: &Context, operation: OperationId, entry: BlockId) -> Option<ValueId> {
    let contents = repeated_contents(cx, operation)?;
    let results = cx.operation(operation).results();
    if results[1..].iter().any(|&r| !cx.value(r).uses().is_empty()) {
        // A flags result someone reads must stay.
        return None;
    }
    let result = results[0];
    let register = assigned_register(cx, result).expect("an assigned register");
    let vector = opcode_of(cx, operation).is_some_and(is_vector_zero);
    let mut block = block_of(cx, operation);
    let mut end = position(cx, operation);
    let mut seen: Vec<BlockId> = Vec::new();
    let mut budget: usize = 64;
    while !seen.contains(&block) && budget > 0 {
        seen.push(block);
        let operations = cx.block(block).operations();
        for &previous in operations[end.saturating_sub(budget)..end].iter().rev() {
            if let Some(&first) = cx.operation(previous).results().first()
                && assigned_register(cx, first) == Some(register)
                && repeated_contents(cx, previous) == Some(contents)
                && (vector || same_view(cx, first, result))
            {
                return Some(first);
            }
            if written_units(cx, previous).intersects(&register.units()) {
                return None;
            }
            budget -= 1;
            if budget == 0 {
                return None;
            }
        }
        for &argument in cx.block(block).arguments() {
            if units_of(cx, argument).intersects(&register.units()) {
                return None;
            }
        }
        if block == entry || cx.block(block).incoming().len() != 1 {
            return None;
        }
        block = cx.edge(cx.block(block).incoming()[0]).source;
        end = cx.block(block).operations().len();
    }
    None
}

/// Fold a shared sum into memory readers, or doubling into two LEAs.
///
/// Source registers must retain their bits through the last reader. This proves that extending
/// the assigned source lifetimes cannot cross a write. Limit both users and the scan, and leave
/// other address forms unchanged.
fn fold_shared_lea(cx: &mut Context, operation: OperationId) -> bool {
    if opcode_of(cx, operation) != Some(LEA64r) {
        return false;
    }
    let result = cx.operation(operation).results()[0];
    if !(2..=8).contains(&cx.value(result).uses().len()) {
        return false;
    }
    let address = memory_property(cx, operation, "src")
        .expect("an address")
        .clone();
    if address.base < 0 || address.index < 0 || address.segment.is_some() {
        return false;
    }
    if let Some(constant) = &address.address
        && (constant.offset != 0
            || constant.target != AddressTarget::None
            || constant.relocation != Relocation::Absolute)
    {
        return false;
    }
    let base = operand_value(cx, operation, address.base as usize);
    let index = operand_value(cx, operation, address.index as usize);
    if assigned_register(cx, base).is_none() || assigned_register(cx, index).is_none() {
        // An uncommitted `arbitrary`: each of the users would read other bits.
        return false;
    }
    let units = units_of(cx, base).union(&units_of(cx, index));
    let block = block_of(cx, operation);
    let mut users: Vec<(OperationId, usize, crate::x86::operands::AddressProps)> = Vec::new();
    let uses = cx.value(result).uses().to_vec();
    for &use_ in &uses {
        let OperandOwner::Operation(user) = cx.operand(use_).owner else {
            return false;
        };
        if cx.operation(user).block != Some(block) {
            return false;
        }
        if users.iter().any(|(u, _, _)| *u == user) {
            return false;
        }
        // Two displacement LEAs can each read x+x directly. Their SIB bytes cost less than
        // keeping the shared doubling instruction. Do not generalize this to arbitrary fanout,
        // narrowing or frame anchors, where bytes or dependencies could increase.
        let user_opcode = opcode_of(cx, user);
        if matches!(user_opcode, Some(LEA32r | LEA64_32r | LEA64r)) {
            let distinct = if address.base == address.index { 1 } else { 2 };
            if user_opcode != Some(LEA64r)
                || cx.operation(user).results().len() != 1
                || cx.operation(user).operands().len() != 1
                || cx.operation(operation).results().len() != 1
                || cx.operation(operation).operands().len() != distinct
                || cx.value(result).uses().len() != 2
                || base != index
                || address.scale != 0
                || uses.iter().any(|&other| match cx.operand(other).owner {
                    OperandOwner::Operation(o) => opcode_of(cx, o) != Some(LEA64r),
                    OperandOwner::Edge(_) => true,
                })
            {
                return false;
            }
        }
        let number = cx.operand(use_).number() as i32;
        let layout = user_opcode.expect("an x86 instruction").info().properties();
        let machine = &cx
            .properties::<OperationProperties>(user)
            .expect("MIR properties")
            .fields();
        let mut found = None;
        for (field, _) in layout.iter().enumerate() {
            if let Some(PropValue::Mem(memory)) = machine.get(field)
                && memory.kind == AddressKind::Plain
                && memory.base == number
                && memory.index < 0
            {
                found = Some((field, memory.clone()));
                break;
            }
        }
        let Some((field, memory)) = found else {
            return false;
        };
        users.push((user, field, memory));
    }
    let mut remaining: Vec<OperationId> = users.iter().map(|(u, _, _)| *u).collect();
    let start = position(cx, operation) + 1;
    let operations = cx.block(block).operations();
    let mut done = false;
    for &following in &operations[start..operations.len().min(start + 64)] {
        remaining.retain(|&o| o != following);
        if remaining.is_empty() {
            done = true;
            break;
        }
        if written_units(cx, following).intersects(&units) {
            return false;
        }
    }
    if !done {
        return false;
    }
    for (user, field, mut memory) in users {
        let operand = cx.operation(user).operands()[memory.base as usize];
        cx.set_operand(operand, Some(base));
        let added = add_mi_operand(
            cx,
            user,
            Some(index),
            Some(Type::Class(ClassConstraint::new(CLS_GR64))),
        );
        memory.index = cx.operand(added).number() as i32;
        memory.scale = address.scale;
        cx.properties_mut::<OperationProperties>(user)
            .expect("MIR properties")
            .fields_mut()[field] = PropValue::Mem(memory);
    }
    cx.invalidate_operation(operation);
    true
}

/// Whether `operation` copies a register onto itself and changes none of its bits that are
/// read: a `movl` clears the upper half, which matters unless it is zero already or every reader
/// reads 32 bits or fewer. A reader through a block argument counts as whole.
fn identity_copy(cx: &Context, operation: OperationId, extensions: &mut KnownExtensions) -> bool {
    let opcode = opcode_of(cx, operation);
    if opcode != Some(MOV64rr) && opcode != Some(MOV32rr) {
        return false;
    }
    if cx.operation(operation).operands().len() != 1 {
        return false; // Keep explicit frame/state dependencies on a copy.
    }
    let source = operand_value(cx, operation, 0);
    if assigned_register(cx, cx.operation(operation).results()[0]) != assigned_register(cx, source)
    {
        return false;
    }
    if opcode == Some(MOV64rr) {
        return true;
    }
    cx.value(cx.operation(operation).results()[0]).uses().iter().all(|&use_| {
        let operand = cx.operand(use_);
        matches!(operand.owner, OperandOwner::Operation(owner) if operand_bits(cx, owner, operand.number()).is_some())
    }) || extensions.is_extended(cx, source, 32, ExtensionKind::Zero, 64)
}

/// A plain 64-bit base with zero displacement is a flag-preserving copy.
fn copy_lea(cx: &mut Context, operation: OperationId) -> OperationId {
    if opcode_of(cx, operation) != Some(LEA64r) || cx.operation(operation).results().len() != 1 {
        return operation;
    }
    let address = memory_property(cx, operation, "src")
        .expect("an address")
        .clone();
    if address.base < 0 || address.index != -1 || address.segment.is_some() {
        return operation;
    }
    if !only_state_or_base(cx, operation, address.base as usize) {
        return operation;
    }
    if let Some(constant) = &address.address
        && (constant.offset != 0
            || constant.target != AddressTarget::None
            || constant.relocation != Relocation::Absolute)
    {
        return operation;
    }
    let block = block_of(cx, operation);
    let base = operand_value(cx, operation, address.base as usize);
    let mut builder = MachineBuilder::new(MOV64rr, block)
        .before(operation)
        .reg("src", base);
    for index in 0..cx.operation(operation).operands().len() {
        if index != address.base as usize {
            builder = builder.extra_operand(Type::State, operand_value(cx, operation, index));
        }
    }
    let replacement = built(builder.build(cx));
    let result = replacement.result("dst");
    let register = assigned_register(cx, cx.operation(operation).results()[0]);
    assign(cx, result, register);
    let old = cx.operation(operation).results()[0];
    cx.replace_uses_with(old, Some(result));
    cx.invalidate_operation(operation);
    replacement.op
}

/// Simplify allocated arithmetic, preserving dependencies and assignments.
pub fn x86_late_combine(
    cx: &mut Context,
    function: &mut MIFunction,
    data: Option<&crate::llvm_ir::Module>,
    policy: &X86Policy,
    am: &mut crate::mir::analyses::Manager<'_>,
) -> Result<(), String> {
    let use_inc_dec = policy.use_inc_dec;
    crate::x86::flags_late::reuse_surviving_memory_comparisons(cx, function);
    fixup_setcc(cx, function);
    reuse_surviving_comparisons(cx, function);
    let blocks = function.blocks(cx).to_vec();
    for &block in &blocks {
        for operation in cx.block(block).operations().to_vec() {
            if cx.operation_exists(operation) && cx.operation(operation).block == Some(block) {
                fold_round_trip_copy(cx, operation);
            }
        }
    }
    // Removing a reload extends the original register's lifetime backwards. Do this before
    // constructing cached physical-register liveness queries.
    let mut reload_extensions = KnownExtensions::new(x86_extension_rule).with_argument_cycles();
    for &block in &blocks {
        for operation in cx.block(block).operations().to_vec().into_iter().rev() {
            if cx.operation_exists(operation) && cx.operation(operation).block == Some(block) {
                fold_unchanged_private_reload(cx, operation, &mut reload_extensions);
            }
        }
    }
    crate::x86::backedge_shifts::hoist_hot_backedge_shifts(cx, function, am);
    for &block in &blocks {
        for operation in cx.block(block).operations().to_vec() {
            place_multiply_constant(cx, operation);
        }
    }
    // Rewrites preserve EFLAGS liveness at boundaries and the query cursor: new definitions only
    // appear where flags are dead, and existing flag consumers keep their inputs. The cursor sees
    // replacements as it advances.
    let mut flags_liveness = RegisterLivenessQuery::new([R_EFLAGS]);
    // A pop only defines a register more: cached facts stay true, if conservative, and the
    // cursor steps across it.
    let mut pop_liveness: Option<RegisterLivenessQuery> = None;
    // Removing an identity copy leaves its readers a value with the same facts, so they stay
    // true.
    // Allocation fixed copy locations and spill widths. Cyclic facts can now remove identity
    // copies without widening values preserved across calls.
    let mut extensions = KnownExtensions::new(x86_extension_rule).with_argument_cycles();
    let entry = function.entry(cx).expect("an entry block");
    // Apply length-growing splits after the liveness walk so the backward cursor does not need
    // to rescan the block after each insertion.
    let mut slow_leas: Vec<(OperationId, i64)> = Vec::new();
    let split_slow_leas = policy
        .features
        .contains(crate::x86::gen_tables::features::TuningSlow3OpsLEA)
        && !policy
            .features
            .contains(crate::x86::gen_tables::features::TuningSlowLEA);
    for &block in &blocks {
        let snapshot = cx.block(block).operations().to_vec();
        for &original in snapshot.iter().rev() {
            if !cx.operation_exists(original) || cx.operation(original).block != Some(block) {
                continue; // A negation fold_negation() removed.
            }
            let mut operation = copy_lea(cx, original);
            if repeated_contents(cx, operation).is_some()
                && let Some(previous) = previous_constant(cx, operation, entry)
            {
                let result = cx.operation(operation).results()[0];
                cx.replace_uses_with(result, Some(previous));
                cx.invalidate_operation(operation);
                continue;
            }
            let adjustment = slot_adjustment(cx, operation);
            if adjustment != 0 {
                if adjustment < 0 {
                    push_slot(cx, operation);
                    continue;
                }
                let liveness =
                    pop_liveness.get_or_insert_with(|| RegisterLivenessQuery::new(POP_REGISTERS));
                pop_slot(cx, operation, liveness);
                continue;
            }
            if identity_copy(cx, operation, &mut extensions) {
                let result = cx.operation(operation).results()[0];
                let source = operand_value(cx, operation, 0);
                cx.replace_uses_with(result, Some(source));
                cx.invalidate_operation(operation);
                continue;
            }
            if let Some(shifts) = sum_factor(cx, operation, policy) {
                let product = cx.operation(operation).results()[0];
                let mut scratch = assigned_register(cx, product);
                let Some(source) = assigned_register(cx, operand_value(cx, operation, 0)) else {
                    // An uncommitted `arbitrary`, which the LEAs would read more than once.
                    continue;
                };
                let scratch_register = scratch.expect("an assigned product");
                if scratch_register.units().intersects(&source.units()) {
                    let liveness = pop_liveness
                        .get_or_insert_with(|| RegisterLivenessQuery::new(POP_REGISTERS));
                    scratch = multiply_scratch(cx, operation, liveness);
                }
                if let Some(scratch) = scratch {
                    split_multiply(cx, operation, shifts, scratch);
                }
                continue;
            }
            let mut matched = None;
            match opcode_of(cx, operation) {
                Some(LEA64_32r | LEA64r) => {
                    if fold_shared_lea(cx, operation) {
                        continue;
                    }
                    matched = match_lea(cx, operation, use_inc_dec, &mut flags_liveness);
                    if matched.is_none()
                        && split_slow_leas
                        && let Some(offset) = slow_lea_offset(cx, operation)
                        && flags_liveness.live_after(cx, operation).is_empty()
                    {
                        slow_leas.push((operation, offset));
                    }
                }
                Some(MOV32ri) => matched = match_zero(cx, operation, &mut flags_liveness),
                _ if use_inc_dec => {
                    matched = match_incdec(cx, operation);
                    operation = memory_incdec(cx, operation);
                }
                _ => {}
            }
            if let Some(matched) = matched {
                operation = replace(cx, operation, matched);
            }
            fold_negation(cx, operation, &mut extensions, &mut flags_liveness);
        }
    }
    for (operation, offset) in slow_leas {
        if cx.operation_exists(operation) && cx.operation(operation).block.is_some() {
            split_slow_lea(cx, operation, offset, use_inc_dec);
        }
    }
    crate::x86::constant_broadcasts::shrink_vector_constant_reads(cx, function, data, policy);
    Ok(())
}
