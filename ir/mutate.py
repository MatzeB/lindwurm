from __future__ import annotations

from typing import Any

from ir.ir import (
    Block,
    Operation,
    OperationName,
    Value,
)

INVALID = OperationName("INVALID")


def _move_uses(uses: Any, target_uses: Any, target: Any) -> None:
    """Repoint a whole use list at `target`.

    Untyped because the operand type is correlated with the value type in a way
    the checker cannot follow: a Value is used by OpOperands, a Block by
    BlockOperands.
    """
    for use in uses:
        use._value = target
        target_uses.append(use)
    uses.clear()


def replace_uses_with[ValueT: Value | Block](
    object: ValueT, replacement: ValueT
) -> None:
    """Redirect every use of `object` to `replacement`.

    Moves the use list in bulk instead of calling `IROperand.set()` per use.
    That would be quadratic: every set() removes the operand from `object`'s
    use list by searching for it.
    """
    if object is replacement:
        return
    _move_uses(object.uses, replacement.uses, replacement)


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
