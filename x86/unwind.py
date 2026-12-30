"""Call frame information of the final code (doc/x86_unwind.md).

`cfi_rows()` reads a laid-out function as the emitter is about to write it
and says which `.cfi_*` directives go where: at the top of a block whose
description differs from where the block before it in the layout left off,
and after each instruction behind which it changes. It needs nothing but the
MIR, which no earlier pass has to prepare for it; that the MIR suffices is
part of what it shows. The emitter calls it for a function with unwind
tables.

A row describes the frame before an instruction: the CFA, the stack pointer
before the call that entered the function, and where the caller's value of
each callee-saved register is. Forward data flows over the blocks find both.
One follows how far RSP, and RBP where a frame pointer is set up, are from
the CFA, through the instructions that move them; the CFA is described
relative to RBP while the frame pointer is established, otherwise relative
to RSP where its distance is known. Dynamic allocas leave RBP stable.
The other follows each caller value's register and frame-slot locations,
named by their offsets from the CFA: what copies, stores, reloads, pushes
and pops move, what
writes and call clobbers destroy, a slot left below RSP lost too, and where
paths meet, what all of them agree on.

Only frame changes participate in the first fixed point. With the frame
known, each instruction becomes a step with concrete slots and transfers
that the second fixed point and the layout walk can both use.

Each row names one location per register, a slot in preference, then the
register itself, then another register, keeping the location it named
before while that stays valid. The row at an instruction has to hold after
it as well where possible, and at a call it must: an unwinder reads a
caller's frame at the call, so only what the call preserves will do. The
traps and loops that keep the caller's values (x86/trap.py) leave every
call some location; none at a call is an error.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from dataclasses import dataclass, field
from enum import Enum
from functools import partial
from itertools import starmap
from typing import cast

from graph.dfs import postorder
from ir.ir import TERMINATOR, Block, Operation, Value, successor_blocks
from mir.mifunction import BLOCKS_LAYOUTED, MIFunction
from mir.mioperation import (
    IS_CALL,
    MI_CLOBBERS,
    MIOperationName,
    clobbered_register_units,
)
from mir.notes import Notes
from mir.registers import Register, assigned_register
from mir.traits import NO_CODE, UNSCHEDULED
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


class CFIKind(Enum):
    # CFA = register + offset.
    DEF_CFA = "def_cfa"
    # CFA = the CFA's register + offset.
    DEF_CFA_OFFSET = "def_cfa_offset"
    # CFA = register + the CFA's offset.
    DEF_CFA_REGISTER = "def_cfa_register"
    # The caller's value of register is at CFA + offset.
    OFFSET = "offset"
    # The caller's value of register is in register `other`.
    REGISTER = "register"
    # The caller's value of register is in itself, the CIE's rule.
    RESTORE = "restore"
    # The caller's value of register is lost.
    UNDEFINED = "undefined"


_WITH_OFFSET = frozenset((CFIKind.DEF_CFA, CFIKind.DEF_CFA_OFFSET, CFIKind.OFFSET))


@dataclass(slots=True, frozen=True)
class CFIDirective:
    kind: CFIKind
    register: Register | None = None
    offset: int = 0
    other: Register | None = None

    def assembly(self) -> str:
        arguments = [
            f"%{register.asmname}"
            for register in (self.register, self.other)
            if register is not None
        ]
        if self.kind in _WITH_OFFSET:
            arguments.append(f"{self.offset:d}")
        return f".cfi_{self.kind.value} {', '.join(arguments)}"


@dataclass(slots=True)
class CFIRows:
    """The directives at the top of blocks and after operations."""

    at_top: dict[Block, list[CFIDirective]] = field(default_factory=dict)
    after: dict[Operation, list[CFIDirective]] = field(default_factory=dict)


# The return address the call pushed: on entry RSP is 8 below the CFA.
_ENTRY_OFFSET = -8
_SLOT = 8
# The bytes below RSP that the System V x86-64 ABI keeps signal handlers
# from overwriting.
_RED_ZONE = 128

# Where a caller's value is: a full 64-bit register, or the 8-byte frame slot
# at this offset from the CFA.
type Location = Register | int
type Locations = tuple[frozenset[Location], ...]


@dataclass(slots=True, frozen=True)
class _Frame:
    """How far RSP and RBP are from the CFA (their value minus it), where
    known; None where not."""

    rsp: int | None
    rbp: int | None


@dataclass(slots=True, frozen=True)
class _State:
    frame: _Frame
    # For each register of PUSH_ORDER, where its caller's value is.
    locations: Locations


@dataclass(slots=True, frozen=True)
class _Row:
    """The CFA rule, CFA = register + offset, and for each register of
    PUSH_ORDER the location named for its caller's value, None for none."""

    register: Register
    offset: int
    saved: tuple[Location | None, ...]


_ENTRY = _State(
    _Frame(_ENTRY_OFFSET, None),
    tuple(frozenset((register,)) for register in PUSH_ORDER),
)
_INITIAL_ROW = _Row(R_RSP, -_ENTRY_OFFSET, tuple(PUSH_ORDER))


def _defines(operation: Operation, register: Register) -> bool:
    return any(assigned_register(result) is register for result in operation.results)


def _offset_of(register: Register | None, frame: _Frame) -> int | None:
    if register is R_RSP:
        return frame.rsp
    if register is R_RBP:
        return frame.rbp
    return None


@dataclass(slots=True)
class _FrameChange:
    """The frame registers defined and their new value as base + offset.
    A pop restoring RBP adjusts only RSP and loses RBP's known offset."""

    rsp: bool
    rbp: bool
    base: Register | None
    offset: int | None
    pop: bool = False


def _frame_change(operation: Operation) -> _FrameChange | None:
    rsp = _defines(operation, R_RSP)
    rbp = _defines(operation, R_RBP)
    if not rsp and not rbp:
        # A mask-only clobber kills saved locations without defining a
        # new stack or frame pointer in MIR.
        return None
    name = operation.name
    if name in (I_PUSH64r, I_PUSH64i32):
        return _FrameChange(rsp, rbp, R_RSP, -_SLOT)
    if name is I_POP64r:
        return _FrameChange(rsp, rbp, R_RSP, _SLOT, pop=True)
    if name is I_STACK_PROBE_FIXED:
        return _FrameChange(
            rsp, rbp, R_RSP, -operation.props(StackProbeProperties).size
        )
    if name in (I_ADD64ri32, I_SUB64ri32):
        source = assigned_register(operand_value(operation, I_ADD64ri32.OP_src1))
        size = immediate_number(
            cast(ImmediateSource2Properties, operation.properties).src2
        )
        if size is not None and name is I_SUB64ri32:
            size = -size
        return _FrameChange(rsp, rbp, source, size)
    if name is I_LEA64r:
        base, offset = _address(operation, "src")
        return _FrameChange(rsp, rbp, base, offset)
    if name is I_MOV64rr:
        return _FrameChange(rsp, rbp, assigned_register(operation.operands[0].value), 0)
    return _FrameChange(rsp, rbp, None, 0)


def _step_frame(change: _FrameChange, frame: _Frame) -> _Frame:
    base = _offset_of(change.base, frame)
    value = None
    if base is not None:
        # Only a known frame base makes this a frame adjustment. Ordinary
        # arithmetic using RBP as a general register can have a symbol.
        assert change.offset is not None
        value = base + change.offset
    rsp = value if change.rsp else frame.rsp
    rbp = frame.rbp
    if change.rbp:
        rbp = None if change.pop else value
    if rsp == frame.rsp and rbp == frame.rbp:
        return frame
    return _Frame(rsp, rbp)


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


def _slot(operation: Operation, name: str, frame: _Frame) -> int | None:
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


_FRAME_UNITS = R_RSP.register_units | R_RBP.register_units
type Ranges = tuple[tuple[int, int], ...] | None
type Copies = tuple[tuple[Location, Location], ...]


@dataclass(slots=True)
class _Step:
    """One instruction resolved against its final incoming frame."""

    operation: Operation
    after: _Frame
    units: int
    ranges: Ranges
    copies: Copies
    call: bool


def _written(operation: Operation) -> tuple[Operation, int, _FrameChange | None]:
    """All written units, including implicit results and clobber masks."""
    units = 0
    for value in operation.results:
        register = assigned_register(value)
        if register is not None:
            units |= register.register_units
    if operation.has_trait(MI_CLOBBERS):
        units |= clobbered_register_units(operation)
    return operation, units, _frame_change(operation) if units & _FRAME_UNITS else None


def _stores(operation: Operation, frame: _Frame) -> Ranges:
    """Written byte ranges relative to the CFA, None for a possible
    frame write at an unknown offset."""
    name = operation.name
    if name in (I_PUSH64r, I_PUSH64i32):
        if frame.rsp is None:
            return None
        return ((frame.rsp - _SLOT, frame.rsp),)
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
            base is R_RSP or (base is R_RBP and frame.rbp is not None)
        ):
            # Through a pointer or into an array: neither reaches a slot
            # holding a caller's value, which only direct accesses use. RBP
            # is a pointer like any other unless it is the frame pointer.
            continue
        if base is R_RSP and frame.rsp is None:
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


def _kept(location: Location, step: _Step) -> bool:
    if isinstance(location, Register):
        return not location.register_units & step.units
    if step.ranges is None:
        return False
    for start, end in step.ranges:
        if start < location + _SLOT and location < end:
            return False
    rsp = step.after.rsp
    # Where RSP's distance is unknown, a dynamic alloca has moved it below
    # the frame. Below RSP, a call's return address and the callee's frame
    # overwrite a slot; a signal handler's frame does only beyond the red
    # zone, as the System V ABI promises, so a pop leaves its slot valid.
    if rsp is None:
        return True
    return location >= (rsp if step.call else rsp - _RED_ZONE)


def _copies(operation: Operation, frame: _Frame, ranges: Ranges) -> Copies:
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
        source = frame.rsp
        destination = _register(assigned_register(result(operation, I_POP64r.RES_reg)))
    elif name is I_MOV64rm:
        source = _slot(operation, "src", frame)
        destination = _register(assigned_register(result(operation, I_MOV64rm.RES_dst)))
    else:
        return ()
    return () if source is None or destination is None else ((source, destination),)


def _resolve(
    frame: _Frame, operation: Operation, units: int, change: _FrameChange | None
) -> _Step:
    after = frame if change is None else _step_frame(change, frame)
    ranges = _stores(operation, frame)
    return _Step(
        operation,
        after,
        units,
        ranges,
        _copies(operation, frame, ranges),
        operation.has_trait(IS_CALL),
    )


def _step(step: _Step, before: Locations) -> Locations:
    """Apply the resolved transfers to one incoming set of locations."""
    locations: list[frozenset[Location]] | None = None
    for index, held in enumerate(before):
        kept = held
        for location in held:
            if not _kept(location, step):
                kept = kept.difference((location,))
        for source, location in step.copies:
            if source in held and location not in kept:
                kept = kept.union((location,))
        if kept is not held and kept != held:
            if locations is None:
                locations = list(before)
            locations[index] = kept
    return before if locations is None else tuple(locations)


def _solve[T](
    order: list[Block],
    entry: T,
    step: Callable[[Block, T], T],
    meet: Callable[[T, T], T],
) -> dict[Block, T]:
    """A forward data flow's value at the top of each block reachable from
    the entry, starting optimistically from what the first path brings."""
    at_entry: dict[Block, T] = {order[0]: entry}
    changed = True
    while changed:
        changed = False
        for block in order:
            value = at_entry.get(block)
            if value is None:
                continue
            value = step(block, value)
            for successor in successor_blocks(block):
                known = at_entry.get(successor)
                merged = value if known is None else meet(known, value)
                if merged != known:
                    at_entry[successor] = merged
                    changed = True
    return at_entry


def _frame_through(
    changes: dict[Block, list[_FrameChange]], block: Block, frame: _Frame
) -> _Frame:
    for change in changes[block]:
        frame = _step_frame(change, frame)
    return frame


def _meet_frames(a: _Frame, b: _Frame) -> _Frame:
    return _Frame(a.rsp if a.rsp == b.rsp else None, a.rbp if a.rbp == b.rbp else None)


def _locations_through(
    steps: dict[Block, list[_Step]], block: Block, locations: Locations
) -> Locations:
    for step in steps[block]:
        locations = _step(step, locations)
    return locations


def _meet_locations(a: Locations, b: Locations) -> Locations:
    if a is b:
        return a
    return tuple(starmap(_common_locations, zip(a, b, strict=True)))


def _common_locations(
    a: frozenset[Location], b: frozenset[Location]
) -> frozenset[Location]:
    return a if a is b else a & b


def _steps(order: list[Block]) -> tuple[dict[Block, _Frame], dict[Block, list[_Step]]]:
    """Resolve slots only after every incoming frame has converged. A
    location removed for a frame a later path disproves would not come back."""
    writes = {block: [_written(op) for op in _instructions(block)] for block in order}
    changes = {
        block: [change for _, _, change in block_writes if change is not None]
        for block, block_writes in writes.items()
    }
    frames = _solve(order, _ENTRY.frame, partial(_frame_through, changes), _meet_frames)
    steps: dict[Block, list[_Step]] = {}
    for block in order:
        frame = frames[block]
        resolved: list[_Step] = []
        for operation, units, change in writes.pop(block):
            step = _resolve(frame, operation, units, change)
            resolved.append(step)
            frame = step.after
        steps[block] = resolved
    return frames, steps


def _states_at_entry(
    function: MIFunction,
) -> tuple[dict[Block, _State], dict[Block, list[_Step]]]:
    order = list(reversed(postorder((function.entry(),), successor_blocks)))
    frames, steps = _steps(order)
    locations = _solve(
        order, _ENTRY.locations, partial(_locations_through, steps), _meet_locations
    )
    return {
        block: _State(frames[block], held) for block, held in locations.items()
    }, steps


def unwind_entry_states(function: MIFunction) -> dict[Block, object]:
    """What `cfi_rows()` starts from at the top of each block reachable from
    the entry: how far the stack and frame pointers are from the CFA, and
    where the callers' values of the callee-saved registers are. Blocks
    with equal states and equal instructions have the same rows, so one can
    stand for the other (scheduler/block_merging.py)."""
    states, _ = _states_at_entry(function)
    return dict(states)


def unwind_state_after(state: object, operations: Iterable[Operation]) -> object:
    """A state of `unwind_entry_states()` as it is behind `operations`, the
    first instructions of the block it belongs to."""
    assert isinstance(state, _State)
    for operation in operations:
        if not operation.has_trait(UNSCHEDULED):
            step = _resolve(state.frame, *_written(operation))
            state = _State(step.after, _step(step, state.locations))
    return state


def _instructions(block: Block) -> Iterable[Operation]:
    return (op for op in block.operations if not op.has_trait(UNSCHEDULED))


def _rank(
    location: Location, register: Register, current: Location | None
) -> tuple[int, int, int, str]:
    """A slot first, then the register itself, then another register; the
    current one first among equals."""
    if isinstance(location, int):
        return (0, location != current, location, "")
    kind = 1 if location is register else 2
    return (kind, location is not current, 0, location.name)


def _choose(
    register: Register, candidates: frozenset[Location], current: Location | None
) -> Location | None:
    """The location to name for `register`'s caller's value."""
    if not candidates:
        return None
    if len(candidates) == 1:
        return next(iter(candidates))
    return min(candidates, key=partial(_rank, register=register, current=current))


def _row(
    state: _State,
    after: _State | None,
    call: bool,
    current: _Row,
    function: MIFunction,
    kept: frozenset[Register],
) -> _Row:
    frame = state.frame
    if frame.rbp is not None and function_policy(function).has_frame_pointer:
        register, offset = R_RBP, -frame.rbp
    elif frame.rsp is not None:
        register, offset = R_RSP, -frame.rsp
    elif frame.rbp is not None:
        register, offset = R_RBP, -frame.rbp
    else:
        raise ValueError(
            f"@{function.name}: the CFA is neither RSP- nor RBP-relative here"
        )
    saved: list[Location | None] = []
    for index, register_saved in enumerate(PUSH_ORDER):
        if register_saved not in kept:
            # The caller does not expect it back (preserve_none): the rows
            # keep the CIE's rule, as llc's do.
            saved.append(current.saved[index])
            continue
        held = state.locations[index]
        both = (
            held if after is None else _common_locations(held, after.locations[index])
        )
        candidates = both if both or call else held
        location = _choose(register_saved, candidates, current.saved[index])
        if location is None and call:
            raise ValueError(
                f"@{function.name}: the caller's {register_saved.name} is lost "
                "at a call"
            )
        saved.append(location)
    return _Row(register, offset, tuple(saved))


def _directives(old: _Row, new: _Row) -> list[CFIDirective]:
    directives: list[CFIDirective] = []
    if old.register is not new.register or old.offset != new.offset:
        if old.register is new.register:
            directives.append(CFIDirective(CFIKind.DEF_CFA_OFFSET, offset=new.offset))
        elif old.offset == new.offset:
            directives.append(CFIDirective(CFIKind.DEF_CFA_REGISTER, new.register))
        else:
            directives.append(CFIDirective(CFIKind.DEF_CFA, new.register, new.offset))
    for register, before, location in zip(
        PUSH_ORDER, old.saved, new.saved, strict=True
    ):
        if location == before:
            continue
        if location is None:
            directives.append(CFIDirective(CFIKind.UNDEFINED, register))
        elif isinstance(location, int):
            directives.append(CFIDirective(CFIKind.OFFSET, register, location))
        elif location is register:
            directives.append(CFIDirective(CFIKind.RESTORE, register))
        else:
            directives.append(CFIDirective(CFIKind.REGISTER, register, other=location))
    return directives


def cfi_rows(function: MIFunction, layout: list[Block]) -> CFIRows:
    """The rows of a laid-out function whose code is that of `layout`, in this
    order: rows follow addresses, so each block is reconciled with the one
    before it."""
    assert function.has_property(BLOCKS_LAYOUTED)
    rows = CFIRows()
    at_entry, steps = _states_at_entry(function)
    kept = saved_registers(function, X86_CALLEE_SAVE_HOOKS)
    emitted = _INITIAL_ROW
    for block in layout:
        state = at_entry.get(block)
        if state is None:
            continue
        previous: Operation | None = None
        for step in steps[block]:
            operation = step.operation
            terminator = operation.has_trait(TERMINATOR)
            if terminator and operation.has_trait(NO_CODE):
                # An `unreachable` without an instruction to describe.
                break
            after = _State(step.after, _step(step, state.locations))
            row = _row(
                state,
                None if terminator else after,
                step.call,
                emitted,
                function,
                kept,
            )
            if row != emitted:
                directives = _directives(emitted, row)
                if previous is None:
                    rows.at_top[block] = directives
                else:
                    rows.after[previous] = directives
                emitted = row
            state = after
            previous = operation
            if terminator:
                break
    return rows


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
            notes.add(item, directive.assembly())
    return notes
