"""Generic MIR simplification: bitcast rules beyond combinespec's examples.

The expected constants are what LLVM's instsimplify folds them to.
"""

from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import OpResult
from isel import generic_ops as ops
from isel.generic_simplify import (
    SimplifyContext,
    constant_value,
    simplify,
    simplify_generic_mir,
)
from isel.llvm2mir import llvm2mir
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_type_and_value
from mir.mifunction import MIFunction


def _function(source: str) -> tuple[MIFunction, SimplifyContext]:
    module = parse(StringIO(source))
    assert module is not None
    function = next(function for function in module.functions if function)
    return llvm2mir(function), SimplifyContext(module.get_data_layout())


def _returned(function: MIFunction) -> str:
    (edge,) = function.exit().ins
    value = edge.operands[1].value
    assert isinstance(value, OpResult)
    constant = constant_value(value)
    assert constant is not None, value.owner.name
    out = StringIO()
    print_type_and_value(print_context(out), constant)
    return out.getvalue()


@pytest.mark.parametrize(
    ("layout", "source", "result", "expected"),
    [
        ("e", "<2 x i16> <i16 1, i16 2>", "i32", "i32 131073"),
        ("E", "<2 x i16> <i16 1, i16 2>", "i32", "i32 65538"),
        ("e", "i32 131073", "<2 x i16>", "<2 x i16> <i16 1, i16 2>"),
        ("E", "i32 131073", "<2 x i16>", "<2 x i16> <i16 2, i16 1>"),
        ("e", "float 1.0", "<4 x i8>", "<4 x i8> <i8 0, i8 0, i8 -128, i8 63>"),
        (
            "e",
            "<8 x i1> <i1 1, i1 0, i1 0, i1 0, i1 0, i1 0, i1 0, i1 0>",
            "i8",
            "i8 1",
        ),
        (
            "E",
            "<8 x i1> <i1 1, i1 0, i1 0, i1 0, i1 0, i1 0, i1 0, i1 0>",
            "i8",
            "i8 -128",
        ),
        ("e", "i64 0", "<2 x float>", "<2 x float> zeroinitializer"),
        ("e", "<4 x i16> zeroinitializer", "<2 x i32>", "<2 x i32> zeroinitializer"),
        ("e", "i64 4607182418800017408", "double", "double 1.000000e+00"),
        ("e", "<2 x i32> poison", "double", "double poison"),
        ("e", "<2 x i32> undef", "double", "double undef"),
    ],
)
def test_bitcast_constant(layout: str, source: str, result: str, expected: str) -> None:
    function, ctx = _function(f"""
        target datalayout = "{layout}"
        define {result} @f() {{
          %r = bitcast {source} to {result}
          ret {result} %r
        }}
    """)
    assert simplify_generic_mir(function, ctx.layout)
    assert _returned(function) == expected


def test_bitcast_with_undefined_lane_stays() -> None:
    # LLVM reads the undef lane as zero; leaving it is also a refinement.
    function, ctx = _function("""
        define i64 @f() {
          %r = bitcast <2 x i32> <i32 1, i32 undef> to i64
          ret i64 %r
        }
    """)
    assert not simplify_generic_mir(function, ctx.layout)


def test_bitcast_round_trip_through_other_type() -> None:
    function, ctx = _function("""
        define i64 @f(i64 %x) {
          %v = bitcast i64 %x to <2 x float>
          %r = bitcast <2 x float> %v to i64
          ret i64 %r
        }
    """)
    assert simplify_generic_mir(function, ctx.layout)
    (edge,) = function.exit().ins
    assert edge.operands[1].value is function.entry().arguments[1]


def test_simplify_rejects_value_of_other_type() -> None:
    function, ctx = _function("""
        define i32 @f(i32 %x) {
          ret i32 %x
        }
    """)
    x = function.entry().arguments[1]
    assert isinstance(x.type, ops.LLVMValueType)
    assert simplify(ctx, ops.I_BitCast, [x], x.type, None) is x
    other = ops.LLVMValueType(IntegerType(32))
    other_constraint = ops.LegalizedScalarType(IntegerType(32), 64)
    assert simplify(ctx, ops.I_BitCast, [x], other_constraint, None) is None
    assert simplify(ctx, ops.I_Add, [x, x], other, None) is None
