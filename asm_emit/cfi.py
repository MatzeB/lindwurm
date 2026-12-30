"""Call frame information as `.cfi_*` directives, alike for every target.

A target's unwind analysis says which directives go where in a laid-out
function (`CFIRows`); each directive is a `CFIDirective` of a `CFIKind`,
which the emitter writes with the target's spelling of registers. How the
rows are found is asm_emit/unwind_rows.py (doc/unwind_rows.md), with what
the target says of its instructions.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field
from enum import Enum

from ir.ir import Block, Operation
from mir.registers import Register


class CFIKind(Enum):
    # CFA = register + offset.
    DEF_CFA = "def_cfa"
    # CFA = the CFA's register + offset.
    DEF_CFA_OFFSET = "def_cfa_offset"
    # CFA = register + the CFA's offset.
    DEF_CFA_REGISTER = "def_cfa_register"
    # The caller's value of register is at CFA + offset.
    OFFSET = "offset"
    # The caller's value of register is in register `other`.
    REGISTER = "register"
    # The caller's value of register is in itself, the CIE's rule.
    RESTORE = "restore"
    # The caller's value of register is lost.
    UNDEFINED = "undefined"


_WITH_OFFSET = frozenset((CFIKind.DEF_CFA, CFIKind.DEF_CFA_OFFSET, CFIKind.OFFSET))


@dataclass(slots=True, frozen=True)
class CFIDirective:
    kind: CFIKind
    register: Register | None = None
    offset: int = 0
    other: Register | None = None

    def assembly(self, register_name: Callable[[Register], str]) -> str:
        """The directive as the assembler reads it, the registers named by
        `register_name` (`%rbp` on x86, `x29` on AArch64)."""
        arguments = [
            register_name(register)
            for register in (self.register, self.other)
            if register is not None
        ]
        if self.kind in _WITH_OFFSET:
            arguments.append(f"{self.offset:d}")
        return f".cfi_{self.kind.value} {', '.join(arguments)}"


@dataclass(slots=True)
class CFIRows:
    """The directives at the top of blocks and after operations."""

    at_top: dict[Block, list[CFIDirective]] = field(default_factory=dict)
    after: dict[Operation, list[CFIDirective]] = field(default_factory=dict)
