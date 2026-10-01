"""x86 pass adapters with the target policies needed by generic passes."""

from __future__ import annotations

from typing import Literal

from ir_opt.placement import place_operations
from mir.critical_edges import split_critical_edges, split_edge
from mir.mifunction import MIFunction
from mir.mioperation import ControlFlowShape, MIOperationName
from scheduler.pressure import schedule_pressure
from scheduler.schedule import schedule_function
from x86.cse import X86CSE
from x86.flags import recompute_flags, x86_prepare_flag_rematerialization
from x86.gen.registers import R_RBP, R_RSP
from x86.mutate import make_jump
from x86.placement import clone_properties
from x86.policy import X86Policy, function_policy
from x86.regalloc import UNSPILLABLE_REGISTERS
from x86.register_pressure import x86_pressure_banks


def x86_split_critical_edges(function: MIFunction) -> None:
    """Give edge transfers room, including after invoke clobbers."""
    blocks = split_critical_edges(function)
    for block in tuple(function):
        if not block.operations:
            continue
        name = block.terminator().name
        if (
            isinstance(name, MIOperationName)
            and name.control_flow is ControlFlowShape.INVOKE
            and block.outs[0].operands
        ):
            # Edge copies run before their source terminator. A normal invoke
            # edge needs its own block even with a single predecessor, so a
            # copy into a caller-saved register runs after the call clobbers it.
            # An already split edge has no operands left on the invoke itself.
            blocks.append(split_edge(function, block.outs[0]))
    for block in blocks:
        make_jump(block)


def x86_place_operations(function: MIFunction, demand_placement: bool = False) -> None:
    place_operations(
        function,
        UNSPILLABLE_REGISTERS,
        X86CSE(),
        demand_placement=demand_placement,
        clone_properties=clone_properties,
    )


def x86_schedule(
    function: MIFunction,
    scheduler: Literal["current", "pressure"] = "pressure",
    policy: X86Policy | None = None,
    count_clobbers: bool = False,
) -> None:
    """Schedule each block: libfirm's normal scheduler, then, by default, the
    pressure scheduler on its result (doc/scheduling.md). `count_clobbers` is
    the normal scheduler's experimental need estimate."""
    # The stack and frame pointers are not allocated: their values must not
    # overlap, as those of EFLAGS.
    if policy is None:
        policy = function_policy(function)
    reserved = frozenset({R_RSP})
    if policy.reserve_frame_pointer:
        reserved |= {R_RBP}
    schedule_function(
        function,
        UNSPILLABLE_REGISTERS,
        recompute_flags,
        prepare_rematerialization=x86_prepare_flag_rematerialization,
        single_registers=reserved,
        count_clobbers=count_clobbers,
    )
    if scheduler == "pressure":
        schedule_pressure(
            function,
            x86_pressure_banks(function, policy),
            UNSPILLABLE_REGISTERS | reserved,
        )
    else:
        assert scheduler == "current"
