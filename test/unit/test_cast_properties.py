"""Typed casts survive transfer, rewriting, legalization widths, and MIR text."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO

import pytest

from ir.ir import Block, Operation
from isel import generic_ops as ops
from isel.generic_build import build
from isel.generic_ops import (
    BinOpProperties,
    CastProperties,
    LLVMValueType,
    piece_properties,
)
from llvm_ir.instructions import FLAG_NNAN, FLAG_NNEG, FLAG_NSW, FLAG_NUW
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.verify import MIVerifyContext, check_function
from mir_parse.parse import ParseError
from mir_print.print import print_function
from test.mir.fixtures import parse_mir_fragment, transfer_to_mir
from x86.isel.lower_generic import lower_x86_mir
from x86.policy import x86_policy
from x86.print import print_context


@pytest.mark.parametrize(
    ("instruction", "source", "destination", "flags"),
    [
        ("trunc nuw nsw", "i32", "i8", FLAG_NUW | FLAG_NSW),
        ("sext", "i8", "i32", 0),
        ("zext nneg", "i8", "i32", FLAG_NNEG),
        ("fptrunc nnan", "double", "float", FLAG_NNAN),
        ("fpext", "float", "double", 0),
        ("uitofp nneg", "i32", "double", FLAG_NNEG),
        ("sitofp", "i32", "double", 0),
        ("fptoui", "double", "i32", 0),
        ("fptosi", "double", "i32", 0),
        ("inttoptr", "i64", "ptr", 0),
        ("ptrtoint", "ptr", "i64", 0),
        ("ptrtoaddr", "ptr", "i64", 0),
        ("bitcast", "float", "i32", 0),
        ("addrspacecast", "ptr", "ptr addrspace(1)", 0),
    ],
)
def test_transfer_and_roundtrip_cast_properties(
    instruction: str, source: str, destination: str, flags: int
) -> None:
    module = parse(
        StringIO(f"""
      define {destination} @cast({source} %value) {{
        %result = {instruction} {source} %value to {destination}
        ret {destination} %result
      }}
    """)
    )
    assert module is not None
    function = transfer_to_mir(module.functions[0])
    (cast,) = [
        op
        for block in function
        for op in block
        if isinstance(op.properties, CastProperties)
    ]
    properties = cast.props(CastProperties)
    assert properties.flags == flags
    assert properties.operation_bits is None
    assert not hasattr(properties, "source")
    assert not hasattr(properties, "attributes")
    text = StringIO()
    print_function(print_context(text), function)
    (restored,) = parse_mir_fragment(StringIO(text.getvalue()))
    (cast,) = [
        op
        for block in restored
        for op in block
        if isinstance(op.properties, CastProperties)
    ]
    # Parsing also materializes operand constraints; compare the semantic fields.
    assert replace(cast.props(CastProperties)) == replace(properties)


def test_builders_copy_only_same_opcode_fields_and_allow_overrides() -> None:
    block = Block()
    value = block.add_argument(LLVMValueType(IntegerType(8)))
    properties = CastProperties(flags=FLAG_NNEG, operation_bits=32)
    anchor = Operation(ops.I_ZExt, block, properties)
    anchor.add_operand(value)
    anchor.add_result(LLVMValueType(IntegerType(32)))
    block.operations.append(anchor)

    same = build(
        block,
        ops.I_ZExt,
        (value,),
        piece_properties(ops.I_ZExt, anchor),
    )
    same.add_result(LLVMValueType(IntegerType(32)))
    assert same.props(CastProperties) == properties
    assert same.properties is not properties
    cleared = build(
        block,
        ops.I_ZExt,
        (value,),
        piece_properties(ops.I_ZExt, anchor, flags=0),
    )
    cleared.add_result(LLVMValueType(IntegerType(32)))
    assert cleared.props(CastProperties).flags == 0
    assert cleared.props(CastProperties).operation_bits == 32
    # Without a source nothing is taken from an operation of the same opcode.
    plain = build(anchor.block, ops.I_ZExt, (value,), CastProperties())
    plain.add_result(LLVMValueType(IntegerType(32)))
    assert plain.props(CastProperties) == CastProperties()
    different = build(anchor.block, ops.I_SExt, (value,), CastProperties())
    different.add_result(LLVMValueType(IntegerType(32)))
    assert different.props(CastProperties) == CastProperties()
    arithmetic = build(anchor.block, ops.I_Add, (value, value), BinOpProperties())
    arithmetic.add_result(LLVMValueType(IntegerType(8)))
    assert arithmetic.props(ops.BinOpProperties).flags == 0
    assert arithmetic.props(ops.BinOpProperties).operation_bits is None
    assert properties.flags == FLAG_NNEG
    same.props(CastProperties).flags = 0
    assert same.props(CastProperties).flags == 0
    assert properties.flags == FLAG_NNEG


def test_standalone_cast_keeps_legalized_width_and_value_facts() -> None:
    facts = "nonnull=true, range=(0, 17), unpredictable=true"
    (function,) = parse_mir_fragment(
        StringIO(
            """func @cast {
  ^entry(%s:state, %value:llvm<i8>):
    %result:llvm<i40> = g.zext [bits=64, flags=("nneg"), FACTS] %value
    g.return
    > ^exit %s, %result
  ^exit(%s1:state, %result1:llvm<i40>):
}
""".replace("FACTS", facts)
        )
    )
    cast = function.entry().operations[0]
    expected = CastProperties(
        flags=FLAG_NNEG,
        operation_bits=64,
        nonnull=True,
        range=(0, 17),
        unpredictable=True,
    )
    assert replace(cast.props(CastProperties)) == expected
    text = StringIO()
    print_function(print_context(text), function)
    assert "bits=64" in text.getvalue()
    (restored,) = parse_mir_fragment(StringIO(text.getvalue()))
    assert replace(restored.entry().operations[0].props(CastProperties)) == expected


def test_cast_rejects_unrelated_dynamic_fields() -> None:
    with pytest.raises(TypeError, match="align"):
        ops.generic_properties(ops.I_ZExt, {"align": 16})
    with pytest.raises(ParseError, match="align"):
        parse_mir_fragment(
            StringIO("""func @cast {
  ^entry(%value:llvm<i8>):
    %result:llvm<i32> = g.zext [align=16] %value
}
""")
        )


@pytest.mark.parametrize("count_bits", [8, 32, 128])
def test_dynamic_alloca_sizing_builds_typed_casts(count_bits: int) -> None:
    module = parse(
        StringIO(f"""
      declare void @consume(ptr)
      define void @allocation(i{count_bits} %count) {{
        %buffer = alloca i8, i{count_bits} %count
        call void @consume(ptr %buffer)
        ret void
      }}
    """)
    )
    assert module is not None
    source = module.functions[-1]
    function = transfer_to_mir(source)
    assert lower_x86_mir(function, x86_policy(source))
    casts = [
        op
        for block in function
        for op in block
        if isinstance(op.properties, CastProperties)
    ]
    expected = ops.I_ZExt if count_bits < 64 else ops.I_Trunc
    assert any(
        cast.name is expected
        and cast.operands[0].value.type == LLVMValueType(IntegerType(count_bits))
        and cast.results[0].type == LLVMValueType(IntegerType(64))
        for cast in casts
    )
    # Free-width alignment arithmetic can add casts without changing the
    # original count-to-pointer-size conversion or its typed properties.
    assert all(cast.props(CastProperties).flags == 0 for cast in casts)
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors
