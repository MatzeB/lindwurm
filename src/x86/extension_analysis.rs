//! What a register holds above the bits a value needs, and which x86 instructions leave those
//! bits defined (Python's `x86/extension_analysis.py`, the tables from `x86/instruction_lists.py`).
//!
//! An [`Extension`] `{ bits, kind, width }` says that bits `bits` to `width - 1` of the register
//! are zero or copies of bit `bits - 1`. No fact means nothing is known. [`KnownExtensions`]
//! computes the facts of a value on demand and caches them; which instruction leaves which facts
//! is the target's rule for operation results, x86's [`x86_extension_rule`]. A cache is only
//! valid while the operations and the CFG it looked at stay the same.
//!
//! The rule for x86:
//!
//! - Any write to a 32-bit register clears bits 32 to 63.
//! - `movzx` extends from 8 or 16 bits with zeros, `movsx` with the sign; the 32-bit `movsx`
//!   forms sign-extend up to bit 31 only.
//! - `and` with a mask of low bits clears everything above the mask.
//! - A constant is extended from as few bits as it needs.
//! - A 32-bit integer product fits in the sum of its factors' unsigned bit widths. A sum needs
//!   at most one bit more than its widest input.
//! - Shifts and scaled-index `lea`s by constants move zero extensions; `sar` copies the sign.
//! - 64-bit `crc32` writes its 32-bit CRC zero-extended to 64 bits.
//! - `movmsk` writes one bit per lane, `pextrb`/`pextrw` the lane's 8 or 16 bits.
//! - `setcc` writes 0 or 1 into the low byte.
//! - `and` of two values is zero where either is; `or` and `xor` where both are.

use crate::hash::{HashMap, HashSet};
use crate::ir::{OperationId, ValueId, ValueProducer};
pub use crate::mir::ExtensionKind;
use crate::mir::{Context, Type};
use crate::x86::instructions::*;
use crate::x86::operands::{AddressProps, PropValue};
use crate::x86::registers::sub_32bit;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Extension {
    pub bits: u32,
    pub kind: ExtensionKind,
    pub width: u32,
}

impl Extension {
    pub fn new(bits: u32, kind: ExtensionKind, width: u32) -> Self {
        Self { bits, kind, width }
    }

    /// Whether this fact makes the bits from `bits` up to `width` zero or copies of bit
    /// `bits - 1`, as `kind` asks.
    pub fn implies(&self, bits: u32, kind: ExtensionKind, width: u32) -> bool {
        if self.width < width {
            return false;
        }
        if kind == ExtensionKind::Zero {
            return self.kind == ExtensionKind::Zero && self.bits <= bits;
        }
        // Zero from `b` bits is sign from any wider width: bit `b` is zero and so is everything
        // above.
        if self.kind == ExtensionKind::Zero {
            return self.bits < bits;
        }
        self.bits <= bits
    }
}

fn meet_one(a: Extension, b: Extension) -> Option<Extension> {
    let width = a.width.min(b.width);
    let (bits, kind) = if a.kind == b.kind {
        (a.bits.max(b.bits), a.kind)
    } else {
        let (zero, sign) = if a.kind == ExtensionKind::Zero {
            (a, b)
        } else {
            (b, a)
        };
        ((zero.bits + 1).max(sign.bits), ExtensionKind::Sign)
    };
    (bits < width).then_some(Extension { bits, kind, width })
}

/// The facts that hold for a value that is either `a` or `b`.
pub fn meet(a: &[Extension], b: &[Extension]) -> Vec<Extension> {
    let mut result = Vec::new();
    for &fact_a in a {
        for &fact_b in b {
            if let Some(fact) = meet_one(fact_a, fact_b)
                && !result.contains(&fact)
            {
                result.push(fact);
            }
        }
    }
    result
}

/// Whether every fact in `wanted` follows from one in `facts`.
pub fn implies_all(facts: &[Extension], wanted: &[Extension]) -> bool {
    wanted.iter().all(|want| {
        facts
            .iter()
            .any(|fact| fact.implies(want.bits, want.kind, want.width))
    })
}

/// The target's facts about the result of an operation; it may ask `known` about the operands.
pub type ExtensionRule = fn(&Context, ValueId, &mut KnownExtensions) -> Vec<Extension>;

pub struct KnownExtensions {
    rule: ExtensionRule,
    infer_block_arguments: bool,
    /// Transparent cycles of block arguments carry the facts of their entering definitions; an
    /// unseeded cycle establishes nothing. Off, the facts stop at cycles, which preserves the
    /// value boundaries of preallocation.
    infer_argument_cycles: bool,
    cache: HashMap<ValueId, Vec<Extension>>,
    pending: HashSet<ValueId>,
}

impl KnownExtensions {
    pub fn new(rule: ExtensionRule) -> Self {
        Self {
            rule,
            infer_block_arguments: true,
            infer_argument_cycles: false,
            cache: HashMap::default(),
            pending: HashSet::default(),
        }
    }

    /// Follow cycles of block arguments too (`infer_argument_cycles`).
    pub fn with_argument_cycles(mut self) -> Self {
        self.infer_argument_cycles = true;
        self
    }

    /// Establish nothing for block arguments: while a CFG is being built, even resolved incoming
    /// values cannot until every incoming edge exists (`infer_block_arguments=False`).
    pub fn without_block_arguments(mut self) -> Self {
        self.infer_block_arguments = false;
        self
    }

    /// Whether bits `bits` to `width - 1` of `value`'s register are known to be zero or copies
    /// of bit `bits - 1`, as `kind` asks.
    pub fn is_extended(
        &mut self,
        context: &Context,
        value: ValueId,
        bits: u32,
        kind: ExtensionKind,
        width: u32,
    ) -> bool {
        self.facts(context, value)
            .iter()
            .any(|fact| fact.implies(bits, kind, width))
    }

    pub fn facts(&mut self, context: &Context, value: ValueId) -> Vec<Extension> {
        if let Some(cached) = self.cache.get(&value) {
            return cached.clone();
        }
        if self.pending.contains(&value) {
            // A cycle through block arguments: assume nothing.
            return Vec::new();
        }
        self.pending.insert(value);
        let result = match context.value(value).owner {
            ValueProducer::Operation(_) => (self.rule)(context, value, self),
            ValueProducer::Block(_) => self.block_argument(context, value),
        };
        self.pending.remove(&value);
        self.cache.insert(value, result.clone());
        result
    }

    fn block_argument(&mut self, context: &Context, argument: ValueId) -> Vec<Extension> {
        if !self.infer_block_arguments {
            return Vec::new();
        }
        if self.infer_argument_cycles {
            return self.argument_graph(context, argument);
        }
        let ValueProducer::Block(block) = context.value(argument).owner else {
            return Vec::new();
        };
        let number = context
            .block(block)
            .arguments()
            .iter()
            .position(|&a| a == argument)
            .expect("an argument");
        let edges = context.block(block).incoming().to_vec();
        if edges.is_empty() {
            return Vec::new();
        }
        let mut result: Option<Vec<Extension>> = None;
        for edge in edges {
            let Some(&operand) = context.edge(edge).operands().get(number) else {
                return Vec::new();
            };
            // Not selected yet.
            let Some(incoming) = context.operand(operand).value else {
                return Vec::new();
            };
            let facts = self.facts(context, incoming);
            let merged = match &result {
                None => facts,
                Some(previous) => meet(previous, &facts),
            };
            if merged.is_empty() {
                return Vec::new();
            }
            result = Some(merged);
        }
        result.unwrap_or_default()
    }

    /// Follow forwarding arguments together: a backedge does not erase a fact established by
    /// every definition entering their cycle. Stop at operations, whose transfer rules establish
    /// or weaken register facts.
    fn argument_graph(&mut self, context: &Context, argument: ValueId) -> Vec<Extension> {
        let mut pending = vec![argument];
        let mut seen: HashSet<ValueId> = HashSet::default();
        let mut parents: HashMap<ValueId, HashSet<ValueId>> = HashMap::default();
        let mut anchored: HashSet<ValueId> = HashSet::default();
        let mut result: Option<Vec<Extension>> = None;
        while let Some(current) = pending.pop() {
            if !seen.insert(current) {
                continue;
            }
            let ValueProducer::Block(block) = context.value(current).owner else {
                panic!("a block argument");
            };
            let number = context
                .block(block)
                .arguments()
                .iter()
                .position(|&a| a == current)
                .expect("an argument");
            let edges = context.block(block).incoming().to_vec();
            if edges.is_empty() {
                return Vec::new();
            }
            for edge in edges {
                let Some(&operand) = context.edge(edge).operands().get(number) else {
                    return Vec::new();
                };
                // Not selected yet.
                let Some(incoming) = context.operand(operand).value else {
                    return Vec::new();
                };
                let cached = self.cache.get(&incoming).cloned();
                if matches!(context.value(incoming).owner, ValueProducer::Block(_))
                    && cached.is_none()
                {
                    parents.entry(incoming).or_default().insert(current);
                    pending.push(incoming);
                    continue;
                }
                let facts = match cached {
                    Some(cached) => cached,
                    None => self.facts(context, incoming),
                };
                let merged = match &result {
                    None => facts,
                    Some(previous) => meet(previous, &facts),
                };
                if merged.is_empty() {
                    return Vec::new();
                }
                result = Some(merged);
                anchored.insert(current);
            }
        }

        // Every contributing component needs a path to a real definition. A separate unseeded
        // cycle cannot borrow another input's guarantee.
        let mut pending: Vec<ValueId> = anchored.iter().copied().collect();
        while let Some(value) = pending.pop() {
            for &parent in parents.get(&value).into_iter().flatten() {
                if anchored.insert(parent) {
                    pending.push(parent);
                }
            }
        }
        if anchored != seen {
            return Vec::new();
        }
        result.unwrap_or_default()
    }
}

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
    cx.properties::<crate::mir::OperationProperties>(operation)?
        .fields()
        .get(position)
}

pub fn immediate_number(cx: &Context, operation: OperationId, field: &str) -> Option<i128> {
    property(cx, operation, field)
        .expect("missing immediate field")
        .immediate_number()
}

fn shift_count(cx: &Context, operation: OperationId, width: u32) -> Option<u32> {
    immediate_number(cx, operation, "src2").map(|n| n.rem_euclid(i128::from(width)) as u32)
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
        return Extension::new(128 - value.leading_zeros(), Zero, 64);
    }
    // Negative as `width` bits: its sign is set from bit `bits - 1` on.
    let inverted = !value & mask;
    Extension::new(128 - inverted.leading_zeros() + 1, Sign, width)
}

/// A 32-bit constraint alone does not imply a write. Inline asm can leave
/// a tied input untouched or write the whole register. A successful
/// cmpxchg leaves the accumulator untouched.
pub(super) fn writes_32(cx: &Context, result: ValueId) -> bool {
    let ValueProducer::Operation(operation) = cx.value(result).owner else {
        return false;
    };
    let narrow = match &cx.value(result).ty {
        Type::Class(class) => class.subregister == Some(sub_32bit),
        Type::Register(fixed) => fixed.subregister == Some(sub_32bit),
        _ => false,
    };
    narrow
        && !matches!(
            opcode_of(cx, operation),
            Some(INLINEASM | INLINEASM_BR | CMPXCHG32rm | CMPXCHG32rr | LCMPXCHG32)
        )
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
    } else if opcode == MOVZX32rr8_NOREX {
        // The NOREX form can read a high byte. The result has eight bits, regardless of what is
        // known about the low byte of the source.
        facts.push(Extension::new(8, Zero, 64));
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
            && let Some(value) = immediate_number(cx, owner, "src")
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
        if let Some(value) = immediate_number(cx, operation, "src") {
            facts.push(constant(value, if opcode == MOV32ri { 32 } else { 64 }));
        }
    } else if matches!(opcode, AND32ri | AND64ri32) && first_result {
        let width = if opcode == AND32ri { 32 } else { 64 };
        if let Some(mask) =
            immediate_number(cx, operation, "src2").map(|n| n & ((1i128 << width) - 1))
            && (opcode == AND32ri || mask < 1 << 31)
        {
            facts.push(Extension::new(128 - mask.leading_zeros(), Zero, 64));
        }
    } else if matches!(opcode, IMUL32rr | IMUL32rri | ADD32rr | ADD32ri) && first_result {
        let left = zero_bits(cx, known, operand(cx, result, 0), 32);
        let right = if matches!(opcode, IMUL32rri | ADD32ri) {
            immediate_number(cx, operation, "src2").map(|n| 128 - (n & 0xFFFF_FFFF).leading_zeros())
        } else {
            zero_bits(cx, known, operand(cx, result, 1), 32)
        };
        if let (Some(left), Some(right)) = (left, right) {
            let bits = if matches!(opcode, IMUL32rr | IMUL32rri) {
                left + right
            } else {
                left.max(right) + 1
            };
            if bits < 32 {
                facts.push(Extension::new(bits, Zero, 64));
            }
        }
    } else if matches!(opcode, SHR32ri | SHR64ri) && first_result {
        let width = if opcode == SHR32ri { 32 } else { 64 };
        // An unknown logical right shift preserves the high zeros.
        let count = shift_count(cx, operation, width).unwrap_or(0);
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
        if let Some(count) = shift_count(cx, operation, width)
            && let Some(b) = zero_bits(cx, known, operand(cx, result, 0), width)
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
    } else if matches!(opcode, CRC32r64r8 | CRC32r64m8 | CRC32r64r64 | CRC32r64m64)
        && cx.operation(operation).results().last() == Some(&result)
    {
        facts.push(Extension::new(32, Zero, 64));
    } else if let Some(lanes) = movmsk_lanes(opcode) {
        facts.push(Extension::new(lanes, Zero, 64));
    } else if let Some(bits) = extract_bits(opcode) {
        facts.push(Extension::new(bits, Zero, 64));
    } else if matches!(opcode, SAR32ri | SAR64ri) && first_result {
        let width = if opcode == SAR32ri { 32 } else { 64 };
        if let Some(count) = shift_count(cx, operation, width)
            && count != 0
        {
            facts.push(Extension::new(width - count, Sign, width));
        }
    }
    facts
}
