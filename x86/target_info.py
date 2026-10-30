"""Effective x86-64 defaults for standalone MIR and LLVM compilation."""

from __future__ import annotations

from llvm_ir.data_layout import DataLayout
from llvm_ir.module import Module
from mir.mitarget import MITarget

DEFAULT_TARGET_TRIPLE = b"x86_64-unknown-linux-gnu"
DEFAULT_DATA_LAYOUT = (
    b"e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
)


def effective_target(triple: bytes = b"", layout: bytes = b"") -> MITarget:
    return MITarget(
        (triple or DEFAULT_TARGET_TRIPLE).decode(),
        (layout or DEFAULT_DATA_LAYOUT).decode(),
    )


def resolve_target(triple: bytes, layout: bytes) -> tuple[bytes, DataLayout]:
    """Resolve omitted LLVM headers without overriding explicit input values."""
    return triple or DEFAULT_TARGET_TRIPLE, DataLayout(layout or DEFAULT_DATA_LAYOUT)


def resolve_module_target(module: Module) -> None:
    """Apply backend defaults to programmatically supplied LLVM modules once."""
    if not module.target_triple:
        module.target_triple = DEFAULT_TARGET_TRIPLE
    if not module.data_layout.specification:
        module.data_layout = DataLayout(DEFAULT_DATA_LAYOUT)
