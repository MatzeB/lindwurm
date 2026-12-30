"""Symbolic stack accesses and incoming vector argument saves.

READ_LR captures the incoming link before a call can clobber it.
READ_FP reads the frame record installed by the prologue.
READ_SP and WRITE_SP are state-ordered moves across a stack adjustment.
Keep the whole X register even for a W use. Scheduled order fixes a reload
after the store that reaches it. Both depend on the frame-ready state.
Lifetime markers of allocas travel with the stack pseudos to frame layout.
SAVE_VARARG_Q reads the incoming Q bank at entry. The integer backend
never defines these registers before the first call. Emit four STP pairs
using an address register so that even a large frame stays in reach.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Operation, Value
from mir.mifunction import MIFunction, get_stack_object_name
from mir.mioperation import (
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    ReadState,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    WriteState,
    add_mi_operand,
    mioperation_name,
)
from mir.mistack import StackObject, frame_setup
from mir.mistate import type_state
from mir.stack_model import StackModel
from mir.traits import NO_CODE

from .gen import registers as r


@dataclass(slots=True, unsafe_hash=True)
class StackProperties(MIOperationProperties):
    slot: StackObject = field(init=False)

    def frame_objects(self) -> tuple[StackObject]:
        return (self.slot,)


# A volatile guard read, including its address. Never expose a GOT
# pointer to CSE or to spilling across an overflowing store.
def _guard_load(name: str) -> MIOperationName:
    return mioperation_name(
        name,
        None,
        MIOperationProperties,
        (),
        namespace="aarch64",
        OP_state=ReadState(None, 0),
        RES_Rt=WriteRegister("Rt", 0, r.CLS_GPR64),
        RES_state=WriteState(None, 1),
    )


GUARD_DIRECT = _guard_load("guard_direct")
GUARD_GOT = _guard_load("guard_got")


# The incoming Q registers are opaque until vector allocation is supported.
SAVE_VARARG_Q = mioperation_name(
    "save_vararg_q",
    None,
    MIOperationProperties,
    (),
    namespace="aarch64",
    OP_Rn=ReadRegister("Rn", 0, r.CLS_GPR64),
    OP_state=ReadState(None, 1),
    RES_state=WriteState(None, 0),
)
VARARG_Q_PAIRS = 4


# The state dependency keeps changes to SP ordered with calls and memory.
READ_FP = mioperation_name(
    "read_fp",
    None,
    MIOperationProperties,
    (),
    namespace="aarch64",
    OP_state=ReadState(None, 0),
    RES_Rd=WriteRegister("Rd", 0, r.CLS_GPR64),
    RES_state=WriteState(None, 1),
)
READ_LR = mioperation_name(
    "read_lr",
    None,
    MIOperationProperties,
    (),
    namespace="aarch64",
    OP_LR=ReadRegister(None, 0, r.R_LR),
    OP_state=ReadState(None, 1),
    RES_Rd=WriteRegister("Rd", 0, r.CLS_GPR64),
    RES_state=WriteState(None, 1),
)
READ_SP = mioperation_name(
    "read_sp",
    None,
    MIOperationProperties,
    (),
    namespace="aarch64",
    OP_SP=ReadRegister(None, 0, r.R_SP),
    OP_state=ReadState(None, 1),
    RES_Rd=WriteRegister("Rd", 0, r.CLS_GPR64),
    RES_state=WriteState(None, 1),
)
WRITE_SP = mioperation_name(
    "write_sp",
    None,
    MIOperationProperties,
    (),
    namespace="aarch64",
    OP_Rn=ReadRegister("Rn", 0, r.CLS_GPR64),
    OP_state=ReadState(None, 1),
    RES_SP=WriteRegister(None, 0, r.R_SP),
    RES_state=WriteState(None, 1),
)


STACK_ADDRESS = mioperation_name(
    "stack_address",
    None,
    StackProperties,
    (),
    namespace="aarch64",
    RES_Rd=WriteRegister("Rd", 0, r.CLS_GPR64),
    OP_state=ReadState(None, 0),
)
STACK_STORE = mioperation_name(
    "stack_store",
    None,
    StackProperties,
    (),
    namespace="aarch64",
    OP_Rt=ReadRegister("Rt", 0, r.CLS_GPR64),
    OP_state=ReadState(None, 1),
    RES_state=WriteState(None, 0),
)
STACK_LOAD = mioperation_name(
    "stack_load",
    None,
    StackProperties,
    (),
    namespace="aarch64",
    RES_Rt=WriteRegister("Rt", 0, r.CLS_GPR64),
    OP_state=ReadState(None, 0),
    RES_state=WriteState(None, 1),
)


# Whole-object lifetime boundaries of a static alloca, kept for frame
# layout: objects with disjoint proven regions share storage
# (regalloc/frame_layout.py). They emit nothing; frame lowering removes them.
LIFETIME_START = mioperation_name(
    "LIFETIME_START",
    None,
    StackProperties,
    (NO_CODE,),
    namespace="aarch64",
    OP_state=ReadState(None, 0),
    RES_state=WriteState(None, 0),
)
LIFETIME_END = mioperation_name(
    "LIFETIME_END",
    None,
    StackProperties,
    (NO_CODE,),
    namespace="aarch64",
    OP_state=ReadState(None, 0),
    RES_state=WriteState(None, 0),
)
LIFETIME_MARKERS = (LIFETIME_START, LIFETIME_END)


def make_spill_slot(_: Value) -> StackObject:
    return StackObject(8, 8, does_not_escape=True, model=StackModel.DIRECT_ACCESSES)


def _access(before: Operation, slot: StackObject, value: Value | None) -> Value:
    block = before.block
    function = block.parent
    assert isinstance(function, MIFunction)
    get_stack_object_name(function, slot)
    state = frame_setup(function)
    op = Operation(
        STACK_LOAD if value is None else STACK_STORE, block, StackProperties()
    )
    op.props(StackProperties).slot = slot
    if value is None:
        op.add_result(RegisterClassResult(r.CLS_GPR64))
    else:
        add_mi_operand(op, RegisterClassOperand(r.CLS_GPR64), value)
    add_mi_operand(op, type_state, state)
    op.add_result(type_state)
    block.operations.insert(block.operations.index(before), op)
    return op.results[0]


def spill(before: Operation, value: Value, slot: StackObject) -> Value:
    return _access(before, slot, value)


def reload(before: Operation, slot: StackObject) -> Value:
    return _access(before, slot, None)
