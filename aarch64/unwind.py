"""AArch64 call frame information (doc/unwind_rows.md).

The rows come from the shared solver of asm_emit/unwind_rows.py; this
module says what AArch64 instructions do to the frame: immediate additions
and subtractions on SP and FP move them, other writes leave them unknown;
STR, STUR and STP relative to SP or the frame pointer store bytes of the
frame; whole X moves, stores and reloads (pairs too) transfer a caller's
value. Register-offset accesses never reach a slot holding one.

The tracked registers are X19 to X28, FP and LR. The CIE names X30 as the
return column, so LR's caller's value is the return address; BL and BLR
write LR, so at a call it needs a slot or a register the call keeps, which
the solver checks against the state after the call.
"""

from __future__ import annotations

from collections.abc import Iterable
from typing import cast

from asm_emit import unwind_rows
from asm_emit.cfi import CFIRows
from asm_emit.unwind_rows import (
    Copies,
    Frame,
    FrameChange,
    Location,
    Ranges,
    UnwindTarget,
    defines,
)
from ir.ir import Block, Operation, Value
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterResult,
    MIOperationName,
    ReadRegister,
    RegisterClassResult,
)
from mir.registers import Register, assigned_register

from .gen import instructions as i
from .gen import registers as r
from .operands import Displacement
from .policy import AArch64Policy

_TRACKED = (
    r.R_X19,
    r.R_X20,
    r.R_X21,
    r.R_X22,
    r.R_X23,
    r.R_X24,
    r.R_X25,
    r.R_X26,
    r.R_X27,
    r.R_X28,
    r.R_FP,
    r.R_LR,
)
_SLOT = 8
# Darwin keeps signal handlers out of the 128 bytes below SP; AAPCS64 on
# Linux promises nothing there.
_DARWIN_RED_ZONE = 128

# The bytes each store writes at its address. Stores with a register
# offset go into arrays and never reach a tracked slot. Atomic stores and
# read-modify-writes (STLR, STLUR, CAS, SWP, LDADD and the rest of LSE)
# with SP as base reach only locals, never a save slot, so like stores
# through any other pointer they write no tracked location.
_STORES = {
    i.I_STPXi: 16,
    i.I_STPWi: 8,
    i.I_STPXpre: 16,
    i.I_STRXpre: 8,
    i.I_STRXui: 8,
    i.I_STURXi: 8,
    i.I_STRWui: 4,
    i.I_STURWi: 4,
    i.I_STRHHui: 2,
    i.I_STURHHi: 2,
    i.I_STRBBui: 1,
    i.I_STURBBi: 1,
}
_WHOLE_STORES = (i.I_STRXui, i.I_STURXi, i.I_STPXi, i.I_STPXpre, i.I_STRXpre)
_WHOLE_LOADS = (i.I_LDRXui, i.I_LDURXi, i.I_LDPXi, i.I_LDPXpost, i.I_LDRXpost)
_PAIRS = (i.I_STPXi, i.I_STPXpre, i.I_LDPXi, i.I_LDPXpost)
# Write-back forms: the base moves by the offset, before the access
# (pre-indexed) or after it (post-indexed, which reads the base itself).
_WRITEBACK = (i.I_STPXpre, i.I_STRXpre, i.I_LDPXpost, i.I_LDRXpost)
_POST_INDEXED = (i.I_LDPXpost, i.I_LDRXpost)


def register_name(reg: Register) -> str:
    return reg.sub_registers[r.AArch64SubReg.sub_32].asmname


def _amount(op: Operation) -> int:
    props = op.props(
        i.ADDXriProperties if op.name is i.I_ADDXri else i.SUBXriProperties
    )
    assert isinstance(props.imm, int)
    return props.imm << props.shift


def _frame_change(operation: Operation) -> FrameChange | None:
    stack = defines(operation, r.R_SP)
    frame = defines(operation, r.R_FP)
    if operation.name in _WRITEBACK:
        # The base moves by the offset; FP, if loaded, loses its known
        # distance from the CFA, as after x86's pop.
        return FrameChange(
            stack, frame, _base_register(operation), _offset(operation), pop=True
        )
    if operation.name in (i.I_ADDXri, i.I_SUBXri):
        amount = _amount(operation)
        return FrameChange(
            stack,
            frame,
            assigned_register(operation.operands[0].value),
            amount if operation.name is i.I_ADDXri else -amount,
        )
    return FrameChange(stack, frame, None, 0)


def _base_register(operation: Operation) -> Register | None:
    name = operation.name
    assert isinstance(name, MIOperationName)
    rn = name.OP_Rn
    assert isinstance(rn, ReadRegister)
    return assigned_register(operation.operands[rn.operand_index].value)


def _offset(operation: Operation) -> int:
    name = operation.name
    assert isinstance(name, MIOperationName)
    offset = cast(Displacement, operation.props(name.properties_type)).offset
    assert isinstance(offset, int)
    return offset


def _slot(operation: Operation, frame: Frame) -> int | None:
    """The CFA-relative address of an access relative to SP or the frame
    pointer, where known."""
    base = _base_register(operation)
    distance = (
        frame.stack if base is r.R_SP else frame.frame if base is r.R_FP else None
    )
    if distance is None:
        return None
    return distance + (0 if operation.name in _POST_INDEXED else _offset(operation))


def _stores(operation: Operation, frame: Frame) -> Ranges:
    size = _STORES.get(operation.name)
    if size is None:
        return ()
    start = _slot(operation, frame)
    if start is not None:
        return ((start, start + size),)
    if _base_register(operation) is r.R_SP:
        # SP at an unknown distance from the CFA: anywhere in the frame.
        return None
    # Through a pointer, FP included unless it is the frame pointer: it
    # cannot reach a slot holding a caller's value, which only direct
    # accesses use.
    return ()


def _whole(value: Value) -> Register | None:
    """The full X register `value` is in, if it is in one."""
    constraint = value.type
    if not isinstance(constraint, (FixedRegisterResult, RegisterClassResult)):
        return None
    if constraint.subregister_index is not None:
        return None
    register = assigned_register(value)
    return register if register in r.CLS_GPR64 else None


def _copies(operation: Operation, frame: Frame, ranges: Ranges) -> Copies:
    name = operation.name
    if name is i.I_ORRXrs:
        if (
            assigned_register(operation.operands[0].value) is not r.R_XZR
            or operation.props(i.ORRXrsProperties).shift
        ):
            return ()
        source = _whole(operation.operands[1].value)
        destination = _whole(operation.results[0])
        if source is None or destination is None:
            return ()
        return ((source, destination),)
    if name in _WHOLE_STORES:
        if not ranges:
            return ()
        start = ranges[0][0]
        count = 2 if name in _PAIRS else 1
        copied: list[tuple[Location, Location]] = []
        for index in range(count):
            source = _whole(operation.operands[index].value)
            if source is not None:
                copied.append((source, start + _SLOT * index))
        return tuple(copied)
    if name in _WHOLE_LOADS:
        start = _slot(operation, frame)
        if start is None:
            return ()
        count = 2 if name in _PAIRS else 1
        # The write-back result comes first.
        first = 1 if name in _POST_INDEXED else 0
        loaded: list[tuple[Location, Location]] = []
        for index in range(count):
            destination = _whole(operation.results[first + index])
            if destination is not None:
                loaded.append((start + _SLOT * index, destination))
        return tuple(loaded)
    return ()


def _red_zone(function: MIFunction) -> int:
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    return _DARWIN_RED_ZONE if policy.darwin else 0


def _kept(function: MIFunction) -> frozenset[Register]:
    kept = {assigned_register(argument) for argument in function.exit().arguments}
    return frozenset(register for register in _TRACKED if register in kept)


def _uses_frame_pointer(function: MIFunction) -> bool:
    """A frame record: FP saved in the frame and set up to point at it."""
    return any(slot.pushed is r.R_FP for slot in function.stack_objects)


def _synchronous(function: MIFunction) -> bool:
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    return not policy.async_unwind


AARCH64_UNWIND = UnwindTarget(
    stack=r.R_SP,
    frame=r.R_FP,
    entry_offset=0,
    tracked=_TRACKED,
    slot=_SLOT,
    red_zone=_red_zone,
    frame_change=_frame_change,
    stores=_stores,
    copies=_copies,
    kept=_kept,
    uses_frame_pointer=_uses_frame_pointer,
    synchronous=_synchronous,
    sort_offsets=True,
    register_only_cfa=False,
)


def cfi_rows(function: MIFunction, layout: list[Block]) -> CFIRows:
    """The rows of a laid-out AArch64 function (asm_emit/unwind_rows.py)."""
    return unwind_rows.cfi_rows(AARCH64_UNWIND, function, layout)


def unwind_entry_states(function: MIFunction) -> dict[Block, object]:
    """`unwind_entry_states()` of asm_emit/unwind_rows.py for AArch64: what
    block merging compares, so that blocks under different frames or save
    states are never taken for one another."""
    return unwind_rows.unwind_entry_states(AARCH64_UNWIND, function)


def unwind_state_after(
    function: MIFunction, state: object, operations: Iterable[Operation]
) -> object:
    """`unwind_state_after()` of asm_emit/unwind_rows.py for AArch64."""
    return unwind_rows.unwind_state_after(AARCH64_UNWIND, function, state, operations)
