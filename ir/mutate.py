from __future__ import annotations

from typing import Any

from ir.ir import IRObjectWithUseList, Operation, OperationName

INVALID = OperationName("INVALID")


def replace_uses_with[ValueT: IRObjectWithUseList[Any, Any]](
    object: ValueT, replacement: ValueT
) -> None:
    if object is replacement:
        return
    for use in object.uses:
        use._value = replacement
        replacement.uses.append(use)
    object.uses.clear()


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
