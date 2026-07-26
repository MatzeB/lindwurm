from __future__ import annotations

from collections.abc import Callable, Sequence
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


type OperandsRemapped = Callable[[Operation, Sequence[int | None]], None]
"""Told how an operation's operand list was reshuffled.

`mapping[old_index]` is that operand's new index, or None if it was removed.
Dialects keeping data alongside the operands -- MIR keeps a constraint per
operand -- follow the change through this.
"""


def _ignore_remap(operation: Operation, mapping: Sequence[int | None]) -> None:
    pass


def remove_operands(
    operation: Operation,
    start: int,
    count: int,
    remapped: OperandsRemapped = _ignore_remap,
) -> None:
    """Drop `count` operands starting at `start`, detaching them from their
    values.

    Renumbers the survivors, because `OpOperand.number` is load-bearing:
    `block_argument_op()` finds a successor's arguments through it. Whatever
    else refers to operands by index has to follow via `remapped`.
    """
    operands = operation.operands
    stop = start + count
    mapping: list[int | None] = []
    new_index = 0
    for index in range(len(operands)):
        if start <= index < stop:
            mapping.append(None)
        else:
            mapping.append(new_index)
            new_index += 1

    for operand in operands[start:stop]:
        operand.clear()
    del operands[start:stop]
    for number, operand in enumerate(operands):
        operand.number = number

    remapped(operation, mapping)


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
