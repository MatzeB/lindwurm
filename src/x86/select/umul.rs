//! Wide multiplication (Python's `_isel_umul_high`, `_isel_mulx`, `_full_product_low`).
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::FeatureBMI2;
use crate::x86::instructions::*;

impl Selector<'_> {
    /// The `g.mul` of the factors of the `g.umul_high` `source` in its block, whose result
    /// `full_product_low` takes from the same instruction.
    fn low_product(&self, source: OperationId) -> Option<OperationId> {
        let inputs = matchers::data_inputs(self.cx, source);
        let ours: std::collections::HashSet<_> = inputs.iter().copied().collect();
        for &use_ in self.cx.value(inputs[0]).uses() {
            let OperandOwner::Operation(user) = self.cx.operand(use_).owner else {
                continue;
            };
            if GenericOp::from_id(self.cx.opcode(user)) == Some(GenericOp::Mul)
                && self.cx.operation(user).block == self.cx.operation(source).block
                && self.gpr_bits(matchers::result_value(self.cx, user)).ok() == Some(64)
                && matchers::data_inputs(self.cx, user)
                    .into_iter()
                    .collect::<std::collections::HashSet<_>>()
                    == ours
            {
                return Some(user);
            }
        }
        None
    }

    /// The low half of a 64-bit product whose high half a `g.umul_high` of the same factors in
    /// the same block computes: the `mul` that computes the high half has it in RAX.
    pub(super) fn full_product_low(&mut self, mul: OperationId) -> Result<Option<ValueId>> {
        let inputs = matchers::data_inputs(self.cx, mul);
        if self.gpr_bits(matchers::result_value(self.cx, mul))? != 64 {
            return Ok(None);
        }
        let ours: std::collections::HashSet<_> = inputs.iter().copied().collect();
        for &use_ in self.cx.value(inputs[0]).uses().to_vec().iter() {
            let OperandOwner::Operation(user) = self.cx.operand(use_).owner else {
                continue;
            };
            if GenericOp::from_id(self.cx.opcode(user)) == Some(GenericOp::UmulHigh)
                && self.cx.operation(user).block == self.cx.operation(mul).block
                && matchers::data_inputs(self.cx, user)
                    .into_iter()
                    .collect::<std::collections::HashSet<_>>()
                    == ours
            {
                if !self.full_products.contains_key(&user) {
                    let high = matchers::result_value(self.cx, user);
                    self.select_value_now(high)?;
                }
                return Ok(self.full_products.get(&user).copied());
            }
        }
        Ok(None)
    }

    fn arrives_in_rdx(&mut self, value: ValueId) -> Result<bool> {
        let selected = if self.is_selected(value) {
            value
        } else {
            match self.select_value_now(value)? {
                Some(v) => v,
                None => return Ok(false),
            }
        };
        Ok(
            matches!(&self.cx.value(selected).ty, Type::Register(r) if r.register.name().eq_ignore_ascii_case("rdx")),
        )
    }

    fn mulx_memory_factor(
        &mut self,
        source: OperationId,
        low: Option<OperationId>,
        factor: ValueId,
    ) -> Result<Option<(OperationId, super::address::AddressMatch)>> {
        let matched = match low {
            None => self.match_load_address_operand(factor, &Fold::default())?,
            Some(low) => {
                let fold = Fold {
                    hoist_consumer: Some(source),
                    absorbed: vec![low],
                    ..Fold::default()
                };
                self.match_load_address_operand(factor, &fold)?
            }
        };
        Ok(
            matched.filter(|(load, _)| match matchers::generic(self.cx, *load) {
                GenericProps::Load(l) => l.memory_bits.map_or(64, |m| m as u32) == 64,
                _ => true,
            }),
        )
    }

    /// `g.umul_high`: `mul`, whose low half in RAX a `g.mul` of the same factors takes; BMI2's
    /// `mulx` where the CPU has it.
    pub(super) fn select_umul_high(&mut self, source: OperationId) -> Result<Selected> {
        let inputs = matchers::data_inputs(self.cx, source);
        let (lhs, rhs) = (inputs[0], inputs[1]);
        if self.gpr_bits(lhs)? != 64 || self.gpr_bits(rhs)? != 64 {
            return Err("umul_high of other than 64 bits".into());
        }
        let block = self.parent(source);
        if !self.policy.features.contains(FeatureBMI2) {
            let built = self.build(
                MachineBuilder::new(MUL64r, block)
                    .reg("rax", self.input_of(lhs))
                    .reg("src1", self.input_of(rhs)),
            )?;
            self.full_products.insert(source, built.result("rax"));
            return Ok(Selected::Value(built.result("rdx")));
        }
        let low = self.low_product(source);
        let (mut lhs, mut rhs) = (lhs, rhs);
        let mut matched = None;
        let mut in_rdx = lhs;
        if lhs != rhs {
            matched = self.mulx_memory_factor(source, low, rhs)?;
            if matched
                .as_ref()
                .is_none_or(|(load, _)| self.is_independent_load(*load))
            {
                let other = self.mulx_memory_factor(source, low, lhs)?;
                if let Some((load, address)) = other
                    && matched
                        .as_ref()
                        .is_none_or(|_| !self.is_independent_load(load))
                {
                    matched = Some((load, address));
                    in_rdx = rhs;
                }
            }
        }
        let built = if let Some((load, address)) = matched {
            let opcode = if low.is_some() { MULX64rm } else { MULX64Hrm };
            let state = self.state_input(load);
            let builder = MachineBuilder::new(opcode, block)
                .state(Input::Later(state))
                .reg("rdx", self.input_of(in_rdx));
            let builder = self.with_address(builder, "src", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
            built
        } else {
            if self.arrives_in_rdx(rhs)? && !self.arrives_in_rdx(lhs)? {
                std::mem::swap(&mut lhs, &mut rhs);
            }
            let opcode = if low.is_some() { MULX64rr } else { MULX64Hrr };
            self.build(
                MachineBuilder::new(opcode, block)
                    .reg("rdx", self.input_of(lhs))
                    .reg("src", self.input_of(rhs)),
            )?
        };
        if low.is_none() {
            return Ok(Selected::Value(built.result("dst")));
        }
        self.full_products.insert(source, built.result("dst2"));
        Ok(Selected::Value(built.result("dst1")))
    }
}
