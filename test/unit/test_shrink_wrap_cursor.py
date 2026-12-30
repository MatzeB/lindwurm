"""Exercise both frame-free and framed exits of the SQLite cursor reproducer."""

from __future__ import annotations

import ctypes
import platform
import shutil
import struct
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from llvm_parse.parser import parse
from passes.driver import cg_function
from x86.driver import context as x86_context

_STUBS = """
#include <stdint.h>
#include <stdlib.h>
int move_result, next_result, comparison, calls;
int sqlite3BtreeMoveto(void *tree, void *key, int64_t row, int flags, int *out) {
    if (tree != (void *)1234 || key || row != 5678 || flags) abort();
    ++calls;
    *out = comparison;
    return move_result;
}
int sqlite3BtreeNext(void *tree, int *out) {
    if (tree != (void *)1234 || *out != comparison) abort();
    ++calls;
    *out = 999;
    return next_result;
}
"""


@pytest.fixture(scope="module")
def cursor_library(tmp_path_factory: pytest.TempPathFactory) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    source = Path(__file__).parents[1] / "x86/frame_layout/shrink_wrap_cursor.ll"
    module = parse(StringIO(source.read_text()))
    assert module is not None
    output = StringIO()
    ctx = x86_context(output, {}, check_regalloc=True)
    for index, function in enumerate(f for f in module.functions if f.basic_blocks):
        cg_function(ctx, function, index)
    directory = tmp_path_factory.mktemp("cursor")
    assembly, stubs, library = (
        directory / name for name in ("cursor.s", "stubs.c", "cursor.so")
    )
    assembly.write_text(output.getvalue())
    stubs.write_text(_STUBS)
    subprocess.run(
        [cc, "-shared", "-fPIC", "-O2", str(assembly), str(stubs), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(library))


@pytest.mark.parametrize("deferred", [0, 1])
@pytest.mark.parametrize("move_result", [0, 7])
@pytest.mark.parametrize("next_result", [0, 11])
@pytest.mark.parametrize("comparison", [-1, 0, 1])
def test_cursor_exits(
    cursor_library: ctypes.CDLL,
    deferred: int,
    move_result: int,
    next_result: int,
    comparison: int,
) -> None:
    library = cursor_library
    for name, value in (
        ("move_result", move_result),
        ("next_result", next_result),
        ("comparison", comparison),
        ("calls", 0),
    ):
        ctypes.c_int.in_dll(library, name).value = value
    cache = ctypes.c_ubyte(1)
    data = bytearray(144)
    struct.pack_into("Q", data, 0, 1234)
    struct.pack_into("q", data, 16, -1)
    data[33], data[39] = 2, deferred
    struct.pack_into("q", data, 48, 5678)
    struct.pack_into("Q", data, 88, ctypes.addressof(cache))
    struct.pack_into("i", data, 136, 99)
    cursor = ctypes.create_string_buffer(bytes(data))
    run = library.sqlite3VdbeCursorMoveto
    run.argtypes, run.restype = [ctypes.c_void_p], ctypes.c_int
    result = run(cursor)
    expected = (
        0 if not deferred else move_result or (next_result if comparison < 0 else 0)
    )
    assert result == expected
    assert ctypes.c_int.in_dll(library, "calls").value == (
        0 if not deferred else 1 + int(not move_result and comparison < 0)
    )
    if deferred and not move_result:
        data[33] = int(comparison == 0)
        struct.pack_into("q", data, 16, 5678)
        assert cache.value == 0
        if not expected:
            data[39] = 0
            struct.pack_into("i", data, 136, 0)
    else:
        assert cache.value == 1
    assert cursor.raw[:144] == bytes(data)
