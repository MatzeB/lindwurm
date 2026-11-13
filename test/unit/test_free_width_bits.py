"""Free-width demotion observes every use and preserves shifted-in high bits."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

import pytest

from ir.ir import Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_analysis.demanded_bits import demanded_low_bits, drop_poison_flags
from isel.generic_rewrite import (
    R_NARROW_BITWISE,
    GenericRewritePolicy,
    rewrite_generic_mir,
)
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


@pytest.mark.parametrize(
    "user",
    [
        "trunc nsw i64 %value to i32",
        "trunc nuw i64 %value to i32",
        "sub nuw i64 %value, 4294967296",
        "add nsw i64 %value, 1",
        "shl nuw i64 %value, 1",
        "lshr exact i64 %value, 1",
    ],
)
def test_poison_promises_observe_high_bits(user: str) -> None:
    result_type = "i32" if user.startswith("trunc") else "i64"
    module = parse(
        StringIO(f"""
        define i32 @f(i64 %x) {{
          %value = or i64 %x, 4294967296
          %observed = {user}
          {"" if result_type == "i32" else "%small = trunc i64 %observed to i32"}
          ret i32 {"%observed" if result_type == "i32" else "%small"}
        }}
    """)
    )
    assert module is not None
    function = transfer_to_mir(module.functions[0])
    value = next(op.results[0] for op in function.entry() if op.name is ops.I_Or)
    assert demanded_low_bits(value) == 64


@pytest.mark.parametrize(
    "user,expected",
    [
        ("trunc nsw i64 %value to i32", 32),
        ("trunc nuw i64 %value to i32", 32),
        ("sub nuw i64 %value, 4294967296", 32),
        ("add nsw i64 %value, 1", 32),
        ("shl nuw i64 %value, 1", 31),
        ("lshr exact i64 %value, 1", 33),
    ],
)
def test_poison_promises_are_listed_for_dropping(user: str, expected: int) -> None:
    """A rewrite that drops the flags may read through the flagged users."""
    result_type = "i32" if user.startswith("trunc") else "i64"
    module = parse(
        StringIO(f"""
        define i32 @f(i64 %x) {{
          %value = or i64 %x, 4294967296
          %observed = {user}
          {"" if result_type == "i32" else "%small = trunc i64 %observed to i32"}
          ret i32 {"%observed" if result_type == "i32" else "%small"}
        }}
    """)
    )
    assert module is not None
    function = transfer_to_mir(module.functions[0])
    value = next(op.results[0] for op in function.entry() if op.name is ops.I_Or)
    flagged: list[Operation] = []
    assert demanded_low_bits(value, flagged=flagged) == expected
    (user_operation,) = flagged
    properties = user_operation.properties
    assert isinstance(properties, (ops.BinOpProperties, ops.CastProperties))
    assert properties.flags
    drop_poison_flags(flagged)
    assert not properties.flags
    assert demanded_low_bits(value) == expected


@pytest.mark.parametrize("bits", [0, 32])
def test_free_width_is_a_target_choice_and_reaches_a_fixpoint(bits: int) -> None:
    path = Path(__file__).parents[1] / "x86/arith/free_width_bits.ll"
    with path.open() as source:
        module = parse(source)
    assert module is not None
    for source_function in module.functions:
        function = transfer_to_mir(source_function)
        rewrites = rewrites_of(R_NARROW_BITWISE)
        policy = GenericRewritePolicy(free_narrow_bits=bits)
        changed = rewrite_generic_mir(function, policy, rewrites=rewrites)
        assert changed is bool(bits)
        assert not rewrite_generic_mir(function, policy, rewrites=rewrites)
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
