"""The matchers behind `bt` and dropped count masks, on LLVM IR."""

from __future__ import annotations

from io import StringIO

from isel.llvm2mir import llvm2mir
from isel.mir_patterns import And, Graph, ICmp, Instruction
from llvm_parse.parser import parse
from x86.isel import _match_bit_test, _strip_count_mask


def _instructions(body: str, arguments: str) -> dict[str, Instruction]:
    module = parse(StringIO(f"define void @f({arguments}) {{\n{body}\nret void\n}}"))
    assert module is not None
    function = next(iter(module.functions))
    graph = Graph(llvm2mir(function), function)
    return {
        instruction.name: instruction
        for block in graph.basic_blocks
        for instruction in block.instructions
        if instruction.name
    }


def _and(values: dict[str, Instruction], name: str) -> And:
    value = values[name]
    assert isinstance(value, And)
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
    assert _strip_count_mask(values["m32"], 32, 32) is values["m32"].operands[0]
    assert _strip_count_mask(values["m63"], 64, 64) is values["m63"].operands[0]
    # Every low bit kept: `& 255` modulo 32 is `& 31`.
    assert _strip_count_mask(values["m255"], 32, 32) is values["m255"].operands[0]
    # A narrower mask changes the count.
    assert _strip_count_mask(values["m15"], 32, 32) is values["m15"]
    # A narrow value: the instruction would read bits the mask removes.
    assert _strip_count_mask(values["m7"], 8, 32) is values["m7"]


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
    n = values["bit"].operands[1]
    a, b, c, d = (_and(values, name) for name in "abcd")
    assert isinstance(values["g"], ICmp)
    assert _match_bit_test(a, 32) == (a.operands[0], n)
    assert _match_bit_test(b, 32) == (b.operands[1], n)
    assert _match_bit_test(c, 64) == (values["s"].operands[0], values["s"].operands[1])
    # A high constant bit that `test` cannot encode; low ones stay `test`.
    assert _match_bit_test(d, 64) == (d.operands[0], 40)
    assert _match_bit_test(_and(values, "e"), 64) is None
    assert _match_bit_test(_and(values, "f"), 32) is None
