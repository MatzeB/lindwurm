//! Integer addition and subtraction (Python's `_isel_add`, `_isel_sub`, `_isel_add_sub`,
//! `_isel_arithmetic_lea`, `_isel_negation`, `_isel_narrow_memory_binop`).
//!
//! The paths of Python's rules this does not select yet (carry arithmetic on a comparison's
//! flags, BMI2's `bzhi`, vector and fp80 operands) are detected and reported as unsupported, so
//! that what is selected is what Python selects.
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, LlvmType};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;
use num_traits::ToPrimitive;

impl Selector<'_> {
    /// The width an operation computes in: its `bits` or, failing that, its result's.
    pub fn operation_bits(&self, operation: OperationId) -> Result<u32> {
        let result = matchers::result_value(self.cx, operation);
        if let GenericProps::BinOp(binop) = matchers::generic(self.cx, operation)
            && let Some(bits) = binop.operation_bits
            && bits != 0
        {
            return Ok(bits as u32);
        }
        self.gpr_bits(result)
    }

    pub fn is_zero(&self, value: ValueId) -> bool {
        self.immediate_simple(value) == Some(0)
    }

    pub fn is_all_ones(&self, value: ValueId, bits: u32) -> bool {
        self.immediate_simple(value).is_some_and(|v| {
            let mask = (1i128 << bits) - 1;
            v & mask == mask
        })
    }

    /// The same value, or constants of the same bits.
    pub fn same_operand(&self, value: ValueId, other: ValueId) -> bool {
        if value == other {
            return true;
        }
        let constant = self.immediate_simple(value);
        constant.is_some() && constant == self.immediate_simple(other)
    }

    /// Vector and fp80 operations have rules of their own, which are not selected yet.
    pub fn refuse_special_types(&self, operation: OperationId) -> Result<()> {
        let results = self.cx.operation(operation).results();
        for &result in results {
            if self.cx.value(result).ty == crate::mir::Type::State {
                continue;
            }
            if matches!(
                matchers::value_type(self.cx, result),
                LlvmType::Vector { .. } | LlvmType::X86Fp80
            ) {
                return Err("vector and fp80 arithmetic is not selected yet".into());
            }
        }
        Ok(())
    }

    // Carry terms: `a + zext(cmp)` is an `adc` on the comparison's flags (not selected yet).

    /// `(comparison, sign)` for a `zext` (1) or `sext` (-1) of an integer comparison, or one of
    /// floats or doubles, that nothing else reads.
    pub(super) fn match_carry_term_public(&self, value: ValueId) -> Option<(OperationId, i32)> {
        self.match_carry_term(value)
    }

    pub(super) fn schedulable_carry_term_public(
        &self,
        lhs: ValueId,
        rhs: ValueId,
    ) -> Option<(OperationId, i32)> {
        self.schedulable_carry_term(lhs, rhs)
    }

    fn match_carry_term(&self, value: ValueId) -> Option<(OperationId, i32)> {
        let sign = if matchers::matches(self.cx, value, &[GenericOp::Zext]) {
            1
        } else if matchers::matches(self.cx, value, &[GenericOp::Sext]) {
            -1
        } else {
            return None;
        };
        if self.cx.value(value).uses().len() != 1 {
            return None;
        }
        let condition = matchers::input_value(self.cx, value, 0);
        if matchers::value_type(self.cx, condition) != LlvmType::Integer(1) {
            return None;
        }
        if matchers::matches(self.cx, condition, &[GenericOp::Fcmp]) {
            let operand = matchers::input_value(self.cx, condition, 0);
            if !matches!(
                matchers::value_type(self.cx, operand),
                LlvmType::Float | LlvmType::Double
            ) {
                return None;
            }
        } else if !matchers::matches(self.cx, condition, &[GenericOp::Icmp]) {
            return None;
        }
        Some((matchers::defining_op(self.cx, condition)?, sign))
    }

    /// The sum `icmp` compares with one of its operands, unsigned, whose carry it is.
    pub(super) fn carry_sum_public(&self, icmp: OperationId) -> Option<ValueId> {
        self.carry_sum(icmp)
    }

    fn carry_sum(&self, icmp: OperationId) -> Option<ValueId> {
        use crate::mir::generic::Predicate;
        let GenericProps::Compare(compare) = matchers::generic(self.cx, icmp) else {
            return None;
        };
        if self.cx.opcode(icmp) != GenericOp::Icmp.id() {
            return None;
        }
        let inputs = matchers::data_inputs(self.cx, icmp);
        let (total, operand) = match compare.pred {
            Predicate::Ult | Predicate::Uge => (inputs[0], inputs[1]),
            Predicate::Ugt | Predicate::Ule => (inputs[1], inputs[0]),
            _ => return None,
        };
        if !matchers::matches(self.cx, total, &[GenericOp::Add]) {
            return None;
        }
        let add = matchers::defining_op(self.cx, total)?;
        matchers::data_inputs(self.cx, add)
            .into_iter()
            .any(|o| self.same_operand(operand, o))
            .then_some(total)
    }

    /// Whether `value` reads `source` through data or state within `source`'s block; true as well
    /// where that takes too long to say.
    fn computed_from(&self, value: ValueId, source: ValueId) -> bool {
        let block = self.cx.value_block(source);
        let mut pending = vec![value];
        let mut seen = crate::hash::HashSet::default();
        while let Some(current) = pending.pop() {
            if current == source {
                return true;
            }
            if seen.contains(&current) {
                continue;
            }
            let Some(owner) = matchers::defining_op(self.cx, current) else {
                continue;
            };
            if self.cx.value_block(current) != block {
                continue;
            }
            seen.insert(current);
            if seen.len() > 4096 {
                return true;
            }
            pending.extend(
                self.cx
                    .operation(owner)
                    .operands()
                    .iter()
                    .filter_map(|&o| self.cx.operand(o).value),
            );
        }
        false
    }

    fn schedulable_carry_term(&self, lhs: ValueId, rhs: ValueId) -> Option<(OperationId, i32)> {
        let term = self.match_carry_term(rhs)?;
        match self.carry_sum(term.0) {
            None => Some(term),
            Some(total) if lhs == total => Some(term),
            Some(total) => (!self.computed_from(lhs, total)).then_some(term),
        }
    }

    /// Whether a comparison reads the carry out of `add`: compares the sum with one of its
    /// operands, unsigned.
    fn carry_compared(&self, add: OperationId) -> bool {
        use crate::mir::generic::Predicate;
        let total = matchers::result_value(self.cx, add);
        let operands = matchers::data_inputs(self.cx, add);
        for &use_ in self.cx.value(total).uses() {
            let OperandOwner::Operation(user) = self.cx.operand(use_).owner else {
                continue;
            };
            if GenericOp::from_id(self.cx.opcode(user)) != Some(GenericOp::Icmp) {
                continue;
            }
            let inputs = matchers::data_inputs(self.cx, user);
            let (lhs, rhs) = (inputs[0], inputs[1]);
            let GenericProps::Compare(compare) = matchers::generic(self.cx, user) else {
                continue;
            };
            let other = match compare.pred {
                Predicate::Ult | Predicate::Uge => (lhs == total).then_some(rhs),
                Predicate::Ugt | Predicate::Ule => (rhs == total).then_some(lhs),
                _ => continue,
            };
            if let Some(other) = other
                && operands.iter().any(|&o| self.same_operand(other, o))
            {
                return true;
            }
        }
        false
    }

    // Bit-extract masks (`(1 << n) - 1`), which BMI2 selects as `bzhi` (not selected yet).

    pub(super) fn match_low_bit_mask(&self, mask: ValueId, bits: u32) -> Option<ValueId> {
        if self.gpr_bits(mask).ok()? != bits {
            return None;
        }
        if matchers::matches(self.cx, mask, &[GenericOp::Add, GenericOp::Xor]) {
            let one = if matchers::matches(self.cx, mask, &[GenericOp::Add]) {
                1
            } else {
                -1
            };
            let op = matchers::defining_op(self.cx, mask)?;
            let inputs = matchers::data_inputs(self.cx, op);
            for (shifted, constant) in [(inputs[0], inputs[1]), (inputs[1], inputs[0])] {
                if self.is_all_ones(constant, bits)
                    && matchers::matches(self.cx, shifted, &[GenericOp::Shl])
                    && self.cx.value(shifted).uses().len() == 1
                {
                    let shift = matchers::defining_op(self.cx, shifted)?;
                    let shift_inputs = matchers::data_inputs(self.cx, shift);
                    let (base, count) = (shift_inputs[0], shift_inputs[1]);
                    if (one == 1 && self.immediate_simple(base) == Some(1))
                        || (one == -1 && self.is_all_ones(base, bits))
                    {
                        return Some(count);
                    }
                }
            }
            return None;
        }
        if matchers::matches(self.cx, mask, &[GenericOp::Lshr]) {
            let op = matchers::defining_op(self.cx, mask)?;
            let inputs = matchers::data_inputs(self.cx, op);
            let (ones, amount) = (inputs[0], inputs[1]);
            if self.is_all_ones(ones, bits) && self.cx.value(amount).uses().len() == 1 {
                if !matchers::matches(self.cx, amount, &[GenericOp::Sub]) {
                    return None;
                }
                let sub = matchers::defining_op(self.cx, amount)?;
                let parts = matchers::data_inputs(self.cx, sub);
                return (self.immediate_simple(parts[0]) == Some(bits as i128)).then_some(parts[1]);
            }
        }
        None
    }

    /// The shift in (x << s) + x for a multiply on a serial mixing chain (Python
    /// `_serial_multiply_shift`).
    fn serial_multiply_shift(
        &mut self,
        operation: OperationId,
        bits: u32,
        factor: i128,
    ) -> Option<u32> {
        if !self.policy.split_serial_multiply
            || bits != 32
            || !(16 < factor && factor < 1 << 31)
            || (factor - 1) & (factor - 2) != 0
        {
            return None;
        }
        let cx = &*self.cx;
        let block = cx.operation(operation).block;
        let product = cx.operation(operation).results()[0];
        let &[first, second] = cx.value(product).uses() else {
            return None;
        };
        let (OperandOwner::Operation(mut shift), OperandOwner::Operation(mut mixed)) =
            (cx.operand(first).owner, cx.operand(second).owner)
        else {
            return None;
        };
        if cx.opcode(shift) == GenericOp::Xor.id() {
            std::mem::swap(&mut shift, &mut mixed);
        }
        let shifted = cx.operation(shift).results().first().copied();
        if !(cx.opcode(shift) == GenericOp::Shl.id() || cx.opcode(shift) == GenericOp::Lshr.id())
            || cx.opcode(mixed) != GenericOp::Xor.id()
            || cx.operation(shift).block != block
            || cx.operation(mixed).block != block
            || cx.operand(cx.operation(shift).operands()[0]).value != Some(product)
            || matchers::int_constant(
                cx,
                matchers::operand_value(cx, cx.operation(shift).operands()[1]),
            )
            .is_none()
            || !cx
                .operation(mixed)
                .operands()
                .iter()
                .any(|&o| cx.operand(o).value == shifted)
            || shifted.is_none_or(|v| cx.value(v).uses().len() != 1)
        {
            return None;
        }
        let mixed_result = cx.operation(mixed).results()[0];
        let &[next] = cx.value(mixed_result).uses() else {
            return None;
        };
        let OperandOwner::Operation(user) = cx.operand(next).owner else {
            return None;
        };
        if cx.opcode(user) != GenericOp::Mul.id() || cx.operation(user).block != block {
            return None;
        }
        let block = block?;
        let loops = &self.source_loops().info;
        let loop_id = loops.node_to_loop.get(&block).copied()?;
        (loops.loops[loop_id.0].depth != 0).then(|| (factor - 1).trailing_zeros())
    }

    // Rules.

    /// `imul`, which has a three-address form for a constant factor; a small factor is cheaper as
    /// an address computation or a shift. A narrow multiply runs as a 32-bit one.
    pub(super) fn select_mul(&mut self, operation: OperationId) -> Result<Selected> {
        self.refuse_special_types(operation)?;
        if let Some(low) = self.full_product_low(operation)? {
            return Ok(Selected::Value(low));
        }
        let inputs = matchers::data_inputs(self.cx, operation);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        if self.immediate_simple(lhs).is_some() {
            std::mem::swap(&mut lhs, &mut rhs);
        }
        let block = self.parent(operation);
        let bits = self.operation_bits(operation)?;
        if bits > 64 {
            return Err("Multiply width not supported".into());
        }
        let wide = bits > 32;
        let result = matchers::result_value(self.cx, operation);
        // A memory operand reads as many bytes as the instruction is wide.
        let fold_loads = self.gpr_bits(result)? == bits && (bits == 32 || bits == 64);
        let mut factor = self.immediate_simple(rhs);
        if let Some(value) = factor.as_mut() {
            *value &= (1i128 << bits) - 1;
            let value = *value;
            // Two dependent ALU ops can beat one multiply on a serial chain. Keep the compact
            // multiply for independent work and for size.
            if let Some(mix_shift) = self.serial_multiply_shift(operation, bits, value)
                && let Some(source) = self.select_value_now(lhs)?
                && !crate::mir::state::is_arbitrary(self.cx, source)
            {
                let scaled = self
                    .build(
                        MachineBuilder::new(SHL32ri, block)
                            .reg("src1", Input::Now(source))
                            .imm("src2", i128::from(mix_shift)),
                    )?
                    .result("dst");
                let combined = self.build(
                    MachineBuilder::new(ADD32rr, block)
                        .reg("src1", Input::Now(scaled))
                        .reg("src2", Input::Now(source)),
                )?;
                return Ok(Selected::Value(combined.result("dst")));
            }
            if matches!(value, 2 | 3 | 5 | 9) && (bits == 32 || bits == 64) {
                // lea (%r,%r,{1,2,4,8}): no flags, no tie, short encoding.
                if let Some(lea) = self.arithmetic_lea(operation)? {
                    return Ok(lea);
                }
            }
            if value > 1 && value & (value - 1) == 0 {
                let opcode = if wide { SHL64ri } else { SHL32ri };
                let shift = i128::from(value.trailing_zeros());
                let built = self.build(
                    MachineBuilder::new(opcode, block)
                        .imm("src2", shift)
                        .reg("src1", Input::Later(lhs)),
                )?;
                return Ok(Selected::Value(built.result("dst")));
            }
        }
        let imm = if bits >= 32 {
            self.arithmetic_immediate(rhs)
        } else {
            factor
        };
        if let Some(imm) = imm {
            let matched = if fold_loads {
                self.match_load_address_operand(lhs, &Fold::default())?
            } else {
                None
            };
            if let Some((load, address)) = matched {
                let opcode = if wide { IMUL64rmi32 } else { IMUL32rmi };
                let state = self.state_input(load);
                let builder = MachineBuilder::new(opcode, block)
                    .state(Input::Later(state))
                    .imm("src2", imm);
                let builder = self.with_address(builder, "src1", &address, false)?;
                let built = self.build(builder)?;
                self.map_state(
                    load,
                    Selected::Value(built.state().expect("the memory form's state")),
                );
                return Ok(Selected::Value(built.result("dst")));
            }
            let opcode = if wide { IMUL64rri32 } else { IMUL32rri };
            let built = self.build(
                MachineBuilder::new(opcode, block)
                    .imm("src2", imm)
                    .reg("src1", Input::Later(lhs)),
            )?;
            return Ok(Selected::Value(built.result("dst")));
        }
        let mut matched = None;
        if fold_loads {
            // Either factor may come from memory.
            matched = self.match_load_address_operand(rhs, &Fold::default())?;
            if matched.is_none() {
                matched = self.match_load_address_operand(lhs, &Fold::default())?;
                if matched.is_some() {
                    std::mem::swap(&mut lhs, &mut rhs);
                }
            }
        }
        if let Some((load, address)) = matched {
            let opcode = if wide { IMUL64rm } else { IMUL32rm };
            let state = self.state_input(load);
            let builder = MachineBuilder::new(opcode, block)
                .state(Input::Later(state))
                .reg("src1", Input::Later(lhs));
            let builder = self.with_address(builder, "src2", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
            return Ok(Selected::Value(built.result("dst")));
        }
        let opcode = if wide { IMUL64rr } else { IMUL32rr };
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .reg("src1", Input::Later(lhs))
                .reg("src2", Input::Later(rhs)),
        )?;
        Ok(Selected::Value(built.result("dst")))
    }

    pub(super) fn select_add(&mut self, operation: OperationId) -> Result<Selected> {
        self.refuse_special_types(operation)?;
        if let Some(selected) = self.carry_arithmetic(operation, false)? {
            return Ok(selected);
        }
        let _result = matchers::result_value(self.cx, operation);
        if let Some(selected) = self.low_bit_mask_alone(operation)? {
            return Ok(selected);
        }
        // A sum whose carry a comparison reads is an `add`, not a LEA, so that the comparison
        // can take its flags.
        let lea = !self.carry_compared(operation);
        self.add_sub(operation, false, lea)
    }

    pub(super) fn select_sub(&mut self, operation: OperationId) -> Result<Selected> {
        self.refuse_special_types(operation)?;
        if let Some(selected) = self.carry_arithmetic(operation, true)? {
            return Ok(selected);
        }
        if let Some(negation) = self.select_negation(operation)? {
            return Ok(negation);
        }
        self.add_sub(operation, true, true)
    }

    /// `0 - x` is `neg`, rather than a zeroed register and `sub`.
    fn select_negation(&mut self, sub: OperationId) -> Result<Option<Selected>> {
        let inputs = matchers::data_inputs(self.cx, sub);
        let (lhs, rhs) = (inputs[0], inputs[1]);
        let bits = self.operation_bits(sub)?;
        let zero = matchers::int_constant(self.cx, lhs).is_some_and(|c| c.to_i128() == Some(0));
        if !zero || (bits != 32 && bits != 64) {
            return Ok(None);
        }
        let opcode = if bits == 64 { NEG64r } else { NEG32r };
        let block = self.parent(sub);
        let built =
            self.build(MachineBuilder::new(opcode, block).reg("src1", Input::Later(rhs)))?;
        Ok(Some(Selected::Value(built.result("dst"))))
    }

    /// Fold a byte or word load using arithmetic of the same logical width; there is no r32,m8
    /// or r32,m16 form with an implicit extension.
    pub(super) fn narrow_memory_binop(
        &mut self,
        instruction: OperationId,
    ) -> Result<Option<Selected>> {
        let result = matchers::result_value(self.cx, instruction);
        let bits = self.gpr_bits(result)?;
        if bits != 8 && bits != 16 {
            return Ok(None);
        }
        let inputs = matchers::data_inputs(self.cx, instruction);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        if self.arithmetic_immediate(rhs).is_some() {
            return Ok(None);
        }
        let opcode_of = GenericOp::from_id(self.cx.opcode(instruction));
        let mut matched = self.match_load_address_operand(rhs, &Fold::default())?;
        if matched.is_none() && opcode_of != Some(GenericOp::Sub) {
            matched = self.match_load_address_operand(lhs, &Fold::default())?;
            if matched.is_some() {
                std::mem::swap(&mut lhs, &mut rhs);
            }
        }
        let Some((load, address)) = matched else {
            return Ok(None);
        };
        if self.gpr_bits(rhs)? != bits {
            return Ok(None);
        }
        let wide = bits == 16;
        let opcode = match (opcode_of, wide) {
            (Some(GenericOp::Add), false) => ADD8rm,
            (Some(GenericOp::Add), true) => ADD16rm,
            (Some(GenericOp::Sub), false) => SUB8rm,
            (Some(GenericOp::Sub), true) => SUB16rm,
            (Some(GenericOp::And), false) => AND8rm,
            (Some(GenericOp::And), true) => AND16rm,
            (Some(GenericOp::Or), false) => OR8rm,
            (Some(GenericOp::Or), true) => OR16rm,
            (Some(GenericOp::Xor), false) => XOR8rm,
            (Some(GenericOp::Xor), true) => XOR16rm,
            _ => return Ok(None),
        };
        let block = self.parent(instruction);
        let state = self.state_input(load);
        let builder = MachineBuilder::new(opcode, block)
            .state(Input::Later(state))
            .reg("src1", Input::Later(lhs));
        let builder = self.with_address(builder, "src2", &address, false)?;
        let built = self.build(builder)?;
        self.map_state(
            load,
            Selected::Value(built.state().expect("the memory form's state")),
        );
        Ok(Some(Selected::Value(built.result("dst"))))
    }

    /// `add`/`sub`, or a LEA where the address arithmetic covers it and `lea` allows: three
    /// address, no flags, no tie.
    pub(super) fn add_sub(
        &mut self,
        binop: OperationId,
        subtract: bool,
        lea: bool,
    ) -> Result<Selected> {
        if let Some(selected) = self.narrow_memory_binop(binop)? {
            return Ok(selected);
        }
        let inputs = matchers::data_inputs(self.cx, binop);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        let block = self.parent(binop);
        let bits = self.operation_bits(binop)?;
        if bits > 64 || (32 < bits && bits < 64) {
            return Err("Add/subtract width not supported".into());
        }
        let result = matchers::result_value(self.cx, binop);
        // Widened arithmetic preserves the low logical bits. Folding its source load could read
        // beyond the original access, so retain that width check.
        let narrow = self.gpr_bits(result)? != bits;
        let (immediate, memory, register) = match (subtract, bits == 64) {
            (true, true) => (SUB64ri32, SUB64rm, SUB64rr),
            (true, false) => (SUB32ri, SUB32rm, SUB32rr),
            (false, true) => (ADD64ri32, ADD64rm, ADD64rr),
            (false, false) => (ADD32ri, ADD32rm, ADD32rr),
        };
        let imm = self.arithmetic_immediate(rhs);
        let fold = imm.is_none() && !narrow;
        let mut matched = if fold {
            self.match_load_address_operand(rhs, &Fold::default())?
        } else {
            None
        };
        if matched.is_none() && fold && !subtract {
            // An add reads either operand from memory; a LEA neither.
            matched = self.match_load_address_operand(lhs, &Fold::default())?;
            if matched.is_some() {
                std::mem::swap(&mut lhs, &mut rhs);
            }
        }
        if matched.is_none()
            && lea
            && let Some(address) = self.arithmetic_lea(binop)?
        {
            return Ok(address);
        }
        if let Some(imm) = imm {
            let builder = MachineBuilder::new(immediate, block)
                .imm("src2", imm)
                .reg("src1", Input::Later(lhs));
            let built = self.build(builder)?;
            return Ok(Selected::Value(built.result("dst")));
        }
        if let Some((load, address)) = matched {
            let state = self.state_input(load);
            let builder = MachineBuilder::new(memory, block)
                .state(Input::Later(state))
                .reg("src1", Input::Later(lhs));
            let builder = self.with_address(builder, "src2", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
            return Ok(Selected::Value(built.result("dst")));
        }
        let builder = MachineBuilder::new(register, block)
            .reg("src1", Input::Later(lhs))
            .reg("src2", Input::Later(rhs));
        let built = self.build(builder)?;
        Ok(Selected::Value(built.result("dst")))
    }

    pub(super) fn arithmetic_lea_public(&mut self, binop: OperationId) -> Result<Option<Selected>> {
        self.arithmetic_lea(binop)
    }

    /// The arithmetic as a LEA, if the address arithmetic covers it.
    ///
    /// An operation on a narrower integer computes in its 32-bit carrier, as legalization made
    /// it: the low bits of the LEA64_32r's sum are its result. One of 33 to 63 bits, such as a
    /// shift of an i35 that legalization gave no operation width, is asked for as 64-bit address
    /// arithmetic, whose terms are 64-bit integers and pointers: its own narrower value is none,
    /// so it is not folded and the caller selects the operation itself.
    fn arithmetic_lea(&mut self, binop: OperationId) -> Result<Option<Selected>> {
        let bits = if self.operation_bits(binop)? <= 32 {
            32
        } else {
            64
        };
        let source_value = matchers::result_value(self.cx, binop);
        let found = self.match_address(source_value, bits, true, false)?;
        if found.base == Some(source_value) || found.index == Some(source_value) {
            return Ok(None);
        }
        if found.base.is_none() && found.index.is_none() {
            // Constant operands: an absolute `lea 1, %r` is a long `mov`.
            return Ok(None);
        }
        let opcode = if bits == 64 { LEA64r } else { LEA64_32r };
        let block = self.parent(binop);
        let builder = self.with_address(MachineBuilder::new(opcode, block), "src", &found, true)?;
        let built = self.build(builder)?;
        Ok(Some(Selected::Value(built.result("dst"))))
    }
}
