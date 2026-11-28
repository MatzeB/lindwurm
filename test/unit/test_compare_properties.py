"""Generic comparisons reuse LLVM predicates in their required typed fields."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO
from typing import assert_type

import pytest

from ir.ir import Block, Operation
from isel import generic_ops as ops
from isel.generic_build import build
from isel.generic_ops import (
    BinOpProperties,
    CompareProperties,
    LLVMValueType,
    piece_properties,
)
from isel.generic_print import implied_operation_bits
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from llvm_ir.instructions import (
    FAST_MATH_FLAGS,
    FCMP_PREDICATES,
    FLAG_SAMESIGN,
    ICMP_PREDICATES,
    Predicate,
)
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties
from mir.verify import MIVerifyContext, check_function
from mir_parse.parse import ParseError
from mir_print.print import print_function
from test.mir.fixtures import parse_mir_fragment, transfer_to_mir
from x86.isel.legalize import X86_SCALAR_LEGALIZATION
from x86.print import print_context

CASES = (
    [
        ("icmp", predicate, "i32", "i1", "", 0)
        for predicate in Predicate
        if predicate in ICMP_PREDICATES
    ]
    + [
        ("fcmp", predicate, "double", "i1", "", 0)
        for predicate in Predicate
        if predicate in FCMP_PREDICATES
    ]
    + [
        ("icmp", Predicate.EQ, "i32", "i1", "samesign", FLAG_SAMESIGN),
        ("fcmp", Predicate.OLT, "double", "i1", "fast", FAST_MATH_FLAGS),
        ("icmp", Predicate.UGE, "<4 x i32>", "<4 x i1>", "samesign", FLAG_SAMESIGN),
        ("fcmp", Predicate.UNO, "<2 x double>", "<2 x i1>", "fast", FAST_MATH_FLAGS),
    ]
)


@pytest.mark.parametrize(
    ("opcode", "predicate", "typ", "result_type", "flag_text", "flags"), CASES
)
def test_transfer_reuses_enum_and_preserves_text(
    opcode: str,
    predicate: Predicate,
    typ: str,
    result_type: str,
    flag_text: str,
    flags: int,
) -> None:
    spelling = predicate.name.removeprefix("FCMP_").lower()
    module = parse(
        StringIO(f"""
      define {result_type} @compare({typ} %lhs, {typ} %rhs) {{
        %result = {opcode} {flag_text} {spelling} {typ} %lhs, %rhs
        ret {result_type} %result
      }}
    """)
    )
    assert module is not None
    function = transfer_to_mir(module.functions[0])
    operation = function.entry().operations[0]
    properties = operation.props(CompareProperties)
    assert_type(properties.pred, Predicate)
    assert properties.pred is predicate
    assert type(properties.pred) is Predicate
    assert properties.flags == flags and properties.operation_bits is None
    assert operation.props(ops.CompareProperties).pred is predicate
    assert not hasattr(properties, "source") and not hasattr(properties, "attributes")
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors
    out = StringIO()
    print_function(print_context(out), function)
    assert f"pred=$g.{predicate.name.lower()}" in out.getvalue()
    (restored,) = parse_mir_fragment(StringIO(out.getvalue()))
    assert (
        replace(restored.entry().operations[0].props(CompareProperties)) == properties
    )


def test_builders_copy_same_comparison_and_require_new_predicates() -> None:
    block = Block()
    lhs = block.add_argument(LLVMValueType(IntegerType(32)))
    rhs = block.add_argument(LLVMValueType(IntegerType(32)))
    properties = CompareProperties(
        Predicate.SLT, flags=FLAG_SAMESIGN, operation_bits=32
    )
    anchor = Operation(ops.I_ICmp, block, properties)
    anchor.add_operand(lhs)
    anchor.add_operand(rhs)
    anchor.add_result(LLVMValueType(IntegerType(1)))
    block.operations.append(anchor)
    same = build(
        block,
        ops.I_ICmp,
        (lhs, rhs),
        piece_properties(ops.I_ICmp, anchor),
    )
    same.add_result(LLVMValueType(IntegerType(1)))
    assert (
        same.props(CompareProperties) == properties
        and same.properties is not properties
    )
    changed = build(
        block,
        ops.I_ICmp,
        (lhs, rhs),
        piece_properties(ops.I_ICmp, anchor, pred=Predicate.EQ),
    )
    changed.add_result(LLVMValueType(IntegerType(1)))
    assert changed.props(CompareProperties).pred is Predicate.EQ
    assert changed.props(CompareProperties).flags == FLAG_SAMESIGN
    # The builder requires the opcode's property record.
    with pytest.raises(AssertionError, match="icmp"):
        build(
            anchor.block,
            ops.I_ICmp,
            (lhs, rhs),
            MIOperationProperties(),
        )
    # A fresh comparison states its own predicate and flags.
    stated = build(
        anchor.block,
        ops.I_ICmp,
        (lhs, rhs),
        CompareProperties(pred=Predicate.EQ),
    )
    stated.add_result(LLVMValueType(IntegerType(1)))
    assert stated.props(CompareProperties) == CompareProperties(Predicate.EQ)
    assert properties.pred is Predicate.SLT
    with pytest.raises(TypeError, match="pred"):
        ops.piece_properties(ops.I_FCmp, anchor)
    other = ops.piece_properties(ops.I_FCmp, anchor, pred=Predicate.OEQ)
    assert other == CompareProperties(Predicate.OEQ)
    binary = build(anchor.block, ops.I_Add, (lhs, rhs), BinOpProperties())
    binary.add_result(LLVMValueType(IntegerType(32)))
    assert binary.props(BinOpProperties) == BinOpProperties()
    freeze = build(anchor.block, ops.I_Freeze, (lhs,), MIOperationProperties())
    freeze.add_result(LLVMValueType(IntegerType(32)))
    assert not hasattr(freeze.properties, "pred")
    assert not hasattr(freeze.properties, "flags")


def test_integer_legalization_keeps_predicate_and_copies_record() -> None:
    module = parse(
        StringIO("""
      define i1 @narrow(i9 %lhs, i9 %rhs) {
        %result = icmp samesign slt i9 %lhs, %rhs
        ret i1 %result
      }
    """)
    )
    assert module is not None
    function = transfer_to_mir(module.functions[0])
    operation = function.entry().operations[0]
    original = operation.props(CompareProperties)
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    assert legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    properties = operation.props(CompareProperties)
    assert properties is not original and original.operation_bits is None
    assert properties.pred is original.pred is Predicate.SLT
    assert properties.flags == original.flags == FLAG_SAMESIGN
    assert properties.operation_bits == 32
    assert not legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    out = StringIO()
    print_function(print_context(out), function)
    assert "bits=" not in out.getvalue()
    (restored,) = parse_mir_fragment(StringIO(out.getvalue()))
    comparison = next(op for block in restored for op in block if op.name is ops.I_ICmp)
    # Widening made the width explicit in the operand types, so MIR text
    # canonically omits the redundant decision without losing its meaning.
    assert implied_operation_bits(comparison) == properties.operation_bits
    assert replace(comparison.props(CompareProperties)) == replace(
        properties, operation_bits=None
    )


def _comparison(opcode: str, fields: str) -> MIFunction:
    typ = "double" if opcode == "fcmp" else "i32"
    (function,) = parse_mir_fragment(
        StringIO(f"""func @compare {{
  ^entry(%s:state, %lhs:llvm<{typ}>, %rhs:llvm<{typ}>):
    %result:llvm<i1> = g.{opcode} [{fields}] %lhs, %rhs
    g.return
    > ^exit %s, %result
  ^exit(%s1:state, %result1:llvm<i1>):
}}
""")
    )
    return function


@pytest.mark.parametrize("fields", ["", "pred=0", 'pred="eq"', "pred=$x.equal"])
def test_parser_requires_the_llvm_predicate_enum(fields: str) -> None:
    with pytest.raises(ParseError, match="requires an LLVM Predicate"):
        _comparison("icmp", fields)


@pytest.mark.parametrize(
    ("opcode", "pred"),
    [
        ("icmp", Predicate.OEQ),
        ("icmp", Predicate.FCMP_TRUE),
        ("fcmp", Predicate.EQ),
        ("fcmp", Predicate.SLT),
    ],
)
def test_verifier_rejects_predicates_for_other_comparison(
    opcode: str, pred: Predicate
) -> None:
    function = _comparison(opcode, f"pred=$g.{pred.name.lower()}")
    context = MIVerifyContext()
    check_function(context, function)
    assert len(context.errors) == 1
    assert "predicate does not apply" in context.errors[0]


@pytest.mark.parametrize(
    ("opcode", "pred", "flags"),
    [
        ("icmp", Predicate.EQ, "nnan"),
        ("icmp", Predicate.NE, "nsw"),
        ("fcmp", Predicate.OLT, "samesign"),
    ],
)
def test_verifier_rejects_flags_for_other_opcode(
    opcode: str, pred: Predicate, flags: str
) -> None:
    function = _comparison(opcode, f'pred=$g.{pred.name.lower()}, flags=("{flags}")')
    context = MIVerifyContext()
    check_function(context, function)
    assert len(context.errors) == 1
    assert "flags do not apply" in context.errors[0]


@pytest.mark.parametrize("width", [0, -1])
def test_verifier_rejects_nonpositive_width(width: int) -> None:
    function = _comparison("icmp", "pred=$g.eq")
    function.entry().operations[0].props(CompareProperties).operation_bits = width
    context = MIVerifyContext()
    check_function(context, function)
    assert len(context.errors) == 1
    assert "width must be a positive integer" in context.errors[0]


@pytest.mark.parametrize("field", ["name", "align", "function_type"])
def test_comparisons_reject_unrelated_fields(field: str) -> None:
    with pytest.raises(TypeError, match=field):
        ops.generic_properties(ops.I_ICmp, {"pred": Predicate.EQ, field: 1})
    with pytest.raises(ParseError, match=field):
        _comparison("icmp", f"pred=$g.eq, {field}=1")
