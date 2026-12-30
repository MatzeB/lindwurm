//! Branches and returns (Python's `_isel_br` and `_isel_return`).
use super::{Result, Selected, Selector};
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, LlvmType, Type, add_mi_operand};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::{JCC_1, JMP_1, JMP64m, JMP64r, NEG8r, RET64};

impl Selector<'_> {
    pub(super) fn select_br(&mut self, branch: OperationId) -> Result<Selected> {
        let source_block = self.cx.operation(branch).block.expect("a placed branch");
        let block = self.block(source_block);
        let edges = self.cx.block(source_block).outgoing().to_vec();
        if edges.len() == 1 {
            let dest = self.cx.edge(edges[0]).dest;
            self.jump_target(source_block, dest)?;
            MachineBuilder::new(JMP_1, block).build(self.cx)?;
            return Ok(Selected::Nothing);
        }
        let inputs = matchers::data_inputs(self.cx, branch);
        if edges.len() != 2 || inputs.len() != 1 {
            return Err("a branch has one successor or a condition and two".into());
        }
        let (ccode, eflags) = self.condition(inputs[0], block)?;
        // Taken edge first. Even when both lead to the same block, each
        // passes its own values.
        for edge in edges {
            let values = self.edge_operand_values(edge)?;
            self.jump_target_values(source_block, self.cx.edge(edge).dest, &values)?;
        }
        // The edges are in the generic branch's order.
        let probabilities = self.source_probabilities(branch);
        let mut jcc = MachineBuilder::new(JCC_1, block)
            .cond("cond", ccode)
            .reg("eflags", eflags);
        jcc = jcc.source_probabilities(probabilities);
        jcc.build(self.cx)?;
        Ok(Selected::Nothing)
    }

    /// Jump to a `blockaddress`, retaining every possible landing edge. A sole target read can be
    /// the jump's memory operand if its output state goes directly to the successors.
    pub(super) fn select_indirect_br(&mut self, branch: OperationId) -> Result<Selected> {
        let source_block = self.cx.operation(branch).block.expect("a placed branch");
        let block = self.block(source_block);
        let edges = self.cx.block(source_block).outgoing().to_vec();
        let probabilities = self.source_probabilities(branch);
        let target = matchers::data_inputs(self.cx, branch)[0];
        let mut matched = self.match_load_address_operand(target, &super::fold::Fold::default())?;
        let mut join = None;
        if let Some((load, _)) = &matched {
            let edge_operands: Vec<crate::ir::OperandId> = edges
                .iter()
                .map(|&e| self.cx.edge(e).operands()[0])
                .collect();
            let blocked = self.cx.operation(*load).results().iter().any(|&r| {
                self.cx.value(r).ty == Type::State
                    && self
                        .cx
                        .value(r)
                        .uses()
                        .iter()
                        .any(|u| !edge_operands.contains(u))
            });
            if blocked {
                join = self.dispatch_state_join(*load, &edge_operands);
                if join.is_none() {
                    matched = None;
                }
            }
        }
        if let Some((load, address)) = matched {
            let state = match join {
                None => Input::Later(self.state_input(load)),
                Some(join) => {
                    // The read waits for the join's other reads too, which nothing orders
                    // against it; the jump's state is then the join's. The mapping has to stand
                    // before the edges ask for the join.
                    let mut inputs: Vec<ValueId> = self
                        .cx
                        .operation(join)
                        .operands()
                        .iter()
                        .map(|&o| self.cx.operand(o).value.expect("a join input"))
                        .filter(|&v| {
                            !matches!(self.cx.value(v).owner, crate::ir::ValueProducer::Operation(o) if o == load)
                        })
                        .collect();
                    if let Some(own) = crate::mir::state::optional_input_state(self.cx, load)
                        && !inputs.contains(&own)
                    {
                        inputs.push(own);
                    }
                    let selected = crate::mir::new_mi_operation(
                        self.cx,
                        block,
                        GenericOp::StateJoin,
                        crate::mir::OperationProperties::default(),
                    );
                    for input in inputs {
                        let operand =
                            crate::mir::add_mi_operand(self.cx, selected, None, Some(Type::State));
                        self.set_or_enqueue_state(operand, input)?;
                    }
                    Input::Now(self.cx.add_result(selected, Type::State))
                }
            };
            let builder = MachineBuilder::new(JMP64m, block).state(state);
            let builder = self.with_address(builder, "dst", &address, false)?;
            let built = self.build_with_probabilities(builder, probabilities)?;
            let state = built.state().expect("a jump's state");
            self.map_state(load, Selected::Value(state));
            if let Some(join) = join {
                let result = self.cx.operation(join).results()[0];
                self.state_joins.insert(result, state);
            }
            for &edge in &edges {
                let dest = self.cx.edge(edge).dest;
                self.jump_target(source_block, dest)?;
            }
            return Ok(Selected::Nothing);
        }
        for &edge in &edges {
            let dest = self.cx.edge(edge).dest;
            self.jump_target(source_block, dest)?;
        }
        let builder = MachineBuilder::new(JMP64r, block).reg("dst", Input::Later(target));
        self.build_with_probabilities(builder, probabilities)?;
        Ok(Selected::Nothing)
    }

    /// The state join through which a computed goto's target read reaches the edges: the read's
    /// state has no other reader, the join's result goes to the edges alone, and the join's other
    /// inputs are reads, the block's incoming state or the read's own input. None for any other
    /// shape (Python `_dispatch_state_join`).
    fn dispatch_state_join(
        &self,
        load: OperationId,
        edge_operands: &[crate::ir::OperandId],
    ) -> Option<OperationId> {
        let states: Vec<ValueId> = self
            .cx
            .operation(load)
            .results()
            .iter()
            .copied()
            .filter(|&r| self.cx.value(r).ty == Type::State)
            .collect();
        if states.len() != 1 || self.cx.value(states[0]).uses().len() != 1 {
            return None;
        }
        let use_ = self.cx.value(states[0]).uses()[0];
        let OperandOwner::Operation(join) = self.cx.operand(use_).owner else {
            return None;
        };
        if self.cx.opcode(join) != GenericOp::StateJoin.id()
            || self.cx.operation(join).block != self.cx.operation(load).block
            || self
                .cx
                .value(self.cx.operation(join).results()[0])
                .uses()
                .iter()
                .any(|u| !edge_operands.contains(u))
        {
            return None;
        }
        let own = crate::mir::state::optional_input_state(self.cx, load);
        for &operand in self.cx.operation(join).operands() {
            let value = self.cx.operand(operand).value?;
            if value == states[0] || Some(value) == own {
                continue;
            }
            match self.cx.value(value).owner {
                crate::ir::ValueProducer::Block(_) => {}
                crate::ir::ValueProducer::Operation(owner) => {
                    if !crate::isel::unread_loads::unordered_load(self.cx, owner) {
                        return None;
                    }
                }
            }
        }
        Some(join)
    }

    /// A generic `loop_infinite` stays one, with both its edges: the loop goes on along the
    /// first, the second leads to the trap.
    pub(super) fn select_loop_infinite(&mut self, branch: OperationId) -> Result<Selected> {
        let source_block = self.cx.operation(branch).block.expect("a placed branch");
        let block = self.block(source_block);
        for edge in self.cx.block(source_block).outgoing().to_vec() {
            let dest = self.cx.edge(edge).dest;
            self.jump_target(source_block, dest)?;
        }
        let probabilities = self.source_probabilities(branch);
        let (probabilities, profiled) = match probabilities {
            Some((probabilities, profiled)) => (Some(probabilities), profiled),
            None => (None, false),
        };
        crate::mir::set_successor_probabilities(self.cx, block, probabilities, profiled);
        let properties = crate::mir::OperationProperties::new(crate::mir::generic::Plain);
        crate::mir::new_mi_operation(self.cx, block, GenericOp::LoopInfinite, properties);
        Ok(Selected::Nothing)
    }

    fn build_with_probabilities(
        &mut self,
        builder: MachineBuilder,
        probabilities: Option<(Vec<u32>, bool)>,
    ) -> Result<crate::x86::builder::Built> {
        self.build(builder.source_probabilities(probabilities))
    }

    /// The probabilities of the outgoing edges of `terminator`'s block and whether they are its
    /// profile weights (Python's `copy_successor_probabilities`).
    pub(super) fn source_probabilities(&self, terminator: OperationId) -> Option<(Vec<u32>, bool)> {
        let block = self.cx.operation(terminator).block?;
        let probabilities = crate::mir::successor_probabilities(self.cx, block)?.to_vec();
        Some((
            probabilities,
            crate::mir::has_profiled_probabilities(self.cx, block),
        ))
    }

    pub(super) fn select_return(&mut self, ret: OperationId) -> Result<Selected> {
        let source_block = self.cx.operation(ret).block.expect("a placed return");
        let block = self.block(source_block);
        self.guard_return(source_block)?;
        if let Some(call) = self.match_tail_call(ret)? {
            let (state, value) = self.call(call, true)?;
            let Selected::Value(state) = state else {
                return Err("a tail call makes a state".into());
            };
            // An ABI restoration edge, not a branch to emitted code: its operands make the
            // callee-save restoration visible to allocation and the verifier.
            let edge = self.cx.add_successor(block, self.exit, &[state]);
            let call_result = self
                .cx
                .operation(call)
                .results()
                .iter()
                .copied()
                .find(|&r| self.cx.value(r).ty != Type::State);
            // Only results the function returns: a void caller may discard the callee's.
            let returned: Vec<ValueId> = match call_result
                .map(|r| matchers::value_type(self.cx, r))
                .and_then(|ty| crate::x86::abi::abi_parts(&ty).map(|members| members.len()))
            {
                _ if self.return_values.is_empty() => Vec::new(),
                Some(count) => {
                    let parts = self
                        .aggregate_parts
                        .get(&call_result.expect("a result"))
                        .ok_or("a call without its parts")?;
                    parts[..count].to_vec()
                }
                None => value.into_iter().collect(),
            };
            for result in returned {
                self.cx.add_operand(OperandOwner::Edge(edge), Some(result));
            }
            self.add_callee_save_return_operands(edge);
            return Ok(Selected::Nothing);
        }
        MachineBuilder::new(RET64, block).build(self.cx)?;
        let edge = self.cx.add_successor(block, self.exit, &[]);
        let state_operand = self.cx.add_operand(OperandOwner::Edge(edge), None);
        let source_edge = self.cx.block(source_block).outgoing()[0];
        let source_values: Vec<_> = self.cx.edge(source_edge).operands()[1..]
            .iter()
            .map(|&o| matchers::operand_value(self.cx, o))
            .collect();
        let mut returned = Vec::new();
        for value in source_values {
            returned.extend(self.passed_values(value)?);
        }
        if let Some(index) = self.sret_index {
            // The callee returns the sret pointer in RAX.
            let entry = self.source.entry(self.cx).expect("an entry block");
            let argument = self.cx.block(entry).arguments()[1 + index];
            let pointer = *self
                .value_map
                .get(&argument)
                .ok_or("the sret pointer was not selected")?;
            returned.push(pointer);
        }
        if let Some(pointer) = self.return_pointer {
            // Store the members where the caller's pointer says, then return it.
            let return_type = match &self.declared_result {
                Some(declared) => declared.resolved().into_owned(),
                None => source_returned_type(self, source_edge),
            };
            let members = crate::x86::abi::memory_pieces(&return_type, &self.layout)?;
            let mut state = if let Some(&first) = self.cx.block(source_block).outgoing().first() {
                self.cx
                    .operand(self.cx.edge(first).operands()[0])
                    .value
                    .expect("a state")
            } else {
                self.state_input(ret)
            };
            let mut chain_started = false;
            for ((offset, member), value) in members.into_iter().zip(returned.iter().copied()) {
                if crate::mir::state::is_arbitrary_instance(self.cx, value) {
                    continue; // Poison members are left alone.
                }
                let address = crate::x86::builder::Address {
                    constant: Some(crate::x86::operands::ConstantAddress::offset(offset as i64)),
                    base: Some(Input::Now(pointer)),
                    ..Default::default()
                };
                let state_input = if chain_started {
                    Input::Now(state)
                } else {
                    self.input_of(state)
                };
                let value_input = self.input_of(value);
                state =
                    self.member_store(block, state_input, value_input, &member, address, None)?;
                chain_started = true;
            }
            if chain_started {
                self.cx.set_operand(state_operand, Some(state));
            } else {
                self.set_or_enqueue_block_end(state_operand, source_block)?;
            }
            self.cx.add_operand(OperandOwner::Edge(edge), Some(pointer));
            self.add_callee_save_return_operands(edge);
            return Ok(Selected::Nothing);
        }
        if returned.len() != self.return_values.len() {
            return Err("returned values do not match the calling convention".into());
        }
        // Values returned on the x87 stack are moved from their XMM registers by a pseudo.
        let mut bridged_state = None;
        if self
            .convention
            .return_values
            .iter()
            .any(|n| matches!(n.as_str(), "st0" | "st1"))
        {
            let value_type = source_returned_type(self, source_edge);
            let types =
                crate::x86::abi::scalar_parts(&value_type).unwrap_or_else(|| vec![value_type]);
            let source_state = self.block_end_state(source_block);
            let registers = self.convention.return_values.clone();
            let (state, converted) =
                self.bridge_abi(block, source_state, &returned, &types, &registers, true)?;
            returned = converted;
            bridged_state = Some(state);
        }
        let single = returned.len() == 1;
        for value in returned {
            if single
                && let Some(byte) = self.returned_condition_byte(block, source_block, value)?
            {
                self.cx.add_operand(OperandOwner::Edge(edge), Some(byte));
            } else if self.is_selected(value) {
                self.cx.add_operand(OperandOwner::Edge(edge), Some(value));
            } else {
                let operand = self.cx.add_operand(OperandOwner::Edge(edge), None);
                self.set_or_enqueue(operand, value);
            }
        }
        self.add_callee_save_return_operands(edge);
        match bridged_state {
            Some(state) => self.cx.set_operand(state_operand, Some(state)),
            None => self.set_or_enqueue_block_end(state_operand, source_block)?,
        }
        let _ = add_mi_operand;
        Ok(Selected::Nothing)
    }

    /// Whether the return follows a call that becomes a tail jump (Python's `_match_tail_call`):
    /// the last stateful instruction is a direct call whose result, if any, is returned
    /// unchanged in the same register.
    /// The calling convention the module's data declares this function with (0, C, without one).
    fn caller_calling_convention(&self) -> u16 {
        let Some(data) = self.data else {
            return 0;
        };
        let Some(value) = data.named_global(self.function.name.as_bytes()) else {
            return 0;
        };
        match data.value(value).map(|v| v.kind) {
            Ok(crate::llvm_ir::ValueKind::Function(id)) => data
                .function(id)
                .map_or(0, |function| function.calling_convention.number()),
            _ => 0,
        }
    }

    /// The call that can be the last thing a returning block does: the one its last state comes
    /// from, or the one whose value it returns if nothing waits for that call's state, as with
    /// a libcall on the arbitrary state. The state edges say so, not the operation list
    /// (Python `_last_call`).
    fn last_call(&self, ret: OperationId) -> Option<OperationId> {
        let is_call = |cx: &crate::mir::Context, value: ValueId| match cx.value(value).owner {
            crate::ir::ValueProducer::Operation(owner)
                if cx.opcode(owner) == GenericOp::Call.id() =>
            {
                Some(owner)
            }
            _ => None,
        };
        if let Some(state) = self.standing.get(&ret).copied().flatten()
            && let Some(call) = is_call(self.cx, state)
        {
            return Some(call);
        }
        let block = self.cx.operation(ret).block.expect("a placed return");
        let edge = self.cx.block(block).outgoing()[0];
        let values = &self.cx.edge(edge).operands()[1..];
        let [value] = values else {
            return None;
        };
        let call = is_call(self.cx, self.cx.operand(*value).value?)?;
        (self.cx.operation(call).block == Some(block)
            && self
                .cx
                .value(crate::mir::state::state_result(self.cx, call))
                .uses()
                .is_empty())
        .then_some(call)
    }

    /// The call `ret` returns the result of, if it can be a tail jump (Python
    /// `_match_tail_call`). A call that cannot jump stays one ([`Self::tail_call_obstacle`]),
    /// except a `musttail` call: that is an error, with the reason.
    fn match_tail_call(&mut self, ret: OperationId) -> Result<Option<OperationId>> {
        let Some(call) = self.last_call(ret) else {
            return Ok(None);
        };
        let Some(obstacle) = self.tail_call_obstacle(ret, call)? else {
            return Ok(Some(call));
        };
        let musttail = matchers::call_view(self.cx, call)
            .is_some_and(|view| view.tail_kind == crate::mir::generic::TailCallKind::Musttail);
        if musttail {
            return Err(format!("Unsupported musttail call: {obstacle}"));
        }
        Ok(None)
    }

    /// Why `call`, the last call before `ret`, cannot be a tail jump; none if it can (Python
    /// `_tail_call_obstacle`).
    ///
    /// A returned value must be forwarded unchanged, with matching types and no other uses. A void
    /// caller may discard an integer or pointer returned in a general-purpose register. The callee
    /// must keep the registers the caller's caller expects kept. Arguments must be in registers,
    /// except for a `musttail` call whose prototype matches the caller's. Its stack arguments
    /// reuse the incoming slots. A plain or `tail` call declines any
    /// function with an alloca, because its storage must remain alive until the callee has
    /// returned; the `musttail` marker promises that the callee does not access it.
    fn tail_call_obstacle(
        &mut self,
        ret: OperationId,
        call: OperationId,
    ) -> Result<Option<&'static str>> {
        use crate::mir::generic::TailCallKind;
        let Some(view) = matchers::call_view(self.cx, call) else {
            return Ok(Some("the call has no record"));
        };
        let musttail = view.tail_kind == TailCallKind::Musttail;
        if self.convention.return_pointer {
            return Ok(Some("the result is returned in memory"));
        }
        if self
            .convention
            .return_values
            .iter()
            .any(|n| matches!(n.as_str(), "st0" | "st1"))
        {
            return Ok(Some("the result is returned on the x87 stack"));
        }
        // A plain call is eligible too, but `notail` forbids a jump, and `"disable-tail-calls"`
        // leaves only `musttail` calls jumps, as in llc.
        if view.tail_kind == TailCallKind::Notail || (!self.policy.tail_calls && !musttail) {
            return Ok(Some("tail calls are disabled"));
        }
        if !musttail && (self.variadic || view.forwards_variadic_arguments) {
            return Ok(Some("the caller is variadic"));
        }
        let Type::Llvm(text) = view.function_type else {
            return Ok(Some("the call has no function type"));
        };
        let LlvmType::Function {
            result: call_result_type,
            ..
        } = LlvmType::from_mir_text(text)
        else {
            return Ok(Some("the call has no function type"));
        };
        let arguments = matchers::call_arguments(self.cx, call);
        let parts = |ty: &LlvmType| {
            crate::x86::abi::scalar_parts(ty).is_some() || matches!(ty, LlvmType::X86Fp80)
        };
        if !musttail
            && arguments
                .iter()
                .any(|&a| parts(&matchers::value_type(self.cx, a)))
        {
            // An i128, struct or array passes as several parts; only a musttail call, whose
            // prototype is the caller's, has them placed checked.
            return Ok(Some("an argument passes in several parts"));
        }
        let source_block = self.cx.operation(ret).block.expect("a placed return");
        let edge = self.cx.block(source_block).outgoing()[0];
        let returned: Vec<_> = self.cx.edge(edge).operands()[1..]
            .iter()
            .map(|&o| matchers::operand_value(self.cx, o))
            .collect();
        let call_result = self
            .cx
            .operation(call)
            .results()
            .iter()
            .copied()
            .find(|&r| self.cx.value(r).ty != Type::State);
        let call_uses = call_result.map_or(0, |r| self.cx.value(r).uses().len());
        if !returned.is_empty() {
            // The declared type: that of the returned value may be another for the same register.
            let exit = self.source.exit(self.cx).expect("an exit block");
            let function_return = self.declared_result.clone().unwrap_or_else(|| {
                matchers::value_type(self.cx, self.cx.block(exit).arguments()[1])
            });
            // A musttail call's `ret undef` returns the callee's result.
            let undefined = musttail
                && call_uses == 0
                && matchers::matches(
                    self.cx,
                    returned[0],
                    &[GenericOp::Arbitrary, GenericOp::Undef, GenericOp::Poison],
                );
            if matches!(*call_result_type, LlvmType::Void)
                || !(undefined || (Some(returned[0]) == call_result && call_uses == 1))
                || *call_result_type != function_return
            {
                return Ok(Some("the call's result is not what the function returns"));
            }
            let result_value = call_result.expect("a call result");
            let result_register = match &self.cx.value(result_value).ty {
                Type::Fixed(_, c) => crate::x86::registers::Register::by_text_name(&c.register),
                _ => self
                    .convention
                    .return_values
                    .first()
                    .and_then(|n| crate::x86::registers::Register::by_text_name(n)),
            };
            let return_register = match &self.cx.value(self.return_values[0]).ty {
                Type::Register(fixed) => Some(fixed.register),
                _ => None,
            };
            if result_register != return_register {
                // A tail jump cannot move the callee's result after it returns.
                return Ok(Some("the callee returns the result elsewhere"));
            }
        } else if !matches!(*call_result_type, LlvmType::Void) {
            // A void caller may discard an integer or pointer returned in a general-purpose
            // register.
            let discardable = match &*call_result_type {
                LlvmType::Pointer { .. } => true,
                LlvmType::Integer(bits) => *bits <= 64,
                _ => false,
            };
            if musttail || !self.return_values.is_empty() || !discardable || call_uses != 0 {
                return Ok(Some("the call's result is not what the function returns"));
            }
        }
        let caller = self.caller_calling_convention();
        let convention = self.call_convention(call, &view, &call_result_type, true)?;
        if convention.return_pointer {
            return Ok(Some("the callee returns its result in memory"));
        }
        if convention.preserve_none
            && self.callee_saves.iter().any(|saved| {
                saved.name != "rsp" && !super::PRESERVE_NONE_CALLEE_SAVED.contains(&saved.name)
            })
        {
            // A C function's caller expects RBX and R12 to R15 back, which a preserve_none
            // callee need not keep.
            return Ok(Some(
                "the callee does not keep the registers the caller keeps",
            ));
        }
        let target = matchers::operand_value(self.cx, self.cx.operation(call).operands()[0]);
        let indirect = matchers::global_symbol(self.cx, target).is_none();
        if indirect && view.calling_convention != i64::from(caller) {
            return Ok(Some("an indirect callee has another calling convention"));
        }
        let stack_end = super::calls::stack_end(&convention);
        if stack_end != 0 {
            if !musttail {
                // Reusing the caller's incoming argument slots needs separate lowering; the
                // ordinary outgoing area dies in the epilogue.
                return Ok(Some("arguments are passed on the stack"));
            }
            if stack_end > super::calls::stack_end(&self.convention) {
                return Ok(Some(
                    "the callee takes more stack arguments than the caller",
                ));
            }
            if super::dynamic_stack::call_area_alignment(&convention)
                > super::dynamic_stack::call_area_alignment(&self.convention)
            {
                return Ok(Some(
                    "the callee requires stricter stack alignment than the caller",
                ));
            }
        }
        let mut taken: Vec<String> = convention
            .argument_locations
            .iter()
            .filter_map(|location| match location {
                crate::x86::abi::Location::Register(name) => Some(name.clone()),
                _ => None,
            })
            .collect();
        if view.forwards_variadic_arguments {
            taken.extend(
                super::calls::VARIADIC_REGISTERS
                    .iter()
                    .map(|r| r.to_string()),
            );
        }
        if indirect
            && crate::x86::registers::CLS_GR64_TC
                .info()
                .members
                .iter()
                .map(|&r| crate::x86::registers::Register(r).text_name())
                .filter(|name| !matches!(name.as_str(), "rip" | "rsp"))
                .all(|name| taken.contains(&name))
        {
            // The target needs a register no argument takes and no epilogue restores; llc runs
            // out of registers here.
            return Ok(Some(
                "the arguments leave no register for an indirect target",
            ));
        }
        if !musttail {
            let has_alloca = self.source.blocks(self.cx).iter().any(|&b| {
                self.cx
                    .block(b)
                    .operations()
                    .iter()
                    .any(|&o| self.cx.opcode(o) == GenericOp::Alloca.id())
            });
            if has_alloca {
                return Ok(Some("the function has an alloca"));
            }
        }
        let mut unsupported = vec!["inalloca", "preallocated"];
        if !musttail {
            unsupported.push("byval");
        }
        let memory_attribute = |names: &[crate::mir::DataValue]| {
            crate::isel::call_signature::data_names(names)
                .iter()
                .any(|(name, _)| unsupported.contains(&name.as_str()))
        };
        let declared_byval = !musttail
            && matchers::direct_callee(self.cx, call)
                .and_then(|name| {
                    super::memory_arguments::declared_memory_arguments(
                        self.data,
                        &self.layout,
                        name,
                        arguments.len(),
                    )
                    .ok()
                })
                .is_some_and(|(byval, _)| byval.iter().any(Option::is_some));
        if (!musttail && self.own_byval)
            || declared_byval
            || view.argument_attributes.iter().any(|a| memory_attribute(a))
        {
            return Ok(Some("an argument is byval, inalloca or preallocated"));
        }
        // An sret call may be a tail call where it passes our own sret pointer.
        let call_sret = super::memory_arguments::call_sret_index(self.cx, self.data, call, &view);
        if self.sret_index.is_some() || call_sret.is_some() {
            let entry = self.source.entry(self.cx).expect("an entry block");
            let own = self
                .sret_index
                .map(|index| self.cx.block(entry).arguments()[1 + index]);
            if own.is_none()
                || call_sret.is_none()
                || Some(arguments[call_sret.expect("an sret")]) != own
            {
                return Ok(Some(
                    "the call does not pass on the function's own sret pointer",
                ));
            }
        }
        Ok(None)
    }

    /// The `setcc` byte alone for a returned `i1` or `i8` that a comparison computes, zero-extended
    /// or, negated, sign-extended: what the caller reads of such a result is AL. None for anything
    /// else, which keeps its register value.
    fn returned_condition_byte(
        &mut self,
        block: crate::ir::BlockId,
        source_block: crate::ir::BlockId,
        source_value: crate::ir::ValueId,
    ) -> Result<Option<crate::ir::ValueId>> {
        let exit = self.source.exit(self.cx).expect("an exit block");
        let Some(&returned) = self.cx.block(exit).arguments().get(1) else {
            return Ok(None);
        };
        // The function's own type: one lane of `<1 x i8>` or the member of a struct is an integer
        // here too, but keeps its register value.
        let declared = match &self.declared_result {
            Some(declared) => declared.clone(),
            None => matchers::value_type(self.cx, returned),
        };
        if !matches!(declared, LlvmType::Integer(1 | 8)) {
            return Ok(None);
        }
        let mut condition = source_value;
        let mut negate = false;
        if matchers::matches(self.cx, source_value, &[GenericOp::Zext, GenericOp::Sext]) {
            let LlvmType::Integer(bits) = matchers::value_type(self.cx, source_value) else {
                return Ok(None);
            };
            if bits > 8 {
                return Ok(None);
            }
            condition = matchers::input_value(self.cx, source_value, 0);
            negate = matchers::matches(self.cx, source_value, &[GenericOp::Sext]);
        }
        if matchers::value_type(self.cx, condition) != LlvmType::Integer(1) {
            return Ok(None);
        }
        if matchers::matches(self.cx, condition, &[GenericOp::Fcmp]) {
            // One `setcc` for the conditions a single test decides, not those that also look at
            // the parity flag, nor x87 comparisons.
            let fcmp = matchers::defining_op(self.cx, condition).expect("a comparison");
            let GenericProps::Compare(props) = matchers::generic(self.cx, fcmp).clone() else {
                return Ok(None);
            };
            let single = super::fcmp::fcmp_condition(props.pred).is_some_and(|c| !c.needs_parity());
            if !single || !self.fcmp_uses_flags(fcmp) {
                return Ok(None);
            }
            let (ccode, flags) = self.condition(condition, block)?;
            let byte = self.setcc_byte(block, flags, ccode)?;
            if !negate {
                return Ok(Some(byte));
            }
            let negation = self.build(MachineBuilder::new(NEG8r, block).reg("src1", byte))?;
            return Ok(Some(negation.result("dst")));
        }
        if !matchers::matches(self.cx, condition, &[GenericOp::Icmp]) {
            return Ok(None);
        }
        // Read in the comparison's own block, its flags may fold a load, as the `setcc` of its
        // value does.
        let icmp = matchers::defining_op(self.cx, condition).expect("a comparison");
        let local = self.cx.operation(icmp).block == Some(source_block);
        let (ccode, flags) = self.icmp_flags(icmp, local)?;
        let byte = self.setcc_byte(block, flags, ccode)?;
        if !negate {
            return Ok(Some(byte));
        }
        let negation = self.build(MachineBuilder::new(NEG8r, block).reg("src1", byte))?;
        Ok(Some(negation.result("dst")))
    }

    /// The returns this slice does not select yet, by name: a tail call, a returned condition
    /// byte, an aggregate.
    fn guard_return(&mut self, source_block: crate::ir::BlockId) -> Result<()> {
        let edge = self.cx.block(source_block).outgoing()[0];
        for &operand in &self.cx.edge(edge).operands()[1..] {
            let value = matchers::operand_value(self.cx, operand);
            if !matches!(
                &*matchers::value_type(self.cx, value).resolved(),
                LlvmType::Integer(_)
                    | LlvmType::Pointer { .. }
                    | LlvmType::Half
                    | LlvmType::BFloat
                    | LlvmType::Float
                    | LlvmType::Double
                    | LlvmType::Vector { .. }
                    | LlvmType::Struct { .. }
                    | LlvmType::Array { .. }
                    | LlvmType::X86Fp80
            ) {
                return Err("returning this type is not selected yet".into());
            }
        }
        Ok(())
    }
}

/// The LLVM type of the one value a function returns in memory (its declared result).
fn source_returned_type(selector: &Selector<'_>, edge: crate::ir::EdgeId) -> LlvmType {
    let value = matchers::operand_value(selector.cx, selector.cx.edge(edge).operands()[1]);
    matchers::value_type(selector.cx, value)
}
