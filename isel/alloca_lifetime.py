"""Prove complete lifetime regions before machine selection.

Follow an alloca's pointer through casts and byte offsets. Check explicit
accesses and escapes against whole-object lifetime boundaries over state SSA,
in the region between the boundaries only.
Indirect accesses through escaped pointers are subject to the same LLVM object
lifetime. Escape remains a separate fact for consumers that need it.
"""

from __future__ import annotations

from collections.abc import Callable

from ir.ir import Block, BlockEdgeOperand, Operand, Operation, OpOperand, Value
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import BuiltinCallProperties
from llvm_ir.function import Function
from mir.mifunction import MIFunction
from mir.mistate import optional_input_state, type_state

from . import generic_ops as ops
from . import matchers as g

_DEAD = 1
_LIVE = 2
_START = "start"
_END = "end"
_ACCESS = "access"
_OBSERVE = "observe"


def _noncapturing(call: Operation, index: int) -> bool:
    groups = g.call_properties(call).argument_attributes
    attributes = list(groups[index]) if index < len(groups) else []
    target = g.payload(call.operands[0].value) if call.name is ops.I_Call else None
    if isinstance(target, Function) and index < len(target.arguments):
        attributes.extend(target.arguments[index].attributes)
    elif call.name is ops.I_BuiltinCall:
        declared = g.call_properties(call).callee_argument_attributes or ()
        if index < len(declared):
            attributes.extend(declared[index])
    return any(
        not attribute.is_string
        and (
            attribute.name == "nocapture"
            or (attribute.name == "captures" and attribute.argument == "none")
        )
        for attribute in attributes
    )


def _events(pointer: Value, size: int) -> tuple[dict[Operation, str], bool] | None:
    events: dict[Operation, str] = {}
    does_not_escape = True
    pending = [pointer]
    visited: set[Value] = set()
    while pending:
        value = pending.pop()
        if value in visited:
            continue
        visited.add(value)
        for use in value.uses:
            if isinstance(use, BlockEdgeOperand):
                pending.append(use.owner.dest.arguments[use.number])
                continue
            if not isinstance(use, OpOperand):
                return None
            operation = use.owner
            name = operation.name
            if (name in (I_PtrAdd, ops.I_BitCast) and use.number == 0) or (
                name is ops.I_Select and use.number in (1, 2)
            ):
                result = g.result_value(operation)
                if g.pointer_address_space(result) is None:
                    return None
                pending.append(result)
                continue
            if name is ops.I_ICmp:
                events[operation] = _OBSERVE
                does_not_escape = False
                continue
            if optional_input_state(operation) is None:
                return None
            if (name is ops.I_Load and use.number == 0) or (
                name is ops.I_Store and use.number == 1
            ):
                events[operation] = _ACCESS
                continue
            if name is ops.I_BuiltinCall and (
                target_name := operation.props(BuiltinCallProperties).callee_name
            ).startswith(("llvm.lifetime.start", "llvm.lifetime.end")):
                arguments = g.call_arguments(operation)
                if (
                    value is not pointer
                    or len(arguments) not in (1, 2)
                    or arguments[-1] is not pointer
                    or g.call_properties(operation).bundles
                    or (
                        len(arguments) == 2
                        and g.int_constant(arguments[0]) not in (-1, size)
                    )
                ):
                    return None
                events[operation] = (
                    _START if target_name.startswith("llvm.lifetime.start") else _END
                )
            elif name is ops.I_Store and use.number == 0:
                events[operation] = _ACCESS
                does_not_escape = False
            elif name in ops.NONTERMINATING_CALLS or name is ops.I_Invoke:
                index = use.number - (1 if name in (ops.I_Call, ops.I_Invoke) else 0)
                call = g.call_properties(operation)
                if call.bundles or not 0 <= index < call.num_arguments:
                    return None
                noncapturing = name is not ops.I_Invoke and _noncapturing(
                    operation, index
                )
                if name is ops.I_InlineAsmCall and not noncapturing:
                    return None
                events[operation] = _ACCESS
                does_not_escape &= noncapturing
            else:
                return None
    return events, does_not_escape


def reachable_states(function: MIFunction) -> set[Value]:
    """The states that some path from the function's entry passes."""
    entry_state = function.entry().arguments[0]
    reached = {entry_state}
    pending = [entry_state]
    while pending:
        for use in pending.pop().uses:
            for state in _next_states(use):
                if state not in reached:
                    reached.add(state)
                    pending.append(state)
    return reached


def _next_states(use: Operand) -> list[Value]:
    """The states right behind a use of a state."""
    if isinstance(use, BlockEdgeOperand):
        return [use.owner.dest.arguments[use.number]]
    if isinstance(use, OpOperand):
        return [result for result in use.owner.results if result.type is type_state]
    return []


def scoped_lifetime(
    function: MIFunction,
    pointer: Value,
    size: int,
    reached: Callable[[], set[Value]],
) -> tuple[bool, bool]:
    """Return the scoped-lifetime proof and, independently, nonescape within it.
    `reached` gives the `reachable_states()` of the function.

    The object is dead at the entry, live behind a start marker and dead
    behind an end marker. The proof needs it dead on every path to a start
    marker and at the exit, and live on every path to the other events. It
    only walks the region between the markers: forward from the starts, which
    must meet no other start and not the exit, and backward from the events,
    which must meet a start before an end marker or the entry.
    """
    # Whole-object markers must name the alloca itself. Avoid traversing all
    # aliases of locals that have no start marker.
    if not any(
        isinstance(use, OpOperand)
        and use.owner.name is ops.I_BuiltinCall
        and use.owner.props(BuiltinCallProperties).callee_name.startswith(
            "llvm.lifetime.start"
        )
        for use in pointer.uses
    ):
        return False, False
    pointer_events = _events(pointer, size)
    if pointer_events is None:
        return False, False
    events, does_not_escape = pointer_events
    if not {_START, _END, _ACCESS} <= set(events.values()):
        return False, False
    boundary_blocks = {
        operation.block
        for operation, event in events.items()
        if event in (_START, _END)
    }
    entry_state = function.entry().arguments[0]
    # The states at which the object must be dead, and at which it must live.
    dead = {function.exit().arguments[0]}
    live: set[Value] = set()
    function_states = reached()
    for operation, event in events.items():
        if event == _OBSERVE:
            # Pointer comparisons are unordered. Require the whole block to
            # be in scope so an address observation cannot compare two dead
            # stack objects that would otherwise get the same color.
            block = operation.block
            if block in boundary_blocks or block.arguments[0] not in function_states:
                return False, False
            live.add(block.arguments[0])
            continue
        states = _input_states(operation)
        if not any(state in function_states for state in states):
            return False, False
        (dead if event == _START else live).update(states)
    # An unclosed region on a returning path remains conservative. Closed
    # loops are checked at their state merges and at every repeated boundary.
    if _is_live_at(entry_state, events, dead, function_states):
        return False, False
    if _is_dead_at(entry_state, events, live, function_states):
        return False, False
    return True, does_not_escape


def _is_live_at(
    entry_state: Value,
    events: dict[Operation, str],
    wanted: set[Value],
    reached: set[Value],
) -> bool:
    """Whether a path from a start marker reaches one of the `wanted` states
    without passing an end marker."""
    seen: set[Value] = set()
    pending = [
        result
        for operation, event in events.items()
        if event == _START
        for result in operation.results
        if result.type is type_state
    ]
    while pending:
        state = pending.pop()
        if state in seen or state is entry_state or state not in reached:
            continue
        if state in wanted:
            return True
        seen.add(state)
        for use in state.uses:
            if isinstance(use, OpOperand) and events.get(use.owner) in (_START, _END):
                continue
            pending.extend(_next_states(use))
    return False


def _is_dead_at(
    entry_state: Value,
    events: dict[Operation, str],
    wanted: set[Value],
    reached: set[Value],
) -> bool:
    """Whether a path from the function's entry or an end marker reaches one of
    the `wanted` states without passing a start marker."""
    seen: set[Value] = set()
    pending = list(wanted)
    while pending:
        state = pending.pop()
        if state in seen or state not in reached:
            continue
        if state is entry_state:
            return True
        seen.add(state)
        owner = state.owner
        if isinstance(owner, Block):
            pending.extend(edge.operands[state.number].value for edge in owner.ins)
            continue
        assert isinstance(owner, Operation)
        event = events.get(owner)
        if event == _END:
            return True
        if event != _START:
            pending.extend(_input_states(owner))
    return False


def _input_states(operation: Operation) -> list[Value]:
    return [
        operand.value
        for operand in operation.operands
        if operand.value.type is type_state
    ]
