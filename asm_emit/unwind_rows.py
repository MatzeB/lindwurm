"""Call frame information read off the final code (doc/unwind_rows.md).

`cfi_rows()` reads a laid-out function as the emitter is about to write it
and says which `.cfi_*` directives go where: at the top of a block whose
description differs from where the block before it in the layout left off,
and after each instruction behind which it changes. It needs nothing but the
MIR, which no earlier pass has to prepare for it; that the MIR suffices is
part of what it shows.

A row describes the frame before an instruction: the CFA, the stack pointer
before the call that entered the function, and where the caller's value of
each tracked register is. Forward data flows over the blocks find both.
One follows how far the stack pointer, and the frame pointer where one is
set up, are from the CFA, through the instructions that move them; the CFA
is described relative to the frame pointer while it is established,
otherwise relative to the stack pointer where its distance is known. The
other follows each caller value's register and frame-slot locations, named
by their offsets from the CFA: what copies, stores and reloads move, what
writes and call clobbers destroy, a slot left below the stack pointer lost
too, and where paths meet, what all of them agree on.

Only frame changes participate in the first fixed point. With the frame
known, each instruction becomes a step with concrete slots and transfers
that the second fixed point and the layout walk can both use.

Each row names one location per register, a slot in preference, then the
register itself, then another register, keeping the location it named
before while that stays valid. The row at an instruction has to hold after
it as well where possible, and at a call it must: an unwinder reads a
caller's frame at the call, so only what the call preserves will do. None
at a call is an error.

What is target-specific is in an `UnwindTarget`: the stack and frame
pointer, where the CFA is on entry, the registers tracked, and classifiers
of what an instruction does to the frame, which bytes it stores and which
full-width values it moves.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from dataclasses import dataclass
from functools import partial
from itertools import starmap

from asm_emit.cfi import CFIDirective, CFIKind, CFIRows
from graph.dfs import postorder
from ir.ir import TERMINATOR, Block, Operation, successor_blocks
from mir.mifunction import BLOCKS_LAYOUTED, MIFunction
from mir.mioperation import IS_CALL, MI_CLOBBERS, clobbered_register_units
from mir.registers import Register, assigned_register
from mir.traits import NO_CODE, UNSCHEDULED

# Where a caller's value is: a full register, or the frame slot at this
# offset from the CFA.
type Location = Register | int
type Locations = tuple[frozenset[Location], ...]
type Ranges = tuple[tuple[int, int], ...] | None
type Copies = tuple[tuple[Location, Location], ...]


@dataclass(slots=True, frozen=True)
class Frame:
    """How far the stack and frame pointer are from the CFA (their value
    minus it), where known; None where not."""

    stack: int | None
    frame: int | None


@dataclass(slots=True)
class FrameChange:
    """The frame registers defined and their new value as base + offset.
    A pop restoring the frame pointer adjusts only the stack pointer and
    loses the frame pointer's known offset."""

    stack: bool
    frame: bool
    base: Register | None
    offset: int | None
    pop: bool = False


@dataclass(slots=True, frozen=True)
class UnwindTarget:
    """What `cfi_rows()` needs to know of a target."""

    stack: Register
    frame: Register
    # The stack pointer minus the CFA on entry.
    entry_offset: int
    # The registers whose callers' values the rows describe, in order.
    tracked: tuple[Register, ...]
    # The width of a frame slot holding a tracked register.
    slot: int
    # The bytes below the stack pointer no signal handler overwrites.
    red_zone: Callable[[MIFunction], int]
    # What an instruction writing the stack or frame pointer does; None
    # for a write by a clobber mask alone.
    frame_change: Callable[[Operation], FrameChange | None]
    # The bytes an instruction writes, relative to the CFA; None for a
    # possible frame write at an unknown offset.
    stores: Callable[[Operation, Frame], Ranges]
    # Full-width transfers, all reading the old locations, given the
    # incoming frame and the instruction's stores.
    copies: Callable[[Operation, Frame, Ranges], Copies]
    # The registers whose callers expect their values back.
    kept: Callable[[MIFunction], frozenset[Register]]
    # Whether the CFA follows the frame pointer while it is established.
    uses_frame_pointer: Callable[[MIFunction], bool]
    # Whether rows need to hold only at calls (synchronous tables).
    synchronous: Callable[[MIFunction], bool]
    # Order the directives of a change as llc does on AArch64: behind an
    # instruction the saves in address order; for a whole row, at a block's
    # top or in synchronous tables, the saves from the CFA down and the
    # restores last register first.
    sort_offsets: bool = False
    # Name a new CFA register alone where the offset stays; otherwise give
    # register and offset, as llc does on AArch64.
    register_only_cfa: bool = True


@dataclass(slots=True, frozen=True)
class _State:
    frame: Frame
    # For each tracked register, where its caller's value is.
    locations: Locations


@dataclass(slots=True, frozen=True)
class _Row:
    """The CFA rule, CFA = register + offset, and for each tracked register
    the location named for its caller's value, None for none."""

    register: Register
    offset: int
    saved: tuple[Location | None, ...]


def _entry(target: UnwindTarget) -> _State:
    return _State(
        Frame(target.entry_offset, None),
        tuple(frozenset((register,)) for register in target.tracked),
    )


def _initial_row(target: UnwindTarget) -> _Row:
    return _Row(target.stack, -target.entry_offset, target.tracked)


def _offset_of(
    target: UnwindTarget, register: Register | None, frame: Frame
) -> int | None:
    if register is target.stack:
        return frame.stack
    if register is target.frame:
        return frame.frame
    return None


def _step_frame(target: UnwindTarget, change: FrameChange, frame: Frame) -> Frame:
    base = _offset_of(target, change.base, frame)
    value = None
    if base is not None:
        # Only a known frame base makes this a frame adjustment. Ordinary
        # arithmetic using the frame pointer as a general register can
        # have a symbol.
        assert change.offset is not None
        value = base + change.offset
    stack = value if change.stack else frame.stack
    frame_value = frame.frame
    if change.frame:
        frame_value = None if change.pop else value
    if stack == frame.stack and frame_value == frame.frame:
        return frame
    return Frame(stack, frame_value)


@dataclass(slots=True)
class _Step:
    """One instruction resolved against its final incoming frame."""

    operation: Operation
    after: Frame
    units: int
    ranges: Ranges
    copies: Copies
    call: bool


def defines(operation: Operation, register: Register) -> bool:
    return any(assigned_register(result) is register for result in operation.results)


def _written(
    target: UnwindTarget, operation: Operation
) -> tuple[Operation, int, FrameChange | None]:
    """All written units, including implicit results and clobber masks."""
    units = 0
    for value in operation.results:
        register = assigned_register(value)
        if register is not None:
            units |= register.register_units
    if operation.has_trait(MI_CLOBBERS):
        units |= clobbered_register_units(operation)
    frame_units = target.stack.register_units | target.frame.register_units
    if not units & frame_units:
        return operation, units, None
    if not defines(operation, target.stack) and not defines(operation, target.frame):
        # A mask-only clobber kills saved locations without defining a
        # new stack or frame pointer in MIR.
        return operation, units, None
    return operation, units, target.frame_change(operation)


def _kept(target: UnwindTarget, red_zone: int, location: Location, step: _Step) -> bool:
    if isinstance(location, Register):
        return not location.register_units & step.units
    if step.ranges is None:
        return False
    for start, end in step.ranges:
        if start < location + target.slot and location < end:
            return False
    stack = step.after.stack
    # Where the stack pointer's distance is unknown, a dynamic alloca has
    # moved it below the frame. Below it, a call's return address and the
    # callee's frame overwrite a slot; a signal handler's frame does only
    # beyond the red zone, so a pop leaves its slot valid there.
    if stack is None:
        return True
    return location >= (stack if step.call else stack - red_zone)


def _resolve(
    target: UnwindTarget,
    frame: Frame,
    operation: Operation,
    units: int,
    change: FrameChange | None,
) -> _Step:
    after = frame if change is None else _step_frame(target, change, frame)
    ranges = target.stores(operation, frame)
    return _Step(
        operation,
        after,
        units,
        ranges,
        target.copies(operation, frame, ranges),
        operation.has_trait(IS_CALL),
    )


@dataclass(slots=True, frozen=True)
class _Context:
    target: UnwindTarget
    red_zone: int


def _step(context: _Context, step: _Step, before: Locations) -> Locations:
    """Apply the resolved transfers to one incoming set of locations."""
    locations: list[frozenset[Location]] | None = None
    for index, held in enumerate(before):
        kept = held
        for location in held:
            if not _kept(context.target, context.red_zone, location, step):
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
    target: UnwindTarget,
    changes: dict[Block, list[FrameChange]],
    block: Block,
    frame: Frame,
) -> Frame:
    for change in changes[block]:
        frame = _step_frame(target, change, frame)
    return frame


def _meet_frames(a: Frame, b: Frame) -> Frame:
    return Frame(
        a.stack if a.stack == b.stack else None,
        a.frame if a.frame == b.frame else None,
    )


def _locations_through(
    context: _Context,
    steps: dict[Block, list[_Step]],
    block: Block,
    locations: Locations,
) -> Locations:
    for step in steps[block]:
        locations = _step(context, step, locations)
    return locations


def _meet_locations(a: Locations, b: Locations) -> Locations:
    if a is b:
        return a
    return tuple(starmap(_common_locations, zip(a, b, strict=True)))


def _common_locations(
    a: frozenset[Location], b: frozenset[Location]
) -> frozenset[Location]:
    return a if a is b else a & b


def _steps(
    target: UnwindTarget, order: list[Block]
) -> tuple[dict[Block, Frame], dict[Block, list[_Step]]]:
    """Resolve slots only after every incoming frame has converged. A
    location removed for a frame a later path disproves would not come back."""
    writes = {
        block: [_written(target, op) for op in _instructions(block)] for block in order
    }
    changes = {
        block: [change for _, _, change in block_writes if change is not None]
        for block, block_writes in writes.items()
    }
    frames = _solve(
        order,
        _entry(target).frame,
        partial(_frame_through, target, changes),
        _meet_frames,
    )
    steps: dict[Block, list[_Step]] = {}
    for block in order:
        frame = frames[block]
        resolved: list[_Step] = []
        for operation, units, change in writes.pop(block):
            step = _resolve(target, frame, operation, units, change)
            resolved.append(step)
            frame = step.after
        steps[block] = resolved
    return frames, steps


def _states_at_entry(
    context: _Context, function: MIFunction
) -> tuple[dict[Block, _State], dict[Block, list[_Step]]]:
    order = list(reversed(postorder((function.entry(),), successor_blocks)))
    frames, steps = _steps(context.target, order)
    locations = _solve(
        order,
        _entry(context.target).locations,
        partial(_locations_through, context, steps),
        _meet_locations,
    )
    return {
        block: _State(frames[block], held) for block, held in locations.items()
    }, steps


def _context(target: UnwindTarget, function: MIFunction) -> _Context:
    return _Context(target, target.red_zone(function))


def unwind_entry_states(
    target: UnwindTarget, function: MIFunction
) -> dict[Block, object]:
    """What `cfi_rows()` starts from at the top of each block reachable from
    the entry: how far the stack and frame pointers are from the CFA, and
    where the callers' values of the tracked registers are. Blocks with
    equal states and equal instructions have the same rows, so one can
    stand for the other (scheduler/block_merging.py)."""
    states, _ = _states_at_entry(_context(target, function), function)
    return dict(states)


def unwind_state_after(
    target: UnwindTarget,
    function: MIFunction,
    state: object,
    operations: Iterable[Operation],
) -> object:
    """A state of `unwind_entry_states()` as it is behind `operations`, the
    first instructions of the block it belongs to."""
    assert isinstance(state, _State)
    context = _context(target, function)
    for operation in operations:
        if not operation.has_trait(UNSCHEDULED):
            step = _resolve(target, state.frame, *_written(target, operation))
            state = _State(step.after, _step(context, step, state.locations))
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
    target: UnwindTarget,
    state: _State,
    after: _State | None,
    call: bool,
    current: _Row,
    function: MIFunction,
    kept: frozenset[Register],
) -> _Row:
    frame = state.frame
    if frame.frame is not None and target.uses_frame_pointer(function):
        register, offset = target.frame, -frame.frame
    elif frame.stack is not None:
        register, offset = target.stack, -frame.stack
    elif frame.frame is not None:
        register, offset = target.frame, -frame.frame
    else:
        raise ValueError(
            f"@{function.name}: the CFA is neither {target.stack.name}- nor "
            f"{target.frame.name}-relative here"
        )
    saved: list[Location | None] = []
    for index, register_saved in enumerate(target.tracked):
        if register_saved not in kept:
            # The caller does not expect it back (preserve_none): the rows
            # keep the CIE's rule, as llc's do.
            saved.append(current.saved[index])
            continue
        held = state.locations[index]
        if call and after is not None:
            # The callee runs with this row: only what holds after the
            # call's own writes will do, so LR, which BL writes, needs a
            # slot or a register the call keeps.
            candidates = after.locations[index]
        else:
            both = (
                held
                if after is None
                else _common_locations(held, after.locations[index])
            )
            candidates = both or held
        location = _choose(register_saved, candidates, current.saved[index])
        if location is None and call:
            raise ValueError(
                f"@{function.name}: the caller's {register_saved.name} is lost "
                "at a call"
            )
        saved.append(location)
    return _Row(register, offset, tuple(saved))


def _directives(
    target: UnwindTarget, old: _Row, new: _Row, whole: bool = False
) -> list[CFIDirective]:
    directives: list[CFIDirective] = []
    if old.register is not new.register or old.offset != new.offset:
        if old.register is new.register:
            directives.append(CFIDirective(CFIKind.DEF_CFA_OFFSET, offset=new.offset))
        elif old.offset == new.offset and target.register_only_cfa:
            directives.append(CFIDirective(CFIKind.DEF_CFA_REGISTER, new.register))
        else:
            directives.append(CFIDirective(CFIKind.DEF_CFA, new.register, new.offset))
    for register, before, location in zip(
        target.tracked, old.saved, new.saved, strict=True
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
    if target.sort_offsets:
        directives.sort(key=partial(_directive_key, target.tracked, whole))
    return directives


def _directive_key(
    tracked: tuple[Register, ...], whole: bool, directive: CFIDirective
) -> tuple[int, int]:
    """CFA rules first, then the saves by their offsets, then the rest; for
    a whole row the saves from the CFA down and restores last first."""
    if directive.kind is CFIKind.OFFSET:
        return (1, -directive.offset if whole else directive.offset)
    if directive.kind in (
        CFIKind.DEF_CFA,
        CFIKind.DEF_CFA_OFFSET,
        CFIKind.DEF_CFA_REGISTER,
    ):
        return (0, 0)
    if whole and directive.kind is CFIKind.RESTORE:
        assert directive.register is not None
        return (2, -tracked.index(directive.register))
    return (2, 0)


def cfi_rows(
    target: UnwindTarget, function: MIFunction, layout: list[Block]
) -> CFIRows:
    """The rows of a laid-out function whose code is that of `layout`, in this
    order: rows follow addresses, so each block is reconciled with the one
    before it.

    With synchronous tables rows are needed at calls and at the end of the
    first prologue: the first instruction that leaves a row other than the
    entry row unchanged while none has been written. Compact unwind reads
    the rows too, so a leaf with a frame needs them. The walk compares the
    row needed there with the last one written, and writes the change where
    the row last changed before: behind that instruction, or at the top of
    the block whose entry brought it."""
    assert function.has_property(BLOCKS_LAYOUTED)
    rows = CFIRows()
    context = _context(target, function)
    at_entry, steps = _states_at_entry(context, function)
    kept = target.kept(function)
    synchronous = target.synchronous(function)
    initial = emitted = _initial_row(target)
    # The row in effect in the code, and where it last changed: behind an
    # instruction, or at a block's top for None.
    current = emitted
    changed: tuple[Block, Operation | None] | None = None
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
            after = _State(step.after, _step(context, step, state.locations))
            row = _row(
                target,
                state,
                None if terminator else after,
                step.call,
                current,
                function,
                kept,
            )
            if not synchronous:
                if row != emitted:
                    _place(
                        rows,
                        block,
                        previous,
                        _directives(target, emitted, row, whole=previous is None),
                    )
                    emitted = row
                current = row
            else:
                # A stack adjustment under a frame pointer leaves the row
                # alone but is part of the prologue all the same.
                moved = row != current or step.after != state.frame
                if moved:
                    changed = (
                        (block, previous) if row != current else (block, operation)
                    )
                    current = row
                # The end of the prologue needs its row too: compact unwind
                # is derived from the rows, and a leaf without them reads
                # as frameless.
                prologue = not moved and emitted is initial and row != initial
                if (step.call or prologue) and row != emitted:
                    assert changed is not None
                    _place(
                        rows,
                        *changed,
                        _directives(target, emitted, row, whole=True),
                    )
                    emitted = row
            state = after
            previous = operation
            if terminator:
                break
    return rows


def _place(
    rows: CFIRows,
    block: Block,
    previous: Operation | None,
    directives: list[CFIDirective],
) -> None:
    if previous is None:
        rows.at_top[block] = directives
    else:
        rows.after[previous] = directives
