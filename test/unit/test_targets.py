"""The lookup from a target triple to its backend (mir/targets.py)."""

from __future__ import annotations

from io import StringIO

import pytest

from llvm_ir.target import UnsupportedTargetError
from llvm_parse.parser import parse
from mir.targets import backend_name, read_mir, resolve_target, target_for_triple
from mir_parse.parse import ParseError
from x86.target import TARGET as X86


@pytest.mark.parametrize(
    "triple",
    [
        "",
        "x86_64-unknown-linux-gnu",
        "x86_64-apple-macosx14.0.0",
        "x86_64h-apple-darwin",
        "amd64-unknown-freebsd",
        "i686-pc-linux-gnu",
        "X86_64-pc-windows-msvc",
    ],
)
def test_x86_spellings_and_no_triple_are_x86(triple: str) -> None:
    assert backend_name(triple) == "x86"
    assert target_for_triple(triple) is X86


@pytest.mark.parametrize(
    "triple", ["aarch64-unknown-linux-gnu", "arm64-apple-macosx14.0.0"]
)
def test_aarch64_spellings(triple: str) -> None:
    assert backend_name(triple) == "aarch64"


@pytest.mark.parametrize(
    "triple", ["riscv64-unknown-linux-gnu", "armv7-unknown-linux-gnueabihf", "wasm32"]
)
def test_architectures_without_backend_are_refused(triple: str) -> None:
    architecture = triple.split("-")[0]
    with pytest.raises(
        UnsupportedTargetError,
        match=f"unsupported target triple '{triple}': no backend for the "
        f"architecture '{architecture}'",
    ):
        target_for_triple(triple)


def test_llvm_input_names_the_triple() -> None:
    errors: list[str] = []
    module = parse(
        StringIO('target triple = "riscv64-unknown-linux-gnu"\n'),
        resolve_target=resolve_target,
        errors=errors,
    )
    assert module is None
    assert any("no backend for the architecture 'riscv64'" in e for e in errors)


def test_mir_input_selects_its_target_after_the_declarations() -> None:
    header = 'target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"\n'
    module = read_mir(StringIO('target triple = "x86_64-unknown-linux-gnu"\n' + header))
    assert module.target.triple == "x86_64-unknown-linux-gnu"
    with pytest.raises(
        ParseError, match="line 1: unsupported target triple 'riscv64-unknown'"
    ):
        read_mir(StringIO('target triple = "riscv64-unknown"\n' + header + "\n"))
