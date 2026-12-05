//! Funnel shifts and rotates (Python's `_isel_funnel_shift`, `_match_or_funnel_shift`,
//! `_match_funnel_shift_amount` and `_match_rotated_load`).
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{FixedRegister, GenericOp, OperationProperties, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::FeatureBMI2;
use crate::x86::instructions::*;
use crate::x86::registers::{Register, sub_8bit};

impl Selector<'_> {
    fn masked_count(&self, value: ValueId, mask: i128) -> Option<ValueId> {
        if !matchers::matches(self.cx, value, &[GenericOp::And]) {
            return None;
        }
        let and = matchers::defining_op(self.cx, value)?;
        let inputs = matchers::data_inputs(self.cx, and);
        if self.immediate_simple(inputs[0]) == Some(mask) {
            return Some(inputs[1]);
        }
        if self.immediate_simple(inputs[1]) == Some(mask) {
            return Some(inputs[0]);
        }
        None
    }

    fn negation_of(&self, value: ValueId) -> Option<ValueId> {
        if !matchers::matches(self.cx, value, &[GenericOp::Sub]) {
            return None;
        }
        let sub = matchers::defining_op(self.cx, value)?;
        let inputs = matchers::data_inputs(self.cx, sub);
        (self.immediate_simple(inputs[0]) == Some(0)).then_some(inputs[1])
    }

    /// The UB-safe shift-count forms InstCombine turns into fshl/fshr.
    fn funnel_shift_amount(
        &self,
        primary: ValueId,
        complement: ValueId,
        bits: u32,
        rotate: bool,
    ) -> Option<ValueId> {
        let (primary_imm, complement_imm) = (
            self.immediate_simple(primary),
            self.immediate_simple(complement),
        );
        if let (Some(p), Some(c)) = (primary_imm, complement_imm) {
            let width = i128::from(bits);
            return (0 <= p && p < width && 0 <= c && c < width && p + c == width)
                .then_some(primary);
        }
        if !rotate {
            return None;
        }
        let mask = i128::from(bits) - 1;
        let primary_masked = self.masked_count(primary, mask);
        if matchers::matches(self.cx, complement, &[GenericOp::Sub])
            && self.immediate_simple(matchers::input_value(self.cx, complement, 0))
                == Some(i128::from(bits))
            && matchers::input_value(self.cx, complement, 1) == primary
            && primary_masked.is_some()
        {
            return Some(primary);
        }
        let complement_masked = self.masked_count(complement, mask)?;
        let negated = self.negation_of(complement_masked)?;
        if negated == primary || primary_masked == Some(negated) {
            return Some(primary);
        }
        None
    }

    /// InstCombine's canonical opposite-shift funnel-shift idioms: `(left, first, second,
    /// count)`.
    pub(super) fn match_or_funnel_shift(
        &self,
        or: OperationId,
    ) -> Option<(bool, ValueId, ValueId, ValueId)> {
        let inputs = matchers::data_inputs(self.cx, or);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        if matchers::matches(self.cx, lhs, &[GenericOp::Lshr])
            && matchers::matches(self.cx, rhs, &[GenericOp::Shl])
        {
            std::mem::swap(&mut lhs, &mut rhs);
        }
        if !matchers::matches(self.cx, lhs, &[GenericOp::Shl])
            || !matchers::matches(self.cx, rhs, &[GenericOp::Lshr])
        {
            return None;
        }
        if self.cx.value(lhs).uses().len() != 1 || self.cx.value(rhs).uses().len() != 1 {
            return None;
        }
        let left_shift = matchers::data_inputs(self.cx, matchers::defining_op(self.cx, lhs)?);
        let right_shift = matchers::data_inputs(self.cx, matchers::defining_op(self.cx, rhs)?);
        let (first, left_count) = (left_shift[0], left_shift[1]);
        let (second, right_count) = (right_shift[0], right_shift[1]);
        let bits = self.gpr_bits(matchers::result_value(self.cx, or)).ok()?;
        if bits != 32 && bits != 64 {
            return None;
        }
        if let Some(count) =
            self.funnel_shift_amount(left_count, right_count, bits, first == second)
        {
            return Some((true, first, second, count));
        }
        if let Some(count) =
            self.funnel_shift_amount(right_count, left_count, bits, first == second)
        {
            return Some((false, first, second, count));
        }
        None
    }

    /// A load of `rotated` of the rotate's width that RORX reads from memory, volatile too.
    fn rotated_load(
        &mut self,
        source: OperationId,
        rotated: ValueId,
        bits: u32,
    ) -> Result<Option<(OperationId, super::address::AddressMatch)>> {
        let is_or = GenericOp::from_id(self.cx.opcode(source)) == Some(GenericOp::Or);
        let is_call = GenericOp::from_id(self.cx.opcode(source)) == Some(GenericOp::BuiltinCall);
        let input_state = if !is_or && is_call {
            Some(self.state_input(source))
        } else {
            None
        };
        let absorbed: Vec<OperationId> = if is_or {
            matchers::data_inputs(self.cx, source)
                .into_iter()
                .filter_map(|v| matchers::defining_op(self.cx, v))
                .collect()
        } else if input_state.is_some_and(|state| crate::mir::state::is_arbitrary(self.cx, state)) {
            vec![source]
        } else {
            return Ok(None);
        };
        let fold = Fold {
            hoist_consumer: Some(source),
            hoist_inputs: Some(vec![rotated]),
            preserve_volatile: true,
            absorbed,
        };
        let Some((load, address)) = self.match_load_address_operand(rotated, &fold)? else {
            return Ok(None);
        };
        let memory_bits = match matchers::generic(self.cx, load) {
            crate::mir::GenericProps::Load(l) => l.memory_bits.map_or(bits, |m| m as u32),
            _ => bits,
        };
        Ok((memory_bits == bits).then_some((load, address)))
    }

    /// `fshl`/`fshr`, using a rotate when both sources are equal.
    pub(super) fn funnel_shift(
        &mut self,
        source_value: OperationId,
        first: ValueId,
        second: ValueId,
        count: ValueId,
        left: bool,
    ) -> Result<ValueId> {
        let bits = self.gpr_bits(matchers::result_value(self.cx, source_value))?;
        let rotate = first == second;
        let rotates = match bits {
            8 => Some(((ROL8ri, ROL8rCL), (ROR8ri, ROR8rCL))),
            16 => Some(((ROL16ri, ROL16rCL), (ROR16ri, ROR16rCL))),
            32 => Some(((ROL32ri, ROL32rCL), (ROR32ri, ROR32rCL))),
            64 => Some(((ROL64ri, ROL64rCL), (ROR64ri, ROR64rCL))),
            _ => None,
        };
        let doubles = match bits {
            16 => Some(((SHLD16rri8, SHLD16rrCL), (SHRD16rri8, SHRD16rrCL))),
            32 => Some(((SHLD32rri8, SHLD32rrCL), (SHRD32rri8, SHRD32rrCL))),
            64 => Some(((SHLD64rri8, SHLD64rrCL), (SHRD64rri8, SHRD64rrCL))),
            _ => None,
        };
        if rotates.is_none() || (!rotate && doubles.is_none()) {
            return Err(format!("Funnel shift width not supported: i{bits}"));
        }
        let (immediate, variable) = if rotate {
            let r = rotates.expect("rotates");
            if left { r.0 } else { r.1 }
        } else {
            let d = doubles.expect("doubles");
            if left { d.0 } else { d.1 }
        };
        // SHLD shifts its first source left and fills its low bits from the second; SHRD shifts
        // its first source right and fills its high bits from the second.
        let (destination, source) = if left {
            (first, second)
        } else {
            (second, first)
        };
        let block = self.parent(source_value);
        if let Some(imm) = self.immediate_simple(count) {
            if rotate && bits >= 32 && self.policy.features.contains(FeatureBMI2) {
                // BMI2 has only a right rotate. Reverse a left rotate's count; RORX has no
                // destination tie or flag clobber, and reads a load of the rotated value.
                let amount = (if left { -imm } else { imm }).rem_euclid(i128::from(bits));
                if let Some((load, address)) = self.rotated_load(source_value, destination, bits)? {
                    let opcode = if bits == 32 { RORX32mi } else { RORX64mi };
                    let state = self.state_input(load);
                    let builder = MachineBuilder::new(opcode, block)
                        .state(Input::Later(state))
                        .imm("src2", amount);
                    let builder = self.with_address(builder, "src1", &address, false)?;
                    let built = self.build(builder)?;
                    self.map_state(
                        load,
                        Selected::Value(built.state().expect("the memory form's state")),
                    );
                    return Ok(built.result("dst"));
                }
                let opcode = if bits == 32 { RORX32ri } else { RORX64ri };
                let built = self.build(
                    MachineBuilder::new(opcode, block)
                        .imm("src2", amount)
                        .reg("src1", self.input_of(destination)),
                )?;
                return Ok(built.result("dst"));
            }
            let amount = imm.rem_euclid(i128::from(bits));
            let mut builder = MachineBuilder::new(immediate, block);
            builder = if rotate {
                builder.imm("src2", amount)
            } else {
                builder.imm("src3", amount)
            };
            builder = builder.reg("src1", self.input_of(destination));
            if !rotate {
                builder = builder.reg("src2", self.input_of(source));
            }
            return Ok(self.build(builder)?.result("dst"));
        }
        let mut builder = MachineBuilder::new(variable, block);
        let masks = bits == 16 && !rotate;
        builder = builder.reg(
            "cl",
            if masks {
                Input::Empty
            } else {
                self.input_of(count)
            },
        );
        builder = builder.reg("src1", self.input_of(destination));
        if !rotate {
            builder = builder.reg("src2", self.input_of(source));
        }
        let built = self.build(builder)?;
        if masks {
            // The count is modulo 16, but SHLD and SHRD take it modulo 32 and leave the result
            // undefined above 16, as llc masks it.
            let masked = self.build(
                MachineBuilder::new(AND32ri, block)
                    .reg("src1", self.input_of(count))
                    .imm("src2", 15),
            )?;
            self.cx
                .set_operand(built.empty[0], Some(masked.result("dst")));
        }
        // The count is read from CL, which is the low byte of RCX.
        let index = variable
            .info()
            .operands()
            .iter()
            .find_map(|spec| match spec {
                crate::x86::instructions::OperandSpec::ReadRegister {
                    operand,
                    constraint: crate::x86::instructions::Constraint::Register(r),
                    ..
                } if *r == crate::x86::registers::R_CL => Some(usize::from(*operand)),
                _ => None,
            })
            .expect("a shift by CL reads CL");
        let rcx = Register::by_text_name("rcx").expect("rcx");
        let properties = self
            .cx
            .properties_mut::<OperationProperties>(built.op)
            .expect("MIR properties");
        properties.operand_constraints[index] = Some(Type::Register(FixedRegister {
            register: rcx,
            subregister: Some(sub_8bit),
            early_clobber: false,
        }));
        Ok(built.result("dst"))
    }
}
