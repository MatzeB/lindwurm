from __future__ import annotations

from typing import Literal

from analysis.register_pressure import PressureBank
from mir.mifunction import REGISTERS_ASSIGNED, MIFunction
from regalloc.check import ValueFlowHooks
from regalloc.liveness import compute_liveness
from regalloc.regalloc import RegAllocContext, allocate_registers
from regalloc.two_phase import allocate_two_phase

from .gen import registers
from .gen.registers import CLS_GR64, CLS_VR128, R_EFLAGS, R_EIP, R_RBP, R_RIP, R_RSP
from .mutate import (
    can_commute,
    classify_transfer,
    commutable_operands,
    copy_register_class,
    fold_reload,
    make_copy,
    make_jump,
    make_spill_slot,
    reload,
    rematerialize,
    replacement_operands,
    spill,
    swap,
)
from .policy import X86Policy, function_policy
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

# For checking allocation's value flow (regalloc/check.py).
VALUE_FLOW_HOOKS = ValueFlowHooks(
    classify_transfer, commutable_operands, replacement_operands
)


def x86_allocate_registers(
    function: MIFunction,
    policy: X86Policy | None = None,
    allocator: Literal["current", "two-phase"] = "current",
    carry_loop_invariants: bool = True,
) -> None:
    unallocatable_units = 0
    for register in RESERVED:
        unallocatable_units |= register.register_units

    if policy is None:
        policy = function_policy(function)
    unallocatable_modeled = {R_RSP}
    if policy.reserve_frame_pointer:
        unallocatable_units |= R_RBP.register_units
        unallocatable_modeled.add(R_RBP)
    liveness = compute_liveness(unallocatable_modeled, function)
    # What the allocator hands out, to measure a loop's room for invariants in.
    pressure_banks = (
        (
            PressureBank(
                "GPR",
                tuple(
                    r for r in CLS_GR64 if not r.register_units & unallocatable_units
                ),
            ),
            PressureBank("XMM", CLS_VR128.members),
        )
        if carry_loop_invariants
        else ()
    )
    ctx = RegAllocContext(
        liveness=liveness,
        unallocatable_units=unallocatable_units,
        unallocatable_modeled=unallocatable_modeled,
        make_copy=make_copy,
        rematerialize=rematerialize,
        can_commute=can_commute,
        fold_reload=fold_reload,
        make_spill_slot=make_spill_slot,
        spill=spill,
        reload=reload,
        swap=swap,
        copy_register_class=copy_register_class,
        pressure_banks=pressure_banks,
    )
    if allocator == "two-phase":
        allocate_two_phase(ctx, function, make_jump)
    else:
        assert allocator == "current"
        allocate_registers(ctx, function)
    use_vex_moves(function, policy)
    function.add_property(REGISTERS_ASSIGNED)
