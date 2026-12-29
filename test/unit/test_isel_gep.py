"""Execute both materialized and folded GEPs through the complete backend."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO

import pytest

from isel.preparation import isel_preparation
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module
from passes.driver import cg_function
from x86.driver import context as x86_context

SOURCE = """
target datalayout = "e-p:64:64-i64:64"
define ptr @matrix(ptr %p, i32 %row, i32 %col) {
    %r = getelementptr [33 x i32], ptr %p, i32 %row, i32 %col
    ret ptr %r
}
define ptr @packed(ptr %p, i32 %row, i32 %col) {
    %r = getelementptr <{i8, [3 x i32]}>, ptr %p, i32 %row, i32 1, i32 %col
    ret ptr %r
}
define ptr @nested(ptr %p, i32 %row, i32 %col) {
    %r = getelementptr {i8, [3 x {i8, i64}]}, ptr %p, i32 %row,
                       i32 1, i32 %col, i32 1
    ret ptr %r
}
define ptr @wrapped_index(ptr %p, i32 %x) {
    %idx = add i32 %x, 1
    %r = getelementptr i64, ptr %p, i32 %idx
    ret ptr %r
}
define ptr @narrow_index(ptr %p, i8 %x) {
    %r = getelementptr i32, ptr %p, i8 %x
    ret ptr %r
}
define ptr @boolean_index(ptr %p, i1 %x) {
    %r = getelementptr i32, ptr %p, i1 %x
    ret ptr %r
}
define ptr @odd_index(ptr %p, i24 %x) {
    %r = getelementptr i32, ptr %p, i24 %x
    ret ptr %r
}
define ptr @large_offset(ptr %p) {
    %r = getelementptr i8, ptr %p, i64 4294967297
    ret ptr %r
}
define ptr @large_stride(ptr %p, i64 %x) {
    %r = getelementptr [4294967297 x i8], ptr %p, i64 %x
    ret ptr %r
}
define ptr @zero_stride(ptr %p, i64 %x) {
    %r = getelementptr [0 x i32], ptr %p, i64 %x
    ret ptr %r
}
define ptr @truncated_constant(ptr %p) {
    %r = getelementptr i32, ptr %p, i128 18446744073709551617
    ret ptr %r
}
define i32 @memory(ptr %p, i32 %row, i32 %col, i32 %v) {
    %r = getelementptr [33 x i32], ptr %p, i32 %row, i32 %col
    store i32 %v, ptr %r
    %loaded = load i32, ptr %r
    ret i32 %loaded
}
define i32 @indirect(ptr %table, i64 %index, i32 %arg) {
    %slot = getelementptr {i64, [3 x ptr]}, ptr %table, i64 0, i32 1, i64 %index
    %callee = load ptr, ptr %slot
    %result = call i32 %callee(i32 %arg)
    ret i32 %result
}
define ptr @phi_address(ptr %p, i32 %choice, i32 %index) {
entry:
    %c = icmp eq i32 %choice, 0
    br i1 %c, label %a, label %b
a:
    %first = getelementptr [33 x i32], ptr %p, i32 1, i32 %index
    br label %join
b:
    %second = getelementptr [33 x i32], ptr %p, i32 2, i32 %index
    br label %join
join:
    %r = phi ptr [%first, %a], [%second, %b]
    ret ptr %r
}
"""


@pytest.fixture(scope="module", params=["llparse", "llvm", "prepared-llvm"])
def gep_library(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    module = parse(StringIO(SOURCE))
    assert module is not None
    directory = tmp_path_factory.mktemp("isel-gep")
    library = directory / "gep.so"
    if request.param != "llparse":
        clang = shutil.which("clang")
        if clang is None:
            pytest.skip("LLVM differential check requires clang")
        source = SOURCE
        if request.param == "prepared-llvm":
            for function in module.functions:
                isel_preparation(function)
            printed = StringIO()
            print_module(print_context(printed, module), module)
            source = printed.getvalue()
        subprocess.run(
            [clang, "-shared", "-fPIC", "-O2", "-x", "ir", "-", "-o", str(library)],
            input=source,
            text=True,
            check=True,
            capture_output=True,
        )
        return ctypes.CDLL(str(library))
    output = StringIO()
    context = x86_context(output, {})
    for number, function in enumerate(module.functions):
        cg_function(context, function, number)
    assembly = directory / "gep.s"
    assembly.write_text(output.getvalue(), encoding="utf-8")
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(library))


@pytest.mark.parametrize(
    "name,row_stride,col_stride,constant",
    [
        ("matrix", 132, 4, 0),
        ("packed", 13, 4, 1),
        ("nested", 56, 16, 16),
    ],
)
def test_materialized_layouts(
    gep_library: ctypes.CDLL, name: str, row_stride: int, col_stride: int, constant: int
) -> None:
    function = getattr(gep_library, name)
    function.argtypes = [ctypes.c_void_p, ctypes.c_int32, ctypes.c_int32]
    function.restype = ctypes.c_uint64
    for row in (-2147483648, -5, 0, 1, 2147483647):
        for col in (-37, -1, 0, 29):
            base = 0x123456780000
            assert function(base, row, col) == (
                base + row * row_stride + col * col_stride + constant
            ) % (1 << 64)


def test_index_wrapping_and_large_offsets(gep_library: ctypes.CDLL) -> None:
    base = 0x123456780000
    function = gep_library.wrapped_index
    function.argtypes = [ctypes.c_void_p, ctypes.c_int32]
    function.restype = ctypes.c_uint64
    assert function(base, 2147483647) == base - 2147483648 * 8
    assert function(base, -1) == base
    function = gep_library.narrow_index
    function.argtypes = [ctypes.c_void_p, ctypes.c_int8]
    function.restype = ctypes.c_uint64
    assert function(base, -128) == base - 512
    assert function(base, -1) == base - 4
    function = gep_library.boolean_index
    function.argtypes = [ctypes.c_void_p, ctypes.c_uint8]
    function.restype = ctypes.c_uint64
    assert function(base, 0) == base
    assert function(base, 1) == base - 4
    function = gep_library.odd_index
    function.argtypes = [ctypes.c_void_p, ctypes.c_int32]
    function.restype = ctypes.c_uint64
    assert function(base, 0xFFFFFF) == base - 4
    assert function(base, 0x800000) == base - (1 << 23) * 4
    for name, expected in (
        ("large_offset", base + 4294967297),
        ("truncated_constant", base + 4),
    ):
        function = getattr(gep_library, name)
        function.argtypes = [ctypes.c_void_p]
        function.restype = ctypes.c_uint64
        assert function(base) == expected
    for name, stride in (("large_stride", 4294967297), ("zero_stride", 0)):
        function = getattr(gep_library, name)
        function.argtypes = [ctypes.c_void_p, ctypes.c_int64]
        function.restype = ctypes.c_uint64
        for index in (-3, 0, 17, 1 << 40):
            assert function(base, index) == (base + index * stride) % (1 << 64)


def test_memory_and_phi_addresses(gep_library: ctypes.CDLL) -> None:
    memory = (ctypes.c_int32 * (33 * 4))()
    function = gep_library.memory
    function.argtypes = [
        ctypes.c_void_p,
        ctypes.c_int32,
        ctypes.c_int32,
        ctypes.c_int32,
    ]
    for row, col in ((0, 0), (1, 7), (3, 32)):
        assert function(memory, row, col, 1234) == 1234
        assert memory[row * 33 + col] == 1234
    function = gep_library.phi_address
    function.argtypes = [ctypes.c_void_p, ctypes.c_int32, ctypes.c_int32]
    function.restype = ctypes.c_uint64
    for choice in (0, 1):
        assert (
            function(memory, choice, 7)
            == ctypes.addressof(memory) + (1 + choice) * 132 + 28
        )


def test_indirect_call_address(gep_library: ctypes.CDLL) -> None:
    callback_type = ctypes.CFUNCTYPE(ctypes.c_int32, ctypes.c_int32)
    callbacks = [callback_type(lambda x: x + 1), callback_type(lambda x: x * 2)]
    table = (ctypes.c_void_p * 4)(
        None, *[ctypes.cast(c, ctypes.c_void_p) for c in callbacks], None
    )
    function = gep_library.indirect
    function.argtypes = [ctypes.c_void_p, ctypes.c_int64, ctypes.c_int32]
    assert function(table, 0, 21) == 22
    assert function(table, 1, 21) == 42
