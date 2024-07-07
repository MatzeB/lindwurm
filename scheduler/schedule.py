from __future__ import annotations

from typing import Iterable

from ir.mifunction import SCHEDULED, MIFunction
from ir.mlir import TERMINATOR, Block, Operation


def _rpo_step(
    result: list[Operation], seen: set[int], operation: Operation
) -> None:
    block = operation.block
    for op_result in operation.results:
        for use in op_result.uses:
            owner = use.owner
            owner_id = id(owner)
            if owner_id in seen:
                continue
            if owner.block is not block:
                continue
            seen.add(owner_id)
            _rpo_step(result, seen, owner)
    result.append(operation)


def _rpo(roots: Iterable[Operation]) -> list[Operation]:
    result: list[Operation] = []
    seen: set[int] = set()

    for operation in roots:
        operation_id = id(operation)
        if operation_id in seen:
            continue
        seen.add(operation_id)
        _rpo_step(result, seen, operation)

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
    schedule = _rpo(roots=operations)
    _fix_terminator(schedule)
    block.operations = schedule


def schedule_function(function: MIFunction) -> None:
    for block in function.blocks:
        schedule_block(block)

    function.add_property(SCHEDULED)
