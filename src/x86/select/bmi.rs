//! The BMI and BMI2 idioms (Python's `_isel_and_not`, `_isel_clear_lowest_bit`,
//! `_isel_lowest_bit`, `_isel_mask_to_lowest_bit`, `_isel_low_bit_mask*`, `_bzhi`,
//! `_bmi_and_idiom` and `select_bit_scan_index`).
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, LlvmType};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::{FeatureBMI, FeatureBMI2, FeatureLZCNT, TuningFastLZCNT};
use crate::x86::instructions::*;

impl Selector<'_> {
    /// `y` if `value` is `xor y, -1` at `bits` and nothing else reads it.
    pub(super) fn complement(&self, value: ValueId, bits: u32) -> Option<ValueId> {
        if !matchers::matches(self.cx, value, &[GenericOp::Xor])
            || self.cx.value(value).uses().len() != 1
        {
            return None;
        }
        let op = matchers::defining_op(self.cx, value)?;
        let inputs = matchers::data_inputs(self.cx, op);
        let mask = (1i128 << bits) - 1;
        for (operand, other) in [(inputs[1], inputs[0]), (inputs[0], inputs[1])] {
            if self
                .immediate_simple(operand)
                .is_some_and(|c| c & mask == mask)
            {
                return Some(other);
            }
        }
        None
    }

    /// The canonical parallel AND/ANDN/OR group of the parallel bit choice rule in dependency
    /// order (Python `_isel_parallel_and_or`): the untied ANDN ahead of the tied AND and OR.
    pub(super) fn parallel_and_or(&mut self, root: OperationId) -> Result<Option<ValueId>> {
        if !self.policy.features.contains(FeatureBMI) {
            return Ok(None);
        }
        let bits = self.operation_bits(root)?;
        if bits != 32 && bits != 64 {
            return Ok(None);
        }
        let inputs = matchers::data_inputs(self.cx, root);
        let (positive, negative) = (inputs[0], inputs[1]);
        if [positive, negative].iter().any(|&value| {
            !matchers::matches(self.cx, value, &[GenericOp::And])
                || matchers::data_uses(self.cx, value).len() != 1
                || self.value_map.contains_key(&value)
        }) {
            return Ok(None);
        }
        let negative_parts = matchers::data_inputs(
            self.cx,
            matchers::defining_op(self.cx, negative).expect("an and"),
        );
        let (complement, base) = (negative_parts[0], negative_parts[1]);
        let Some(mask) = self.complement(complement, bits) else {
            return Ok(None);
        };
        let positive_parts = matchers::data_inputs(
            self.cx,
            matchers::defining_op(self.cx, positive).expect("an and"),
        );
        let (other, positive_mask) = (positive_parts[0], positive_parts[1]);
        if positive_mask != mask
            || [base, other, mask]
                .iter()
                .any(|&value| self.immediate_simple(value).is_some())
        {
            return Ok(None);
        }
        let block = self.parent(root);
        let wide = bits == 64;
        // ANDN complements src1. Both mask reads use the same value-map entry.
        let inverted = self.build(
            MachineBuilder::new(if wide { ANDN64rr } else { ANDN32rr }, block)
                .reg("src1", Input::Later(mask))
                .reg("src2", Input::Later(base)),
        )?;
        let selected = self.build(
            MachineBuilder::new(if wide { AND64rr } else { AND32rr }, block)
                .reg("src1", Input::Later(other))
                .reg("src2", Input::Later(mask)),
        )?;
        let joined = self.build(
            MachineBuilder::new(if wide { OR64rr } else { OR32rr }, block)
                .reg("src1", Input::Now(selected.result("dst")))
                .reg("src2", Input::Now(inverted.result("dst"))),
        )?;
        Ok(Some(joined.result("dst")))
    }

    fn operation_or_result_bits(&self, operation: OperationId) -> Result<u32> {
        self.operation_bits(operation)
    }

    /// `(x >> shift) & (2^n - 1)` as BMI's `bextr`, where the CPU has a fast one, inside a loop
    /// nest that calls no function.
    pub(super) fn bit_extract(&mut self, operation: OperationId) -> Result<Option<Selected>> {
        use crate::x86::features::TuningFastBEXTR;
        let features = &self.policy.features;
        if !features.contains(FeatureBMI) || !features.contains(TuningFastBEXTR) {
            return Ok(None);
        }
        let Some(block) = self.cx.operation(operation).block else {
            return Ok(None);
        };
        let Some(mut loop_id) = self.source_loops().info.node_to_loop.get(&block).copied() else {
            return Ok(None);
        };
        if self.source_loops().info.loops[loop_id.0].depth == 0 {
            return Ok(None);
        }
        // Placement hoists the constant in front of the outermost loop: no call may come between
        // it and the BEXTRs.
        loop {
            let info = &self.source_loops().info;
            match info.loops[loop_id.0].parent {
                Some(parent) if info.loops[parent.0].depth > 0 => loop_id = parent,
                _ => break,
            }
        }
        if self.loop_calls(loop_id) {
            return Ok(None);
        }
        let bits = self.gpr_bits(matchers::result_value(self.cx, operation))?;
        if bits != 32 && bits != 64 {
            return Ok(None);
        }
        let inputs = matchers::data_inputs(self.cx, operation);
        for (mask_value, shifted) in [(inputs[1], inputs[0]), (inputs[0], inputs[1])] {
            let Some(mask) = self.immediate_simple(mask_value) else {
                continue;
            };
            if !matchers::matches(self.cx, shifted, &[GenericOp::Lshr, GenericOp::Ashr])
                || self.gpr_bits(shifted).ok() != Some(bits)
                || self.cx.value(shifted).uses().len() != 1
            {
                continue;
            }
            let mask = mask & ((1i128 << bits) - 1);
            if mask == 0 || mask & (mask + 1) != 0 {
                continue;
            }
            let shift_op = matchers::defining_op(self.cx, shifted).expect("a shift");
            let parts = matchers::data_inputs(self.cx, shift_op);
            let (source, count_value) = (parts[0], parts[1]);
            let shift = self.immediate_simple(count_value);
            let width = 128 - (mask as u128).leading_zeros() as i128;
            let Some(shift) = shift else { continue };
            if !(0 < shift && shift < i128::from(bits))
                || shift + width > i128::from(bits)
                || (shift == 8 && width == 8)
            {
                continue;
            }
            let block = self.parent(operation);
            let control = self.int_constant(&num_bigint::BigInt::from(shift | width << 8), bits)?;
            let matched = if matchers::value_type(self.cx, source) == LlvmType::Integer(bits) {
                self.match_load_address_operand(source, &Fold::default())?
            } else {
                None
            };
            let built = if let Some((load, address)) = matched {
                let opcode = if bits == 64 { BEXTR64rm } else { BEXTR32rm };
                let state = self.state_input(load);
                let builder = MachineBuilder::new(opcode, block)
                    .state(Input::Later(state))
                    .reg("src2", Input::Now(control));
                let builder = self.with_address(builder, "src1", &address, false)?;
                let built = self.build(builder)?;
                self.map_state(
                    load,
                    Selected::Value(built.state().expect("the memory form's state")),
                );
                built
            } else {
                let opcode = if bits == 64 { BEXTR64rr } else { BEXTR32rr };
                self.build(
                    MachineBuilder::new(opcode, block)
                        .reg("src1", self.input_of(source))
                        .reg("src2", Input::Now(control)),
                )?
            };
            return Ok(Some(Selected::Value(built.result("dst"))));
        }
        Ok(None)
    }

    /// `x & ~y` as BMI's `andn`: untied, and no `not` of its own. `x` may be a load of the full
    /// width, which folds into the memory form.
    pub(super) fn and_not(&mut self, operation: OperationId) -> Result<Option<Selected>> {
        if !self.policy.features.contains(FeatureBMI) {
            return Ok(None);
        }
        let bits = self.operation_or_result_bits(operation)?;
        if bits != 32 && bits != 64 {
            return Ok(None);
        }
        let inputs = matchers::data_inputs(self.cx, operation);
        let (lhs, rhs) = (inputs[0], inputs[1]);
        for (value, other) in [(rhs, lhs), (lhs, rhs)] {
            let Some(complemented) = self.complement(value, bits) else {
                continue;
            };
            let block = self.parent(operation);
            // A narrower load keeps its width: the memory form would read more.
            let matched = if matchers::value_type(self.cx, other) == LlvmType::Integer(bits) {
                self.match_load_address_operand(other, &Fold::default())?
            } else {
                None
            };
            let built = if let Some((load, address)) = matched {
                let opcode = if bits == 64 { ANDN64rm } else { ANDN32rm };
                let state = self.state_input(load);
                let builder = MachineBuilder::new(opcode, block)
                    .state(Input::Later(state))
                    .reg("src1", self.input_of(complemented));
                let builder = self.with_address(builder, "src2", &address, false)?;
                let built = self.build(builder)?;
                self.map_state(
                    load,
                    Selected::Value(built.state().expect("the memory form's state")),
                );
                built
            } else {
                let opcode = if bits == 64 { ANDN64rr } else { ANDN32rr };
                self.build(
                    MachineBuilder::new(opcode, block)
                        .reg("src1", self.input_of(complemented))
                        .reg("src2", self.input_of(other)),
                )?
            };
            return Ok(Some(Selected::Value(built.result("dst"))));
        }
        Ok(None)
    }

    /// Whether `and` is selected as BMI's ANDN, BLSR or BLSI, or BMI2's BZHI, whose flags a zero
    /// or sign test can read instead of a TEST of the AND's operands.
    pub(super) fn bmi_and_idiom(&self, and: OperationId, bits: u32) -> bool {
        let result = matchers::result_value(self.cx, and);
        if (bits != 32 && bits != 64) || self.gpr_bits(result).ok() != Some(bits) {
            return false;
        }
        let inputs = matchers::data_inputs(self.cx, and);
        let (lhs, rhs) = (inputs[0], inputs[1]);
        if self.policy.features.contains(FeatureBMI2)
            && [lhs, rhs].iter().any(|&mask| {
                (self.match_low_bit_mask(mask, bits).is_some()
                    || self.wide_constant_low_bit_mask(mask, bits).is_some())
                    && self.low_bit_mask_dies(mask, bits)
            })
        {
            return true;
        }
        if !self.policy.features.contains(FeatureBMI) {
            return false;
        }
        for (inner, source) in [(rhs, lhs), (lhs, rhs)] {
            if self.complement(inner, bits).is_some() {
                return true;
            }
            if self.cx.value(inner).uses().len() != 1
                || !matchers::matches(self.cx, inner, &[GenericOp::Add, GenericOp::Sub])
            {
                continue;
            }
            let inner_op = matchers::defining_op(self.cx, inner).expect("an add or sub");
            let parts = matchers::data_inputs(self.cx, inner_op);
            let (first, second) = (parts[0], parts[1]);
            if matchers::matches(self.cx, inner, &[GenericOp::Add]) {
                if (first == source && self.is_all_ones(second, bits))
                    || (second == source && self.is_all_ones(first, bits))
                {
                    return true;
                }
            } else if (first == source && self.immediate_simple(second) == Some(1))
                || (second == source && self.immediate_simple(first) == Some(0))
            {
                return true;
            }
        }
        false
    }

    /// `count` without the zero extensions BZHI need not see: it reads the low 8 bits of its
    /// index.
    fn bzhi_index(&self, count: ValueId) -> ValueId {
        let mut count = count;
        while matchers::matches(self.cx, count, &[GenericOp::Zext]) {
            let source = matchers::input_value(self.cx, count, 0);
            if self.gpr_bits(source).ok().is_none_or(|b| b < 8) {
                break;
            }
            count = source;
        }
        count
    }

    /// The count of a qword low-bit mask that needs a register constant (Python
    /// `_wide_constant_low_bit_mask`). Dword masks fit AND's immediate; the qword mask of 32 low
    /// bits is a zero-extending move. BZHI makes larger masks untied and replaces their movabs
    /// constant with a small, shareable index.
    fn wide_constant_low_bit_mask(&self, mask: ValueId, bits: u32) -> Option<u32> {
        if bits != 64 {
            return None;
        }
        let constant = (self.immediate_simple(mask)? as u128) & u128::from(u64::MAX);
        let count = 128 - constant.leading_zeros();
        (32 < count && count < 64 && constant & (constant + 1) == 0).then_some(count)
    }

    /// Whether every reader of `mask` is a full-width AND, which BZHI then replaces.
    fn low_bit_mask_dies(&self, mask: ValueId, bits: u32) -> bool {
        self.cx.value(mask).uses().iter().all(|&u| {
            matches!(self.cx.operand(u).owner, crate::ir::OperandOwner::Operation(user)
                if GenericOp::from_id(self.cx.opcode(user)) == Some(GenericOp::And)
                    && self.gpr_bits(matchers::result_value(self.cx, user)).ok() == Some(bits))
        })
    }

    /// BZHI of `source` for `consumer`, keeping the `count` low bits; a full-width load of
    /// `source` that only `consumer` and the operations it `absorbed` read is the memory operand.
    fn bzhi(
        &mut self,
        consumer: OperationId,
        source: ValueId,
        count: BzhiCount,
        bits: u32,
        absorbed: Vec<OperationId>,
    ) -> Result<ValueId> {
        let block = self.parent(consumer);
        let index = match count {
            BzhiCount::Value(count) => Some(self.bzhi_index(count)),
            BzhiCount::Constant(_) => None,
        };
        let matched = if self.gpr_bits(source).ok() == Some(bits) {
            let fold = Fold {
                hoist_consumer: Some(consumer),
                hoist_inputs: Some(match index {
                    Some(index) => vec![source, index],
                    None => vec![source],
                }),
                preserve_volatile: true,
                absorbed,
            };
            self.match_load_address_operand(source, &fold)?
        } else {
            None
        };
        let matched = matched.filter(|(load, _)| match matchers::generic(self.cx, *load) {
            GenericProps::Load(l) => l.memory_bits.map_or(bits, |m| m as u32) == bits,
            _ => true,
        });
        let built = if let Some((load, address)) = matched {
            let opcode = if bits == 64 { BZHI64rm } else { BZHI32rm };
            let state = self.state_input(load);
            let index = self.bzhi_index_input(index, count)?;
            let builder = MachineBuilder::new(opcode, block)
                .state(Input::Later(state))
                .reg("src2", index);
            let builder = self.with_address(builder, "src1", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
            built
        } else {
            let opcode = if bits == 64 { BZHI64rr } else { BZHI32rr };
            let source = self.input_of(source);
            let index = self.bzhi_index_input(index, count)?;
            self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", source)
                    .reg("src2", index),
            )?
        };
        Ok(built.result("dst"))
    }

    /// BZHI's index operand: a constant count as a 32-bit constant, or the count's value.
    fn bzhi_index_input(&mut self, index: Option<ValueId>, count: BzhiCount) -> Result<Input> {
        Ok(match (index, count) {
            (_, BzhiCount::Constant(count)) => {
                Input::Now(self.int_constant(&num_bigint::BigInt::from(count), 32)?)
            }
            (Some(index), _) => self.input_of(index),
            (None, BzhiCount::Value(_)) => unreachable!("a value count has its index"),
        })
    }

    /// `x & mask` as BZHI for a full-width scalar integer, where `mask` keeps the `n` low bits
    /// and dies with the ANDs.
    pub(super) fn low_bit_mask_and(&mut self, operation: OperationId) -> Result<Option<Selected>> {
        if !self.policy.features.contains(FeatureBMI2) {
            return Ok(None);
        }
        let bits = self.gpr_bits(matchers::result_value(self.cx, operation))?;
        if bits != 32 && bits != 64 {
            return Ok(None);
        }
        let inputs = matchers::data_inputs(self.cx, operation);
        for (mask, source) in [(inputs[1], inputs[0]), (inputs[0], inputs[1])] {
            if let Some(constant) = self.wide_constant_low_bit_mask(mask, bits)
                && self.low_bit_mask_dies(mask, bits)
            {
                return Ok(Some(Selected::Value(self.bzhi(
                    operation,
                    source,
                    BzhiCount::Constant(constant),
                    bits,
                    Vec::new(),
                )?)));
            }
            if let Some(count) = self.match_low_bit_mask(mask, bits)
                && self.low_bit_mask_dies(mask, bits)
            {
                return Ok(Some(Selected::Value(self.bzhi(
                    operation,
                    source,
                    BzhiCount::Value(count),
                    bits,
                    Vec::new(),
                )?)));
            }
        }
        Ok(None)
    }

    /// `(x << (bits - n)) >> (bits - n)`, the `n` low bits of `x`, as BZHI.
    pub(super) fn low_bits_by_shifts(&mut self, lshr: OperationId) -> Result<Option<Selected>> {
        if !self.policy.features.contains(FeatureBMI2) {
            return Ok(None);
        }
        let bits = self.gpr_bits(matchers::result_value(self.cx, lshr))?;
        if bits != 32 && bits != 64 {
            return Ok(None);
        }
        let inputs = matchers::data_inputs(self.cx, lshr);
        let (shifted, amount) = (inputs[0], inputs[1]);
        if !matchers::matches(self.cx, shifted, &[GenericOp::Shl])
            || self.cx.value(shifted).uses().len() != 1
        {
            return Ok(None);
        }
        let shift = matchers::defining_op(self.cx, shifted).expect("a shift");
        let shift_inputs = matchers::data_inputs(self.cx, shift);
        let (source, inner_amount) = (shift_inputs[0], shift_inputs[1]);
        if inner_amount != amount || !matchers::matches(self.cx, amount, &[GenericOp::Sub]) {
            return Ok(None);
        }
        let sub = matchers::defining_op(self.cx, amount).expect("a subtraction");
        let parts = matchers::data_inputs(self.cx, sub);
        if self.immediate_simple(parts[0]) != Some(i128::from(bits)) {
            return Ok(None);
        }
        Ok(Some(Selected::Value(self.bzhi(
            lshr,
            source,
            BzhiCount::Value(parts[1]),
            bits,
            vec![shift],
        )?)))
    }

    /// `(1 << n) - 1` with readers other than ANDs as BZHI of all ones.
    pub(super) fn low_bit_mask_alone(&mut self, add: OperationId) -> Result<Option<Selected>> {
        if !self.policy.features.contains(FeatureBMI2) {
            return Ok(None);
        }
        let mask = matchers::result_value(self.cx, add);
        let bits = self.gpr_bits(mask)?;
        if bits != 32 && bits != 64 {
            return Ok(None);
        }
        let Some(count) = self.match_low_bit_mask(mask, bits) else {
            return Ok(None);
        };
        if !matchers::matches(self.cx, mask, &[GenericOp::Add]) {
            return Ok(None);
        }
        let opcode = if bits == 64 { BZHI64rr } else { BZHI32rr };
        let block = self.parent(add);
        let builder = MachineBuilder::new(opcode, block)
            .reg("src1", Input::Empty)
            .reg("src2", self.input_of(self.bzhi_index(count)));
        let built = self.build(builder)?;
        // The all-ones source is made after the instruction that reads it.
        let ones = self.int_constant(&num_bigint::BigInt::from(-1), bits)?;
        self.cx.set_operand(built.empty[0], Some(ones));
        Ok(Some(Selected::Value(built.result("dst"))))
    }

    /// BLSR, BLSI or BLSMSK of `source` for `outer`, which absorbs `inner`, the decrement or
    /// negation of `source`; a full-width load of `source` that only these two read folds into
    /// the memory form.
    fn lowest_bit_idiom(
        &mut self,
        outer: OperationId,
        inner: OperationId,
        source: ValueId,
        bits: u32,
        forms: [Opcode; 4],
    ) -> Result<Selected> {
        let [register32, register64, memory32, memory64] = forms;
        let block = self.parent(outer);
        let matched = if matchers::value_type(self.cx, source) == LlvmType::Integer(bits) {
            let fold = Fold {
                hoist_consumer: Some(outer),
                hoist_inputs: Some(vec![source]),
                absorbed: vec![inner],
                ..Fold::default()
            };
            self.match_load_address_operand(source, &fold)?
        } else {
            None
        };
        let built = if let Some((load, address)) = matched {
            let opcode = if bits == 64 { memory64 } else { memory32 };
            let state = self.state_input(load);
            let builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
            let builder = self.with_address(builder, "src1", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
            built
        } else {
            let opcode = if bits == 64 { register64 } else { register32 };
            self.build(MachineBuilder::new(opcode, block).reg("src1", self.input_of(source)))?
        };
        Ok(Selected::Value(built.result("dst")))
    }

    /// The decrement `value` of `source` (`source + -1` or `source - 1`), if it is one.
    fn decrement_of(
        &self,
        decremented: ValueId,
        source: ValueId,
        bits: u32,
        allow_all_ones_add: bool,
    ) -> bool {
        if !matchers::matches(self.cx, decremented, &[GenericOp::Add, GenericOp::Sub])
            || self.gpr_bits(decremented).ok() != Some(bits)
            || self.cx.value(decremented).uses().len() != 1
        {
            return false;
        }
        let op = matchers::defining_op(self.cx, decremented).expect("an add or sub");
        let parts = matchers::data_inputs(self.cx, op);
        let (first, second) = (parts[0], parts[1]);
        if matchers::matches(self.cx, decremented, &[GenericOp::Add]) {
            allow_all_ones_add
                && ((first == source && self.is_all_ones(second, bits))
                    || (second == source && self.is_all_ones(first, bits)))
        } else {
            first == source && self.immediate_simple(second) == Some(1)
        }
    }

    /// BMI's BLSR for full-width `x & (x - 1)`, with a private decrement.
    pub(super) fn clear_lowest_bit(&mut self, operation: OperationId) -> Result<Option<Selected>> {
        if !self.policy.features.contains(FeatureBMI) {
            return Ok(None);
        }
        let bits = self.gpr_bits(matchers::result_value(self.cx, operation))?;
        if bits != 32 && bits != 64 {
            return Ok(None);
        }
        let inputs = matchers::data_inputs(self.cx, operation);
        for (decremented, source) in [(inputs[1], inputs[0]), (inputs[0], inputs[1])] {
            if !self.decrement_of(decremented, source, bits, true) {
                continue;
            }
            let inner = matchers::defining_op(self.cx, decremented).expect("a decrement");
            return Ok(Some(self.lowest_bit_idiom(
                operation,
                inner,
                source,
                bits,
                [BLSR32rr, BLSR64rr, BLSR32rm, BLSR64rm],
            )?));
        }
        Ok(None)
    }

    /// BMI's BLSI for full-width `x & -x`, with a private negation.
    pub(super) fn lowest_bit(&mut self, operation: OperationId) -> Result<Option<Selected>> {
        if !self.policy.features.contains(FeatureBMI) {
            return Ok(None);
        }
        let bits = self.gpr_bits(matchers::result_value(self.cx, operation))?;
        if bits != 32 && bits != 64 {
            return Ok(None);
        }
        let inputs = matchers::data_inputs(self.cx, operation);
        for (negated, source) in [(inputs[1], inputs[0]), (inputs[0], inputs[1])] {
            if !matchers::matches(self.cx, negated, &[GenericOp::Sub])
                || self.gpr_bits(negated).ok() != Some(bits)
                || self.cx.value(negated).uses().len() != 1
            {
                continue;
            }
            let inner = matchers::defining_op(self.cx, negated).expect("a subtraction");
            let parts = matchers::data_inputs(self.cx, inner);
            if parts[1] != source || self.immediate_simple(parts[0]) != Some(0) {
                continue;
            }
            return Ok(Some(self.lowest_bit_idiom(
                operation,
                inner,
                source,
                bits,
                [BLSI32rr, BLSI64rr, BLSI32rm, BLSI64rm],
            )?));
        }
        Ok(None)
    }

    /// BMI's BLSMSK for full-width `x ^ (x - 1)`, with a private decrement.
    pub(super) fn mask_to_lowest_bit(
        &mut self,
        operation: OperationId,
    ) -> Result<Option<Selected>> {
        if !self.policy.features.contains(FeatureBMI) {
            return Ok(None);
        }
        let bits = self.gpr_bits(matchers::result_value(self.cx, operation))?;
        if bits != 32 && bits != 64 {
            return Ok(None);
        }
        let inputs = matchers::data_inputs(self.cx, operation);
        for (decremented, source) in [(inputs[1], inputs[0]), (inputs[0], inputs[1])] {
            if !self.decrement_of(decremented, source, bits, true) {
                continue;
            }
            let inner = matchers::defining_op(self.cx, decremented).expect("a decrement");
            return Ok(Some(self.lowest_bit_idiom(
                operation,
                inner,
                source,
                bits,
                [BLSMSK32rr, BLSMSK64rr, BLSMSK32rm, BLSMSK64rm],
            )?));
        }
        Ok(None)
    }

    /// Fold a private poison-on-zero `ctlz` XOR width-1 to a BSR index. Keeps LZCNT on targets
    /// that tune it faster than BSR. No flags of the XOR survive this fold.
    pub(super) fn bit_scan_index(&mut self, xor: OperationId) -> Result<Option<Selected>> {
        let bits = self.gpr_bits(matchers::result_value(self.cx, xor))?;
        let features = &self.policy.features;
        if (bits != 32 && bits != 64)
            || (features.contains(FeatureLZCNT) && features.contains(TuningFastLZCNT))
        {
            return Ok(None);
        }
        let inputs = matchers::data_inputs(self.cx, xor);
        for (count, mask) in [(inputs[0], inputs[1]), (inputs[1], inputs[0])] {
            if matchers::int_constant(self.cx, mask)
                .is_none_or(|m| *m != num_bigint::BigInt::from(bits - 1))
                || !matchers::matches(self.cx, count, &[GenericOp::BuiltinCall])
                || self.gpr_bits(count).ok() != Some(bits)
                || self.cx.value(count).uses().len() != 1
            {
                continue;
            }
            let call = matchers::defining_op(self.cx, count).expect("a call");
            let name = format!("llvm.ctlz.i{bits}");
            if matchers::callee_name(self.cx, call).as_deref() != Some(name.as_str())
                || !matchers::call_view(self.cx, call).is_some_and(|v| v.bundles.is_empty())
                || !self.zero_is_poison_public(call, &name)?
            {
                continue;
            }
            let source = matchers::call_arguments(self.cx, call)[0];
            self.builtin_state(call)?;
            let block = self.parent(xor);
            let opcode = if bits == 64 { BSR64rr } else { BSR32rr };
            return Ok(Some(Selected::Value(
                self.bit_scan_public(block, opcode, source, None)?,
            )));
        }
        Ok(None)
    }
}

/// The count of a BZHI: a value, or a constant for a wide constant mask.
#[derive(Clone, Copy)]
enum BzhiCount {
    Value(ValueId),
    Constant(u32),
}
