"""AArch64 debug directives for the module writer."""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

from debuginfo.dwarf import OP
from debuginfo.elf import ELFDebugTarget
from debuginfo.target import DebugTarget
from llvm_ir.target import ObjectFormat


@dataclass(slots=True, frozen=True)
class AArch64ELFDebugTarget(ELFDebugTarget):
    @property
    def comment(self) -> str:
        return "//"

    def thread_local_location(self, symbol: str) -> None:
        # Like LLVM, keep the DIE but omit the location on AArch64 ELF.
        return None


@dataclass(slots=True, frozen=True)
class MachODebugTarget:
    """Each unsplit section is written once. Its first label is the
    origin for DW_FORM_sec_offset and DW_FORM_strp in the object."""

    symbols: Callable[[str], str]

    @property
    def address_size(self) -> int:
        return 8

    @property
    def comment(self) -> str:
        return ";"

    def symbol(self, name: str) -> str:
        return self.symbols(name)

    def private_label(self, name: str) -> str:
        return f"L{name}"

    def section(self, name: str) -> str:
        return f".section\t__DWARF,__{name},regular,debug\nLorigin_{name}:"

    def address(self, expression: str) -> str:
        return f".quad\t{expression}"

    def section_offset(self, label: str, section: str) -> str:
        return f".long\t{label}-Lorigin_{section}"

    def thread_local_location(self, symbol: str) -> tuple[str, int]:
        return self.address(symbol), OP["form_tls_address"]


def debug_target(symbol: Callable[[str], str], format: ObjectFormat) -> DebugTarget:
    if format is ObjectFormat.MACHO:
        return MachODebugTarget(symbol)
    return AArch64ELFDebugTarget(symbol)
