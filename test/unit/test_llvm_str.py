"""LLVM string conversions preserve numbering across print order and IR edits."""

from __future__ import annotations

from io import StringIO

import pytest

from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import Constant, ConstantInt
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.instructions import InlineAsm, MetadataAsValue, Return
from llvm_ir.linkage import Linkage
from llvm_ir.module import Module
from llvm_ir.types import (
    FunctionType,
    IdentifiedStructType,
    IntegerType,
    PointerType,
    typ_void,
)
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module, setup_dunder_str


@pytest.fixture(autouse=True)
def enable_string_printers(monkeypatch: pytest.MonkeyPatch) -> None:
    # Record the original methods so installing the printers stays local to
    # these tests, including classes which only inherit __str__ initially.
    for cls in (
        Module,
        Function,
        BasicBlock,
        Instruction,
        InlineAsm,
        MetadataAsValue,
        Constant,
    ):
        monkeypatch.setattr(cls, "__str__", cls.__str__)
    setup_dunder_str()


def _parse(text: str) -> Module:
    module = parse(StringIO(text))
    assert module is not None
    return module


def test_module_identity_survives_mutation() -> None:
    first = Module("same")
    second = Module("same")
    numbers = {first: 1, second: 2}
    assert len(numbers) == 2
    first.module_id = "changed"
    assert numbers[first] == 1
    assert numbers[second] == 2


def test_module_prints_function_body_and_operands() -> None:
    source = "define i32 @f(i32 %0) {\n1:\n  %2 = add i32 %0, 1\n  ret i32 %2\n}\n"
    module = _parse(source)
    output = StringIO()
    print_module(print_context(output, module), module)
    assert output.getvalue() == source
    assert str(module) == source


def test_instruction_and_block_numbering_is_independent_of_print_order() -> None:
    module = _parse(
        "define i32 @f(i32 %0) { %2 = add i32 %0, 1 ret i32 %2 }\n"
        "define void @g() { ret void }"
    )
    function, other = module.functions
    block = function.basic_blocks[0]
    instruction = block.instructions[0]
    expected = "%2 = add i32 %0, 1"
    expected_block = "1:\n  %2 = add i32 %0, 1\n  ret i32 %2\n"
    assert str(instruction) == expected
    assert str(block) == expected_block
    str(module)
    str(other)
    assert str(instruction) == expected
    assert str(block) == expected_block
    function.arguments[0].name = "arg"
    assert str(instruction) == "%1 = add i32 %arg, 1"
    assert str(block) == "0:\n  %1 = add i32 %arg, 1\n  ret i32 %1\n"


def test_function_context_refreshes_module_numbers_and_address_spaces() -> None:
    module = _parse('target datalayout = "P1"\n%0 = type { i32 }\ndeclare void @0(%0)')
    function = module.functions[0]
    expected = "declare void @0(%0)\n"
    assert str(function) == expected
    str(module)
    assert str(function) == expected
    module.data_layout = DataLayout(b"P0")
    module.struct_types.insert(0, IdentifiedStructType(None))
    assert str(function) == "declare void @0(%1) addrspace(1)\n"


def test_constants_and_inline_assembly() -> None:
    constant = ConstantInt(IntegerType(32), 42)
    asm = InlineAsm(PointerType(0), b"nop", b"", side_effects=True)
    assert str(constant) == "42"
    assert str(asm) == 'asm sideeffect "nop", ""'
    assert repr(constant).startswith("ConstantInt(")
    assert repr(asm).startswith("InlineAsm(")


def test_constructed_and_detached_objects() -> None:
    function = Function(
        type=PointerType(0),
        value_type=FunctionType(typ_void, (), False),
        name="",
        linkage=Linkage.EXTERNAL,
    )
    block = BasicBlock()
    instruction = Return(None, None)
    block.extend([instruction])
    function.extend([block])
    module = Module("constructed")
    module.add_global(function)
    assert instruction.parent is block
    assert block.parent is function
    assert function.parent is module
    assert str(function) == "define void @0() {\n0:\n  ret void\n}\n"
    assert str(instruction) == "ret void"
    assert str(BasicBlock()) == "0:\n"
    assert str(Return(None, None)) == "ret void"
