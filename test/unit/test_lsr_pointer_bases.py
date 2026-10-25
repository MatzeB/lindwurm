"""Deep recurrence splitting must preserve global, argument and loaded bases."""

from __future__ import annotations

import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from cg_test import CGContext, cg_function
from isel.preparation import lower_geps
from llvm_analysis.loops import function_loops
from llvm_analysis.recurrence import LoopRecurrences
from llvm_ir.data_layout import DataLayout
from llvm_parse.parser import parse
from llvm_transform.lsr_formula import Registers


def _source(depth: int, base_kind: str) -> str:
    base = {"argument": "%input", "global": "@buffer", "loaded": "%base"}[base_kind]
    lines = [
        "@buffer = external global [64 x i32]",
        "@base_slot = external global ptr",
        "define void @nested(ptr %input, i64 %n) {",
        "entry:",
    ]
    if base_kind == "loaded":
        lines.append("%base = load ptr, ptr @base_slot")
    lines += [f"%start = getelementptr i32, ptr {base}, i64 3", "br label %loop0"]
    for level in range(depth):
        predecessor = "entry" if level == 0 else f"loop{level - 1}"
        start = "0" if level == 0 else f"%i{level - 1}"
        latch = f"latch{level}" if level + 1 < depth else f"loop{level}"
        lines += [
            f"loop{level}:",
            f"%i{level} = phi i64 [{start}, %{predecessor}], [%next{level}, %{latch}]",
            f"%end{level} = add i64 {start}, %n",
        ]
        if level + 1 < depth:
            lines.append(f"br label %loop{level + 1}")
    lines += [
        f"%address = getelementptr i32, ptr %start, i64 %i{depth - 1}",
        "store i32 42, ptr %address",
    ]
    for level in reversed(range(depth)):
        if level + 1 < depth:
            lines.append(f"latch{level}:")
        exit_label = "exit" if level == 0 else f"latch{level - 1}"
        lines += [
            f"%next{level} = add i64 %i{level}, 1",
            f"%more{level} = icmp ult i64 %next{level}, %end{level}",
            f"br i1 %more{level}, label %loop{level}, label %{exit_label}",
        ]
    return "\n".join([*lines, "exit:", "ret void", "}"])


@pytest.mark.parametrize("depth", [2, 3, 4, 5, 6])
@pytest.mark.parametrize("base_kind", ["argument", "global", "loaded"])
def test_split_subexpressions_reconstruct_pointer(depth: int, base_kind: str) -> None:
    module = parse(StringIO(_source(depth, base_kind)))
    assert module is not None
    (function,) = module.functions
    lower_geps(function, DataLayout())
    loops = function_loops(function)
    (loop,) = [loop for loop in loops if loop.innermost]
    analysis = LoopRecurrences(loops).of(loop.header)
    registers = Registers(analysis)
    values = {
        inst.name: inst
        for block in function.basic_blocks
        for inst in block.instructions
    }
    # Check both the full pointer and its numeric recurrence, across and beyond
    # the splitting cutoff. Splitting may change form, never the expression.
    for name in ("address", f"i{depth - 1}"):
        expression = analysis.describe(values[name])
        assert expression is not None
        parts = registers.subexpressions(expression)
        assert registers.sum(parts) == expression


@pytest.mark.parametrize("depth", [3, 4, 5])
@pytest.mark.parametrize("base_kind", ["argument", "global", "loaded"])
def test_nested_pointer_runtime(tmp_path: Path, depth: int, base_kind: str) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    module = parse(StringIO(_source(depth, base_kind)))
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        cg_function(CGContext(output, {}, check_regalloc=True), function, number)
    assembly = tmp_path / "nested.s"
    assembly.write_text(output.getvalue())
    driver = tmp_path / "driver.c"
    driver.write_text(f"""
        #include <sys/resource.h>
        int buffer[64];
        int *base_slot = buffer;
        extern void nested(int *, unsigned long);
        int main(void) {{
            struct rlimit limit = {{0, 0}};
            setrlimit(RLIMIT_CORE, &limit);
            for (unsigned long n = 1; n <= 3; ++n) {{
                for (int i = 0; i < 64; ++i) buffer[i] = -1;
                nested(buffer, n);
                for (unsigned long i = 0; i < 64; ++i) {{
                    int expected = i >= 3 && i <= 3 + {depth} * (n - 1) ? 42 : -1;
                    if (buffer[i] != expected) return 1;
                }}
            }}
            return 0;
        }}
    """)
    executable = tmp_path / "nested"
    subprocess.run(
        [cc, str(driver), str(assembly), "-o", str(executable)],
        check=True,
        capture_output=True,
    )
    # A regression can fault: isolate it from pytest rather than calling ctypes.
    result = subprocess.run([str(executable)], capture_output=True, timeout=10)
    assert result.returncode == 0, result.stderr
