//! Fused multiply-add (Python's `_isel_fmuladd`, `isel_fmuladd_load`, `fmuladd_operands`), and the
//! scalar floating-point operations of `x86/generic_ops.py`.
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::x86_ops::X86Op;
use crate::mir::{GenericOp, LlvmType};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;

/// The register 213, memory-addend 213 and memory-factor 132 forms by precision (`SS`, `SD`,
/// `PS`, `PD`), product sign and addend sign.
pub fn fma_forms(
    precision: &str,
    negative_product: bool,
    negative_addend: bool,
) -> Result<(Opcode, Opcode, Opcode)> {
    let stem = format!(
        "VF{}{}",
        if negative_product { "N" } else { "" },
        if negative_addend { "MSUB" } else { "MADD" }
    );
    let by_name =
        |name: String| Opcode::by_name(&name).ok_or_else(|| format!("no FMA form {name}"));
    Ok((
        by_name(format!("{stem}213{precision}r"))?,
        by_name(format!("{stem}213{precision}m"))?,
        by_name(format!("{stem}132{precision}m"))?,
    ))
}

impl Selector<'_> {
    fn is_negation(&self, value: ValueId) -> bool {
        matchers::matches(self.cx, value, &[GenericOp::Fneg])
            || matchers::defining_op(self.cx, value)
                .is_some_and(|op| self.cx.opcode(op) == X86Op::FloatNeg.id())
    }

    /// Strip factor/addend negations and return the product and addend signs.
    pub fn fmuladd_operands(&self, call: OperationId) -> (ValueId, ValueId, ValueId, bool, bool) {
        let arguments = matchers::call_arguments(self.cx, call);
        let (mut a, mut b, mut c) = (arguments[0], arguments[1], arguments[2]);
        let mut negative_product = false;
        if self.is_negation(a) {
            a = matchers::input_value(self.cx, a, 0);
            negative_product = !negative_product;
        }
        if self.is_negation(b) {
            b = matchers::input_value(self.cx, b, 0);
            negative_product = !negative_product;
        }
        let negative_addend = self.is_negation(c);
        if negative_addend {
            c = matchers::input_value(self.cx, c, 0);
        }
        (a, b, c, negative_product, negative_addend)
    }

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

    /// `fmuladd`/`fma` of a scalar float or double: one FMA3 instruction.
    pub(super) fn scalar_fmuladd(&mut self, call: OperationId, name: &str) -> Result<ValueId> {
        let result = matchers::result_value(self.cx, call);
        let (precision, expected) = match matchers::value_type(self.cx, result) {
            LlvmType::Float => ("SS", LlvmType::Float),
            LlvmType::Double => ("SD", LlvmType::Double),
            _ => return Err("x87 floating-point values are not selected yet".into()),
        };
        let arguments = matchers::call_arguments(self.cx, call);
        if arguments.len() != 3
            || arguments
                .iter()
                .any(|&a| matchers::value_type(self.cx, a) != expected)
        {
            return Err(format!("Invalid floating-point intrinsic {name}"));
        }
        if !self
            .policy
            .features
            .contains(crate::x86::features::FeatureFMA)
        {
            return Err("fmuladd without FMA3 has not been expanded".into());
        }
        let block = self.parent(call);
        let (a, b, c, negative_product, negative_addend) = self.fmuladd_operands(call);
        let (register, addend, factor) = fma_forms(precision, negative_product, negative_addend)?;
        if let Some(folded) = self.fmuladd_load(block, (addend, factor), (a, b, c), call, false)? {
            return Ok(folded);
        }
        let built = self.build(
            MachineBuilder::new(register, block)
                .reg("src1", self.input_of(a))
                .reg("src2", self.input_of(b))
                .reg("src3", self.input_of(c)),
        )?;
        Ok(built.result("dst"))
    }

    /// The scalar floating-point operations the x86 dialect keeps until selection.
    pub(super) fn select_x86_op(&mut self, operation: OperationId, op: X86Op) -> Result<Selected> {
        match op {
            X86Op::FloatAbs | X86Op::FloatSign | X86Op::FloatNeg | X86Op::FloatOr => {
                let inputs = matchers::data_inputs(self.cx, operation);
                let opcode = match op {
                    X86Op::FloatAbs | X86Op::FloatSign => ANDPSrr,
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
