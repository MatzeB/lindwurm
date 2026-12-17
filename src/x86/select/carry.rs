//! `g.add_carry` and `g.sub_borrow` chains on i32 or i64 (Python's `_isel_carry.py`).
//!
//! A link is `adc` or `sbb`, or `add` or `sub` where no carry comes in (a constant zero). The
//! carry passes in CF: a link whose carry comes from the link before, in the same block and read
//! by nothing else, reads that link's EFLAGS, so a chain becomes `add`, `adc`, `adc`, ... Any
//! other carry is a value: read, `setb` gives it as 0 or 1, and `bt $0` puts it back into CF.
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::hash::HashSet;
use crate::ir::{OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::generic::{GenericProps, Predicate};
use crate::mir::{GenericOp, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;

fn is_carry_operation(cx: &crate::mir::Context, operation: OperationId) -> bool {
    matches!(
        GenericOp::from_id(cx.opcode(operation)),
        Some(GenericOp::AddCarry | GenericOp::SubBorrow)
    )
}

/// The values the operands of `operation` read.
fn operand_values(cx: &crate::mir::Context, operation: OperationId) -> Vec<ValueId> {
    cx.operation(operation)
        .operands()
        .iter()
        .filter_map(|&operand| cx.operand(operand).value)
        .collect()
}

fn owner_in(cx: &crate::mir::Context, value: ValueId, link: OperationId) -> Option<OperationId> {
    match cx.value(value).owner {
        ValueProducer::Operation(owner)
            if cx.operation(owner).block == cx.operation(link).block =>
        {
            Some(owner)
        }
        _ => None,
    }
}

/// Whether the first link needs this call to have returned.
fn needed_before(cx: &crate::mir::Context, producer: OperationId, call: OperationId) -> bool {
    let mut pending = operand_values(cx, producer);
    let mut seen = HashSet::default();
    while seen.len() < 64 {
        let Some(value) = pending.pop() else {
            break;
        };
        let Some(owner) = owner_in(cx, value, call) else {
            continue;
        };
        if owner == call {
            return true;
        }
        if seen.insert(owner) {
            pending.extend(operand_values(cx, owner));
        }
    }
    false
}

impl Selector<'_> {
    /// Check that computing operands or crossing an effect needn't clobber CF.
    fn chain_can_schedule(&self, producer: OperationId, link: OperationId) -> bool {
        let cx = &*self.cx;
        let mut pending: Vec<ValueId> = matchers::data_inputs(cx, link)[..2]
            .iter()
            .copied()
            .filter(|&value| cx.value(value).owner != ValueProducer::Operation(producer))
            .collect();
        let before = self.standing.get(&producer).copied().flatten();
        let after = self.standing.get(&link).copied().flatten();
        if let Some(after) = after {
            pending.push(after);
        }
        let mut seen = HashSet::default();
        while let Some(value) = pending.pop() {
            if Some(value) == before || seen.contains(&value) {
                continue;
            }
            let Some(owner) = owner_in(cx, value, link) else {
                continue;
            };
            if owner == producer || seen.len() == 64 {
                return false;
            }
            seen.insert(value);
            if matches!(
                GenericOp::from_id(cx.opcode(owner)),
                Some(GenericOp::Call | GenericOp::InlineAsmCall)
            ) {
                if !needed_before(cx, producer, owner) {
                    return false;
                }
                // A call both links need runs before either of them.
                continue;
            }
            let state = cx.value(value).ty == Type::State;
            pending.extend(
                operand_values(cx, owner)
                    .into_iter()
                    .filter(|&input| !state || cx.value(input).ty == Type::State),
            );
        }
        true
    }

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
        if !(is_carry_operation(self.cx, producer)
            && number == Some(1)
            && self.cx.operation(producer).block == self.cx.operation(link).block)
        {
            return None;
        }
        // Aggregate extraction and comparison simplification may leave the now-unused byte
        // extension of an intrinsic's carry in the graph.
        let mut live_uses = 0;
        for &using in self.cx.value(carry).uses() {
            if let OperandOwner::Operation(owner) = self.cx.operand(using).owner
                && self.cx.opcode(owner) == GenericOp::Zext.id()
                && self
                    .cx
                    .value(self.cx.operation(owner).results()[0])
                    .uses()
                    .is_empty()
            {
                continue;
            }
            live_uses += 1;
            if live_uses > 1 {
                return None;
            }
        }
        self.chain_can_schedule(producer, link).then_some(producer)
    }

    /// The EFLAGS whose CF holds the carry into `link`, or none for none.
    fn carry_in(&mut self, link: OperationId, carry: ValueId) -> Result<Option<ValueId>> {
        if matchers::int_constant(self.cx, carry).is_some_and(|c| *c == num_bigint::BigInt::from(0))
        {
            return Ok(None);
        }
        if let ValueProducer::Operation(condition) = self.cx.value(carry).owner
            && self.cx.opcode(condition) == GenericOp::Icmp.id()
            && matches!(
                matchers::generic(self.cx, condition),
                GenericProps::Compare(compare) if compare.pred == Predicate::Ne
            )
            && self.cx.operation(condition).block == self.cx.operation(link).block
            && self.cx.value(carry).uses().len() == 1
        {
            let inputs = matchers::data_inputs(self.cx, condition);
            let (lhs, rhs) = (inputs[0], inputs[1]);
            if matchers::int_constant(self.cx, rhs)
                .is_some_and(|c| *c == num_bigint::BigInt::from(0))
                && matchers::integer_bits(self.cx, lhs) == 8
            {
                // Adding 255 overflows exactly when an incoming byte is nonzero.
                let block = self.parent(link);
                let input = self.input_of(lhs);
                let test = self.build(
                    MachineBuilder::new(ADD8ri, block)
                        .reg("src1", input)
                        .imm("src2", 255),
                )?;
                return Ok(Some(test.result("eflags")));
            }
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
        let (lhs, rhs, carry) = (inputs[0], inputs[1], inputs[2]);
        let subtract = GenericOp::from_id(self.cx.opcode(link)) == Some(GenericOp::SubBorrow);
        let flags = self.carry_in(link, carry)?;
        let block = self.parent(link);
        let selected = self.emit_carry_link(block, lhs, rhs, subtract, flags)?;
        self.carry_links.insert(link, selected);
        let sum = self.cx.operation(link).results()[0];
        self.map_value(sum, selected.0);
        Ok(selected)
    }

    fn emit_carry_link(
        &mut self,
        block: crate::ir::BlockId,
        mut lhs: ValueId,
        mut rhs: ValueId,
        subtract: bool,
        flags: Option<ValueId>,
    ) -> Result<(ValueId, ValueId)> {
        let (register, memory, immediate) = match (self.gpr_bits(lhs)?, subtract, flags.is_some()) {
            (32, false, false) => (ADD32rr, ADD32rm, ADD32ri),
            (32, false, true) => (ADC32rr, ADC32rm, ADC32ri),
            (32, true, false) => (SUB32rr, SUB32rm, SUB32ri),
            (32, true, true) => (SBB32rr, SBB32rm, SBB32ri),
            (64, false, false) => (ADD64rr, ADD64rm, ADD64ri32),
            (64, false, true) => (ADC64rr, ADC64rm, ADC64ri32),
            (64, true, false) => (SUB64rr, SUB64rm, SUB64ri32),
            (64, true, true) => (SBB64rr, SBB64rm, SBB64ri32),
            (bits, ..) => return Err(format!("no carry chain link on i{bits}")),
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
        Ok((built.result("dst"), built.result("eflags")))
    }

    /// Compare low limbs and propagate the borrow through each higher pair.
    /// Readers in the block share the last flags, including signed SF against OF.
    pub(super) fn wide_compare_flags(
        &mut self,
        compare: OperationId,
        block: crate::ir::BlockId,
    ) -> Result<(CondCode, ValueId)> {
        if let Some(&shared) = self.shared_flags.get(&compare) {
            return Ok(shared);
        }
        let GenericProps::Compare(props) = matchers::generic(self.cx, compare) else {
            return Err("expected a wide comparison".into());
        };
        let condition =
            super::rmw::predicate_condition(props.pred).ok_or("not an integer predicate")?;
        let inputs = matchers::data_inputs(self.cx, compare);
        let (left, right) = inputs.split_at(inputs.len() / 2);
        let operands = self.match_flag_operands(left[0], right[0], 64, true, false)?;
        let mut flags = self.emit_flag_operation(block, false, 64, operands)?;
        for (&lhs, &rhs) in left[1..].iter().zip(&right[1..]) {
            flags = self.emit_carry_link(block, lhs, rhs, true, Some(flags))?.1;
        }
        self.shared_flags.insert(compare, (condition, flags));
        Ok((condition, flags))
    }

    pub(super) fn select_wide_compare(&mut self, compare: OperationId) -> Result<Selected> {
        let block = self.parent(compare);
        let (condition, flags) = self.wide_compare_flags(compare, block)?;
        Ok(Selected::Value(self.setcc(block, flags, condition)?))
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
