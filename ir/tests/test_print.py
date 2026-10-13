from __future__ import annotations

from io import StringIO

from ir.ir import INVALID_BLOCK, INVALID_VALUE, Block, Operation, OperationName, Type
from ir.print import (
    DefaultValueNames,
    PrintContext,
    print_block,
    print_operation,
    print_value_name,
)


def test_edge_printing_separates_lines() -> None:
    source, dest = Block(), Block()
    source.add_successor(dest).add_operand()
    source.add_successor(dest)
    out = StringIO()
    names = DefaultValueNames({source: "source", dest: "dest"})
    print_block(PrintContext(out, names), source)
    assert out.getvalue() == "  source {\n    > dest $INVALID_VALUE\n    > dest\n  }\n"


class IntType(Type):
    __slots__ = ()

    def __str__(self) -> str:
        return ":i32"


def test_default_value_names_are_stable() -> None:
    names = DefaultValueNames()
    value, block = Block().add_argument(Type()), Block()
    assert names.get(value) == "0"
    assert names.get(block) == "block1"
    assert names.get(value) == "0"
    named = Block()
    names.names[named] = "entry"
    assert names.get(named) == "entry"
    argument = named.add_argument(Type())
    assert names.get(argument) == "1"
    assert names.get(named) == "entry"
    assert names.get(argument) == "1"


def test_print_invalid_value() -> None:
    out = StringIO()
    print_value_name(PrintContext(out), INVALID_VALUE)
    assert out.getvalue() == "$INVALID_VALUE"


def test_print_invalid_block() -> None:
    out = StringIO()
    print_value_name(PrintContext(out), INVALID_BLOCK)
    assert out.getvalue() == "$INVALID_BLOCK"


def test_print_operation_results_attributes_and_operand_hooks() -> None:
    ty = IntType()
    operation = Operation(OperationName("add"), properties=7)
    left, right = Block().add_argument(ty), Block().add_argument(ty)
    operation.add_operand(left)
    operation.add_operand()
    operation.add_operand(right)
    result, carry = operation.add_result(ty), operation.add_result(ty)
    names = DefaultValueNames({left: "x", right: "y", result: "sum", carry: "carry"})

    def attributes(out: PrintContext, op: Operation) -> None:
        out.write(f" [{op.properties}]")

    def operand_type(out: PrintContext, op: Operation, index: int) -> None:
        assert op is operation
        out.write(f"<{index}>")

    out = StringIO()
    ctx = PrintContext(
        out, names, print_attributes=attributes, print_operand_type=operand_type
    )
    print_operation(ctx, operation)
    assert (
        out.getvalue()
        == "    %sum:i32, %carry:i32 = add [7] %x<0>, $INVALID_VALUE, %y<2>\n"
    )


def test_print_block_arguments_operations_and_edge_values() -> None:
    source, target = Block(), Block()
    argument = source.add_argument(IntType())
    op = Operation(OperationName("sink"), source)
    op.add_operand(argument)
    source.operations.append(op)
    source.add_successor(target, [argument]).add_operand()
    out = StringIO()
    names = DefaultValueNames({source: "entry", target: "exit", argument: "arg"})
    print_block(PrintContext(out, names), source)
    assert out.getvalue() == (
        "  entry(%arg:i32) {\n    sink %arg\n    > exit %arg, $INVALID_VALUE\n  }\n"
    )


def test_custom_type_printer_is_used_for_arguments_and_results() -> None:
    block = Block()
    arg = block.add_argument(Type())
    op = Operation(OperationName("constant"), block)
    result = op.add_result(Type())
    block.operations.append(op)
    types: list[Type] = []

    def print_type(out: PrintContext, ty: Type) -> None:
        types.append(ty)
        out.write(":custom")

    out = StringIO()
    names = DefaultValueNames({block: "entry", arg: "arg", result: "result"})
    print_block(PrintContext(out, names, print_type=print_type), block)
    assert types == [arg.type, result.type]
    assert (
        out.getvalue() == "  entry(%arg:custom) {\n    %result:custom = constant\n  }\n"
    )


def test_value_names_are_quoted() -> None:
    value = Block().add_argument(Type())
    names = DefaultValueNames({value: 'two "words"'})
    out = StringIO()
    print_value_name(PrintContext(out, names), value)
    assert out.getvalue() == '%"two \\22words\\22"'
