"""The matchers behind `bt` and dropped count masks, on generic MIR."""

from __future__ import annotations

from io import StringIO

from ir.ir import Operation
from isel import generic as g
from isel import generic_ops
from isel.llvm2mir import llvm2mir
from llvm_parse.parser import parse
from x86.isel import _match_bit_test, _strip_count_mask


def _instructions(body: str, arguments: str) -> dict[str, Operation]:
    module = parse(StringIO(f"define void @f({arguments}) {{\n{body}\nret void\n}}"))
    assert module is not None
    function = next(iter(module.functions))
    graph = llvm2mir(function)
    return {
        g.attr(instruction, "name"): instruction
        for block in g.source_blocks(graph)
        for instruction in block.operations
        if g.attr(instruction, "name")
    }


def _and(values: dict[str, Operation], name: str) -> Operation:
    value = values[name]
    assert g.matches(value, generic_ops.I_And)
    return value


def test_count_mask_goes_only_at_register_width() -> None:
    values = _instructions(
        """
        %m32 = and i32 %n, 31
        %m63 = and i64 %l, 63
        %m255 = and i32 %n, 255
        %m15 = and i32 %n, 15
        %m7 = and i8 %b, 7
        """,
        "i32 %n, i64 %l, i8 %b",
    )
    assert _strip_count_mask(values["m32"].results[0], 32, 32) is g.input_value(
        values["m32"], 0
    )
    assert _strip_count_mask(values["m63"].results[0], 64, 64) is g.input_value(
        values["m63"], 0
    )
    # Every low bit kept: `& 255` modulo 32 is `& 31`.
    assert _strip_count_mask(values["m255"].results[0], 32, 32) is g.input_value(
        values["m255"], 0
    )
    # A narrower mask changes the count.
    assert (
        _strip_count_mask(values["m15"].results[0], 32, 32) is values["m15"].results[0]
    )
    # A narrow value: the instruction would read bits the mask removes.
    assert _strip_count_mask(values["m7"].results[0], 8, 32) is values["m7"].results[0]


def test_bit_test_shapes() -> None:
    values = _instructions(
        """
        %bit = shl i32 1, %n
        %a = and i32 %x, %bit
        %b = and i32 %bit, %x
        %s = lshr i64 %y, %l
        %c = and i64 %s, 1
        %d = and i64 %y, 1099511627776
        %e = and i64 %y, 1024
        %f = and i32 %x, 4
        %g = icmp eq i32 %a, 0
        """,
        "i32 %x, i32 %n, i64 %y, i64 %l",
    )
    n = g.input_value(values["bit"], 1)
    a, b, c, d = (_and(values, name) for name in "abcd")
    assert g.matches(values["g"], generic_ops.I_ICmp)
    assert _match_bit_test(a, 32) == (g.input_value(a, 0), n)
    assert _match_bit_test(b, 32) == (g.input_value(b, 1), n)
    assert _match_bit_test(c, 64) == (
        g.input_value(values["s"], 0),
        g.input_value(values["s"], 1),
    )
    # A high constant bit that `test` cannot encode; low ones stay `test`.
    assert _match_bit_test(d, 64) == (g.input_value(d, 0), 40)
    assert _match_bit_test(_and(values, "e"), 64) is None
    assert _match_bit_test(_and(values, "f"), 32) is None
