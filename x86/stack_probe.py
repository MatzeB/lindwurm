"""MIR operations for stack probe loops, expanded in x86/emit.py.

Each loop reads and defines RSP and threads memory state. The dynamic
loop writes its scratch before the last read of the target, so the
scratch must be disjoint from both inputs. The fixed loop is inserted
after allocation at a point where R11 and flags are free.
"""

from __future__ import annotations

from dataclasses import dataclass

from mir.mioperation import (
    MIOperationProperties,
    ReadRegister,
    ReadState,
    WriteRegister,
    WriteState,
    mioperation_name,
)

from .gen.registers import CLS_GR64_NOSP, R_EFLAGS, R_R11, R_RSP
from .operands import ImmediateOperand
from .traits import MAY_LOAD, MAY_STORE


@dataclass(slots=True, unsafe_hash=True)
class StackProbeProperties(MIOperationProperties):
    step: int = 4096
    size: int = 0


I_STACK_PROBE_FIXED = mioperation_name(
    "STACK_PROBE_FIXED",
    None,
    StackProbeProperties,
    (MAY_STORE,),
    namespace="x86",
    text_name="STACK_PROBE_FIXED",
    OP_RSP=ReadRegister(None, 0, R_RSP),
    OP_state=ReadState(None, 1),
    OP_step=ImmediateOperand("step", 32),
    OP_size=ImmediateOperand("size", 32),
    RES_RSP=WriteRegister(None, 0, R_RSP),
    RES_scratch=WriteRegister("scratch", 1, R_R11),
    RES_EFLAGS=WriteRegister(None, 2, R_EFLAGS),
    RES_state=WriteState(None, 3),
)


I_STACK_PROBE_DYNAMIC = mioperation_name(
    "STACK_PROBE_DYNAMIC",
    None,
    StackProbeProperties,
    (MAY_LOAD, MAY_STORE),
    namespace="x86",
    text_name="STACK_PROBE_DYNAMIC",
    OP_RSP=ReadRegister(None, 0, R_RSP),
    OP_target=ReadRegister("target", 1, CLS_GR64_NOSP),
    OP_state=ReadState(None, 2),
    OP_step=ImmediateOperand("step", 32),
    RES_RSP=WriteRegister(None, 0, R_RSP),
    RES_scratch=WriteRegister("scratch", 1, CLS_GR64_NOSP, early_clobber=True),
    RES_EFLAGS=WriteRegister(None, 2, R_EFLAGS),
    RES_state=WriteState(None, 3),
)
