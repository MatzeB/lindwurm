"""Generic vector intrinsics of scalable vectors reach the target's refusal.

The expansions of isel/vector_intrinsics.py take fixed vectors apart lane by
lane; a scalable operand or result leaves the call to the target, which
refuses the type. Both targets refuse rather than fail.
"""

from __future__ import annotations

from io import StringIO

import pytest

from aarch64.driver import AARCH64_DRIVER
from aarch64.passes import AArch64Options
from llvm_parse.parser import parse
from mir.targets import resolve_target
from passes.driver import CGContext, cg_function
from passes.refusal import RefusedInputError
from x86.driver import context as x86_context

# (result type, callee, arguments) of calls with scalable operands.
CALLS = [
    (
        "i32",
        "llvm.experimental.cttz.elts.i32.nxv16i1",
        "<vscale x 16 x i1> zeroinitializer, i1 true",
    ),
    (
        "float",
        "llvm.vector.reduce.fadd.nxv4f32",
        "float 0.0, <vscale x 4 x float> zeroinitializer",
    ),
    (
        "float",
        "llvm.vector.reduce.fmax.nxv4f32",
        "<vscale x 4 x float> zeroinitializer",
    ),
    ("i32", "llvm.vector.reduce.mul.nxv4i32", "<vscale x 4 x i32> zeroinitializer"),
    (
        "i32",
        "llvm.experimental.vector.extract.last.active.nxv4i32",
        "<vscale x 4 x i32> zeroinitializer, <vscale x 4 x i1> zeroinitializer, i32 7",
    ),
]

TRIPLES = ["aarch64-unknown-linux-gnu", "x86_64-unknown-linux-gnu"]


def _source(triple: str, result: str, callee: str, arguments: str) -> str:
    types = ", ".join(argument.rsplit(" ", 1)[0] for argument in arguments.split(", "))
    return f"""target triple = "{triple}"
define {result} @f() {{
  %r = call {result} @{callee}({arguments})
  ret {result} %r
}}
declare {result} @{callee}({types})
"""


def _compile(source: str, triple: str) -> None:
    module = parse(StringIO(source), resolve_target=resolve_target)
    assert module is not None
    output = StringIO()
    if triple.startswith("aarch64"):
        ctx = CGContext(output, {}, target=AARCH64_DRIVER, options=AArch64Options())
    else:
        ctx = x86_context(output, {})
    cg_function(ctx, module.functions[0], 0)


@pytest.mark.parametrize("triple", TRIPLES)
@pytest.mark.parametrize(("result", "callee", "arguments"), CALLS)
def test_scalable_intrinsic_refused(
    triple: str, result: str, callee: str, arguments: str
) -> None:
    with pytest.raises(RefusedInputError, match=r"scalable|vscale"):
        _compile(_source(triple, result, callee, arguments), triple)
