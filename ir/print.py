from __future__ import annotations

import re
from collections.abc import Callable, Sequence
from dataclasses import dataclass, field
from typing import Protocol, TextIO

from ir.ir import (
    INVALID_BLOCK,
    INVALID_VALUE,
    Block,
    Operation,
    OperationName,
    Type,
    Value,
)

PLAIN_NAME = re.compile(r"[-a-zA-Z$._][-a-zA-Z$._0-9]*")


def format_string(data: bytes) -> str:
    """`data` between quotes, with everything but plain characters escaped."""
    chars = []
    for byte in data:
        if 0x20 <= byte < 0x7F and byte not in (ord('"'), ord("\\")):
            chars.append(chr(byte))
        else:
            chars.append(f"\\{byte:02X}")
    return '"' + "".join(chars) + '"'


def format_name(name: str) -> str:
    """A global, local, comdat or metadata name, quoted if it has to be."""
    if PLAIN_NAME.fullmatch(name) is not None:
        return name
    return format_string(name.encode("utf-8", errors="surrogateescape"))


class ValueNames(Protocol):
    def get(self, value: Value | Block) -> str: ...


@dataclass(slots=True)
class DefaultValueNames:
    names: dict[Value | Block, str] = field(default_factory=dict)
    next_value: int = 0

    def get(self, value: Value | Block) -> str:
        names = self.names
        name = names.get(value)
        if name is not None:
            return name if name.isdecimal() else format_name(name)
        if isinstance(value, Block):
            name = f"block{len(names)}"
        else:
            while str(self.next_value) in names.values():
                self.next_value += 1
            name = str(self.next_value)
            self.next_value += 1
        names[value] = name
        return name


def no_attributes(_out: PrintContext, _operation: Operation) -> None:
    pass


def default_print_type(out: PrintContext, type: Type) -> None:
    out.write(str(type))


def no_block_attributes(_out: PrintContext, _block: Block) -> None:
    pass


def no_notes(_out: PrintContext, _item: Block | Operation) -> None:
    pass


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
    print_block_attributes: Callable[[PrintContext, Block], None] = no_block_attributes
    print_type: Callable[[PrintContext, Type], None] = default_print_type
    print_operand_type: Callable[[PrintContext, Operation, int], None] = no_operand_type
    # Comment lines after a block's label or an operation, such as what an
    # analysis says about it; the printed IR still parses.
    print_notes: Callable[[PrintContext, Block | Operation], None] = no_notes

    def write(self, string: str) -> None:
        self.out.write(string)


def print_value_name(out: PrintContext, value: Value | Block) -> None:
    if value is INVALID_VALUE:
        out.write("$INVALID_VALUE")
        return
    if value is INVALID_BLOCK:
        out.write("$INVALID_BLOCK")
        return
    if isinstance(value, Value):
        out.write("%")
    out.write(out.value_names.get(value))


def print_block_name(out: PrintContext, block: Block) -> None:
    out.write("^")
    print_value_name(out, block)


def print_operands(out: PrintContext, operation: Operation) -> None:
    operands = operation.operands
    num_operands = len(operands)
    index = 0
    sep = ""
    while index < num_operands:
        out.write(sep)
        sep = ", "
        value = operands[index].value
        if value is INVALID_VALUE:
            out.write("$INVALID_VALUE")
            index += 1
        else:
            assert isinstance(value, Value)
            print_value_name(out, value)
            out.print_operand_type(out, operation, index)
            index += 1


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

    out.write(format_operation_name(operation.name))

    # Before the operands: an attribute is part of what the operation *is*,
    # the way an immediate reads as part of the mnemonic in assembly.
    out.print_attributes(out, operation)

    if operation.operands:
        out.write(" ")
        print_operands(out, operation)

    out.write("\n")


# Diagnostics also format names without a target or print context.
DIALECT_ALIASES = {"generic": "g", "x86": "x", "aarch64": "a"}


def format_operation_name(name: OperationName) -> str:
    """Return the canonical text spelling of an operation name."""
    mnemonic = name.text_name or name.name
    alias = DIALECT_ALIASES.get(name.namespace) if name.namespace else None
    return f"{alias}.{mnemonic}" if alias else mnemonic


def print_block(
    out: PrintContext, block: Block, operations: Sequence[Operation] | None = None
) -> None:
    """Print `block` with its operations in the order of its list, or in
    that of `operations`, the same operations in an order the caller
    prefers to show."""
    if isinstance(out.value_names, DefaultValueNames):
        blocks = block.parent.blocks if block.parent is not None else [block]
        for definition_block in blocks:
            for argument in definition_block.arguments:
                out.value_names.get(argument)
            for operation in definition_block.operations:
                for result in operation.results:
                    out.value_names.get(result)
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
    out.print_block_attributes(out, block)
    out.write(":\n")
    out.print_notes(out, block)

    for operation in block.operations if operations is None else operations:
        print_operation(out, operation)
        out.print_notes(out, operation)

    for out_edge in block.outs:
        out.write("    > ")
        print_block_name(out, out_edge.dest)
        sep = " "
        for operand in out_edge.operands:
            out.write(sep)
            sep = ", "
            value = operand.value
            if value is INVALID_VALUE:
                out.write("$INVALID_VALUE")
            else:
                assert isinstance(value, Value)
                print_value_name(out, value)
        out.write("\n")
