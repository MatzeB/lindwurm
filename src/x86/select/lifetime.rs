//! Lifetime markers of static allocas (Python's `isel/alloca_lifetime.py`, the lifetime branch of
//! `_isel_builtin` and `x86/lifetime.py`'s `discard_unused_lifetimes`).
use super::{Result, Selected, Selector};
use crate::hash::HashMap;
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, Type};
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::{AddressTarget, PropValue};

const DEAD: u8 = 1;
const LIVE: u8 = 2;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Event {
    Start,
    End,
    Access,
    Observe,
}

impl Selector<'_> {
    /// Whether argument `index` of the call carries `nocapture` (or `captures(none)`).
    fn noncapturing(&self, call: OperationId, index: usize) -> bool {
        let Some(view) = matchers::call_view(self.cx, call) else {
            return false;
        };
        let text = |s: String| {
            let s = s.to_ascii_lowercase();
            s.contains("nocapture")
                || s.contains("captures(none)")
                || (s.contains("captures") && s.contains("none"))
        };
        if view
            .argument_attributes
            .get(index)
            .is_some_and(|a| text(format!("{a:?}")))
        {
            return true;
        }
        if let Some(name) = matchers::direct_callee(self.cx, call)
            && let Some(data) = self.data
            && let Some(global) = data.named_global(name.as_bytes())
            && let Ok(value) = data.value(global)
            && let crate::llvm_ir::ValueKind::Function(id) = value.kind
            && let Ok(function) = data.function(id)
            && let Some(attributes) = function.argument_attributes(index)
        {
            return text(format!("{attributes:?}"));
        }
        false
    }

    /// The lifetime events of the pointer's uses, and whether none of them lets it escape.
    fn lifetime_events(
        &self,
        pointer: ValueId,
        size: i128,
    ) -> Option<(HashMap<OperationId, Event>, bool)> {
        let mut events = HashMap::default();
        let mut does_not_escape = true;
        let mut pending = vec![pointer];
        let mut visited = crate::hash::HashSet::default();
        while let Some(value) = pending.pop() {
            if !visited.insert(value) {
                continue;
            }
            for &use_ in self.cx.value(value).uses() {
                let operation = match self.cx.operand(use_).owner {
                    OperandOwner::Edge(edge) => {
                        let dest = self.cx.edge(edge).dest;
                        let number = self.cx.operand(use_).number;
                        pending.push(self.cx.block(dest).arguments()[number]);
                        continue;
                    }
                    OperandOwner::Operation(operation) => operation,
                };
                let number = self
                    .cx
                    .operation(operation)
                    .operands()
                    .iter()
                    .position(|&o| o == use_)?;
                let op = GenericOp::from_id(self.cx.opcode(operation))?;
                if (matches!(op, GenericOp::PtrAdd | GenericOp::Bitcast) && number == 0)
                    || (op == GenericOp::Select && matches!(number, 1 | 2))
                {
                    let result = matchers::result_value(self.cx, operation);
                    matchers::pointer_address_space(self.cx, result)?;
                    pending.push(result);
                    continue;
                }
                if op == GenericOp::Icmp {
                    events.insert(operation, Event::Observe);
                    does_not_escape = false;
                    continue;
                }
                crate::mir::state::optional_input_state(self.cx, operation)?;
                if (op == GenericOp::Load && number == 0) || (op == GenericOp::Store && number == 1)
                {
                    events.insert(operation, Event::Access);
                    continue;
                }
                let name = if op == GenericOp::BuiltinCall {
                    matchers::callee_name(self.cx, operation)
                } else {
                    None
                };
                if let Some(name) = name.filter(|n| {
                    n.starts_with("llvm.lifetime.start") || n.starts_with("llvm.lifetime.end")
                }) {
                    let arguments = matchers::call_arguments(self.cx, operation);
                    let view = matchers::call_view(self.cx, operation)?;
                    let sized = arguments.len() == 2
                        && !matchers::int_constant(self.cx, arguments[0]).is_some_and(|c| {
                            num_traits::ToPrimitive::to_i128(c)
                                .is_some_and(|c| c == -1 || c == size)
                        });
                    if value != pointer
                        || !matches!(arguments.len(), 1 | 2)
                        || *arguments.last()? != pointer
                        || !view.bundles.is_empty()
                        || sized
                    {
                        return None;
                    }
                    events.insert(
                        operation,
                        if name.starts_with("llvm.lifetime.start") {
                            Event::Start
                        } else {
                            Event::End
                        },
                    );
                } else if op == GenericOp::Store && number == 0 {
                    events.insert(operation, Event::Access);
                    does_not_escape = false;
                } else if matches!(
                    op,
                    GenericOp::Call
                        | GenericOp::BuiltinCall
                        | GenericOp::InlineAsmCall
                        | GenericOp::Invoke
                ) {
                    let index = number as isize
                        - isize::from(matches!(op, GenericOp::Call | GenericOp::Invoke));
                    let view = matchers::call_view(self.cx, operation)?;
                    if !view.bundles.is_empty() || index < 0 || index >= view.num_arguments as isize
                    {
                        return None;
                    }
                    let noncapturing =
                        op != GenericOp::Invoke && self.noncapturing(operation, index as usize);
                    if op == GenericOp::InlineAsmCall && !noncapturing {
                        return None;
                    }
                    events.insert(operation, Event::Access);
                    does_not_escape &= noncapturing;
                } else {
                    return None;
                }
            }
        }
        Some((events, does_not_escape))
    }

    fn input_mask(&self, operation: OperationId, states: &HashMap<ValueId, u8>) -> u8 {
        let mut mask = 0;
        for &operand in self.cx.operation(operation).operands() {
            if let Some(value) = self.cx.operand(operand).value
                && self.cx.value(value).ty == Type::State
            {
                mask |= states.get(&value).copied().unwrap_or(0);
            }
        }
        mask
    }

    /// The lifetime state of every state value reached from the entry (Python's
    /// `_flow_lifetimes`).
    fn flow_lifetimes(&self, events: &HashMap<OperationId, Event>) -> HashMap<ValueId, u8> {
        let entry = self.source.entry(self.cx).expect("an entry");
        let entry_state = self.cx.block(entry).arguments()[0];
        let mut states: HashMap<ValueId, u8> = HashMap::default();
        states.insert(entry_state, DEAD);
        let mut pending = std::collections::VecDeque::from([entry_state]);
        // State masks grow by union. A boundary's transfer distributes over the union, so each
        // use propagates its incoming mask without rescanning other operands. Only the fixed
        // point matters, independent of use-list order.
        while let Some(state) = pending.pop_front() {
            let mask = states[&state];
            for &use_ in self.cx.value(state).uses() {
                match self.cx.operand(use_).owner {
                    OperandOwner::Edge(edge) => {
                        let dest = self.cx.edge(edge).dest;
                        let argument =
                            self.cx.block(dest).arguments()[self.cx.operand(use_).number];
                        if argument == entry_state {
                            continue;
                        }
                        let old = states.get(&argument).copied().unwrap_or(0);
                        if old | mask != old {
                            states.insert(argument, old | mask);
                            pending.push_back(argument);
                        }
                    }
                    OperandOwner::Operation(operation) => {
                        let outgoing = match events.get(&operation) {
                            Some(Event::Start) => LIVE,
                            Some(Event::End) => DEAD,
                            _ => mask,
                        };
                        for &result in self.cx.operation(operation).results() {
                            if self.cx.value(result).ty != Type::State {
                                continue;
                            }
                            let old = states.get(&result).copied().unwrap_or(0);
                            if old | outgoing != old {
                                states.insert(result, old | outgoing);
                                pending.push_back(result);
                            }
                        }
                    }
                }
            }
        }
        states
    }

    /// The scoped-lifetime proof and, independently, nonescape within it (Python's
    /// `scoped_lifetime`).
    pub(super) fn scoped_lifetime(&self, pointer: ValueId, size: i128) -> (bool, bool) {
        // Whole-object markers must name the alloca itself. Avoid traversing all aliases of
        // locals that have no start marker.
        let starts = self.cx.value(pointer).uses().iter().any(|&use_| {
            matches!(self.cx.operand(use_).owner, OperandOwner::Operation(operation)
                if GenericOp::from_id(self.cx.opcode(operation)) == Some(GenericOp::BuiltinCall)
                    && matchers::callee_name(self.cx, operation)
                        .is_some_and(|name| name.starts_with("llvm.lifetime.start")))
        });
        if !starts {
            return (false, false);
        }
        let Some((events, does_not_escape)) = self.lifetime_events(pointer, size) else {
            return (false, false);
        };
        if ![Event::Start, Event::End, Event::Access]
            .iter()
            .all(|kind| events.values().any(|event| event == kind))
        {
            return (false, false);
        }
        let exit = self.source.exit(self.cx).expect("an exit");
        let states = self.flow_lifetimes(&events);
        let boundary_blocks: crate::hash::HashSet<_> = events
            .iter()
            .filter(|(_, event)| matches!(event, Event::Start | Event::End))
            .map(|(&operation, _)| crate::x86::access::block_of(self.cx, operation))
            .collect();
        for (&operation, event) in &events {
            if *event == Event::Observe {
                // Pointer comparisons are unordered. Require the whole block to be in scope so an
                // address observation cannot compare two dead stack objects that would otherwise
                // get the same color.
                let block = crate::x86::access::block_of(self.cx, operation);
                if boundary_blocks.contains(&block)
                    || states.get(&self.cx.block(block).arguments()[0]).copied() != Some(LIVE)
                {
                    return (false, false);
                }
                continue;
            }
            let expected = if *event == Event::Start { DEAD } else { LIVE };
            if self.input_mask(operation, &states) != expected {
                return (false, false);
            }
        }
        // An unclosed region on a returning path remains conservative. Closed loops are checked
        // at their state merges and at every repeated boundary.
        let exit_state = self.cx.block(exit).arguments()[0];
        if !matches!(states.get(&exit_state).copied().unwrap_or(DEAD), 0 | DEAD) {
            return (false, false);
        }
        (true, does_not_escape)
    }

    /// `llvm.lifetime.start/end` of a static alloca: a marker in the state chain; other pointers
    /// stay opaque and pass the state on.
    pub(super) fn lifetime_marker(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<(Selected, Option<ValueId>)> {
        let arguments = matchers::call_arguments(self.cx, call);
        let pointer = *arguments
            .last()
            .ok_or("a lifetime marker without a pointer")?;
        if crate::mir::state::optional_input_state(self.cx, call).is_some()
            && self.is_static_alloca(Some(pointer))
        {
            let alloca = matchers::defining_op(self.cx, pointer).expect("an alloca");
            let slot = self.alloca_slot(alloca)?;
            let size = if arguments.len() == 2 {
                matchers::int_constant(self.cx, arguments[0])
                    .and_then(num_traits::ToPrimitive::to_i128)
            } else {
                Some(-1)
            };
            if size == Some(-1) || size == Some(self.slots[slot].size as i128) {
                let opcode = if name.starts_with("llvm.lifetime.start") {
                    LIFETIME_START
                } else {
                    LIFETIME_END
                };
                let block = self.parent(call);
                let state = self.state_input(call);
                let address = Address::constant(self.stack_address(slot, 0));
                let frame = self.frame_setup();
                let built = self.build(
                    MachineBuilder::new(opcode, block)
                        .state(Input::Later(state))
                        .address("address", address)
                        .frame_state(frame),
                )?;
                let result = Selected::Value(built.state().expect("a marker's state"));
                self.map_state(call, result);
                return Ok((result, None));
            }
        }
        Ok((self.builtin_state(call)?, None))
    }

    /// Do not allocate storage for objects referenced only by markers.
    pub(super) fn discard_unused_lifetimes(&mut self) {
        let mut used = crate::hash::HashSet::default();
        let mut markers = Vec::new();
        for block in self.function.blocks(self.cx).to_vec() {
            for operation in self.cx.block(block).operations().to_vec() {
                let Some(opcode) = crate::x86::select::memory_opcode(self.cx, operation) else {
                    continue;
                };
                let marker = opcode == LIFETIME_START || opcode == LIFETIME_END;
                let Some(properties) = self
                    .cx
                    .operation(operation)
                    .properties::<crate::mir::OperationProperties>()
                else {
                    continue;
                };
                for value in &properties.machine {
                    let constant = match value {
                        PropValue::Mem(address) => address.address.as_ref(),
                        PropValue::Address(constant) => Some(constant),
                        _ => None,
                    };
                    if let Some(constant) = constant
                        && let AddressTarget::FrameSlot(name) = &constant.target
                    {
                        if marker {
                            markers.push((operation, name.clone()));
                        } else {
                            used.insert(name.clone());
                        }
                    }
                }
            }
        }
        for (operation, name) in markers {
            if !used.contains(&name) {
                let result = self.cx.operation(operation).results()[0];
                let state = self
                    .cx
                    .operand(self.cx.operation(operation).operands()[0])
                    .value;
                self.cx.replace_uses_with(result, state);
                self.cx.invalidate_operation(operation);
            }
        }
    }
}
