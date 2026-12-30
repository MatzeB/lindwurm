"""Debug information must not change the code (doc/debug_info.md): the
assembly of a module with debug info and without it are the same but for
`.file`, `.loc`, the function begin labels and the debug sections."""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

import pytest

from debuginfo.verify import code_lines
from llvm_ir.instructions import MetadataAsValue
from llvm_ir.transform import drop_debug_instructions
from llvm_parse.parser import parse

ROOT = Path(__file__).resolve().parents[2]
DEBUG_INPUTS = ROOT / "test" / "debuginfo"


def _assembly(path: Path, *options: str) -> str:
    result = subprocess.run(
        [sys.executable, str(ROOT / "cg_test.py"), str(path), *options, "-o", "-"],
        capture_output=True,
        text=True,
        check=True,
    )
    return result.stdout


@pytest.mark.parametrize("name", ["types.ll", "cxx_dwarf4.ll"])
def test_stripping_debug_info_leaves_the_code(name: str) -> None:
    path = DEBUG_INPUTS / name
    with_debug = _assembly(path)
    assert ".section\t.debug_info" in with_debug
    assert code_lines(with_debug) == code_lines(_assembly(path, "--strip-debug-info"))


@pytest.mark.parametrize("name", ["split_dwarf.ll", "split_dwarf4.ll"])
def test_split_dwarf_leaves_the_code(name: str) -> None:
    path = DEBUG_INPUTS / name
    split = _assembly(path, "--split-dwarf-file=out.dwo")
    assert ".section\t.debug_info.dwo" in split
    assert code_lines(split) == code_lines(_assembly(path, "--strip-debug-info"))


def test_debug_records_do_not_count_as_uses() -> None:
    """A record for every value of an interpreter whose target reads fold
    into the jumps only while they have no other use."""
    original = ROOT / "test" / "x86" / "conditions" / "indirectbr_multi.ll"
    with_debug = _assembly(DEBUG_INPUTS / "debugify_dispatch.ll")
    assert code_lines(with_debug) == code_lines(_assembly(original))


def test_debug_records_keep_no_counter_alive() -> None:
    """Strength reduction rewrites a counter's exit value when nothing else
    reads it; records describing the counter must not keep it."""
    with_debug = _assembly(DEBUG_INPUTS / "lsr_exit_value_debug.ll")
    without = _assembly(DEBUG_INPUTS / "lsr_exit_value_plain.ll")
    assert code_lines(with_debug) == code_lines(without)


def test_dropped_records_leave_no_uses() -> None:
    """The value a record describes is the operand of the record's metadata
    wrapper, whose use goes with the record."""
    with (DEBUG_INPUTS / "lsr_exit_value_debug.ll").open() as file:
        module = parse(file)
    assert module is not None
    for function in module.functions:
        drop_debug_instructions(function)
        for block in function:
            for instruction in block:
                assert all(
                    not isinstance(use.user, MetadataAsValue)
                    for use in instruction.uses
                )


@pytest.mark.parametrize("split", [False, True])
def test_aarch64_elf_debug(split: bool) -> None:
    path = DEBUG_INPUTS / "aarch64.ll"
    asm = _assembly(path, *(["--split-dwarf-file=out.dwo"] if split else []))
    assert code_lines(asm) == code_lines(_assembly(path, "--strip-debug-info"))
    assert "\t.loc\t0 3 0" in asm
    assert "DW_TAG_subprogram" in asm
    assert (".debug_info.dwo" in asm) == split
    # The TLS DIE has no location. Only the ordinary global has one.
    info = asm.split(
        ".section\t.debug_info.dwo" if split else ".section\t.debug_info", 1
    )[1]
    assert info.count("DW_TAG_variable") == 2
    assert info.count("DW_AT_location") == 1


def test_arm64_macho_debug(tmp_path: Path) -> None:
    path = tmp_path / "counter.ll"
    path.write_text(
        (DEBUG_INPUTS / "aarch64.ll")
        .read_text()
        .replace("aarch64-unknown-linux-gnu", "arm64-apple-macosx14.0")
    )
    asm = _assembly(path)
    assert code_lines(asm) == code_lines(_assembly(path, "--strip-debug-info"))
    assert ".section\t__DWARF,__debug_info,regular,debug" in asm
    assert "Lline_table_start0-Lorigin_debug_line" in asm
    assert ".section\t__DWARF,__debug_rnglists,regular,debug" in asm
    info = asm.split(".section\t__DWARF,__debug_info,", 1)[1]
    assert "\t.quad\t_counter" in info
    assert "\t.quad\t_limit" in info
    with pytest.raises(subprocess.CalledProcessError) as exc:
        _assembly(path, "--split-dwarf-file=out.dwo")
    assert "--split-dwarf-file requires ELF" in exc.value.stderr
