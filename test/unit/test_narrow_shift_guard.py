"""Narrowing a masked shift must not introduce poison for defined inputs."""

from __future__ import annotations

from io import StringIO

import pytest

from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_rewrite import (
    R_FOLD_MASKED_EXTENSION,
    R_SHIFT_FREE_WIDTH_MASK,
    R_SHIFT_SCALED_FIELD_MASK,
    GenericRewritePolicy,
    rewrite_generic_mir,
)
from isel.generic_simplify import simplify_context, simplify_generic_mir
from isel.rewrite import rewrites_of
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir


def _function(body: str) -> MIFunction:
    module = parse(StringIO("define i64 @f(i64 %x) {\n" + body + "\n}"))
    assert module is not None
    return transfer_to_mir(module.functions[0])


def _masked(shift: int, mask: int) -> MIFunction:
    return _function(f"""
      %s = lshr i64 %x, {shift}
      %r = and i64 %s, {mask}
      ret i64 %r
    """)


def _verify(function: MIFunction) -> None:
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors


@pytest.mark.parametrize("narrow", [8, 16, 32])
@pytest.mark.parametrize("case", ["zero", "below", "at", "above", "wide", "negative"])
def test_rejects_zero_mask_and_out_of_range_narrow_counts(
    narrow: int, case: str
) -> None:
    shift, mask = {
        "zero": (narrow, 0),
        "below": (narrow - 1, 0),
        "at": (narrow, 1),
        "above": (narrow + 1, 1),
        "wide": (64, 1),
        "negative": (-1, (1 << (narrow + 1)) - 1),
    }[case]
    function = _masked(shift, mask)
    assert not rewrite_generic_mir(
        function,
        GenericRewritePolicy(free_narrow_bits=narrow),
        rewrites=rewrites_of(R_SHIFT_FREE_WIDTH_MASK),
    )
    assert not any(op.name is ops.I_Trunc for block in function for op in block)
    _verify(function)


@pytest.mark.parametrize("narrow", [8, 16, 32])
@pytest.mark.parametrize("shift", [0, 1])
def test_last_valid_count_still_narrows(narrow: int, shift: int) -> None:
    count = narrow - 1 if shift else 0
    function = _masked(count, (1 << (narrow - count)) - 1)
    assert rewrite_generic_mir(
        function,
        GenericRewritePolicy(free_narrow_bits=narrow),
        rewrites=rewrites_of(R_SHIFT_FREE_WIDTH_MASK),
    )
    if not count:
        # The narrowed shift by 0 is the truncated value, which the builder
        # gives instead of building the shift.
        assert not any(op.name is ops.I_LShr for block in function for op in block)
        (truncated,) = [
            op for block in function for op in block if op.name is ops.I_Trunc
        ]
        assert g.integer_bits(truncated.results[0]) == narrow
        _verify(function)
        return
    shifted = next(op for block in function for op in block if op.name is ops.I_LShr)
    assert g.integer_bits(shifted.operands[0].value) == narrow
    assert g.int_constant(shifted.operands[1].value) == count
    _verify(function)


def test_zero_mask_does_not_remove_a_zero_extension() -> None:
    function = _function("""
      %t = trunc i64 %x to i32
      %z = zext i32 %t to i64
      %r = and i64 %z, 0
      ret i64 %r
    """)
    assert not rewrite_generic_mir(
        function, rewrites=rewrites_of(R_FOLD_MASKED_EXTENSION)
    )
    assert any(op.name is ops.I_And for block in function for op in block)
    _verify(function)


def test_zero_mask_is_not_a_shift_pair_field() -> None:
    function = _function("""
      %s = lshr i64 %x, 4
      %m = and i64 %s, 0
      %r = shl i64 %m, 3
      ret i64 %r
    """)
    assert not rewrite_generic_mir(
        function,
        GenericRewritePolicy(shift_pair_masks=True),
        rewrites=rewrites_of(R_SHIFT_SCALED_FIELD_MASK),
    )
    _verify(function)


def test_generic_simplifier_already_folds_the_defined_zero_result() -> None:
    function = _masked(32, 0)
    assert simplify_generic_mir(function, simplify_context(function))
    returned = function.exit().ins[0].operands[1].value
    assert g.int_constant(returned) == 0
    _verify(function)
