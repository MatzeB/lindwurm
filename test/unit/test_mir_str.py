"""MIR string printers use the selected target hooks and stable value names."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

import pytest

from ir.ir import Block, Operation, OperationName
from llvm_parse.parser import parse
from mir.mifunction import MIFunction, set_value_name
from mir.mistate import type_state
from mir.print import print_function, setup_dunder_str
from x86.gen.instructions import I_MOV32ri
from x86.isel import x86_select_instructions
from x86.parse import parse_mir
from x86.policy import x86_policy
from x86.print import print_context


@pytest.fixture(autouse=True)
def restore_string_printers(monkeypatch: pytest.MonkeyPatch) -> None:
    for cls in (MIFunction, Block, Operation):
        monkeypatch.setattr(cls, "__str__", cls.__str__)


def test_generic_mir_strings_and_reprs() -> None:
    function = MIFunction(container=None)
    function.name = "f"
    entry, exit_block = Block(parent=function), Block(parent=function)
    entry.name, exit_block.name = "entry", "exit"
    function.blocks.extend((entry, exit_block))
    argument = entry.add_argument(type_state)
    set_value_name(argument, "input")
    operation = Operation(OperationName("step"), entry)
    operation.add_operand(argument)
    result = operation.add_result(type_state)
    set_value_name(result, "output")
    entry.operations.append(operation)
    entry.add_successor(exit_block, [result])
    exit_argument = exit_block.add_argument(type_state)
    set_value_name(exit_argument, "returned")

    setup_dunder_str()
    expected_operation = "output:state = step input"
    expected_block = (
        "  entry(input:state) {\n"
        "    output:state = step input\n"
        "    > exit: output\n"
        "  }\n"
    )
    assert str(operation) == expected_operation
    assert str(entry) == expected_block
    assert str(function) == (
        "mi_function f {\n" + expected_block + "  exit(returned:state) {\n  }\n}\n"
    )
    assert str(operation) == expected_operation
    assert str(argument) == "input"
    assert str(result) == "output"
    assert repr(function) == "<MIFunction f of 2 blocks>"
    assert repr(entry) == "<Block entry>"
    assert repr(operation) == "<Operation step in entry>"


def test_x86_strings_include_immediates_addresses_and_frame() -> None:
    module = parse(
        StringIO("""
        declare void @consume(ptr)
        define i32 @f() {
            %slot = alloca i32
            call void @consume(ptr %slot)
            ret i32 42
        }
    """)
    )
    assert module is not None
    llvm_function = module.functions[1]
    function = x86_select_instructions(llvm_function, x86_policy(llvm_function))
    constant = next(
        operation
        for block in function
        for operation in block
        if operation.name is I_MOV32ri
    )
    setup_dunder_str(print_context)
    instruction_text = str(constant)
    assert "MOV32ri 42" in instruction_text
    assert ":GR64@sub_32bit" in instruction_text
    function_text = str(function)
    assert instruction_text in function_text
    assert "consume@PLT" in function_text
    assert "frame {" in function_text
    assert "size=4, align=4" in function_text
    assert str(constant) == instruction_text
    assert str(function) == function_text

    setup_dunder_str()
    assert "MOV32ri" in str(constant)
    assert "42" not in str(constant)
    setup_dunder_str(print_context)
    assert str(constant) == instruction_text


def test_detached_objects_print_without_a_function() -> None:
    setup_dunder_str()
    operation = Operation(OperationName("step"))
    operation.add_result(type_state)
    operation.add_operand(None)
    assert str(operation) == "$disconnected$:state = step $None"
    assert str(Block()) == "  $disconnected$ {\n  }\n"
    assert str(MIFunction(container=None)) == "mi_function {\n}\n"


def test_explicit_block_exits_reparse() -> None:
    path = Path(__file__).parents[1] / "schedule.mir"
    with path.open() as stream:
        (function,) = parse_mir(stream)
    printed = StringIO()
    print_function(print_context(printed), function)
    assert "\n    > exit:" in printed.getvalue()
    (reparsed,) = parse_mir(StringIO(printed.getvalue()))
    again = StringIO()
    print_function(print_context(again), reparsed)
    assert again.getvalue() == printed.getvalue()
