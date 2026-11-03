//! Shifts (Python's `_isel_shift`, `_isel_shl`, `_isel_lshr`, `_isel_ashr`).
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::OperationId;
use crate::isel::rewrite::matchers;
use crate::mir::{ClassConstraint, FixedRegister, GenericOp, LlvmType, OperationProperties, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::FeatureBMI2;
use crate::x86::instructions::*;
use crate::x86::registers::{Register, sub_8bit};

#[derive(Clone, Copy, PartialEq, Eq)]
enum Shift {
    Left,
    LogicalRight,
    ArithmeticRight,
}

impl Selector<'_> {
    pub(super) fn select_shl(&mut self, shift: OperationId) -> Result<Selected> {
        self.shift(shift, Shift::Left)
    }

    pub(super) fn select_lshr(&mut self, shift: OperationId) -> Result<Selected> {
        self.refuse_special_types(shift)?;
        if self.policy.features.contains(FeatureBMI2) && self.low_bits_by_shifts_shape(shift)? {
            return Err("low bits by shifts as bzhi are not selected yet".into());
        }
        self.shift(shift, Shift::LogicalRight)
    }

    pub(super) fn select_ashr(&mut self, shift: OperationId) -> Result<Selected> {
        self.shift(shift, Shift::ArithmeticRight)
    }

    /// `(x << (bits - n)) >> (bits - n)`, which BMI2 selects as `bzhi`.
    fn low_bits_by_shifts_shape(&self, lshr: OperationId) -> Result<bool> {
        let result = matchers::result_value(self.cx, lshr);
        let bits = self.gpr_bits(result)?;
        if bits != 32 && bits != 64 {
            return Ok(false);
        }
        let inputs = matchers::data_inputs(self.cx, lshr);
        let (shifted, amount) = (inputs[0], inputs[1]);
        if !matchers::matches(self.cx, shifted, &[GenericOp::Shl]) || self.cx.value(shifted).uses().len() != 1 {
            return Ok(false);
        }
        let inner = matchers::data_inputs(self.cx, matchers::defining_op(self.cx, shifted).expect("a shift"));
        if inner[1] != amount {
            return Ok(false);
        }
        if !matchers::matches(self.cx, amount, &[GenericOp::Sub]) {
            return Ok(false);
        }
        let sub = matchers::defining_op(self.cx, amount).expect("a subtraction");
        let parts = matchers::data_inputs(self.cx, sub);
        Ok(self.immediate_simple(parts[0]) == Some(i128::from(bits)))
    }

    /// A shift, done in a 32 or 64-bit register. A right shift fills what it moves in from
    /// above with zeros or the sign: the operand narrower than the register is extended first.
    fn shift(&mut self, binop: OperationId, kind: Shift) -> Result<Selected> {
        self.refuse_special_types(binop)?;
        let inputs = matchers::data_inputs(self.cx, binop);
        let (lhs, rhs) = (inputs[0], inputs[1]);
        let block = self.parent(binop);
        let result = matchers::result_value(self.cx, binop);
        let LlvmType::Integer(size) = matchers::value_type(self.cx, result) else {
            return Err("a shift of a non-integer".into());
        };
        if size > 64 {
            return Err("Shift width not supported".into());
        }
        let register_bits = if size <= 32 { 32 } else { 64 };
        let wide = register_bits == 64;
        let (by_immediate, by_cl) = match (kind, wide) {
            (Shift::Left, false) => (SHL32ri, SHL32rCL),
            (Shift::Left, true) => (SHL64ri, SHL64rCL),
            (Shift::LogicalRight, false) => (SHR32ri, SHR32rCL),
            (Shift::LogicalRight, true) => (SHR64ri, SHR64rCL),
            (Shift::ArithmeticRight, false) => (SAR32ri, SAR32rCL),
            (Shift::ArithmeticRight, true) => (SAR64ri, SAR64rCL),
        };
        let extended = match kind {
            Shift::Left => None,
            _ if size < register_bits => {
                Some(self.extended(block, lhs, size, register_bits, kind == Shift::ArithmeticRight)?)
            }
            _ => None,
        };
        let source = |value: crate::ir::ValueId| extended.map_or(Input::Later(value), Input::Now);

        if let Some(count) = self.immediate_simple(rhs) {
            let count = count.rem_euclid(i128::from(size));
            // A LEA scales without a tie to its source, as LLVM's convertToThreeAddress does.
            if kind == Shift::Left && size == register_bits && !wide && (1..=3).contains(&count) {
                if let Some(address) = self.arithmetic_lea_public(binop)? {
                    return Ok(address);
                }
            }
            if kind == Shift::Left && size == register_bits && wide && (1..=3).contains(&count) {
                // The same for 64 bits (op32_r_i is SHL32ri only for left shifts of both widths
                // in Python's call; the LEA test is on the 32-bit opcode name).
                if let Some(address) = self.arithmetic_lea_public(binop)? {
                    return Ok(address);
                }
            }
            let builder = MachineBuilder::new(by_immediate, block).imm("src2", count).reg("src1", source(lhs));
            let built = self.build(builder)?;
            return Ok(Selected::Value(built.result("dst")));
        }

        let count = self.strip_count_mask(rhs, size, register_bits);
        // Both encodings read five count bits for a 32-bit shift. Truncating an i1..i4 count is
        // otherwise a no-op, leaving garbage among those bits.
        let extended_count = if size < 5 { Some(self.extended(block, count, size, 32, false)?) } else { None };
        let count_source = extended_count.map_or(Input::Later(count), Input::Now);

        if self.policy.features.contains(FeatureBMI2) {
            let (register, memory) = match by_cl.name() {
                "SHL32rCL" => (SHLX32rr, SHLX32rm),
                "SHL64rCL" => (SHLX64rr, SHLX64rm),
                "SHR32rCL" => (SHRX32rr, SHRX32rm),
                "SHR64rCL" => (SHRX64rr, SHRX64rm),
                "SAR32rCL" => (SARX32rr, SARX32rm),
                _ => (SARX64rr, SARX64rm),
            };
            // A narrow load must retain its original access width.
            let matched = if size == 32 || size == 64 {
                self.match_load_address_operand(lhs, &Fold::default())?
            } else {
                None
            };
            if let Some((load, address)) = matched {
                let state = self.state_input(load);
                let builder = MachineBuilder::new(memory, block).state(Input::Later(state)).reg("src2", count_source);
                let builder = self.with_address(builder, "src1", &address, false)?;
                let built = self.build(builder)?;
                self.map_state(load, Selected::Value(built.state().expect("the memory form's state")));
                return Ok(Selected::Value(built.result("dst")));
            }
            let builder = MachineBuilder::new(register, block).reg("src1", source(lhs)).reg("src2", count_source);
            let built = self.build(builder)?;
            return Ok(Selected::Value(built.result("dst")));
        }

        let builder = MachineBuilder::new(by_cl, block).reg("cl", count_source).reg("src1", source(lhs));
        let built = self.build(builder)?;
        // The count is read from CL, which is the low byte of RCX.
        let index = by_cl
            .info()
            .operands()
            .iter()
            .find_map(|spec| match spec {
                OperandSpec::ReadRegister { operand, constraint: Constraint::Register(r), .. } if r.name() == "CL" => {
                    Some(usize::from(*operand))
                }
                _ => None,
            })
            .expect("a shift by CL reads CL");
        let rcx = Register::by_text_name("rcx").expect("rcx");
        let properties = self.cx.properties_mut::<OperationProperties>(built.op).expect("MIR properties");
        properties.operand_constraints[index] =
            Some(Type::Register(FixedRegister { register: rcx, subregister: Some(sub_8bit) }));
        Ok(Selected::Value(built.result("dst")))
    }
}

#[allow(dead_code)]
fn unused(_: ClassConstraint) {}
