"""Boundary-value execution checks for packed min/max and shuffle reductions."""

from __future__ import annotations

import ctypes
import platform
import random
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

import pytest

INPUT = Path(__file__).parents[1] / "x86/vector/packed_minmax.ll"


@pytest.fixture(scope="module", params=["llpc", "llvm"])
def minmax_library(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    if "avx2" not in Path("/proc/cpuinfo").read_text(encoding="utf-8"):
        pytest.skip("execution cases include AVX2")
    source = INPUT.read_text() + INPUT.with_name("saturating_truncate.ll").read_text()
    # Both independent LLVM inputs declare the same overloads.
    declarations: set[str] = set()
    lines = []
    for line in source.splitlines():
        if line.startswith("declare "):
            if line in declarations:
                continue
            declarations.add(line)
        lines.append(line)
    source = "\n".join(lines) + "\n"
    directory = tmp_path_factory.mktemp("packed-minmax")
    llvm_input = directory / "minmax.ll"
    llvm_input.write_text(source)
    assembly = directory / "minmax.s"
    if request.param == "llvm":
        clang = shutil.which("clang")
        if clang is None:
            pytest.skip("differential check requires clang")
        subprocess.run(
            [clang, "-O2", "-S", "-x", "ir", str(llvm_input), "-o", str(assembly)],
            check=True,
            capture_output=True,
        )
    else:
        subprocess.run(
            [
                sys.executable,
                str(INPUT.parents[3] / "cg_test.py"),
                str(llvm_input),
                "--check-regalloc",
                "-o",
                str(assembly),
            ],
            check=True,
            capture_output=True,
        )
    library = directory / "minmax.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(library))


@pytest.mark.parametrize(
    "name", re.findall(r"define (?:void|i\d+) @(\w+)", INPUT.read_text())
)
def test_minmax(minmax_library: ctypes.CDLL, name: str) -> None:
    match = re.fullmatch(r"(reduce_)?(smin|smax|umin|umax)_(\d+)i(\d+)", name)
    assert match is not None
    reduction, kind, lanes_text, width_text = match.groups()
    lanes, width = int(lanes_text), int(width_text)
    mask = (1 << width) - 1
    sign = 1 << (width - 1)
    values = [0, 1, sign - 1, sign, sign + 1, mask - 1, mask]
    rng = random.Random(17)  # noqa: S311 - deterministic test data
    function = getattr(minmax_library, name)
    function.argtypes = [ctypes.c_void_p] * (1 if reduction else 3)
    function.restype = ctypes.c_uint64 if reduction else None
    fmt = "<" + {8: "B", 16: "H", 32: "I", 64: "Q"}[width] * lanes
    for trial in range(64):
        a = [
            values[(trial + i) % len(values)] if trial < 7 else rng.getrandbits(width)
            for i in range(lanes)
        ]
        b = [
            values[(trial + 2 * i + 1) % len(values)]
            if trial < 7
            else rng.getrandbits(width)
            for i in range(lanes)
        ]
        first = ctypes.create_string_buffer(b"!" + struct.pack(fmt, *a))
        second = ctypes.create_string_buffer(b"!" + struct.pack(fmt, *b))
        if kind.startswith("s"):
            a = [x - (1 << width) if x & sign else x for x in a]
            b = [x - (1 << width) if x & sign else x for x in b]
        choose = min if kind.endswith("min") else max
        if reduction:
            assert function(ctypes.byref(first, 1)) & mask == choose(a) & mask
        else:
            size = lanes * width // 8
            out = ctypes.create_string_buffer(b"!" * (size + 3))
            function(
                ctypes.byref(first, 1), ctypes.byref(second, 1), ctypes.byref(out, 1)
            )
            assert out.raw[:1] == b"!" and out.raw[size + 1 : size + 3] == b"!!"
            expected = [choose(x, y) & mask for x, y in zip(a, b, strict=True)]
            assert out.raw[1 : size + 1] == struct.pack(fmt, *expected)


@pytest.mark.parametrize(
    "lanes,mode",
    [
        (lanes, mode)
        for lanes in (4, 8, 16)
        for mode in (
            "normal",
            "reversed",
            "tight_low",
            "tight_high",
            "loose_low",
            "loose_high",
        )
    ]
    + [(lanes, "sse2") for lanes in (1, 2, 3, 4, 5, 8)],
)
def test_saturating_truncate(
    minmax_library: ctypes.CDLL, lanes: int, mode: str
) -> None:
    low = {"tight_low": -32767, "loose_low": -32769}.get(mode, -32768)
    high = {"tight_high": 32766, "loose_high": 32768}.get(mode, 32767)
    values = [
        -2147483648,
        -32769,
        -32768,
        -32767,
        -1,
        0,
        1,
        32766,
        32767,
        32768,
        2147483647,
    ]
    function = getattr(minmax_library, f"clamp_{mode}_{lanes}")
    function.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    function.restype = None
    for trial in range(32):
        numbers = [values[(trial + i) % len(values)] for i in range(lanes)]
        first = ctypes.create_string_buffer(
            b"!" + struct.pack("<" + "i" * lanes, *numbers)
        )
        out = ctypes.create_string_buffer(b"!" * (lanes * 2 + 3))
        function(ctypes.byref(first, 1), ctypes.byref(out, 1))
        expected = struct.pack(
            "<" + "H" * lanes, *(min(high, max(low, x)) & 65535 for x in numbers)
        )
        assert out.raw[1 : lanes * 2 + 1] == expected
        assert out.raw[:1] == b"!" and out.raw[lanes * 2 + 1 : lanes * 2 + 3] == b"!!"


def test_escaping_clamp(minmax_library: ctypes.CDLL) -> None:
    values = [-2147483648, -32769, 32768, 2147483647]
    first = (ctypes.c_int32 * 4)(*values)
    narrowed = (ctypes.c_int16 * 4)()
    extra = (ctypes.c_int32 * 4)()
    function = minmax_library.clamp_escape_4
    function.argtypes = [ctypes.c_void_p] * 3
    function.restype = None
    function(first, narrowed, extra)
    assert list(extra) == [max(-32768, x) for x in values]
    assert list(narrowed) == [min(32767, max(-32768, x)) for x in values]
