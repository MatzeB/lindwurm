"""Execution checks for packed multiply idioms, including signed overflow."""

from __future__ import annotations

import ctypes
import platform
import random
import shutil
import struct
import subprocess
import sys
from pathlib import Path

import pytest

INPUT = Path(__file__).parents[1] / "x86/vector/multiply_idioms.ll"


@pytest.fixture(scope="module", params=["llpc", "llvm"])
def multiply_library(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    if "avx2" not in Path("/proc/cpuinfo").read_text(encoding="utf-8"):
        pytest.skip("execution cases include AVX2")
    directory = tmp_path_factory.mktemp("vector-multiply")
    assembly = directory / "multiply.s"
    if request.param == "llvm":
        clang = shutil.which("clang")
        if clang is None:
            pytest.skip("differential check requires clang")
        command = [clang, "-O2", "-S", "-x", "ir", str(INPUT), "-o", str(assembly)]
    else:
        command = [
            sys.executable,
            str(INPUT.parents[3] / "cg_test.py"),
            str(INPUT),
            "--check-regalloc",
            "-o",
            str(assembly),
        ]
    subprocess.run(command, check=True, capture_output=True)
    library = directory / "multiply.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(library))


@pytest.mark.parametrize(
    "name,lanes",
    [
        ("dot_sse2", 4),
        ("dot_avx2", 8),
        ("dot_commuted", 4),
        ("dot_unsigned", 4),
        ("dot_bad_lanes", 4),
        ("dot_split", 8),
        ("dot_escaping", 4),
    ],
)
def test_word_products(multiply_library: ctypes.CDLL, name: str, lanes: int) -> None:
    function = getattr(multiply_library, name)
    escaping = name == "dot_escaping"
    function.argtypes = [ctypes.c_void_p] * (4 if escaping else 3)
    function.restype = None
    rng = random.Random(29)  # noqa: S311 - deterministic test data
    edges = [-32768, -32767, -1, 0, 1, 32766, 32767]
    for trial in range(80):
        # The all-minus-32768 case must wrap to INT_MIN, not saturate.
        a = [
            edges[trial] if trial < len(edges) else rng.randrange(-32768, 32768)
            for _ in range(2 * lanes)
        ]
        b = [
            edges[trial] if trial < len(edges) else rng.randrange(-32768, 32768)
            for _ in range(2 * lanes)
        ]
        first = ctypes.create_string_buffer(
            b"!" + struct.pack("<" + "h" * (2 * lanes), *a)
        )
        second = ctypes.create_string_buffer(
            b"!" + struct.pack("<" + "h" * (2 * lanes), *b)
        )
        output = ctypes.create_string_buffer(b"!" * (4 * lanes + 3))
        extra = ctypes.create_string_buffer(b"!" * (4 * lanes + 3))
        args = [
            ctypes.byref(first, 1),
            ctypes.byref(second, 1),
            ctypes.byref(output, 1),
        ]
        if escaping:
            args.append(ctypes.byref(extra, 1))
        function(*args)
        if name == "dot_unsigned":
            a, b = [x & 65535 for x in a], [x & 65535 for x in b]
        even = [a[2 * i] * b[2 * i] for i in range(lanes)]
        expected = []
        for i in range(lanes):
            other = 2 * i + 1
            if name == "dot_bad_lanes" and i == lanes - 1:
                other -= 1
            expected.append((even[i] + a[2 * i + 1] * b[other]) & 0xFFFFFFFF)
        assert output.raw[1 : 4 * lanes + 1] == struct.pack(
            "<" + "I" * lanes, *expected
        )
        assert (
            output.raw[:1] == b"!"
            and output.raw[4 * lanes + 1 : 4 * lanes + 3] == b"!!"
        )
        if escaping:
            assert extra.raw[1 : 4 * lanes + 1] == struct.pack(
                "<" + "I" * lanes, *(x & 0xFFFFFFFF for x in even)
            )
