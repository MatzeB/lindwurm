"""Pipeline bindings preserve pass boundaries and full-pipeline occurrences."""

from __future__ import annotations

from dataclasses import dataclass, field
from io import StringIO

from passes.pipeline import Stage, number_stages, stage_specifiers
from passes.run import PassRunContext, pass_name, run_pass_transform


@dataclass(slots=True)
class PipelineState:
    value: list[str] = field(default_factory=list)
    prefix: str = "input:"


def _append(value: list[str], text: str, *, prefix: str = "") -> bool:
    value.append(prefix + text)
    return True


def _replace(value: list[str]) -> list[str]:
    return [*value, "replacement"]


def _transform(ctx: PassRunContext, state: PipelineState) -> None:
    state.value = run_pass_transform(ctx, _replace, state.value)


def test_stage_binds_current_state_and_keeps_hooked_input() -> None:
    state = PipelineState()
    original = state.value
    ctx = PassRunContext(print_out=StringIO())
    observed: list[object] = []
    ctx.hooks_after.append(lambda _ctx, _name, value: observed.append(value))
    stage = Stage(
        _append,
        lambda state: state.value,
        arguments=lambda state: (state.prefix,),
        keywords=lambda state: {"prefix": state.prefix},
    )
    stage.run(ctx, state)
    state.prefix = "next:"
    stage.run(ctx, state)
    assert state.value == ["input:input:", "next:next:"]
    assert all(value is original for value in observed)
    assert ctx.pass_index == 2


def test_custom_transform_reports_replacement_at_same_boundary() -> None:
    state = PipelineState()
    original = state.value
    observed: list[tuple[str, object]] = []
    ctx = PassRunContext()
    ctx.hooks_before.append(lambda _ctx, name, value: observed.append((name, value)))
    ctx.hooks_after.append(lambda _ctx, name, value: observed.append((name, value)))
    stage = Stage(_replace, lambda state: state.value, execute=_transform)
    stage.run(ctx, state)
    assert state.value == ["replacement"]
    assert state.value is not original
    assert observed[0][0] == observed[1][0] == stage.name
    assert observed[0][1] is original
    assert observed[1][1] is state.value
    assert ctx.pass_index == 1


def test_reordered_stages_retain_occurrences_and_distinct_bindings() -> None:
    first, second = number_stages(
        (
            Stage(_append, lambda state: state.value, arguments=lambda _s: ("early",)),
            Stage(
                _append,
                lambda state: state.value,
                arguments=lambda _s: ("late",),
                full_after=True,
            ),
        )
    )
    selected = (second, first)
    name = pass_name(_append)
    assert stage_specifiers(selected) == (f"{name}@2", name)
    assert not first.full_after
    assert second.full_after
    state = PipelineState()
    ctx = PassRunContext()
    for stage in selected:
        stage.run(ctx, state)
    assert state.value == ["late", "early"]
