"""Prove complete, nonescaping lifetime regions before machine selection.

Follow an alloca's pointer through casts and byte offsets. Only memory address
uses and explicitly noncapturing call arguments are accepted. Every access
must consume state inside balanced whole-object lifetime boundaries on every
path. Solve over state SSA, not the order of unscheduled MIR operations.
Selection may then preserve this proof while keeping the boundary state chain.
"""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from llvm_ir.function import Function
from mir.mifunction import MIFunction
from mir.mistate import type_state

from . import generic_ops as ops
from . import matchers as g
from .mir_state import input_state

_DEAD = 1
_LIVE = 2
_START = "start"
_END = "end"
_ACCESS = "access"


def _noncapturing(call: Operation, index: int) -> bool:
    if (
        not 0 <= index < g.call_properties(call).num_arguments
        or g.call_properties(call).bundles
    ):
        return False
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


def _events(pointer: Value, size: int) -> dict[Operation, str] | None:
    events: dict[Operation, str] = {}
    pending = [pointer]
    visited: set[Value] = set()
    while pending:
        value = pending.pop()
        if value in visited:
            continue
        visited.add(value)
        for use in value.uses:
            if not isinstance(use, OpOperand):
                return None
            operation = use.owner
            name = operation.name
            if name in (ops.I_PtrAdd, ops.I_BitCast) and use.number == 0:
                result = g.result_value(operation)
                if g.pointer_address_space(result) is None:
                    return None
                pending.append(result)
                continue
            if input_state(operation) is None:
                return None
            if (name is ops.I_Load and use.number == 0) or (
                name is ops.I_Store and use.number == 1
            ):
                events[operation] = _ACCESS
                continue
            if name not in ops.NONTERMINATING_CALLS:
                return None
            target_name = (
                operation.properties.callee_name
                if isinstance(operation.properties, ops.BuiltinCallProperties)
                else ""
            )
            if target_name.startswith(("llvm.lifetime.start", "llvm.lifetime.end")):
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
            elif _noncapturing(
                operation, use.number - (1 if name is ops.I_Call else 0)
            ):
                events[operation] = _ACCESS
            else:
                return None
    return events


def _input_mask(operation: Operation, states: dict[Value, int]) -> int:
    result = 0
    for operand in operation.operands:
        if operand.value.type is type_state:
            result |= states.get(operand.value, 0)
    return result


def has_scoped_lifetime(function: MIFunction, pointer: Value, size: int) -> bool:
    """All pointer uses are noncapturing accesses within whole-object regions."""
    events = _events(pointer, size)
    if events is None or not {_START, _END, _ACCESS} <= set(events.values()):
        return False
    states: dict[Value, int] = {function.entry().arguments[0]: _DEAD}
    changed = True
    while changed:
        changed = False
        for block in function.blocks:
            if block is not function.entry():
                for argument in block.arguments:
                    if argument.type is not type_state:
                        continue
                    mask = 0
                    for edge in block.ins:
                        mask |= states.get(edge.operands[argument.number].value, 0)
                    if mask != states.get(argument, 0):
                        states[argument] = mask
                        changed = True
            for operation in block.operations:
                mask = _input_mask(operation, states)
                event = events.get(operation)
                if mask and event in (_START, _END):
                    mask = _LIVE if event == _START else _DEAD
                for result in operation.results:
                    if result.type is type_state and mask != states.get(result, 0):
                        states[result] = mask
                        changed = True
    for operation, event in events.items():
        expected = _DEAD if event == _START else _LIVE
        if _input_mask(operation, states) != expected:
            return False
    # An unclosed region on a returning path remains conservative. Closed
    # loops are checked at their state merges and at every repeated boundary.
    return states.get(function.exit().arguments[0], _DEAD) in (0, _DEAD)
