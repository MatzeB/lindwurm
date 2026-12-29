"""The incoming edges of a block have no order that means anything: compiling
with `Block.ins` reversed after every pass gives the same assembly. A pass
whose result follows the order calls `sort_incoming_edges()` first
(mir/definition_order.py)."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

import pytest

import cg_test
from asm_emit.format import global_symbol_names
from llvm_parse.parser import parse
from mir.mifunction import MIFunction

TESTS = Path(__file__).parents[1]


def _reverse_edges(function: MIFunction, _where: str, **_kwargs: bool) -> None:
    for block in function.blocks:
        block.ins.reverse()


def _compile(path: str) -> str:
    module = parse(StringIO((TESTS / path).read_text()))
    assert module is not None
    module.name_unnamed_globals()
    assembly = StringIO()
    context = cg_test.CGContext(
        asm_out=assembly, symbol_names=global_symbol_names(module.globals)
    )
    number = 0
    for function in module.functions:
        if function:
            cg_test.cg_function(context, function, number)
            number += 1
    return assembly.getvalue()


@pytest.mark.parametrize(
    "path",
    [
        "mir/split_condition_edges.ll",  # selection enters blocks by them
        "x86/loops/lsr_preheader_constants.ll",  # joins break ties by them
        "x86/regalloc/spill_branch.ll",
        "x86/calls/invoke.ll",
    ],
)
def test_order_of_incoming_edges(path: str, monkeypatch: pytest.MonkeyPatch) -> None:
    expected = _compile(path)
    monkeypatch.setattr(cg_test, "check_mir", _reverse_edges)
    assert _compile(path) == expected
