"""Prove complete lifetime regions before machine selection.

Follow an alloca's pointer through casts and byte offsets. Check explicit
accesses and escapes against whole-object lifetime boundaries over state SSA.
Indirect accesses through escaped pointers are subject to the same LLVM object
lifetime. Escape remains a separate fact for consumers that need it.
"""

from __future__ import annotations

from collections import deque

from ir.ir import BlockEdgeOperand, Operation, OpOperand, Value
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


def _input_mask(operation: Operation, states: dict[Value, int]) -> int:
    result = 0
    for operand in operation.operands:
        if operand.value.type is type_state:
            result |= states.get(operand.value, 0)
    return result


def scoped_lifetime(
    function: MIFunction, pointer: Value, size: int
) -> tuple[bool, bool]:
    """Return the scoped-lifetime proof and, independently, nonescape within it."""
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
    states = _flow_lifetimes(function, events)
    boundary_blocks = {
        operation.block
        for operation, event in events.items()
        if event in (_START, _END)
    }
    for operation, event in events.items():
        if event == _OBSERVE:
            # Pointer comparisons are unordered. Require the whole block to
            # be in scope so an address observation cannot compare two dead
            # stack objects that would otherwise get the same color.
            block = operation.block
            if block in boundary_blocks or states.get(block.arguments[0]) != _LIVE:
                return False, False
            continue
        expected = _DEAD if event == _START else _LIVE
        if _input_mask(operation, states) != expected:
            return False, False
    # An unclosed region on a returning path remains conservative. Closed
    # loops are checked at their state merges and at every repeated boundary.
    if states.get(function.exit().arguments[0], _DEAD) not in (0, _DEAD):
        return False, False
    return True, does_not_escape


def _flow_lifetimes(
    function: MIFunction, events: dict[Operation, str]
) -> dict[Value, int]:
    entry_state = function.entry().arguments[0]
    states = {entry_state: _DEAD}
    pending = deque([entry_state])
    # State masks grow by union. A boundary's transfer distributes over the
    # union, so each use propagates its incoming mask without rescanning other
    # operands. Only the fixed point matters, independent of use-list order.
    while pending:
        state = pending.popleft()
        mask = states[state]
        for use in state.uses:
            if isinstance(use, BlockEdgeOperand):
                argument = use.owner.dest.arguments[use.number]
                if argument is entry_state:
                    continue
                merged = states.get(argument, 0) | mask
                if merged != states.get(argument, 0):
                    states[argument] = merged
                    pending.append(argument)
            elif isinstance(use, OpOperand):
                operation = use.owner
                event = events.get(operation)
                outgoing = (
                    _LIVE if event == _START else _DEAD if event == _END else mask
                )
                for result in operation.results:
                    if result.type is not type_state:
                        continue
                    merged = states.get(result, 0) | outgoing
                    if merged != states.get(result, 0):
                        states[result] = merged
                        pending.append(result)
    return states
