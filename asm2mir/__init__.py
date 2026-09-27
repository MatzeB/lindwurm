"""Import x86-64 AT&T assembly into the existing SSA machine IR."""

from __future__ import annotations

from typing import TextIO

from mir.mifunction import MIFunction
from target.registers import Register
from x86.gen.registers import R_RAX

from .parser import read_assembly
from .ssa import build_ssa


def parse_assembly(
    stream: TextIO, *, return_registers: tuple[Register, ...] = (R_RAX,)
) -> list[MIFunction]:
    """Import functions, assuming SysV callee-saves and the stated return regs.

    Assembly has no type signature. Pass ``return_registers=()`` for void, or
    provide the physical registers holding the result. Entry arguments are
    inferred from registers live at function entry.
    """
    return [build_ssa(function, return_registers) for function in read_assembly(stream)]
