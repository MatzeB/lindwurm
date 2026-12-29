"""isel/generic_rewrite.py's big-endian byte-composition widening.

Rewrites `sext i32 (compose N<4 bytes, top byte signed) to i64` into one
composition built directly at i64, dropping the i32 intermediate and its
final extend (SQLite's `sqlite3VdbeSerialGet`; see doc/isel.md). Correctness
hinges on exact bit patterns around negative (high-bit-set) bytes, so the
positive tests run the selected code natively rather than only inspecting
MIR shape.
"""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
import tempfile
from io import StringIO
from pathlib import Path

import pytest

from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_rewrite import rewrite_generic_mir
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from passes.driver import cg_function
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.driver import context as x86_context

_HEADER = ""


def _function(source: str, name: str = "f") -> MIFunction:
    module = parse(StringIO(_HEADER + source))
    assert module is not None
    function = next(f for f in module.functions if f.name == name)
    mir = llvm2mir(function)
    rewrite_generic_mir(mir)
    return mir


def _count(function: MIFunction, name: object) -> int:
    return sum(1 for block in function for op in block if op.name is name)


_TWO_BYTE = """
define i64 @f(ptr %p) {
  %b0 = load i8, ptr %p
  %b0.32 = sext i8 %b0 to i32
  %hi = shl nsw i32 %b0.32, 8
  %p1 = getelementptr i8, ptr %p, i64 1
  %b1 = load i8, ptr %p1
  %b1.32 = zext i8 %b1 to i32
  %v32 = or disjoint i32 %hi, %b1.32
  %v64 = sext i32 %v32 to i64
  ret i64 %v64
}
"""

_THREE_BYTE = """
define i64 @f(ptr %p) {
  %b0 = load i8, ptr %p
  %b0.32 = sext i8 %b0 to i32
  %hi = shl nsw i32 %b0.32, 16
  %p1 = getelementptr i8, ptr %p, i64 1
  %b1 = load i8, ptr %p1
  %b1.32 = zext i8 %b1 to i32
  %mid = shl nuw nsw i32 %b1.32, 8
  %hm = or disjoint i32 %hi, %mid
  %p2 = getelementptr i8, ptr %p, i64 2
  %b2 = load i8, ptr %p2
  %b2.32 = zext i8 %b2 to i32
  %v32 = or disjoint i32 %hm, %b2.32
  %v64 = sext i32 %v32 to i64
  ret i64 %v64
}
"""

# The 4-byte case: every byte zero-extended, sign only emerges from the
# final sext of the fully-packed i32. No headroom (top shift is 24); must
# not be rewritten, or a negative top byte would silently lose its sign in
# bits 32-63.
_FOUR_BYTE_NO_HEADROOM = """
define i64 @f(ptr %p) {
  %b0 = load i8, ptr %p
  %b0.32 = zext i8 %b0 to i32
  %hi = shl nuw i32 %b0.32, 24
  %p1 = getelementptr i8, ptr %p, i64 1
  %b1 = load i8, ptr %p1
  %b1.32 = zext i8 %b1 to i32
  %mid1 = shl nuw nsw i32 %b1.32, 16
  %p2 = getelementptr i8, ptr %p, i64 2
  %b2 = load i8, ptr %p2
  %b2.32 = zext i8 %b2 to i32
  %mid2 = shl nuw nsw i32 %b2.32, 8
  %p3 = getelementptr i8, ptr %p, i64 3
  %b3 = load i8, ptr %p3
  %b3.32 = zext i8 %b3 to i32
  %t1 = or disjoint i32 %hi, %mid1
  %t2 = or disjoint i32 %t1, %mid2
  %v32 = or disjoint i32 %t2, %b3.32
  %v64 = sext i32 %v32 to i64
  ret i64 %v64
}
"""

# Both bytes signed: not the SQLite idiom (only the top byte may be signed);
# must not be rewritten either.
_BOTH_SIGNED = """
define i64 @f(ptr %p) {
  %b0 = load i8, ptr %p
  %b0.32 = sext i8 %b0 to i32
  %hi = shl nsw i32 %b0.32, 8
  %p1 = getelementptr i8, ptr %p, i64 1
  %b1 = load i8, ptr %p1
  %b1.32 = sext i8 %b1 to i32
  %v32 = or disjoint i32 %hi, %b1.32
  %v64 = sext i32 %v32 to i64
  ret i64 %v64
}
"""


def _widths(function: MIFunction, name: object) -> list[int]:
    widths = []
    for block in function:
        for op in block:
            if op.name is not name:
                continue
            typ = g.value_type(op.results[0])
            assert isinstance(typ, IntegerType)
            widths.append(typ.bits)
    return widths


def test_two_and_three_byte_lose_the_i32_intermediate() -> None:
    for source in (_TWO_BYTE, _THREE_BYTE):
        function = _function(source)
        # One sign/zero-extend per byte, straight to i64: no outer sext left,
        # and no 32-bit Or/Shl in between.
        assert _count(function, ops.I_SExt) == 1
        assert set(_widths(function, ops.I_SExt)) == {64}
        assert 32 not in _widths(function, ops.I_Or) + _widths(function, ops.I_Shl)


def test_four_byte_and_mixed_signedness_are_left_alone() -> None:
    for source in (_FOUR_BYTE_NO_HEADROOM, _BOTH_SIGNED):
        function = _function(source)
        # The i32 composition and its outer i32->i64 sext both survive.
        assert 32 in _widths(function, ops.I_Or)
        assert 64 in _widths(function, ops.I_SExt)


def _run(source: str, values: bytes) -> int:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    module = parse(StringIO(_HEADER + source))
    assert module is not None
    function = next(f for f in module.functions if f.name == "f")
    output = StringIO()
    cg_function(x86_context(output, {}, check_regalloc=True), function, 0)
    with tempfile.TemporaryDirectory() as tmp:
        assembly = Path(tmp) / "f.s"
        library = Path(tmp) / "f.so"
        assembly.write_text(output.getvalue())
        subprocess.run(
            [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
            check=True,
            capture_output=True,
        )
        fn = ctypes.CDLL(str(library)).f
        fn.argtypes = [ctypes.c_char_p]
        fn.restype = ctypes.c_int64
        return fn(bytes(values))


@pytest.mark.parametrize(
    "top,rest",
    [(0x00, b"\x00\x00\x00"), (0x7F, b"\xff\x00\x00"), (0x80, b"\x00\x00\x00")],
)
def test_two_byte_value_matches_signed_decode(top: int, rest: bytes) -> None:
    got = _run(_TWO_BYTE, bytes([top]) + rest[:1])
    expected = ctypes.c_int16(top << 8 | rest[0]).value
    assert got == expected


@pytest.mark.parametrize(
    "top,b1,b2",
    [(0x00, 0x00, 0x00), (0x7F, 0xFF, 0xFF), (0x80, 0x00, 0x00), (0xFF, 0x00, 0x01)],
)
def test_three_byte_value_matches_signed_decode(top: int, b1: int, b2: int) -> None:
    got = _run(_THREE_BYTE, bytes([top, b1, b2]))
    raw = (top << 16) | (b1 << 8) | b2
    expected = raw - 0x1000000 if raw & 0x800000 else raw
    assert got == expected


def test_four_byte_value_still_matches_signed_decode() -> None:
    """Unaffected baseline: the untouched (no-headroom) path stays correct."""
    for top in (0x00, 0x7F, 0x80, 0xFF):
        got = _run(_FOUR_BYTE_NO_HEADROOM, bytes([top, 0x00, 0x00, 0x01]))
        raw = (top << 24) | 1
        expected = raw - 0x100000000 if raw & 0x80000000 else raw
        assert got == expected
