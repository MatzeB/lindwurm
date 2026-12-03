//! Fused multiply-add (Python's `_isel_fma` and `_fold_fma_load`), and the scalar floating-point
//! operations of `x86/generic_ops.py`.
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::LlvmType;
use crate::mir::x86_ops::X86Op;
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;

/// The register 213, memory-addend 213 and memory-factor 132 forms by precision (`SS`, `SD`,
/// `PS`, `PD`), product sign and addend sign: Python's `FMA_FORMS`.
pub fn fma_forms(
    precision: &str,
    negative_product: bool,
    negative_addend: bool,
) -> Result<(Opcode, Opcode, Opcode)> {
    crate::x86::gen_tables::folds::fma_forms(precision, negative_product, negative_addend)
        .ok_or_else(|| format!("no FMA form of {precision}"))
}

impl Selector<'_> {
    /// `a * b + c` with a loaded operand read from memory, if one folds. `forms` are the `213`
    /// form, whose memory operand is the addend, and the `132` form, which multiplies its tied
    /// first operand with memory and adds the second.
    pub fn fmuladd_load(
        &mut self,
        block: crate::ir::BlockId,
        forms: (Opcode, Opcode),
        operands: (ValueId, ValueId, ValueId),
        call: OperationId,
        vector: bool,
    ) -> Result<Option<ValueId>> {
        let (mut a, mut b, c) = operands;
        let (form213, form132) = forms;
        let fold = Fold {
            hoist_consumer: Some(call),
            hoist_inputs: Some(vec![a, b, c]),
            ..Fold::default()
        };
        let foldable = |this: &mut Self,
                        value: ValueId|
         -> Result<Option<(OperationId, super::address::AddressMatch)>> {
            if vector {
                this.foldable_vector_load_with(value, &fold)
            } else {
                this.match_load_address_operand(value, &fold)
            }
        };
        let (opcode, second);
        let mut matched = foldable(self, c)?;
        if matched.is_some() {
            opcode = form213;
            second = b;
        } else {
            matched = foldable(self, b)?;
            if matched.is_none() {
                matched = foldable(self, a)?;
                std::mem::swap(&mut a, &mut b);
            }
            if matched.is_none() {
                return Ok(None);
            }
            opcode = form132;
            second = c;
        }
        let (load, address) = matched.expect("a load");
        let state = self.state_input(load);
        let builder = MachineBuilder::new(opcode, block)
            .state(Input::Later(state))
            .reg("src1", self.input_of(a))
            .reg("src2", self.input_of(second));
        let builder = self.with_address(builder, "src3", &address, false)?;
        let built = self.build(builder)?;
        self.map_state(
            load,
            Selected::Value(built.state().expect("the memory form's state")),
        );
        Ok(Some(built.result("dst")))
    }

    /// A `g.fma` of floats, doubles or vectors of them: one FMA3 instruction, its signs those of
    /// the operation (Python's `_isel_fma`).
    pub(super) fn select_fma(&mut self, source: OperationId) -> Result<Selected> {
        let result = matchers::result_value(self.cx, source);
        let ty = matchers::value_type(self.cx, result);
        let (negate_product, negate_addend) = match matchers::generic(self.cx, source) {
            crate::mir::generic::GenericProps::FMA(record) => {
                (record.negate_product, record.negate_addend)
            }
            _ => return Err("g.fma without its properties".into()),
        };
        let inputs = matchers::data_inputs(self.cx, source);
        let [a, b, c] = inputs[..] else {
            return Err("g.fma takes three operands".into());
        };
        if !self
            .policy
            .features
            .contains(crate::x86::features::FeatureFMA)
        {
            return Err("g.fma without FMA3".into());
        }
        let (vector, lane) = match &ty {
            LlvmType::Vector { element, .. } => (true, (**element).clone()),
            other => (false, other.clone()),
        };
        let single = match lane {
            LlvmType::Float => true,
            LlvmType::Double => false,
            other => return Err(format!("g.fma of {other}")),
        };
        let precision = match (vector, single) {
            (true, true) => "PS",
            (true, false) => "PD",
            (false, true) => "SS",
            (false, false) => "SD",
        };
        let (register, addend, factor) = fma_forms(precision, negate_product, negate_addend)?;
        let (register, addend, factor) =
            (self.form(register)?, self.form(addend)?, self.form(factor)?);
        let block = self.parent(source);
        let folded = if !vector {
            self.fmuladd_load(block, (addend, factor), (a, b, c), source, false)?
        } else if super::vectors::vector_bits(&ty)? >= 128 {
            self.fmuladd_load(block, (addend, factor), (a, b, c), source, true)?
        } else {
            None
        };
        if let Some(folded) = folded {
            return Ok(Selected::Value(folded));
        }
        let input = |this: &Self, value| {
            if vector {
                this.vector_input(value)
            } else {
                this.input_of(value)
            }
        };
        let built = self.build(
            MachineBuilder::new(register, block)
                .reg("src1", input(self, a))
                .reg("src2", input(self, b))
                .reg("src3", input(self, c)),
        )?;
        Ok(Selected::Value(built.result("dst")))
    }

    /// The scalar floating-point operations the x86 dialect keeps until selection.
    pub(super) fn select_x86_op(&mut self, operation: OperationId, op: X86Op) -> Result<Selected> {
        match op {
            X86Op::FloatAbs
            | X86Op::FloatAnd
            | X86Op::FloatSign
            | X86Op::FloatNeg
            | X86Op::FloatOr => {
                let inputs = matchers::data_inputs(self.cx, operation);
                let opcode = match op {
                    X86Op::FloatAbs | X86Op::FloatAnd | X86Op::FloatSign => ANDPSrr,
                    X86Op::FloatNeg => XORPSrr,
                    _ => ORPSrr,
                };
                let block = self.parent(operation);
                let built = self.build(
                    MachineBuilder::new(opcode, block)
                        .reg("src1", self.input_of(inputs[0]))
                        .reg("src2", self.input_of(inputs[1])),
                )?;
                Ok(Selected::Value(built.result("dst")))
            }
            X86Op::FpToUi64 => Ok(Selected::Value(self.fp_to_u64(operation)?)),
            X86Op::Fp80LowBits => {
                let source = matchers::data_inputs(self.cx, operation)[0];
                let block = self.parent(operation);
                Ok(Selected::Value(self.register_move(
                    block,
                    MOVPQIto64rr,
                    source,
                )?))
            }
            X86Op::Fp80HighBits => {
                let source = matchers::data_inputs(self.cx, operation)[0];
                let block = self.parent(operation);
                // The sign and exponent occupy the fifth 16-bit word. PEXTRW zero-extends.
                let built = self.build(
                    MachineBuilder::new(PEXTRWrri, block)
                        .imm("src2", 4)
                        .reg("src1", self.input_of(source)),
                )?;
                Ok(Selected::Value(built.result("dst")))
            }
            X86Op::Fp80FromBits => {
                let inputs = matchers::data_inputs(self.cx, operation);
                let (low, high) = (inputs[0], inputs[1]);
                let block = self.parent(operation);
                let carrier = self.register_move(block, MOV64toPQIrr, low)?;
                let built = self.build(
                    MachineBuilder::new(PINSRWrri, block)
                        .imm("src3", 4)
                        .reg("src1", Input::Now(carrier))
                        .reg("src2", self.input_of(high)),
                )?;
                Ok(Selected::Value(built.result("dst")))
            }
            other => Err(format!("No x86 value rewrite for {}", other.spelling())),
        }
    }

    /// `fptoui` to 64 bits: above 2^63, subtract that exactly representable offset, truncate
    /// using the signed instruction, then restore the high bit.
    fn fp_to_u64(&mut self, instruction: OperationId) -> Result<ValueId> {
        let block = self.parent(instruction);
        let inputs = matchers::data_inputs(self.cx, instruction);
        let (source, threshold) = (inputs[0], inputs[1]);
        let width = match matchers::value_type(self.cx, source) {
            LlvmType::Float => 32,
            LlvmType::Double => 64,
            _ => return Err("Unsupported floating-point type".into()),
        };
        let subtract = self.build(
            MachineBuilder::new(if width == 32 { SUBSSrr } else { SUBSDrr }, block)
                .reg("src1", self.input_of(source))
                .reg("src2", self.input_of(threshold)),
        )?;
        let shifted = subtract.result("dst");
        let convert = if width == 32 {
            CVTTSS2SI64rr
        } else {
            CVTTSD2SI64rr
        };
        let small = self.register_move(block, convert, source)?;
        let large_low = self.register_move(block, convert, shifted)?;
        let restore = self.build(
            MachineBuilder::new(XOR64rr, block)
                .reg("src1", Input::Now(large_low))
                .reg("src2", Input::Empty),
        )?;
        let constant = self.int_constant(&num_bigint::BigInt::from(i64::MIN), 64)?;
        self.cx.set_operand(restore.empty[0], Some(constant));
        let large = restore.result("dst");
        let compare = self.build(
            MachineBuilder::new(if width == 32 { UCOMISSrr } else { UCOMISDrr }, block)
                .reg("src1", self.input_of(source))
                .reg("src2", self.input_of(threshold)),
        )?;
        let flags = compare.result("eflags");
        self.cmov(CMOV64rr, block, flags, CondCode::ABOVE_EQUAL, small, large)
    }
}
