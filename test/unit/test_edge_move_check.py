"""The second value-flow check catches a copy corrupted after allocation."""

from __future__ import annotations

from functools import partial
from io import StringIO

import pytest

from aarch64.driver import AARCH64_DRIVER, AArch64Options
from aarch64.regalloc import VALUE_FLOW
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.targets import resolve_target
from passes.driver import CGContext, cg_function
from passes.run import PassRunContext, pass_name
from regalloc.check import Move, ValueFlowHooks
from scheduler.edge_moves import hoist_edge_moves
from x86.driver import context as x86_context
from x86.regalloc import VALUE_FLOW_HOOKS

_SOURCE = """
define i64 @pick(i64 %a, i64 %b, i1 %cond) {
  br i1 %cond, label %left, label %right
left:
  ret i64 %a
right:
  ret i64 %b
}
"""


def _break_copy(
    hooks: ValueFlowHooks, _run: PassRunContext, name: str, value: object
) -> None:
    if name != pass_name(hoist_edge_moves):
        return
    assert isinstance(value, MIFunction)
    first, second = value.entry().arguments[1:3]
    for block in value.blocks:
        for op in block:
            if not isinstance(hooks.classify(op), Move):
                continue
            for operand in op.operands:
                if operand.value is second:
                    operand.set(first)
                    return
    pytest.fail("missing right-arm copy")


def _context(arch: str) -> tuple[CGContext, ValueFlowHooks]:
    if arch == "x86_64":
        return x86_context(StringIO(), {}, check_regalloc=True), VALUE_FLOW_HOOKS
    return CGContext(
        StringIO(),
        {},
        target=AARCH64_DRIVER,
        options=AArch64Options(check_regalloc=True),
    ), VALUE_FLOW


@pytest.mark.parametrize("arch", ["x86_64", "aarch64"])
@pytest.mark.parametrize("reparse", [False, True])
def test_wrong_edge_copy(
    arch: str, reparse: bool, capsys: pytest.CaptureFixture[str]
) -> None:
    source = StringIO(f'target triple = "{arch}-unknown-linux-gnu"\n' + _SOURCE)
    module = parse(source, resolve_target=resolve_target)
    assert module is not None
    ctx, hooks = _context(arch)
    if reparse:
        ctx.reparse_after = ("all",)
    # Between the MIR verifier and the value-flow observer.
    ctx.pass_context.hooks_after.insert(1, partial(_break_copy, hooks))
    with pytest.raises(SystemExit, match="1"):
        cg_function(ctx, module.functions[0], 0)
    error = capsys.readouterr().err
    assert (
        f"Value flow check failed after {pass_name(hoist_edge_moves)} in pick:" in error
    )
    assert "expected" in error


@pytest.mark.parametrize("arch", ["x86_64", "aarch64"])
def test_reparsed_spills_and_copies(arch: str) -> None:
    source = StringIO(
        f'target triple = "{arch}-unknown-linux-gnu"'
        + """
declare void @work()
define i64 @choose(i64 %a, i64 %b, i1 %c) {
  br i1 %c, label %call, label %out
call:
  call void @work()
  %sum = add i64 %a, %b
  br label %out
out:
  %r = phi i64 [ %sum, %call ], [ %b, %0 ]
  ret i64 %r
}
"""
    )
    module = parse(source, resolve_target=resolve_target)
    assert module is not None
    ctx, _ = _context(arch)
    ctx.reparse_after = ("all",)
    cg_function(ctx, module.functions[1], 1)
