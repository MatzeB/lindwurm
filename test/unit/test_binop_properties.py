"""Binary operations use typed promises and retain legalization decisions."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO

import pytest

from ir.ir import Block, Operation
from isel import generic_ops as ops
from isel.generic_build import build
from isel.generic_ext_ops import I_AddCarry, I_SubBorrow, I_UMulHigh
from isel.generic_ops import (
    BinOpProperties,
    CastProperties,
    CompareProperties,
    LLVMValueType,
    piece_properties,
)
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from isel.llvm2mir import LLVM_TO_GENERIC
from llvm_ir.instructions import (
    ALLOWED_FLAGS,
    FAST_MATH_FLAGS,
    FLAG_DISJOINT,
    FLAG_EXACT,
    FLAG_NSW,
    FLAG_NUW,
    BinOp,
    Predicate,
)
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.verify import MIVerifyContext, check_function
from mir_parse.parse import ParseError
from mir_print.print import print_function
from test.mir.fixtures import parse_mir_fragment, transfer_to_mir
from x86.isel.legalize import X86_SCALAR_LEGALIZATION
from x86.print import print_context

CASES = [
    ("add nuw nsw", "i32", FLAG_NUW | FLAG_NSW),
    ("sub nsw", "i32", FLAG_NSW),
    ("mul nuw", "i32", FLAG_NUW),
    ("shl nsw", "i32", FLAG_NSW),
    ("udiv exact", "i32", FLAG_EXACT),
    ("sdiv exact", "i32", FLAG_EXACT),
    ("lshr exact", "i32", FLAG_EXACT),
    ("ashr exact", "i32", FLAG_EXACT),
    ("urem", "i32", 0),
    ("srem", "i32", 0),
    ("and", "i32", 0),
    ("or disjoint", "i32", FLAG_DISJOINT),
    ("xor", "i32", 0),
    ("fadd fast", "double", FAST_MATH_FLAGS),
    ("fsub fast", "double", FAST_MATH_FLAGS),
    ("fmul fast", "double", FAST_MATH_FLAGS),
    ("fdiv fast", "double", FAST_MATH_FLAGS),
    ("frem fast", "double", FAST_MATH_FLAGS),
    ("add nsw", "<4 x i32>", FLAG_NSW),
    ("fmul fast", "<2 x double>", FAST_MATH_FLAGS),
]


@pytest.mark.parametrize(("instruction", "typ", "flags"), CASES)
def test_transfer_and_text_roundtrip(instruction: str, typ: str, flags: int) -> None:
    module = parse(
        StringIO(f"""
      define {typ} @binary({typ} %lhs, {typ} %rhs) {{
        %result = {instruction} {typ} %lhs, %rhs
        ret {typ} %result
      }}
    """)
    )
    assert module is not None
    function = transfer_to_mir(module.functions[0])
    operation = function.entry().operations[0]
    properties = operation.props(BinOpProperties)
    assert properties.flags == flags
    assert properties.operation_bits is None
    assert not hasattr(properties, "source")
    assert not hasattr(properties, "attributes")
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors
    out = StringIO()
    print_function(print_context(out), function)
    (restored,) = parse_mir_fragment(StringIO(out.getvalue()))
    assert replace(restored.entry().operations[0].props(BinOpProperties)) == properties


def test_binop_flag_contract_matches_frontend() -> None:
    expected = {
        opcode: ALLOWED_FLAGS.get(kind, 0)
        for kind, opcode in LLVM_TO_GENERIC.items()
        if issubclass(kind, BinOp)
    }
    assert expected == ops.BINOP_ALLOWED_FLAGS
    assert ops.I_ICmp.properties_type is not BinOpProperties
    assert ops.I_FCmp.properties_type is not BinOpProperties
    assert I_AddCarry.properties_type is not BinOpProperties
    assert I_SubBorrow.properties_type is not BinOpProperties
    assert I_UMulHigh.properties_type is not BinOpProperties


def test_builder_fields_are_independent_and_do_not_cross_opcodes() -> None:
    block = Block()
    left = block.add_argument(LLVMValueType(IntegerType(32)))
    right = block.add_argument(LLVMValueType(IntegerType(32)))
    properties = BinOpProperties(flags=FLAG_NSW, operation_bits=32, range=(0, 10))
    anchor = Operation(ops.I_Add, block, properties)
    anchor.add_operand(left)
    anchor.add_operand(right)
    anchor.add_result(LLVMValueType(IntegerType(32)))
    block.operations.append(anchor)
    same = build(
        block,
        ops.I_Add,
        (left, right),
        piece_properties(ops.I_Add, anchor),
    )
    same.add_result(LLVMValueType(IntegerType(32)))
    assert same.props(BinOpProperties) == properties
    assert same.properties is not properties
    # Without a source nothing is taken from an operation of the same opcode.
    plain = build(anchor.block, ops.I_Add, (left, right), BinOpProperties())
    plain.add_result(LLVMValueType(IntegerType(32)))
    assert plain.props(BinOpProperties) == BinOpProperties()
    same.props(BinOpProperties).flags = 0
    assert same.props(BinOpProperties).flags == 0
    assert properties.flags == FLAG_NSW
    other = build(anchor.block, ops.I_Sub, (left, right), BinOpProperties())
    other.add_result(LLVMValueType(IntegerType(32)))
    assert other.props(BinOpProperties) == BinOpProperties()
    cast = build(anchor.block, ops.I_Trunc, (left,), CastProperties())
    cast.add_result(LLVMValueType(IntegerType(8)))
    assert cast.props(CastProperties) == CastProperties()
    comparison = build(
        anchor.block,
        ops.I_ICmp,
        (left, right),
        CompareProperties(pred=Predicate.EQ),
    )
    comparison.add_result(LLVMValueType(IntegerType(1)))
    assert comparison.props(ops.CompareProperties).flags == 0
    assert comparison.props(ops.CompareProperties).operation_bits is None
    assert comparison.props(ops.CompareProperties).range is None


@pytest.mark.parametrize(
    ("instruction", "flags"), [("add nuw nsw", 0), ("or disjoint", FLAG_DISJOINT)]
)
def test_legalization_records_width_without_mutating_shared_properties(
    instruction: str, flags: int
) -> None:
    module = parse(
        StringIO(f"""
      define i8 @narrow(i8 %lhs, i8 %rhs) {{
        %result = {instruction} i8 %lhs, %rhs
        ret i8 %result
      }}
    """)
    )
    assert module is not None
    function = transfer_to_mir(module.functions[0])
    operation = function.entry().operations[0]
    original = operation.props(BinOpProperties)
    original_flags = original.flags
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    assert legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    properties = operation.props(BinOpProperties)
    assert properties is not original
    assert original.flags == original_flags and original.operation_bits is None
    assert properties.flags == flags and properties.operation_bits == 32
    assert not legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    out = StringIO()
    print_function(print_context(out), function)
    (restored,) = parse_mir_fragment(StringIO(out.getvalue()))
    assert replace(restored.entry().operations[0].props(BinOpProperties)) == properties


@pytest.mark.parametrize(
    ("opcode", "flags"),
    [("add", "exact"), ("udiv", "nsw"), ("and", "disjoint"), ("fadd", "nuw")],
)
def test_verifier_rejects_flags_for_a_different_binop(opcode: str, flags: str) -> None:
    typ = "double" if opcode.startswith("f") else "i32"
    # A division that may trap threads the state.
    state = (", %t:state", ", %s") if opcode == "udiv" else ("", "")
    (function,) = parse_mir_fragment(
        StringIO(f"""func @bad {{
  ^entry(%s:state, %lhs:llvm<{typ}>, %rhs:llvm<{typ}>):
    %result:llvm<{typ}>{state[0]} = g.{opcode} [flags=("{flags}")] %lhs, %rhs{state[1]}
    g.return
    > ^exit %s, %result
  ^exit(%s1:state, %result1:llvm<{typ}>):
}}
""")
    )
    context = MIVerifyContext()
    check_function(context, function)
    assert len(context.errors) == 1
    assert "flags do not apply" in context.errors[0]


def test_standalone_binop_width_and_value_facts() -> None:
    facts = "range=(0, 17), nonnull=true, unpredictable=true"
    (function,) = parse_mir_fragment(
        StringIO(
            """func @facts {
  ^entry(%s:state, %lhs:llvm<i40>, %rhs:llvm<i40>):
    %result:llvm<i40> = g.add [bits=64, flags=("nsw"), FACTS] %lhs, %rhs
    g.return
    > ^exit %s, %result
  ^exit(%s1:state, %result1:llvm<i40>):
}
""".replace("FACTS", facts)
        )
    )
    properties = function.entry().operations[0].props(BinOpProperties)
    assert properties.operation_bits == 64
    assert properties.flags == FLAG_NSW
    assert (
        properties.range == (0, 17) and properties.nonnull and properties.unpredictable
    )
    out = StringIO()
    print_function(print_context(out), function)
    (restored,) = parse_mir_fragment(StringIO(out.getvalue()))
    assert restored.entry().operations[0].props(BinOpProperties) == properties


@pytest.mark.parametrize("field", ["pred", "name", "align", "function_type"])
def test_binops_reject_unrelated_fields(field: str) -> None:
    with pytest.raises(TypeError, match=field):
        ops.generic_properties(ops.I_Add, {field: 1})
    text = f"""func @bad {{
  ^entry(%lhs:llvm<i32>, %rhs:llvm<i32>):
    %result:llvm<i32> = g.add [{field}=1] %lhs, %rhs
}}
"""
    with pytest.raises(ParseError, match=field):
        parse_mir_fragment(StringIO(text))


@pytest.mark.parametrize("width", [0, -1])
def test_verifier_rejects_nonpositive_computation_width(width: int) -> None:
    (function,) = parse_mir_fragment(
        StringIO("""func @bad {
  ^entry(%s:state, %lhs:llvm<i32>, %rhs:llvm<i32>):
    %result:llvm<i32> = g.add %lhs, %rhs
    g.return
    > ^exit %s, %result
  ^exit(%s1:state, %result1:llvm<i32>):
}
""")
    )
    function.entry().operations[0].props(BinOpProperties).operation_bits = width
    context = MIVerifyContext()
    check_function(context, function)
    assert len(context.errors) == 1
    assert "width must be a positive integer" in context.errors[0]
