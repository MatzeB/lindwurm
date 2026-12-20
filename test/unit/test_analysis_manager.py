"""Analysis lifetime, dynamic dependencies and pass boundaries."""

from __future__ import annotations

import pytest

from passes.analysis import CFG, AnalysisManager, analysis
from passes.run import PassRunContext, managed_pass, run_pass, run_pass_transform

type IR = list[int]
type Manager = AnalysisManager[IR]


def _compare(_function: IR, old: int, new: int) -> str | None:
    return None if old == new else "changed"


@analysis(compare=_compare, preserved_by=(CFG,))
def _size(function: IR, _am: Manager) -> int:
    return len(function)


@analysis(compare=_compare)
def _scaled(_function: IR, am: Manager, factor: int) -> int:
    if not factor:
        return 0
    size = am.get_cached_analysis(_size)
    return factor * (am.get_analysis(_size) if size is None else size)


@analysis(compare=_compare)
def _other(_function: IR, am: Manager) -> int:
    return am.get_analysis(_scaled, 2)


@analysis(compare=_compare)
def _cycle(_function: IR, am: Manager) -> int:
    return am.get_analysis(_cycle)


@managed_pass
def _keep(_function: IR, *, am: Manager | None = None) -> None:
    assert am is not None
    am.mark_cfg_analyses_preserved()
    am.mark_analyses_preserved(_scaled, _other)


@managed_pass
def _change(function: IR, *, am: Manager | None = None) -> None:
    assert am is not None
    function.append(1)
    am.mark_analyses_preserved(_scaled, _other)


def test_nested_queries() -> None:
    ctx = PassRunContext()
    function = [1]
    am = ctx.analyses(function)
    assert am.get_cached_analysis(_scaled, 0) is None
    assert am.get_analysis(_size) == 1
    assert am.get_analysis(_scaled, 0) == 0
    assert am.get_analysis(_other) == 2
    assert am.get_cached_analysis(_scaled, 2) == 2
    assert ctx.analyses([1]).get_cached_analysis(_size) is None
    run_pass(ctx, _keep, function)
    assert ctx.analyses(function).get_cached_analysis(_other) == 2
    run_pass(ctx, _change, function)
    am = ctx.analyses(function)
    assert am.get_cached_analysis(_other) is None
    assert am.get_cached_analysis(_scaled, 2) is None
    assert am.get_cached_analysis(_scaled, 0) == 0
    assert am.get_analysis(_other) == 4


def test_failure_and_invalidation() -> None:
    am = AnalysisManager([1])
    with pytest.raises(RuntimeError, match=r"Analysis cycle.*_cycle.*_cycle"):
        am.get_analysis(_cycle)
    assert am.get_cached_analysis(_cycle) is None
    assert am.get_analysis(_other) == 2
    am.mark_all_analyses_preserved()
    am.invalidate_all()
    assert am.get_cached_analysis(_other) is None
    am.finish()
    with pytest.raises(RuntimeError, match="after pass"):
        am.get_analysis(_size)


def _unmarked(function: IR) -> None:
    function.reverse()


def _copy(function: IR) -> IR:
    return function.copy()


def test_unmarked_and_replaced() -> None:
    ctx = PassRunContext()
    function = [1]
    ctx.analyses(function).get_analysis(_size)
    run_pass(ctx, _unmarked, function)
    assert ctx.analyses(function).get_cached_analysis(_size) is None
    ctx.analyses(function).get_analysis(_size)
    result = run_pass_transform(ctx, _copy, function)
    assert ctx.analyses(result).get_cached_analysis(_size) is None
    assert ctx.analyses(function).get_cached_analysis(_size) is None


@managed_pass
def _fail(function: IR, *, am: Manager | None = None) -> None:
    assert am is not None
    am.mark_all_analyses_preserved()
    function.append(1)
    raise ValueError("failed pass")


def test_failed_pass_drops_marked_results() -> None:
    ctx = PassRunContext()
    function = [1]
    ctx.analyses(function).get_analysis(_size)
    with pytest.raises(ValueError, match="failed pass"):
        run_pass(ctx, _fail, function)
    assert ctx.analyses(function).get_cached_analysis(_size) is None


def test_audit_replays_parameters_and_keeps_the_live_cache() -> None:
    function = [1]
    am = AnalysisManager(function)
    am.get_analysis(_other)
    am.get_analysis(_scaled, 3)
    fresh = AnalysisManager(function)
    assert am.audit(fresh) is None
    assert fresh.get_cached_analysis(_other) == 2
    assert fresh.get_cached_analysis(_scaled, 3) == 3
    function.append(2)
    assert am.audit(AnalysisManager(function)) is not None
    assert am.get_cached_analysis(_size) == 1
