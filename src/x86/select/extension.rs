//! What a register holds above the bits a value needs (Python's `x86/extension_analysis.py`):
//! zero or sign extension facts of selected values, and the casts they make free (`zext`, `sext`,
//! `trunc`).
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::{ClassConstraint, GenericOp, GenericProps, LlvmType, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::PropValue;
use crate::x86::registers::sub_32bit;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ExtensionKind {
    Zero,
    Sign,
}

/// Bits `bits` to `width - 1` are zero, or copies of bit `bits - 1`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Extension {
    pub bits: u32,
    pub kind: ExtensionKind,
    pub width: u32,
}

impl Extension {
    pub fn zero(bits: u32) -> Self {
        Self {
            bits,
            kind: ExtensionKind::Zero,
            width: 64,
        }
    }

    /// Whether this fact makes the bits from `bits` up to `width` zero or copies of bit
    /// `bits - 1`, as `kind` asks.
    pub fn implies(self, bits: u32, kind: ExtensionKind, width: u32) -> bool {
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

const EXTENSION_FACTS: &[(Opcode, u32, bool, u32)] = &[
    (MOVSX32rm16, 16, true, 32),
    (MOVSX32rm8, 8, true, 32),
    (MOVSX32rr16, 16, true, 32),
    (MOVSX32rr8, 8, true, 32),
    (MOVSX64rm16, 16, true, 64),
    (MOVSX64rm32, 32, true, 64),
    (MOVSX64rm8, 8, true, 64),
    (MOVSX64rr16, 16, true, 64),
    (MOVSX64rr32, 32, true, 64),
    (MOVSX64rr8, 8, true, 64),
    (MOVZX32rm16, 16, false, 64),
    (MOVZX32rm8, 8, false, 64),
    (MOVZX32rr16, 16, false, 64),
    (MOVZX32rr8, 8, false, 64),
    // The NOREX form can read a high byte. The result has eight bits, regardless of what is known
    // about the low byte of the source.
    (MOVZX32rr8_NOREX, 8, false, 64),
];
const REGISTER_EXTENSIONS: &[(Opcode, u32, bool, u32)] = &[
    (MOVSX32rr16, 16, true, 32),
    (MOVSX32rr8, 8, true, 32),
    (MOVSX64rr16, 16, true, 64),
    (MOVSX64rr32, 32, true, 64),
    (MOVSX64rr8, 8, true, 64),
    (MOVZX32rr16, 16, false, 64),
    (MOVZX32rr8, 8, false, 64),
];
const BITWISE: &[(Opcode, bool, u32)] = &[
    (AND32rr, true, 32),
    (AND64rr, true, 64),
    (OR32rr, false, 32),
    (OR64rr, false, 64),
    (XOR32rr, false, 32),
    (XOR64rr, false, 64),
];

const MOVMSK_LANES: &[(Opcode, u32)] = &[
    (MOVMSKPDrr, 2),
    (VMOVMSKPDrr, 2),
    (MOVMSKPSrr, 4),
    (VMOVMSKPSrr, 4),
    (VMOVMSKPDYrr, 4),
    (VMOVMSKPSYrr, 8),
    (PMOVMSKBrr, 16),
    (VPMOVMSKBrr, 16),
];
const EXTRACT_BITS: &[(Opcode, u32)] = &[
    (PEXTRBrri, 8),
    (VPEXTRBrri, 8),
    (PEXTRWrri, 16),
    (VPEXTRWrri, 16),
];

/// The fact of the constant `value`, as `width` bits.
fn constant_fact(value: i128, width: u32) -> Extension {
    let masked = value & ((1i128 << width) - 1);
    if masked < 1i128 << (width - 1) {
        return Extension::zero(128 - masked.leading_zeros());
    }
    // Negative as `width` bits: its sign is set from bit `bits - 1` on.
    let inverted = !masked & ((1i128 << width) - 1);
    Extension {
        bits: 128 - inverted.leading_zeros() + 1,
        kind: ExtensionKind::Sign,
        width,
    }
}

impl Selector<'_> {
    /// The facts about the register of a selected value.
    pub fn extension_facts(&mut self, value: ValueId) -> Vec<Extension> {
        if let Some(cached) = self.extension_cache.get(&value) {
            return cached.clone();
        }
        if self.extension_pending.contains(&value) {
            // A cycle: assume nothing.
            return Vec::new();
        }
        self.extension_pending.insert(value);
        // Block arguments are not inferred while the CFG is being built.
        let facts = match self.cx.value(value).owner {
            ValueProducer::Operation(operation) => self.extension_rule(value, operation),
            ValueProducer::Block(_) => Vec::new(),
        };
        self.extension_pending.remove(&value);
        self.extension_cache.insert(value, facts.clone());
        facts
    }

    pub fn is_extended(
        &mut self,
        value: ValueId,
        bits: u32,
        kind: ExtensionKind,
        width: u32,
    ) -> bool {
        self.extension_facts(value)
            .into_iter()
            .any(|fact| fact.implies(bits, kind, width))
    }

    /// The fewest bits a value is zero-extended from within `width`, if any.
    fn zero_bits(&mut self, value: Option<ValueId>, width: u32) -> Option<u32> {
        let value = value?;
        self.extension_facts(value)
            .into_iter()
            .filter(|f| f.kind == ExtensionKind::Zero && f.width >= width)
            .map(|f| f.bits)
            .min()
    }

    fn selected_operand(&self, operation: OperationId, index: usize) -> Option<ValueId> {
        let value = self
            .cx
            .operand(*self.cx.operation(operation).operands().get(index)?)
            .value?;
        matches!(self.cx.value(value).owner, ValueProducer::Operation(_)).then_some(value)
    }

    fn int_property(&self, operation: OperationId, name: &str) -> Option<i128> {
        let opcode = super::memory_opcode(self.cx, operation)?;
        let position = opcode
            .info()
            .properties()
            .iter()
            .position(|f| f.name == name)?;
        let properties = self
            .cx
            .operation(operation)
            .properties::<crate::mir::OperationProperties>()?;
        match properties.machine.get(position)? {
            PropValue::Int(value) => Some(*value),
            _ => None,
        }
    }

    /// Which x86 instructions leave the bits of a register above their value defined.
    fn extension_rule(&mut self, result: ValueId, operation: OperationId) -> Vec<Extension> {
        let Some(opcode) = super::memory_opcode(self.cx, operation) else {
            return Vec::new();
        };
        let is_first_result = self.cx.operation(operation).results().first() == Some(&result);
        let mut facts: Vec<Extension> = Vec::new();
        // Any write to a 32-bit register clears bits 32 to 63.
        let writes_32 = match &self.cx.value(result).ty {
            Type::Class(ClassConstraint {
                subregister: Some(s),
                ..
            }) => *s == sub_32bit,
            Type::Register(fixed) => fixed.subregister == Some(sub_32bit),
            _ => false,
        };
        if writes_32 {
            facts.push(Extension::zero(32));
        }
        if let Some(&(_, read, signed, width)) = EXTENSION_FACTS.iter().find(|(n, ..)| *n == opcode)
        {
            facts.push(Extension {
                bits: read,
                kind: if signed {
                    ExtensionKind::Sign
                } else {
                    ExtensionKind::Zero
                },
                width,
            });
        }
        if let Some(&(_, read, signed, width)) =
            REGISTER_EXTENSIONS.iter().find(|(n, ..)| *n == opcode)
        {
            let kind = if signed {
                ExtensionKind::Sign
            } else {
                ExtensionKind::Zero
            };
            if let Some(source) = self
                .cx
                .operation(operation)
                .operands()
                .first()
                .and_then(|&o| self.cx.operand(o).value)
            {
                for fact in self.extension_facts(source) {
                    // A fact within the bits read survives the extension.
                    if fact.bits < read
                        && fact.width >= read
                        && (fact.kind == kind || (signed && fact.kind == ExtensionKind::Zero))
                    {
                        facts.push(Extension {
                            bits: fact.bits,
                            kind: fact.kind,
                            width,
                        });
                    }
                }
            }
        } else if opcode == SETCCr {
            facts.push(Extension {
                bits: 1,
                kind: ExtensionKind::Zero,
                width: 8,
            });
        } else if let Some(&(_, conjunction, width)) = BITWISE
            .iter()
            .find(|(n, ..)| *n == opcode)
            .filter(|_| is_first_result)
        {
            let first = self.selected_operand(operation, 0);
            let second = self.selected_operand(operation, 1);
            let first = self.zero_bits(first, width);
            let second = self.zero_bits(second, width);
            if conjunction && (first.is_some() || second.is_some()) {
                facts.push(Extension::zero(
                    first.into_iter().chain(second).min().expect("one of them"),
                ));
            } else if !conjunction && let (Some(a), Some(b)) = (first, second) {
                facts.push(Extension::zero(a.max(b)));
            }
        } else if matches!(opcode, MOV32ri | MOV64ri32 | MOV64ri) {
            if let Some(value) = self.int_property(operation, "src") {
                facts.push(constant_fact(
                    value,
                    if opcode == MOV32ri { 32 } else { 64 },
                ));
            }
        } else if matches!(opcode, AND32ri | AND64ri32) && is_first_result {
            let width = if opcode == AND32ri { 32 } else { 64 };
            if let Some(src) = self.int_property(operation, "src2") {
                let mask = src & ((1i128 << width) - 1);
                if opcode == AND32ri || mask < 1i128 << 31 {
                    facts.push(Extension::zero(128 - mask.leading_zeros()));
                }
            }
        } else if matches!(opcode, SHR32ri | SHR64ri) && is_first_result {
            let width = if opcode == SHR32ri { 32 } else { 64 };
            let count = self
                .int_property(operation, "src2")
                .unwrap_or(0)
                .rem_euclid(i128::from(width)) as u32;
            let operand = self.selected_operand(operation, 0);
            let mut bits = self.zero_bits(operand, width);
            if let Some(b) = bits {
                bits = Some(b.saturating_sub(count));
            }
            if count != 0 && bits.is_none_or(|b| b > width - count) {
                bits = Some(width - count);
            }
            if let Some(b) = bits
                && b < width
            {
                facts.push(Extension::zero(b));
            }
        } else if matches!(opcode, SHL32ri | SHL64ri) && is_first_result {
            let width = if opcode == SHL32ri { 32 } else { 64 };
            let count = self
                .int_property(operation, "src2")
                .unwrap_or(0)
                .rem_euclid(i128::from(width)) as u32;
            let operand = self.selected_operand(operation, 0);
            if let Some(b) = self.zero_bits(operand, width)
                && b + count < width
            {
                facts.push(Extension::zero(b + count));
            }
        } else if matches!(opcode, LEA64_32r | LEA64r) {
            let width = if opcode == LEA64_32r { 32 } else { 64 };
            let properties = self
                .cx
                .operation(operation)
                .properties::<crate::mir::OperationProperties>()
                .cloned();
            if let Some(PropValue::Mem(address)) =
                properties.and_then(|p| p.machine.first().cloned())
                && let Some(bits) = self.lea_zero_bits(operation, &address, width)
                && bits < width
            {
                facts.push(Extension::zero(bits));
            }
        } else if matches!(opcode, CRC32r64r8 | CRC32r64m8 | CRC32r64r64 | CRC32r64m64)
            && self.cx.operation(operation).results().last() == Some(&result)
        {
            // The 64-bit CRC32 writes its 32-bit CRC zero-extended.
            facts.push(Extension::zero(32));
        } else if let Some(&(_, lanes)) = MOVMSK_LANES.iter().find(|(n, _)| *n == opcode) {
            facts.push(Extension::zero(lanes));
        } else if let Some(&(_, bits)) = EXTRACT_BITS.iter().find(|(n, _)| *n == opcode) {
            facts.push(Extension::zero(bits));
        } else if matches!(opcode, SAR32ri | SAR64ri) && is_first_result {
            let width = if opcode == SAR32ri { 32 } else { 64 };
            let count = self
                .int_property(operation, "src2")
                .unwrap_or(0)
                .rem_euclid(i128::from(width)) as u32;
            if count != 0 {
                facts.push(Extension {
                    bits: width - count,
                    kind: ExtensionKind::Sign,
                    width,
                });
            }
        }
        facts
    }

    /// Below how many bits the sum a LEA computes lies, where its terms are known zero-extended
    /// and its displacement is a small nonnegative number: each term is less than 2**bits of the
    /// widest, and each further term can carry one bit more. A scaled index alone moves its fact
    /// up, a sum of two narrow values gains a bit.
    fn lea_zero_bits(
        &mut self,
        operation: OperationId,
        address: &crate::x86::operands::AddressProps,
        width: u32,
    ) -> Option<u32> {
        if address.segment.is_some()
            || address.address.as_ref().is_some_and(|c| {
                c.target != crate::x86::operands::AddressTarget::None || c.offset < 0
            })
        {
            return None;
        }
        let mut terms: Vec<u32> = Vec::new();
        if address.base >= 0 {
            let operand = self.selected_operand(operation, address.base as usize);
            terms.push(self.zero_bits(operand, width)?);
        }
        if address.index >= 0 {
            let operand = self.selected_operand(operation, address.index as usize);
            terms.push(self.zero_bits(operand, width)? + u32::from(address.scale));
        }
        let offset = address.address.as_ref().map_or(0, |c| c.offset);
        if offset != 0 {
            terms.push(64 - (offset as u64).leading_zeros());
        }
        let widest = *terms.iter().max()?;
        Some(widest + terms.len() as u32 - 1)
    }

    // The casts.

    /// `source_value`, of `from_bits`, with the bits above it up to `to_bits` (32 or 64) made
    /// copies of its sign bit or zero.
    pub fn extended(
        &mut self,
        block: crate::ir::BlockId,
        source_value: ValueId,
        from_bits: u32,
        to_bits: u32,
        signed: bool,
    ) -> Result<ValueId> {
        let kind = if signed {
            ExtensionKind::Sign
        } else {
            ExtensionKind::Zero
        };
        let value = self
            .select_value_now(source_value)?
            .ok_or("cannot select a value to extend it")?;
        if self.is_extended(value, from_bits, kind, to_bits) {
            return Ok(value);
        }
        let opcode = match (from_bits, to_bits, signed) {
            (8, 32 | 64, false) => Some(MOVZX32rr8),
            (16, 32 | 64, false) => Some(MOVZX32rr16),
            (32, 64, false) => Some(MOV32rr),
            (8, 32, true) => Some(MOVSX32rr8),
            (16, 32, true) => Some(MOVSX32rr16),
            (8, 64, true) => Some(MOVSX64rr8),
            (16, 64, true) => Some(MOVSX64rr16),
            (32, 64, true) => Some(MOVSX64rr32),
            _ => None,
        };
        if let Some(opcode) = opcode {
            let built = MachineBuilder::new(opcode, block)
                .reg("src", value)
                .build(self.cx)?;
            return Ok(built.result("dst"));
        }
        if signed {
            // Shift the sign bit to the top of the register and back arithmetically.
            let (left, right) = if to_bits == 64 {
                (SHL64ri, SAR64ri)
            } else {
                (SHL32ri, SAR32ri)
            };
            let shift = i128::from(to_bits - from_bits);
            let shifted = MachineBuilder::new(left, block)
                .imm("src2", shift)
                .reg("src1", value)
                .build(self.cx)?;
            let result = MachineBuilder::new(right, block)
                .imm("src2", shift)
                .reg("src1", shifted.result("dst"))
                .build(self.cx)?;
            return Ok(result.result("dst"));
        }
        let mask = (1i128 << from_bits) - 1;
        if from_bits < 32 {
            // A 32-bit write clears the upper half as well.
            let built = MachineBuilder::new(AND32ri, block)
                .imm("src2", mask)
                .reg("src1", value)
                .build(self.cx)?;
            return Ok(built.result("dst"));
        }
        // Python makes the constant after the instruction that reads it.
        let built = MachineBuilder::new(AND64rr, block)
            .reg("src1", value)
            .reg("src2", Input::Empty)
            .build(self.cx)?;
        let constant = self.int_constant(&num_bigint::BigInt::from(mask), 64)?;
        self.cx.set_operand(built.empty[0], Some(constant));
        Ok(built.result("dst"))
    }

    /// `source_value` with its register zero from `from_bits` up to `width` bits at least, as a
    /// narrow store of it needs: a `setcc` byte as it is (Python's `_isel_zero_extended_to`).
    pub fn zero_extended_to(
        &mut self,
        block: crate::ir::BlockId,
        source_value: ValueId,
        from_bits: u32,
        width: u32,
    ) -> Result<ValueId> {
        let value = self
            .select_value_now(source_value)?
            .ok_or("cannot select a value to extend it")?;
        if self.is_extended(value, from_bits, ExtensionKind::Zero, width) {
            return Ok(value);
        }
        self.extended(block, source_value, from_bits, 32, false)
    }

    /// Whether the source selects to a value whose register is extended already, so that
    /// extending it is free. A load the extension could read from memory is left to do so.
    pub(super) fn already_extended(
        &mut self,
        source_value: ValueId,
        from_bits: u32,
        to_bits: u32,
        kind: ExtensionKind,
        consumer: OperationId,
    ) -> Result<bool> {
        let fold = Fold {
            hoist_consumer: Some(consumer),
            ..Fold::default()
        };
        if self
            .match_load_address_operand(source_value, &fold)?
            .is_some()
        {
            return Ok(false);
        }
        let Some(value) = self.select_value_now(source_value)? else {
            return Ok(false);
        };
        let width = if to_bits > 32 { 64 } else { 32 };
        Ok(self.is_extended(value, from_bits, kind, width))
    }

    /// Whether the `range` metadata of the operation defining `value` keeps it below
    /// `1 << bits`, unsigned.
    fn range_fits(&self, value: ValueId, bits: u32) -> bool {
        let Some(owner) = matchers::defining_op(self.cx, value) else {
            return false;
        };
        let Some(pairs) = matchers::range_bounds(self.cx, owner) else {
            return false;
        };
        !pairs.is_empty()
            && pairs.len() % 2 == 0
            && pairs
                .chunks(2)
                .all(|p| 0 <= p[0] && p[0] < p[1] && i128::from(p[1]) <= 1i128 << bits)
    }

    /// Whether `source_value` truncates a value that fits `from_bits` (the `nuw` flag or range
    /// metadata) in a register that is zero up to `to_bits`: then its zero extension is that
    /// register.
    fn zero_after_truncation(
        &mut self,
        source_value: ValueId,
        from_bits: u32,
        to_bits: u32,
    ) -> Result<bool> {
        if !matchers::matches(self.cx, source_value, &[GenericOp::Trunc]) {
            return Ok(false);
        }
        let truncation = matchers::defining_op(self.cx, source_value).expect("a truncation");
        let inner = matchers::input_value(self.cx, source_value, 0);
        let LlvmType::Integer(inner_bits) = matchers::value_type(self.cx, inner) else {
            return Ok(false);
        };
        let nuw = crate::mir::generic::Flags::keyword_bit("nuw").expect("nuw");
        let flagged = matches!(matchers::generic(self.cx, truncation), GenericProps::Cast(cast) if cast.flags.contains(nuw));
        if !(flagged || self.range_fits(inner, from_bits)) {
            return Ok(false);
        }
        if to_bits <= inner_bits
            || crate::isel::legalize::known_extended(self.cx, inner, false, to_bits)
        {
            return Ok(true);
        }
        let Some(value) = self.select_value_now(inner)? else {
            return Ok(false);
        };
        let width = if to_bits > 32 { 64 } else { 32 };
        Ok(self.is_extended(value, inner_bits, ExtensionKind::Zero, width))
    }

    /// A cast to memory when the source is a load nothing else reads, else a register move.
    pub(super) fn extension_move(
        &mut self,
        cast: OperationId,
        register: Opcode,
        memory: Opcode,
    ) -> Result<Selected> {
        let source = matchers::operand_value(self.cx, self.cx.operation(cast).operands()[0]);
        let block = self.parent(cast);
        // The cast reads nothing but the load, so it can take the load's place in front of a
        // store that follows it.
        let fold = Fold {
            hoist_consumer: Some(cast),
            ..Fold::default()
        };
        if let Some((load, address)) = self.match_load_address_operand(source, &fold)? {
            let state = self.state_input(load);
            let builder = MachineBuilder::new(memory, block).state(Input::Later(state));
            let builder = self.with_address(builder, "src", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
            return Ok(Selected::Value(built.result("dst")));
        }
        let built =
            self.build(MachineBuilder::new(register, block).reg("src", Input::Later(source)))?;
        Ok(Selected::Value(built.result("dst")))
    }

    pub(super) fn select_zext(&mut self, cast: OperationId) -> Result<Selected> {
        self.refuse_special_types(cast)?;
        let source = matchers::operand_value(self.cx, self.cx.operation(cast).operands()[0]);
        let result = matchers::result_value(self.cx, cast);
        let (LlvmType::Integer(from_bits), LlvmType::Integer(to_bits)) = (
            matchers::value_type(self.cx, source),
            matchers::value_type(self.cx, result),
        ) else {
            return Err("an extension of a non-integer".into());
        };
        if self.already_extended(source, from_bits, to_bits, ExtensionKind::Zero, cast)?
            || self.zero_after_truncation(source, from_bits, to_bits)?
            || crate::isel::generic_analysis::demanded_bits::demanded_low_bits(
                self.cx,
                result,
                crate::isel::generic_analysis::demanded_bits::DEMAND_DEPTH,
            ) <= from_bits
        {
            return Ok(Selected::Forward(source));
        }
        let pair = match (from_bits, to_bits) {
            (32, 64) => Some((MOV32rr, MOV32rm)),
            (16, 32 | 64) => Some((MOVZX32rr16, MOVZX32rm16)),
            (8, 16 | 32 | 64) => Some((MOVZX32rr8, MOVZX32rm8)),
            _ => None,
        };
        let Some((register, memory)) = pair else {
            if !(0 < from_bits && from_bits < to_bits && to_bits <= 64) {
                return Err(format!(
                    "No ZEXT conversion from i{from_bits} to i{to_bits}"
                ));
            }
            let register_bits = if to_bits <= 32 { 32 } else { 64 };
            let block = self.parent(cast);
            return Ok(Selected::Value(self.extended(
                block,
                source,
                from_bits,
                register_bits,
                false,
            )?));
        };
        self.extension_move(cast, register, memory)
    }

    pub(super) fn select_sext(&mut self, cast: OperationId) -> Result<Selected> {
        self.refuse_special_types(cast)?;
        let source = matchers::operand_value(self.cx, self.cx.operation(cast).operands()[0]);
        let result = matchers::result_value(self.cx, cast);
        let (LlvmType::Integer(from_bits), LlvmType::Integer(to_bits)) = (
            matchers::value_type(self.cx, source),
            matchers::value_type(self.cx, result),
        ) else {
            return Err("an extension of a non-integer".into());
        };
        if self.already_extended(source, from_bits, to_bits, ExtensionKind::Sign, cast)?
            || crate::isel::generic_analysis::demanded_bits::demanded_low_bits(
                self.cx,
                result,
                crate::isel::generic_analysis::demanded_bits::DEMAND_DEPTH,
            ) <= from_bits
        {
            return Ok(Selected::Forward(source));
        }
        if from_bits == 1
            && matches!(to_bits, 32 | 64)
            && matchers::matches(self.cx, source, &[GenericOp::Icmp])
            && self.cx.value_block(source) == self.cx.value_block(result)
            && self.cx.value(source).uses().len() == 1
        {
            let comparison = matchers::defining_op(self.cx, source).expect("a comparison");
            if let Some((flags, carry)) = self.carry_flags(comparison)? {
                let block = self.parent(cast);
                let opcode = if to_bits == 64 { SETB_C64r } else { SETB_C32r };
                let built = self
                    .build(MachineBuilder::new(opcode, block).reg("eflags", Input::Now(flags)))?;
                let mask = built.result("dst");
                if carry {
                    return Ok(Selected::Value(mask));
                }
                // Invert the zero/all-ones carry mask when CF has opposite polarity.
                let invert = if to_bits == 64 { XOR64ri32 } else { XOR32ri };
                let inverted = self.build(
                    MachineBuilder::new(invert, block)
                        .reg("src1", Input::Now(mask))
                        .imm("src2", -1),
                )?;
                return Ok(Selected::Value(inverted.result("dst")));
            }
        }
        let pair = match (from_bits, to_bits) {
            (32, 64) => Some((MOVSX64rr32, MOVSX64rm32)),
            (16, 64) => Some((MOVSX64rr16, MOVSX64rm16)),
            (16, 32) => Some((MOVSX32rr16, MOVSX32rm16)),
            (8, 64) => Some((MOVSX64rr8, MOVSX64rm8)),
            (8, 16 | 32) => Some((MOVSX32rr8, MOVSX32rm8)),
            _ => None,
        };
        let Some((register, memory)) = pair else {
            // GEP indices need not have a native integer width (notably i1): shift the sign bit
            // to the top of a register and back arithmetically.
            if !(0 < from_bits && from_bits < to_bits && to_bits <= 64) {
                return Err(format!(
                    "No SEXT conversion from i{from_bits} to i{to_bits}"
                ));
            }
            let bits = if to_bits > 32 { 64 } else { 32 };
            let (left, right) = if bits == 64 {
                (SHL64ri, SAR64ri)
            } else {
                (SHL32ri, SAR32ri)
            };
            let block = self.parent(cast);
            let shift = i128::from(bits - from_bits);
            let shifted = self.build(
                MachineBuilder::new(left, block)
                    .imm("src2", shift)
                    .reg("src1", Input::Later(source)),
            )?;
            let result = self.build(
                MachineBuilder::new(right, block)
                    .imm("src2", shift)
                    .reg("src1", shifted.result("dst")),
            )?;
            return Ok(Selected::Value(result.result("dst")));
        };
        self.extension_move(cast, register, memory)
    }

    pub(super) fn select_trunc(&mut self, cast: OperationId) -> Result<Selected> {
        self.refuse_special_types(cast)?;
        let source = matchers::operand_value(self.cx, self.cx.operation(cast).operands()[0]);
        Ok(Selected::Forward(source))
    }
}
