"""Execute extensions with dirty upper bits and incompletely selected CFGs."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO

import pytest

from llvm_parse.parser import parse
from passes.driver import cg_function
from x86.driver import context as x86_context


def _source() -> str:
    functions: list[str] = []
    for bits in range(1, 65):
        operand = "%x" if bits == 64 else "%narrow"
        truncate = "" if bits == 64 else f"%narrow = trunc i64 %x to i{bits}"
        extend = "" if bits == 64 else f"%wide = zext i{bits} %result to i64"
        result = "%result" if bits == 64 else "%wide"
        functions.append(f"""
            declare i{bits} @llvm.abs.i{bits}(i{bits}, i1)
            define i64 @abs{bits}(i64 %x) {{
                {truncate}
                %result = call i{bits} @llvm.abs.i{bits}(i{bits} {operand}, i1 false)
                {extend}
                ret i64 {result}
            }}
        """)
    for operation in ("zext", "sext", "lshr", "ashr"):
        bits = 32 if operation in ("zext", "sext") else 8
        extend = (
            f"%wide = {operation} i32 %i to i64"
            if bits == 32
            else f"%shifted = {operation} i8 %i, 1\n%wide = zext i8 %shifted to i64"
        )
        # The early return causes entry -> ^loop to be selected before the
        # backedge. The extra add delays the extension until that interval.
        functions.append(f"""
            define i64 @phi_{operation}(i64 %x, i32 %n, i1 %skip) {{
            entry:
                br i1 %skip, label %early, label %loop
            loop:
                %i = phi i{bits} [0, %entry], [%t, %back]
                %k = phi i32 [0, %entry], [%inc, %back]
                %done = icmp eq i32 %k, %n
                br i1 %done, label %exit, label %back
            back:
                %inc = add i32 %k, 1
                %t = trunc i64 %x to i{bits}
                br label %loop
            early:
                ret i64 0
            exit:
                {extend}
                %result = add i64 %wide, 1
                ret i64 %result
            }}
        """)
    return "\n".join(functions)


@pytest.fixture(scope="module")
def extension_library(tmp_path_factory: pytest.TempPathFactory) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    directory = tmp_path_factory.mktemp("isel-extensions")
    module = parse(StringIO(_source()))
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        if function.basic_blocks:
            cg_function(x86_context(output, {}), function, number)
    assembly = directory / "extensions.s"
    assembly.write_text(output.getvalue(), encoding="utf-8")
    library = directory / "extensions.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(library))


@pytest.mark.parametrize("bits", range(1, 65))
def test_abs_all_widths(extension_library: ctypes.CDLL, bits: int) -> None:
    function = getattr(extension_library, f"abs{bits}")
    function.argtypes = [ctypes.c_uint64]
    function.restype = ctypes.c_uint64
    mask = (1 << bits) - 1
    sign = 1 << (bits - 1)
    values = (0, 1, sign - 1, sign, sign + 1, mask, 1 << 32, (1 << 64) - (1 << 32))
    for value in values:
        # Exercise both zero and garbage above the LLVM operand's width.
        for high in (0, ((1 << 64) - 1) ^ mask):
            argument = value | high
            narrow = argument & mask
            signed = narrow - (1 << bits) if narrow & sign else narrow
            assert function(argument) == abs(signed) & mask, (bits, argument)


@pytest.mark.parametrize("operation", ("zext", "sext", "lshr", "ashr"))
def test_extensions_wait_for_all_phi_inputs(
    extension_library: ctypes.CDLL, operation: str
) -> None:
    function = getattr(extension_library, f"phi_{operation}")
    function.argtypes = [ctypes.c_uint64, ctypes.c_uint32, ctypes.c_bool]
    function.restype = ctypes.c_uint64
    for value in (0x100000001, 0x180000001, 0x101, 0x180, 0xFFFFFFFFFFFFFFFF):
        for trips in (0, 1, 2):
            narrow = value if trips else 0
            if operation == "zext":
                expected = narrow & 0xFFFFFFFF
            elif operation == "sext":
                expected = ctypes.c_int32(narrow).value
            elif operation == "lshr":
                expected = (narrow & 0xFF) >> 1
            else:
                expected = (ctypes.c_int8(narrow).value >> 1) & 0xFF
            assert function(value, trips, False) == (expected + 1) & ((1 << 64) - 1)
            assert function(value, trips, True) == 0
