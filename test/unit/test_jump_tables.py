"""Jump-table slots survive CFG edits, allocation, MIR roundtrips and emission."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from dataclasses import dataclass
from io import StringIO
from pathlib import Path

import pytest

from llvm_ir.target import ObjectFormat
from llvm_parse.parser import parse
from mir.critical_edges import split_critical_edges
from mir.jump_table import (
    MIJumpTable,
    block_jump_table,
    jump_table_users,
    jump_tables,
    remap_jump_table_edges,
    set_block_jump_table,
)
from mir.mioperation import new_mi_operation
from mir.verify import MIVerifyContext, check_function
from mir_print.print import print_file
from passes.driver import cg_function
from passes.run import PassRunContext
from scheduler.block_layout import layout_blocks
from test.mir.fixtures import parse_mir_fragment
from x86.driver import context as x86_context
from x86.emit import x86_emit_function
from x86.gen.instructions import I_JCC_1, I_JMP_1, I_JMP64r, I_MOVSX64rm32
from x86.print import print_context

MIR = """func @slots scheduled registers_assigned {
  ^entry(%s:state, %target:x.rax):
    x.JMP64r %target:x.gr64
    > ^a %s
    > ^b %s
  ^a(%sa:state):
    x.JMP_1
    > ^common %sa
  ^b(%sb:state):
    x.JMP_1
    > ^a %sb
  ^common(%sc:state):
    x.RET64
    > ^exit %sc
  ^exit(%se:state):
  jump_tables {
    0: ^entry, 0, 1, 0
  }
}
"""


def test_table_slots_follow_splitting_and_forwarding() -> None:
    function = parse_mir_fragment(StringIO(MIR))[0]
    dispatch = function.entry()
    table = block_jump_table(dispatch)
    assert table is not None
    old = dispatch.outs[0]
    split = split_critical_edges(function)
    assert split
    for block in split:
        new_mi_operation(I_JMP_1, block)
    assert old.source is not dispatch
    assert dispatch.outs[table.entries[0]].dest is old.source
    layout_blocks(function)
    assert all(edge.dest is function.blocks[1] for edge in dispatch.outs)
    check = MIVerifyContext()
    check_function(check, function)
    assert not check.errors, check.errors
    out = StringIO()
    x86_emit_function(out, "slots", function)
    assembly = out.getvalue()
    # Even the next block needs a label and the indirect jump stays.
    assert "\tjmpq\t*%rax" in assembly
    assert ".LBB0_1:\n" in assembly
    assert assembly.count("\t.long\t.LBB0_1-.LJTI0_0_slots") == 3


def test_table_remapping_is_explicit_and_cannot_discard_targets() -> None:
    function = parse_mir_fragment(StringIO(MIR))[0]
    block = function.entry()
    table = block_jump_table(block)
    assert table is not None
    remap_jump_table_edges(block, [1, 0])
    block.outs.reverse()
    assert table.entries == (1, 0, 1)
    with pytest.raises(AssertionError, match="cannot remove"):
        remap_jump_table_edges(block, [0, None])
    assert table.entries == (1, 0, 1)


@pytest.mark.parametrize("entries", ["", ", 2", ", -1", ", 0"])
def test_invalid_table_entries_are_rejected(entries: str) -> None:
    function = parse_mir_fragment(StringIO(MIR.replace(", 0, 1, 0", entries)))[0]
    check = MIVerifyContext()
    check_function(check, function)
    assert any("Jump table" in str(error) for error in check.errors)


def _source(name: str, bits: int, base: int, *, unchecked: bool = False) -> str:
    cases = " ".join(
        f"i{bits} {base + i}, label %c{i % 8}" for i in range(24) if i != 11
    )
    blocks = []
    for i in range(8):
        incoming = "[ 700, %entry ], " if i == 0 else ""
        blocks.append(f"""c{i}:
          %p{i} = phi i64 {incoming}[ %payload, %dispatch ]
          %v{i} = add i64 %p{i}, {i * i + 5}
          store i64 %v{i}, ptr %out
          br label %join
        """)
    default = "unreachable" if unchecked else "store i64 99, ptr %out\nret i64 99"
    selector = f"%x = trunc i64 %raw to i{bits}" if bits < 64 else ""
    x = "%x" if bits < 64 else "%raw"
    return f"""define i64 @{name}(i64 %raw, i64 %payload, ptr %out, i1 %bypass) {{
    entry: br i1 %bypass, label %c0, label %dispatch
    dispatch:
      {selector}
      store i64 123, ptr %out
      switch i{bits} {x}, label %default [ {cases} ]
    {"".join(blocks)}
    default: {default}
    join:
      %v = phi i64 {", ".join(f"[ %v{i}, %c{i} ]" for i in range(8))}
      ret i64 %v
    }}
    """


def _compile(
    source: str,
    *,
    stop: str | None = None,
    object_format: ObjectFormat = ObjectFormat.ELF,
) -> str:
    module = parse(StringIO(source))
    assert module is not None
    out = StringIO()
    ctx = x86_context(
        out,
        {},
        object_format=object_format,
        pass_context=PassRunContext(stop_after=stop),
    )
    for i, function in enumerate(module.functions):
        if function.basic_blocks:
            cg_function(ctx, function, i)
    return out.getvalue()


VARIANTS = [(8, -12), (32, 0), (64, -(1 << 63)), (64, (1 << 63) - 24)]


@pytest.fixture(scope="module")
def library(tmp_path_factory: pytest.TempPathFactory) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    directory = tmp_path_factory.mktemp("jump-tables")
    source = "".join(
        _source(f"table{i}", bits, base) for i, (bits, base) in enumerate(VARIANTS)
    )
    source += _source("unchecked", 8, 0, unchecked=True)
    source += _loop_source() + _islands_source()
    assembly = _compile(source)
    for i in range(len(VARIANTS)):
        assert f".LJTI{i}_0_table{i}:" in assembly
    assert f".LJTI{len(VARIANTS)}_0_unchecked:" in assembly
    assert ".LJTI5_0_loop_table:" in assembly
    assert ".LJTI6_0_islands:" in assembly and ".LJTI6_1_islands:" in assembly
    path, so = directory / "tables.s", directory / "tables.so"
    path.write_text(assembly)
    subprocess.run(
        [cc, "-shared", "-fPIC", str(path), "-o", str(so)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(so))


@pytest.mark.parametrize("variant", range(len(VARIANTS)))
def test_execution_with_holes_repeated_edges_and_phis(
    library: ctypes.CDLL, variant: int
) -> None:
    bits, base = VARIANTS[variant]
    run = getattr(library, f"table{variant}")
    run.argtypes = [
        ctypes.c_uint64,
        ctypes.c_uint64,
        ctypes.POINTER(ctypes.c_uint64),
        ctypes.c_bool,
    ]
    run.restype = ctypes.c_uint64
    values = [*range(base - 2, base + 26), 0, -1, 1 << 32]
    if bits == 8:
        values += list(range(-128, 128))
    for value in values:
        narrowed = value & ((1 << bits) - 1)
        signed = narrowed - (1 << bits) if narrowed >> (bits - 1) else narrowed
        index = signed - base
        expected = 900 + (index % 8) ** 2 + 5 if 0 <= index < 24 and index != 11 else 99
        for bypass in (False, True):
            cell = ctypes.c_uint64()
            raw = narrowed | (0xA5A5A5A500000000 & ~((1 << bits) - 1))
            assert run(raw, 900, ctypes.byref(cell), bypass) == (
                705 if bypass else expected
            )
            assert cell.value == (705 if bypass else expected)


def test_unchecked_table_on_defined_inputs(library: ctypes.CDLL) -> None:
    run = library.unchecked
    run.argtypes = [
        ctypes.c_uint64,
        ctypes.c_uint64,
        ctypes.POINTER(ctypes.c_uint64),
        ctypes.c_bool,
    ]
    run.restype = ctypes.c_uint64
    for i in range(24):
        if i == 11:
            continue
        cell = ctypes.c_uint64()
        assert run(i, 900, ctypes.byref(cell), False) == 905 + (i % 8) ** 2


@pytest.mark.parametrize(
    "stop",
    [
        "x86.isel.x86_select_instructions",
        "x86.passes.x86_place_operations",
        "x86.regalloc.x86_allocate_registers",
        "scheduler.block_layout.layout_blocks",
    ],
)
def test_jump_table_mir_roundtrip(stop: str) -> None:
    text = _compile(_source("roundtrip", 8, -12), stop=stop)
    assert "jump_tables {" in text and "jt(0)@RIPREL" in text
    function = parse_mir_fragment(StringIO(text))[0]
    check = MIVerifyContext()
    check_function(check, function)
    assert not check.errors, check.errors
    out = StringIO()
    assert function.module is not None
    print_file(print_context(out), function.module)
    assert out.getvalue() == text


def test_disabled_tables_use_comparison_fallback() -> None:
    source = _source("disabled", 8, -12).replace(
        ") {", ') "no-jump-tables"="true" {', 1
    )
    assert ".LJTI" not in _compile(source)


@pytest.mark.parametrize("object_format", [ObjectFormat.ELF, ObjectFormat.MACHO])
@pytest.mark.parametrize("name", ["named_table", "table with spaces.$"])
def test_named_table_assembles(
    tmp_path: Path, object_format: ObjectFormat, name: str
) -> None:
    clang = shutil.which("clang")
    if clang is None:
        pytest.skip("requires clang")
    text = _compile(_source(f'"{name}"', 8, -12), object_format=object_format)
    assert f"LJTI0_0_{name}" in text
    if object_format is ObjectFormat.MACHO:
        assert ".section\t__TEXT,__const" in text
    assembly, obj = tmp_path / "table.s", tmp_path / "table.o"
    assembly.write_text(text)
    target = (
        "x86_64-apple-macos11"
        if object_format is ObjectFormat.MACHO
        else "x86_64-unknown-linux-gnu"
    )
    subprocess.run(
        [clang, f"--target={target}", "-c", str(assembly), "-o", str(obj)],
        check=True,
        capture_output=True,
    )
    magic = (
        bytes.fromhex("cffaedfe") if object_format is ObjectFormat.MACHO else b"\x7fELF"
    )
    assert obj.read_bytes()[:4] == magic


ADDRESS_MIR = MIR.replace(
    "    x.JMP64r %target:x.gr64",
    "    %base:x.gr64[x.rcx] = x.LEA64r [jt(0)@RIPREL]\n    x.JMP64r %target:x.gr64",
)


def test_table_identity_users_and_detachment() -> None:
    function = parse_mir_fragment(StringIO(ADDRESS_MIR))[0]
    dispatch = function.entry()
    table = block_jump_table(dispatch)
    assert table is not None
    assert list(jump_tables(function)) == [(dispatch, table)]
    assert jump_table_users(function) == {table: [dispatch.operations[0]]}
    set_block_jump_table(dispatch, None)
    assert not list(jump_tables(function))
    check = MIVerifyContext()
    check_function(check, function)
    assert any("not owned by this function" in str(error) for error in check.errors)
    # Reattachment preserves references; there is no numeric ID to repair.
    set_block_jump_table(dispatch, table)
    check = MIVerifyContext()
    check_function(check, function)
    assert not check.errors, check.errors


def test_duplicate_table_ownership_is_rejected() -> None:
    function = parse_mir_fragment(StringIO(MIR))[0]
    set_block_jump_table(function.blocks[1], block_jump_table(function.entry()))
    check = MIVerifyContext()
    check_function(check, function)
    assert any("owned by multiple blocks" in str(error) for error in check.errors)


def test_table_subclass_survives_cfg_remapping() -> None:
    @dataclass(slots=True, eq=False)
    class EncodedTable(MIJumpTable):
        entry_bytes: int = 4

    function = parse_mir_fragment(StringIO(MIR))[0]
    table = EncodedTable((0, 1, 0))
    set_block_jump_table(function.entry(), table)
    remap_jump_table_edges(function.entry(), [1, 0])
    assert block_jump_table(function.entry()) is table
    assert table.entries == (1, 0, 1) and table.entry_bytes == 4
    assert table is not EncodedTable(table.entries)


def test_removing_unreachable_owner_removes_table_from_enumeration() -> None:
    source = MIR.replace(
        "  ^entry(%s:state, %target:x.rax):",
        "  ^start(%ss:state):\n    x.JMP_1\n    > ^common %ss\n"
        "  ^entry(%s:state, %target:x.rax):",
    )
    function = parse_mir_fragment(StringIO(source))[0]
    assert len(list(jump_tables(function))) == 1
    layout_blocks(function)
    assert not list(jump_tables(function))
    check = MIVerifyContext()
    check_function(check, function)
    assert not check.errors, check.errors


def test_table_read_stays_behind_guard() -> None:
    text = _compile(_source("guarded", 8, -12), stop="x86.passes.x86_place_operations")
    function = parse_mir_fragment(StringIO(text))[0]
    tables = list(jump_tables(function))
    assert len(tables) == 1
    dispatch, _ = tables[0]
    # Both the stateful table load and the indirect jump remain in the
    # guarded block, despite their immutable table and movable address.
    names = [operation.name for operation in dispatch.operations]
    assert I_MOVSX64rm32 in names and names[-1] is I_JMP64r
    assert any(edge.source.terminator().name is I_JCC_1 for edge in dispatch.ins)


def _loop_source() -> str:
    arms = " ".join(
        f"i64 {i}, label %{'dispatch' if i % 8 == 0 else f'c{i % 8}'}"
        for i in range(24)
    )
    blocks = "\n".join(
        f"c{i}: store i64 {i}, ptr %out\n ret i64 {i}" for i in range(1, 8)
    )
    return f"""define i64 @loop_table(i64 %raw, ptr %out) {{
      entry: br label %dispatch
      dispatch:
        %x = phi i64 [ %raw, %entry ], [ %next, %dispatch ]
        %next = add i64 %x, 1
        store i64 123, ptr %out
        switch i64 %x, label %default [ {arms} ]
      {blocks}
      default: store i64 99, ptr %out
        ret i64 99
    }}"""


def _islands_source() -> str:
    arms = " ".join(
        f"i32 {base + i}, label %c{(i % 8) + island * 8}"
        for island, base in enumerate((-1000, 1000))
        for i in range(24)
    )
    blocks = "\n".join(
        f"c{i}: store i64 {i}, ptr %out\n ret i64 {i}" for i in range(16)
    )
    return f"""define i64 @islands(i32 %x, ptr %out) {{
      entry: switch i32 %x, label %default [ {arms} ]
      {blocks}
      default: unreachable
    }}"""


def test_table_self_edge(library: ctypes.CDLL) -> None:
    run = library.loop_table
    run.argtypes = [ctypes.c_uint64, ctypes.POINTER(ctypes.c_uint64)]
    run.restype = ctypes.c_uint64
    for i in range(-1, 26):
        expected = (i % 8 or 1) if 0 <= i < 24 else 99
        cell = ctypes.c_uint64()
        assert run(i, ctypes.byref(cell)) == expected
        assert cell.value == expected


def test_two_dense_islands_with_unreachable_default(library: ctypes.CDLL) -> None:
    run = library.islands
    run.argtypes = [ctypes.c_int32, ctypes.POINTER(ctypes.c_uint64)]
    run.restype = ctypes.c_uint64
    for island, base in enumerate((-1000, 1000)):
        for i in range(24):
            cell = ctypes.c_uint64()
            expected = i % 8 + island * 8
            assert run(base + i, ctypes.byref(cell)) == expected
            assert cell.value == expected
