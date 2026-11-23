//! Tests that read flags a sequence computes (Python's `_isel_divisibility_flags`,
//! `_isel_subset_test` and `_isel_promoted_compare`).
use super::extension::ExtensionKind;
use super::fold::Fold;
use super::{Result, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::magic_division::divisibility_test;
use crate::isel::rewrite::matchers;
use crate::mir::GenericOp;
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::FeatureBMI;
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;
use num_bigint::BigInt;
use num_traits::ToPrimitive;

impl Selector<'_> {
    /// Multiply or add a modular constant, using an immediate when it fits.
    fn divisibility_constant(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
        constant: &BigInt,
        bits: u32,
        multiply: bool,
    ) -> Result<ValueId> {
        let signed = crate::isel::magic_division::signed_low_bits(constant, bits)
            .to_i128()
            .ok_or("a constant")?;
        let built = if bits == 32 || (-(1i128 << 31)..1i128 << 31).contains(&signed) {
            let opcode = match (multiply, bits == 32) {
                (true, true) => IMUL32rri,
                (true, false) => IMUL64rri32,
                (false, true) => ADD32ri,
                (false, false) => ADD64ri32,
            };
            self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", Input::Now(value))
                    .imm("src2", signed),
            )?
        } else {
            let opcode = if multiply { IMUL64rr } else { ADD64rr };
            let built = self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", Input::Now(value))
                    .reg("src2", Input::Empty),
            )?;
            let constant = self.int_constant(constant, bits)?;
            self.cx.set_operand(built.empty[0], Some(constant));
            built
        };
        Ok(built.result("dst"))
    }

    /// A private constant remainder tested for zero, without computing it.
    pub(super) fn divisibility_flags(
        &mut self,
        block: crate::ir::BlockId,
        comparison: OperationId,
        remainder: ValueId,
        bits: u32,
    ) -> Result<Option<ValueId>> {
        if (bits != 32 && bits != 64)
            || !matchers::matches(self.cx, remainder, &[GenericOp::Urem, GenericOp::Srem])
            || self.cx.value(remainder).uses().len() != 1
            || self.cx.value_block(remainder) != self.cx.operation(comparison).block
            || self.value_map.contains_key(&remainder)
        {
            return Ok(None);
        }
        let source = matchers::defining_op(self.cx, remainder).expect("a remainder");
        let inputs = matchers::data_inputs(self.cx, source);
        let (dividend, divisor) = (inputs[0], inputs[1]);
        let Some(mut constant) = self.immediate_simple(divisor) else {
            return Ok(None);
        };
        constant &= (1i128 << bits) - 1;
        let signed = matchers::matches(self.cx, remainder, &[GenericOp::Srem]);
        if signed && constant >> (bits - 1) != 0 {
            constant -= 1i128 << bits;
        }
        if constant.abs() < 2 || constant.abs().count_ones() == 1 {
            return Ok(None);
        }
        let Some(value) = self.select_value_now(dividend)? else {
            return Ok(None);
        };
        let plan = divisibility_test(&BigInt::from(constant), bits, signed);
        let mut value = self.divisibility_constant(block, value, &plan.inverse, bits, true)?;
        if plan.bias.to_i128() != Some(0) {
            value = self.divisibility_constant(block, value, &plan.bias, bits, false)?;
        }
        if plan.rotate != 0 {
            let opcode = if bits == 32 { ROR32ri } else { ROR64ri };
            let built = self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", Input::Now(value))
                    .imm("src2", i128::from(plan.rotate)),
            )?;
            value = built.result("dst");
        }
        self.builtin_state(source)?;
        let limit = plan.limit.to_i128().ok_or("a limit")?;
        let built = if bits == 32 || limit < 1i128 << 31 {
            let opcode = if bits == 32 { CMP32ri } else { CMP64ri32 };
            self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", Input::Now(value))
                    .imm("src2", limit),
            )?
        } else {
            let built = self.build(
                MachineBuilder::new(CMP64rr, block)
                    .reg("src1", Input::Now(value))
                    .reg("src2", Input::Empty),
            )?;
            let constant = self.int_constant(&plan.limit, bits)?;
            self.cx.set_operand(built.empty[0], Some(constant));
            built
        };
        Ok(Some(built.result("eflags")))
    }

    /// The flags of `(x & y) == y`, whether `y` has no bit outside `x`, as BMI's ANDN of `~x &
    /// y`, which is zero then.
    pub(super) fn subset_test(
        &mut self,
        block: crate::ir::BlockId,
        icmp: OperationId,
        lhs: ValueId,
        rhs: ValueId,
        bits: u32,
    ) -> Result<Option<ValueId>> {
        if !self.policy.features.contains(FeatureBMI) || (bits != 32 && bits != 64) {
            return Ok(None);
        }
        for (masked, subset) in [(lhs, rhs), (rhs, lhs)] {
            if !matchers::matches(self.cx, masked, &[GenericOp::And])
                || self.cx.value(masked).uses().len() != 1
                || self.cx.value_block(masked) != self.cx.operation(icmp).block
                || self.value_map.contains_key(&masked)
                || self.gpr_bits(masked).ok() != Some(bits)
            {
                continue;
            }
            let and = matchers::defining_op(self.cx, masked).expect("an and");
            let parts = matchers::data_inputs(self.cx, and);
            let other = if parts[1] == subset {
                parts[0]
            } else if parts[0] == subset {
                parts[1]
            } else {
                continue;
            };
            let opcode = if bits == 64 { ANDN64rr } else { ANDN32rr };
            let built = self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", self.input_of(other))
                    .reg("src2", self.input_of(subset)),
            )?;
            return Ok(Some(built.result("eflags")));
        }
        Ok(None)
    }

    /// A 16-bit `cmp` of `lhs` with an immediate that needs all 16 bits, as the 32-bit `cmp` of
    /// both extended, which has no length-changing prefix.
    pub(super) fn promoted_compare(
        &mut self,
        block: crate::ir::BlockId,
        lhs: ValueId,
        rhs: ValueId,
        ccode: CondCode,
        fold_loads: bool,
    ) -> Result<Option<ValueId>> {
        let Some(immediate) = self.immediate(rhs, 16) else {
            return Ok(None);
        };
        let signed_immediate = if immediate >> 15 != 0 {
            immediate - (1 << 16)
        } else {
            immediate
        };
        if (-128..128).contains(&signed_immediate) {
            return Ok(None);
        }
        if fold_loads
            && self
                .match_load_address_operand(lhs, &Fold::default())?
                .is_some()
        {
            return Ok(None);
        }
        let Some(value) = self.select_value_now(lhs)? else {
            return Ok(None);
        };
        let signed = super::compare::SIGN_CONDITIONS.contains(&ccode)
            || ((ccode == CondCode::EQUAL || ccode == CondCode::NOT_EQUAL)
                && self.is_extended(value, 16, ExtensionKind::Sign, 32));
        let extended = self.extended(block, lhs, 16, 32, signed)?;
        let operand = (if signed { signed_immediate } else { immediate }) & 0xFFFF_FFFF;
        let built = self.build(
            MachineBuilder::new(CMP32ri, block)
                .reg("src1", Input::Now(extended))
                .imm("src2", operand),
        )?;
        Ok(Some(built.result("eflags")))
    }
}
