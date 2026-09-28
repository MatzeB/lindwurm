"""GPR/XMM pressure for the x86 allocator's whole-register model.

GPR excludes RSP, RIP, APX registers and a reserved frame pointer; XMM contains
XMM0--15. Scalar/vector and subregister constraint classes share these banks.
See doc/register_pressure.md for semantics and x86 counting examples.
"""

from __future__ import annotations

from analysis.register_pressure import (
    PressureBank,
    RegisterPressure,
    compute_register_pressure,
)
from mir.mifunction import MIFunction

from .gen.registers import CLS_GR64, CLS_VR128, R_RBP
from .policy import X86Policy, function_policy
from .regalloc import RESERVED


def x86_pressure_banks(
    function: MIFunction, policy: X86Policy | None = None
) -> tuple[PressureBank, ...]:
    if policy is None:
        policy = function_policy(function)
    excluded = set(RESERVED)
    if policy.reserve_frame_pointer:
        excluded.add(R_RBP)
    return (
        PressureBank("GPR", tuple(r for r in CLS_GR64 if r not in excluded)),
        PressureBank("XMM", CLS_VR128.members),
    )


def x86_register_pressure(
    function: MIFunction, policy: X86Policy | None = None
) -> RegisterPressure:
    return compute_register_pressure(function, x86_pressure_banks(function, policy))
