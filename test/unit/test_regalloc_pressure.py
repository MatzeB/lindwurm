"""Spilled phi permutations must preserve each lane, not merely their sum."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path
from typing import Literal

import pytest

import x86.regalloc
from cg_test import CGContext, cg_function
from ir.ir import Value
from llvm_parse.parser import parse
from mir.mistack import StackObject
from x86.gen.registers import CLS_VR128
from x86.mutate import copy_register_class


def _rotation_source(ty: str, offset: int, *, nested: bool = False) -> str:
    count = 20
    add = "fadd" if ty == "double" else "add"
    mul = "fmul" if ty == "double" else "mul"
    backedge = "latch" if nested else "loop"
    source = f"define {ty} @rotate_{ty}_{offset}(ptr %p, i64 %n) {{\nentry:\n"
    for i in range(count):
        source += f"%p{i} = getelementptr {ty}, ptr %p, i64 {i}\n"
        source += f"%v{i} = load {ty}, ptr %p{i}\n"
    source += "br label %loop\nloop:\n"
    source += f"%i = phi i64 [0, %entry], [%next, %{backedge}]\n"
    for i in range(count):
        source += f"%a{i} = phi {ty} [%v{i}, %entry], [%b{i}, %{backedge}]\n"
    for i in range(count):
        constant = f"{i + 1}.0" if ty == "double" else str(i + 1)
        source += f"%b{i} = {add} {ty} %a{(i + offset) % count}, {constant}\n"
    if nested:
        source += (
            "br label %inner\ninner:\n"
            "%j = phi i64 [0, %loop], [%j_next, %inner]\n"
            "%j_next = add i64 %j, 1\n%repeat = icmp ult i64 %j_next, %n\n"
            "br i1 %repeat, label %inner, label %latch\nlatch:\n"
        )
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


@pytest.mark.parametrize(
    "source",
    [
        _rotation_source("double", 7),
        """
define double @keep_across_call(double %x, ptr %callee) {
  %y = call double %callee()
  %sum = fadd double %x, %y
  ret double %sum
}
""",
    ],
    ids=["overfull-loop", "call-clobber"],
)
def test_xmm_pressure_does_not_spill_integer_values(
    source: str, monkeypatch: pytest.MonkeyPatch
) -> None:
    original = x86.regalloc.make_spill_slot
    slots = 0

    def make_slot(value: Value, whole: bool, narrow: bool) -> StackObject:
        nonlocal slots
        # GPR indices/pointers and ABI values are live at the same points,
        # but their disjoint register bank has sufficient capacity.
        assert copy_register_class(value) is CLS_VR128
        slots += 1
        return original(value, whole, narrow)

    monkeypatch.setattr(x86.regalloc, "make_spill_slot", make_slot)
    module = parse(StringIO(source))
    assert module is not None
    function = next(function for function in module.functions if function)
    cg_function(CGContext(StringIO(), {}, regalloc="two-phase"), function, 0)
    assert slots > 0


@pytest.mark.parametrize("allocator", ["current", "two-phase"])
def test_demoted_arguments_can_live_through_an_inner_loop(
    allocator: Literal["current", "two-phase"],
) -> None:
    # Removed block arguments retain allocator identities and spill slots,
    # but no longer have incoming edge operands. Loop cleanup must skip them.
    module = parse(StringIO(_rotation_source("i64", 7, nested=True)))
    assert module is not None
    function = next(function for function in module.functions if function)
    cg_function(CGContext(StringIO(), {}, regalloc=allocator), function, 0)


@pytest.mark.parametrize("allocator", ["current", "two-phase"])
@pytest.mark.parametrize("scheduler", ["current", "pressure"])
def test_spilled_gpr_and_xmm_phi_permutations(
    tmp_path: Path,
    allocator: Literal["current", "two-phase"],
    scheduler: Literal["current", "pressure"],
) -> None:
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
        cg_function(
            CGContext(output, {}, regalloc=allocator, scheduler=scheduler),
            function,
            number,
        )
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
