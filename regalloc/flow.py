"""Immutable lookahead for allocation of a scheduled function.

Build after critical-edge splitting and before allocation mutates operands.
Instruction reads precede writes and results; edge transfers follow the
terminator's results. Block arguments are translated on each incoming edge.
Transfer obligations and subsequent instruction uses have separate distances.

Summaries inside a block hold positions counted from its start, so the summary
of a value without an event in the block is the same at its entry and its exit.
Events are grouped by value: a reverse walk over the events of one value
computes its suffixes, including tied-result preferences, without recursion.
The CFG worklist carries the values whose exit summary changed, and only those
and the values that inherit their preferences are walked again. Predecessors
combine the change of origin with merging the successor's facts.
Cursors use the original operation identities and binary searches in the
suffixes; inserted copies do not change their positions.
Dependency-only NO_CODE operations occupy zero distance.
Pass the target's copy-register-class hook when fixed results can move: their
clobber summaries must cover every legal representative, not just the definition.

Clobbers reachable on any path are preferences, never correctness proofs.
Only clobbers in the current block before its next use are reported as local
unavoidable hazards. The allocator's liveness and constraint checks remain
responsible for correctness. See doc/regalloc_flow.md for the design.
"""

from __future__ import annotations

from bisect import bisect_left
from collections import deque
from collections.abc import Callable, Iterable
from dataclasses import dataclass, field
from enum import Enum, auto

from analysis.block_frequency import BlockFrequencyInfo
from graph.dfs import postorder
from graph.loops import LoopInfo
from ir.ir import Block, Operation, Value, successor_blocks
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
    clobbered_register_units,
    operand_constraints,
)
from mir.registers import Register, RegisterClass, RegisterUnits
from mir.traits import NO_CODE

from .liveness import LivenessInfo

# Stands in for "never used again". Distances saturate here rather than growing
# without bound, which is what makes a loop that never uses a value terminate:
# each trip round would otherwise add the loop body's length again.
NO_NEXT_USE = 1 << 30

# Treat a loop exit as much farther away than ordinary instructions, while
# keeping the distance finite. Applied once per exit edge, even if it leaves
# multiple nested loops.
LOOP_EXIT_PENALTY = 1 << 20

# Four positions per instruction: fixed-input conflicts, reads, writes, defs.
# `_NEVER` is no position: moving a summary to another origin leaves it alone.
_NEVER = 4 * NO_NEXT_USE
_DEFINE_PHASE = 3


# Hints and summaries are shared and never modified. They are not frozen, as
# building them is most of the work here and a frozen class builds slower.
@dataclass(slots=True)
class Hint:
    register: Register
    distance: int
    weight: float


def _hints(*groups: tuple[Hint, ...]) -> tuple[Hint, ...]:
    choices: dict[Register, Hint] = {}
    for group in groups:
        for hint in group:
            old = choices.get(hint.register)
            if old is None or (-hint.weight, hint.distance) < (
                -old.weight,
                old.distance,
            ):
                choices[hint.register] = hint
    return tuple(sorted(choices.values(), key=lambda hint: hint.register.name))


@dataclass(slots=True)
class Summary:
    """What lies ahead of a value. `next_use`, `transfer` and the distances of
    the hints are quarter instructions, counted from the query in what a
    cursor returns and from the start of the block inside `_BlockFlow`."""

    next_use: int = _NEVER
    transfer: int = _NEVER
    use_weight: float = 0.0
    may_clobber: RegisterUnits = 0
    # Soft coalescing preference across phi edges, not this lifetime's hazards.
    affinity_clobbers: RegisterUnits = 0
    local_before_use: RegisterUnits = 0
    hints: tuple[Hint, ...] = ()

    @property
    def distance(self) -> int:
        return self.next_use // 4

    @property
    def used(self) -> bool:
        """Whether the value is read again, here or after the block."""
        return self.next_use != _NEVER

    @property
    def desired_register(self) -> Register | None:
        hint = min(
            self.hints,
            key=lambda hint: (-hint.weight, hint.distance, hint.register.name),
            default=None,
        )
        return None if hint is None else hint.register


EMPTY = Summary()


def _moved(position: int, distance: int) -> int:
    return position if position == _NEVER else min(position + distance, _NEVER)


def _move_hints(hints: tuple[Hint, ...], distance: int) -> tuple[Hint, ...]:
    if distance == 0 or not hints:
        return hints
    if len(hints) == 1:
        hint = hints[0]
        return (Hint(hint.register, _moved(hint.distance, distance), hint.weight),)
    return tuple(
        Hint(hint.register, _moved(hint.distance, distance), hint.weight)
        for hint in hints
    )


def _seen_from(summary: Summary, position: int) -> Summary:
    """The summary of a block with distances counted from `position`."""
    if position == 0 or summary is EMPTY:
        return summary
    return Summary(
        _moved(summary.next_use, -position),
        _moved(summary.transfer, -position),
        summary.use_weight,
        summary.may_clobber,
        summary.affinity_clobbers,
        summary.local_before_use,
        _move_hints(summary.hints, -position),
    )


def _merged(
    old: Summary,
    next_use: int,
    transfer: int,
    use_weight: float,
    may_clobber: RegisterUnits,
    affinity_clobbers: RegisterUnits,
    hints: tuple[Hint, ...],
    distance: int = 0,
) -> Summary:
    """The summary `old` of an exit with what lies ahead on another path; `old`
    itself if that adds nothing. Incoming positions count from the start of
    the successor, `distance` quarter instructions ahead (zero for facts
    already in the predecessor's coordinates)."""
    # Losing the register costs a restore before the first use on every
    # path, so the weight is that of the hottest of them, not that of the
    # nearest: a loop invariant read on the next round as well as by a
    # rare opcode right away is hot (SQLite's sqlite3VdbeExec). A sum
    # would count a use twice where the paths join before it.
    if use_weight < old.use_weight:
        use_weight = old.use_weight
    # All shifts here are nonnegative. Taking the minimum with an old
    # position at most _NEVER also saturates the sum and keeps infinity.
    next_use += distance
    transfer += distance
    if next_use > old.next_use:
        next_use = old.next_use
    if transfer > old.transfer:
        transfer = old.transfer
    may_clobber |= old.may_clobber
    affinity_clobbers |= old.affinity_clobbers
    if not hints:
        hints = old.hints
    elif (
        len(hints) == len(old.hints) == 1 and hints[0].register is old.hints[0].register
    ):
        # Competing hints for one register need no union or sort. Keep
        # the old tuple on a tie, including a tie at saturation.
        prior, incoming = old.hints[0], hints[0]
        if incoming.weight < prior.weight or (
            incoming.weight == prior.weight
            and incoming.distance + distance >= prior.distance
        ):
            hints = old.hints
        else:
            hints = _move_hints(hints, distance)
    else:
        hints = _move_hints(hints, distance)
        if old.hints and hints != old.hints:
            hints = _hints(old.hints, hints)
    if (
        next_use == old.next_use
        and transfer == old.transfer
        and use_weight == old.use_weight
        and may_clobber == old.may_clobber
        and affinity_clobbers == old.affinity_clobbers
        and (hints is old.hints or hints == old.hints)
    ):
        return old
    # A union across successors is not an unavoidable clobber, so
    # `local_before_use` stays 0 at every exit.
    return Summary(
        next_use, transfer, use_weight, may_clobber, affinity_clobbers, 0, hints
    )


class _Kind(Enum):
    DEFINE = auto()
    USE = auto()
    CLOBBER = auto()


@dataclass(slots=True)
class _Event:
    position: int
    kind: _Kind
    units: RegisterUnits = 0
    fixed: Register | None = None
    tied: Value | None = field(default=None, repr=False)


def _units(
    value: Value, copy_register_class: Callable[[Value], RegisterClass | None] | None
) -> RegisterUnits:
    constraint = value.type
    if isinstance(constraint, RegisterClassResult):
        return constraint.register_class.register_units
    if isinstance(constraint, FixedRegisterResult):
        if copy_register_class is not None:
            register_class = copy_register_class(value)
            if register_class is not None:
                return register_class.register_units
        return constraint.register.register_units
    return 0


@dataclass(slots=True)
class _BlockFlow:
    block: Block = field(repr=False)
    weight: float
    positions: dict[Operation, int] = field(repr=False)
    end: int
    # The events of each value, last position first.
    events: dict[Value, list[_Event]] = field(repr=False)
    # Results of the block, last definition first.
    results: list[Value] = field(repr=False)
    # For a result, the values that a tied operand makes inherit its hints.
    inheritors: dict[Value, list[Value]] = field(repr=False)
    # Edges and constraints are captured before argument demotion renumbers them.
    outgoing: list[tuple[Block, tuple[tuple[Value, Value], ...]]] = field(repr=False)
    live_in: dict[Value, None] = field(repr=False)
    arguments: dict[Value, None] = field(repr=False)
    incoming: list[_Incoming] = field(default_factory=list, repr=False)
    suffixes: dict[Value, tuple[list[int], list[Summary]]] = field(
        default_factory=dict, repr=False
    )
    # The hints of each result with inheritors at its definition.
    defined_hints: dict[Value, tuple[Hint, ...]] = field(
        default_factory=dict, repr=False
    )
    at_exit: dict[Value, Summary] = field(default_factory=dict, repr=False)

    def walk(self, value: Value) -> Summary:
        """Compute the suffixes of `value`, which has events; returns the
        first of them."""
        summary = self.at_exit.get(value, EMPTY)
        next_use = summary.next_use
        transfer = summary.transfer
        use_weight = summary.use_weight
        may_clobber = summary.may_clobber
        affinity_clobbers = summary.affinity_clobbers
        local_before_use = 0
        hints = summary.hints
        positions: list[int] = []
        summaries: list[Summary] = []
        for event in self.events[value]:
            position = event.position
            if event.kind is _Kind.CLOBBER:
                units = event.units
                may_clobber |= units
                affinity_clobbers |= units
                local_before_use |= units
                if hints:
                    hints = tuple(
                        hint
                        for hint in hints
                        if not hint.register.register_units & units
                    )
            elif event.kind is _Kind.USE:
                next_use = position
                use_weight = self.weight
                local_before_use = 0
                if event.fixed is not None:
                    hints = _hints(hints, (Hint(event.fixed, position, self.weight),))
                if event.tied is not None:
                    inherited = self.defined_hints[event.tied]
                    if inherited:
                        hints = _hints(hints, inherited)
            elif value in self.inheritors:
                self.defined_hints[value] = hints
            summary = Summary(
                next_use,
                transfer,
                use_weight,
                may_clobber,
                affinity_clobbers,
                local_before_use,
                hints,
            )
            # Merge repeated operands at one phase into one cursor answer.
            if positions and positions[-1] == position:
                summaries[-1] = summary
            else:
                positions.append(position)
                summaries.append(summary)
        positions.reverse()
        summaries.reverse()
        self.suffixes[value] = positions, summaries
        return summary

    def walk_order(self, changed: dict[Value, None]) -> Iterable[Value]:
        """`changed` and what inherits hints from it, a result before its
        inheritors."""
        if not self.inheritors:
            return changed
        pending = [value for value in changed if value in self.inheritors]
        if not pending:
            return changed
        affected = dict(changed)
        while pending:
            for value in self.inheritors[pending.pop()]:
                if value not in affected:
                    affected[value] = None
                    if value in self.inheritors:
                        pending.append(value)
        return self.results_first(affected)

    def results_first(self, values: Iterable[Value]) -> Iterable[Value]:
        """`values` with the results of the block before the others, the last
        definition first: an inheritor is defined before what it inherits
        from, or not in the block."""
        ordered = dict.fromkeys(values)
        results = [value for value in self.results if value in ordered]
        for value in results:
            del ordered[value]
        return (*results, *ordered)


@dataclass(slots=True)
class _Incoming:
    """All edges from one predecessor."""

    source: _BlockFlow = field(repr=False)
    # From the end of the predecessor's block to its start, and the penalty
    # of a loop exit.
    distance: int
    # What the edges pass to each argument.
    transfers: dict[Value, list[Value]] = field(default_factory=dict, repr=False)


@dataclass(slots=True)
class _LiveClobbers:
    """During the reverse walk, keep the last clobber of each unit before a use."""

    domains: dict[Value, RegisterUnits] = field(repr=False)
    events: dict[Value, list[_Event]] = field(repr=False)
    covered: dict[Value, RegisterUnits] = field(default_factory=dict, repr=False)
    groups: dict[tuple[RegisterUnits, RegisterUnits], set[Value]] = field(
        default_factory=dict, repr=False
    )

    def add_read(self, value: Value) -> None:
        domain = self.domains.get(value, 0)
        if domain and self.covered.get(value) != 0:
            self.discard(value)
            self.covered[value] = 0
            self.groups.setdefault((domain, 0), set()).add(value)

    def discard(self, value: Value) -> None:
        covered = self.covered.pop(value, None)
        if covered is not None:
            key = self.domains[value], covered
            group = self.groups[key]
            group.remove(value)
            if not group:
                del self.groups[key]

    def clobber(
        self, position: int, units: RegisterUnits, reader: Value | None = None
    ) -> None:
        if not units:
            return
        for key, group in tuple(self.groups.items()):
            domain, covered = key
            if not units & domain or not units & ~covered:
                continue
            # A clobber clears register hints and contributes its union to
            # the summary. Across a read, hints and local hazards reset.
            updated = units | covered
            targets = group if reader not in group else group - {reader}
            if not targets:
                continue
            if targets is group:
                del self.groups[key]
            else:
                assert reader is not None
                group.intersection_update((reader,))
            self.groups.setdefault((domain, updated), set()).update(targets)
            for value in targets:
                self.covered[value] = updated
                # Keep the entire write mask: a fixed value may be copied
                # elsewhere to survive this instruction.
                self.events.setdefault(value, []).append(
                    _Event(position, _Kind.CLOBBER, units)
                )


def _events(
    block: Block,
    liveness: LivenessInfo,
    possible_units: dict[Value, RegisterUnits],
    weight: float,
) -> _BlockFlow:
    events: dict[Value, list[_Event]] = {}
    results: list[Value] = []
    inheritors: dict[Value, list[Value]] = {}
    live = _LiveClobbers(possible_units, events)

    for value in liveness[block].live_out:
        live.add_read(value)
    positions: dict[Operation, int] = {}
    end = 0
    for operation in block.operations:
        positions[operation] = end
        if not operation.has_trait(NO_CODE):
            end += 4
    for operation in reversed(block.operations):
        position = positions[operation]
        for result in operation.results:
            units = possible_units.get(result, 0)
            if units:
                live.discard(result)
                results.append(result)
                events.setdefault(result, []).append(
                    _Event(position + _DEFINE_PHASE, _Kind.DEFINE)
                )
        live.clobber(position + 2, clobbered_register_units(operation))
        fixed_reads: list[tuple[Value, Register]] = []
        for operand, constraint in zip(
            operation.operands, operand_constraints(operation), strict=True
        ):
            value = operand.value
            if not possible_units.get(value) or is_arbitrary(value):
                # A read of an ARBITRARY value is not a use: it is never live
                # (mir/arbitrary.py).
                continue
            live.add_read(value)
            fixed = None
            tied = None
            if isinstance(constraint, FixedRegisterOperand):
                fixed = constraint.expected_register
                fixed_reads.append((value, fixed))
            elif (
                isinstance(constraint, RegisterClassOperand)
                and constraint.tied_to is not None
            ):
                tied = operation.results[constraint.tied_to]
                inheritors.setdefault(tied, []).append(value)
            events.setdefault(value, []).append(
                _Event(position + 1, _Kind.USE, fixed=fixed, tied=tied)
            )
        for reader, register in fixed_reads:
            live.clobber(position, register.register_units, reader)
        for result in operation.results:
            # Written before the reads: no input of the operation can stay
            # in it, so they learn to avoid it before their use.
            constraint = result.type
            if isinstance(constraint, FixedRegisterResult) and constraint.early_clobber:
                live.clobber(position, constraint.register.register_units)
    # Stable order at equal positions; folds are commutative for repeated reads
    # and clobbers. No operand/constraint is read again after this snapshot.
    if end != 4 * len(positions):
        for of_value in events.values():
            of_value.sort(key=lambda event: event.position, reverse=True)
    outgoing: list[tuple[Block, tuple[tuple[Value, Value], ...]]] = [
        (
            edge.dest,
            tuple(
                (operand.value, argument)
                for operand, argument in zip(
                    edge.operands, edge.dest.arguments, strict=True
                )
                if possible_units.get(argument) and not is_arbitrary(operand.value)
            ),
        )
        for edge in block.outs
    ]
    return _BlockFlow(
        block,
        weight,
        positions,
        end,
        events,
        results,
        inheritors,
        outgoing,
        {value: None for value in liveness[block].live_in if possible_units.get(value)},
        {
            argument: None
            for argument in block.arguments
            if possible_units.get(argument)
        },
    )


@dataclass(slots=True)
class FlowInfo:
    blocks: dict[Block, _BlockFlow] = field(repr=False)
    entries: dict[Block, dict[Value, Summary]] = field(repr=False)
    loops: LoopInfo[Block] = field(repr=False)

    def _penalty(self, source: Block, target: Block) -> int:
        loop = self.loops.node2loop.get(source, self.loops.root)
        other = self.loops.node2loop.get(target, self.loops.root)
        while other.depth > loop.depth:
            assert other.parent is not None
            other = other.parent
        return 0 if other is loop else 4 * LOOP_EXIT_PENALTY

    def connect(self) -> None:
        """Link each block to its predecessors, and start each exit with what
        the edge itself says about the values it passes."""
        for source in self.blocks.values():
            by_target: dict[Block, _Incoming] = {}
            for target, transfers in source.outgoing:
                incoming = by_target.get(target)
                if incoming is None:
                    incoming = by_target[target] = _Incoming(
                        source, source.end + self._penalty(source.block, target)
                    )
                    self.blocks[target].incoming.append(incoming)
                for value, argument in transfers:
                    values = incoming.transfers.setdefault(argument, [])
                    if value not in values:
                        values.append(value)
                    old = source.at_exit.get(value, EMPTY)
                    constraint = argument.type
                    if isinstance(constraint, FixedRegisterResult):
                        hint = Hint(constraint.register, source.end, source.weight)
                        new = _merged(
                            old, source.end, source.end, source.weight, 0, 0, (hint,)
                        )
                    else:
                        new = _merged(old, _NEVER, source.end, 0.0, 0, 0, ())
                    source.at_exit[value] = new

    def _walk(
        self, block: _BlockFlow, values: Iterable[Value]
    ) -> list[tuple[Value, Summary]]:
        """Walk `values` and return the entry summaries that changed. Without
        an event in the block, the exit summary is that of the entry."""
        entry = self.entries[block.block]
        changed: list[tuple[Value, Summary]] = []
        events, at_exit = block.events, block.at_exit
        for value in values:
            has_events = value in events
            summary = block.walk(value) if has_events else at_exit.get(value, EMPTY)
            if summary is EMPTY or (
                value not in block.live_in and value not in block.arguments
            ):
                continue
            # On the first visit the entry is empty. Later only a changed
            # exit or a tied read can request a visit. The latter always
            # has an event, so without events this exit is known new.
            if has_events and entry.get(value, EMPTY) == summary:
                continue
            entry[value] = summary
            changed.append((value, summary))
        return changed

    def cursor(self, block: Block) -> FlowCursor:
        return FlowCursor(self.blocks[block])


def _pass_back(
    block: _BlockFlow, incoming: _Incoming, entries: list[tuple[Value, Summary]]
) -> list[Value]:
    """Add changed entry summaries of `block` to the exit of a predecessor;
    returns the values whose exit summary changed there."""
    distance = incoming.distance
    at_exit = incoming.source.at_exit
    changed: list[Value] = []
    for value, summary in entries:
        if value in block.live_in:
            old = at_exit.get(value, EMPTY)
            # With no positions to shift and no local hazard to clear,
            # the first path can share the successor's immutable summary.
            if (
                old is EMPTY
                and summary.next_use == _NEVER
                and summary.transfer == _NEVER
                and not summary.hints
                and not summary.local_before_use
            ):
                new = summary
            else:
                new = _merged(
                    old,
                    summary.next_use,
                    summary.transfer,
                    summary.use_weight,
                    summary.may_clobber,
                    summary.affinity_clobbers,
                    summary.hints,
                    distance,
                )
            if new is not old:
                at_exit[value] = new
                changed.append(value)
            continue
        sources = incoming.transfers.get(value)
        if sources is None:
            continue
        # Reconciliation can change registers at a phi. Its transfer
        # and any fixed-register read are already in the exit. Only soft
        # preferences carry clobbers across the change of lifetime.
        next_use, use_weight = summary.next_use, summary.use_weight
        if isinstance(value.type, FixedRegisterResult):
            next_use, use_weight = _NEVER, 0.0
        for source in sources:
            old = at_exit.get(source, EMPTY)
            new = _merged(
                old,
                next_use,
                _NEVER,
                use_weight,
                0,
                summary.affinity_clobbers,
                summary.hints,
                distance,
            )
            if new is not old:
                at_exit[source] = new
                changed.append(source)
    return changed


@dataclass(slots=True)
class FlowCursor:
    block: _BlockFlow = field(repr=False)
    position: int = 0

    def move(self, operation: Operation) -> None:
        position = self.block.positions.get(operation)
        if position is not None:
            assert position >= self.position
            self.position = position

    def move_past(self, operation: Operation) -> None:
        """Look ahead from the definitions of `operation`: its own reads no
        longer count."""
        self.move(operation)
        if operation in self.block.positions:
            self.position = self.block.positions[operation] + _DEFINE_PHASE

    def within_block(self, distance: int) -> bool:
        """Whether an instruction at this next-use distance precedes the exit."""
        return self.position + 4 * distance < self.block.end

    def lookahead(self, value: Value) -> Summary:
        suffix = self.block.suffixes.get(value)
        if suffix is not None:
            positions, summaries = suffix
            index = bisect_left(positions, self.position)
            if index < len(positions):
                return _seen_from(summaries[index], self.position)
        return _seen_from(self.block.at_exit.get(value, EMPTY), self.position)


def compute_flow(
    function: MIFunction,
    liveness: LivenessInfo,
    loops: LoopInfo[Block],
    frequencies: BlockFrequencyInfo[Block] | None = None,
    copy_register_class: Callable[[Value], RegisterClass | None] | None = None,
) -> FlowInfo:
    # A fixed result fixes its definition, not every later representative.
    # Include the registers a preservation copy may use, so its original
    # identity sees their clobbers too. Compute each domain once, before the
    # reverse block walks and their liveness groups.
    possible_units = {
        value: _units(value, copy_register_class)
        for block in function.blocks
        for value in (
            *block.arguments,
            *(result for operation in block for result in operation.results),
        )
    }
    flow = FlowInfo(
        {
            block: _events(
                block,
                liveness,
                possible_units,
                1.0 if frequencies is None else frequencies.bounded_weight(block),
            )
            for block in function.blocks
        },
        {block: {} for block in function.blocks},
        loops,
    )
    flow.connect()
    # This is a backward analysis: visit successors before predecessors on
    # the first sweep, independently of the function's storage order. Include
    # disconnected blocks too, just as the original all-block worklist did.
    # Every summary only grows, by minima, maxima and unions, so an exit takes
    # in the changed summaries of a successor without asking the others, and
    # the result does not depend on the order of the visits.
    worklist = deque(postorder(function.blocks, successor_blocks))
    pending = set(function.blocks)
    # The values whose exit summary changed since the last visit of a block;
    # a block without an entry has not been visited.
    changed: dict[Block, dict[Value, None]] = {}
    while worklist:
        block = worklist.popleft()
        pending.remove(block)
        block_flow = flow.blocks[block]
        if block in changed:
            values = block_flow.walk_order(changed[block])
        else:
            values = dict.fromkeys(
                (*block_flow.events, *block_flow.live_in, *block_flow.arguments)
            )
            if block_flow.inheritors:
                values = block_flow.results_first(values)
        changed[block] = {}
        entries = flow._walk(block_flow, values)
        if not entries:
            continue
        for incoming in block_flow.incoming:
            sources = _pass_back(block_flow, incoming, entries)
            predecessor = incoming.source.block
            if not sources or predecessor not in changed:
                # The first visit walks every value.
                continue
            changed[predecessor].update(dict.fromkeys(sources))
            if predecessor not in pending:
                pending.add(predecessor)
                worklist.append(predecessor)
    return flow
