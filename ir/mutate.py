from __future__ import annotations

from typing import Any

from ir.ir import (
    Block,
    Operation,
    OperationName,
    Value,
)

INVALID = OperationName("INVALID")


def replace_uses_with[ValueT: Value | Block](
    object: ValueT, replacement: ValueT
) -> None:
    if object is replacement:
        return
    uses: list[Any] = object.uses
    replacement_uses: list[Any] = replacement.uses
    for use in uses:
        use._value = replacement
        replacement_uses.append(use)
    uses.clear()


def invalidate_operation(operation: Operation) -> None:
    operation.block.operations.remove(operation)
    operation.name = INVALID
    operation._block = None
    operands = operation.operands
    for operand in operands:
        operand.clear()
    operands.clear()
    results = operation.results
    for result in results:
        assert not result.uses
    results.clear()
