"""Build replacements in generic MIR before legalization and selection.

Emitted operations belong to the anchor's real block. Pure replacements forward
state; replacement calls own ordinary state inputs/results and enter ABI planning.
"""

from __future__ import annotations

from collections.abc import Iterable
from typing import Any

from ir.ir import Operation, OperationName, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic as g
from isel.llvm2mir import GeneratedSource, LLVMSource
from llvm_ir.types import Type
from llvm_ir.values import Value as LLVMValue
from mir.mistate import type_state


def source_origin(operation: Operation) -> LLVMValue:
    source = operation.properties
    while isinstance(source, g.GenericAttributes):
        source = source.source
    if isinstance(source, GeneratedSource):
        return source.origin
    assert isinstance(source, LLVMSource)
    return source.value


def emit_before(
    anchor: Operation,
    name: OperationName,
    typ: Type,
    operands: Iterable[g.SourceValue],
    **attributes: Any,
) -> Operation:
    operation = g.emit(anchor.block, name, typ, operands, **attributes)
    assert isinstance(operation.properties, g.GenericAttributes)
    operation.properties.source = anchor.properties
    g.insert_before(anchor, operation)
    return operation


def replace_pure(operation: Operation, replacement: g.SourceValue) -> None:
    """Replace one data result and bypass any state on the old operation."""
    result = g.result_value(replacement)
    assert isinstance(result, Value)
    for old in operation.results:
        if old.type is type_state:
            replace_uses_with(old, input_state(operation))
        else:
            replace_uses_with(old, result)
    invalidate_operation(operation)


def input_state(operation: Operation) -> Value:
    states = [o.value for o in operation.operands if o.value.type is type_state]
    assert len(states) == 1
    return states[0]


def replace_call(original: Operation, call: Operation) -> None:
    """Attach a real call to the old state position, including unused results."""
    call.add_operand(input_state(original))
    state = call.add_result(type_state)
    for old in original.results:
        replace_uses_with(old, state if old.type is type_state else call.results[0])
    invalidate_operation(original)
