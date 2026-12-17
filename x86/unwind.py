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

from .callee_saves import PUSH_ORDER, saved_registers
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
from .operands import AddressOperand, AddressProperties, ImmediateSource2Properties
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


def _defined_offset(operation: Operation, frame: _Frame) -> int | None:
    """How far the RSP or RBP `operation` defines is from the CFA."""
    name = operation.name
    if name in (I_PUSH64r, I_PUSH64i32):
        return None if frame.rsp is None else frame.rsp - _SLOT
    if name is I_POP64r:
        return None if frame.rsp is None else frame.rsp + _SLOT
    if name is I_STACK_PROBE_FIXED:
        size = operation.props(StackProbeProperties).size
        return None if frame.rsp is None else frame.rsp - size
    if name in (I_ADD64ri32, I_SUB64ri32):
        source = _offset_of(
            assigned_register(operand_value(operation, I_ADD64ri32.OP_src1)), frame
        )
        if source is None:
            return None
        size = cast(ImmediateSource2Properties, operation.properties).src2
        assert isinstance(size, int)  # Frame code moves RSP by numbers.
        return source + size if name is I_ADD64ri32 else source - size
    if name is I_LEA64r:
        return _slot(operation, "src", frame)
    if name is I_MOV64rr:
        return _offset_of(assigned_register(operation.operands[0].value), frame)
    return None


def _step_frame(operation: Operation, frame: _Frame) -> _Frame:
    rsp, rbp = frame.rsp, frame.rbp
    if _defines(operation, R_RSP):
        rsp = _defined_offset(operation, frame)
    if _defines(operation, R_RBP):
        # A pop into RBP defines RSP too; only the RSP result moves by 8.
        rbp = None if operation.name is I_POP64r else _defined_offset(operation, frame)
    if rsp == frame.rsp and rbp == frame.rbp:
        return frame
    return _Frame(rsp, rbp)


def _slot(operation: Operation, name: str, frame: _Frame) -> int | None:
    """The offset from the CFA that the address `name` of `operation` names,
    if it is a constant distance from RSP or RBP and that one's is known."""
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
        return None
    base = _offset_of(assigned_register(operation.operands[address.base].value), frame)
    if base is None:
        return None
    return base + (0 if displacement is None else displacement.offset)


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


def _written(
    operation: Operation, frame: _Frame
) -> tuple[int, list[tuple[int, int]] | None]:
    """The register units `operation` writes, and the frame byte ranges it
    stores to, as offsets from the CFA: None where it stores relative to RSP
    at an unknown distance. A store through any other pointer, or
    with an index, cannot reach a slot holding a caller's value: those
    slots never escape, and only direct accesses share their offsets
    (x86/stack_ssa.py)."""
    units = 0
    for value in operation.results:
        register = assigned_register(value)
        if register is not None:
            units |= register.register_units
    if operation.has_trait(MI_CLOBBERS):
        units |= clobbered_register_units(operation)
    name = operation.name
    if name in (I_PUSH64r, I_PUSH64i32):
        if frame.rsp is None:
            return units, None
        return units, [(frame.rsp - _SLOT, frame.rsp)]
    ranges: list[tuple[int, int]] = []
    if not operation.has_trait(MAY_STORE) or not isinstance(name, MIOperationName):
        return units, ranges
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
            return units, None
        ranges.append((start, start + max(spec.size // 8, 1)))
    return units, ranges


def _kept(
    location: Location,
    units: int,
    ranges: list[tuple[int, int]] | None,
    rsp: int | None,
    call: bool,
) -> bool:
    if isinstance(location, Register):
        return not location.register_units & units
    if ranges is None:
        return False
    if any(start < location + _SLOT and location < end for start, end in ranges):
        return False
    # Where RSP's distance is unknown, a dynamic alloca has moved it below
    # the frame. Below RSP, a call's return address and the callee's frame
    # overwrite a slot; a signal handler's frame does only beyond the red
    # zone, as the System V ABI promises, so a pop leaves its slot valid.
    if rsp is None:
        return True
    return location >= (rsp if call else rsp - _RED_ZONE)


def _copied(
    operation: Operation, frame: _Frame, locations: frozenset[Location]
) -> tuple[Location, ...]:
    """Where `operation` copies a caller's value held in `locations`."""
    name = operation.name
    if name is I_MOV64rr:
        source = _whole(operation.operands[0].value)
        destination = _register(assigned_register(operation.results[0]))
        if source in locations and destination is not None:
            return (destination,)
    elif name is I_XCHG64rr:
        # Parallel-copy resolution can exchange two full registers. Both
        # old contents move, even though each operand is tied to its own
        # overwritten physical register.
        copied: list[Location] = []
        for source_spec, destination_spec in (
            (I_XCHG64rr.OP_src1, I_XCHG64rr.RES_dst2),
            (I_XCHG64rr.OP_src2, I_XCHG64rr.RES_dst1),
        ):
            source = _whole(operand_value(operation, source_spec))
            destination = _register(
                assigned_register(result(operation, destination_spec))
            )
            if source in locations and destination is not None:
                copied.append(destination)
        return tuple(copied)
    elif name is I_PUSH64r:
        if _whole(operand_value(operation, I_PUSH64r.OP_reg)) in locations and (
            frame.rsp is not None
        ):
            return (frame.rsp - _SLOT,)
    elif name is I_POP64r:
        destination = _register(assigned_register(result(operation, I_POP64r.RES_reg)))
        if frame.rsp in locations and destination is not None:
            return (destination,)
    elif name is I_MOV64mr:
        if _whole(operand_value(operation, I_MOV64mr.OP_src)) in locations:
            slot = _slot(operation, "dst", frame)
            if slot is not None:
                return (slot,)
    elif name is I_MOV64rm:
        slot = _slot(operation, "src", frame)
        destination = _register(assigned_register(result(operation, I_MOV64rm.RES_dst)))
        if slot is not None and slot in locations and destination is not None:
            return (destination,)
    return ()


def _step(operation: Operation, state: _State) -> _State:
    """The state after `operation`."""
    frame = state.frame
    after = _step_frame(operation, frame)
    units, ranges = _written(operation, frame)
    call = operation.has_trait(IS_CALL)
    locations: list[frozenset[Location]] | None = None
    for index, held in enumerate(state.locations):
        kept = held
        for location in held:
            if not _kept(location, units, ranges, after.rsp, call):
                kept = kept.difference((location,))
        for location in _copied(operation, frame, held):
            if location not in kept:
                kept = kept.union((location,))
        if kept is not held and kept != held:
            if locations is None:
                locations = list(state.locations)
            locations[index] = kept
    if locations is not None:
        return _State(after, tuple(locations))
    return state if after is frame else _State(after, state.locations)


def _solve[T](
    function: MIFunction,
    entry: T,
    step: Callable[[Block, T], T],
    meet: Callable[[T, T], T],
) -> dict[Block, T]:
    """A forward data flow's value at the top of each block reachable from
    the entry, starting optimistically from what the first path brings."""
    order = list(reversed(postorder((function.entry(),), successor_blocks)))
    at_entry: dict[Block, T] = {function.entry(): entry}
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


def _frame_through(block: Block, frame: _Frame) -> _Frame:
    for operation in _instructions(block):
        frame = _step_frame(operation, frame)
    return frame


def _meet_frames(a: _Frame, b: _Frame) -> _Frame:
    return _Frame(a.rsp if a.rsp == b.rsp else None, a.rbp if a.rbp == b.rbp else None)


def _locations_through(
    frames: dict[Block, _Frame], block: Block, state: _State
) -> _State:
    """Through `block`, from its frame as `frames` has it."""
    state = _State(frames[block], state.locations)
    for operation in _instructions(block):
        state = _step(operation, state)
    return state


def _meet_locations(a: _State, b: _State) -> _State:
    """Both states enter one block, whose frame is already known."""
    if a.locations is b.locations:
        return a
    return _State(
        a.frame,
        tuple(starmap(_common_locations, zip(a.locations, b.locations, strict=True))),
    )


def _common_locations(
    a: frozenset[Location], b: frozenset[Location]
) -> frozenset[Location]:
    return a if a is b else a & b


def _states_at_entry(function: MIFunction) -> dict[Block, _State]:
    """The state at the top of each block reachable from the entry. The
    frame comes first, to its fixed point: which stores reach which slots
    depends on it, and a location removed by a frame a later path disproves
    would not come back."""
    frames = _solve(function, _ENTRY.frame, _frame_through, _meet_frames)
    states = _solve(
        function, _ENTRY, partial(_locations_through, frames), _meet_locations
    )
    return {
        block: _State(frames[block], state.locations) for block, state in states.items()
    }


def unwind_entry_states(function: MIFunction) -> dict[Block, object]:
    """What `cfi_rows()` starts from at the top of each block reachable from
    the entry: how far the stack and frame pointers are from the CFA, and
    where the callers' values of the callee-saved registers are. Blocks
    with equal states and equal instructions have the same rows, so one can
    stand for the other (scheduler/block_merging.py)."""
    return dict(_states_at_entry(function))


def unwind_state_after(state: object, operations: Iterable[Operation]) -> object:
    """A state of `unwind_entry_states()` as it is behind `operations`, the
    first instructions of the block it belongs to."""
    assert isinstance(state, _State)
    for operation in operations:
        if not operation.has_trait(UNSCHEDULED):
            state = _step(operation, state)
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
    return min(candidates, key=partial(_rank, register=register, current=current))


def _row(
    state: _State, after: _State | None, call: bool, current: _Row, function: MIFunction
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
    kept = saved_registers(function)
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
    at_entry = _states_at_entry(function)
    emitted = _INITIAL_ROW
    for block in layout:
        state = at_entry.get(block)
        if state is None:
            continue
        previous: Operation | None = None
        for operation in _instructions(block):
            after = _step(operation, state)
            terminator = operation.has_trait(TERMINATOR)
            if terminator and operation.has_trait(NO_CODE):
                # An `unreachable` without an instruction to describe.
                break
            row = _row(
                state,
                None if terminator else after,
                operation.has_trait(IS_CALL),
                emitted,
                function,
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
