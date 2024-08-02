from __future__ import annotations

from dataclasses import dataclass

from ir.mifunction import get_value_name
from ir.mlir import Block, Operation, OperationName, Region, replace_uses_with
from scheduler.schedule import block_rpo

DEBUG = False


@dataclass(slots=True, frozen=True)
class CSEOperationWrapper:
    operation: Operation

    def __hash__(self) -> int:
        operation = self.operation
        # We don't bother including parent here assuming all nodes
        # come from the same block (or are block-less).
        vals = [hash(operand.value) for operand in operation.operands]
        vals.append(hash(operation.name))
        vals.append(hash(operation.properties))
        return hash(tuple(vals))

    def __eq__(self, other: object) -> bool:
        if not isinstance(other, CSEOperationWrapper):
            return False
        operation = self.operation
        other_operation = other.operation
        if operation.name is not other_operation.name:
            return False
        operands = operation.operands
        num_operands = len(operands)
        other_operands = other_operation.operands
        if num_operands != len(other_operands):
            return False
        for i in range(num_operands):
            if operands[i].value is not other_operands[i].value:
                return False
        if operation.properties != other_operation.properties:
            return False
        # TODO: check result constraints?
        return True


INVALID = OperationName("INVALID")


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
    operation.properties = None


def _replace_operation_with(
    operation: Operation, replacement: Operation
) -> None:
    for operation_result, replacement_result in zip(
        operation.results, replacement.results
    ):
        if DEBUG:
            print(
                f"CSE {get_value_name(operation_result)} := "
                f"{get_value_name(replacement_result)}"
            )
        replace_uses_with(operation_result, replacement_result)
    # operation is invalid and must not be used. Clear for safety though
    # callers must not rely on a specific cleared state.
    operation.block.operations.remove(operation)
    invalidate_operation(operation)


def cse_block(block: Block) -> None:
    operations = block_rpo(block.operations)

    hashset: dict[CSEOperationWrapper, CSEOperationWrapper] = {}
    for operation in operations:
        wrapper = CSEOperationWrapper(operation)

        previous = hashset.get(wrapper)
        if previous is None:
            hashset[wrapper] = wrapper
        else:
            _replace_operation_with(operation, previous.operation)


def cse_region(region: Region) -> None:
    for block in region.blocks:
        cse_block(block)
