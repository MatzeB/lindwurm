from __future__ import annotations

from mir.mifunction import REGISTERS_ASSIGNED, MIFunction
from regalloc.liveness import compute_liveness
from regalloc.regalloc import RegAllocContext, allocate_registers

from .mutate import can_commute, make_copy, reload, spill
from .registers import R_EFLAGS, R_EIP, R_RSP

RESERVED = (
    R_RSP,
    R_EIP,
)

# Registers whose live ranges may not overlap. They cannot reasonably be
# copied or spilled, so the scheduler keeps intervening clobbers outside each
# live range.
UNSPILLABLE_REGISTERS = frozenset({R_EFLAGS})


def x86_allocate_registers(function: MIFunction) -> None:
    unallocatable_units = 0
    for register in RESERVED:
        unallocatable_units |= register.register_units

    unallocatable_modeled = {R_RSP}
    liveness = compute_liveness(unallocatable_modeled, function)
    ctx = RegAllocContext(
        liveness=liveness,
        unallocatable_units=unallocatable_units,
        unallocatable_modeled=unallocatable_modeled,
        make_copy=make_copy,
        can_commute=can_commute,
        spill=spill,
        reload=reload,
    )
    allocate_registers(ctx, function)
    function.add_property(REGISTERS_ASSIGNED)
