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

pub(super) fn swapped(predicate: Predicate) -> bool {
    matches!(
        predicate,
        Predicate::Olt | Predicate::Ole | Predicate::Ugt | Predicate::Uge
    )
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
        let Some(constant) = matchers::defining_op(self.cx, value) else {
            return Ok(false);
        };
        if GenericOp::from_id(self.cx.opcode(constant)) != Some(GenericOp::Fconst) {
            return Ok(false);
        }
        let GenericProps::FConst(c) = matchers::generic(self.cx, constant) else {
            return Ok(false);
        };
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
            other => {
                return Err(format!(
                    "Unsupported floating-point comparison of {other:?}"
                ));
            }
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
        let memory = if lhs == rhs {
            None
        } else {
            self.match_load_address_operand(rhs, &Fold::default())?
        };
        if let Some((load, address)) = memory {
            // Only the second operand can be in memory, and the predicate fixes which one that is.
            let opcode = if width == 32 { UCOMISSrm } else { UCOMISDrm };
            let state = self.state_input(load);
            let first = self.input_of(lhs);
            let builder = MachineBuilder::new(opcode, block)
                .state(Input::Later(state))
                .reg("src1", first);
            let builder = self.with_address(builder, "src2", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
            return Ok(built.result("eflags"));
        }
        let opcode = if width == 32 { UCOMISSrr } else { UCOMISDrr };
        let (first, second) = (self.input_of(lhs), self.input_of(rhs));
        Ok(self
            .build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", first)
                    .reg("src2", second),
            )?
            .result("eflags"))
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
        let GenericProps::Compare(props) = matchers::generic(self.cx, fcmp) else {
            return false;
        };
        let operand = matchers::data_inputs(self.cx, fcmp)[0];
        fcmp_condition(props.pred).is_some()
            && matchers::value_type(self.cx, operand) != LlvmType::X86Fp80
    }

    /// Whether `value` is an `fconst` of positive zero (all zero bits).
    fn positive_zero(&self, value: ValueId) -> bool {
        let Some(constant) = matchers::defining_op(self.cx, value) else {
            return false;
        };
        if GenericOp::from_id(self.cx.opcode(constant)) != Some(GenericOp::Fconst) {
            return false;
        }
        let GenericProps::FConst(c) = matchers::generic(self.cx, constant) else {
            return false;
        };
        let text = c.text.trim();
        text.strip_prefix("0x").is_some_and(|rest| {
            rest.split(['p', 'P'])
                .next()
                .is_some_and(|m| !m.is_empty() && m.chars().all(|c| c == '0' || c == '.'))
        })
    }

    /// An XMM select of scalar floating-point values on a same-width comparison: min/max, or a
    /// compare mask and logic. None for the GPR/CMOV lowering.
    pub(super) fn select_fp_select(&mut self, select: OperationId) -> Result<Option<Selected>> {
        use crate::mir::generic::Predicate as P;
        let result = matchers::result_value(self.cx, select);
        let result_type = matchers::value_type(self.cx, result);
        let inputs = matchers::data_inputs(self.cx, select);
        let (compare, true_value, false_value) = (inputs[0], inputs[1], inputs[2]);
        if !matchers::matches(self.cx, compare, &[GenericOp::Fcmp]) {
            return Ok(None);
        }
        let compare_type =
            matchers::value_type(self.cx, matchers::input_value(self.cx, compare, 0));
        if !matches!(compare_type, LlvmType::Float | LlvmType::Double) {
            return Ok(None);
        }
        let fcmp = matchers::defining_op(self.cx, compare).expect("a comparison");
        let GenericProps::Compare(props) = matchers::generic(self.cx, fcmp).clone() else {
            return Ok(None);
        };
        let single = result_type == LlvmType::Float;
        if matches!(props.pred, P::FcmpTrue | P::FcmpFalse) {
            let chosen = if props.pred == P::FcmpTrue {
                true_value
            } else {
                false_value
            };
            return Ok(Some(Selected::Value(
                self.select_value_now(chosen)?
                    .ok_or("cannot select the arm")?,
            )));
        }
        let block = self.parent(select);
        // Min/max of the two arms.
        if let Some((minimum, first, second)) =
            minmax_operands(self.cx, fcmp, true_value, false_value)
        {
            let opcode = match (single, minimum) {
                (true, true) => MINSSrr,
                (true, false) => MAXSSrr,
                (false, true) => MINSDrr,
                (false, false) => MAXSDrr,
            };
            let a = self
                .select_value_now(first)?
                .ok_or("cannot select an arm")?;
            let b = self
                .select_value_now(second)?
                .ok_or("cannot select an arm")?;
            let built = self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", Input::Now(a))
                    .reg("src2", Input::Now(b)),
            )?;
            return Ok(Some(Selected::Value(built.result("dst"))));
        }
        let avx = self
            .policy
            .features
            .contains(crate::x86::features::FeatureAVX);
        let (code, swap) = match props.pred {
            P::Oeq => (0, false),
            P::Olt => (1, false),
            P::Ole => (2, false),
            P::Uno => (3, false),
            P::Une => (4, false),
            P::Uge => (5, false),
            P::Ugt => (6, false),
            P::Ord => (7, false),
            P::Ogt => (1, true),
            P::Oge => (2, true),
            P::Ule => (5, true),
            P::Ult => (6, true),
            P::Ueq => (8, false),
            P::One => (12, false),
            _ => return Ok(None),
        };
        if code >= 8 && !avx {
            return Ok(None);
        }
        let compared = matchers::data_inputs(self.cx, fcmp);
        let (lhs, rhs) = if swap {
            (compared[1], compared[0])
        } else {
            (compared[0], compared[1])
        };
        // Legacy forms here; select_vex removes ties and chooses VEX forms.
        let opcode = if compare_type == LlvmType::Float {
            CMPSSrri
        } else {
            CMPSDrri
        };
        let (a, b) = (
            self.select_value_now(lhs)?
                .ok_or("cannot select a compared value")?,
            self.select_value_now(rhs)?
                .ok_or("cannot select a compared value")?,
        );
        let mask = self.build(
            MachineBuilder::new(opcode, block)
                .reg("src1", Input::Now(a))
                .reg("src2", Input::Now(b))
                .imm("cc", code),
        )?;
        let mut mask = mask.result("dst");
        if compare_type == LlvmType::Float && !single {
            // The float comparison defines only 32 mask bits. Duplicate them before a double
            // blend (or bitwise fallback) reads all low 64 bits.
            mask = self.vector_unary(block, PSHUFDri, "src1", mask, Some(0))?;
        }
        // A double mask already defines all bits a float selection reads.
        // Positive zero is all zero bits; negative zero must take the full path.
        if self.positive_zero(false_value) {
            let t = self
                .select_value_now(true_value)?
                .ok_or("cannot select an arm")?;
            let built = self.build(
                MachineBuilder::new(ANDPSrr, block)
                    .reg("src1", Input::Now(mask))
                    .reg("src2", Input::Now(t)),
            )?;
            return Ok(Some(Selected::Value(built.result("dst"))));
        }
        if self.positive_zero(true_value) {
            let f = self
                .select_value_now(false_value)?
                .ok_or("cannot select an arm")?;
            let built = self.build(
                MachineBuilder::new(ANDNPSrr, block)
                    .reg("src1", Input::Now(mask))
                    .reg("src2", Input::Now(f)),
            )?;
            return Ok(Some(Selected::Value(built.result("dst"))));
        }
        let first = self
            .select_value_now(false_value)?
            .ok_or("cannot select an arm")?;
        let second = self
            .select_value_now(true_value)?
            .ok_or("cannot select an arm")?;
        let sse41 = self
            .policy
            .features
            .contains(crate::x86::features::FeatureSSE41);
        if avx || sse41 {
            let built = if avx {
                let opcode = if single { VBLENDVPSrrr } else { VBLENDVPDrrr };
                self.build(
                    MachineBuilder::new(opcode, block)
                        .reg("src1", Input::Now(first))
                        .reg("src2", Input::Now(second))
                        .reg("src3", Input::Now(mask)),
                )?
            } else {
                let opcode = if single { BLENDVPSrr0 } else { BLENDVPDrr0 };
                self.build(
                    MachineBuilder::new(opcode, block)
                        .reg("xmm0", Input::Now(mask))
                        .reg("src1", Input::Now(first))
                        .reg("src2", Input::Now(second)),
                )?
            };
            return Ok(Some(Selected::Value(built.result("dst"))));
        }
        let selected = self.build(
            MachineBuilder::new(ANDPSrr, block)
                .reg("src1", Input::Now(mask))
                .reg("src2", Input::Now(second)),
        )?;
        let otherwise = self.build(
            MachineBuilder::new(ANDNPSrr, block)
                .reg("src1", Input::Now(mask))
                .reg("src2", Input::Now(first)),
        )?;
        let built = self.build(
            MachineBuilder::new(ORPSrr, block)
                .reg("src1", Input::Now(selected.result("dst")))
                .reg("src2", Input::Now(otherwise.result("dst"))),
        )?;
        Ok(Some(Selected::Value(built.result("dst"))))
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
            return Ok(Selected::Value(
                self.int_constant(&num_bigint::BigInt::from(value), 32)?,
            ));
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
        let builder = MachineBuilder::new(opcode, block)
            .cond("cond", condition)
            .reg("eflags", Input::Now(flags))
            .reg("src1", a)
            .reg("src2", b);
        Ok(self.build(builder)?.result("dst"))
    }
}

/// MIN or MAX and its ordered inputs for a select of `true_value` and `false_value` under the
/// comparison `compare`, or none for a different select (Python `fp_minmax.minmax_operands`).
///
/// MIN/MAX return their second input for unordered or equal operands. Only OLT, OGT, ULE and UGE
/// choose one arm for both cases; OLE/OGE and ULT/UGT would change NaN payloads or the sign of
/// zero for one of them.
pub(super) fn minmax_operands(
    cx: &crate::mir::Context,
    compare: crate::ir::OperationId,
    true_value: ValueId,
    false_value: ValueId,
) -> Option<(bool, ValueId, ValueId)> {
    use Predicate as P;
    let GenericProps::Compare(props) = matchers::generic(cx, compare) else {
        return None;
    };
    let swapped = match props.pred {
        P::Olt => P::Ogt,
        P::Ogt => P::Olt,
        P::Ule => P::Uge,
        P::Uge => P::Ule,
        _ => return None,
    };
    let compared = matchers::data_inputs(cx, compare);
    let (lhs, rhs) = (compared[0], compared[1]);
    let pred = if lhs == false_value && rhs == true_value {
        swapped
    } else if lhs != true_value || rhs != false_value {
        return None;
    } else {
        props.pred
    };
    let minimum = matches!(pred, P::Olt | P::Ule);
    if matches!(pred, P::Ule | P::Uge) {
        Some((minimum, false_value, true_value))
    } else {
        Some((minimum, true_value, false_value))
    }
}
