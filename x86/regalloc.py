from __future__ import annotations

from mir.mifunction import REGISTERS_ASSIGNED, MIFunction
from regalloc.liveness import compute_liveness
from regalloc.regalloc import RegAllocContext, allocate_registers

from .gen import registers
from .gen.registers import R_EFLAGS, R_EIP, R_RBP, R_RIP, R_RSP
from .mutate import (
    can_commute,
    copy_register_class,
    make_copy,
    make_spill_slot,
    reload,
    rematerialize,
    spill,
    swap,
)
from .policy import DEFAULT_POLICY, X86Policy, reserve_frame_pointer
from .vex import use_vex_moves

RESERVED = (
    R_RSP,
    R_EIP,
    R_RIP,
    # R16-R31 are APX and only exist on very recent cores; the register class
    # comes straight from the LLVM tables and lists them regardless.
    *(getattr(registers, f"R_R{number}") for number in range(16, 32)),
)

# Registers whose live ranges may not overlap. They cannot reasonably be
# copied or spilled, so the scheduler keeps intervening clobbers outside each
# live range.
UNSPILLABLE_REGISTERS = frozenset({R_EFLAGS})


def x86_allocate_registers(
    function: MIFunction, policy: X86Policy = DEFAULT_POLICY
) -> None:
    unallocatable_units = 0
    for register in RESERVED:
        unallocatable_units |= register.register_units

    unallocatable_modeled = {R_RSP}
    if reserve_frame_pointer(function, policy):
        unallocatable_units |= R_RBP.register_units
        unallocatable_modeled.add(R_RBP)
    liveness = compute_liveness(unallocatable_modeled, function)
    ctx = RegAllocContext(
        liveness=liveness,
        unallocatable_units=unallocatable_units,
        unallocatable_modeled=unallocatable_modeled,
        make_copy=make_copy,
        rematerialize=rematerialize,
        can_commute=can_commute,
        make_spill_slot=make_spill_slot,
        spill=spill,
        reload=reload,
        swap=swap,
        copy_register_class=copy_register_class,
    )
    allocate_registers(ctx, function)
    use_vex_moves(function, policy)
    function.add_property(REGISTERS_ASSIGNED)
