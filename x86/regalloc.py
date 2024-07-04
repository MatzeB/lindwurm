from __future__ import annotations

from ir.mifunction import MIFunction
from regalloc.liveness import compute_liveness
from regalloc.regalloc import RegAllocContext, allocate_registers

from .registers import (
    R_EFLAGS,
    R_R8,
    R_R9,
    R_R10,
    R_R11,
    R_R12,
    R_R13,
    R_R14,
    R_R15,
    R_RAX,
    R_RBX,
    R_RCX,
    R_RDI,
    R_RDX,
    R_RSI,
)


def x86_allocate_registers(function: MIFunction) -> None:
    allocatable_regs = (
        R_RAX,
        R_RBX,
        R_RCX,
        R_RDX,
        R_RSI,
        R_RDI,
        R_R8,
        R_R9,
        R_R10,
        R_R11,
        R_R12,
        R_R13,
        R_R14,
        R_R15,
        R_EFLAGS,
    )

    liveness = compute_liveness(function)
    ctx = RegAllocContext(liveness, allocatable_regs)
    allocate_registers(ctx, function)
