from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field
from typing import Protocol, TextIO

from ir.ir import (
    Block,
    Operation,
    Type,
    Value,
)


class ValueNames(Protocol):
    def get(self, value: Value | Block) -> str: ...


@dataclass(slots=True)
class DefaultValueNames:
    names: dict[Value | Block, str] = field(default_factory=dict)

    def get(self, value: Value | Block) -> str:
        names = self.names
        name = names.get(value)
        if name is not None:
            return name
        if isinstance(value, Block) and value.name:
            # Explicit block name: use as-is, no numeric suffix.
            name = value.name
            names[value] = name
            return name
        if isinstance(value, Block):
            basename = "block"
        else:
            basename = getattr(value, "name", "v")
        name = f"{basename}{len(names)}"
        names[value] = name
        return name


def no_attributes(_out: PrintContext, _operation: Operation) -> None:
    pass


def default_print_type(out: PrintContext, type: Type) -> None:
    out.write(str(type))


def no_operand_type(_out: PrintContext, _operation: Operation, _index: int) -> None:
    """Operands print bare unless the dialect keeps something alongside them.

    MIR has a constraint per operand, which lives in the operation rather than
    on the operand, hence the index rather than a value.
    """


@dataclass(slots=True)
class PrintContext:
    out: TextIO
    value_names: ValueNames = field(default_factory=DefaultValueNames)
    print_attributes: Callable[[PrintContext, Operation], None] = no_attributes
    print_type: Callable[[PrintContext, Type], None] = default_print_type
    print_operand_type: Callable[[PrintContext, Operation, int], None] = no_operand_type

    def write(self, string: str) -> None:
        self.out.write(string)


def print_value_name(out: PrintContext, value: Value | Block | None) -> None:
    if value is None:
        out.write("None")
        return
    out.write(out.value_names.get(value))


def print_block_name(out: PrintContext, block: Block) -> None:
    out.write(out.value_names.get(block))


def print_block_operand(out: PrintContext, operation: Operation, index: int) -> int:
    """Print a successor and the operands feeding its block arguments."""
    operands = operation.operands
    block = operands[index].value
    assert isinstance(block, Block)
    index += 1
    print_block_name(out, block)

    arguments = block.arguments
    if not arguments:
        return index

    out.write("(")
    sep = ""
    for argument_index in range(index, index + len(arguments)):
        out.write(sep)
        sep = ", "
        if argument_index >= len(operands):
            out.write("<missing operand>")
            continue
        value = operands[argument_index]._value
        if isinstance(value, Block):
            print_block_name(out, value)
        else:
            print_value_name(out, value)
            out.print_operand_type(out, operation, argument_index)
    out.write(")")
    return index + len(arguments)


def print_operands(out: PrintContext, operation: Operation) -> None:
    operands = operation.operands
    num_operands = len(operands)
    index = 0
    sep = ""
    while index < num_operands:
        out.write(sep)
        sep = ", "
        value = operands[index]._value
        if value is None:
            out.write("$None")
            index += 1
        elif isinstance(value, Value):
            print_value_name(out, value)
            out.print_operand_type(out, operation, index)
            index += 1
        else:
            assert isinstance(value, Block)
            index = print_block_operand(out, operation, index)


def print_results(out: PrintContext, operation: Operation) -> None:
    sep = ""
    for result in operation.results:
        out.write(sep)
        print_value_name(out, result)
        out.print_type(out, result.type)
        sep = ", "


def print_operation(out: PrintContext, operation: Operation) -> None:
    out.write("    ")
    if operation.results:
        print_results(out, operation)
        out.write(" = ")

    out.write(operation.name.name)

    # Before the operands: an attribute is part of what the operation *is*,
    # the way an immediate reads as part of the mnemonic in assembly.
    out.print_attributes(out, operation)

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
            out.print_type(out, argument.type)
        out.write(")")
    out.write(" {\n")

    for operation in block.operations:
        print_operation(out, operation)

    out.write("  }\n")
