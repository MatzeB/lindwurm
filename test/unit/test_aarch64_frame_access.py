"""Stack accesses of frame lowering at offsets the scaled form cannot
encode: no multiple of the width, as a Q part of a Darwin unnamed block
packed at eight, or beyond the scaled range."""

from __future__ import annotations

from io import StringIO
from typing import cast

import pytest

from aarch64.frame import _access, far_offset
from aarch64.gen import registers as r
from aarch64.operands import Displacement
from aarch64.parse import parse_mir
from ir.ir import Operation

SOURCE = """target triple = "arm64-apple-macosx14"
target datalayout = "e-m:o-i64:64-i128:128-n32:64-S128"
a = import aarch64
func @f scheduled registers_assigned {
  ^entry(%0:state, %sp:a.sp, %q:a.q0, %x:a.x0, %lr:a.lr):
    a.RET %lr:a.lr
    > ^exit %0, %lr
  ^exit(%1:state, %2:a.lr):
}
"""


def _lowered(offset: int, fp: bool, store: bool) -> list[Operation]:
    module = parse_mir(StringIO(SOURCE))
    entry = module.functions[0].entry()
    state, sp, q, x = entry.arguments[:4]
    reg, value = (r.R_Q0, q) if fp else (r.R_X0, x)
    ops: list[Operation] = []
    _access(
        ops,
        entry,
        sp,
        state,
        offset,
        (reg,),
        {reg: value} if store else None,
        16 if fp else 8,
        r.R_X16,
    )
    return ops


@pytest.mark.parametrize("store", [True, False])
@pytest.mark.parametrize(
    ("fp", "offset", "names", "final"),
    [
        (True, 56, ("STURQi",), 56),
        (True, 255, ("STURQi",), 255),
        (True, 256, ("STRQui",), 256),
        (True, 264, ("ADDXri", "STRQui"), 0),
        (True, 4104, ("ADDXri", "ADDXri", "STRQui"), 0),
        (False, 60, ("STURXi",), 60),
        (False, 255, ("STURXi",), 255),
        (False, 256, ("STRXui",), 256),
        (False, 260, ("ADDXri", "STRXui"), 0),
        (False, 4100, ("ADDXri", "ADDXri", "STRXui"), 0),
    ],
)
def test_misaligned_offsets(
    fp: bool, offset: int, names: tuple[str, ...], final: int, store: bool
) -> None:
    """An offset that is no multiple of the width takes the unscaled form
    up to 255 and an address in X16 beyond; a multiple keeps the scaled
    form."""
    ops = _lowered(offset, fp, store)
    if not store:
        names = (*names[:-1], names[-1].replace("STR", "LDR").replace("STU", "LDU"))
    assert tuple(op.name.name for op in ops) == names
    assert cast(Displacement, ops[-1].properties).offset == final


def test_misaligned_pair_asserts() -> None:
    module = parse_mir(StringIO(SOURCE))
    entry = module.functions[0].entry()
    state, sp, _, x = entry.arguments[:4]
    with pytest.raises(AssertionError, match="paired stack access at offset 12"):
        _access([], entry, sp, state, 12, (r.R_X0, r.R_X1), {r.R_X0: x, r.R_X1: x})


@pytest.mark.parametrize(
    ("offset", "width", "far"),
    [
        (56, 16, False),
        (255, 16, False),
        (264, 16, True),
        (4096 * 16 - 16, 16, False),
        (4096 * 16, 16, True),
        (-8, 16, False),
        (24, 24, False),
    ],
)
def test_far_offset(offset: int, width: int, far: bool) -> None:
    assert far_offset(offset, width) is far
