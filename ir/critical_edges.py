from __future__ import annotations

from collections.abc import Callable

from ir.ir import Block, BlockOperand, Operation, Region, predecessor_blocks

from .mutate import OperandsRemapped, _ignore_remap, remove_operands

type MakeJump = Callable[[Block, Block], Operation]
"""Terminate the first block with an unconditional jump to the second."""

type CopyOperand = Callable[[Operation, int, Operation], None]
"""Append a copy of `source.operands[index]` to another operation."""


def _copy_operand(source: Operation, index: int, target: Operation) -> None:
    value = source.operands[index].value
    assert not isinstance(value, Block)
    target.add_operand(value)


def successor_operands(terminator: Operation) -> list[BlockOperand]:
    return [
        operand for operand in terminator.operands if isinstance(operand, BlockOperand)
    ]


def argument_operand_range(block_operand: BlockOperand) -> range:
    """Indices of the operands feeding the target block's arguments.

    A terminator's operand list interleaves each successor's `BlockOperand`
    with one operand per argument of that successor.
    """
    terminator = block_operand.owner
    target = block_operand.value
    assert isinstance(target, Block)
    start = terminator.operands.index(block_operand) + 1
    return range(start, start + len(target.arguments))


def is_critical_edge(block_operand: BlockOperand) -> bool:
    """Whether the edge has both several sources and several destinations.

    Only then do the copies belonging to different edges have to share a block.
    """
    if len(successor_operands(block_operand.owner)) < 2:
        return False
    target = block_operand.value
    assert isinstance(target, Block)
    return len(predecessor_blocks(target)) >= 2


def critical_edges(region: Region) -> list[BlockOperand]:
    result: list[BlockOperand] = []
    for block in region.blocks:
        if not block.operations:
            continue
        for operand in successor_operands(block.terminator()):
            if is_critical_edge(operand):
                result.append(operand)
    return result


def split_edge(
    region: Region,
    block_operand: BlockOperand,
    make_jump: MakeJump,
    copy_operand: CopyOperand = _copy_operand,
    remapped: OperandsRemapped = _ignore_remap,
) -> Block:
    """Insert a block between a terminator's block operand and its target.

    The new block takes no arguments of its own: it is dominated by the source
    block, so the outgoing values move over to its jump and are simply named
    there. Anything that wants to materialize those values per edge -- copies
    to satisfy the target's register constraints, for instance -- then has a
    place to put them that the other edges do not share.

    `copy_operand` and `remapped` exist because an operand may carry more than
    its value; MIR keeps a constraint alongside each one.
    """
    terminator = block_operand.owner
    source = terminator.block
    target = block_operand.value
    assert isinstance(target, Block)

    operand_range = argument_operand_range(block_operand)

    new_block = Block(parent=region)
    blocks = region.blocks
    # Right behind the source block, so a trailing pseudo exit block stays last
    # and the new block has a chance of being laid out as a fall-through.
    blocks.insert(blocks.index(source) + 1, new_block)

    make_jump(new_block, target)
    jump = new_block.terminator()
    for index in operand_range:
        copy_operand(terminator, index, jump)

    remove_operands(terminator, operand_range.start, len(operand_range), remapped)
    block_operand.set(new_block)
    return new_block
