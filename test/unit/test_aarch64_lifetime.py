"""Lifetime markers of AArch64 allocas: selected in state order for frame
layout, as on x86 (isel/alloca_lifetime.py), and removed by frame
lowering."""

from __future__ import annotations

from io import StringIO

from aarch64.driver import AARCH64_DRIVER, AArch64Options
from aarch64.select import aarch64_select_instructions
from aarch64.stack import (
    LIFETIME_END,
    LIFETIME_MARKERS,
    LIFETIME_START,
    StackProperties,
)
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.targets import resolve_target
from passes.driver import CGContext, cg_function
from passes.run import PassRunContext, pass_name

HEADER = """target triple = "aarch64-unknown-linux-gnu"
declare void @use(ptr)
declare void @llvm.lifetime.start.p0(ptr)
declare void @llvm.lifetime.end.p0(ptr)
"""

# %a and %b have disjoint regions; %u has nothing but markers; %e escapes
# into a call before its region starts.
SOURCE = """define void @f() {
  %a = alloca [64 x i8], align 16
  %b = alloca [64 x i8], align 16
  %u = alloca i64
  %e = alloca i64
  call void @use(ptr %e)
  call void @llvm.lifetime.start.p0(ptr %e)
  call void @llvm.lifetime.start.p0(ptr %a)
  call void @use(ptr %a)
  call void @llvm.lifetime.end.p0(ptr %a)
  call void @llvm.lifetime.start.p0(ptr %b)
  call void @use(ptr %b)
  call void @llvm.lifetime.end.p0(ptr %b)
  call void @llvm.lifetime.start.p0(ptr %u)
  call void @llvm.lifetime.end.p0(ptr %u)
  call void @llvm.lifetime.end.p0(ptr %e)
  ret void
}
"""


def _compile(body: str, stop_after: str | None = None) -> tuple[str, list[MIFunction]]:
    module = parse(StringIO(HEADER + body), resolve_target=resolve_target)
    assert module is not None
    captured: list[MIFunction] = []
    run_ctx = PassRunContext(stop_after=stop_after)

    def capture(_ctx: PassRunContext, name: str, value: object) -> None:
        if name == stop_after:
            assert isinstance(value, MIFunction)
            captured.append(value)

    run_ctx.hooks_after.append(capture)
    out = StringIO()
    ctx = CGContext(
        out,
        {},
        target=AARCH64_DRIVER,
        options=AArch64Options(check_regalloc=True),
        pass_context=run_ctx,
        verify_each=True,
        reparse_after=("all",),
        check_reparse=True,
    )
    index = next(k for k, fn in enumerate(module.functions) if fn.name == "f")
    cg_function(ctx, module.functions[index], index)
    return out.getvalue(), captured


def test_markers_of_whole_allocas_are_selected() -> None:
    _, (function,) = _compile(SOURCE, pass_name(aarch64_select_instructions))
    markers = [
        op
        for block in function.blocks
        for op in block.operations
        if op.name in LIFETIME_MARKERS
    ]
    starts = [op for op in markers if op.name is LIFETIME_START]
    ends = [op for op in markers if op.name is LIFETIME_END]
    # %u has no storage left; %a, %b and %e keep theirs.
    assert len(starts) == len(ends) == 3
    slots = {op.props(StackProperties).slot for op in markers}
    assert len(slots) == 3
    assert all(slot in function.stack_objects for slot in slots)
    scoped = sorted(slot.lifetime_scoped for slot in slots)
    # %e is used before its region starts: no proof.
    assert scoped == [False, True, True]


def test_markers_leave_no_code() -> None:
    plain = "\n".join(
        line for line in SOURCE.splitlines() if "llvm.lifetime" not in line
    )
    marked, _ = _compile(SOURCE)
    unmarked, _ = _compile(plain + "\n")
    assert "LIFETIME" not in marked
    assert marked == unmarked
