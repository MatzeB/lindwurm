//! Tests that read flags a sequence computes (Python's `_isel_subset_test` and
//! `_isel_promoted_compare`).
use super::extension::ExtensionKind;
use super::fold::Fold;
use super::{Result, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::GenericOp;
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::FeatureBMI;
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;

impl Selector<'_> {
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

    /// A 16-bit `cmp` of `lhs` with an immediate (its 16 bits) that needs all 16 bits, as the
    /// 32-bit `cmp` of both extended, which has no length-changing prefix.
    pub(super) fn promoted_compare(
        &mut self,
        block: crate::ir::BlockId,
        lhs: ValueId,
        immediate: Option<i128>,
        ccode: CondCode,
        fold_loads: bool,
    ) -> Result<Option<ValueId>> {
        let Some(immediate) = immediate else {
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
