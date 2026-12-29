"""AArch64 ABI selection for LLVM and standalone MIR input."""

from __future__ import annotations

from io import StringIO

import pytest

from llvm_ir.target import UnsupportedTargetError
from mir.targets import read_mir, resolve_target
from mir_parse.parse import ParseError


@pytest.mark.parametrize(
    ("triple", "mangling"),
    [
        (b"aarch64-unknown-linux-gnu", b"e"),
        (b"aarch64-linux-musl", b"e"),
        (b"arm64-apple-macosx14.0.0", b"o"),
        (b"aarch64-apple-darwin", b"o"),
    ],
)
def test_default_layout(triple: bytes, mangling: bytes) -> None:
    name, layout = resolve_target(triple, b"")
    assert name == triple
    assert layout.specification_bytes.startswith(b"e-m:" + mangling + b"-")
    assert layout.pointer_size_bits() == 64
    assert layout.specification_bytes.endswith(b"n32:64-S128-Fn32")


@pytest.mark.parametrize(
    "triple",
    [
        "aarch64-unknown-linux-gnu_ilp32",
        "aarch64-unknown-linux-android",
        "aarch64-pc-windows-msvc",
        "aarch64-none-elf",
        "arm64-apple-ios",
        "arm64-unknown-freebsd",
    ],
)
def test_unsupported_abi(triple: str) -> None:
    with pytest.raises(UnsupportedTargetError, match=triple):
        resolve_target(triple.encode(), b"")
    with pytest.raises(ParseError, match=triple):
        read_mir(StringIO(f'target triple = "{triple}"\ntarget datalayout = "e"\n'))


@pytest.mark.parametrize("layout", [b"E", b"e-p:32:32"])
def test_conflicting_layout(layout: bytes) -> None:
    with pytest.raises(UnsupportedTargetError, match="aarch64-linux-gnu"):
        resolve_target(b"aarch64-linux-gnu", layout)
