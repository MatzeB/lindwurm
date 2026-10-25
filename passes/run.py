"""Run individual passes with optional printing and pipeline stop points.

run_pass() runs an in-place pass and prints or stops with its mutated input;
run_pass_transform() uses the returned value instead. Both print before stopping
when printing and stopping are requested at the same boundary. Printing uses
str(), so callers should install the appropriate IR string printers first.
hooks_before run only if the pass will execute; hooks_after run before printing
or stopping, so verification and reporting complete even at a stop-after point.
Hooks receive (context, pass_name, value) in registration order; an exception
aborts the remaining hooks and propagates to the caller. Pass indexes count
invocations across the context and advance after each invocation, including
stops and failures. See doc/passes.md for boundary ordering and usage.
"""

from __future__ import annotations

import sys
from collections.abc import Callable
from dataclasses import dataclass, field
from typing import Concatenate, Literal, TextIO

from mir.mifunction import MIFunction

type PreservedKind = Literal["All", "CFG"]


class PassPipelineStopped(Exception):  # noqa: N818
    """An intentional stop carrying the IR at the requested boundary."""

    def __init__(self, value: object) -> None:
        super().__init__("Pass pipeline stopped")
        self.value = value


def _default_out() -> TextIO:
    return sys.stderr


def pass_name(function: Callable[..., object]) -> str:
    """Return the module-qualified callable name, otherwise its repr."""
    name = getattr(function, "__qualname__", None)
    if not isinstance(name, str):
        return repr(function)
    return f"{function.__module__}.{name}"


@dataclass(slots=True)
class PassRunContext:
    print_out: TextIO = field(default_factory=_default_out)
    mir_imports_printed: bool = False
    # Current invocation index; advances on return, stop, or failure.
    pass_index: int = 0
    stop_before: str | None = None
    stop_after: str | None = None
    stop_before_index: int | None = None
    stop_after_index: int | None = None
    # "*" selects every pass for printing.
    print_before: list[str] = field(default_factory=list)
    print_after: list[str] = field(default_factory=list)
    print_before_index: list[int] = field(default_factory=list)
    print_after_index: list[int] = field(default_factory=list)
    # Hooks receive the context, pass name and IR, in registration order.
    hooks_before: list[Callable[[PassRunContext, str, object], None]] = field(
        default_factory=list
    )
    hooks_after: list[Callable[[PassRunContext, str, object], None]] = field(
        default_factory=list
    )


def _print_value(
    ctx: PassRunContext, index: int, when: str, pass_name: str, value: object
) -> None:
    if isinstance(value, MIFunction) and not ctx.mir_imports_printed:
        # A pass dump spans stages that may introduce the other dialect later.
        ctx.print_out.write("g = import generic\nx = import x86\n")
        ctx.mir_imports_printed = True
    ctx.print_out.write(f"// {index} {when} {pass_name}\n")
    text = str(value)
    ctx.print_out.write(text)
    if not text.endswith("\n"):
        ctx.print_out.write("\n")


def _prints(ctx: PassRunContext, index: int, name: str, after: bool) -> bool:
    names = ctx.print_after if after else ctx.print_before
    indexes = ctx.print_after_index if after else ctx.print_before_index
    return "*" in names or name in names or index in indexes


def _stops(ctx: PassRunContext, index: int, name: str, after: bool) -> bool:
    if after:
        return ctx.stop_after == name or ctx.stop_after_index == index
    return ctx.stop_before == name or ctx.stop_before_index == index


def boundary_selected(
    ctx: PassRunContext, index: int, name: str, *, after: bool
) -> bool:
    """Whether the IR at a boundary of invocation `index` of pass `name` is
    printed or stopped at, for a hook that only needs to act then."""
    return _prints(ctx, index, name, after) or _stops(ctx, index, name, after)


def _before_pass[TArg](
    ctx: PassRunContext, index: int, function: Callable[..., object], arg: TArg
) -> str:
    name = pass_name(function)
    if _prints(ctx, index, name, False):
        _print_value(ctx, index, "Before", name, arg)
    if _stops(ctx, index, name, False):
        raise PassPipelineStopped(value=arg)

    for hook in ctx.hooks_before:
        hook(ctx, name, arg)

    return name


def _after_pass(ctx: PassRunContext, index: int, pass_name: str, value: object) -> None:
    for hook in ctx.hooks_after:
        hook(ctx, pass_name, value)
    if _prints(ctx, index, pass_name, True):
        _print_value(ctx, index, "After", pass_name, value)
    if _stops(ctx, index, pass_name, True):
        raise PassPipelineStopped(value=value)


def run_pass[TArg, **P](
    ctx: PassRunContext,
    function: Callable[Concatenate[TArg, P], object],
    arg: TArg,
    *args: P.args,
    **kwargs: P.kwargs,
) -> None:
    """Run an in-place pass, ignoring its return value (such as a change flag).

    After-pass printing and stopping use arg, including the pass's mutations.
    Extra arguments configure the pass without changing its name or hooked IR.
    """
    index = ctx.pass_index
    try:
        pass_name = _before_pass(ctx, index, function, arg)
        function(arg, *args, **kwargs)
        _after_pass(ctx, index, pass_name, arg)
    finally:
        ctx.pass_index += 1


def run_named_pass(
    ctx: PassRunContext,
    named: Callable[..., object],
    arg: object,
    body: Callable[[], object],
) -> None:
    """Run `body` as the pass that `named` names, on `arg`, with its hooks
    and stop points: for a pass whose work is no call of `named` on `arg`,
    such as emission, which writes `arg` out."""
    index = ctx.pass_index
    try:
        pass_name = _before_pass(ctx, index, named, arg)
        body()
        _after_pass(ctx, index, pass_name, arg)
    finally:
        ctx.pass_index += 1


def run_pass_transform[TArg, TResult, **P](
    ctx: PassRunContext,
    function: Callable[Concatenate[TArg, P], TResult],
    arg: TArg,
    *args: P.args,
    **kwargs: P.kwargs,
) -> TResult:
    """Run a transforming pass and return its result, which may have a new type.

    After-pass printing and stopping use the result, even when it is None.
    """
    index = ctx.pass_index
    try:
        pass_name = _before_pass(ctx, index, function, arg)
        result = function(arg, *args, **kwargs)
        _after_pass(ctx, index, pass_name, result)
        return result
    finally:
        ctx.pass_index += 1
