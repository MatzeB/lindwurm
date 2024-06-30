from __future__ import annotations

from dataclasses import dataclass
from enum import IntEnum
from sys import stderr
from typing import Iterable, TextIO

from target.registers import SUBREGINDEX_NONE

from .mimlir import MIFunction, get_value_name
from .mioperation import (
    ConstraintType,
    FixedRegisterConstraint,
    MIOperation,
    RegisterClassConstraint,
    operand_constraints,
)
from .mlir import (
    TERMINATOR,
    Block,
    Operand,
    Operation,
    StateType,
    Type,
    Value,
)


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


@dataclass(slots=True)
class PrintContext:
    out: TextIO

    def write(self, string: str) -> None:
        self.out.write(string)


def print_value_name(out: PrintContext, value: Value) -> None:
    out.write(get_value_name(value))


def print_block_name(out: PrintContext, block: Block) -> None:
    name = block.name
    if name is None:
        name = f"bb{id(block)}"
    out.write(name)


def print_subregister_index(
    out: PrintContext, subregister_index: int | None
) -> None:
    if subregister_index is None or subregister_index == SUBREGINDEX_NONE:
        return
    if not isinstance(subregister_index, IntEnum):
        return
    out.write(f"@{subregister_index.name}")


def print_constraint(out: PrintContext, type: Type | None) -> None:
    if type is None:
        return
    if isinstance(type, FixedRegisterConstraint):
        out.write(f":r{type.register.name}")
        print_subregister_index(out, type.subregister_index)
    elif isinstance(type, RegisterClassConstraint):
        out.write(f":{type.register_class.name}")
        print_subregister_index(out, type.subregister_index)
    elif isinstance(type, StateType):
        out.write(":state")


def print_block_operand(
    out: PrintContext,
    operands: list[Operand],
    constraints: list[ConstraintType | None],
    index: int,
) -> int:
    block = operands[index].value
    assert isinstance(block, Block)
    index += 1
    print_block_name(out, block)
    arguments = block.arguments
    num_constraints = len(constraints)
    if arguments:
        out.write("(")
        sep = ""
        num_arguments = len(arguments)
        for i in range(index, index + num_arguments):
            out.write(sep)
            sep = ", "
            value = operands[i].value
            assert isinstance(value, Value)
            print_value_name(out, value)
            if index < num_constraints:
                print_constraint(out, constraints[i])
        out.write(")")
        index += num_arguments
    return index


def print_operands(out: PrintContext, operation: Operation) -> None:
    sep = ""
    operands = operation.operands
    index = 0
    constraints: list[ConstraintType | None] = []
    if isinstance(operation, MIOperation):
        constraints = operand_constraints(operation)
    num_constraints = len(constraints)
    num_operands = len(operands)
    while index < num_operands:
        operand = operands[index]
        value = operand.value
        out.write(sep)
        if value is None:
            out.write("$None")
            index += 1
        elif isinstance(value, Value):
            print_value_name(out, value)
            if index < num_constraints:
                print_constraint(out, constraints[index])
            index += 1
        else:
            assert isinstance(value, Block)
            index = print_block_operand(out, operands, constraints, index)
        sep = ", "


def print_results(out: PrintContext, operation: Operation) -> None:
    sep = ""
    for result in operation.results:
        out.write(sep)
        print_value_name(out, result)
        print_constraint(out, result.type)
        sep = ", "


def print_operation(out: PrintContext, operation: Operation) -> None:
    out.write("    ")
    if operation.results:
        print_results(out, operation)
        out.write(" = ")

    name = operation.name
    out.write(name.name)

    if operation.operands:
        out.write(" ")
        print_operands(out, operation)

    out.write("\n")


def print_block(out: PrintContext, block: Block) -> None:
    out.write("  ")
    print_block_name(out, block)
    arguments = block.arguments
    if arguments:
        out.write("(")
        sep = ""
        for argument in arguments:
            out.write(sep)
            sep = ", "
            print_value_name(out, argument)
            print_constraint(out, argument.type)
        out.write(")")
    out.write(" {\n")

    schedule = _rpo(roots=block.operations)

    for operation in schedule:
        print_operation(out, operation)

    out.write("  }\n")


def _fix_terminator(block: Block) -> None:
    operations = block.operations
    if not operations or operations[-1].has_trait(TERMINATOR):
        return
    stderr.write(f"Warning: No terminator and end of block {block.name}\n")
    # Search for terminator at wrong position and swap
    for index in range(len(operations)):
        operation = operations[index]
        if operation.has_trait(TERMINATOR):
            operations[index] = operations[-1]
            operations[-1] = operation
            return


def print_function(out: PrintContext, function: MIFunction) -> None:
    out.write("isel_function {\n")

    for block in function:
        print_block(out, block)

    out.write("}\n")
