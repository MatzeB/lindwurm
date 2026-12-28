//! `g.add_carry` and `g.sub_borrow` chains on i32 or i64 (Python's `_isel_carry.py`).
//!
//! A link is `adc` or `sbb`, or `add` or `sub` where no carry comes in (a constant zero). The
//! carry passes in CF: a link whose carry comes from the link before, in the same block and read
//! by nothing else, reads that link's EFLAGS, so a chain becomes `add`, `adc`, `adc`, ... Any
//! other carry is a value: read, `setb` gives it as 0 or 1, and `bt $0` puts it back into CF.
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::generic::{GenericProps, Predicate};
use crate::mir::{Context, GenericOp, Type};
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

/// Longest local path, or -1 if a call may lie on it. Selection builds a separate
/// function, so these depths stay valid for the rest of the source block.
fn record_depths(cx: &Context, block: BlockId, depths: &mut HashMap<OperationId, i64>) {
    let order = crate::mir::definition_order::definition_order(cx, &[block]);
    for &op in &order[&block] {
        let mut depth = 0;
        if matches!(
            GenericOp::from_id(cx.opcode(op)),
            Some(GenericOp::Call | GenericOp::InlineAsmCall)
        ) {
            depth = -1;
        } else {
            for &operand in cx.operation(op).operands() {
                let Some(owner) = cx.operand(operand).value.and_then(|v| owner_in(cx, v, op))
                else {
                    continue;
                };
                let parent = depths[&owner];
                if parent < 0 {
                    depth = -1;
                    break;
                }
                depth = depth.max(parent + 1);
            }
        }
        depths.insert(op, depth);
    }
}

/// Check that computing operands or crossing an effect needn't clobber CF.
fn chain_can_schedule(
    cx: &Context,
    standing: &HashMap<OperationId, Option<ValueId>>,
    depths: &mut HashMap<OperationId, i64>,
    producer: OperationId,
    link: OperationId,
) -> bool {
    debug_assert_eq!(cx.operation(producer).block, cx.operation(link).block);
    let limit = depths.get(&producer).copied().unwrap_or(0);
    let mut pending: Vec<ValueId> = matchers::data_inputs(cx, link)[..2]
        .iter()
        .copied()
        .filter(|&value| cx.value(value).owner != ValueProducer::Operation(producer))
        .collect();
    let before = standing.get(&producer).copied().flatten();
    let after = standing.get(&link).copied().flatten();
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
        if owner == producer {
            return false;
        }
        // Never prune a path that needs the separate needed_before check.
        if limit > 0 && (0..limit).contains(&depths[&owner]) {
            continue;
        }
        if seen.len() == 64 {
            if !depths.contains_key(&producer) {
                record_depths(
                    cx,
                    cx.operation(link).block.expect("a placed carry link"),
                    depths,
                );
                return chain_can_schedule(cx, standing, depths, producer, link);
            }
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

impl Selector<'_> {
    /// The link whose carry out `link` takes in CF, if it can.
    fn chained_carry(&mut self, carry: ValueId, link: OperationId) -> Option<OperationId> {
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
        chain_can_schedule(
            self.cx,
            &self.standing,
            &mut self.carry_depths,
            producer,
            link,
        )
        .then_some(producer)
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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mir::{MIFunction, new_context};

    #[test]
    fn exhausted_carry_search_retries_once_and_never_prunes_calls() {
        let mut cx = new_context();
        let function = MIFunction::new(&mut cx, "carry");
        let block = cx.add_block(function.body, "start", Default::default());
        let x = cx.add_argument(block, Type::int(64));
        let mut add = |kind: GenericOp, a, b| {
            let op = cx.add_operation(block, kind.id(), ());
            for value in [a, b] {
                cx.add_operand(OperandOwner::Operation(op), Some(value));
            }
            (op, cx.add_result(op, Type::int(64)))
        };
        let (shallow, _) = add(GenericOp::AddCarry, x, x);
        let mut product = x;
        for _ in 0..65 {
            product = add(GenericOp::Mul, product, x).1;
        }
        let (deep, _) = add(GenericOp::AddCarry, product, x);
        let (link, _) = add(GenericOp::AddCarry, x, product);
        let call = add(GenericOp::Call, x, x).1;
        let (path, result) = add(GenericOp::Add, call, x);
        let (after_call, _) = add(GenericOp::AddCarry, result, product);

        let standing = HashMap::default();
        let mut depths = HashMap::default();
        assert!(!chain_can_schedule(
            &cx,
            &standing,
            &mut depths,
            shallow,
            link
        ));
        assert_eq!(depths[&shallow], 0);
        assert_eq!(depths[&deep], 65);
        assert!(chain_can_schedule(&cx, &standing, &mut depths, deep, link));
        depths.clear();
        assert!(!chain_can_schedule(
            &cx,
            &standing,
            &mut depths,
            deep,
            after_call
        ));
        assert_eq!(depths[&path], -1);
    }
}
