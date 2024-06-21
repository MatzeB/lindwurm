from __future__ import annotations

from collections import deque
from dataclasses import dataclass, field
from sys import stderr
from typing import Iterable, TextIO

from .mimlir import MIFunction
from .mioperation import FixedRegisterConstraint, RegisterClassConstraint
from .mlir import (
    TERMINATOR,
    Block,
    BlockArgument,
    Operand,
    Operation,
    OpResult,
    StateType,
    Type,
    Value,
)


def _rpo_step(result: list[Operation], seen: set[int], operation: Operation) -> None:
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


def rpo(roots: Iterable[Operation]) -> list[Operation]:
    result = []
    stack = []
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
    value_names: dict[int, str] = field(default_factory=dict)

    def write(self, string: str) -> None:
        self.out.write(string)

    def value_name(self, value: Value) -> str:
        value_names = self.value_names
        name = value_names.get(id(value))
        if name is None:
            prefix = "%io" if isinstance(value, BlockArgument) else "%v"
            name = f"{prefix}{len(value_names)}"
            value_names[id(value)] = name
        return name


def print_value_name(out: PrintContext, value: Value) -> None:
    out.write(out.value_name(value))


def print_block_name(out: PrintContext, block: Block) -> None:
    name = block.name
    if name is None:
        name = f"bb{id(block)}"
    out.write(name)


def maybe_print_constraint(out: PrintContext, type: Type) -> None:
    if isinstance(type, FixedRegisterConstraint):
        out.write(f":r{type.register.name}")
    elif isinstance(type, RegisterClassConstraint):
        out.write(f":c{type.register_class.name}")
    elif isinstance(type, StateType):
        out.write(":state")


def print_block_operand(
    out: PrintContext, operands: list[Operand], index: int
) -> int:
    block = operands[index].value
    assert isinstance(block, Block)
    index += 1
    print_block_name(out, block)
    arguments = block.arguments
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
        out.write(")")
        index += num_arguments
    return index


def print_operands(out: PrintContext, operation: Operation) -> None:
    sep = ""
    operands = operation.operands
    index = 0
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
            index += 1
        else:
            assert isinstance(value, Block)
            index = print_block_operand(out, operands, index)
        sep = ", "


def print_results(out: PrintContext, operation: Operation) -> None:
    sep = ""
    for result in operation.results:
        out.write(sep)
        print_value_name(out, result)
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
            maybe_print_constraint(out, argument.type)
        out.write(")")
    out.write(" {\n")

    schedule = rpo(roots=block.operations)

    for operation in schedule:
        print_operation(out, operation)

    out.write("  }\n")


def _fix_terminator(block: Block) -> None:
    operations = block.operations
    if operations and not operations[-1].has_trait(TERMINATOR):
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

    entry = function.entry()
    assert entry is not None
    queue: deque[Block] = deque((entry,))
    seen: set[int] = {
        id(entry),
    }

    while queue:
        block = queue.popleft()
        _fix_terminator(block)
        print_block(out, block)
        for successor in block.successors():
            successor_id = id(successor)
            if successor_id in seen:
                continue
            queue.append(successor)
            seen.add(successor_id)

    for block in function:
        print_block(out, block)

    out.write("}\n")
