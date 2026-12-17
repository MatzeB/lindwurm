//! Simplify selected x86 MIR before placement and scheduling (Python `x86/combine.py`).
//!
//! Combine arithmetic and expose compared LEA differences for subtraction CSE. Turn low-byte and
//! word masks into untied zero extensions, remove redundant extensions and fold byte condition
//! stores while retaining the original memory-state dependencies. Read the low half of a YMM
//! register in place instead of copying it out, and let a VEX instruction's XMM result serve as
//! the low half of a YMM value. Read the second byte of a register as AH, BH, CH or DH where its
//! zero extension or store is the only reader of a shift right by 8. Remove the ordinary stores to
//! a local stack object outside its bounds.

use crate::ir::{BlockId, OperandOwner, OperationId, Trait, ValueId};
use crate::isel::cse::block_rpo;
use crate::mir::{ClassConstraint, Context, MIFunction, OperationProperties, Type};
use crate::x86::access::{operand_value, owner_of};
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::extension_analysis::{Extension, ExtensionKind, KnownExtensions, implies_all};
use crate::x86::extension_analysis::{
    int_property, memory_property, opcode_of, property, register_extension_of, x86_extension_rule,
};
use crate::x86::gen_tables::folds::is_full_store;
use crate::x86::instructions::*;
use crate::x86::operands::{AddressTarget, CondCode, ConstantAddress, PropValue, Relocation};
use crate::x86::registers::{
    CLS_GR64_ABCD, CLS_GR64_NOREX, CLS_VR128, CLS_VR256, CLS_VR512_0_15, RegisterClass, sub_xmm,
    sub_ymm,
};

struct CombineContext {
    iteration: u32,
    extensions: KnownExtensions,
}

fn result(cx: &Context, operation: OperationId, index: usize) -> ValueId {
    cx.operation(operation).results()[index]
}

fn has_uses(cx: &Context, value: ValueId) -> bool {
    !cx.value(value).uses().is_empty()
}

/// Whether operand `number` of the instruction shares its register with a result.
fn operand_is_tied(opcode: Opcode, number: usize) -> bool {
    opcode.info().operands().iter().any(|spec| {
        matches!(spec, OperandSpec::WriteRegister { tied_to: Some(t), .. } if usize::from(*t) == number)
    })
}

/// Whether result `number` of the instruction shares its register with an operand.
fn result_is_tied(opcode: Opcode, number: usize) -> bool {
    opcode.info().operands().iter().any(|spec| {
        matches!(spec, OperandSpec::WriteRegister { result, tied_to: Some(_), .. } if usize::from(*result) == number)
    })
}

fn is_removed(cx: &Context, operation: OperationId) -> bool {
    !cx.operation_exists(operation) || cx.operation(operation).block.is_none()
}

/// `sub 0, x` is `neg x`.
fn combine_sub32rr(ctx: &CombineContext, cx: &mut Context, operation: OperationId) {
    if ctx.iteration < 1 {
        return;
    }
    let src1 = operand_value(cx, operation, 0);
    let Some(zero) = owner_of(cx, src1) else {
        return;
    };
    if opcode_of(cx, zero) != Some(MOV32ri) || int_property(cx, zero, "src") != Some(0) {
        return;
    }
    let src2 = operand_value(cx, operation, 1);
    let block = cx.operation(operation).block.expect("a placed instruction");
    let built = MachineBuilder::new(NEG32r, block)
        .reg("src1", Input::Now(src2))
        .build(cx)
        .expect("a negation");
    let (value, flags) = (result(cx, operation, 0), result(cx, operation, 1));
    cx.replace_uses_with(value, Some(built.result("dst")));
    cx.replace_uses_with(flags, Some(built.result("eflags")));
    cx.invalidate_operation(operation);
}

/// What `operation` guarantees about the bits above its operand's, if it is an extension that
/// keeps the operand's low bits: `movzx`, `movsx`, `movl %r, %r`, or `and` with a mask of low
/// bits whose flags nobody reads.
fn extension_guarantee(cx: &Context, operation: OperationId) -> Option<Vec<Extension>> {
    let opcode = opcode_of(cx, operation)?;
    if opcode == MOV32rr {
        return Some(vec![Extension::new(32, ExtensionKind::Zero, 64)]);
    }
    if let Some((read, signed, width)) = register_extension_of(opcode) {
        let kind = if signed {
            ExtensionKind::Sign
        } else {
            ExtensionKind::Zero
        };
        let mut facts = vec![Extension::new(read, kind, width)];
        // The 32-bit `movsx` forms clear the bits above their sign.
        if width == 32 {
            facts.push(Extension::new(32, ExtensionKind::Zero, 64));
        }
        return Some(facts);
    }
    if matches!(opcode, AND32ri | AND64ri32) {
        if has_uses(cx, result(cx, operation, 1)) {
            return None;
        }
        let width = if opcode == AND32ri { 32 } else { 64 };
        let mask = int_property(cx, operation, "src2")? & ((1i128 << width) - 1);
        if mask == 0 || mask & (mask + 1) != 0 || (width == 64 && mask >= 1 << 31) {
            return None;
        }
        return Some(vec![Extension::new(
            128 - mask.leading_zeros(),
            ExtensionKind::Zero,
            64,
        )]);
    }
    None
}

/// Remove an extension whose operand is extended that way already, as far as the known facts go.
fn combine_redundant_extension(
    ctx: &mut CombineContext,
    cx: &mut Context,
    operation: OperationId,
) -> bool {
    let Some(guarantee) = extension_guarantee(cx, operation) else {
        return false;
    };
    let source = operand_value(cx, operation, 0);
    let facts = ctx.extensions.facts(cx, source);
    if !implies_all(&facts, &guarantee) {
        return false;
    }
    let value = result(cx, operation, 0);
    cx.replace_uses_with(value, Some(source));
    cx.invalidate_operation(operation);
    true
}

/// Read just the low byte or word instead of tying a dead-flags AND.
fn combine_mask(cx: &mut Context, operation: OperationId) -> bool {
    let Some(opcode) = opcode_of(cx, operation) else {
        return false;
    };
    if !matches!(opcode, AND32ri | AND64ri32 | AND32rr | AND64rr) {
        return false;
    }
    if has_uses(cx, result(cx, operation, 1)) {
        return false;
    }
    let mut source = operand_value(cx, operation, 0);
    let mask: Option<i128>;
    if matches!(opcode, AND32ri | AND64ri32) {
        mask = int_property(cx, operation, "src2");
    } else {
        let mut found = None;
        for index in [1usize, 0] {
            if let Some(constant) = owner_of(cx, operand_value(cx, operation, index))
                && matches!(opcode_of(cx, constant), Some(MOV32ri | MOV64ri | MOV64ri32))
            {
                found = Some(match property(cx, constant, "src") {
                    Some(PropValue::Int(n)) => Some(*n),
                    _ => None,
                });
                source = operand_value(cx, operation, 1 - index);
                break;
            }
        }
        mask = found.flatten();
    }
    let new_opcode = match mask {
        Some(255) => MOVZX32rr8,
        Some(65535) => MOVZX32rr16,
        _ => return false,
    };
    let block = cx.operation(operation).block.expect("a placed instruction");
    let built = MachineBuilder::new(new_opcode, block)
        .reg("src", Input::Now(source))
        .build(cx)
        .expect("a move");
    let value = result(cx, operation, 0);
    cx.replace_uses_with(value, Some(built.result("dst")));
    cx.invalidate_operation(operation);
    true
}

/// The register whose bits 8 to 15 the low byte of `value` holds: `value` shifts it right by 8,
/// without flags anyone reads, for one reader (LLVM's `srl_su`).
fn high_byte_source(cx: &Context, value: ValueId) -> Option<ValueId> {
    let shift = owner_of(cx, value)?;
    if !matches!(
        opcode_of(cx, shift),
        Some(SHR32ri | SHR64ri | SAR32ri | SAR64ri)
    ) || int_property(cx, shift, "src2") != Some(8)
        || cx.value(value).uses().len() != 1
        || has_uses(cx, result(cx, shift, 1))
    {
        return None;
    }
    Some(operand_value(cx, shift, 0))
}

/// `value`, or a copy of it where it arrives in a fixed register outside `class`.
fn in_class(cx: &mut Context, value: ValueId, class: RegisterClass, block: BlockId) -> ValueId {
    match &cx.value(value).ty {
        Type::Register(fixed) if !class.contains(fixed.register) => {
            MachineBuilder::new(MOV64rr, block)
                .reg("src", Input::Now(value))
                .build(cx)
                .expect("a copy")
                .result("dst")
        }
        _ => value,
    }
}

/// `movzbl %ah`: zero-extend the second byte of a register in place of shifting it down first.
fn combine_high_byte_extension(cx: &mut Context, operation: OperationId) -> bool {
    if opcode_of(cx, operation) != Some(MOVZX32rr8) {
        return false;
    }
    let shifted = operand_value(cx, operation, 0);
    let Some(source) = high_byte_source(cx, shifted) else {
        return false;
    };
    let block = cx.operation(operation).block.expect("a placed instruction");
    let built = MachineBuilder::new(MOVZX32rr8_NOREX, block)
        .high_byte("src", Input::Empty)
        .build(cx)
        .expect("a move");
    let copy = in_class(cx, source, CLS_GR64_ABCD, block);
    cx.set_operand(built.empty[0], Some(copy));
    let shift = owner_of(cx, shifted).expect("a shift");
    let value = result(cx, operation, 0);
    cx.replace_uses_with(value, Some(built.result("dst")));
    cx.invalidate_operation(operation);
    cx.invalidate_operation(shift);
    true
}

/// The frame-setup state a stack address of `operation` reads: its last operand.
pub(crate) fn frame_state_of(
    cx: &Context,
    operation: OperationId,
    constant: &Option<ConstantAddress>,
) -> Option<ValueId> {
    constant
        .as_ref()
        .filter(|c| c.relocation == Relocation::StackAddress)?;
    // The frame state is a state operand behind those the instruction itself reads; an access of
    // the stack without one ends in its address registers or its own state.
    let operands = cx.operation(operation).operands();
    let last = operands.len().checked_sub(1)?;
    let own_state = opcode_of(cx, operation).and_then(|opcode| {
        opcode
            .info()
            .operands()
            .iter()
            .find_map(|spec| match *spec {
                OperandSpec::ReadState { operand } => Some(usize::from(operand)),
                _ => None,
            })
    });
    if own_state == Some(last) {
        return None;
    }
    let value = cx.operand(operands[last]).value?;
    (cx.value(value).ty == Type::State).then_some(value)
}

/// The address of a store as builder input, with copies where `class` asks.
struct StoreAddress {
    constant: Option<ConstantAddress>,
    base: Option<ValueId>,
    index: Option<ValueId>,
    scale: u8,
    segment: Option<crate::x86::operands::Segment>,
    frame: Option<ValueId>,
}

fn store_address(cx: &Context, operation: OperationId) -> StoreAddress {
    access_address(cx, operation, "dst")
}

/// The address `name` of a memory instruction, as builder input.
fn access_address(cx: &Context, operation: OperationId, name: &str) -> StoreAddress {
    let address = memory_property(cx, operation, name)
        .expect("a store's address")
        .clone();
    let operand =
        |number: i32| (number >= 0).then(|| operand_value(cx, operation, number as usize));
    StoreAddress {
        constant: address.address.clone(),
        base: operand(address.base),
        index: operand(address.index),
        scale: address.scale,
        segment: address.segment,
        frame: frame_state_of(cx, operation, &address.address),
    }
}

/// `movb %ah, (addr)`: store the second byte of a register in place of shifting it down first.
fn combine_high_byte_store(cx: &mut Context, operation: OperationId, source: ValueId) -> bool {
    let Some(high) = high_byte_source(cx, source) else {
        return false;
    };
    let block = cx.operation(operation).block.expect("a placed instruction");
    let address = store_address(cx, operation);
    let state = operand_value(cx, operation, 0);
    let mut builder = MachineBuilder::new(MOV8mr_NOREX, block)
        .state(Input::Now(state))
        .high_byte("src", Input::Empty);
    let place =
        |value: Option<ValueId>| value.map_or((None, false), |_| (Some(Input::Empty), true));
    let (base_input, _) = place(address.base);
    let (index_input, _) = place(address.index);
    builder = builder.address(
        "dst",
        Address {
            constant: address.constant.clone(),
            base: base_input,
            index: index_input,
            scale: address.scale,
            segment: address.segment,
        },
    );
    if let Some(frame) = address.frame {
        builder = builder.frame_state(frame);
    }
    let built = builder.build(cx).expect("a store");
    // The copies come after the store, in the order of its operands.
    let mut empties = built.empty.iter();
    let high = in_class(cx, high, CLS_GR64_ABCD, block);
    cx.set_operand(*empties.next().expect("the source"), Some(high));
    if let Some(base) = address.base {
        let base = in_class(cx, base, CLS_GR64_NOREX, block);
        cx.set_operand(*empties.next().expect("the base"), Some(base));
    }
    if let Some(index) = address.index {
        let index = in_class(cx, index, CLS_GR64_NOREX, block);
        cx.set_operand(*empties.next().expect("the index"), Some(index));
    }
    let shift = owner_of(cx, source).expect("a shift");
    let old_state = result(cx, operation, 0);
    cx.replace_uses_with(old_state, built.state());
    cx.invalidate_operation(operation);
    cx.invalidate_operation(shift);
    true
}

/// Expose a displacement-only difference when a live CMP can share flags.
fn combine_compared_lea(cx: &mut Context, operation: OperationId) -> bool {
    let Some(opcode) = opcode_of(cx, operation) else {
        return false;
    };
    if !matches!(opcode, LEA32r | LEA64_32r | LEA64r) {
        return false;
    }
    let Some(address) = memory_property(cx, operation, "src").cloned() else {
        return false;
    };
    if cx.operation(operation).operands().len() != 1 || address.segment.is_some() {
        return false;
    }
    if !((address.base == 0 && address.index == -1)
        || (address.base == -1 && address.index == 0 && address.scale == 0))
    {
        return false;
    }
    let Some(constant) = address.address.clone() else {
        return false;
    };
    if constant.relocation != Relocation::Absolute
        || !matches!(constant.target, AddressTarget::None)
        || !(-(1i64 << 31)..(1i64 << 31)).contains(&constant.offset)
    {
        return false;
    }
    let wide = opcode == LEA64r;
    let source = operand_value(cx, operation, 0);
    let block = cx.operation(operation).block.expect("a placed instruction");
    let Some(comparison) = offset_comparison(cx, source, block, wide, constant.offset) else {
        return false;
    };
    let immediate = int_property(cx, comparison, "src2").expect("an immediate");
    let built = MachineBuilder::new(if wide { SUB64ri32 } else { SUB32ri }, block)
        .imm("src2", immediate)
        .reg("src1", Input::Now(source))
        .build(cx)
        .expect("a subtraction");
    let value = result(cx, operation, 0);
    cx.replace_uses_with(value, Some(built.result("dst")));
    cx.invalidate_operation(operation);
    true
}

/// Whether `comparison` is a CMP of the width whose flags are used and whose immediate is the
/// negated `offset` (Python `_compares_offset`).
fn compares_offset(cx: &Context, comparison: OperationId, wide: bool, offset: i64) -> bool {
    if opcode_of(cx, comparison) != Some(if wide { CMP64ri32 } else { CMP32ri })
        || !has_uses(cx, result(cx, comparison, 0))
    {
        return false;
    }
    let Some(immediate) = int_property(cx, comparison, "src2") else {
        return false;
    };
    if wide {
        // A 64-bit CMP sign-extends its 32-bit encoded immediate.
        let signed = (immediate + (1 << 31)).rem_euclid(1 << 32) - (1 << 31);
        return i128::from(offset) == -signed;
    }
    (i128::from(offset) + immediate) & ((1 << 32) - 1) == 0
}

/// The first use of `source` in its use list that is a comparison in `block` with the negated
/// `offset` ([`compares_offset`]), or None (Python `_offset_comparison`).
///
/// A value many offsets are taken from has many uses, each LEA in a block of its own: where the
/// block has fewer operations than `source` has uses, look among them. With at most one fitting
/// comparison that is the answer; with more, the use list decides which comes first.
fn offset_comparison(
    cx: &Context,
    source: ValueId,
    block: BlockId,
    wide: bool,
    offset: i64,
) -> Option<OperationId> {
    let uses = cx.value(source).uses();
    if cx.block(block).operations().len() < uses.len() {
        let mut found = cx.block(block).operations().iter().copied().filter(|&o| {
            compares_offset(cx, o, wide, offset)
                && cx
                    .operation(o)
                    .operands()
                    .iter()
                    .any(|&u| cx.operand(u).value == Some(source))
        });
        if let (first, None) = (found.next(), found.next()) {
            return first;
        }
    }
    uses.iter().find_map(|&use_| match cx.operand(use_).owner {
        OperandOwner::Operation(comparison)
            if cx.operation(comparison).block == Some(block)
                && compares_offset(cx, comparison, wide, offset) =>
        {
            Some(comparison)
        }
        _ => None,
    })
}

/// Discard unused upper bits and store a sole SETcc result directly.
fn combine_byte_store(cx: &mut Context, operation: OperationId) {
    let slot = cx.operation(operation).operands()[1];
    let mut source = cx.operand(slot).value.expect("a source");
    while let Some(extension) = owner_of(cx, source) {
        let is_extension = matches!(opcode_of(cx, extension), Some(op) if register_extension_of(op).is_some() || op == MOV32rr);
        if !is_extension {
            break;
        }
        source = operand_value(cx, extension, 0);
        cx.set_operand(slot, Some(source));
        if !has_uses(cx, result(cx, extension, 0)) {
            cx.invalidate_operation(extension);
        }
    }
    let setcc = owner_of(cx, source).filter(|&owner| {
        opcode_of(cx, owner) == Some(SETCCr)
            && cx.value(source).uses().len() == 1
            && cx.operation(owner).block == cx.operation(operation).block
    });
    let Some(setcc) = setcc else {
        combine_high_byte_store(cx, operation, source);
        return;
    };
    let cond = match property(cx, setcc, "cond") {
        Some(PropValue::Cond(cond)) => *cond,
        _ => CondCode::OVERFLOW,
    };
    let block = cx.operation(operation).block.expect("a placed instruction");
    let address = store_address(cx, operation);
    let state = operand_value(cx, operation, 0);
    let flags = operand_value(cx, setcc, 0);
    let mut builder = MachineBuilder::new(SETCCm, block)
        .cond("cond", cond)
        .state(Input::Now(state))
        .reg("eflags", Input::Now(flags))
        .address(
            "dst",
            Address {
                constant: address.constant.clone(),
                base: address.base.map(Input::Now),
                index: address.index.map(Input::Now),
                scale: address.scale,
                segment: address.segment,
            },
        );
    if let Some(frame) = address.frame {
        builder = builder.frame_state(frame);
    }
    let built = builder.build(cx).expect("a condition store");
    let old_state = result(cx, operation, 0);
    cx.replace_uses_with(old_state, built.state());
    cx.invalidate_operation(operation);
    cx.invalidate_operation(setcc);
}

/// Remove an ordinary store to a local stack object at a constant offset that writes a byte
/// outside the object: executing it would be undefined.
fn combine_out_of_bounds_store(
    cx: &mut Context,
    function: &MIFunction,
    operation: OperationId,
) -> bool {
    let Some(opcode) = opcode_of(cx, operation) else {
        return false;
    };
    if !is_full_store(opcode) {
        return false;
    }
    let Some(OperandSpec::Address { name, bits, .. }) = opcode
        .info()
        .operands()
        .iter()
        .copied()
        .find(|s| matches!(s, OperandSpec::Address { .. }))
    else {
        return false;
    };
    let Some(address) = memory_property(cx, operation, name) else {
        return false;
    };
    if address.base >= 0 || address.index >= 0 || address.segment.is_some() {
        return false;
    }
    let Some(constant) = &address.address else {
        return false;
    };
    let AddressTarget::FrameSlot(slot_name) = &constant.target else {
        return false;
    };
    let Some(slot) = function.stack_objects.iter().find(|s| &s.name == slot_name) else {
        return false;
    };
    // The argument areas belong to the ABI, and a pushed slot to the frame.
    if slot.incoming_offset.is_some()
        || slot.outgoing_offset.is_some()
        || slot.pushed.is_some()
        || (0..=slot.size_bytes as i64 - i64::from(bits) / 8).contains(&constant.offset)
    {
        return false;
    }
    let state = operand_value(cx, operation, 0);
    let old = result(cx, operation, 0);
    cx.replace_uses_with(old, Some(state));
    cx.invalidate_operation(operation);
    true
}

fn constraint_of(cx: &Context, operation: OperationId, number: usize) -> Option<ClassConstraint> {
    match cx
        .operation(operation)
        .properties::<OperationProperties>()?
        .operand_constraints
        .get(number)?
    {
        Some(Type::Class(class)) => Some(*class),
        _ => None,
    }
}

/// Whether the use reads a whole XMM register, untied, so that it can read the XMM register
/// inside a YMM one instead.
fn reads_low_half(cx: &Context, use_: crate::ir::OperandId) -> bool {
    let OperandOwner::Operation(owner) = cx.operand(use_).owner else {
        return false;
    };
    let Some(opcode) = opcode_of(cx, owner) else {
        return false;
    };
    let number = cx.operand(use_).number;
    constraint_of(cx, owner, number).is_some_and(|c| {
        c.class == CLS_VR128 && c.subregister.is_none() && !operand_is_tied(opcode, number)
    })
}

/// Let `use_` read the low 128 bits of the 256-bit `value` in place, or of the 512-bit one with
/// `wide_class` that of ZMM registers; one that reads the YMM register around its XMM value
/// (`x.vr128<in x.vr256>`) reads a 256-bit `value` whole and the low half of a 512-bit one.
fn read_low_half(
    cx: &mut Context,
    use_: crate::ir::OperandId,
    value: ValueId,
    wide_class: RegisterClass,
) {
    let OperandOwner::Operation(owner) = cx.operand(use_).owner else {
        return;
    };
    let number = cx.operand(use_).number;
    if let Some(properties) = cx.properties_mut::<OperationProperties>(owner)
        && let Some(Some(Type::Class(class))) = properties.operand_constraints.get_mut(number)
    {
        class.class = wide_class;
        if class.outer.is_none() {
            class.subregister = Some(sub_xmm);
        } else if wide_class != CLS_VR256 {
            assert_eq!(class.outer, Some(CLS_VR256));
            class.subregister = Some(sub_ymm);
        }
        class.outer = None;
    }
    cx.set_operand(use_, Some(value));
}

/// Whether `value` is the XMM result of a VEX instruction, which zeroes the upper half of the YMM
/// register around it, untied and read only whole.
fn zeroes_upper_half(cx: &Context, value: ValueId) -> bool {
    let Some(producer) = owner_of(cx, value) else {
        return false;
    };
    let Some(opcode) = opcode_of(cx, producer) else {
        return false;
    };
    let number = cx
        .operation(producer)
        .results()
        .iter()
        .position(|&r| r == value)
        .unwrap_or(0);
    opcode.info().asm.starts_with('v')
        && matches!(&cx.value(value).ty, Type::Class(c) if c.class == CLS_VR128 && c.subregister.is_none())
        && !result_is_tied(opcode, number)
}

/// Whether operand `number` reads a whole YMM register as it is.
fn whole_operand(cx: &Context, operation: OperationId, number: usize) -> bool {
    constraint_of(cx, operation, number)
        .is_some_and(|c| c.class == CLS_VR256 && c.subregister.is_none() && c.outer.is_none())
}

/// `vextracti128 $0`, or `vextractf128 $0` without AVX2, copies the low half of a YMM register out;
/// the instructions that read the copy read it in place. `vinserti128 $0` puts an XMM value into a zeroed YMM register; a VEX
/// instruction that computes the value zeroes the upper half anyway, so its result becomes the
/// 256-bit value.
fn combine_low_half(cx: &mut Context, operation: OperationId) {
    let Some(opcode) = opcode_of(cx, operation) else {
        return;
    };
    if [VEXTRACTI128rri, VEXTRACTF128rri].contains(&opcode)
        && int_property(cx, operation, "src2") == Some(0)
    {
        let source = operand_value(cx, operation, 0);
        for use_ in cx.value(result(cx, operation, 0)).uses().to_vec() {
            if reads_low_half(cx, use_) {
                read_low_half(cx, use_, source, CLS_VR256);
            }
        }
        return;
    }
    if opcode == VEXTRACTI32X4Zrri && int_property(cx, operation, "idx") == Some(0) {
        // The low quarter of a ZMM register, read in place from zmm0 to zmm15
        // (`x86/regalloc/evex.rs` admits the others where it can).
        let source = operand_value(cx, operation, 0);
        for use_ in cx.value(result(cx, operation, 0)).uses().to_vec() {
            if reads_low_half(cx, use_) {
                read_low_half(cx, use_, source, CLS_VR512_0_15);
            }
        }
        return;
    }
    if opcode == VINSERTI128rri && int_property(cx, operation, "src3") == Some(1) {
        // The upper half put back where it came from.
        let whole = operand_value(cx, operation, 0);
        let half = owner_of(cx, operand_value(cx, operation, 1));
        if let Some(half) = half
            && opcode_of(cx, half) == Some(VEXTRACTI128rri)
            && int_property(cx, half, "src2") == Some(1)
            && operand_value(cx, half, 0) == whole
            && whole_operand(cx, operation, 0)
        {
            let old = result(cx, operation, 0);
            cx.replace_uses_with(old, Some(whole));
            cx.invalidate_operation(operation);
        }
        return;
    }
    let (zero_op, wide_class) =
        if opcode == VINSERTI128rri && int_property(cx, operation, "src3") == Some(0) {
            (AVX_SET0, CLS_VR256)
        } else if opcode == VINSERTI32X4Zrri && int_property(cx, operation, "src3") == Some(0) {
            // The same of a ZMM register: a VEX instruction zeroes all of it above its XMM
            // result. Its XMM register is one of xmm0 to xmm15.
            (AVX512_512_SET0, CLS_VR512_0_15)
        } else {
            return;
        };
    let zero = owner_of(cx, operand_value(cx, operation, 0));
    let low = operand_value(cx, operation, 1);
    let is_zero = zero.is_some_and(|z| opcode_of(cx, z) == Some(zero_op));
    let all_read = cx.value(low).uses().iter().all(|&u| {
        reads_low_half(cx, u)
            || matches!(cx.operand(u).owner, OperandOwner::Operation(o) if o == operation)
    });
    if !(is_zero && zeroes_upper_half(cx, low) && all_read) {
        return;
    }
    for use_ in cx.value(low).uses().to_vec() {
        if !matches!(cx.operand(use_).owner, OperandOwner::Operation(o) if o == operation) {
            read_low_half(cx, use_, low, wide_class);
        }
    }
    if let Type::Class(class) = cx.value(low).ty.clone() {
        let mut class = class;
        class.class = wide_class;
        class.subregister = Some(sub_xmm);
        cx.set_value_type(low, Type::Class(class));
    }
    let old = result(cx, operation, 0);
    cx.replace_uses_with(old, Some(low));
    cx.invalidate_operation(operation);
}

/// The XMM loads of 8 and 4 bytes, with their stores and moves to a general register, and the
/// general register load and store of their width.
fn xmm_copy(opcode: Opcode) -> Option<([Opcode; 2], [Opcode; 2], Opcode, Opcode)> {
    if opcode == MOVSDrm || opcode == VMOVSDrm {
        Some((
            [MOVSDmr, VMOVSDmr],
            [MOVPQIto64rr, VMOVPQIto64rr],
            MOV64rm,
            MOV64mr,
        ))
    } else if opcode == MOVSSrm || opcode == VMOVSSrm {
        Some((
            [MOVSSmr, VMOVSSmr],
            [MOVPDI2DIrr, VMOVPDI2DIrr],
            MOV32rm,
            MOV32mr,
        ))
    } else {
        None
    }
}

/// The operand number of the register operand `name`.
fn register_operand(opcode: Opcode, name: &str) -> Option<usize> {
    opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::ReadRegister {
                name: n, operand, ..
            } if n == name => Some(usize::from(operand)),
            _ => None,
        })
}

/// The number of the state operand.
fn state_operand_number(opcode: Opcode) -> usize {
    opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::ReadState { operand } => Some(usize::from(operand)),
            _ => None,
        })
        .expect("a state operand")
}

fn address_input(address: &StoreAddress) -> Address {
    Address {
        constant: address.constant.clone(),
        base: address.base.map(Input::Now),
        index: address.index.map(Input::Now),
        scale: address.scale,
        segment: address.segment,
    }
}

/// `mov (src), %gpr` and `mov %gpr, (dst)` for a load into an XMM register that is only stored
/// and moved to a general register (Python `_combine_xmm_copy`): the copy of a small vector whose
/// bits are also an integer. The move to the general register then goes; without one the copy
/// stays in XMM, as cheap there. Generic MIR cannot do this as an integer load, since an integer
/// is poison where any of its bytes is while a vector store keeps the defined lanes. In registers
/// they are bits.
fn combine_xmm_copy(cx: &mut Context, operation: OperationId) -> bool {
    let Some(load_op) = opcode_of(cx, operation) else {
        return false;
    };
    let Some((store_ops, move_ops, load_gpr, store_gpr)) = xmm_copy(load_op) else {
        return false;
    };
    let value = result(cx, operation, 1);
    let mut stores = Vec::new();
    let mut moves = Vec::new();
    for &use_ in cx.value(value).uses() {
        let OperandOwner::Operation(user) = cx.operand(use_).owner else {
            return false;
        };
        let Some(op) = opcode_of(cx, user) else {
            return false;
        };
        if store_ops.contains(&op) {
            let number = register_operand(op, "src").expect("a stored register");
            if cx.operation(user).operands()[number] != use_ {
                return false;
            }
            stores.push(user);
        } else if move_ops.contains(&op) {
            moves.push(user);
        } else {
            return false;
        }
    }
    if moves.is_empty() {
        return false;
    }
    let block = cx.operation(operation).block.expect("a placed instruction");
    let address = access_address(cx, operation, "src");
    let state = operand_value(cx, operation, state_operand_number(load_op));
    let mut builder = MachineBuilder::new(load_gpr, block)
        .state(Input::Now(state))
        .address("src", address_input(&address));
    if let Some(frame) = address.frame {
        builder = builder.frame_state(frame);
    }
    let load = builder.build(cx).expect("a general register load");
    let word = load.result("dst");
    let old_state = result(cx, operation, 0);
    cx.replace_uses_with(old_state, load.state());
    for store in stores {
        let op = opcode_of(cx, store).expect("a store");
        let store_block = cx.operation(store).block.expect("a placed instruction");
        let address = store_address(cx, store);
        let state = operand_value(cx, store, state_operand_number(op));
        let mut builder = MachineBuilder::new(store_gpr, store_block)
            .state(Input::Now(state))
            .reg("src", Input::Now(word))
            .address("dst", address_input(&address));
        if let Some(frame) = address.frame {
            builder = builder.frame_state(frame);
        }
        let built = builder.build(cx).expect("a general register store");
        let old_state = result(cx, store, 0);
        cx.replace_uses_with(old_state, built.state());
        cx.invalidate_operation(store);
    }
    for mov in moves {
        let old = result(cx, mov, 0);
        cx.replace_uses_with(old, Some(word));
        cx.invalidate_operation(mov);
    }
    cx.invalidate_operation(operation);
    true
}

/// A tail call that passes its own target as an argument already has the
/// address in a register the epilogue leaves alone. Bypass the target copy.
fn combine_tail_target(cx: &mut Context, operation: OperationId) {
    let index = register_operand(TAILJMPr64, "dst").expect("a jump target");
    let operands = cx.operation(operation).operands();
    let target = operands[index];
    let Some(copy) = owner_of(cx, operand_value(cx, operation, index)) else {
        return;
    };
    if opcode_of(cx, copy) != Some(MOV64rr) {
        return;
    }
    let source = operand_value(cx, copy, 0);
    let constraints = &cx
        .operation(operation)
        .properties::<OperationProperties>()
        .expect("a tail jump")
        .operand_constraints;
    let fixed = operands
        .iter()
        .zip(constraints)
        .find_map(|(&operand, constraint)| {
            let Some(Type::Register(fixed)) = constraint else {
                return None;
            };
            (cx.operand(operand).value == Some(source)
                && fixed.subregister.is_none()
                && crate::x86::registers::CLS_GR64_TC.contains(fixed.register))
            .then_some(*fixed)
        });
    if let Some(fixed) = fixed {
        cx.properties_mut::<OperationProperties>(operation)
            .expect("a tail jump")
            .operand_constraints[index] = Some(Type::Register(fixed));
        cx.set_operand(target, Some(source));
    }
}

fn combine_operation(
    ctx: &mut CombineContext,
    cx: &mut Context,
    function: &MIFunction,
    operation: OperationId,
) {
    if is_removed(cx, operation) {
        // Removed by an earlier rewrite of this round.
        return;
    }
    let opcode = opcode_of(cx, operation);
    if opcode == Some(SUB32rr) {
        combine_sub32rr(ctx, cx, operation);
        return;
    }
    if opcode == Some(TAILJMPr64) {
        combine_tail_target(cx, operation);
        return;
    }
    if combine_out_of_bounds_store(cx, function, operation) {
        return;
    }
    if opcode == Some(MOV8mr) {
        combine_byte_store(cx, operation);
        return;
    }
    if combine_xmm_copy(cx, operation) {
        return;
    }
    if combine_redundant_extension(ctx, cx, operation) {
        return;
    }
    if combine_mask(cx, operation)
        || combine_high_byte_extension(cx, operation)
        || combine_compared_lea(cx, operation)
    {
        return;
    }
    combine_low_half(cx, operation);
    if is_removed(cx, operation) {
        return;
    }
    let unused = cx
        .operation(operation)
        .results()
        .iter()
        .all(|&r| !has_uses(cx, r));
    if unused
        && !cx.has_trait(operation, &Trait::Terminator)
        && !cx.has_trait(operation, &Trait::Keep)
    {
        cx.invalidate_operation(operation);
    }
}

fn combine_block(
    ctx: &mut CombineContext,
    cx: &mut Context,
    function: &MIFunction,
    block: BlockId,
) {
    // Three rounds, as Python does.
    for round in 0..3 {
        ctx.iteration = round;
        let roots = cx.block(block).operations().to_vec();
        for operation in block_rpo(cx, &roots) {
            combine_operation(ctx, cx, function, operation);
        }
    }
}

pub fn x86_combine(cx: &mut Context, function: &MIFunction) {
    let mut ctx = CombineContext {
        iteration: 0,
        extensions: KnownExtensions::new(x86_extension_rule),
    };
    for block in function.blocks(cx).to_vec() {
        combine_block(&mut ctx, cx, function, block);
    }
}
