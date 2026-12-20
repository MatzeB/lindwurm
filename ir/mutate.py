from __future__ import annotations

from collections.abc import Callable, Iterable, Sequence

from ir.ir import (
    INVALID,
    INVALID_BLOCK,
    INVALID_VALUE,
    Block,
    BlockEdge,
    Operand,
    Operation,
    Region,
    Value,
)


def replace_uses_with(value: Value, replacement: Value) -> None:
    """Redirect every use of `value` to `replacement`.

    Moves the use list in bulk instead of calling `Operand.set()` per use.
    That would be quadratic: every `set()` removes the operand from `value`'s
    use list by searching for it.
    """
    if value is replacement:
        return
    replacement_uses = replacement.uses
    value_uses = value.uses
    for use in value_uses:
        use.value = replacement
    if replacement is not INVALID_VALUE:
        replacement_uses.extend(value_uses)
    value_uses.clear()


type OperandsRemapped = Callable[[Operation, Sequence[int | None]], None]
"""Told how an operation's operand list was reshuffled.

`mapping[old_index]` is that operand's new index, or `None` if it was removed.
Dialects keeping data alongside the operands -- MIR keeps a constraint per
operand -- follow the change through this.
"""


def _ignore_remap(_owner: Operation, _mapping: Sequence[int | None]) -> None:
    pass


def _remove_operands(
    owner: Operation | BlockEdge, start: int, count: int
) -> list[int | None]:
    """Drop `count` operands starting at `start`, detaching them from their
    values.

    Renumbers the survivors and returns the mapping from old to new indices.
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
    return mapping


def remove_operands(
    owner: Operation, start: int, count: int, remapped: OperandsRemapped = _ignore_remap
) -> None:
    """Drop `count` operands of `owner` starting at `start`.

    Whatever else refers to operands by index has to follow via `remapped`.
    """
    remapped(owner, _remove_operands(owner, start, count))


def remove_block_argument(argument: Value) -> Value:
    """Drop `argument` from its block together with the operand feeding it in
    every predecessor.

    Renumbers the remaining arguments, because `Value.number` is the
    position an incoming edge operand is found at, so both ends have to move
    together.

    Uses of `argument` are left pointing at it, detached: only the caller
    knows where the value went, and it may not know yet -- an allocator taking
    `argument` out of a register rewrites each use as it reaches it. Whoever
    calls this owes those uses a new value.

    The removed argument retains its owner and last index, but is no longer
    in `owner.arguments`; that index may now name another argument.
    """
    block = argument.owner
    assert isinstance(block, Block)
    index = argument.number
    assert 0 <= index < len(block.arguments)
    assert block.arguments[index] is argument

    for edge in block.ins:
        _remove_operands(edge, index, 1)

    del block.arguments[index]
    for position, remaining in enumerate(block.arguments):
        remaining.number = position

    return argument


def replace_block_arguments(steps: Sequence[tuple[Value, Value]]) -> None:
    """Replace each block argument of `steps` by its value and remove it,
    in order.

    The result, use lists and their order included, is that of
    `replace_uses_with(argument, value)` and `remove_block_argument(argument)`
    for each step in turn, in time linear in the uses and edge operands
    involved. Done one by one, a chain of arguments, each replaced by the
    next, moves the uses gathered so far again at every step, and each edge
    operand removed is searched for in its value's use list.

    A step's value is a value of that time: it may be an argument replaced
    in a later step, but not one replaced before. For example, with
    `steps = [(a, b), (b, c)]`, the uses of `a` and `b` end up after those of
    `c`, those of `b` first, and the operands feeding `a` and `b` are gone.
    """
    # Every value receiving uses keeps its own list while the steps run; at
    # the end each one left takes them over, its own first, then those of
    # the arguments replaced by it, in the order of their steps, each
    # followed by those it took over in turn.
    moved: dict[Value, list[Value]] = {}
    removed: list[Operand] = []
    for argument, value in steps:
        assert value is not INVALID_VALUE and value is not argument
        moved.setdefault(value, []).append(argument)
        block = argument.owner
        assert isinstance(block, Block)
        index = argument.number
        assert block.arguments[index] is argument
        for edge in block.ins:
            operands = edge.operands
            removed.append(operands.pop(index))
            for number in range(index, len(operands)):
                operands[number].number = number
        del block.arguments[index]
        for position, remaining in enumerate(block.arguments):
            remaining.number = position
    final: dict[Value, Value] = {}
    for argument, value in reversed(steps):
        final[argument] = final.get(value, value)
    gone = set(removed)
    touched = dict.fromkeys(value for value in moved if value not in final)
    touched.update(dict.fromkeys(final.get(o.value, o.value) for o in removed))
    touched.pop(INVALID_VALUE, None)
    for value in touched:
        uses = [use for use in _gathered_uses(value, moved) if use not in gone]
        for use in uses:
            use.value = value
        value.uses = uses
    for argument in final:
        argument.uses.clear()
    for operand in removed:
        operand.value = INVALID_VALUE


def _gathered_uses(value: Value, moved: dict[Value, list[Value]]) -> list[Operand]:
    """The uses of `value`, then those of the values `moved` into it, each
    followed by those moved into it in turn (replace_block_arguments())."""
    result: list[Operand] = []
    pending = [value]
    while pending:
        current = pending.pop()
        result.extend(current.uses)
        pending.extend(reversed(moved.get(current, ())))
    return result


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
    operation.block = INVALID_BLOCK
    operands = operation.operands
    for operand in operands:
        operand.clear()
    operands.clear()
    results = operation.results
    for result in results:
        assert not result.uses
    results.clear()


def split_edge(region: Region, edge: BlockEdge) -> Block:
    """Insert an argument-free block on an edge.

    Return the new block. The caller must add its terminator.

    Move the original edge to the new block, preserving its operands and its
    incoming position at the target. A new edge replaces it in the source's
    outgoing slot. The source dominates the new block, so the operands need
    no intermediate block arguments.

    Branches that identify successors by outgoing position keep selecting the
    same arm. Callers storing direct edge references must retarget those to
    the replacement edge in that slot.
    """
    source = edge.source
    block = _split_edge(region, edge)
    # Keep the trailing pseudo exit block last.
    region.blocks.insert(region.blocks.index(source) + 1, block)
    return block


def split_edges(region: Region, edges: Iterable[BlockEdge]) -> list[Block]:
    """Split existing edges in order, placing their blocks in one pass.

    Each source's new blocks appear immediately after it, in reverse split
    order just as with successive calls to split_edge().
    """
    inserted: dict[Block, list[Block]] = {}
    result: list[Block] = []
    for edge in edges:
        source = edge.source
        block = _split_edge(region, edge)
        inserted.setdefault(source, []).append(block)
        result.append(block)
    if inserted:
        ordered = []
        for block in region.blocks:
            ordered.append(block)
            if split := inserted.get(block):
                ordered.extend(reversed(split))
        region.blocks[:] = ordered
    return result


def _split_edge(region: Region, edge: BlockEdge) -> Block:
    source = edge.source
    target = edge.dest
    assert source.parent is region and target.parent is region
    assert edge in source.outs and edge in target.ins
    outgoing_index = source.outs.index(edge)

    new_block = Block(parent=region)
    set_edge_source(edge, new_block)
    source.insert_successor(outgoing_index, new_block)
    return new_block
