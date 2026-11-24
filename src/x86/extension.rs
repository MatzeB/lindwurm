//! Which x86 instructions leave the bits of a register above their value defined (Python
//! `x86/extension.py`, the tables from `x86/instruction_lists.py`). The rule for
//! `isel::extension`:
//!
//! - Any write to a 32-bit register clears bits 32 to 63.
//! - `movzx` extends from 8 or 16 bits with zeros, `movsx` with the sign; the 32-bit `movsx`
//!   forms sign-extend up to bit 31 only.
//! - `and` with a mask of low bits clears everything above the mask.
//! - A constant is extended from as few bits as it needs.
//! - Shifts and scaled-index `lea`s by constants move zero extensions; `sar` copies the sign.
//! - `movmsk` writes one bit per lane, `pextrb`/`pextrw` the lane's 8 or 16 bits.
//! - `setcc` writes 0 or 1 into the low byte.
//! - `and` of two values is zero where either is; `or` and `xor` where both are.

use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::isel::extension::{Extension, ExtensionKind, KnownExtensions};
use crate::mir::{Context, Type};
use crate::x86::instructions::*;
use crate::x86::operands::{AddressProps, PropValue};
use crate::x86::registers::sub_32bit;

use ExtensionKind::{Sign, Zero};

/// The extension instructions: the bits they read, whether they sign-extend, and the width up to
/// which they extend.
pub fn extension_of(opcode: Opcode) -> Option<(u32, bool, u32)> {
    Some(match opcode {
        MOVZX32rr8 | MOVZX32rm8 => (8, false, 64),
        MOVZX32rr16 | MOVZX32rm16 => (16, false, 64),
        MOVSX32rr8 | MOVSX32rm8 => (8, true, 32),
        MOVSX32rr16 | MOVSX32rm16 => (16, true, 32),
        MOVSX64rr8 | MOVSX64rm8 => (8, true, 64),
        MOVSX64rr16 | MOVSX64rm16 => (16, true, 64),
        MOVSX64rr32 | MOVSX64rm32 => (32, true, 64),
        _ => return None,
    })
}

/// The register forms among them.
pub fn register_extension_of(opcode: Opcode) -> Option<(u32, bool, u32)> {
    match opcode {
        MOVZX32rr8 | MOVZX32rr16 | MOVSX32rr8 | MOVSX32rr16 | MOVSX64rr8 | MOVSX64rr16
        | MOVSX64rr32 => extension_of(opcode),
        _ => None,
    }
}

/// `and`, `or` and `xor` of two registers: whether `and`, and the width.
fn bitwise_of(opcode: Opcode) -> Option<(bool, u32)> {
    Some(match opcode {
        AND32rr => (true, 32),
        AND64rr => (true, 64),
        OR32rr | XOR32rr => (false, 32),
        OR64rr | XOR64rr => (false, 64),
        _ => return None,
    })
}

fn movmsk_lanes(opcode: Opcode) -> Option<u32> {
    Some(match opcode {
        MOVMSKPDrr | VMOVMSKPDrr => 2,
        MOVMSKPSrr | VMOVMSKPSrr | VMOVMSKPDYrr => 4,
        VMOVMSKPSYrr => 8,
        PMOVMSKBrr | VPMOVMSKBrr => 16,
        _ => return None,
    })
}

fn extract_bits(opcode: Opcode) -> Option<u32> {
    Some(match opcode {
        PEXTRBrri | VPEXTRBrri => 8,
        PEXTRWrri | VPEXTRWrri => 16,
        _ => return None,
    })
}

/// The opcode of an operation, if it is an x86 instruction.
pub fn opcode_of(cx: &Context, operation: OperationId) -> Option<Opcode> {
    crate::mir::x86_instructions::instruction_of(cx, cx.operation(operation).name)
}

/// The value of the property `field` of an x86 instruction.
pub fn property<'a>(cx: &'a Context, operation: OperationId, field: &str) -> Option<&'a PropValue> {
    let opcode = opcode_of(cx, operation)?;
    let position = opcode
        .info()
        .properties()
        .iter()
        .position(|f| f.name == field)?;
    cx.operation(operation)
        .properties::<crate::mir::OperationProperties>()?
        .machine
        .get(position)
}

pub fn int_property(cx: &Context, operation: OperationId, field: &str) -> Option<i128> {
    match property(cx, operation, field)? {
        PropValue::Int(n) => Some(*n),
        _ => None,
    }
}

/// The address properties of the first address of an instruction.
pub fn memory_property<'a>(
    cx: &'a Context,
    operation: OperationId,
    field: &str,
) -> Option<&'a AddressProps> {
    match property(cx, operation, field)? {
        PropValue::Mem(address) => Some(address),
        _ => None,
    }
}

/// The fact of the constant `value`, as `width` bits.
fn constant(value: i128, width: u32) -> Extension {
    let mask = (1i128 << width) - 1;
    let value = value & mask;
    if value < 1i128 << (width - 1) {
        return Extension::new((128 - value.leading_zeros()).max(0), Zero, 64);
    }
    // Negative as `width` bits: its sign is set from bit `bits - 1` on.
    let inverted = !value & mask;
    Extension::new(128 - inverted.leading_zeros() + 1, Sign, width)
}

fn writes_32(cx: &Context, result: ValueId) -> bool {
    match &cx.value(result).ty {
        Type::Class(class) => class.subregister == Some(sub_32bit),
        Type::Register(fixed) => fixed.subregister == Some(sub_32bit),
        _ => false,
    }
}

/// The fewest bits a value is zero-extended from within `width`, if any.
fn zero_bits(
    cx: &Context,
    known: &mut KnownExtensions,
    value: Option<ValueId>,
    width: u32,
) -> Option<u32> {
    let value = value?;
    known
        .facts(cx, value)
        .iter()
        .filter(|f| f.kind == Zero && f.width >= width)
        .map(|f| f.bits)
        .min()
}

/// An operand of the operation that made `result`, if an operation made it.
fn operand(cx: &Context, result: ValueId, index: i32) -> Option<ValueId> {
    let ValueProducer::Operation(operation) = cx.value(result).owner else {
        return None;
    };
    let slot = *cx
        .operation(operation)
        .operands()
        .get(usize::try_from(index).ok()?)?;
    let value = cx.operand(slot).value?;
    matches!(cx.value(value).owner, ValueProducer::Operation(_)).then_some(value)
}

/// Whether `address` is just a scaled index register.
/// Below how many bits the sum a LEA computes lies, where its terms are known zero-extended and
/// its displacement is a small nonnegative number: each term is less than 2**bits of the widest,
/// and each further term can carry one bit more (Python `_lea_zero_bits`).
fn lea_zero_bits(
    cx: &Context,
    known: &mut KnownExtensions,
    result: ValueId,
    address: &AddressProps,
    width: u32,
) -> Option<u32> {
    if address.segment.is_some()
        || address.address.as_ref().is_some_and(|c| {
            !matches!(c.target, crate::x86::operands::AddressTarget::None) || c.offset < 0
        })
    {
        return None;
    }
    let mut terms: Vec<u32> = Vec::new();
    if address.base >= 0 {
        terms.push(zero_bits(
            cx,
            known,
            operand(cx, result, address.base),
            width,
        )?);
    }
    if address.index >= 0 {
        let bits = zero_bits(cx, known, operand(cx, result, address.index), width)?;
        terms.push(bits + u32::from(address.scale));
    }
    let offset = address.address.as_ref().map_or(0, |c| c.offset);
    if offset != 0 {
        terms.push(128 - (offset as i128).leading_zeros());
    }
    let widest = *terms.iter().max()?;
    Some(widest + terms.len() as u32 - 1)
}

pub fn x86_extension_rule(
    cx: &Context,
    result: ValueId,
    known: &mut KnownExtensions,
) -> Vec<Extension> {
    let ValueProducer::Operation(operation) = cx.value(result).owner else {
        return Vec::new();
    };
    let Some(opcode) = opcode_of(cx, operation) else {
        return Vec::new();
    };
    let mut facts: Vec<Extension> = Vec::new();
    if writes_32(cx, result) {
        facts.push(Extension::new(32, Zero, 64));
    }
    if let Some((read, signed, width)) = extension_of(opcode) {
        facts.push(Extension::new(
            read,
            if signed { Sign } else { Zero },
            width,
        ));
    }
    let first_result = cx.operation(operation).results().first() == Some(&result);
    if let Some((read, signed, width)) = register_extension_of(opcode) {
        let source = cx.operand(cx.operation(operation).operands()[0]).value;
        if let Some(source) = source {
            let kind = if signed { Sign } else { Zero };
            for fact in known.facts(cx, source) {
                // A fact within the bits read survives the extension.
                if fact.bits < read
                    && fact.width >= read
                    && (fact.kind == kind || (signed && fact.kind == Zero))
                {
                    facts.push(Extension::new(fact.bits, fact.kind, width));
                }
            }
        }
    } else if opcode == SETCCr {
        facts.push(Extension::new(1, Zero, 8));
    } else if let (Some((conjunction, width)), true) = (bitwise_of(opcode), first_result) {
        let first = zero_bits(cx, known, operand(cx, result, 0), width);
        let second = zero_bits(cx, known, operand(cx, result, 1), width);
        if conjunction && (first.is_some() || second.is_some()) {
            facts.push(Extension::new(
                first.into_iter().chain(second).min().expect("one"),
                Zero,
                64,
            ));
        } else if !conjunction && let (Some(first), Some(second)) = (first, second) {
            facts.push(Extension::new(first.max(second), Zero, 64));
        }
    } else if matches!(opcode, BEXTR64rr | BEXTR64rm) && {
        let results = cx.operation(operation).results();
        results.len() >= 2 && results[results.len() - 2] == result
    } {
        // BMI control uses two bytes, not a modulo-width shift count.
        if let Some(control) = operand(cx, result, 1)
            && let Some(owner) = crate::x86::access::owner_of(cx, control)
            && matches!(opcode_of(cx, owner), Some(MOV32ri | MOV64ri32 | MOV64ri))
            && let Some(value) = int_property(cx, owner, "src")
        {
            let start = (value & 255) as u32;
            let length = ((value >> 8) & 255) as u32;
            let bits = if start < 64 {
                length.min(64 - start)
            } else {
                0
            };
            if bits < 64 {
                facts.push(Extension::new(bits, Zero, 64));
            }
        }
    } else if matches!(opcode, MOV32ri | MOV64ri32 | MOV64ri) {
        if let Some(PropValue::Int(value)) = property(cx, operation, "src") {
            facts.push(constant(*value, if opcode == MOV32ri { 32 } else { 64 }));
        }
    } else if matches!(opcode, AND32ri | AND64ri32) && first_result {
        let width = if opcode == AND32ri { 32 } else { 64 };
        let mask = int_property(cx, operation, "src2").unwrap_or(0) & ((1i128 << width) - 1);
        if opcode == AND32ri || mask < 1 << 31 {
            facts.push(Extension::new(128 - mask.leading_zeros(), Zero, 64));
        }
    } else if matches!(opcode, SHR32ri | SHR64ri) && first_result {
        let width = if opcode == SHR32ri { 32 } else { 64 };
        let count = (int_property(cx, operation, "src2")
            .unwrap_or(0)
            .rem_euclid(i128::from(width))) as u32;
        let mut bits = zero_bits(cx, known, operand(cx, result, 0), width);
        if let Some(b) = bits {
            bits = Some(b.saturating_sub(count));
        }
        if count != 0 && bits.is_none_or(|b| b > width - count) {
            bits = Some(width - count);
        }
        if let Some(b) = bits
            && b < width
        {
            facts.push(Extension::new(b, Zero, 64));
        }
    } else if matches!(opcode, SHL32ri | SHL64ri) && first_result {
        let width = if opcode == SHL32ri { 32 } else { 64 };
        let count = (int_property(cx, operation, "src2")
            .unwrap_or(0)
            .rem_euclid(i128::from(width))) as u32;
        if let Some(b) = zero_bits(cx, known, operand(cx, result, 0), width)
            && b + count < width
        {
            facts.push(Extension::new(b + count, Zero, 64));
        }
    } else if matches!(opcode, LEA64_32r | LEA64r)
        && let Some(address) = memory_property(cx, operation, "src")
    {
        let address = address.clone();
        let width = if opcode == LEA64_32r { 32 } else { 64 };
        if let Some(b) = lea_zero_bits(cx, known, result, &address, width)
            && b < width
        {
            facts.push(Extension::new(b, Zero, 64));
        }
    } else if let Some(lanes) = movmsk_lanes(opcode) {
        facts.push(Extension::new(lanes, Zero, 64));
    } else if let Some(bits) = extract_bits(opcode) {
        facts.push(Extension::new(bits, Zero, 64));
    } else if matches!(opcode, SAR32ri | SAR64ri) && first_result {
        let width = if opcode == SAR32ri { 32 } else { 64 };
        let count = (int_property(cx, operation, "src2")
            .unwrap_or(0)
            .rem_euclid(i128::from(width))) as u32;
        if count != 0 {
            facts.push(Extension::new(width - count, Sign, width));
        }
    }
    facts
}
