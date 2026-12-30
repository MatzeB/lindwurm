"""x86 call frame information (doc/x86_unwind.md).

The rows come from the shared solver of asm_emit/unwind_rows.py; this
module says what x86 instructions do to the frame: pushes, pops, stack
adjustments, LEA and copies into RSP or RBP, stores relative to RSP or the
frame pointer, and the full 64-bit transfers between registers and slots.
The emitter calls `cfi_rows()` for a function with unwind tables. The
traps and loops that keep the caller's values (x86/trap.py) leave every
call some location; none at a call is an error.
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
    MIOperationName,
)
from mir.notes import Notes
from mir.registers import Register, assigned_register
from regalloc.callee_saves import saved_registers

from .callee_saves import PUSH_ORDER, X86_CALLEE_SAVE_HOOKS
from .combine import operand_value, result
from .conditional_tails import conditional_tails
from .gen.instructions import (
    I_ADD64ri32,
    I_LEA64r,
    I_MOV64mr,
    I_MOV64rm,
    I_MOV64rr,
    I_POP64r,
    I_PUSH64i32,
    I_PUSH64r,
    I_SUB64ri32,
    I_XCHG64rr,
)
from .gen.registers import CLS_GR64, R_RBP, R_RSP
from .operands import (
    AddressOperand,
    AddressProperties,
    ImmediateSource2Properties,
    immediate_number,
)
from .policy import function_policy
from .stack_probe import I_STACK_PROBE_FIXED, StackProbeProperties
from .traits import MAY_STORE


def x86_cfi_register(register: Register) -> str:
    """How `.cfi_*` directives name an x86 register: `%rbp`."""
    return f"%{register.asmname}"


# The return address the call pushed: on entry RSP is 8 below the CFA.
_ENTRY_OFFSET = -8
_SLOT = 8
# The bytes below RSP that the System V x86-64 ABI keeps signal handlers
# from overwriting.
_RED_ZONE = 128


def _offset_of(register: Register | None, frame: Frame) -> int | None:
    if register is R_RSP:
        return frame.stack
    if register is R_RBP:
        return frame.frame
    return None


def _frame_change(operation: Operation) -> FrameChange | None:
    rsp = defines(operation, R_RSP)
    rbp = defines(operation, R_RBP)
    if not rsp and not rbp:
        # A mask-only clobber kills saved locations without defining a
        # new stack or frame pointer in MIR.
        return None
    name = operation.name
    if name in (I_PUSH64r, I_PUSH64i32):
        return FrameChange(rsp, rbp, R_RSP, -_SLOT)
    if name is I_POP64r:
        return FrameChange(rsp, rbp, R_RSP, _SLOT, pop=True)
    if name is I_STACK_PROBE_FIXED:
        return FrameChange(rsp, rbp, R_RSP, -operation.props(StackProbeProperties).size)
    if name in (I_ADD64ri32, I_SUB64ri32):
        source = assigned_register(operand_value(operation, I_ADD64ri32.OP_src1))
        size = immediate_number(
            cast(ImmediateSource2Properties, operation.properties).src2
        )
        if size is not None and name is I_SUB64ri32:
            size = -size
        return FrameChange(rsp, rbp, source, size)
    if name is I_LEA64r:
        base, offset = _address(operation, "src")
        return FrameChange(rsp, rbp, base, offset)
    if name is I_MOV64rr:
        return FrameChange(rsp, rbp, assigned_register(operation.operands[0].value), 0)
    return FrameChange(rsp, rbp, None, 0)


def _address(operation: Operation, name: str) -> tuple[Register | None, int]:
    """A base and constant displacement, or no known base."""
    address = getattr(operation.properties, name)
    assert isinstance(address, AddressProperties)
    displacement = address.address
    if (
        address.base < 0
        or address.index >= 0
        or address.segment is not None
        or (
            displacement is not None and displacement.symbol_or_stackaddress is not None
        )
    ):
        return None, 0
    base = assigned_register(operation.operands[address.base].value)
    return base, 0 if displacement is None else displacement.offset


def _slot(operation: Operation, name: str, frame: Frame) -> int | None:
    """The offset from the CFA of a direct frame access, where known."""
    register, offset = _address(operation, name)
    base = _offset_of(register, frame)
    return None if base is None else base + offset


def _register(value_register: Register | None) -> Register | None:
    """A full 64-bit general purpose register, which can hold a caller's
    value; None for anything else."""
    return value_register if value_register in CLS_GR64 else None


def _whole(value: Value) -> Register | None:
    """The full register `value` is in, if it is in one."""
    constraint = value.type
    if getattr(constraint, "subregister_index", None) is not None:
        return None
    return _register(assigned_register(value))


def _stores(operation: Operation, frame: Frame) -> Ranges:
    """Written byte ranges relative to the CFA, None for a possible
    frame write at an unknown offset."""
    name = operation.name
    if name in (I_PUSH64r, I_PUSH64i32):
        if frame.stack is None:
            return None
        return ((frame.stack - _SLOT, frame.stack),)
    if not operation.has_trait(MAY_STORE) or not isinstance(name, MIOperationName):
        return ()
    ranges: list[tuple[int, int]] = []
    for spec in name.operands_results:
        if not isinstance(spec, AddressOperand) or spec.name is None:
            continue
        address = getattr(operation.properties, spec.name)
        assert isinstance(address, AddressProperties)
        base = (
            None
            if address.base < 0
            else assigned_register(operation.operands[address.base].value)
        )
        if address.index >= 0 or not (
            base is R_RSP or (base is R_RBP and frame.frame is not None)
        ):
            # Through a pointer or into an array: neither reaches a slot
            # holding a caller's value, which only direct accesses use. RBP
            # is a pointer like any other unless it is the frame pointer.
            continue
        if base is R_RSP and frame.stack is None:
            # Only dynamic allocas lose RSP's distance, and their function
            # addresses its frame through RBP: what it stores relative to
            # RSP is a call's stack argument, in the area allocated below
            # the arrays (x86/isel/_isel_dynamic_stack.py).
            continue
        start = _slot(operation, spec.name, frame)
        if start is None:
            return None
        ranges.append((start, start + max(spec.size // 8, 1)))
    return tuple(ranges)


def _copies(operation: Operation, frame: Frame, ranges: Ranges) -> Copies:
    """Full-width transfers, all reading the old locations."""
    name = operation.name
    source: Location | None
    destination: Location | None
    if name is I_MOV64rr:
        source = _whole(operation.operands[0].value)
        destination = _register(assigned_register(operation.results[0]))
    elif name is I_XCHG64rr:
        # Parallel-copy resolution can exchange two full registers. Both
        # old contents move, even though each operand is tied to its own
        # overwritten physical register.
        copied: list[tuple[Location, Location]] = []
        for source_spec, destination_spec in (
            (I_XCHG64rr.OP_src1, I_XCHG64rr.RES_dst2),
            (I_XCHG64rr.OP_src2, I_XCHG64rr.RES_dst1),
        ):
            source = _whole(operand_value(operation, source_spec))
            destination = _register(
                assigned_register(result(operation, destination_spec))
            )
            if source is not None and destination is not None:
                copied.append((source, destination))
        return tuple(copied)
    elif name is I_PUSH64r or name is I_MOV64mr:
        if not ranges:
            return ()
        source = _whole(
            operand_value(
                operation, I_PUSH64r.OP_reg if name is I_PUSH64r else I_MOV64mr.OP_src
            )
        )
        # Both write exactly one full slot.
        destination = ranges[0][0]
    elif name is I_POP64r:
        source = frame.stack
        destination = _register(assigned_register(result(operation, I_POP64r.RES_reg)))
    elif name is I_MOV64rm:
        source = _slot(operation, "src", frame)
        destination = _register(assigned_register(result(operation, I_MOV64rm.RES_dst)))
    else:
        return ()
    return () if source is None or destination is None else ((source, destination),)


def _red_zone(_function: MIFunction) -> int:
    return _RED_ZONE


def _kept(function: MIFunction) -> frozenset[Register]:
    return frozenset(saved_registers(function, X86_CALLEE_SAVE_HOOKS))


def _uses_frame_pointer(function: MIFunction) -> bool:
    return function_policy(function).has_frame_pointer


def _asynchronous(_function: MIFunction) -> bool:
    """x86 rows hold at every instruction."""
    return False


X86_UNWIND = UnwindTarget(
    stack=R_RSP,
    frame=R_RBP,
    entry_offset=_ENTRY_OFFSET,
    tracked=tuple(PUSH_ORDER),
    slot=_SLOT,
    red_zone=_red_zone,
    frame_change=_frame_change,
    stores=_stores,
    copies=_copies,
    kept=_kept,
    uses_frame_pointer=_uses_frame_pointer,
    synchronous=_asynchronous,
)


def cfi_rows(function: MIFunction, layout: list[Block]) -> CFIRows:
    """The rows of a laid-out x86 function (asm_emit/unwind_rows.py)."""
    return unwind_rows.cfi_rows(X86_UNWIND, function, layout)


def unwind_entry_states(function: MIFunction) -> dict[Block, object]:
    """`unwind_entry_states()` of asm_emit/unwind_rows.py for x86."""
    return unwind_rows.unwind_entry_states(X86_UNWIND, function)


def unwind_state_after(
    function: MIFunction, state: object, operations: Iterable[Operation]
) -> object:
    """`unwind_state_after()` of asm_emit/unwind_rows.py for x86."""
    return unwind_rows.unwind_state_after(X86_UNWIND, function, state, operations)


def cfi_notes(function: MIFunction) -> Notes:
    """The directives the emitter writes, as notes on the blocks and
    operations they belong to (`--print-analysis`): none for a function
    without unwind tables."""
    notes = Notes()
    if not function_policy(function).unwind_table:
        return notes
    rows = cfi_rows(function, conditional_tails(function).layout)
    for item, directives in (*rows.at_top.items(), *rows.after.items()):
        for directive in directives:
            notes.add(item, directive.assembly(x86_cfi_register))
    return notes
