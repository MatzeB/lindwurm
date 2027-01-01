//! The integer casts (`zext`, `sext`, `trunc`), which what the registers of selected values hold
//! above their bits (`x86/extension_analysis.rs`) makes free.
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
pub use crate::mir::ExtensionKind;
use crate::mir::{GenericOp, GenericProps, LlvmType};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;

impl Selector<'_> {
    /// Whether the register of a selected value is extended from `bits` to `width`, as `kind`
    /// asks.
    pub fn is_extended(
        &mut self,
        value: ValueId,
        bits: u32,
        kind: ExtensionKind,
        width: u32,
    ) -> bool {
        self.extensions
            .is_extended(self.cx, value, bits, kind, width)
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
                return self.carry_mask(cast, flags, carry, to_bits);
            }
        }
        if from_bits == 1 && matches!(to_bits, 32 | 64) {
            // Bit n of x as a mask, or its negation: BT; SBB r, r (and NOT).
            let private = |cx: &crate::mir::Context, bit: ValueId| {
                cx.value_block(bit) == cx.value_block(result) && cx.value(bit).uses().len() == 1
            };
            let (mut bit, mut carry) = (source, true);
            if matchers::matches(self.cx, bit, &[GenericOp::Xor])
                && private(self.cx, bit)
                && matchers::int_constant(self.cx, matchers::input_value(self.cx, bit, 1))
                    .is_some_and(|c| c.bit(0))
            {
                (bit, carry) = (matchers::input_value(self.cx, bit, 0), false);
            }
            if private(self.cx, bit)
                && let Some(by_count) = self.shifted_bit_by_count(bit)
            {
                let block = self.parent(cast);
                let flags = self.bit_test_by_count(block, by_count)?;
                return self.carry_mask(cast, flags, carry, to_bits);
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

    /// The carry of `flags` as a mask of `to_bits` zeros or ones, or its inverse where not `carry`.
    fn carry_mask(
        &mut self,
        cast: OperationId,
        flags: ValueId,
        carry: bool,
        to_bits: u32,
    ) -> Result<Selected> {
        let block = self.parent(cast);
        let opcode = if to_bits == 64 { SETB_C64r } else { SETB_C32r };
        let built =
            self.build(MachineBuilder::new(opcode, block).reg("eflags", Input::Now(flags)))?;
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
        Ok(Selected::Value(inverted.result("dst")))
    }

    pub(super) fn select_trunc(&mut self, cast: OperationId) -> Result<Selected> {
        self.refuse_special_types(cast)?;
        let result = matchers::result_value(self.cx, cast);
        if matchers::value_type(self.cx, result) == LlvmType::Integer(1)
            && let Some(by_count) = self.shifted_bit_by_count(result)
            && !self.bit_read_by_logic(result)
        {
            // Bit n of x as a boolean: `bt; setb`, not a shift by CL and a mask (`zero_or_one()`
            // knows the byte is 0 or 1). A shift alone where `and`, `or` or `xor` read it
            // (`bit_read_by_logic()`).
            let block = self.parent(cast);
            let flags = self.bit_test_by_count(block, by_count)?;
            return Ok(Selected::Value(if self.byte_boolean(result, 8) {
                self.setcc_byte(block, flags, CondCode::BELOW)?
            } else {
                self.setcc(block, flags, CondCode::BELOW)?
            }));
        }
        let source = matchers::operand_value(self.cx, self.cx.operation(cast).operands()[0]);
        Ok(Selected::Forward(source))
    }
}
