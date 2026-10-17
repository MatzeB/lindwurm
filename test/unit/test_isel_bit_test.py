"""The matchers behind `bt` and dropped count masks, on generic MIR."""

from __future__ import annotations

from io import StringIO

from ir.ir import Operation
from isel import generic_ops
from isel.llvm2mir import llvm2mir
from llvm_parse.parser import parse
from mir.mifunction import get_value_name
from x86.isel import _match_bit_test, _strip_count_mask


def _instructions(body: str, arguments: str) -> dict[str, Operation]:
    module = parse(StringIO(f"define void @f({arguments}) {{\n{body}\nret void\n}}"))
    assert module is not None
    function = next(iter(module.functions))
    graph = llvm2mir(function)
    return {
        get_value_name(instruction.results[0]): instruction
        for block in graph.blocks[:-1]
        for instruction in block.operations
        if instruction.results and get_value_name(instruction.results[0])
    }


def _and(values: dict[str, Operation], name: str) -> Operation:
    value = values[name]
    assert value.name is generic_ops.I_And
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
    assert (
        _strip_count_mask(values["m32"].results[0], 32, 32)
        is values["m32"].operands[0].value
    )
    assert (
        _strip_count_mask(values["m63"].results[0], 64, 64)
        is values["m63"].operands[0].value
    )
    # Every low bit kept: `& 255` modulo 32 is `& 31`.
    assert (
        _strip_count_mask(values["m255"].results[0], 32, 32)
        is values["m255"].operands[0].value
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
    n = values["bit"].operands[1].value
    a, b, c, d = (_and(values, name) for name in "abcd")
    assert values["g"].name is generic_ops.I_ICmp
    assert _match_bit_test(a, 32) == (a.operands[0].value, n)
    assert _match_bit_test(b, 32) == (b.operands[1].value, n)
    assert _match_bit_test(c, 64) == (
        values["s"].operands[0].value,
        values["s"].operands[1].value,
    )
    # A high constant bit that `test` cannot encode; low ones stay `test`.
    assert _match_bit_test(d, 64) == (d.operands[0].value, 40)
    assert _match_bit_test(_and(values, "e"), 64) is None
    assert _match_bit_test(_and(values, "f"), 32) is None
