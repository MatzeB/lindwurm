"""`"zero-call-used-regs"` on AArch64 (aarch64/zero_call_used_regs.py):
the kinds llc would clear SVE predicate registers under are refused, X18
stays where the platform reserves it, and unknown kinds are refused.
test/aarch64/zero_call_used_regs_asm.mi has the registers of each kind."""

from __future__ import annotations

import re
from io import StringIO

import pytest

from aarch64.driver import AARCH64_DRIVER
from aarch64.passes import AArch64Options
from aarch64.policy import UnsupportedAttributeError
from llvm_parse.parser import parse
from mir.targets import resolve_target
from passes.driver import CGContext, cg_function

LINUX = "aarch64-unknown-linux-gnu"
DARWIN = "arm64-apple-macosx14.0.0"


def _compile(kind: str, triple: str = LINUX, extra: str = "") -> str:
    source = f"""\
target triple = "{triple}"

define i64 @f(i64 %a) #0 {{
  ret i64 %a
}}

attributes #0 = {{ "zero-call-used-regs"="{kind}" {extra} }}
"""
    module = parse(StringIO(source), resolve_target=resolve_target)
    assert module is not None
    output = StringIO()
    ctx = CGContext(output, {}, target=AARCH64_DRIVER, options=AArch64Options())
    cg_function(ctx, module.functions[0], 0)
    return output.getvalue()


def _zeroed(asm: str) -> list[str]:
    return re.findall(r"movz\s+(x\d+), #0|movi\s+(v\d+)\.2d", asm)


@pytest.mark.parametrize("kind", ["all", "all-arg"])
def test_predicates_refused_with_sve(kind: str) -> None:
    # The default CPU, Neoverse V2, has SVE.
    with pytest.raises(UnsupportedAttributeError, match="zero-call-used-regs"):
        _compile(kind)


def test_vectors_refused_without_neon() -> None:
    with pytest.raises(UnsupportedAttributeError, match="zero-call-used-regs"):
        _compile("used", extra='"target-features"="-neon"')


@pytest.mark.parametrize("kind", ["used", "used-arg", "all-gpr", "all-gpr-arg"])
def test_sve_kinds_accepted(kind: str) -> None:
    _compile(kind)


def test_unknown_kind_refused() -> None:
    with pytest.raises(UnsupportedAttributeError, match="zero-call-used-regs"):
        _compile("some")


@pytest.mark.parametrize(
    ("triple", "extra", "x18"),
    [
        (LINUX, "", True),
        (LINUX, '"target-features"="+reserve-x18"', False),
        (DARWIN, "", False),
    ],
)
def test_reserved_x18_stays(triple: str, extra: str, x18: bool) -> None:
    asm = _compile("all-gpr", triple, extra)
    assert ("movz\tx18, #0" in asm) is x18, asm
    # X1 to X17: X0 holds the result.
    assert len(_zeroed(asm)) == 17 + x18
