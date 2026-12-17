//! Carry flags of comparisons and `adc`/`sbb` on them (Python's `_add_carry_flags`,
//! `_carry_flags`, `_fcmp_carry_flags` and `_isel_carry_arithmetic`).
use super::{Result, Selected, Selector};
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::generic::Predicate;
use crate::mir::{GenericOp, GenericProps};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::{CondCode, PropValue};

impl Selector<'_> {
    /// The carry out of an addition, which C computes by comparing the sum with an operand: `a +
    /// b <u a`, `a >u a + b`, and their negations, as the carry flag of the `add` that computes
    /// the sum. The comparison then costs nothing, and an `x + zext(carry)` after it becomes
    /// `adc` on that flag.
    pub(super) fn add_carry_flags(
        &mut self,
        lhs: ValueId,
        rhs: ValueId,
        ccode: CondCode,
        bits: u32,
    ) -> Result<Option<(CondCode, ValueId)>> {
        let (total, operand, carry_set) =
            if ccode == CondCode::BELOW || ccode == CondCode::ABOVE_EQUAL {
                (lhs, rhs, ccode == CondCode::BELOW)
            } else if ccode == CondCode::ABOVE || ccode == CondCode::BELOW_EQUAL {
                (rhs, lhs, ccode == CondCode::ABOVE)
            } else {
                return Ok(None);
            };
        if !matchers::matches(self.cx, total, &[GenericOp::Add]) {
            return Ok(None);
        }
        let add = matchers::defining_op(self.cx, total).expect("an add");
        let inputs = matchers::data_inputs(self.cx, add);
        if !(self.same_operand(operand, inputs[0]) || self.same_operand(operand, inputs[1])) {
            return Ok(None);
        }
        // A stored sum need not exist in a register when CF is its only other observation.
        let mut flags = self.read_modify_write_flags(total)?;
        if flags.is_none() {
            flags = self.reuse_flags(total, bits, ccode, true)?;
        }
        let Some(flags) = flags else { return Ok(None) };
        Ok(Some((
            if carry_set {
                CondCode::BELOW
            } else {
                CondCode::ABOVE_EQUAL
            },
            flags,
        )))
    }

    /// The flags of `ucomiss`/`ucomisd` for `fcmp` where the carry alone says its outcome, and
    /// whether it is set when the comparison holds.
    fn fcmp_carry_flags(&mut self, fcmp: OperationId) -> Result<Option<(ValueId, bool)>> {
        let GenericProps::Compare(props) = matchers::generic(self.cx, fcmp).clone() else {
            return Ok(None);
        };
        let carry = match super::fcmp::fcmp_condition(props.pred) {
            Some(CondCode(0x13)) => false,
            Some(CondCode(0x12)) => true,
            _ => return Ok(None),
        };
        Ok(Some((self.fcmp_flags(fcmp)?, carry)))
    }

    /// Flags whose carry says the outcome of `icmp`, and whether it is set when the comparison
    /// holds; none for a comparison the carry cannot say.
    pub(super) fn carry_flags(&mut self, icmp: OperationId) -> Result<Option<(ValueId, bool)>> {
        if GenericOp::from_id(self.cx.opcode(icmp)) == Some(GenericOp::Fcmp) {
            return self.fcmp_carry_flags(icmp);
        }
        let GenericProps::Compare(props) = matchers::generic(self.cx, icmp).clone() else {
            return Ok(None);
        };
        let pred = props.pred;
        let inputs = matchers::data_inputs(self.cx, icmp);
        let (lhs, rhs) = (inputs[0], inputs[1]);
        let bits = self.gpr_bits(lhs)?;
        let constant = self.immediate_simple(rhs);
        let unsigned = matches!(pred, Predicate::Ult | Predicate::Uge);
        if self.immediate_simple(lhs).is_some() || (unsigned && constant == Some(0)) {
            // Not canonical, or constant, in which case LLVM folds it.
            return Ok(None);
        }
        if unsigned {
            let (ccode, flags) = self.icmp_flags(icmp, false)?;
            return Ok(Some((flags, ccode == CondCode::BELOW)));
        }
        if !matches!(bits, 8 | 16 | 32 | 64) {
            return Ok(None);
        }
        let result = matchers::result_value(self.cx, icmp);
        let users = self.cx.value(result).uses().to_vec();
        let fold_loads = users.len() == 1
            && matches!(self.cx.operand(users[0]).owner, OperandOwner::Operation(user)
                if self.cx.operation(user).block == self.cx.operation(icmp).block);
        let block = self.parent(icmp);
        let mask = (1i128 << bits) - 1;
        if matches!(pred, Predicate::Ugt | Predicate::Ule) && constant.is_none() {
            let operands = self.match_flag_operands(rhs, lhs, bits, fold_loads, false)?;
            let flags = self.emit_flag_operation(block, false, bits, operands)?;
            return Ok(Some((flags, pred == Predicate::Ugt)));
        }
        let (next_constant, carry);
        if matches!(pred, Predicate::Ugt | Predicate::Ule) {
            let constant = constant.expect("a constant");
            if constant & mask == mask {
                return Ok(None);
            }
            next_constant = (constant & mask) + 1;
            carry = pred == Predicate::Ule;
        } else if matches!(pred, Predicate::Eq | Predicate::Ne) && constant == Some(0) {
            next_constant = 1;
            carry = pred == Predicate::Eq;
        } else {
            return Ok(None);
        }
        let mut next_constant = next_constant;
        if bits == 64 {
            if next_constant >= 1 << 63 {
                next_constant -= 1 << 64;
            }
            if !(-(1i128 << 31)..1i128 << 31).contains(&next_constant) {
                // Compare against a register when the shifted bound needs one. A shared
                // comparison can keep its original flags and use SETcc rather than materialize a
                // second bound and compare again.
                if users.len() != 1 {
                    return Ok(None);
                }
                let built = self.build(
                    MachineBuilder::new(CMP64rr, block)
                        .reg("src1", Input::Later(lhs))
                        .reg("src2", Input::Empty),
                )?;
                let bound = self.int_constant(&next_constant.into(), 64)?;
                self.cx.set_operand(built.empty[0], Some(bound));
                return Ok(Some((built.result("eflags"), carry)));
            }
        }
        if bits == 16
            && self.policy.promote_imm16_compares
            && let Some(flags) =
                self.promoted_compare(block, lhs, Some(next_constant), CondCode::BELOW, fold_loads)?
        {
            return Ok(Some((flags, carry)));
        }
        let matched = if fold_loads {
            self.match_load_address_operand(lhs, &super::fold::Fold::default())?
        } else {
            None
        };
        let operands = match matched {
            Some((load, address)) => super::compare::FlagOperands {
                form: "mi",
                immediate: Some(PropValue::Int(next_constant)),
                load: Some(load),
                address: Some(address),
                ..Default::default()
            },
            None => super::compare::FlagOperands {
                form: "ri",
                first: Some(lhs),
                immediate: Some(PropValue::Int(next_constant)),
                ..Default::default()
            },
        };
        let flags = self.emit_flag_operation(block, false, bits, operands)?;
        Ok(Some((flags, carry)))
    }

    /// The operands of the sum (difference) `value` for an `adc` (`sbb`) to compute with the
    /// carry it adds (takes away): one nothing else reads, of its block and width, not selected
    /// yet, whose operands are no carry terms themselves. A constant goes second.
    fn fused_carry_operands(
        &self,
        value: ValueId,
        subtract: bool,
        bits: u32,
    ) -> Option<(ValueId, ValueId)> {
        let name = if subtract {
            GenericOp::Sub
        } else {
            GenericOp::Add
        };
        if !matchers::matches(self.cx, value, &[name]) || self.cx.value(value).uses().len() != 1 {
            return None;
        }
        let inner = matchers::defining_op(self.cx, value)?;
        if self.value_map.contains_key(&value) || self.operation_bits(inner).ok()? != bits {
            return None;
        }
        let inputs = matchers::data_inputs(self.cx, inner);
        let (mut x, mut y) = (inputs[0], inputs[1]);
        if self.match_carry_term_public(x).is_some() || self.match_carry_term_public(y).is_some() {
            return None;
        }
        if self.arithmetic_immediate(x).is_some() {
            if subtract {
                return None;
            }
            std::mem::swap(&mut x, &mut y);
        }
        Some((x, y))
    }

    /// `a + zext(cmp)` and its relatives as `adc`/`sbb` of an immediate on the flags of the
    /// comparison, rather than `setcc`, `movzx` and `add`.
    pub(super) fn carry_arithmetic(
        &mut self,
        operation: OperationId,
        subtract: bool,
    ) -> Result<Option<Selected>> {
        let bits = self.operation_bits(operation)?;
        if bits != 32 && bits != 64 {
            return Ok(None);
        }
        let inputs = matchers::data_inputs(self.cx, operation);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        let mut term = self.schedulable_carry_term_public(lhs, rhs);
        if term.is_none() && !subtract {
            std::mem::swap(&mut lhs, &mut rhs);
            term = self.schedulable_carry_term_public(lhs, rhs);
        }
        let Some((icmp, sign)) = term else {
            return Ok(None);
        };
        let Some((flags, carry)) = self.carry_flags(icmp)? else {
            return Ok(None);
        };
        let adds = (sign < 0) == subtract;
        let (immediate, add_carry) = if carry { (0, adds) } else { (-1, !adds) };
        let block = self.parent(operation);
        if carry
            && sign > 0
            && let Some((x, y)) = self.fused_carry_operands(lhs, subtract, bits)
        {
            let (register, immediate_form) = match (subtract, bits == 64) {
                (true, true) => (SBB64rr, SBB64ri32),
                (true, false) => (SBB32rr, SBB32ri),
                (false, true) => (ADC64rr, ADC64ri32),
                (false, false) => (ADC32rr, ADC32ri),
            };
            let imm = self.arithmetic_immediate(y);
            let opcode = if imm.is_none() {
                register
            } else {
                immediate_form
            };
            let mut builder = MachineBuilder::new(opcode, block)
                .reg("eflags", Input::Now(flags))
                .reg("src1", self.input_of(x));
            builder = match imm {
                Some(imm) => builder.imm("src2", imm),
                None => builder.reg("src2", self.input_of(y)),
            };
            return Ok(Some(Selected::Value(self.build(builder)?.result("dst"))));
        }
        let opcode = match (bits == 64, add_carry) {
            (true, true) => ADC64ri32,
            (true, false) => SBB64ri32,
            (false, true) => ADC32ri,
            (false, false) => SBB32ri,
        };
        let builder = MachineBuilder::new(opcode, block)
            .reg("eflags", Input::Now(flags))
            .reg("src1", self.input_of(lhs))
            .imm("src2", immediate);
        Ok(Some(Selected::Value(self.build(builder)?.result("dst"))))
    }
}
