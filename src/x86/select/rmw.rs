//! Read-modify-write: `store (op (load p), x), p` as one instruction on memory (Python's
//! `_match_read_modify_write`, `_isel_read_modify_write` and `contract_load_state`).
use super::{Result, Selected, Selector};
use crate::ir::{OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::generic::Predicate;
use crate::mir::{GenericOp, GenericProps, LlvmType, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;

#[derive(Clone, Debug)]
pub struct ReadModifyWrite {
    pub store: OperationId,
    pub load: OperationId,
    pub value: ValueId,
    pub name: &'static str,
    pub other: ValueId,
    pub input_state: ValueId,
    /// Comparisons of the value that read its flags (not selected yet).
    pub compared: bool,
}

/// The condition a comparison tests, by its predicate.
pub fn predicate_condition(pred: Predicate) -> Option<CondCode> {
    Some(match pred {
        Predicate::Eq => CondCode::EQUAL,
        Predicate::Ne => CondCode::NOT_EQUAL,
        Predicate::Slt => CondCode::LESS,
        Predicate::Sgt => CondCode::GREATER,
        Predicate::Sle => CondCode::LESS_EQUAL,
        Predicate::Sge => CondCode::GREATER_EQUAL,
        Predicate::Ult => CondCode::BELOW,
        Predicate::Ugt => CondCode::ABOVE,
        Predicate::Ule => CondCode::BELOW_EQUAL,
        Predicate::Uge => CondCode::ABOVE_EQUAL,
        _ => return None,
    })
}

impl Selector<'_> {
    /// The condition `icmp` tests on the flags of `value` against zero; None where it compares
    /// something else.
    pub fn zero_comparison(&self, icmp: OperationId, value: ValueId) -> Option<CondCode> {
        let GenericProps::Compare(compare) = matchers::generic(self.cx, icmp) else {
            return None;
        };
        let inputs = matchers::data_inputs(self.cx, icmp);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        let mut ccode = predicate_condition(compare.pred)?;
        if rhs == value && lhs != value {
            std::mem::swap(&mut lhs, &mut rhs);
            ccode = ccode.swapped()?;
        }
        if lhs != value {
            return None;
        }
        let bits = self.gpr_bits(value).ok()?;
        if ccode == CondCode::GREATER && self.is_all_ones(rhs, bits) {
            return Some(CondCode::NOT_SIGN);
        }
        if !self.is_zero(rhs) {
            return None;
        }
        if ccode == CondCode::LESS {
            return Some(CondCode::SIGN);
        }
        if ccode == CondCode::GREATER_EQUAL {
            return Some(CondCode::NOT_SIGN);
        }
        Some(ccode)
    }

    /// Whether two pointers are the same address: the same value, or equal expressions.
    pub fn same_address(&self, first: ValueId, second: ValueId) -> bool {
        if first == second {
            return true;
        }
        let (Ok(a), Ok(b)) = (
            self.match_address(first, 64, true, true),
            self.match_address(second, 64, true, true),
        ) else {
            return false;
        };
        let term = |x: Option<ValueId>, y: Option<ValueId>| {
            x == y
                || matches!((x, y), (Some(x), Some(y))
                    if matchers::global_symbol(self.cx, x).is_some()
                        && matchers::global_symbol(self.cx, x) == matchers::global_symbol(self.cx, y))
        };
        a.address == b.address
            && a.segment == b.segment
            && a.scale == b.scale
            && term(a.base, b.base)
            && term(a.index, b.index)
    }

    /// The consumer's input state with a folded load's state replaced by the load's input, or
    /// None if that would close a cycle (Python's `contract_load_state`).
    pub fn contract_load_state_public(
        &mut self,
        load: OperationId,
        consumer: OperationId,
    ) -> Option<ValueId> {
        self.contract_load_state(load, consumer)
    }

    fn contract_load_state(&mut self, load: OperationId, consumer: OperationId) -> Option<ValueId> {
        let reference = crate::mir::state::optional_input_state(self.cx, consumer)?;
        let outputs: Vec<ValueId> = self
            .cx
            .operation(load)
            .results()
            .iter()
            .copied()
            .filter(|&r| self.cx.value(r).ty == Type::State)
            .collect();
        if outputs.is_empty() {
            return Some(reference);
        }
        let output = outputs[0];
        let incoming = crate::mir::state::optional_input_state(self.cx, load)?;
        let mut pending = vec![reference];
        let mut retained: Vec<ValueId> = Vec::new();
        while let Some(value) = pending.pop() {
            if value == output {
                retained.push(incoming);
            } else if let ValueProducer::Operation(owner) = self.cx.value(value).owner
                && self.cx.opcode(owner) == GenericOp::StateJoin.id()
            {
                pending.extend(
                    self.cx
                        .operation(owner)
                        .operands()
                        .iter()
                        .filter_map(|&o| self.cx.operand(o).value),
                );
            } else {
                retained.push(value);
            }
        }
        // Retained dependencies must not consume the load's outputs.
        let mut pending = retained.clone();
        let mut seen = crate::hash::HashSet::default();
        while let Some(value) = pending.pop() {
            if !seen.insert(value) {
                continue;
            }
            if let ValueProducer::Operation(owner) = self.cx.value(value).owner {
                if owner == load {
                    return None;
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
        let block = self.cx.operation(consumer).block?;
        Some(crate::mir::state::join_states(
            self.cx, block, &retained, None,
        ))
    }

    /// Whether `store` stores an operation on a load from its own pointer that one instruction on
    /// memory can do. The store has to be its next ordered instruction, and neither may be atomic
    /// or volatile.
    pub fn match_read_modify_write(
        &mut self,
        store: OperationId,
    ) -> Result<Option<ReadModifyWrite>> {
        let operands = self.cx.operation(store).operands().to_vec();
        let value = matchers::operand_value(self.cx, operands[0]);
        let pointer = matchers::operand_value(self.cx, operands[1]);
        let Some(operation) = matchers::defining_op(self.cx, value) else {
            return Ok(None);
        };
        let (name, logic): (&'static str, bool) =
            match GenericOp::from_id(self.cx.opcode(operation)) {
                Some(GenericOp::Add) => ("ADD", false),
                Some(GenericOp::Sub) => ("SUB", false),
                Some(GenericOp::And) => ("AND", true),
                Some(GenericOp::Or) => ("OR", true),
                Some(GenericOp::Xor) => ("XOR", true),
                _ => return Ok(None),
            };
        let LlvmType::Integer(bits) = matchers::value_type(self.cx, value) else {
            return Ok(None);
        };
        let GenericProps::Store(store_props) = matchers::generic(self.cx, store).clone() else {
            return Ok(None);
        };
        if !matches!(bits, 8 | 16 | 32 | 64)
            || store_props.ordering.is_some()
            || store_props.volatile
            || self.value_map.contains_key(&value)
        {
            return Ok(None);
        }
        let mut compared = false;
        for &use_ in self.cx.value(value).uses().to_vec().iter() {
            let OperandOwner::Operation(user) = self.cx.operand(use_).owner else {
                return Ok(None);
            };
            let number = self
                .cx
                .operation(user)
                .operands()
                .iter()
                .position(|&o| o == use_);
            if user == store && number == Some(0) {
                continue;
            }
            if !self.policy.reuse_flags
                || GenericOp::from_id(self.cx.opcode(user)) != Some(GenericOp::Icmp)
                || self.cx.operation(user).block != self.cx.operation(store).block
            {
                return Ok(None);
            }
            compared = true;
            if name == "ADD" && (bits == 32 || bits == 64) && self.carry_sum_of(user) == Some(value)
            {
                continue;
            }
            let Some(ccode) = self.zero_comparison(user, value) else {
                return Ok(None);
            };
            let zero_sign = [
                CondCode::EQUAL,
                CondCode::NOT_EQUAL,
                CondCode::SIGN,
                CondCode::NOT_SIGN,
            ];
            if !logic && !zero_sign.contains(&ccode) {
                return Ok(None);
            }
        }
        // A load further back may read at the store's input instead, when the effects in
        // between do not write its bytes: it is moved there below.
        let previous = self.rmw_read_before(store, pointer);
        let sink = previous.is_none();
        let load = if sink {
            self.rmw_sunk_load(operation, store, pointer)
        } else {
            previous
        };
        let Some(load) = load else {
            return Ok(None);
        };
        if self.state_map.contains_key(&load) && !self.state_map.contains_key(&store) {
            return Ok(None);
        }
        let load_result = matchers::result_value(self.cx, load);
        let inputs = matchers::data_inputs(self.cx, operation);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        if rhs == load_result && name != "SUB" {
            std::mem::swap(&mut lhs, &mut rhs);
        }
        if lhs != load_result || rhs == load_result {
            return Ok(None);
        }
        for &use_ in self.cx.value(load_result).uses().to_vec().iter() {
            let OperandOwner::Operation(user) = self.cx.operand(use_).owner else {
                return Ok(None);
            };
            if user == operation {
                continue;
            }
            if name != "ADD"
                || !(bits == 32 || bits == 64)
                || GenericOp::from_id(self.cx.opcode(user)) != Some(GenericOp::Icmp)
                || self.cx.operation(user).block != self.cx.operation(store).block
                || self.carry_sum_of(user) != Some(value)
            {
                return Ok(None);
            }
            compared = true;
        }
        if sink {
            let target = crate::mir::state::input_state(self.cx, store);
            if !self.sink_load(load, target) {
                return Ok(None);
            }
        }
        let Some(input_state) = self.contract_load_state(load, store) else {
            return Ok(None);
        };
        Ok(Some(ReadModifyWrite {
            store,
            load,
            value,
            name,
            other: rhs,
            input_state,
            compared,
        }))
    }

    /// Whether `load` is an ordinary read of the store's address that the instruction on memory
    /// can take over (Python `_rmw_load`).
    fn rmw_load(&self, load: OperationId, pointer: ValueId) -> bool {
        if GenericOp::from_id(self.cx.opcode(load)) != Some(GenericOp::Load) {
            return false;
        }
        let GenericProps::Load(props) = matchers::generic(self.cx, load) else {
            return false;
        };
        let load_pointer = matchers::operand_value(self.cx, self.cx.operation(load).operands()[0]);
        props.extension.is_none()
            && self.same_address(load_pointer, pointer)
            && props.ordering.is_none()
            && !props.volatile
            && !self
                .value_map
                .contains_key(&matchers::result_value(self.cx, load))
    }

    /// The load of the store's address that the store comes right after: one of the reads whose
    /// states the store's input joins (Python `_rmw_read_before`).
    fn rmw_read_before(&self, store: OperationId, pointer: ValueId) -> Option<OperationId> {
        let block = self.cx.operation(store).block;
        let mut pending = vec![crate::mir::state::input_state(self.cx, store)];
        while let Some(value) = pending.pop() {
            let crate::ir::ValueProducer::Operation(owner) = self.cx.value(value).owner else {
                continue;
            };
            if self.cx.operation(owner).block != block {
                continue;
            }
            if GenericOp::from_id(self.cx.opcode(owner)) == Some(GenericOp::StateJoin) {
                pending.extend(
                    self.cx
                        .operation(owner)
                        .operands()
                        .iter()
                        .filter_map(|&operand| self.cx.operand(operand).value),
                );
            } else if self.rmw_load(owner, pointer) {
                return Some(owner);
            }
        }
        None
    }

    /// A load of the store's address among the operation's inputs that the store does not come
    /// right after, in the store's block and not yet selected: a candidate to read at the
    /// store's input instead (Python `_rmw_sunk_load`).
    fn rmw_sunk_load(
        &self,
        operation: OperationId,
        store: OperationId,
        pointer: ValueId,
    ) -> Option<OperationId> {
        matchers::data_inputs(self.cx, operation)
            .into_iter()
            .filter_map(|value| matchers::defining_op(self.cx, value))
            .find(|&load| {
                self.cx.operation(load).block == self.cx.operation(store).block
                    && !self.state_map.contains_key(&load)
                    && self.rmw_load(load, pointer)
            })
    }

    /// The instruction on memory; its state stands for the states of load and store.
    pub(super) fn select_read_modify_write(&mut self, found: ReadModifyWrite) -> Result<Selected> {
        if let Some(&known) = self.state_map.get(&found.store) {
            return Ok(known);
        }
        let ReadModifyWrite {
            store,
            load,
            value,
            name,
            other,
            input_state,
            ..
        } = found;
        let pointer = matchers::operand_value(self.cx, self.cx.operation(store).operands()[1]);
        let LlvmType::Integer(bits) = matchers::value_type(self.cx, value) else {
            unreachable!()
        };
        let imm = if bits >= 32 {
            self.arithmetic_immediate(other)
        } else {
            self.immediate(other, bits)
        };
        let opcode = rmw_opcode(name, bits, imm.is_some());
        let block = self.parent(store);
        let mut builder = MachineBuilder::new(opcode, block).state(Input::Later(input_state));
        match imm {
            Some(imm) => builder = builder.imm("src2", imm),
            None => builder = builder.reg("src2", Input::Later(other)),
        }
        // An address the load and store alone use is computed for this one instruction.
        let alone = self.cx.value(pointer).uses().iter().all(|&u| {
            matches!(self.cx.operand(u).owner, OperandOwner::Operation(user) if user == load || user == store)
        });
        let address = self.match_address(pointer, 64, alone, true)?;
        let builder = self.with_address(builder, "src1", &address, false)?;
        let built = self.build(builder)?;
        let state = Selected::Value(built.state().expect("the memory form's state"));
        self.memory_flags.insert(value, built.result("eflags"));
        self.map_state(load, state);
        self.map_state(store, state);
        Ok(state)
    }

    /// The sum `icmp` compares with one of its operands, unsigned, whose carry it is.
    pub fn carry_sum_of(&self, icmp: OperationId) -> Option<ValueId> {
        self.carry_sum_public(icmp)
    }
}

fn rmw_opcode(name: &str, bits: u32, immediate: bool) -> Opcode {
    let by_name = |register: &str, imm: &str| {
        format!("{name}{bits}{}", if immediate { imm } else { register })
    };
    let spelled = by_name("mr", if bits == 64 { "mi32" } else { "mi" });
    Opcode::by_name(&spelled).unwrap_or_else(|| panic!("no instruction {spelled}"))
}
