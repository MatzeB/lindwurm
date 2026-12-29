"""Odd-width predicates share the comparison legalization used by min/max."""

from __future__ import annotations

import ctypes
import operator
import platform
import shutil
import subprocess
from io import StringIO

import pytest

from llvm_parse.parser import parse
from passes.driver import cg_function
from x86.driver import context as x86_context

WIDTHS = (1, 7, 33, 63)
PREDICATES = {
    "eq": operator.eq,
    "ne": operator.ne,
    "sle": operator.le,
    "sge": operator.ge,
    "ule": operator.le,
    "uge": operator.ge,
}


@pytest.fixture(scope="module")
def comparison_library(tmp_path_factory: pytest.TempPathFactory) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    source = "".join(
        f"""
        define i32 @{pred}{bits}(i64 %x, i64 %y) {{
            %a = trunc i64 %x to i{bits}
            %b = trunc i64 %y to i{bits}
            %c = icmp {pred} i{bits} %a, %b
            %r = zext i1 %c to i32
            ret i32 %r
        }}
        """
        for bits in WIDTHS
        for pred in PREDICATES
    )
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        cg_function(x86_context(output, {}), function, number)
    directory = tmp_path_factory.mktemp("icmp")
    assembly, library = directory / "icmp.s", directory / "icmp.so"
    assembly.write_text(output.getvalue())
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(library))


@pytest.mark.parametrize("bits", WIDTHS)
@pytest.mark.parametrize("pred", PREDICATES)
def test_predicate(comparison_library: ctypes.CDLL, bits: int, pred: str) -> None:
    run = getattr(comparison_library, f"{pred}{bits}")
    run.argtypes, run.restype = [ctypes.c_uint64] * 2, ctypes.c_uint32
    high, mask = 1 << (bits - 1), (1 << bits) - 1
    values = (0, 1, high - 1, high, high + 1, mask)
    for a in values:
        for b in values:
            a, b = a & mask, b & mask
            lhs, rhs = (
                ((a ^ high) - high, (b ^ high) - high) if pred[0] == "s" else (a, b)
            )
            assert run(
                a | (0xAAAAAAAAAAAAAAAA & ~mask),
                b | (0x5555555555555555 & ~mask),
            ) == PREDICATES[pred](lhs, rhs)
