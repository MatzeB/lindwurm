"""Pass boundaries expose the correct IR for in-place and transforming passes."""

from __future__ import annotations

from io import StringIO

import pytest

from passes.run import (
    PassPipelineStopped,
    PassRunContext,
    pass_name,
    run_pass,
    run_pass_transform,
)


def test_extra_arguments_keep_pass_identity_and_hooked_ir() -> None:
    def append(values: list[int], number: int, *, count: int) -> None:
        values.extend([number] * count)

    def total(values: list[int], *, bias: int) -> int:
        return sum(values) + bias

    events: list[tuple[str, object]] = []

    def record(_ctx: PassRunContext, name: str, value: object) -> None:
        events.append((name, value))

    ctx = PassRunContext(hooks_after=[record], stop_after=pass_name(total))
    values: list[int] = []
    run_pass(ctx, append, values, 3, count=2)
    with pytest.raises(PassPipelineStopped) as stopped:
        run_pass_transform(ctx, total, values, bias=1)
    assert stopped.value.value == 7
    assert events == [(pass_name(append), [3, 3]), (pass_name(total), 7)]
    assert ctx.pass_index == 2


@pytest.mark.parametrize("all_passes", [False, True])
def test_in_place_pass_prints_mutations_and_ignores_return_value(
    all_passes: bool,
) -> None:
    def append(values: list[int]) -> bool:
        values.append(2)
        return True

    out = StringIO()
    assert pass_name(append) == f"{__name__}.{append.__qualname__}"
    selection = "*" if all_passes else pass_name(append)
    ctx = PassRunContext(
        print_out=out, print_before=[selection], print_after=[selection]
    )
    values = [1]
    assert run_pass(ctx, append, values) is None
    assert values == [1, 2]
    assert (
        out.getvalue() == f"// 0 Before {pass_name(append)}\n[1]\n"
        f"// 0 After {pass_name(append)}\n[1, 2]\n"
    )


def test_unnamed_callable_uses_repr_for_printing_hooks_and_stopping() -> None:
    class Append:
        __slots__ = ()

        def __call__(self, values: list[int]) -> None:
            values.append(2)

        def __repr__(self) -> str:
            return "Append(2)"

    function = Append()
    name = pass_name(function)
    assert name == repr(function)
    events: list[str] = []

    def record(_ctx: PassRunContext, name: str, _value: object) -> None:
        events.append(name)

    out = StringIO()
    ctx = PassRunContext(
        print_out=out,
        print_before=[name],
        print_after=[name],
        stop_after=name,
        hooks_before=[record],
        hooks_after=[record],
    )
    values = [1]
    with pytest.raises(PassPipelineStopped) as stopped:
        run_pass(ctx, function, values)
    assert stopped.value.value is values
    assert values == [1, 2]
    assert events == [name, name]
    assert (
        out.getvalue() == "// 0 Before Append(2)\n[1]\n// 0 After Append(2)\n[1, 2]\n"
    )


def test_static_method_pass_names_include_the_enclosing_type() -> None:
    class First:
        __slots__ = ()

        @staticmethod
        def run(value: int) -> int:
            return value + 1

    class Second:
        __slots__ = ()

        @staticmethod
        def run(value: int) -> int:
            return value + 2

    enclosing = test_static_method_pass_names_include_the_enclosing_type.__qualname__
    prefix = f"{__name__}.{enclosing}.<locals>"
    assert pass_name(First.run) == f"{prefix}.First.run"
    assert pass_name(Second.run) == f"{prefix}.Second.run"
    ctx = PassRunContext(stop_before=pass_name(Second.run))
    assert run_pass_transform(ctx, First.run, 1) == 2
    with pytest.raises(PassPipelineStopped) as stopped:
        run_pass_transform(ctx, Second.run, 2)
    assert stopped.value.value == 2


def test_transform_returns_and_prints_a_different_type() -> None:
    def lower(value: int) -> str:
        return f"lowered {value}"

    out = StringIO()
    ctx = PassRunContext(
        print_out=out, print_before=[pass_name(lower)], print_after=[pass_name(lower)]
    )
    assert run_pass_transform(ctx, lower, 42) == "lowered 42"
    assert (
        out.getvalue() == f"// 0 Before {pass_name(lower)}\n42\n"
        f"// 0 After {pass_name(lower)}\nlowered 42\n"
    )


@pytest.mark.parametrize("by_index", [False, True])
@pytest.mark.parametrize("transform", [False, True])
@pytest.mark.parametrize("before", [False, True])
def test_stops_carry_the_ir_at_the_requested_boundary(
    transform: bool, before: bool, by_index: bool
) -> None:
    initial: list[int] = []
    replacement = [9]

    def step(values: list[int]) -> list[int]:
        values.append(1)
        return replacement

    out = StringIO()
    ctx = PassRunContext(
        print_out=out,
        print_before=[pass_name(step)],
        print_after=[pass_name(step)],
        stop_before=pass_name(step) if before and not by_index else None,
        stop_after=pass_name(step) if not before and not by_index else None,
        stop_before_index=0 if before and by_index else None,
        stop_after_index=0 if not before and by_index else None,
    )
    with pytest.raises(PassPipelineStopped) as stopped:
        if transform:
            run_pass_transform(ctx, step, initial)
        else:
            run_pass(ctx, step, initial)

    assert ctx.pass_index == 1
    expected = initial if before or not transform else replacement
    assert stopped.value.value is expected
    if before:
        assert initial == []
        assert out.getvalue() == f"// 0 Before {pass_name(step)}\n[]\n"
    else:
        assert initial == [1]
        assert (
            out.getvalue() == f"// 0 Before {pass_name(step)}\n[]\n"
            f"// 0 After {pass_name(step)}\n{expected}\n"
        )


def test_transform_none_is_a_result_not_an_in_place_fallback() -> None:
    def discard(_value: int) -> None:
        pass

    out = StringIO()
    ctx = PassRunContext(print_out=out, print_after=[pass_name(discard)])
    assert run_pass_transform(ctx, discard, 42) is None
    assert out.getvalue() == f"// 0 After {pass_name(discard)}\nNone\n"
    ctx.stop_after = pass_name(discard)
    with pytest.raises(PassPipelineStopped) as stopped:
        run_pass_transform(ctx, discard, 42)
    assert stopped.value.value is None


@pytest.mark.parametrize("transform", [False, True])
def test_failed_pass_does_not_reach_after_boundary(transform: bool) -> None:
    error = ValueError("pass failed")

    def fail(values: list[int]) -> None:
        values.append(1)
        raise error

    out = StringIO()
    ctx = PassRunContext(
        print_out=out, print_after=[pass_name(fail)], stop_after=pass_name(fail)
    )
    values: list[int] = []
    with pytest.raises(ValueError) as failure:
        if transform:
            run_pass_transform(ctx, fail, values)
        else:
            run_pass(ctx, fail, values)
    assert ctx.pass_index == 1
    assert failure.value is error
    assert values == [1]
    assert out.getvalue() == ""


@pytest.mark.parametrize("before", [False, True])
def test_hooks_respect_stop_boundaries(before: bool) -> None:
    events: list[tuple[str, str, object]] = []

    def prepare(_ctx: PassRunContext, name: str, value: object) -> None:
        events.append(("before", name, value))

    def verify(_ctx: PassRunContext, name: str, value: object) -> None:
        events.append(("after", name, value))

    def report(_ctx: PassRunContext, name: str, value: object) -> None:
        events.append(("report", name, value))

    def lower(value: int) -> str:
        events.append(("run", pass_name(lower), value))
        return "result\n"

    out = StringIO()
    ctx = PassRunContext(
        print_out=out,
        stop_before=pass_name(lower) if before else None,
        stop_after=None if before else pass_name(lower),
        print_after=[pass_name(lower)],
        hooks_before=[prepare],
        hooks_after=[verify],
    )
    ctx.hooks_after.append(report)
    with pytest.raises(PassPipelineStopped):
        run_pass_transform(ctx, lower, 42)
    if before:
        assert events == []
        assert out.getvalue() == ""
    else:
        assert events == [
            ("before", pass_name(lower), 42),
            ("run", pass_name(lower), 42),
            ("after", pass_name(lower), "result\n"),
            ("report", pass_name(lower), "result\n"),
        ]
        assert out.getvalue() == f"// 0 After {pass_name(lower)}\nresult\n"


def test_after_hook_failure_prevents_printing_and_stopping() -> None:
    reports: list[object] = []

    def verify(_ctx: PassRunContext, _name: str, _value: object) -> None:
        raise ValueError("invalid result")

    def report(_ctx: PassRunContext, _name: str, value: object) -> None:
        reports.append(value)

    def lower(_value: int) -> str:
        return "invalid"

    out = StringIO()
    ctx = PassRunContext(
        print_out=out,
        stop_after=pass_name(lower),
        print_after=[pass_name(lower)],
        hooks_after=[verify, report],
    )
    with pytest.raises(ValueError, match="invalid result"):
        run_pass_transform(ctx, lower, 42)
    assert out.getvalue() == ""
    assert reports == []


def test_indexes_span_in_place_and_transforming_passes() -> None:
    events: list[int] = []

    def record(ctx: PassRunContext, _name: str, _value: object) -> None:
        events.append(ctx.pass_index)

    def append(values: list[int]) -> None:
        values.append(1)

    def total(values: list[int]) -> int:
        return sum(values)

    out = StringIO()
    ctx = PassRunContext(
        print_out=out,
        print_before_index=[1],
        print_after_index=[0, 2],
        hooks_before=[record],
        hooks_after=[record],
    )
    values: list[int] = []
    run_pass(ctx, append, values)
    run_pass(ctx, append, values)
    assert run_pass_transform(ctx, total, values) == 2
    assert ctx.pass_index == 3
    assert events == [0, 0, 1, 1, 2, 2]
    assert out.getvalue() == (
        f"// 0 After {pass_name(append)}\n[1]\n"
        f"// 1 Before {pass_name(append)}\n[1]\n"
        f"// 2 After {pass_name(total)}\n2\n"
    )
