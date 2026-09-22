"""Spilled phi permutations must preserve each lane, not merely their sum."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from cg_test import CGContext, cg_function
from llvm_parse.parser import parse


def _rotation_source(ty: str, offset: int) -> str:
    count = 20
    add = "fadd" if ty == "double" else "add"
    mul = "fmul" if ty == "double" else "mul"
    source = f"define {ty} @rotate_{ty}_{offset}(ptr %p, i64 %n) {{\nentry:\n"
    for i in range(count):
        source += f"%p{i} = getelementptr {ty}, ptr %p, i64 {i}\n"
        source += f"%v{i} = load {ty}, ptr %p{i}\n"
    source += "br label %loop\nloop:\n"
    source += "%i = phi i64 [0, %entry], [%next, %loop]\n"
    for i in range(count):
        source += f"%a{i} = phi {ty} [%v{i}, %entry], [%b{i}, %loop]\n"
    for i in range(count):
        constant = f"{i + 1}.0" if ty == "double" else str(i + 1)
        source += f"%b{i} = {add} {ty} %a{(i + offset) % count}, {constant}\n"
    source += "%next = add i64 %i, 1\n%again = icmp ult i64 %next, %n\n"
    source += "br i1 %again, label %loop, label %exit\nexit:\n"
    for i in range(count):
        constant = f"{i + 1}.0" if ty == "double" else str(i + 1)
        source += f"%weighted{i} = {mul} {ty} %b{i}, {constant}\n"
    previous = "weighted0"
    for i in range(1, count):
        source += f"%sum{i} = {add} {ty} %{previous}, %weighted{i}\n"
        previous = f"sum{i}"
    return source + f"ret {ty} %{previous}\n}}\n"


def test_spilled_gpr_and_xmm_phi_permutations(tmp_path: Path) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    offsets = (1, 7, 19)
    source = "".join(
        _rotation_source(ty, offset) for ty in ("i64", "double") for offset in offsets
    )
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        cg_function(CGContext(output, None, {}), function, number)
    assembly, library = tmp_path / "rotations.s", tmp_path / "rotations.so"
    assembly.write_text(output.getvalue(), encoding="utf-8")
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    compiled = ctypes.CDLL(str(library))
    for ty, ctype in (("i64", ctypes.c_int64), ("double", ctypes.c_double)):
        for offset in offsets:
            run = getattr(compiled, f"rotate_{ty}_{offset}")
            run.argtypes = [ctypes.POINTER(ctype), ctypes.c_uint64]
            run.restype = ctype
            for iterations in (1, 2, 17):
                initial = [i * i - 30 for i in range(20)]
                expected = initial
                for _ in range(iterations):
                    expected = [expected[(i + offset) % 20] + i + 1 for i in range(20)]
                actual = run((ctype * 20)(*initial), iterations)
                assert actual == sum(
                    (i + 1) * value for i, value in enumerate(expected)
                )
