from __future__ import annotations

import shutil
import subprocess
import sys
from pathlib import Path

import pytest

from llvm_ir.target import ObjectFormat
from x86.emit import x86_assembly_format


def test_x86_emitter_rejects_coff() -> None:
    with pytest.raises(ValueError, match="does not support coff"):
        x86_assembly_format(ObjectFormat.COFF)


def test_apple_triple_emits_macho_assembly(tmp_path: Path) -> None:
    root = Path(__file__).resolve().parents[2]
    source = root / "test" / "unit" / "macho.ll"
    assembly = tmp_path / "macho.s"
    subprocess.run(
        [sys.executable, str(root / "cg_test.py"), str(source), "-o", str(assembly)],
        check=True,
    )
    text = assembly.read_text(encoding="utf-8")
    assert ".globl\t_main" in text
    assert "\tcallq\t_puts" in text
    assert "_answer@GOTPCREL(%rip)" in text
    assert ".section\t__TEXT,__const" in text
    assert "Lmessage:" in text
    assert ".globl\t_choose" in text
    assert "LBB1_" in text and ".LBB" not in text
    assert ".subsections_via_symbols" in text
    assert ".type" not in text and ".size" not in text
    assert ".note.GNU-stack" not in text and "@PLT" not in text


@pytest.mark.skipif(shutil.which("clang") is None, reason="requires clang")
def test_macho_assembly_produces_x86_64_object(tmp_path: Path) -> None:
    clang = shutil.which("clang")
    assert clang is not None
    root = Path(__file__).resolve().parents[2]
    source = root / "test" / "unit" / "macho.ll"
    assembly = tmp_path / "macho.s"
    object_file = tmp_path / "macho.o"
    subprocess.run(
        [sys.executable, str(root / "cg_test.py"), str(source), "-o", str(assembly)],
        check=True,
    )
    subprocess.run(
        [
            clang,
            "--target=x86_64-apple-macos11",
            "-c",
            str(assembly),
            "-o",
            str(object_file),
        ],
        check=True,
    )
    # MH_MAGIC_64 as stored in a little-endian x86-64 Mach-O file.
    assert object_file.read_bytes()[:4] == bytes.fromhex("cffaedfe")
