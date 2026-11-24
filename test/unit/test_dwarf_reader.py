"""The DWARF writer, reader and verifier of debuginfo/ on a unit made by
hand (doc/debug_info.md), assembled with GNU as."""

from __future__ import annotations

import re
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from debuginfo.die import Address, Constant, Die, Flag, Length, Reference, String
from debuginfo.dwarf import AT, ATE, TAG
from debuginfo.emit import write_units
from debuginfo.leb128 import sleb128, uleb128
from debuginfo.verify import dump_object
from x86.debug_info import X86DebugTarget


def test_leb128() -> None:
    assert uleb128(0) == b"\x00"
    assert uleb128(127) == b"\x7f"
    assert uleb128(300) == b"\xac\x02"
    assert sleb128(-1) == b"\x7f"
    assert sleb128(63) == b"\x3f"
    assert sleb128(64) == b"\xc0\x00"
    assert sleb128(-129) == b"\xff\x7e"


def _unit() -> Die:
    unit = Die(TAG["compile_unit"])
    unit.add(AT["name"], String(b"hand.c"))
    unit.add(AT["low_pc"], Address("f"))
    unit.add(AT["high_pc"], Length(".Lfunc_end0", "f"))
    integer = unit.child(TAG["base_type"])
    integer.add(AT["name"], String(b"int"))
    integer.add(AT["encoding"], Constant(ATE["signed"], "data1"))
    integer.add(AT["byte_size"], Constant(4))
    pointer = unit.child(TAG["pointer_type"])
    pointer.add(AT["type"], Reference(integer))
    function = unit.child(TAG["subprogram"])
    function.add(AT["low_pc"], Address("f"))
    function.add(AT["high_pc"], Length(".Lfunc_end0", "f"))
    function.add(AT["name"], String(b"f"))
    function.add(AT["type"], Reference(pointer))
    function.add(AT["external"], Flag())
    parameter = function.child(TAG["formal_parameter"])
    parameter.add(AT["name"], String(b"n"))
    parameter.add(AT["const_value"], Constant(-5, "sdata"))
    parameter.add(AT["type"], Reference(integer))
    return unit


def _assembly(version: int) -> str:
    out = StringIO()
    out.write(".text\n.globl\tf\n.type\tf,@function\nf:\n\tretq\n.Lfunc_end0:\n")
    out.write(".size\tf, .Lfunc_end0-f\n")
    write_units(out, [(_unit(), None)], version=version, target=X86DebugTarget(str))
    return out.getvalue()


def _dump(assembly: str, directory: Path) -> str:
    assembler = shutil.which("as")
    if assembler is None:
        pytest.skip("needs the GNU assembler")
    source = directory / "hand.s"
    source.write_text(assembly)
    subprocess.run(
        [assembler, "--64", "-o", str(directory / "hand.o"), str(source)], check=True
    )
    return dump_object((directory / "hand.o").read_bytes())


@pytest.mark.parametrize("version", [4, 5])
def test_written_unit_reads_back(version: int, tmp_path: Path) -> None:
    assert (
        _dump(_assembly(version), tmp_path)
        == f"""\
unit DWARF {version}, 8-byte addresses
DW_TAG_compile_unit
  DW_AT_name "hand.c"
  DW_AT_low_pc f
  DW_AT_high_pc end of f
  DW_TAG_base_type
    DW_AT_name "int"
    DW_AT_encoding DW_ATE_signed
    DW_AT_byte_size 4
  DW_TAG_pointer_type
    DW_AT_type -> DW_TAG_base_type "int"
  DW_TAG_subprogram
    DW_AT_low_pc f
    DW_AT_high_pc end of f
    DW_AT_name "f"
    DW_AT_type -> DW_TAG_pointer_type -> DW_TAG_base_type "int"
    DW_AT_external true
    DW_TAG_formal_parameter
      DW_AT_name "n"
      DW_AT_const_value -5
      DW_AT_type -> DW_TAG_base_type "int"
"""
    )


def test_abbreviations_are_shared() -> None:
    assembly = _assembly(5)
    codes = re.findall(r"\.uleb128\t(\d+)\t# Abbreviation Code", assembly)
    # The unit, the base type, the pointer, the subprogram, the parameter.
    assert codes == ["1", "2", "3", "4", "5"]


def test_verifier_finds_a_dangling_reference(tmp_path: Path) -> None:
    broken = re.sub(
        r"\.long\t0x[0-9a-f]+\t# DW_AT_type",
        ".long\t0x3\t# DW_AT_type",
        _assembly(5),
        count=1,
    )
    dump = _dump(broken, tmp_path)
    assert "refers to 0x3, which is no DIE" in dump
    assert "-> <invalid reference>" in dump


def test_verifier_finds_a_file_without_a_line_table(tmp_path: Path) -> None:
    unit = _unit()
    unit.children[0].add(AT["decl_file"], Constant(1))
    out = StringIO()
    out.write(".text\nf:\n\tretq\n.Lfunc_end0:\n")
    write_units(out, [(unit, None)], version=5, target=X86DebugTarget(str))
    dump = _dump(out.getvalue(), tmp_path)
    assert "DW_AT_decl_file: the unit has no line table" in dump
