"""Standalone and module emission produce non-executable ELF stacks."""

from __future__ import annotations

import ctypes
import platform
import shutil
import struct
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from asm_emit.data import emit_globals
from asm_emit.format import ELF
from llvm_parse.parser import parse
from passes.driver import cg_function
from x86.driver import context as x86_context


@pytest.mark.parametrize("module_footer", [False, True])
def test_non_executable_stack(tmp_path: Path, module_footer: bool) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    module = parse(
        StringIO("""
        define i32 @first() { ret i32 17 }
        define i32 @second() { ret i32 29 }
    """)
    )
    assert module is not None
    output = StringIO()
    context = x86_context(output, {})
    for number, function in enumerate(module.functions):
        if module_footer:
            cg_function(context, function, number, footer=False)
        else:
            cg_function(context, function, number)
    if module_footer:
        emit_globals(output, module.globals, format=ELF, data_layout=module.data_layout)
    assembly = tmp_path / "functions.s"
    assembly.write_text(output.getvalue())
    library = tmp_path / "functions.so"
    subprocess.run(
        [cc, "-shared", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )

    # Check the linked ELF64 program header even on loaders that still allow
    # dlopen to make the stack executable. PF_X must not be set on GNU_STACK.
    elf = library.read_bytes()
    phoff = struct.unpack_from("<Q", elf, 32)[0]
    phentsize, phnum = struct.unpack_from("<HH", elf, 54)
    stack_flags = [
        flags
        for index in range(phnum)
        for kind, flags in [struct.unpack_from("<II", elf, phoff + index * phentsize)]
        if kind == 0x6474E551
    ]
    assert len(stack_flags) == 1
    assert stack_flags[0] & 1 == 0
    loaded = ctypes.CDLL(str(library))
    assert loaded.first() == 17
    assert loaded.second() == 29
