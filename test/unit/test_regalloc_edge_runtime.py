"""Rotating spilled loop phis must keep their old instances on the backedge."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from llvm_parse.parser import parse
from passes.driver import cg_function
from x86.driver import context as x86_context


def test_rotating_spilled_phis(tmp_path: Path) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    with (
        Path(__file__).parents[1] / "x86/regalloc/regalloc_edge_rotation.ll"
    ).open() as source:
        module = parse(source)
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        if function.basic_blocks:
            cg_function(x86_context(output, {}, check_regalloc=True), function, number)
    assembly, library = tmp_path / "rotate.s", tmp_path / "rotate.so"
    assembly.write_text(output.getvalue())
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    loaded = ctypes.CDLL(str(library))
    rotate = loaded.rotate
    rotate.argtypes = [ctypes.POINTER(ctypes.c_uint64), ctypes.c_uint64]
    rotate.restype = ctypes.c_uint64
    mask = (1 << 64) - 1
    seeds = [(0x123456789ABCD * (i + 3) ** 3) & mask for i in range(20)]
    for iterations in (1, 2, 3, 7, 20, 31, 64):
        values = seeds.copy()
        for i in range(iterations - 1):
            values = [(values[0] + i) & mask, *values[:-1]]
        expected = sum((2 * i + 1) * value for i, value in enumerate(values)) & mask
        arguments = (ctypes.c_uint64 * len(seeds))(*seeds)
        assert rotate(arguments, iterations) == expected
