"""An order of the operations of unscheduled MIR that the graph gives.

A block of a function that is not scheduled holds its operations in no
order that means anything: where a pass happened to insert one. A dump in
that order shows uses in front of definitions and moves whenever a pass
inserts elsewhere, and a pass that follows it does something else after
every such move. `definition_order()` derives an order from the graph
instead, definitions in front of their uses:

- Each block is walked from its terminator, depth first: the states an
  operation or an edge reads come first, then the other operands in their
  order, and an operation follows once everything it reads has. The
  effects of a block so follow their state chain, and a computation stands
  right in front of the first operation that reads it.
- An operation that only other blocks read is reached from the first of
  them, in the order of the function's blocks, and stands behind what its
  own block reads.
- What nothing reaches, dead code and records without results, follows in
  the order of the list, and the terminator comes last.

The order depends on the operands, the edges and the order of the blocks,
and on the list only for what nothing reads. It is the order a dump shows
(mir/mifunction.py, `printed_operations()`); parsing a dump puts the lists
into it, and printing that again gives the same text. A pass whose result
follows the order in which it visits operations, as the rewrite runners'
and the scheduler's do, puts the lists into it first
(`sort_into_definition_order()`), so that it does the same before and
after a dump was read back. A use list is no order either: it holds the
order its uses were made in, so a pass that walks one for more than
membership sorts what it finds by position. Nor are the incoming edges of a
block, which `sort_incoming_edges()` puts into the order of their sources.
test/mir/test_mir_roundtrip.py compiles every input once more with the dump
read back after each pass and fails if the assembly differs.
"""

from __future__ import annotations

from collections.abc import Iterator, Sequence

from ir.ir import TERMINATOR, Block, Operation, Value

from .mistate import StateType


def _read_values(operation: Operation) -> Iterator[Value]:
    """What `operation` reads, states first; a terminator also reads what
    its block hands to the edges."""
    values = [operand.value for operand in operation.operands]
    if operation.has_trait(TERMINATOR):
        values.extend(
            operand.value for edge in operation.block.outs for operand in edge.operands
        )
    for value in values:
        if isinstance(value.type, StateType):
            yield value
    for value in values:
        if not isinstance(value.type, StateType):
            yield value


def _walk(
    root: Operation,
    order: dict[Block, list[Operation]],
    seen: set[Operation],
    terminators: set[Operation],
) -> None:
    """Add `root` and what it reads to the lists of their blocks, each
    behind everything it reads. Terminators are held back for the end."""
    if root in seen:
        return
    seen.add(root)
    stack = [(root, _read_values(root))]
    while stack:
        operation, values = stack[-1]
        for value in values:
            owner = value.owner
            if (
                isinstance(owner, Operation)
                and owner not in seen
                and owner.block in order
            ):
                seen.add(owner)
                stack.append((owner, _read_values(owner)))
                break
        else:
            stack.pop()
            if operation not in terminators:
                order[operation.block].append(operation)


def definition_order(blocks: Sequence[Block]) -> dict[Block, list[Operation]]:
    """The operations of each of a function's blocks, every one behind what
    it reads of its block (see the module docstring)."""
    order: dict[Block, list[Operation]] = {block: [] for block in blocks}
    seen: set[Operation] = set()
    terminators = {
        block.operations[-1]
        for block in blocks
        if block.operations and block.operations[-1].has_trait(TERMINATOR)
    }
    for block in blocks:
        if block.operations and block.operations[-1] in terminators:
            _walk(block.operations[-1], order, seen, terminators)
    for block in blocks:
        for operation in block.operations:
            _walk(operation, order, seen, terminators)
    for block in blocks:
        if block.operations and block.operations[-1] in terminators:
            order[block].append(block.operations[-1])
    return order


def sort_into_definition_order(blocks: Sequence[Block]) -> None:
    """Put the operation list of each of a function's blocks into
    definition_order(), and their incoming edges into the order of their
    sources: what reading a dump gives."""
    order = definition_order(blocks)
    for block in blocks:
        block.operations[:] = order[block]
    sort_incoming_edges(blocks)


def sort_incoming_edges(blocks: Sequence[Block]) -> None:
    """Order the incoming edges of each of a function's blocks by their
    sources, in the order of `blocks`, and by their place there.

    `Block.ins` holds the order the edges were made in, which a pass changes
    that splits a block or moves an edge. A pass that visits predecessors and
    whose result follows that order sorts them first. Parsing a dump gives
    this order."""
    for block in blocks:
        block.ins.clear()
    for block in blocks:
        for edge in block.outs:
            edge.dest.ins.append(edge)
