//! `invoke` and landing pads (Python `_isel_eh.py`).
//!
//! An invoke becomes the call as terminator with the INVOKE shape: its first edge goes to the
//! normal destination, its second to its landing pad, a block of its own that the transfer from
//! LLVM made (`isel/llvm2mir.rs`). The unwinder lands there with the exception pointer in RAX and
//! the selector in RDX: the block's arguments with those fixed registers, the two members of the
//! pad's exception value, fed by `arbitrary` values on the edge, which transfer nothing. The pad
//! jumps on to the IR's landing block, which several invokes may share, and which takes the
//! exception value and its phi inputs as any block takes its arguments. Each invoke having its
//! own landing pad also gives each call-site entry of the exception table its own label, and
//! keeps the unwind edge from being critical.
//!
//! The invoke's result exists only on the normal edge. Where the normal destination has no other
//! predecessor, the result goes through an argument of it with the same fixed register.

use super::{Result, Selected, Selector};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{FixedRegister, GenericOp, LlvmType, Type};
use crate::x86::registers::{CLS_GR64, Register};

impl Selector<'_> {
    /// What the edge from `source_block` passes to the phis of `source_dest`, a struct member by
    /// member.
    /// What `edge` itself passes to the phis of its destination, a struct member by member:
    /// edges of one source into one block, as a jump table's, may pass different values.
    pub(super) fn edge_operand_values(&mut self, edge: crate::ir::EdgeId) -> Result<Vec<ValueId>> {
        let dest = self.cx.edge(edge).dest;
        let phis = self
            .cx
            .block(dest)
            .arguments()
            .get(1..)
            .unwrap_or(&[])
            .to_vec();
        let operands = self
            .cx
            .edge(edge)
            .operands()
            .get(1..)
            .unwrap_or(&[])
            .to_vec();
        assert_eq!(phis.len(), operands.len(), "an operand per phi");
        let mut values = Vec::new();
        for (phi, operand) in phis.into_iter().zip(operands) {
            let value = matchers::operand_value(self.cx, operand);
            let ty = matchers::value_type(self.cx, phi);
            if crate::x86::abi::scalar_parts(&ty).is_none() {
                values.push(value);
            } else {
                values.extend(self.aggregate_parts(value)?);
            }
        }
        Ok(values)
    }

    pub(super) fn edge_values(
        &mut self,
        source_block: BlockId,
        source_dest: BlockId,
    ) -> Result<Vec<ValueId>> {
        let mut values = Vec::new();
        // A copy: the loop borrows `self` mutably.
        #[allow(clippy::unnecessary_to_owned)]
        for phi in self
            .cx
            .block(source_dest)
            .arguments()
            .get(1..)
            .unwrap_or(&[])
            .to_vec()
        {
            let value = matchers::incoming_value(self.cx, phi, source_block);
            let ty = matchers::value_type(self.cx, phi);
            if crate::x86::abi::scalar_parts(&ty).is_none() {
                values.push(value);
            } else {
                values.extend(self.aggregate_parts(value)?);
            }
        }
        Ok(values)
    }

    /// The arguments the unwinder sets where it lands: the exception pointer in RAX and the
    /// selector in RDX, the two members of the pad's exception value if that is still read.
    pub(super) fn landing_pad_arguments(
        &mut self,
        source_block: BlockId,
        block: BlockId,
    ) -> Result<()> {
        let register = |name: &str| {
            Type::Register(FixedRegister {
                register: Register::by_text_name(name).expect("a register"),
                subregister: None,
                early_clobber: false,
            })
        };
        let parts = vec![
            self.cx.add_argument(block, register("rax")),
            self.cx.add_argument(block, register("rdx")),
        ];
        let values: Vec<ValueId> = self
            .cx
            .block(source_block)
            .arguments()
            .get(1..)
            .unwrap_or(&[])
            .to_vec();
        if values.len() > 1 {
            return Err("a landing pad has its state and exception value".into());
        }
        for value in values {
            self.aggregate_parts.insert(value, parts.clone());
        }
        Ok(())
    }

    /// The type infos of the function's landing pads by type ID, with its personality: none for a
    /// function without landing pads or a personality that names no global.
    pub(super) fn function_type_infos(&self) -> Option<Vec<Option<crate::bytes::ByteString>>> {
        let blocks = self.source.blocks(self.cx).to_vec();
        let has_pad = blocks
            .iter()
            .any(|&b| self.cx.block(b).properties.landing_pad_actions.is_some());
        let personality = self.source.personality.as_deref()?;
        if !has_pad || !personality.trim_start().starts_with("ptr @") {
            return None;
        }
        Some(crate::x86::lower_generic::exception_type_ids_of(
            self.cx, &blocks,
        ))
    }

    /// The call as terminator, its normal edge, its landing pad and its abnormal edge, as it has
    /// them.
    pub(super) fn select_invoke(&mut self, invoke: OperationId) -> Result<Selected> {
        if let Some(&known) = self.state_map.get(&invoke) {
            return Ok(known);
        }
        let source_block = self.cx.operation(invoke).block.expect("a placed invoke");
        let block = self.block(source_block);
        let normal = self.cx.edge(self.cx.block(source_block).outgoing()[0]).dest;

        let (state, result) = self.call_or_invoke(invoke, false, true)?;
        let Selected::Value(state) = state else {
            return Err("an invoke makes a state".into());
        };
        if self.cx.block(normal).properties.abnormal_entry {
            // The arrival of a returns-twice call takes its result as it returns, in its
            // registers (`arrival_arguments`).
            let call = match self.cx.value(state).owner {
                crate::ir::ValueProducer::Operation(call) => call,
                crate::ir::ValueProducer::Block(_) => return Err("a call's state".into()),
            };
            // Unless its result is read nowhere, and the argument gone.
            let registers: Vec<ValueId> = if self.arrival_result(normal).is_some() {
                self.cx
                    .operation(call)
                    .results()
                    .iter()
                    .copied()
                    .filter(|&v| self.cx.value(v).ty != Type::State)
                    .collect()
            } else {
                Vec::new()
            };
            let values = self.arrival_edge_values(source_block, normal, registers)?;
            self.jump_target_with(source_block, normal, None, state, &values)?;
            self.invoke_side_edges(invoke, source_block, block, state)?;
            return Ok(Selected::Value(state));
        }
        let slot = self.invoke_result_slots.get(&invoke).copied();
        if let Some(slot) = slot {
            self.load_invoke_result(invoke, normal, slot)?;
        }
        // A struct result is one value per member, which the call has put into the parts already;
        // they stand for it on the normal edge.
        let source_result = self
            .cx
            .operation(invoke)
            .results()
            .iter()
            .copied()
            .find(|&r| self.cx.value(r).ty != Type::State);
        let view = matchers::call_view(self.cx, invoke).ok_or("an invoke without its record")?;
        let Type::Llvm(text) = view.function_type else {
            return Err("an invoke without its function type".into());
        };
        let LlvmType::Function {
            result: return_type,
            ..
        } = LlvmType::from_mir_text(text)
        else {
            return Err("an invoke without its function type".into());
        };
        let return_type = return_type.resolved().into_owned();
        let is_struct = crate::x86::abi::scalar_parts(&return_type).is_some();
        let results: Vec<ValueId> = if slot.is_some() {
            Vec::new()
        } else if is_struct {
            self.aggregate_parts
                .get(&source_result.ok_or("a struct invoke without a result")?)
                .cloned()
                .ok_or("an invoke selected no parts")?
        } else {
            result.into_iter().collect()
        };

        // Substitute scalar results on the normal edge. Void invokes have only state, and
        // `edge_values` has already expanded aggregate results.
        let mut values = Vec::new();
        for value in self.edge_values(source_block, normal)? {
            values.push(match (result, source_result) {
                (Some(result), Some(source)) if value == source => result,
                _ => value,
            });
        }
        if !results.is_empty() {
            let mut predecessors: Vec<BlockId> = self
                .cx
                .block(normal)
                .incoming()
                .iter()
                .map(|&e| self.cx.edge(e).source)
                .collect();
            predecessors.dedup();
            predecessors.sort();
            predecessors.dedup();
            if predecessors.len() == 1 {
                self.add_block_arguments(normal)?;
                let normal_block = self.block(normal);
                let arguments: Vec<ValueId> = results
                    .iter()
                    .map(|&part| {
                        let ty = self.cx.value(part).ty.clone();
                        self.cx.add_argument(normal_block, ty)
                    })
                    .collect();
                values.extend(results.iter().copied());
                if is_struct {
                    self.aggregate_parts
                        .insert(source_result.expect("a result"), arguments);
                } else {
                    self.map_value(source_result.expect("a result"), arguments[0]);
                }
            } else if let (Some(result), Some(source)) = (result, source_result) {
                self.map_value(source, result);
            }
        }
        self.jump_target_with(source_block, normal, None, state, &values)?;
        self.invoke_side_edges(invoke, source_block, block, state)?;
        Ok(Selected::Value(state))
    }

    /// The edges of an invoke behind its normal one: to its landing pad, to the dispatch block of
    /// abnormal edges, or both, in this order.
    fn invoke_side_edges(
        &mut self,
        invoke: OperationId,
        source_block: BlockId,
        block: BlockId,
        state: ValueId,
    ) -> Result<()> {
        let mut unwind = None;
        let mut abnormal = None;
        let invoke_block = self.cx.operation(invoke).block.expect("a placed invoke");
        for &edge in &self.cx.block(invoke_block).outgoing()[1..] {
            let dest = self.cx.edge(edge).dest;
            if crate::mir::returns_twice::is_dispatch(self.cx, dest) {
                abnormal = Some(dest);
            } else {
                unwind = Some(dest);
            }
        }
        if let Some(unwind) = unwind {
            // The landing pad: the unwinder sets its arguments, and the call passes them
            // nothing.
            let unset = [
                self.undef_value(CLS_GR64, block),
                self.undef_value(CLS_GR64, block),
            ];
            self.jump_target_with(source_block, unwind, None, state, &unset)?;
            // The pad follows its invoke: its jump on to the IR's landing block is selected here,
            // in front of whatever else is waiting.
            let terminator = self
                .cx
                .block(unwind)
                .terminator()
                .ok_or("a landing pad without a terminator")?;
            if !self.state_map.contains_key(&terminator) {
                if self.cx.opcode(terminator) == GenericOp::Br.id()
                    && self.cx.block(unwind).outgoing().len() == 1
                {
                    self.select_br(terminator)?;
                    self.map_state(terminator, Selected::Nothing);
                } else {
                    self.enqueue_terminator(terminator);
                }
            }
        }
        if let Some(abnormal) = abnormal {
            // The abnormal edge of a call that may jump back passes its state alone
            // (doc/returns_twice.md).
            self.jump_target_with(source_block, abnormal, None, state, &[])?;
            let terminator = self
                .cx
                .block(abnormal)
                .terminator()
                .ok_or("a dispatch block without its terminator")?;
            self.enqueue_terminator(terminator);
        }
        Ok(())
    }

    /// Load the result `invoke` returned in the frame slot `slot` at the start of its normal
    /// destination, which only its normal edge enters and which takes the result as nothing but
    /// that; the loads come first in the destination's state (`substitute_states`).
    fn load_invoke_result(
        &mut self,
        invoke: OperationId,
        normal: BlockId,
        slot: usize,
    ) -> Result<()> {
        let source_block = self.cx.operation(invoke).block.expect("a placed invoke");
        let result = matchers::result_value(self.cx, invoke);
        let edge = self.cx.block(source_block).outgoing()[0];
        if self.cx.block(normal).incoming().len() != 1
            || self
                .cx
                .edge(edge)
                .operands()
                .iter()
                .any(|&o| self.cx.operand(o).value == Some(result))
        {
            return Err(
                "An invoke returning in memory whose normal destination has other \
                        predecessors"
                    .into(),
            );
        }
        let state = self.add_block_arguments(normal)?;
        let block = self.block(normal);
        let return_type = self.invoke_return_type(invoke)?;
        let (parts, after) = self.load_memory_result(&return_type, slot, state, block)?;
        let loads: Vec<OperationId> = parts
            .iter()
            .filter_map(|&part| match self.cx.value(part).owner {
                crate::ir::ValueProducer::Operation(load) => Some(load),
                crate::ir::ValueProducer::Block(_) => None,
            })
            .collect();
        let firsts: Vec<_> = self
            .cx
            .value(state)
            .uses()
            .iter()
            .copied()
            .filter(|&u| {
                matches!(self.cx.operand(u).owner,
                    crate::ir::OperandOwner::Operation(o) if loads.contains(&o))
            })
            .collect();
        let [first] = firsts[..] else {
            return Err("one load reads the destination's state".into());
        };
        self.state_substitutes.push((state, first, after));
        if crate::x86::abi::scalar_parts(&return_type).is_some() {
            let limbs = self.from_abi_parts(&return_type, parts, block)?;
            self.aggregate_parts.insert(result, limbs);
        } else {
            let [part] = parts[..] else {
                return Err("one part of a scalar result".into());
            };
            self.map_value(result, part);
        }
        Ok(())
    }

    /// The return type of the function type of `call`.
    pub(super) fn invoke_return_type(&self, call: OperationId) -> Result<LlvmType> {
        let view = matchers::call_view(self.cx, call).ok_or("a call without its record")?;
        let Type::Llvm(text) = view.function_type else {
            return Err("a call without its function type".into());
        };
        let LlvmType::Function { result, .. } = LlvmType::from_mir_text(text) else {
            return Err("a call without its function type".into());
        };
        Ok(result.resolved().into_owned())
    }

    /// The arguments of an arrival or receiver of abnormal edges: first the result a second
    /// return of a returns-twice call arrives with, in the registers it returns in, where the
    /// jump puts it, one argument for each; then those of SSA repair, as a phi's
    /// (doc/returns_twice.md).
    pub(super) fn arrival_arguments(
        &mut self,
        source_block: BlockId,
        block: BlockId,
    ) -> Result<()> {
        let mut arguments: Vec<ValueId> = self.cx.block(source_block).arguments()[1..].to_vec();
        if let Some(result) = self.arrival_result(source_block) {
            let call = crate::isel::returns_twice::arrival_call(self.cx, self.data, source_block)
                .ok_or("an arrival without its call")?;
            let return_type = self.invoke_return_type(call)?;
            let view = matchers::call_view(self.cx, call).ok_or("a call without its record")?;
            let convention = self.call_convention(call, &view, &return_type, false)?;
            if convention.return_pointer
                || convention
                    .return_values
                    .iter()
                    .any(|r| matches!(r.as_str(), "st0" | "st1"))
            {
                return Err(format!("A returns-twice call returning {}", return_type));
            }
            let registers: Vec<ValueId> = convention
                .return_values
                .iter()
                .map(|name| {
                    self.cx.add_argument(
                        block,
                        Type::Register(FixedRegister {
                            register: Register::by_text_name(name).expect("a register"),
                            subregister: None,
                            early_clobber: false,
                        }),
                    )
                })
                .collect();
            if crate::x86::abi::scalar_parts(&return_type).is_none() {
                let [register] = registers[..] else {
                    return Err("one register of a scalar result".into());
                };
                self.map_value(result, register);
            } else {
                let limbs = self.from_abi_parts(&return_type, registers, block)?;
                self.aggregate_parts.insert(result, limbs);
            }
            arguments.remove(0);
        }
        for argument in arguments {
            self.parameter_block_arguments(block, argument)?;
        }
        Ok(())
    }

    /// The argument of an arrival that takes its call's result, if any.
    pub(super) fn arrival_result(&self, source_block: BlockId) -> Option<ValueId> {
        let call = crate::isel::returns_twice::arrival_call(self.cx, self.data, source_block)?;
        let arguments = self.cx.block(source_block).arguments();
        if arguments.len() < 2 {
            return None;
        }
        // It comes first, unless nothing reads it and it is gone.
        let argument = arguments[1];
        let call_block = self.cx.operation(call).block.expect("a placed call");
        let incoming = matchers::incoming_value(self.cx, argument, call_block);
        (self.cx.value(incoming).owner == crate::ir::ValueProducer::Operation(call))
            .then_some(argument)
    }

    /// What an edge into the arrival or receiver `source_dest` passes: `result` for the result
    /// of its call, then what it passes to its other arguments, a struct member by member.
    pub(super) fn arrival_edge_values(
        &mut self,
        source_block: BlockId,
        source_dest: BlockId,
        result: Vec<ValueId>,
    ) -> Result<Vec<ValueId>> {
        let mut values = result;
        let skip = if self.arrival_result(source_dest).is_some() {
            2
        } else {
            1
        };
        let phis: Vec<_> = self.cx.block(source_dest).arguments()[skip..].to_vec();
        for phi in phis {
            let value = matchers::incoming_value(self.cx, phi, source_block);
            if crate::x86::abi::scalar_parts(&matchers::value_type(self.cx, phi)).is_none() {
                values.push(value);
            } else {
                values.extend(self.aggregate_parts(value)?);
            }
        }
        Ok(values)
    }

    /// The types of the registers the result arrives in at the arrival `source_block`, as
    /// `arrival_arguments` makes them.
    pub(super) fn arrival_parts(&self, source_block: BlockId) -> Result<Vec<LlvmType>> {
        let Some(call) = crate::isel::returns_twice::arrival_call(self.cx, self.data, source_block)
        else {
            return Ok(Vec::new());
        };
        if self.arrival_result(source_block).is_none() {
            return Ok(Vec::new());
        }
        let return_type = self.invoke_return_type(call)?;
        Ok(crate::x86::abi::abi_parts(&return_type).unwrap_or_else(|| vec![return_type]))
    }

    /// The dispatch block of abnormal edges stays one, with an edge to each arrival
    /// (doc/returns_twice.md).
    pub(super) fn select_abnormal_dispatch(&mut self, dispatch: OperationId) -> Result<Selected> {
        let source_block = self
            .cx
            .operation(dispatch)
            .block
            .expect("a placed dispatch");
        let block = self.block(source_block);
        for edge in self.cx.block(source_block).outgoing().to_vec() {
            let dest = self.cx.edge(edge).dest;
            // The jump sets the result, in the registers the arrival takes it in.
            let mut result = Vec::new();
            for part in self.arrival_parts(dest)? {
                result.push(self.undef_part(&part, block));
            }
            let values = self.arrival_edge_values(source_block, dest, result)?;
            self.jump_target_values(source_block, dest, &values)?;
        }
        crate::mir::copy_successor_probabilities(self.cx, source_block, block);
        let properties = crate::mir::OperationProperties::new(crate::mir::generic::Plain);
        crate::mir::new_mi_operation(self.cx, block, GenericOp::AbnormalDispatch, properties);
        Ok(Selected::Nothing)
    }

    /// Have the readers of each state of `state_substitutes` read its substitute, but for the
    /// operand defining the substitute.
    pub(super) fn substitute_states(&mut self) {
        for (state, keep, substitute) in std::mem::take(&mut self.state_substitutes) {
            self.cx.replace_uses_with(state, Some(substitute));
            self.cx.set_operand(keep, Some(state));
        }
    }

    pub(super) fn select_invoke_value(&mut self, invoke: OperationId) -> Result<Selected> {
        self.select_invoke(invoke)?;
        let result = matchers::result_value(self.cx, invoke);
        let value = *self
            .value_map
            .get(&result)
            .ok_or("an invoke made no value")?;
        Ok(Selected::Value(value))
    }
}
