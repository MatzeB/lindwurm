"""Free-width demotion observes every use and preserves shifted-in high bits."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

import pytest

from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_analysis.demanded_bits import demanded_low_bits
from isel.generic_rewrite import R_NARROW_BITWISE, rewrite_generic_mir
from isel.rewrite import rewrites_of
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir


@pytest.mark.parametrize(
    "count,expected", [(0, 6), (8, 14), (31, 37), (32, 38), (63, 64), (64, 64)]
)
def test_right_shift_input_demand(count: int, expected: int) -> None:
    module = parse(
        StringIO(f"""
        define i64 @f(i64 %x) {{
          %shift = lshr i64 %x, {count}
          %mask = and i64 %shift, 63
          ret i64 %mask
        }}
    """)
    )
    assert module is not None
    function = transfer_to_mir(module.functions[0])
    assert demanded_low_bits(function.entry().arguments[1]) == expected


def test_right_shift_count_and_full_value_use_demand_every_bit() -> None:
    module = parse(
        StringIO("""
        define i64 @f(i64 %x, i64 %count) {
          %shift = lshr i64 %x, %count
          %mask = and i64 %shift, 63
          %sum = add i64 %mask, %x
          ret i64 %sum
        }
    """)
    )
    assert module is not None
    function = transfer_to_mir(module.functions[0])
    assert demanded_low_bits(function.entry().arguments[1]) == 64
    assert demanded_low_bits(function.entry().arguments[2]) == 64


@pytest.mark.parametrize("bits", [0, 32])
def test_free_width_is_a_target_choice_and_reaches_a_fixpoint(bits: int) -> None:
    path = Path(__file__).parents[1] / "x86/arith/free_width_bits.ll"
    with path.open() as source:
        module = parse(source)
    assert module is not None
    for source_function in module.functions:
        function = transfer_to_mir(source_function)
        rewrites = rewrites_of(R_NARROW_BITWISE)
        changed = rewrite_generic_mir(
            function, free_narrow_bits=bits, rewrites=rewrites
        )
        assert changed is bool(bits)
        assert not rewrite_generic_mir(
            function, free_narrow_bits=bits, rewrites=rewrites
        )
        ctx = MIVerifyContext()
        check_function(ctx, function)
        assert not ctx.errors
        if bits:
            for block in function.blocks:
                for operation in block:
                    if operation.name in (
                        ops.I_And,
                        ops.I_Or,
                        ops.I_Xor,
                        ops.I_Shl,
                        ops.I_LShr,
                    ) and g.value_type(operation.results[0]) == IntegerType(bits):
                        assert operation.props(ops.BinOpProperties).flags == 0
