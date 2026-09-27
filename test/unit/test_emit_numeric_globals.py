"""Check ABI padding and exact numeric bits in emitted aggregate objects."""

from __future__ import annotations

import ctypes
import platform
import shutil
import struct
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from llvm_ir.data_layout import DataLayout
from llvm_parse.parser import parse
from x86.emit_data import x86_emit_globals


def test_numeric_globals(tmp_path: Path) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    source = """
        target datalayout = "e-i64:64-v96:128"
        %S = type { i8, double, <3 x i32> }
        @objects = global [2 x %S] [
            %S { i8 42, double -0.0, <3 x i32> <i32 1, i32 -1, i32 3> },
            %S { i8 -1, double 0x7FF8000000001234, <3 x i32> zeroinitializer }
        ]
        @packed = global <{i8, double}> <{i8 9, double 1.5}>
        @bits = global <9 x i1> <i1 1, i1 0, i1 1, i1 0, i1 1,
                                i1 0, i1 1, i1 0, i1 1>
        @strides = global [2 x i24] [i24 1193046, i24 -1]
        @nil = global ptr null
        @nested_string = global {i32, [4 x i8]} {i32 7, [4 x i8] c"abc\\00"}
    """
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    x86_emit_globals(
        output, module.globals, data_layout=DataLayout(module.data_layout or "")
    )
    assembly = tmp_path / "globals.s"
    assembly.write_text(output.getvalue())
    library = tmp_path / "globals.so"
    subprocess.run(
        [cc, "-shared", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    lib = ctypes.CDLL(str(library))
    objects = (
        b"\x2a" + bytes(7) + struct.pack("<Q3I", 1 << 63, 1, 0xFFFFFFFF, 3) + bytes(4)
    )
    objects += b"\xff" + bytes(7) + struct.pack("<Q", 0x7FF8000000001234) + bytes(16)
    for name, expected in {
        "objects": objects,
        "packed": b"\x09" + struct.pack("<d", 1.5),
        "bits": b"\x55\x01",
        "strides": b"\x56\x34\x12\x00\xff\xff\xff\x00",
        "nil": bytes(8),
        "nested_string": struct.pack("<I", 7) + b"abc\x00",
    }.items():
        actual = (ctypes.c_ubyte * len(expected)).in_dll(lib, name)
        assert bytes(actual) == expected
        if name == "objects":
            assert ctypes.addressof(actual) % 16 == 0
