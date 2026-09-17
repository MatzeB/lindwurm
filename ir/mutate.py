from __future__ import annotations

from collections.abc import Callable, Sequence

from ir.ir import (
    Block,
    BlockArgument,
    BlockEdge,
    Operation,
    OperationName,
    Value,
)

INVALID = OperationName("INVALID")


def replace_uses_with(value: Value, replacement: Value) -> None:
    """Redirect every use of `value` to `replacement`.

    Moves the use list in bulk instead of calling `IROperand.set()` per use.
    That would be quadratic: every `set()` removes the operand from `value`'s
    use list by searching for it.
    """
    if value is replacement:
        return
    replacement_uses = replacement.uses
    value_uses = value.uses
    for use in value_uses:
        use._value = replacement
        replacement_uses.append(use)
    value_uses.clear()


type OperandsRemapped = Callable[[Operation, Sequence[int | None]], None]
"""Told how an operation's operand list was reshuffled.

`mapping[old_index]` is that operand's new index, or `None` if it was removed.
Dialects keeping data alongside the operands -- MIR keeps a constraint per
operand -- follow the change through this.
"""

type BlockEdgeOperandsRemapped = Callable[[BlockEdge, Sequence[int | None]], None]


def _ignore_remap(
    _owner: Operation | BlockEdge, _mapping: Sequence[int | None]
) -> None:
    pass


def _remove_operands[OwnerT: Operation | BlockEdge](
    owner: OwnerT,
    start: int,
    count: int,
    remapped: Callable[[OwnerT, Sequence[int | None]], None] = _ignore_remap,
) -> None:
    """Drop `count` operands starting at `start`, detaching them from their
    values.

    Renumbers the survivors. Whatever else refers to operands by index has to
    follow via `remapped`.
    """
    operands = owner.operands
    assert 0 <= start <= len(operands)
    assert 0 <= count <= len(operands) - start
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

    remapped(owner, mapping)


def remove_operands(
    owner: Operation, start: int, count: int, remapped: OperandsRemapped = _ignore_remap
) -> None:
    _remove_operands(owner, start, count, remapped)


def remove_block_argument(
    block: Block,
    argument: BlockArgument,
    remapped: BlockEdgeOperandsRemapped = _ignore_remap,
) -> BlockArgument:
    """Drop `argument` from `block` together with the operand feeding it in
    every predecessor.

    Renumbers the remaining arguments, because `BlockArgument.index` is the
    position an incoming edge operand is found at, so both ends have to move
    together.

    Uses of `argument` are left pointing at it, detached: only the caller
    knows where the value went, and it may not know yet -- an allocator taking
    `argument` out of a register rewrites each use as it reaches it. Whoever
    calls this owes those uses a new value.
    """
    index = argument.index
    assert argument._owner is block and block.arguments[index] is argument

    for edge in block.ins:
        _remove_operands(edge, index, 1, remapped)

    del block.arguments[index]
    for position, remaining in enumerate(block.arguments):
        remaining.index = position

    argument._owner = None
    return argument


def set_edge_source(edge: BlockEdge, source: Block) -> None:
    """Change `edge`'s source to `source`, leaving its destination unchanged."""
    if edge.source is source:
        return
    edge.source.outs.remove(edge)
    edge.source = source
    source.outs.append(edge)


def set_edge_destination(
    edge: BlockEdge, dest: Block, values: Sequence[Value] | None = None
) -> None:
    """Change `edge`'s destination to `dest`, leaving its source unchanged.

    Replace operands with `values`, or keep them as-is if `values is None`.
    """
    if edge.dest is not dest:
        edge.dest.ins.remove(edge)
        edge.dest = dest
        dest.ins.append(edge)
    if values is not None:
        _remove_operands(edge, 0, len(edge.operands))
        for value in values:
            edge.add_operand(value)


def remove_edge(edge: BlockEdge) -> None:
    """Unlink `edge` from both endpoints and detach all its value uses."""
    edge.source.outs.remove(edge)
    edge.dest.ins.remove(edge)
    _remove_operands(edge, 0, len(edge.operands))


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
