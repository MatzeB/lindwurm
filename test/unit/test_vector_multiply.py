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
    assemblies = []
    for source in (
        INPUT,
        INPUT.with_name("multiply_narrow.ll"),
        INPUT.with_name("insert_memory.ll"),
    ):
        assembly = directory / (source.stem + ".s")
        assemblies.append(str(assembly))
        if request.param == "llvm":
            clang = shutil.which("clang")
            if clang is None:
                pytest.skip("differential check requires clang")
            command = [clang, "-O2", "-S", "-x", "ir", str(source), "-o", str(assembly)]
        else:
            command = [
                sys.executable,
                str(INPUT.parents[3] / "cg_test.py"),
                str(source),
                "--check-regalloc",
                "-o",
                str(assembly),
            ]
        subprocess.run(command, check=True, capture_output=True)
    library = directory / "multiply.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", *assemblies, "-o", str(library)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(library))


@pytest.mark.parametrize(
    "name,lanes",
    [
        ("dot_sse2", 4),
        ("dot_avx2", 8),
        ("dot_avx128", 4),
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


@pytest.mark.parametrize(
    "name,lanes,width,casts,shift",
    [
        ("signed2", 2, 32, "ss", 0),
        ("signed4", 4, 32, "ss", 0),
        ("unsigned2", 2, 32, "uu", 0),
        ("unsigned4", 4, 32, "uu", 0),
        ("signed_sse2", 2, 32, "ss", 0),
        ("mixed", 2, 32, "su", 0),
        ("full", 2, 64, "uu", 0),
        ("shift48", 2, 64, "ss", 48),
        ("shift31", 2, 64, "ss", 31),
    ],
)
def test_qword_products(
    multiply_library: ctypes.CDLL,
    name: str,
    lanes: int,
    width: int,
    casts: str,
    shift: int,
) -> None:
    function = getattr(multiply_library, "qmul_" + name)
    function.argtypes = [ctypes.c_void_p] * 3
    function.restype = None
    rng = random.Random(31)  # noqa: S311 - deterministic test data
    mask = (1 << width) - 1
    edges = [0, 1, (1 << (width - 1)) - 1, 1 << (width - 1), mask - 1, mask]
    for trial in range(80):
        a = [
            edges[trial] if trial < len(edges) else rng.getrandbits(width)
            for _ in range(lanes)
        ]
        b = [
            edges[trial] if trial < len(edges) else rng.getrandbits(width)
            for _ in range(lanes)
        ]
        fmt = "<" + ("I" if width == 32 else "Q") * lanes
        first = ctypes.create_string_buffer(b"!" + struct.pack(fmt, *a))
        second = ctypes.create_string_buffer(b"!" + struct.pack(fmt, *b))
        output = ctypes.create_string_buffer(b"!" * (8 * lanes + 3))
        function(
            ctypes.byref(first, 1), ctypes.byref(second, 1), ctypes.byref(output, 1)
        )
        for values, cast in ((a, casts[0]), (b, casts[1])):
            for i, value in enumerate(values):
                if cast == "s" and value >> (width - 1):
                    value -= 1 << width
                values[i] = value >> shift
        expected = [(x * y) & ((1 << 64) - 1) for x, y in zip(a, b, strict=True)]
        assert output.raw[1 : 8 * lanes + 1] == struct.pack(
            "<" + "Q" * lanes, *expected
        )
        assert (
            output.raw[:1] == b"!"
            and output.raw[8 * lanes + 1 : 8 * lanes + 3] == b"!!"
        )


@pytest.mark.parametrize(
    "name,lanes",
    [
        ("aligned", 4),
        ("unaligned", 4),
        ("avx2", 8),
        ("avx128", 4),
        ("short", 2),
        ("volatile", 4),
    ],
)
def test_dword_memory_products(
    multiply_library: ctypes.CDLL, name: str, lanes: int
) -> None:
    function = getattr(multiply_library, "dmul_" + name)
    function.argtypes = [ctypes.c_void_p] * 3
    function.restype = None
    rng = random.Random(37)  # noqa: S311 - deterministic test data
    for _ in range(40):
        a, b = ([rng.getrandbits(32) for _ in range(lanes)] for _ in range(2))
        buffers = [ctypes.create_string_buffer(4 * lanes + 32) for _ in range(2)]
        pointers = []
        for buffer, values in zip(buffers, (a, b), strict=True):
            offset = (-ctypes.addressof(buffer)) % 16
            if name in ("unaligned", "avx2", "avx128"):
                offset += 1
            ctypes.memmove(
                ctypes.addressof(buffer) + offset,
                struct.pack("<" + "I" * lanes, *values),
                4 * lanes,
            )
            pointers.append(ctypes.byref(buffer, offset))
        output = ctypes.create_string_buffer(b"!" * (4 * lanes + 3))
        function(*pointers, ctypes.byref(output, 1))
        expected = [(x * y) & 0xFFFFFFFF for x, y in zip(a, b, strict=True)]
        assert output.raw[1 : 4 * lanes + 1] == struct.pack(
            "<" + "I" * lanes, *expected
        )
        assert (
            output.raw[:1] == b"!"
            and output.raw[4 * lanes + 1 : 4 * lanes + 3] == b"!!"
        )


@pytest.mark.parametrize(
    "name,width,index,undefined",
    [
        ("i8", 8, 5, False),
        ("i16", 16, 3, False),
        ("i32", 32, 2, False),
        ("i64lo", 64, 0, False),
        ("i64hi", 64, 1, False),
        ("f32", 32, 2, False),
        ("f64lo", 64, 0, False),
        ("f64hi", 64, 1, False),
        ("sse2_f64hi", 64, 1, False),
        ("undef32", 32, 0, True),
        ("undef32hi", 32, 2, True),
        ("undef64hi", 64, 1, True),
        ("undef8", 8, 0, True),
        ("undef16", 16, 0, True),
        ("volatile", 32, 1, False),
        ("barrier", 32, 1, False),
        ("shared", 32, 0, False),
        ("i32wide", 32, 6, False),
        ("f64wide", 64, 3, False),
    ],
)
def test_memory_inserts(
    multiply_library: ctypes.CDLL, name: str, width: int, index: int, undefined: bool
) -> None:
    function = getattr(multiply_library, "insert_" + name)
    function.argtypes = [ctypes.c_void_p] * 3
    function.restype = None
    rng = random.Random(41)  # noqa: S311 - deterministic test data
    size = 32 if name.endswith("wide") else 16
    for _ in range(40):
        original = rng.randbytes(size)
        scalar = rng.randbytes(width // 8)
        first = ctypes.create_string_buffer(b"!" + original)
        second = ctypes.create_string_buffer(b"!" + scalar)
        output = ctypes.create_string_buffer(b"!" * (size + 3))
        function(
            ctypes.byref(first, 1), ctypes.byref(second, 1), ctypes.byref(output, 1)
        )
        expected = bytearray(original)
        start, end = index * width // 8, (index + 1) * width // 8
        expected[start:end] = scalar
        if name == "shared":
            expected[12:16] = scalar
        if undefined:
            assert output.raw[1 + start : 1 + end] == scalar
        else:
            assert output.raw[1 : size + 1] == expected
        assert output.raw[:1] == b"!" and output.raw[size + 1 : size + 3] == b"!!"
        if name == "barrier":
            assert second.raw[1:5] == struct.pack("<I", 99)
