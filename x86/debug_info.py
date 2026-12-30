"""x86's `DebugTarget` (debuginfo/target.py): how DWARF directives are
spelled in x86-64 ELF assembly (doc/debug_info.md). Mach-O, whose debug
sections are `__DWARF,__debug_*` and whose offsets are differences from a
section start label, is a later step.

    target = X86DebugTarget(symbol)
    target.section("debug_info")   # '.section\\t.debug_info,"",@progbits'
    target.address("f")            # '.quad\\tf'

`symbol` gives the assembly spelling of an LLVM global, as emission
decides it (`symbol_names`, private labels, quoting).
"""

from __future__ import annotations

from dataclasses import dataclass

from debuginfo.elf import ELFDebugTarget


@dataclass(slots=True, frozen=True)
class X86DebugTarget(ELFDebugTarget):
    @property
    def comment(self) -> str:
        return "#"

    def thread_local_offset(self, symbol: str) -> str | None:
        return f".quad\t{symbol}@DTPOFF"


def code_lines(assembly: str) -> list[str]:
    """The lines of x86 `assembly` that debug information must not change:
    all but `.file`, `.loc`, the function begin labels and the debug
    sections, which the module writer puts last (doc/debug_info.md, "Debug
    info must not change code")."""
    lines = []
    for line in assembly.splitlines():
        if line.startswith(".section\t.debug_"):
            break
        if line.startswith(("\t.file\t", "\t.loc\t")):
            continue
        if line.startswith(".Lfunc_begin") and line.endswith(":"):
            continue
        lines.append(line)
    return lines
