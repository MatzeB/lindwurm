//! Integer division and remainder (Python's `_isel_divrem` and `x86/isel/divrem.py`).
//!
//! Division by a constant (a multiplication by a magic number) and the fast 32-bit divide of a
//! 64-bit unsigned value are not selected yet.
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::mir_bounds::unsigned_upper_bound;
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, LlvmType, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;
use std::collections::HashMap;

#[derive(Clone, Copy, Debug)]
pub struct DivisionPair {
    pub first: OperationId,
    pub second: OperationId,
}

fn complement(op: GenericOp) -> Option<GenericOp> {
    Some(match op {
        GenericOp::Udiv => GenericOp::Urem,
        GenericOp::Urem => GenericOp::Udiv,
        GenericOp::Sdiv => GenericOp::Srem,
        GenericOp::Srem => GenericOp::Sdiv,
        _ => return None,
    })
}

fn ordinary_memory(cx: &crate::mir::Context, operation: OperationId) -> bool {
    match GenericOp::from_id(cx.opcode(operation)) {
        Some(GenericOp::Load) => matches!(matchers::generic(cx, operation), GenericProps::Load(l) if !l.volatile && l.ordering.is_none()),
        Some(GenericOp::Store) => matches!(matchers::generic(cx, operation), GenericProps::Store(s) if !s.volatile && s.ordering.is_none()),
        _ => false,
    }
}

fn follows(cx: &crate::mir::Context, first: OperationId, incoming: Option<ValueId>) -> bool {
    let mut seen = std::collections::HashSet::new();
    let mut incoming = incoming;
    while let Some(value) = incoming {
        if !seen.insert(value) {
            return false;
        }
        match cx.value(value).owner {
            ValueProducer::Operation(owner) if owner == first => return cx.value(value).ty == Type::State,
            ValueProducer::Operation(owner)
                if cx.operation(owner).block == cx.operation(first).block && ordinary_memory(cx, owner) =>
            {
                incoming = crate::mir::state::optional_input_state(cx, owner);
            }
            _ => return false,
        }
    }
    false
}

fn compatible(cx: &crate::mir::Context, first: OperationId, second: OperationId) -> bool {
    let first_op = GenericOp::from_id(cx.opcode(first));
    if first_op.and_then(complement) != GenericOp::from_id(cx.opcode(second)) {
        return false;
    }
    let first_result = matchers::result_value(cx, first);
    let second_result = matchers::result_value(cx, second);
    if matchers::value_type(cx, first_result) != matchers::value_type(cx, second_result) {
        return false;
    }
    if matchers::data_inputs(cx, first) != matchers::data_inputs(cx, second) {
        return false;
    }
    let before = crate::mir::state::optional_input_state(cx, first);
    let between = crate::mir::state::optional_input_state(cx, second);
    before == between || follows(cx, first, between)
}

/// Both members of each disjoint, state-compatible quotient/remainder pair that one native
/// divide can implement.
pub fn division_pairs(cx: &crate::mir::Context, function: &crate::mir::MIFunction) -> HashMap<OperationId, DivisionPair> {
    let mut result = HashMap::new();
    for &block in function.blocks(cx) {
        let mut previous: Option<OperationId> = None;
        for &operation in cx.block(block).operations() {
            let op = GenericOp::from_id(cx.opcode(operation));
            if op.and_then(complement).is_none() {
                if !ordinary_memory(cx, operation)
                    && cx.operation(operation).results().iter().any(|&r| cx.value(r).ty == Type::State)
                {
                    previous = None;
                }
                continue;
            }
            let value = matchers::result_value(cx, operation);
            let divisor = matchers::operand_value(cx, cx.operation(operation).operands()[1]);
            let integer = matches!(matchers::value_type(cx, value), LlvmType::Integer(bits) if (1..=64).contains(&bits));
            if !integer || matchers::int_constant(cx, divisor).is_some() {
                previous = None;
                continue;
            }
            if let Some(first) = previous
                && compatible(cx, first, operation)
            {
                let pair = DivisionPair { first, second: operation };
                result.insert(first, pair);
                result.insert(operation, pair);
                previous = None;
            } else {
                previous = Some(operation);
            }
        }
    }
    result
}

impl Selector<'_> {
    /// An operand as an input: waiting for its selection unless it is selected already.
    fn input_of(&self, value: ValueId) -> Input {
        if self.is_selected(value) { Input::Now(value) } else { Input::Later(value) }
    }

    pub(super) fn select_divrem_state(&mut self, instruction: OperationId) -> Result<Selected> {
        let (state, _) = self.divrem(instruction)?;
        Ok(state)
    }

    pub(super) fn select_divrem_value(&mut self, instruction: OperationId) -> Result<Selected> {
        let (_, value) = self.divrem(instruction)?;
        Ok(Selected::Value(value))
    }

    /// Normalize a narrow value to the actual LLVM width before a native divide.
    fn divrem_operand(&mut self, block: crate::ir::BlockId, value: ValueId, bits: u32, signed: bool) -> Result<ValueId> {
        if bits == 32 || bits == 64 {
            return Ok(value);
        }
        if (bits == 8 || bits == 16)
            && let Some((load, address)) = self.match_load_address_operand(value, &Fold::default())?
        {
            // The extension loads: `movsbl (mem)` rather than `movzbl` and `movsbl` of the register.
            let opcode = match (signed, bits) {
                (true, 8) => MOVSX32rm8,
                (true, _) => MOVSX32rm16,
                (false, 8) => MOVZX32rm8,
                (false, _) => MOVZX32rm16,
            };
            let state = self.state_input(load);
            let builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
            let builder = self.with_address(builder, "src", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(load, Selected::Value(built.state().expect("the memory form's state")));
            return Ok(built.result("dst"));
        }
        let source = self.input_of(value);
        if signed {
            if bits == 8 || bits == 16 {
                let opcode = if bits == 8 { MOVSX32rr8 } else { MOVSX32rr16 };
                return Ok(self.build(MachineBuilder::new(opcode, block).reg("src", source))?.result("dst"));
            }
            // Discard unused bits, then replicate the narrow sign bit.
            let shift = i128::from((if bits < 32 { 32 } else { 64 }) - bits);
            let (left, right) = if bits < 32 { (SHL32ri, SAR32ri) } else { (SHL64ri, SAR64ri) };
            let shifted = self.build(MachineBuilder::new(left, block).imm("src2", shift).reg("src1", source))?;
            let result = self.build(MachineBuilder::new(right, block).imm("src2", shift).reg("src1", shifted.result("dst")))?;
            return Ok(result.result("dst"));
        }
        if bits == 8 || bits == 16 {
            let opcode = if bits == 8 { MOVZX32rr8 } else { MOVZX32rr16 };
            return Ok(self.build(MachineBuilder::new(opcode, block).reg("src", source))?.result("dst"));
        }
        let mask = (1i128 << bits) - 1;
        if bits < 32 {
            let built = self.build(MachineBuilder::new(AND32ri, block).imm("src2", mask).reg("src1", source))?;
            return Ok(built.result("dst"));
        }
        let built = self.build(MachineBuilder::new(AND64rr, block).reg("src1", source).reg("src2", Input::Empty))?;
        let constant = self.int_constant(&num_bigint::BigInt::from(mask), 64)?;
        self.cx.set_operand(built.empty[0], Some(constant));
        Ok(built.result("dst"))
    }

    fn divrem(&mut self, instruction: OperationId) -> Result<(Selected, ValueId)> {
        let pair = self.divrem_pairs.get(&instruction).copied();
        let result_value = matchers::result_value(self.cx, instruction);
        if let Some(pair) = pair
            && instruction == pair.second
        {
            self.divrem(pair.first)?;
            let state = *self.state_map.get(&instruction).ok_or("the pair's first division selected no state")?;
            let value = *self.value_map.get(&result_value).ok_or("the pair's first division selected no value")?;
            return Ok((state, value));
        }
        let ty = matchers::value_type(self.cx, result_value);
        if matches!(ty, LlvmType::Vector { .. }) {
            return Err("vector division is not selected yet".into());
        }
        let LlvmType::Integer(width) = ty else {
            return Err("Integer division/remainder supports scalar widths 1 to 64".into());
        };
        if !(1..=64).contains(&width) {
            return Err("Integer division/remainder supports scalar widths 1 to 64".into());
        }
        let mut bits = width;
        let opcode_of = GenericOp::from_id(self.cx.opcode(instruction));
        let signed = matches!(opcode_of, Some(GenericOp::Sdiv | GenericOp::Srem));
        let remainder = matches!(opcode_of, Some(GenericOp::Srem | GenericOp::Urem));
        let block = self.parent(instruction);
        let inputs = matchers::data_inputs(self.cx, instruction);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        if let Some(constant) = self.immediate_simple(rhs)
            && constant & ((1i128 << bits) - 1) != 0
        {
            return Err("division by a constant is not selected yet".into());
        }
        let mut fast32 = false;
        if bits == 64 && !signed && unsigned_upper_bound(self.cx, rhs) < 1u128 << 32 {
            if unsigned_upper_bound(self.cx, lhs) < 1u128 << 32 {
                bits = 32;
            } else {
                fast32 = true;
            }
        }
        if fast32 {
            return Err("the fast 32-bit divide of a 64-bit value is not selected yet".into());
        }
        // The native divide reads 32 or 64 bits. Narrow divisors still need their explicit
        // extension; folding those loads would over-read their storage.
        let mut matched = if bits == width && (bits == 32 || bits == 64) {
            self.match_load_address_operand(rhs, &Fold::default())?
        } else {
            None
        };
        let mut state_input = self.state_input(instruction);
        if let Some((load, _)) = matched.as_ref() {
            match self.contract_load_state_public(*load, instruction) {
                Some(contracted) => state_input = contracted,
                None => matched = None,
            }
        }
        lhs = self.divrem_operand(block, lhs, bits, signed)?;
        if matched.is_none() {
            rhs = self.divrem_operand(block, rhs, bits, signed)?;
        }
        let narrow = bits <= 32;
        let high_value;
        let opcode;
        if signed {
            let extend = if narrow { CDQ } else { CQO };
            let (low_key, low_result, high_result) = if narrow { ("eax", "eax", "edx") } else { ("rax", "rax", "rdx") };
            let built = self.build(MachineBuilder::new(extend, block).reg(low_key, self.input_of(lhs)))?;
            lhs = built.result(low_result);
            high_value = built.result(high_result);
            opcode = if narrow { IDIV32r } else { IDIV64r };
        } else {
            // MOV32 zeroes the whole register, including RDX's upper half for DIV64.
            high_value = self.int_constant(&num_bigint::BigInt::from(0), 32)?;
            opcode = if narrow { DIV32r } else { DIV64r };
        }
        let opcode = if matched.is_some() {
            match (signed, bits) {
                (true, 32) => IDIV32m,
                (false, 32) => DIV32m,
                (true, _) => IDIV64m,
                (false, _) => DIV64m,
            }
        } else {
            opcode
        };
        let (low, high, quotient, rest) = if narrow { ("eax", "edx", "eax", "edx") } else { ("rax", "rdx", "rax", "rdx") };
        let mut builder = MachineBuilder::new(opcode, block)
            .state(Input::Later(state_input))
            .reg(low, self.input_of(lhs))
            .reg(high, Input::Now(high_value));
        if let Some((_, address)) = matched.as_ref() {
            builder = self.with_address(builder, "src1", address, false)?;
        } else {
            builder = builder.reg("src1", self.input_of(rhs));
        }
        let built = self.build(builder)?;
        let state = Selected::Value(built.state().expect("a division's state"));
        if let Some((load, _)) = matched {
            self.map_state(load, state);
        }
        let quotient_value = built.result(quotient);
        let remainder_value = built.result(rest);
        let result = if remainder { remainder_value } else { quotient_value };
        self.map_state(instruction, state);
        self.map_value(result_value, result);
        if let Some(pair) = pair {
            let other = pair.second;
            let other_remainder = matches!(GenericOp::from_id(self.cx.opcode(other)), Some(GenericOp::Srem | GenericOp::Urem));
            let other_result = if other_remainder { remainder_value } else { quotient_value };
            if self.state_input(other) == self.state_input(instruction) {
                self.map_state(other, state);
            } else {
                self.builtin_state(other)?;
            }
            let other_value = matchers::result_value(self.cx, other);
            self.map_value(other_value, other_result);
        }
        Ok((state, result))
    }
}

#[allow(dead_code)]
fn unused(_: OperandOwner) {}
