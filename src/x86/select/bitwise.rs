//! `and`, `or` and `xor` (Python's `_isel_and`, `_isel_or`, `_isel_xor`, `_isel_bitwise`,
//! `_isel_byte_logic`).
//!
//! The BMI idioms (`andn`, `blsr`, `blsi`, `bzhi`, `bextr`), funnel shifts and rotates, and bit
//! scans have rules of their own that are not selected yet: where the CPU has the feature or the
//! shape matches, the rule reports it.
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, LlvmType};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::{FeatureBMI, FeatureBMI2};
use crate::x86::instructions::*;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Logic {
    And,
    Or,
    Xor,
}

impl Selector<'_> {
    fn bmi_features(&self) -> bool {
        self.policy.features.contains(FeatureBMI) || self.policy.features.contains(FeatureBMI2)
    }

    pub(super) fn select_and(&mut self, operation: OperationId) -> Result<Selected> {
        self.refuse_special_types(operation)?;
        if let Some(selected) = self.low_bit_mask_and(operation)? {
            return Ok(selected);
        }
        if self.policy.features.contains(FeatureBMI)
            && self.policy.features.contains(crate::x86::features::TuningFastBEXTR)
        {
            return Err("bextr of shifted masks is not selected yet".into());
        }
        let bits = self.operation_bits(operation)?;
        let inputs = matchers::data_inputs(self.cx, operation);
        let (lhs, rhs) = (inputs[0], inputs[1]);
        for (mask, source) in [(rhs, lhs), (lhs, rhs)] {
            if bits == 64 && self.immediate_simple(mask) == Some(0xFFFF_FFFF) {
                // The low half: a 32-bit move, which clears the rest.
                let block = self.parent(operation);
                let built = self.build(MachineBuilder::new(MOV32rr, block).reg("src", Input::Later(source)))?;
                return Ok(Selected::Value(built.result("dst")));
            }
        }
        if let Some(selected) = self.clear_lowest_bit(operation)? {
            return Ok(selected);
        }
        if let Some(selected) = self.lowest_bit(operation)? {
            return Ok(selected);
        }
        if let Some(selected) = self.and_not(operation)? {
            return Ok(selected);
        }
        self.bitwise(operation, Logic::And)
    }

    pub(super) fn select_or(&mut self, operation: OperationId) -> Result<Selected> {
        self.refuse_special_types(operation)?;
        if let Some((left, first, second, count)) = self.match_or_funnel_shift(operation) {
            return Ok(Selected::Value(self.funnel_shift(operation, first, second, count, left)?));
        }
        let disjoint = crate::mir::generic::Flags::keyword_bit("disjoint").expect("disjoint");
        let flagged = matches!(matchers::generic(self.cx, operation), GenericProps::BinOp(b) if b.flags.contains(disjoint));
        let result = matchers::result_value(self.cx, operation);
        if flagged && !self.byte_boolean(result, 8) {
            // Without common bits it adds, which an address can do untied.
            return self.add_sub(operation, false, true);
        }
        self.bitwise(operation, Logic::Or)
    }

    pub(super) fn select_xor(&mut self, operation: OperationId) -> Result<Selected> {
        self.refuse_special_types(operation)?;
        if let Some(selected) = self.bit_scan_index(operation)? {
            return Ok(selected);
        }
        if let Some(selected) = self.mask_to_lowest_bit(operation)? {
            return Ok(selected);
        }
        let inputs = matchers::data_inputs(self.cx, operation);
        let bits = self.operation_bits(operation)?;
        let (lhs, rhs) = (inputs[0], inputs[1]);
        if (bits == 32 || bits == 64)
            && let Some(constant) = self.immediate_simple(rhs)
            && constant & ((1i128 << bits) - 1) == (1i128 << bits) - 1
        {
            // `not`, which leaves the flags alone and takes no immediate.
            let opcode = if bits == 64 { NOT64r } else { NOT32r };
            let block = self.parent(operation);
            let built = self.build(MachineBuilder::new(opcode, block).reg("src1", Input::Later(lhs)))?;
            return Ok(Selected::Value(built.result("dst")));
        }
        self.bitwise(operation, Logic::Xor)
    }

    /// Whether `or` has the shape of InstCombine's canonical opposite-shift funnel-shift idioms.
    fn or_funnel_shift_shape(&self, operation: OperationId) -> Result<bool> {
        let inputs = matchers::data_inputs(self.cx, operation);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        if matchers::matches(self.cx, lhs, &[GenericOp::Lshr]) && matchers::matches(self.cx, rhs, &[GenericOp::Shl]) {
            std::mem::swap(&mut lhs, &mut rhs);
        }
        if !matchers::matches(self.cx, lhs, &[GenericOp::Shl]) || !matchers::matches(self.cx, rhs, &[GenericOp::Lshr]) {
            return Ok(false);
        }
        if self.cx.value(lhs).uses().len() != 1 || self.cx.value(rhs).uses().len() != 1 {
            return Ok(false);
        }
        let result = matchers::result_value(self.cx, operation);
        let bits = self.gpr_bits(result)?;
        // The shape is a pair of opposite shifts of a 32 or 64-bit value; whether the counts
        // complement each other is for the rule to decide.
        Ok(bits == 32 || bits == 64)
    }

    /// `and`/`or`/`xor` of booleans that are only read as bytes, on bytes.
    fn byte_logic(&mut self, operation: OperationId, logic: Logic) -> Result<Option<Selected>> {
        let result = matchers::result_value(self.cx, operation);
        if !self.byte_boolean(result, 8) {
            return Ok(None);
        }
        let (register, immediate) = match logic {
            Logic::And => (AND8rr, AND8ri),
            Logic::Or => (OR8rr, OR8ri),
            Logic::Xor => (XOR8rr, XOR8ri),
        };
        let inputs = matchers::data_inputs(self.cx, operation);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        if self.immediate_simple(lhs).is_some() {
            std::mem::swap(&mut lhs, &mut rhs);
        }
        let block = self.parent(operation);
        let builder = match self.immediate_simple(rhs) {
            Some(imm) => MachineBuilder::new(immediate, block).imm("src2", imm & 1).reg("src1", Input::Later(lhs)),
            None => MachineBuilder::new(register, block).reg("src1", Input::Later(lhs)).reg("src2", Input::Later(rhs)),
        };
        let built = self.build(builder)?;
        Ok(Some(Selected::Value(built.result("dst"))))
    }

    fn bitwise(&mut self, operation: OperationId, logic: Logic) -> Result<Selected> {
        if let Some(selected) = self.narrow_memory_binop(operation)? {
            return Ok(selected);
        }
        if let Some(selected) = self.byte_logic(operation, logic)? {
            return Ok(selected);
        }
        let inputs = matchers::data_inputs(self.cx, operation);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        let block = self.parent(operation);
        let bits = self.operation_bits(operation)?;
        let wide = if bits <= 32 {
            false
        } else if bits <= 64 {
            true
        } else {
            return Err("Bitwise operation width not supported".into());
        };
        let name = match logic {
            Logic::And => "AND",
            Logic::Or => "OR",
            Logic::Xor => "XOR",
        };
        let opcode = |suffix: &str| {
            let spelled = format!("{name}{}{suffix}", if wide { "64" } else { "32" });
            Opcode::by_name(&spelled).unwrap_or_else(|| panic!("no instruction {spelled}"))
        };
        let (immediate, memory, register) =
            (opcode(if wide { "ri32" } else { "ri" }), opcode("rm"), opcode("rr"));
        let imm = self.arithmetic_immediate(rhs);
        // A memory operand would be read at the instruction's width, past the end of a narrow
        // value.
        let result = matchers::result_value(self.cx, operation);
        let fold = imm.is_none() && matches!(self.gpr_bits(result)?, 32 | 64);
        let mut matched = if fold { self.match_load_address_operand(rhs, &super::fold::Fold::default())? } else { None };
        if matched.is_none() && fold {
            // These commute: either operand may be the one read from memory.
            matched = self.match_load_address_operand(lhs, &super::fold::Fold::default())?;
            if matched.is_some() {
                std::mem::swap(&mut lhs, &mut rhs);
            }
        }
        if let Some(imm) = imm {
            let built = self.build(MachineBuilder::new(immediate, block).imm("src2", imm).reg("src1", Input::Later(lhs)))?;
            return Ok(Selected::Value(built.result("dst")));
        }
        if let Some((load, address)) = matched {
            let state = self.state_input(load);
            let builder = MachineBuilder::new(memory, block).state(Input::Later(state)).reg("src1", Input::Later(lhs));
            let builder = self.with_address(builder, "src2", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(load, Selected::Value(built.state().expect("the memory form's state")));
            return Ok(Selected::Value(built.result("dst")));
        }
        let builder = MachineBuilder::new(register, block).reg("src1", Input::Later(lhs)).reg("src2", Input::Later(rhs));
        let built = self.build(builder)?;
        Ok(Selected::Value(built.result("dst")))
    }
}

#[allow(dead_code)]
fn unused(_: ValueId, _: LlvmType) {}
