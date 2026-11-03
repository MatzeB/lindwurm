//! Floating-point comparisons (Python's `_isel_fcmp`, `_select_fcmp_flags` and the parity
//! conditions of `_setcc` and `_isel_select`): `ucomiss`/`ucomisd` and the flags they set.
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::generic::Predicate;
use crate::mir::{GenericOp, GenericProps, LlvmType};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;

/// The condition after `ucomiss`/`ucomisd` for each predicate, the operands swapped for those
/// in [`swapped`]: that makes every one a single test but `oeq` and `une`, which also look at
/// the parity flag.
pub fn fcmp_condition(predicate: Predicate) -> Option<CondCode> {
    Some(CondCode(match predicate {
        Predicate::Oeq => 0x34,
        Predicate::Ueq => 0x14,
        Predicate::One => 0x15,
        Predicate::Une => 0x35,
        Predicate::Ogt | Predicate::Olt => 0x17,
        Predicate::Oge | Predicate::Ole => 0x13,
        Predicate::Ult | Predicate::Ugt => 0x12,
        Predicate::Ule | Predicate::Uge => 0x16,
        Predicate::Ord => 0x1B,
        Predicate::Uno => 0x1A,
        _ => return None,
    }))
}

fn swapped(predicate: Predicate) -> bool {
    matches!(predicate, Predicate::Olt | Predicate::Ole | Predicate::Ugt | Predicate::Uge)
}

/// A condition with the parity flag as a test of the other flags, a test of the parity flag, and
/// whether both have to hold (or either).
pub fn parity_parts(condition: CondCode) -> (CondCode, CondCode, bool) {
    let rest = CondCode(condition.0 & !CondCode::FLOAT_PARITY);
    let negated = condition.0 & CondCode::NEGATED != 0;
    // FLOAT_UNORDERED (0x1A) and FLOAT_ORDERED (0x1B).
    let parity = CondCode(if negated { 0x1A } else { 0x1B });
    (rest, parity, !negated)
}

impl Selector<'_> {
    /// The flags of `ucomiss`/`ucomisd` for `fcmp`. Users in its block share them, as those of
    /// an integer comparison do: the first one's `ucomis` may have folded a load, which the
    /// others would load again.
    pub fn fcmp_flags(&mut self, fcmp: OperationId) -> Result<ValueId> {
        if !self.shares_flags(fcmp) {
            return self.select_fcmp_flags(fcmp);
        }
        if let Some(&(_, flags)) = self.shared_flags.get(&fcmp) {
            return Ok(flags);
        }
        let flags = self.select_fcmp_flags(fcmp)?;
        self.shared_flags.insert(fcmp, (CondCode(0), flags));
        Ok(flags)
    }

    /// Whether `value` is a floating-point constant known not to be a NaN.
    fn known_not_nan(&self, value: ValueId) -> Result<bool> {
        let Some(constant) = matchers::defining_op(self.cx, value) else { return Ok(false) };
        if GenericOp::from_id(self.cx.opcode(constant)) != Some(GenericOp::Fconst) {
            return Ok(false);
        }
        let GenericProps::FConst(c) = matchers::generic(self.cx, constant) else { return Ok(false) };
        let text = c.text.to_ascii_lowercase();
        if text.contains("nan") {
            return Ok(false);
        }
        if !text.trim_start_matches('-').starts_with("0x") || !text.contains('p') {
            return Err("an unrecognized floating-point constant".into());
        }
        // A hexadecimal float literal is finite.
        Ok(true)
    }

    fn select_fcmp_flags(&mut self, fcmp: OperationId) -> Result<ValueId> {
        let inputs = matchers::data_inputs(self.cx, fcmp);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        let width = match matchers::value_type(self.cx, lhs) {
            LlvmType::Float => 32,
            LlvmType::Double => 64,
            other => return Err(format!("Unsupported floating-point comparison of {other:?}")),
        };
        let block = self.parent(fcmp);
        let GenericProps::Compare(props) = matchers::generic(self.cx, fcmp).clone() else {
            return Err("a comparison without its predicate".into());
        };
        let predicate = props.pred;
        if matches!(predicate, Predicate::Ord | Predicate::Uno) {
            // Parity only tests whether either input is NaN. A known non-NaN constant
            // contributes nothing: compare the other input with itself rather than
            // materializing the constant.
            for (constant, other) in [(lhs, rhs), (rhs, lhs)] {
                if self.known_not_nan(constant)? {
                    lhs = other;
                    rhs = other;
                    break;
                }
            }
        }
        if swapped(predicate) {
            std::mem::swap(&mut lhs, &mut rhs);
        }
        // A self-compare needs one register value, never a second memory access.
        let memory = if lhs == rhs { None } else { self.match_load_address_operand(rhs, &Fold::default())? };
        if let Some((load, address)) = memory {
            // Only the second operand can be in memory, and the predicate fixes which one that is.
            let opcode = if width == 32 { UCOMISSrm } else { UCOMISDrm };
            let state = self.state_input(load);
            let first = self.input_of(lhs);
            let builder = MachineBuilder::new(opcode, block).state(Input::Later(state)).reg("src1", first);
            let builder = self.with_address(builder, "src2", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(load, Selected::Value(built.state().expect("the memory form's state")));
            return Ok(built.result("eflags"));
        }
        let opcode = if width == 32 { UCOMISSrr } else { UCOMISDrr };
        let (first, second) = (self.input_of(lhs), self.input_of(rhs));
        Ok(self.build(MachineBuilder::new(opcode, block).reg("src1", first).reg("src2", second))?.result("eflags"))
    }

    /// The condition and flags of a floating-point comparison used by a branch or a move.
    pub fn fcmp_condition_flags(&mut self, fcmp: OperationId) -> Result<(CondCode, ValueId)> {
        let GenericProps::Compare(props) = matchers::generic(self.cx, fcmp).clone() else {
            return Err("a comparison without its predicate".into());
        };
        let condition = fcmp_condition(props.pred).ok_or("a constant floating-point predicate")?;
        Ok((condition, self.fcmp_flags(fcmp)?))
    }

    /// Whether `fcmp` compares x87 values or has a constant predicate: the generic condition path
    /// does not take it.
    pub fn fcmp_uses_flags(&self, fcmp: OperationId) -> bool {
        let GenericProps::Compare(props) = matchers::generic(self.cx, fcmp) else { return false };
        let operand = matchers::data_inputs(self.cx, fcmp)[0];
        fcmp_condition(props.pred).is_some() && matchers::value_type(self.cx, operand) != LlvmType::X86Fp80
    }

    pub(super) fn select_fcmp(&mut self, fcmp: OperationId) -> Result<Selected> {
        let operand = matchers::data_inputs(self.cx, fcmp)[0];
        if matches!(matchers::value_type(self.cx, operand), LlvmType::X86Fp80) {
            return Err("x87 floating-point values are not selected yet".into());
        }
        let GenericProps::Compare(props) = matchers::generic(self.cx, fcmp).clone() else {
            return Err("a comparison without its predicate".into());
        };
        if matches!(props.pred, Predicate::FcmpFalse | Predicate::FcmpTrue) {
            let value = i128::from(props.pred == Predicate::FcmpTrue);
            return Ok(Selected::Value(self.int_constant(&num_bigint::BigInt::from(value), 32)?));
        }
        let block = self.parent(fcmp);
        let (condition, flags) = self.fcmp_condition_flags(fcmp)?;
        let result = matchers::result_value(self.cx, fcmp);
        if !condition.needs_parity() && self.byte_boolean(result, 8) {
            return Ok(Selected::Value(self.setcc_byte(block, flags, condition)?));
        }
        Ok(Selected::Value(self.setcc(block, flags, condition)?))
    }

    /// A conditional move on `condition` of the flags, `value` where it holds.
    pub fn cmov(
        &mut self,
        opcode: Opcode,
        block: crate::ir::BlockId,
        flags: ValueId,
        condition: CondCode,
        otherwise: ValueId,
        value: ValueId,
    ) -> Result<ValueId> {
        let (a, b) = (self.input_of(otherwise), self.input_of(value));
        let builder =
            MachineBuilder::new(opcode, block).cond("cond", condition).reg("eflags", Input::Now(flags)).reg("src1", a).reg("src2", b);
        Ok(self.build(builder)?.result("dst"))
    }
}
