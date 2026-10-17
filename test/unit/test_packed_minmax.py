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
    directory = tmp_path_factory.mktemp("packed-minmax")
    assembly = directory / "minmax.s"
    if request.param == "llvm":
        clang = shutil.which("clang")
        if clang is None:
            pytest.skip("differential check requires clang")
        subprocess.run(
            [clang, "-O2", "-S", "-x", "ir", str(INPUT), "-o", str(assembly)],
            check=True,
            capture_output=True,
        )
    else:
        subprocess.run(
            [
                sys.executable,
                str(INPUT.parents[3] / "cg_test.py"),
                str(INPUT),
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
