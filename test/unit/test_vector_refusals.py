"""Vector calls no target lowers are refused by name, not with an internal
error: the legalizer's refusal of a call with no lane-wise form, and the
scalar three-way compare that leaves vectors to others."""

from __future__ import annotations

import re
from io import StringIO

import pytest

from aarch64.driver import AARCH64_DRIVER
from aarch64.passes import AArch64Options
from llvm_parse.parser import parse
from mir.targets import resolve_target
from passes.driver import CGContext, cg_function
from passes.refusal import RefusedInputError
from x86.driver import context as x86_context

TRIPLES = ["aarch64-unknown-linux-gnu", "x86_64-unknown-linux-gnu"]

# (result type, callee, argument types) of calls with no lane-wise form,
# which x86 took apart lane by lane until it failed with an internal
# error; AArch64 refused them already.
CALLS = [
    ("<8 x i32>", "llvm.vector.interleave2.v8i32", ["<4 x i32>", "<4 x i32>"]),
    ("<4 x i1>", "llvm.get.active.lane.mask.v4i1.i64", ["i64", "i64"]),
    (
        "<16 x i1>",
        "llvm.experimental.vector.match.v16i8.v16i8",
        ["<16 x i8>", "<16 x i8>", "<16 x i1>"],
    ),
    (
        "<4 x i32>",
        "llvm.experimental.vector.compress.v4i32",
        ["<4 x i32>", "<4 x i1>", "<4 x i32>"],
    ),
    ("<4 x i32>", "llvm.masked.udiv.v4i32", ["<4 x i32>", "<4 x i32>", "<4 x i1>"]),
    (
        "<4 x float>",
        "llvm.vector.partial.reduce.fadd.v4f32.v8f32",
        ["<4 x float>", "<8 x float>"],
    ),
]


def _source(triple: str, result: str, callee: str, types: list[str]) -> str:
    """A call whose vector operands are loaded and whose result is stored,
    so that no boundary of the function refuses them first."""
    lines = []
    operands = []
    for n, typ in enumerate(types):
        if typ.endswith("x i1>"):
            # A mask is a compare of loaded bytes.
            lanes = typ.replace("i1>", "i8>")
            lines.append(f"  %w{n} = load {lanes}, ptr %p")
            lines.append(f"  %a{n} = icmp slt {lanes} %w{n}, zeroinitializer")
            operands.append(f"{typ} %a{n}")
        elif typ.startswith("<"):
            lines.append(f"  %a{n} = load {typ}, ptr %p")
            operands.append(f"{typ} %a{n}")
        else:
            operands.append(f"{typ} %i")
    lines.append(f"  %r = call {result} @{callee}({', '.join(operands)})")
    stored = result
    if result.endswith("x i1>"):
        stored = result.replace("i1>", "i8>")
        lines.append(f"  %s = sext {result} %r to {stored}")
    else:
        lines.append(f"  %s = bitcast {result} %r to {stored}")
    return f"""target triple = "{triple}"
define void @f(ptr %p, i64 %i) {{
{chr(10).join(lines)}
  store {stored} %s, ptr %p
  ret void
}}
declare {result} @{callee}({", ".join(types)})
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
@pytest.mark.parametrize(("result", "callee", "types"), CALLS)
def test_call_without_lanes_refused(
    triple: str, result: str, callee: str, types: list[str]
) -> None:
    # x86 names the intrinsic; AArch64 may refuse a type of it first.
    name = re.escape(callee) if triple.startswith("x86") else None
    with pytest.raises(RefusedInputError, match=name):
        _compile(_source(triple, result, callee, types), triple)


@pytest.mark.parametrize("triple", TRIPLES)
def test_scalable_three_way_compare_refused(triple: str) -> None:
    """The scalar expansion of scmp leaves a vector it does not take to the
    target, which refuses the scalable type."""
    typ = "<vscale x 4 x i32>"
    source = _source(triple, typ, "llvm.scmp.nxv4i32.nxv4i32", [typ, typ])
    with pytest.raises(RefusedInputError, match=r"scalable|vscale"):
        _compile(source, triple)
