"""AArch64 debug directives for the module writer."""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

from debuginfo.elf import ELFDebugTarget
from llvm_ir.target import ObjectFormat
from passes.refusal import RefusedInputError


@dataclass(slots=True, frozen=True)
class AArch64ELFDebugTarget(ELFDebugTarget):
    @property
    def comment(self) -> str:
        return "//"

    def thread_local_offset(self, symbol: str) -> None:
        # Like LLVM, keep the DIE but omit the location on AArch64 ELF.
        return None


def debug_target(
    symbol: Callable[[str], str], format: ObjectFormat
) -> AArch64ELFDebugTarget:
    if format is not ObjectFormat.ELF:
        raise RefusedInputError("AArch64 debug information requires ELF")
    return AArch64ELFDebugTarget(symbol)
