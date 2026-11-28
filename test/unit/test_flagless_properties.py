"""Flagless generic operations carry only common machine operand constraints."""

from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import Block, Operation
from isel import generic_ops as ops
from isel.generic_build import build
from isel.generic_ext_ops import GENERIC_EXTENSION_OPERATION_NAMES
from isel.generic_ops import LLVMValueType
from llvm_ir.instructions import FLAG_NNAN, FLAG_NUW
from llvm_ir.types import FunctionType, IntegerType
from llvm_parse.parser import parse
from mir.mioperation import MIOperationProperties
from mir.verify import MIVerifyContext, check_function
from mir_parse.parse import ParseError
from test.mir.fixtures import parse_mir_fragment, transfer_to_mir


@pytest.mark.parametrize(
    "opcode",
    [
        op
        for op in (
            ops.GENERIC_OPERATION_NAMES | GENERIC_EXTENSION_OPERATION_NAMES
        ).values()
        if op.properties_type is MIOperationProperties
    ],
)
def test_empty_properties_drop_origins_and_reject_attributes(
    opcode: ops.MIOperationName,
) -> None:
    anchor = Operation(ops.I_Select, Block(), ops.SelectProperties(flags=FLAG_NNAN))
    first = ops.piece_properties(opcode, anchor)
    second = ops.piece_properties(opcode, anchor)
    assert type(first) is MIOperationProperties
    assert not hasattr(Operation(opcode, anchor.block, first).properties, "flags")
    assert not hasattr(first, "source") and not hasattr(first, "attributes")
    first.operand_constraints.append(None)
    assert not second.operand_constraints
    with pytest.raises(TypeError, match="flags"):
        ops.piece_properties(opcode, anchor, flags=FLAG_NUW)


def test_rewrite_freeze_does_not_inherit_call_properties() -> None:
    block = Block()
    typ = IntegerType(32)
    value = block.add_argument(ops.LLVMValueType(typ))
    anchor = Operation(
        ops.I_Call,
        block,
        ops.CallProperties(
            function_type=FunctionType(typ, (typ,), False), num_arguments=1
        ),
    )
    block.operations.append(anchor)
    frozen = build(anchor.block, ops.I_Freeze, (value,), MIOperationProperties())
    frozen.add_result(LLVMValueType(typ))
    assert type(frozen.properties) is MIOperationProperties
    assert not hasattr(frozen.properties, "num_arguments")
    with pytest.raises(AttributeError, match="flags"):
        frozen.properties.flags = FLAG_NUW  # ty: ignore[invalid-assignment]
    assert type(frozen.properties) is MIOperationProperties


def test_transfer_vector_operations_and_return_have_no_semantic_properties() -> None:
    module = parse(
        StringIO("""
      define <2 x i32> @vector(<2 x i32> %x, i32 %i) {
        %a = extractelement <2 x i32> %x, i32 %i
        %b = freeze i32 %a
        %c = insertelement <2 x i32> %x, i32 %b, i32 %i
        %d = shufflevector <2 x i32> %x, <2 x i32> %c, <2 x i32> <i32 0, i32 3>
        ret <2 x i32> %d
      }
    """)
    )
    assert module is not None
    function = transfer_to_mir(module.functions[0])
    expected = {
        ops.I_ExtractElement,
        ops.I_Freeze,
        ops.I_InsertElement,
        ops.I_ShuffleVector,
        ops.I_Return,
    }
    for operation in function.entry():
        if operation.name in expected:
            assert type(operation.properties) is MIOperationProperties
            expected.remove(operation.name)
    assert not expected
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors


def test_parser_rejects_semantic_attributes_on_freeze() -> None:
    with pytest.raises(ParseError, match="flags"):
        parse_mir_fragment(
            StringIO("""func @example {
  ^entry(%x:llvm<i32>):
    %f:llvm<i32> = g.freeze [flags=("nuw")] %x
}
""")
        )
