"""Constant-pool entries of isel/pool_entries.py: interned by bits, aligned
to their size, emitted as data."""

from __future__ import annotations

from io import StringIO

import pytest

from asm_emit.data import emit_globals
from asm_emit.format import ASSEMBLY_FORMATS, ObjectFormat, global_symbol_names
from isel.pool_entries import float_pool_entry, vector_pool_entry
from llvm_ir.types import typ_double
from llvm_parse.parser import parse
from test.mir.fixtures import transfer_to_mir as llvm2mir

_MODULE = """target triple = "aarch64-unknown-linux-gnu"
define void @f() {
  ret void
}
"""


@pytest.mark.parametrize(
    ("size", "bits", "data"),
    [
        (64, 0x0102030405060708, ["\t.quad\t72623859790382856"]),
        (128, (5 << 64) | 7, ["\t.quad\t7", "\t.quad\t5"]),
    ],
)
def test_vector_entry(size: int, bits: int, data: list[str]) -> None:
    module = parse(StringIO(_MODULE))
    assert module is not None
    function = llvm2mir(module.functions[0])
    entry = vector_pool_entry(function, bits, size)
    assert vector_pool_entry(function, bits, size) is entry
    assert entry.alignment == size // 8
    assert entry.name == f"const.f.v{size}.{bits:0{size // 4}x}"
    assert float_pool_entry(function, typ_double, 1) is not entry
    out = StringIO()
    format = ASSEMBLY_FORMATS[ObjectFormat.ELF]
    emit_globals(
        out,
        [entry],
        global_symbol_names([entry], format),
        format=format,
        data_layout=module.data_layout,
        footer=False,
        pool_function=module.functions[0],
    )
    lines = out.getvalue().splitlines()
    assert f".p2align\t{(size // 8).bit_length() - 1}" in lines
    label = lines.index(f".L{entry.name}:")
    assert lines[label + 1 : label + 1 + len(data)] == data
