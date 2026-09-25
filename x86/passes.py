"""Unary x86 pass adapters with the target policies needed by generic passes."""

from __future__ import annotations

from ir_opt.placement import place_operations
from mir.critical_edges import split_critical_edges
from mir.mifunction import MIFunction
from scheduler.schedule import schedule_function
from x86.cse import X86CSE
from x86.flags import recompute_flags, x86_prepare_flag_rematerialization
from x86.mutate import make_jump
from x86.regalloc import UNSPILLABLE_REGISTERS

# Bytes to align hot loop blocks to, as llc's X86TargetLowering does
# (setPrefLoopAlignment); block layout decides which blocks qualify.
X86_LOOP_ALIGNMENT = 16


def x86_split_critical_edges(function: MIFunction) -> None:
    for block in split_critical_edges(function):
        make_jump(block)


def x86_place_operations(function: MIFunction) -> None:
    place_operations(function, UNSPILLABLE_REGISTERS, X86CSE())


def x86_schedule(function: MIFunction) -> None:
    schedule_function(
        function,
        UNSPILLABLE_REGISTERS,
        recompute_flags,
        prepare_rematerialization=x86_prepare_flag_rematerialization,
    )
