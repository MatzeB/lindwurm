"""Select hints and floating negation flags use opcode-specific records."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO

import pytest

from ir.ir import Block, Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build
from isel.generic_ops import FNegProperties, LLVMValueType
from llvm_ir.instructions import FAST_MATH_FLAGS, FLAG_NNAN, FLAG_NSW, FLAG_NSZ
from llvm_ir.types import typ_double
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.verify import MIVerifyContext, check_function
from mir_parse.parse import ParseError
from mir_print.print import print_function
from test.mir.fixtures import parse_mir_fragment, transfer_to_mir
from x86.print import print_context

PROBABILITIES = (1 << 29, 3 << 29)


def _transfer(typ: str = "double") -> MIFunction:
    module = parse(
        StringIO(f"""
      define {typ} @choose(i1 %c, {typ} %x, {typ} %y) {{
        %n = fneg fast {typ} %x
        %r = select nnan nsz i1 %c, {typ} %n, {typ} %y,
            !unpredictable !0, !prof !1
        ret {typ} %r
      }}
      !0 = !{{}}
      !1 = !{{!"branch_weights", i32 1, i32 3}}
    """)
    )
    assert module is not None
    return transfer_to_mir(module.functions[0])


def _op(function: MIFunction, opcode: ops.MIOperationName) -> Operation:
    return next(op for block in function for op in block if op.name is opcode)


@pytest.mark.parametrize("typ", ["float", "double", "<2 x double>"])
def test_transfer_preserves_flags_hints_and_roundtrip(typ: str) -> None:
    function = _transfer(typ)
    for _ in range(2):
        negative = _op(function, ops.I_FNeg)
        select = _op(function, ops.I_Select)
        assert negative.props(ops.FNegProperties).flags == FAST_MATH_FLAGS
        assert replace(select.props(ops.SelectProperties)) == ops.SelectProperties(
            flags=FLAG_NNAN | FLAG_NSZ,
            probabilities=PROBABILITIES,
            unpredictable=True,
            profiled=True,
        )
        assert g.select_probabilities(select) == PROBABILITIES
        assert select.props(ops.SelectProperties).flags == FLAG_NNAN | FLAG_NSZ
        for operation in (negative, select):
            assert not hasattr(operation.properties, "source")
            assert not hasattr(operation.properties, "attributes")
        context = MIVerifyContext()
        check_function(context, function)
        assert not context.errors
        out = StringIO()
        print_function(print_context(out), function)
        text = out.getvalue()
        assert "probabilities=(0x20000000, 0x60000000)" in text
        (restored,) = parse_mir_fragment(StringIO(text))
        again = StringIO()
        print_function(print_context(again), restored)
        assert again.getvalue() == text
        function = restored


def test_builders_copy_same_opcode_and_drop_other_sources() -> None:
    block = Block()
    value = block.add_argument(ops.LLVMValueType(typ_double))
    properties = ops.SelectProperties(FLAG_NNAN, PROBABILITIES, True)
    select = Operation(ops.I_Select, block, properties)
    block.operations.append(select)
    copied = ops.piece_properties(ops.I_Select, select)
    assert copied == properties and copied is not properties
    changed = ops.piece_properties(ops.I_Select, select, unpredictable=False)
    assert changed == ops.SelectProperties(FLAG_NNAN, PROBABILITIES, False)
    assert properties.unpredictable is True
    negative = build(select.block, ops.I_FNeg, (value,), FNegProperties())
    negative.add_result(LLVMValueType(typ_double))
    assert negative.props(ops.FNegProperties) == ops.FNegProperties()
    assert not hasattr(negative.properties, "probabilities")
    assert not hasattr(negative.properties, "unpredictable")
    negative.props(ops.FNegProperties).flags = FLAG_NSZ
    same = ops.piece_properties(ops.I_FNeg, negative)
    assert same == ops.FNegProperties(FLAG_NSZ) and same is not negative.properties
    new_select = ops.piece_properties(ops.I_Select, negative)
    assert new_select == ops.SelectProperties()
    for opcode, anchor in ((ops.I_Select, select), (ops.I_FNeg, negative)):
        with pytest.raises(TypeError, match="function_type"):
            ops.piece_properties(opcode, anchor, function_type=0)
        with pytest.raises(AttributeError, match="num_arguments"):
            anchor.properties.num_arguments = 0  # ty: ignore[unresolved-attribute]


@pytest.mark.parametrize("opcode", ["select", "fneg"])
def test_parser_rejects_stale_call_fields(opcode: str) -> None:
    operands = "%c, %x, %x" if opcode == "select" else "%x"
    with pytest.raises(ParseError, match="num_arguments"):
        parse_mir_fragment(
            StringIO(f"""func @old {{
  ^entry(%c:llvm<i1>, %x:llvm<double>):
    %r:llvm<double> = g.{opcode} [num_arguments=1] {operands}
}}
""")
        )


@pytest.mark.parametrize(
    "opcode,field,value,message",
    [
        (ops.I_FNeg, "flags", FLAG_NSW, "Floating negation flags"),
        (ops.I_FNeg, "flags", True, "Floating negation flags"),
        (ops.I_Select, "flags", FLAG_NSW, "Select flags"),
        (ops.I_Select, "flags", True, "Select flags"),
        (ops.I_Select, "unpredictable", 1, "unpredictable hint"),
        (ops.I_Select, "probabilities", [], "two integer numerators"),
        (ops.I_Select, "probabilities", (1 << 31,), "two integer numerators"),
        (ops.I_Select, "probabilities", (-1, (1 << 31) + 1), "two integer numerators"),
        (
            ops.I_Select,
            "probabilities",
            (True, (1 << 31) - 1),
            "two integer numerators",
        ),
        (ops.I_Select, "probabilities", (0, 0), "do not sum to 1"),
    ],
)
def test_verifier_checks_flags_and_hint_values(
    opcode: ops.MIOperationName, field: str, value: object, message: str
) -> None:
    function = _transfer()
    setattr(_op(function, opcode).properties, field, value)
    context = MIVerifyContext()
    check_function(context, function)
    assert any(message in error for error in context.errors), context.errors


@pytest.mark.parametrize("probabilities", [(0, 1 << 31), ((1 << 31) - 2, 0)])
def test_probability_endpoints_and_rounding_tolerance(
    probabilities: tuple[int, int],
) -> None:
    function = _transfer()
    _op(function, ops.I_Select).props(
        ops.SelectProperties
    ).probabilities = probabilities
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors
