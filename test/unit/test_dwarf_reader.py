"""The DWARF writer, reader and verifier of debuginfo/ on a unit made by
hand (doc/debug_info.md), assembled with GNU as."""

from __future__ import annotations

import re
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from debuginfo.die import (
    Address,
    AddressOperation,
    Constant,
    Die,
    Expression,
    Flag,
    Length,
    Reference,
    SectionOffset,
    String,
)
from debuginfo.dump import UnitContext
from debuginfo.dwarf import AT, ATE, FORM, TAG
from debuginfo.emit import SplitUnit, write_split_units, write_units
from debuginfo.leb128 import sleb128, uleb128
from debuginfo.reader import read_object, read_units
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


def _assemble(assembly: str, directory: Path) -> bytes:
    assembler = shutil.which("as")
    if assembler is None:
        pytest.skip("needs the GNU assembler")
    source = directory / "hand.s"
    source.write_text(assembly)
    subprocess.run(
        [assembler, "--64", "-o", str(directory / "hand.o"), str(source)], check=True
    )
    return (directory / "hand.o").read_bytes()


def _dump(assembly: str, directory: Path) -> str:
    return dump_object(_assemble(assembly, directory))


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


def _split_assembly(version: int) -> str:
    """`_unit()` as split DWARF: the skeleton has the code range and the
    .dwo name, the full unit the rest, and a global's location."""
    unit = _unit()
    unit.attributes = [(AT["name"], String(b"hand.c"))]
    dwo_name = AT["dwo_name"] if version >= 5 else AT["GNU_dwo_name"]
    unit.add(dwo_name, String(b"hand.dwo"))
    variable = unit.child(TAG["variable"])
    variable.add(AT["name"], String(b"g"))
    variable.add(AT["location"], Expression((AddressOperation("g"),)))
    skeleton = Die(TAG["skeleton_unit"] if version >= 5 else TAG["compile_unit"])
    skeleton.add(dwo_name, String(b"hand.dwo"))
    skeleton.add(AT["low_pc"], Address("f"))
    skeleton.add(AT["high_pc"], Length(".Lfunc_end0", "f"))
    out = StringIO()
    out.write(".text\n.globl\tf\n.type\tf,@function\nf:\n\tretq\n.Lfunc_end0:\n")
    out.write(".size\tf, .Lfunc_end0-f\n.data\ng:\n\t.long\t0\n")
    write_split_units(
        out,
        [SplitUnit(skeleton, unit, None)],
        version=version,
        target=X86DebugTarget(str),
    )
    return out.getvalue()


@pytest.mark.parametrize("version", [4, 5])
def test_split_unit_reads_back(version: int, tmp_path: Path) -> None:
    gnu = "GNU_" if version < 5 else ""
    skeleton = "skeleton_unit" if version >= 5 else "compile_unit"
    str_offsets_base = "\n  DW_AT_str_offsets_base <base>" if version >= 5 else ""
    dwo_id = "\n  DW_AT_GNU_dwo_id <dwo id>" if version < 5 else ""
    operation = "DW_OP_addrx" if version >= 5 else "DW_OP_GNU_addr_index"
    dump = _dump(_split_assembly(version), tmp_path)
    assert dump.startswith(
        f"""\
skeleton unit DWARF {version}, 8-byte addresses
DW_TAG_{skeleton}{str_offsets_base}
  DW_AT_{gnu}dwo_name "hand.dwo"{dwo_id}
  DW_AT_low_pc f
  DW_AT_high_pc end of f
  DW_AT_{gnu}addr_base <base>
split unit DWARF {version}, 8-byte addresses
DW_TAG_compile_unit
  DW_AT_name "hand.c"
  DW_AT_{gnu}dwo_name "hand.dwo"{dwo_id}
  DW_TAG_base_type
"""
    )
    assert (
        """\
  DW_TAG_subprogram
    DW_AT_low_pc f
    DW_AT_high_pc end of f
"""
        in dump
    )
    assert f"DW_AT_location ({operation} g)" in dump
    assert "error" not in dump


def test_split_skeletons_have_separate_string_offsets(tmp_path: Path) -> None:
    out = StringIO()
    out.write('.section .debug_line,"",@progbits\n.Lline_table:\n')
    split_units = []
    names = (b"one.dwo", b"two.dwo")
    for name in names:
        skeleton = Die(TAG["skeleton_unit"])
        skeleton.add(AT["stmt_list"], SectionOffset(".Lline_table"))
        skeleton.add(AT["comp_dir"], String(b"/src"))
        skeleton.add(AT["dwo_name"], String(name))
        unit = Die(TAG["compile_unit"])
        unit.add(AT["dwo_name"], String(name))
        split_units.append(SplitUnit(skeleton, unit, None))
    write_split_units(out, split_units, version=5, target=X86DebugTarget(str))

    obj = read_object(_assemble(out.getvalue(), tmp_path))
    first, second, *_ = read_units(obj)
    assert ".debug_str_offsets" in obj.relocated
    assert ".debug_str_offsets.dwo" not in obj.relocated
    for unit, name, base in zip((first, second), names, (8, 24), strict=True):
        assert [(attr.name, attr.form, attr.value) for attr in unit.die.attributes] == [
            (AT["stmt_list"], FORM["sec_offset"], 0),
            (AT["str_offsets_base"], FORM["sec_offset"], base),
            (AT["comp_dir"], FORM["strx1"], 0),
            (AT["dwo_name"], FORM["strx1"], 1),
            (AT["addr_base"], FORM["sec_offset"], 8),
        ]
        context = UnitContext(obj, unit, None)
        assert context.string(FORM["strx1"], 0) == b"/src"
        assert context.string(FORM["strx1"], 1) == name


def test_verifier_finds_a_split_unit_without_skeleton(tmp_path: Path) -> None:
    assembly = _split_assembly(5)
    # Another DWO ID in the full unit's header than in the skeleton's.
    first = assembly.index("# DWO ID")
    second = assembly.index("# DWO ID", first + 1)
    line_start = assembly.rindex("\n", 0, second) + 1
    broken = assembly[:line_start] + "\t.quad\t1\t" + assembly[second:]
    dump = _dump(broken, tmp_path)
    assert "split unit, no skeleton DWARF 5" in dump
    assert "no skeleton unit has its DWO ID" in dump


def test_verifier_finds_relocations_in_dwo_sections(tmp_path: Path) -> None:
    assembly = _split_assembly(5).replace(
        ".long\t0\t# Offset Into Abbrev. Section\n\t.quad",
        ".long\t.Lsection_debug_abbrev_dwo\t# Offset Into Abbrev. Section\n\t.quad",
    )
    assert ".Lsection_debug_abbrev_dwo\t#" in assembly
    dump = _dump(assembly, tmp_path)
    assert "error: .debug_info.dwo has relocations" in dump
