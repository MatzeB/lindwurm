"""Every block is reachable: the invariant and its repair.

From `llvm2mir()` on, every block of a function but its exit is reachable
from the entry along `Block.outs`. The transfer removes the blocks LLVM IR
may have that nothing reaches (`remove_unreachable_blocks()`), and a pass
that cuts an edge removes what it orphans, with the same helper. The light
verifier checks the invariant after every pass (`unreachable_blocks()`),
doc/mir_verify.md. Landing pads are reached by their invoke's second edge,
setjmp receivers by their abnormal edges, the trap behind an infinite
loop's never-taken exit by that exit, and a block whose address is taken
by its `indirectbr`; a label no block carries any more is defined by the
emitter at the end of the function (mir/block_address.py).
"""

from __future__ import annotations

from ir.ir import Block
from ir.mutate import invalidate_operation, remove_edge

from .mifunction import MIFunction


def reachable_blocks(function: MIFunction) -> set[Block]:
    """The blocks reachable from the entry, the entry included."""
    entry = function.entry()
    reachable = {entry}
    pending = [entry]
    while pending:
        for edge in pending.pop().outs:
            dest = edge.dest
            if dest not in reachable:
                reachable.add(dest)
                pending.append(dest)
    return reachable


def unreachable_blocks(function: MIFunction) -> list[Block]:
    """The blocks but the exit that the entry does not reach, in function
    order."""
    reachable = reachable_blocks(function)
    exit_block = function.exit()
    return [
        block
        for block in function.blocks
        if block not in reachable and block is not exit_block
    ]


def remove_unreachable_blocks(function: MIFunction) -> bool:
    """Remove the blocks `unreachable_blocks()` finds (`remove_blocks()`).
    Their values have no uses outside them: a reachable block can only read
    one through an edge from them, which goes too. Return whether any
    went."""
    dead = unreachable_blocks(function)
    remove_blocks(function, dead)
    return bool(dead)


def remove_blocks(function: MIFunction, blocks: list[Block]) -> None:
    """Remove `blocks`, with the edges from them and the names of their
    values. Nothing outside them may branch to them or read their values;
    among themselves they may, in cycles too. A label of one of them stays
    defined (mir/block_address.py)."""
    if not blocks:
        return
    # Detach all uses among them before dropping their definitions.
    for block in blocks:
        for edge in tuple(block.outs):
            remove_edge(edge)
        for operation in block.operations:
            for operand in operation.operands:
                operand.clear()
    for block in blocks:
        assert not block.ins
        for operation in tuple(block.operations):
            for result in operation.results:
                function.value_names.pop(result, None)
            invalidate_operation(operation)
        for argument in block.arguments:
            assert not argument.uses
            function.value_names.pop(argument, None)
        block.arguments.clear()
        block.parent = None
    if len(blocks) == 1:
        function.blocks.remove(blocks[0])
        return
    removed = set(blocks)
    function.blocks[:] = [block for block in function.blocks if block not in removed]
