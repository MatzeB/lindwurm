//! Lifetime markers of static allocas (Python's `isel/alloca_lifetime.py`, the lifetime branch of
//! `_isel_builtin` and `x86/lifetime.py`'s `discard_unused_lifetimes`).
use super::{Result, Selected, Selector};
use crate::hash::{HashMap, HashSet};
use crate::ir::{OperandId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::{Context, GenericOp, Type};
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::{AddressTarget, PropValue};

#[derive(Clone, Copy, PartialEq, Eq)]
enum Event {
    Start,
    End,
    Access,
    Observe,
}

/// The states right behind a use of a state.
fn next_states(cx: &Context, use_: OperandId) -> Vec<ValueId> {
    match cx.operand(use_).owner {
        OperandOwner::Edge(edge) => {
            vec![cx.block(cx.edge(edge).dest).arguments()[cx.operand(use_).number()]]
        }
        OperandOwner::Operation(operation) => cx
            .operation(operation)
            .results()
            .iter()
            .copied()
            .filter(|&result| cx.value(result).ty == Type::State)
            .collect(),
    }
}

fn input_states(cx: &Context, operation: OperationId) -> Vec<ValueId> {
    cx.operation(operation)
        .operands()
        .iter()
        .filter_map(|&operand| cx.operand(operand).value)
        .filter(|&value| cx.value(value).ty == Type::State)
        .collect()
}

/// The states that some path from `entry_state`, the function's first, passes.
fn reachable_states(cx: &Context, entry_state: ValueId) -> HashSet<ValueId> {
    let mut reached = HashSet::from_iter([entry_state]);
    let mut pending = vec![entry_state];
    while let Some(state) = pending.pop() {
        for &use_ in cx.value(state).uses() {
            for next in next_states(cx, use_) {
                if reached.insert(next) {
                    pending.push(next);
                }
            }
        }
    }
    reached
}

/// Whether a path from a start marker reaches one of the `wanted` states without passing an end
/// marker.
fn is_live_at(
    cx: &Context,
    entry_state: ValueId,
    events: &HashMap<OperationId, Event>,
    wanted: &HashSet<ValueId>,
    reached: &HashSet<ValueId>,
) -> bool {
    let mut seen: HashSet<ValueId> = HashSet::default();
    let mut pending: Vec<ValueId> = events
        .iter()
        .filter(|&(_, &event)| event == Event::Start)
        .flat_map(|(&operation, _)| cx.operation(operation).results())
        .copied()
        .filter(|&result| cx.value(result).ty == Type::State)
        .collect();
    while let Some(state) = pending.pop() {
        if seen.contains(&state) || state == entry_state || !reached.contains(&state) {
            continue;
        }
        if wanted.contains(&state) {
            return true;
        }
        seen.insert(state);
        for &use_ in cx.value(state).uses() {
            if let OperandOwner::Operation(operation) = cx.operand(use_).owner
                && matches!(events.get(&operation), Some(Event::Start | Event::End))
            {
                continue;
            }
            pending.extend(next_states(cx, use_));
        }
    }
    false
}

/// Whether a path from the function's entry or an end marker reaches one of the `wanted` states
/// without passing a start marker.
fn is_dead_at(
    cx: &Context,
    entry_state: ValueId,
    events: &HashMap<OperationId, Event>,
    wanted: &HashSet<ValueId>,
    reached: &HashSet<ValueId>,
) -> bool {
    let mut seen: HashSet<ValueId> = HashSet::default();
    let mut pending: Vec<ValueId> = wanted.iter().copied().collect();
    while let Some(state) = pending.pop() {
        if seen.contains(&state) || !reached.contains(&state) {
            continue;
        }
        if state == entry_state {
            return true;
        }
        seen.insert(state);
        match cx.value(state).owner {
            ValueProducer::Block(block) => {
                let number = cx.value(state).number();
                for &edge in cx.block(block).incoming() {
                    pending.extend(cx.operand(cx.edge(edge).operands()[number]).value);
                }
            }
            ValueProducer::Operation(owner) => match events.get(&owner) {
                Some(Event::End) => return true,
                Some(Event::Start) => {}
                _ => pending.extend(input_states(cx, owner)),
            },
        }
    }
    false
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
        let mut visited = HashSet::default();
        while let Some(value) = pending.pop() {
            if !visited.insert(value) {
                continue;
            }
            for &use_ in self.cx.value(value).uses() {
                let operation = match self.cx.operand(use_).owner {
                    OperandOwner::Edge(edge) => {
                        let dest = self.cx.edge(edge).dest;
                        let number = self.cx.operand(use_).number();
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

    /// The scoped-lifetime proof and, independently, nonescape within it (Python's
    /// `scoped_lifetime`).
    ///
    /// The object is dead at the entry, live behind a start marker and dead behind an end marker.
    /// The proof needs it dead on every path to a start marker and at the exit, and live on every
    /// path to the other events. It only walks the region between the markers: forward from the
    /// starts, which must meet no other start and not the exit, and backward from the events,
    /// which must meet a start before an end marker or the entry.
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
        let cx = &*self.cx;
        let entry = self.source.entry(cx).expect("an entry");
        let entry_state = cx.block(entry).arguments()[0];
        let exit = self.source.exit(cx).expect("an exit");
        // The states that some path from the entry passes, once per function.
        let reached = self
            .source_states
            .get_or_init(|| reachable_states(cx, entry_state));
        // The states at which the object must be dead, and at which it must live.
        let mut dead = HashSet::from_iter([cx.block(exit).arguments()[0]]);
        let mut live: HashSet<ValueId> = HashSet::default();
        let boundary_blocks: HashSet<_> = events
            .iter()
            .filter(|(_, event)| matches!(event, Event::Start | Event::End))
            .map(|(&operation, _)| crate::x86::access::block_of(self.cx, operation))
            .collect();
        for (&operation, event) in &events {
            if *event == Event::Observe {
                // Pointer comparisons are unordered. Require the whole block to be in scope so an
                // address observation cannot compare two dead stack objects that would otherwise
                // get the same color.
                let block = crate::x86::access::block_of(cx, operation);
                let state = cx.block(block).arguments()[0];
                if boundary_blocks.contains(&block) || !reached.contains(&state) {
                    return (false, false);
                }
                live.insert(state);
                continue;
            }
            let states = input_states(cx, operation);
            if !states.iter().any(|state| reached.contains(state)) {
                return (false, false);
            }
            let at = if *event == Event::Start {
                &mut dead
            } else {
                &mut live
            };
            at.extend(states);
        }
        // An unclosed region on a returning path remains conservative. Closed loops are checked
        // at their state merges and at every repeated boundary.
        if is_live_at(cx, entry_state, &events, &dead, reached)
            || is_dead_at(cx, entry_state, &events, &live, reached)
        {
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
        let mut used = HashSet::default();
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
                for value in properties.fields() {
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
