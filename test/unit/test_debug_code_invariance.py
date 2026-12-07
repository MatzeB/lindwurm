"""Debug information must not change the code (doc/debug_info.md): the
assembly of a module with debug info and without it are the same but for
`.file`, `.loc`, the function begin labels and the debug sections."""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

import pytest

from x86.debug_info import code_lines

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
