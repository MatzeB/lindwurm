//! Folding a load into the instruction that reads it (Python's `_match_load_address_operand`,
//! `_match_binary_load` and `isel/mir_state.py`).
use super::address::AddressMatch;
use super::{Result, Selected, Selector};
use crate::ir::{OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, Type};
use std::collections::HashMap;

/// The last operation before each one that makes a state, in each block of the function
/// (Python's `previous_effects`): a conservative filter for local folding, not state wiring.
pub fn previous_effects(
    cx: &crate::mir::Context,
    function: &crate::mir::MIFunction,
) -> HashMap<OperationId, Option<OperationId>> {
    let mut result = HashMap::new();
    let blocks = function.blocks(cx);
    for &block in &blocks[..blocks.len() - 1] {
        let mut previous = None;
        for &operation in cx.block(block).operations() {
            let opcode = GenericOp::from_id(cx.opcode(operation));
            if matches!(
                opcode,
                Some(GenericOp::Arbitrary | GenericOp::ArbitraryState | GenericOp::StateJoin)
            ) {
                continue;
            }
            result.insert(operation, previous);
            if cx
                .operation(operation)
                .results()
                .iter()
                .any(|&r| cx.value(r).ty == Type::State)
            {
                previous = Some(operation);
            }
        }
    }
    result
}

/// What a load fold may do beyond the default of one reader in the same block.
#[derive(Clone, Debug, Default)]
pub struct Fold {
    /// Move the load's sole pure user to the load's state (it has no ordered effects).
    pub hoist_consumer: Option<OperationId>,
    /// The exact replacement inputs when selection absorbs an intermediate operation.
    pub hoist_inputs: Option<Vec<ValueId>>,
    /// Permit a volatile read with a pure-consumer hoist.
    pub preserve_volatile: bool,
    /// Operations that also read the load (BLSR's `x & (x - 1)`).
    pub absorbed: Vec<OperationId>,
}

fn state_input_of(cx: &crate::mir::Context, op: OperationId) -> Option<ValueId> {
    crate::mir::state::optional_input_state(cx, op)
}

impl Selector<'_> {
    /// Allow only pure operations and ordinary sibling reads before the user: equal input
    /// states prove the intervening reads belong to one parallel group.
    fn load_fold_crosses_barrier(&self, load: OperationId, consumer: OperationId) -> bool {
        if self.cx.operation(consumer).block != self.cx.operation(load).block {
            return true;
        }
        let incoming = state_input_of(self.cx, load);
        let mut previous = self.previous_effect.get(&consumer).copied().flatten();
        while previous != Some(load) {
            let Some(p) = previous else { return true };
            let ordinary = GenericOp::from_id(self.cx.opcode(p)) == Some(GenericOp::Load)
                && matches!(matchers::generic(self.cx, p), GenericProps::Load(l) if l.ordering.is_none() && !l.volatile)
                && state_input_of(self.cx, p) == incoming;
            if !ordinary {
                return true;
            }
            previous = self.previous_effect.get(&p).copied().flatten();
        }
        false
    }

    /// Move `load` to read at `target` where the effects in between do not write its bytes
    /// (`isel::mir_state::sink_load_state`); the selected effects are those with a state.
    pub fn sink_load(&mut self, load: OperationId, target: ValueId) -> bool {
        let state_map = &self.state_map;
        crate::isel::mir_state::sink_load_state(
            self.cx,
            self.source,
            self.data,
            &self.layout,
            &self.policy.disambiguation,
            load,
            target,
            &|operation| state_map.contains_key(&operation),
        )
    }

    /// Move the load to read after the user's previous effect, where the instruction taking it
    /// as a memory operand stands, if the effects in between do not write its bytes (Python's
    /// `_sink_load_to_user`).
    fn sink_load_to_user(&mut self, load: OperationId, user: OperationId) -> bool {
        let Some(Some(previous)) = self.previous_effect.get(&user).copied() else {
            return false;
        };
        if self.cx.operation(previous).block != self.cx.operation(load).block {
            return false;
        }
        let states: Vec<ValueId> = self
            .cx
            .operation(previous)
            .results()
            .iter()
            .copied()
            .filter(|&r| self.cx.value(r).ty == Type::State)
            .collect();
        if states.len() != 1 {
            return false;
        }
        self.sink_load(load, states[0])
    }

    /// Check the other data inputs against a load moved into its consumer: an unscheduled graph
    /// cannot exclude a later definition that consumes the load's state.
    fn load_fold_would_cycle(
        &self,
        load: OperationId,
        consumer: OperationId,
        inputs: Option<&[ValueId]>,
    ) -> bool {
        let operands: Vec<ValueId> = match inputs {
            Some(inputs) => inputs.to_vec(),
            None => self
                .cx
                .operation(consumer)
                .operands()
                .iter()
                .filter_map(|&o| self.cx.operand(o).value)
                .collect(),
        };
        let mut pending: Vec<ValueId> = operands
            .into_iter()
            .filter(|&v| {
                self.cx.value(v).ty != Type::State
                    && self.cx.value(v).owner != ValueProducer::Operation(load)
            })
            .collect();
        let mut seen = std::collections::HashSet::new();
        while let Some(value) = pending.pop() {
            if !seen.insert(value) {
                continue;
            }
            if let ValueProducer::Operation(owner) = self.cx.value(value).owner {
                if owner == load {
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
        }
        false
    }

    /// A read whose value can be shared without contracting a state edge.
    pub fn is_independent_load(&mut self, load: OperationId) -> bool {
        let state = self.state_input(load);
        let arbitrary = crate::mir::state::is_arbitrary(self.cx, state);
        arbitrary
            && self
                .cx
                .operation(load)
                .results()
                .iter()
                .filter(|&&r| self.cx.value(r).ty == Type::State)
                .all(|&r| self.cx.value(r).uses().is_empty())
    }

    /// Match a load that the instruction using `source_value` can read from memory instead.
    pub fn match_load_address_operand(
        &mut self,
        source_value: ValueId,
        fold: &Fold,
    ) -> Result<Option<(OperationId, AddressMatch)>> {
        let mut source_value = source_value;
        let Some(owner) = matchers::defining_op(self.cx, source_value) else {
            return Ok(None);
        };
        let mut frozen = None;
        if GenericOp::from_id(self.cx.opcode(owner)) == Some(GenericOp::Freeze)
            && self.cx.value(source_value).uses().len() == 1
        {
            // The bits an instruction reads from memory are fixed: a freeze of a load it reads
            // changes nothing.
            frozen = Some(source_value);
            source_value = matchers::operand_value(self.cx, self.cx.operation(owner).operands()[0]);
            if matchers::defining_op(self.cx, source_value).is_none()
                || self.value_map.contains_key(&frozen.expect("frozen"))
            {
                return Ok(None);
            }
        }
        let Some(load) = matchers::defining_op(self.cx, source_value) else {
            return Ok(None);
        };
        if GenericOp::from_id(self.cx.opcode(load)) != Some(GenericOp::Load) {
            return Ok(None);
        }
        let GenericProps::Load(props) = matchers::generic(self.cx, load).clone() else {
            return Ok(None);
        };
        if props.ordering.is_some()
            || (props.volatile && (!fold.preserve_volatile || fold.hoist_consumer.is_none()))
        {
            return Ok(None);
        }
        let uses: Vec<_> = self.cx.value(source_value).uses().to_vec();
        if !fold.absorbed.is_empty() {
            let mut readers = vec![fold.hoist_consumer];
            readers.extend(fold.absorbed.iter().map(|&a| Some(a)));
            let owned_by_reader = |use_: crate::ir::OperandId| match self.cx.operand(use_).owner {
                OperandOwner::Operation(user) => readers.contains(&Some(user)),
                OperandOwner::Edge(_) => false,
            };
            if frozen.is_some() || !uses.iter().all(|&u| owned_by_reader(u)) {
                return Ok(None);
            }
        } else if uses.len() != 1 {
            return Ok(None);
        }
        let pointer = matchers::operand_value(self.cx, self.cx.operation(load).operands()[0]);
        if !props.volatile && self.is_independent_load(load) {
            // Keep shared reads available for placement to hoist and retain in a register.
            return Ok(Some((load, self.match_address(pointer, 64, false, true)?)));
        }
        let use_ = self.cx.value(frozen.unwrap_or(source_value)).uses()[0];
        let OperandOwner::Operation(user) = self.cx.operand(use_).owner else {
            return Ok(None);
        };
        let user = match fold.hoist_consumer {
            Some(consumer) if !fold.absorbed.is_empty() => consumer,
            _ => user,
        };
        let consumer = fold.hoist_consumer.unwrap_or(user);
        let mut hoist_inputs = fold.hoist_inputs.clone();
        if let Some(frozen) = frozen {
            let inputs = hoist_inputs.unwrap_or_else(|| {
                self.cx
                    .operation(consumer)
                    .operands()
                    .iter()
                    .filter_map(|&o| self.cx.operand(o).value)
                    .collect()
            });
            hoist_inputs = Some(
                inputs
                    .into_iter()
                    .map(|v| if v == frozen { source_value } else { v })
                    .collect(),
            );
        }
        // Sibling loads with the same input state can be crossed. Other effects block folding
        // unless the caller permits hoisting this exact pure user.
        if self.value_map.contains_key(&source_value)
            || self.state_map.contains_key(&load)
            || self.cx.operation(load).block != self.cx.operation(consumer).block
            || (Some(user) != fold.hoist_consumer
                && self.load_fold_crosses_barrier(load, user)
                && !self.sink_load_to_user(load, user))
            || self.load_fold_would_cycle(load, consumer, hoist_inputs.as_deref())
        {
            return Ok(None);
        }
        Ok(Some((load, self.match_address(pointer, 64, false, true)?)))
    }

    /// Choose the register operand and a legal memory operand for a binary operation: prefer an
    /// ordered load over an independent read, so placement can share the latter.
    pub fn match_binary_load(
        &mut self,
        lhs: ValueId,
        rhs: ValueId,
        commutative: bool,
    ) -> Result<(ValueId, Option<(OperationId, AddressMatch)>)> {
        let matched = self.match_load_address_operand(rhs, &Fold::default())?;
        let rhs_independent = match &matched {
            Some((load, _)) => self.is_independent_load(*load),
            None => false,
        };
        if commutative && (matched.is_none() || rhs_independent) {
            let other = self.match_load_address_operand(lhs, &Fold::default())?;
            if let Some((load, address)) = other {
                if matched.is_none() || !self.is_independent_load(load) {
                    return Ok((rhs, Some((load, address))));
                }
            }
        }
        Ok((lhs, matched))
    }
}

#[allow(dead_code)]
fn unused(_: Selected) {}
