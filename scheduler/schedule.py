from __future__ import annotations

from collections.abc import Iterable

from graph.postorder import postorder
from ir.ir import TERMINATOR, Block, Operation
from mir.mifunction import SCHEDULED, MIFunction


def users_in_same_block(operation: Operation) -> list[Operation]:
    result: list[Operation] = []
    block = operation.block
    for op_result in operation.results:
        for use in op_result.uses:
            owner = use.owner
            if owner.block is not block:
                continue
            result.append(owner)
    return result


def block_rpo(roots: Iterable[Operation]) -> list[Operation]:
    result = postorder(roots, users_in_same_block)
    result.reverse()
    return result


def _fix_terminator(operations: list[Operation]) -> None:
    assert operations
    if operations[-1].has_trait(TERMINATOR):
        return
    # Search for terminator at wrong position and swap
    for index in range(len(operations)):
        operation = operations[index]
        if operation.has_trait(TERMINATOR):
            operations[index] = operations[-1]
            operations[-1] = operation
            break


def schedule_block(block: Block) -> None:
    operations = block.operations
    if not operations:
        return
    schedule = block_rpo(roots=operations)
    _fix_terminator(schedule)
    block.operations = schedule


def schedule_function(function: MIFunction) -> None:
    for block in function.blocks:
        schedule_block(block)

    function.add_property(SCHEDULED)
