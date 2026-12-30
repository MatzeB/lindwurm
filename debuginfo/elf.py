"""ELF64 directives shared by debug targets.

Each target adds its assembly comment and TLS location spelling.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

# Sections other than these have no flags.
# Split DWARF's sections (`.dwo` suffix) are SHF_EXCLUDE: the linker drops
# them, and LLVM's assembler moves them into the `.dwo` file.
_ELF_FLAGS = {
    "debug_str": '"MS",@progbits,1',
    "debug_str.dwo": '"eMS",@progbits,1',
}


@dataclass(slots=True, frozen=True)
class ELFDebugTarget:
    symbols: Callable[[str], str]

    @property
    def address_size(self) -> int:
        return 8

    def section(self, name: str) -> str:
        default = '"e",@progbits' if name.endswith(".dwo") else '"",@progbits'
        flags = _ELF_FLAGS.get(name, default)
        return f".section\t.{name},{flags}"

    def private_label(self, name: str) -> str:
        return f".L{name}"

    def symbol(self, name: str) -> str:
        return self.symbols(name)

    def address(self, expression: str) -> str:
        return f".quad\t{expression}"

    def section_offset(self, label: str, section: str) -> str:
        # The assembler relocates a label of another section.
        del section
        return f".long\t{label}"
