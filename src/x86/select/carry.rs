//! The carry chains of wide integer arithmetic, `g.add_carry` and `g.sub_borrow` on i64 limbs
//! (Python's `_isel_carry.py`).
//!
//! A link is `adc` or `sbb`, or `add` or `sub` where no carry comes in (a constant zero). The
//! carry passes in CF: a link whose carry comes from the link before, in the same block and read
//! by nothing else, reads that link's EFLAGS, so a chain becomes `add`, `adc`, `adc`, ... Any
//! other carry is a value: read, `setb` gives it as 0 or 1, and `bt $0` puts it back into CF.
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::GenericOp;
use crate::mir::generic::{GenericProps, Predicate};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;

fn is_carry_operation(cx: &crate::mir::Context, operation: OperationId) -> bool {
    matches!(
        GenericOp::from_id(cx.opcode(operation)),
        Some(GenericOp::AddCarry | GenericOp::SubBorrow)
    )
}

impl Selector<'_> {
    /// The link whose carry out `link` takes in CF, if it can.
    fn chained_carry(&self, carry: ValueId, link: OperationId) -> Option<OperationId> {
        let ValueProducer::Operation(producer) = self.cx.value(carry).owner else {
            return None;
        };
        let number = self
            .cx
            .operation(producer)
            .results()
            .iter()
            .position(|&r| r == carry);
        (is_carry_operation(self.cx, producer)
            && number == Some(1)
            && self.cx.operation(producer).block == self.cx.operation(link).block
            && self.cx.value(carry).uses().len() == 1)
            .then_some(producer)
    }

    /// The EFLAGS whose CF holds the carry into `link`, or none for none.
    fn carry_in(&mut self, link: OperationId, carry: ValueId) -> Result<Option<ValueId>> {
        if matchers::int_constant(self.cx, carry).is_some_and(|c| *c == num_bigint::BigInt::from(0))
        {
            return Ok(None);
        }
        if let Some(producer) = self.chained_carry(carry, link) {
            return Ok(Some(self.select_link(producer)?.1));
        }
        if let ValueProducer::Operation(producer) = self.cx.value(carry).owner
            && self.cx.opcode(producer) == GenericOp::Icmp.id()
            && matches!(
                matchers::generic(self.cx, producer),
                GenericProps::Compare(compare) if compare.pred == Predicate::Ult
            )
            && self.cx.operation(producer).block == self.cx.operation(link).block
            && self.cx.value(carry).uses().len() == 1
        {
            // Emit the comparison itself. Reusing the flags of the arithmetic that computes an
            // operand can tie the carry to an earlier point than where the higher limbs are
            // available.
            let inputs = matchers::data_inputs(self.cx, producer);
            let (left, right) = (inputs[0], inputs[1]);
            let bits = self.gpr_bits(left)?;
            let operands = self.match_flag_operands(left, right, bits, false, false)?;
            let block = self.parent(link);
            return Ok(Some(
                self.emit_flag_operation(block, false, bits, operands)?,
            ));
        }
        let block = self.parent(link);
        let input = self.input_of(carry);
        let test = self.build(
            MachineBuilder::new(BT32ri8, block)
                .reg("src1", input)
                .imm("src2", 0),
        )?;
        Ok(Some(test.result("eflags")))
    }

    /// The sum or difference of `link` and the EFLAGS with its carry out.
    fn select_link(&mut self, link: OperationId) -> Result<(ValueId, ValueId)> {
        if let Some(&selected) = self.carry_links.get(&link) {
            return Ok(selected);
        }
        let inputs = matchers::data_inputs(self.cx, link);
        let (mut lhs, mut rhs, carry) = (inputs[0], inputs[1], inputs[2]);
        let subtract = GenericOp::from_id(self.cx.opcode(link)) == Some(GenericOp::SubBorrow);
        let flags = self.carry_in(link, carry)?;
        let (register, memory, immediate) = match (subtract, flags.is_some()) {
            (false, false) => (ADD64rr, ADD64rm, ADD64ri32),
            (false, true) => (ADC64rr, ADC64rm, ADC64ri32),
            (true, false) => (SUB64rr, SUB64rm, SUB64ri32),
            (true, true) => (SBB64rr, SBB64rm, SBB64ri32),
        };
        if !subtract && self.arithmetic_immediate(lhs).is_some() {
            std::mem::swap(&mut lhs, &mut rhs);
        }
        let imm = self.arithmetic_immediate(rhs);
        let mut matched = None;
        if imm.is_none() {
            matched = self.match_load_address_operand(rhs, &Fold::default())?;
            if matched.is_none() && !subtract {
                matched = self.match_load_address_operand(lhs, &Fold::default())?;
                if matched.is_some() {
                    std::mem::swap(&mut lhs, &mut rhs);
                }
            }
        }
        let block = self.parent(link);
        let opcode = if imm.is_some() {
            immediate
        } else if matched.is_none() {
            register
        } else {
            memory
        };
        let mut builder = MachineBuilder::new(opcode, block);
        if let Some((load, _)) = &matched {
            let state = self.state_input(*load);
            builder = builder.state(Input::Later(state));
        }
        if let Some(flags) = flags {
            builder = builder.reg("eflags", Input::Now(flags));
        }
        builder = builder.reg("src1", self.input_of(lhs));
        if let Some((_, address)) = &matched {
            builder = self.with_address(builder, "src2", address, false)?;
        } else if let Some(imm) = imm {
            builder = builder.imm("src2", imm);
        } else {
            builder = builder.reg("src2", self.input_of(rhs));
        }
        let built = self.build(builder)?;
        if let Some((load, _)) = matched {
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
        }
        let selected = (built.result("dst"), built.result("eflags"));
        self.carry_links.insert(link, selected);
        let sum = self.cx.operation(link).results()[0];
        self.map_value(sum, selected.0);
        Ok(selected)
    }

    /// A result of a carry chain link: its sum or difference, or its carry out as 0 or 1, for a
    /// reader other than the next link.
    pub(super) fn select_carry_value(&mut self, value: ValueId) -> Result<Selected> {
        let ValueProducer::Operation(link) = self.cx.value(value).owner else {
            return Err("not a link".into());
        };
        let (result, flags) = self.select_link(link)?;
        if self.cx.operation(link).results()[0] == value {
            return Ok(Selected::Value(result));
        }
        let block = self.parent(link);
        Ok(Selected::Value(self.setcc(
            block,
            flags,
            CondCode::BELOW,
        )?))
    }
}
