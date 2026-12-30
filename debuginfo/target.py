"""`DebugTarget`: what the DWARF writer needs to know about a target and
its object format (doc/debug_info.md, "Target hooks").

The writer produces assembler directives; a target says how to spell
sections, private labels, addresses and the symbols of LLVM globals. The target
driver chooses the implementation for the module's object format
(`x86/debug_info.py` or `aarch64/debug_info.py`). For example on x86 ELF:

    target = X86DebugTarget(symbol)   # symbol: LLVM name -> assembly
    target.section("debug_info")   # '.section\\t.debug_info,"",@progbits'
    target.address("f")            # '.quad\\tf'
"""

from __future__ import annotations

from typing import Protocol


class DebugTarget(Protocol):
    @property
    def address_size(self) -> int:
        """Bytes of a code or data address."""
        ...

    @property
    def comment(self) -> str:
        """What starts a comment at the end of a directive."""
        ...

    def section(self, name: str) -> str:
        """The directive that switches to the debug section `name`, as
        `debug_info` or `debug_str`."""
        ...

    def private_label(self, name: str) -> str:
        """An assembler-local label named after `name`."""
        ...

    def symbol(self, name: str) -> str:
        """The assembly spelling of the LLVM global `name`."""
        ...

    def address(self, expression: str) -> str:
        """A directive for the address `expression`, address_size bytes."""
        ...

    def section_offset(self, label: str, section: str) -> str:
        """A 4-byte directive for the offset of `label` in the debug section
        `section`."""
        ...

    def thread_local_location(self, symbol: str) -> tuple[str, int] | None:
        """The address-sized constant directive and DWARF operator locating a
        TLS variable, or None where unsupported."""
        ...
