from __future__ import annotations

from ir.mifunction import MIFunction
from regalloc.liveness import compute_liveness
from regalloc.regalloc import RegAllocContext, allocate_registers

from .registers import R_EIP, R_RSP, REGISTER_UNITS

RESERVED = (
    R_RSP,
    R_EIP,
)


def x86_allocate_registers(function: MIFunction) -> None:
    reserved_mask = 0
    for register in RESERVED:
        reserved_mask |= register.register_unit_mask

    num_register_units = len(REGISTER_UNITS)
    all_mask = (1 << num_register_units) - 1

    allocatable_mask = all_mask & ~reserved_mask

    liveness = compute_liveness(function)
    ctx = RegAllocContext(liveness, allocatable_mask)
    allocate_registers(ctx, function)
