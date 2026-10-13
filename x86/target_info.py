"""Effective x86-64 defaults for standalone MIR and LLVM compilation."""

from __future__ import annotations

from mir.target import MIRTarget

DEFAULT_TARGET_TRIPLE = b"x86_64-unknown-linux-gnu"
DEFAULT_DATA_LAYOUT = (
    b"e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
)


def effective_target(triple: bytes = b"", layout: bytes = b"") -> MIRTarget:
    return MIRTarget(
        (triple or DEFAULT_TARGET_TRIPLE).decode(),
        (layout or DEFAULT_DATA_LAYOUT).decode(),
    )
