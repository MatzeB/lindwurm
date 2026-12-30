"""Verification rejects an NZCV overwrite after every scheduled transform."""

from __future__ import annotations

from copy import copy
from functools import partial
from io import StringIO

import pytest

from aarch64.driver import AARCH64_DRIVER, AArch64Options
from aarch64.flags import reuse_aarch64_flags
from aarch64.frame import lower_aarch64_frame
from aarch64.gen import instructions as i
from aarch64.moves import expand_aarch64_moves
from aarch64.regalloc import aarch64_allocate_registers
from ir.ir import Operation
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mioperation import add_mi_operand, operand_constraints
from mir.targets import resolve_target
from passes.driver import CGContext, cg_function
from passes.run import PassRunContext, pass_name
from scheduler.block_layout import layout_blocks
from scheduler.edge_moves import hoist_edge_moves

_SOURCE = """target triple = "aarch64-unknown-linux-gnu"
define i32 @f(i32 %x, i32 %y) {
  %d = sub i32 %x, %y
  %cmp = icmp slt i32 %d, 0
  %r = select i1 %cmp, i32 %d, i32 %x
  ret i32 %r
}
"""


def _overwrite(stage: str, _ctx: PassRunContext, name: str, value: object) -> None:
    if name != stage:
        return
    assert isinstance(value, MIFunction)
    block = value.entry()
    sub = next(op for op in block if op.name is i.I_SUBSWrs)
    extra = Operation(i.I_SUBSWrs, block, i.SUBSWrsProperties(0))
    for operand, constraint in zip(sub.operands, operand_constraints(sub), strict=True):
        assert constraint is not None
        add_mi_operand(extra, copy(constraint), operand.value)
    for result in sub.results:
        extra.add_result(copy(result.type))
    block.operations.insert(block.operations.index(sub) + 1, extra)


@pytest.mark.parametrize(
    "stage",
    [
        pass_name(fn)
        for fn in (
            reuse_aarch64_flags,
            aarch64_allocate_registers,
            hoist_edge_moves,
            expand_aarch64_moves,
            lower_aarch64_frame,
            layout_blocks,
        )
    ],
)
def test_overwritten_flags(stage: str, monkeypatch: pytest.MonkeyPatch) -> None:
    errors = StringIO()
    monkeypatch.setattr("ir.verify.stderr", errors)
    module = parse(StringIO(_SOURCE), resolve_target=resolve_target)
    assert module is not None
    ctx = CGContext(
        StringIO(),
        {},
        target=AARCH64_DRIVER,
        options=AArch64Options(),
        verify_each=True,
    )
    ctx.pass_context.hooks_after.insert(0, partial(_overwrite, stage))
    with pytest.raises(SystemExit, match="1"):
        cg_function(ctx, module.functions[0], 0)
    error = errors.getvalue()
    assert stage in error and ("nzcv" in error.lower() or "cannot be copied" in error)
