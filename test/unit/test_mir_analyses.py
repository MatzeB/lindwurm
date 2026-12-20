"""Exercise the full audit on cached MIR graph snapshots."""

from __future__ import annotations

import pytest

from ir.ir import Block
from ir.mutate import split_edge
from mir.analyses import branch_probabilities, frequencies, loops, preserve_flow
from mir.mifunction import MIFunction, set_successor_probabilities
from passes.analysis import AnalysisManager
from passes.run import PassRunContext


def _graph(*edges: tuple[int, ...]) -> MIFunction:
    function = MIFunction(container=None)
    blocks = function.blocks
    blocks.extend(Block(parent=function) for _ in edges)
    for block, targets in zip(blocks, edges, strict=True):
        for target in targets:
            block.add_successor(blocks[target])
    return function


@pytest.mark.parametrize(
    "graph",
    [
        ((1, 1), (2,), ()),
        ((1, 2), (2, 3), (1, 3), ()),
        ((1,), (1,), ()),
    ],
)
def test_audit_graphs(graph: tuple[tuple[int, ...], ...]) -> None:
    function = _graph(*graph)
    ctx = PassRunContext()
    am = ctx.analyses(function)
    result = am.get_analysis(frequencies)
    preserve_flow(am)
    am.finish()
    am = ctx.analyses(function)
    assert am.get_cached_analysis(frequencies) is result
    assert am.audit(AnalysisManager(function)) is None
    split_edge(function, function.entry().outs[0])
    diff = am.audit(AnalysisManager(function))
    assert diff and "loops" in diff


def test_profile_edit_keeps_only_cfg() -> None:
    function = _graph((1, 2), (2,), ())
    ctx = PassRunContext()
    am = ctx.analyses(function)
    am.get_analysis(frequencies)
    set_successor_probabilities(function.entry(), (0x60000000, 0x20000000))
    diff = am.audit(AnalysisManager(function))
    assert diff and "probability[0]" in diff
    am.mark_cfg_analyses_preserved()
    am.mark_analyses_preserved(frequencies)
    am.finish()
    am = ctx.analyses(function)
    assert am.get_cached_analysis(loops) is not None
    assert am.get_cached_analysis(branch_probabilities) is None
    assert am.get_cached_analysis(frequencies) is None
    assert am.get_analysis(frequencies).frequency(function.blocks[1]) == 0.75


def test_raw_float_and_domain() -> None:
    function = _graph((1,), (), ())
    am = AnalysisManager(function)
    result = am.get_analysis(frequencies)
    entry = function.entry()
    result.frequencies[entry] = 1.0000000000000002
    diff = am.audit(AnalysisManager(function))
    assert diff and "frequency" in diff
    result.frequencies[entry] = 1.0
    result.frequencies[function.exit()] = 0.0
    diff = am.audit(AnalysisManager(function))
    assert diff and "length" in diff
