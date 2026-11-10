"""Immutable lookahead for allocation of a scheduled function.

Build after critical-edge splitting and before allocation mutates operands.
Instruction reads precede writes and results; edge transfers follow the
terminator's results. Block arguments are translated on each incoming edge.
Transfer obligations and subsequent instruction uses have separate distances.

The CFG worklist computes entry summaries. A reverse instruction walk also
computes every local suffix, including tied-result preferences, without
recursion. Cursors use the original operation identities and binary searches
in immutable event lists; inserted copies do not change their positions.
Dependency-only NO_CODE operations occupy zero distance.
Pass the target's copy-register-class hook when fixed results can move: their
clobber summaries must cover every legal representative, not just the definition.

A read the target folds a reload into (`folds_reload`) needs no register
where nothing later in its block reads the value: the summary's reload
fields skip it and give the next read that does, which equal the use fields
without the hook. A loop that reads the value takes it in a register at its
header, which was allocated before the loop's blocks, so folds do not count
from an edge into that header: there the reload fields are the use fields
again. Like the others they only fall while the worklist runs.

Clobbers reachable on any path are preferences, never correctness proofs.
Only clobbers in the current block before its next use are reported as local
unavoidable hazards. The allocator's liveness and constraint checks remain
responsible for correctness. See doc/regalloc.md for the design.
"""

from __future__ import annotations

from bisect import bisect_left
from collections import deque
from collections.abc import Callable
from dataclasses import dataclass, field, replace
from enum import Enum, auto

from analysis.block_frequency import BlockFrequencyInfo
from graph.dfs import postorder
from graph.loops import LoopInfo
from ir.ir import Block, Operation, Value, predecessor_blocks, successor_blocks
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
from mir.register import Register, RegisterClass, RegisterUnits
from mir.traits import NO_CODE

from .liveness import LivenessInfo
from .nextuse import LOOP_EXIT_PENALTY, NO_NEXT_USE

# Four positions per instruction: fixed-input conflicts, reads, writes, defs.
_NEVER = 4 * NO_NEXT_USE


@dataclass(slots=True, frozen=True)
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


@dataclass(slots=True, frozen=True)
class Summary:
    # Distances are in quarter-instruction positions internally.
    next_use: int = _NEVER
    transfer: int = _NEVER
    use_weight: float = 0.0
    may_clobber: RegisterUnits = 0
    # Soft coalescing preference across phi edges, not this lifetime's hazards.
    affinity_clobbers: RegisterUnits = 0
    local_before_use: RegisterUnits = 0
    hints: tuple[Hint, ...] = ()
    # The next read that needs the value in a register, and its weight.
    next_reload: int = _NEVER
    reload_weight: float = 0.0

    @property
    def distance(self) -> int:
        return self.next_use // 4

    @property
    def reload_distance(self) -> int:
        return self.next_reload // 4

    @property
    def desired_register(self) -> Register | None:
        hint = min(
            self.hints,
            key=lambda hint: (-hint.weight, hint.distance, hint.register.name),
            default=None,
        )
        return None if hint is None else hint.register


EMPTY = Summary()


def _shift(summary: Summary, distance: int) -> Summary:
    if distance == 0 or summary is EMPTY:
        return summary
    return Summary(
        min(summary.next_use + distance, _NEVER),
        min(summary.transfer + distance, _NEVER),
        summary.use_weight,
        summary.may_clobber,
        summary.affinity_clobbers,
        summary.local_before_use,
        tuple(
            Hint(h.register, min(h.distance + distance, _NEVER), h.weight)
            for h in summary.hints
        ),
        min(summary.next_reload + distance, _NEVER),
        summary.reload_weight,
    )


def _merge(first: Summary, second: Summary) -> Summary:
    nearest = min((first, second), key=lambda s: (s.next_use, -s.use_weight))
    return Summary(
        next_use=nearest.next_use,
        transfer=min(first.transfer, second.transfer),
        # Losing the register costs a restore before the first use on every
        # path, so the weight is that of the hottest of them, not that of the
        # nearest: a loop invariant read on the next round as well as by a
        # rare opcode right away is hot (SQLite's sqlite3VdbeExec). A sum
        # would count a use twice where the paths join before it.
        use_weight=max(first.use_weight, second.use_weight),
        may_clobber=first.may_clobber | second.may_clobber,
        affinity_clobbers=first.affinity_clobbers | second.affinity_clobbers,
        # A union across successors is not an unavoidable clobber.
        hints=_hints(first.hints, second.hints),
        next_reload=min(first.next_reload, second.next_reload),
        reload_weight=max(first.reload_weight, second.reload_weight),
    )


class _Kind(Enum):
    DEFINE = auto()
    USE = auto()
    CLOBBER = auto()


@dataclass(slots=True, frozen=True)
class _Event:
    value: Value = field(repr=False)
    position: int
    kind: _Kind
    units: RegisterUnits = 0
    fixed: Register | None = None
    tied: Value | None = field(default=None, repr=False)
    # A read the target can take from the value's stack slot.
    folds: bool = False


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
    positions: dict[Operation, int] = field(repr=False)
    events: list[_Event]
    end: int
    # Edges and constraints are captured before argument demotion renumbers them.
    outgoing: list[tuple[Block, tuple[tuple[Value, Value], ...]]] = field(repr=False)
    live_in: tuple[Value, ...] = field(repr=False)
    arguments: tuple[Value, ...] = field(repr=False)
    suffixes: dict[Value, tuple[list[int], list[Summary]]] = field(
        default_factory=dict, repr=False
    )
    at_exit: dict[Value, Summary] = field(default_factory=dict, repr=False)


def _events(
    block: Block,
    liveness: LivenessInfo,
    possible_units: dict[Value, RegisterUnits],
    folds_reload: Callable[[Operation, int], bool] | None,
) -> _BlockFlow:
    events: list[_Event] = []
    # Group live values by possible units to avoid walking GPRs for EFLAGS writes.
    live: dict[RegisterUnits, set[Value]] = {}

    def add(value: Value) -> None:
        units = possible_units.get(value, 0)
        if units:
            live.setdefault(units, set()).add(value)

    def clobber(
        position: int, units: RegisterUnits, reader: Value | None = None
    ) -> None:
        for mask, values in live.items():
            affected = units & mask
            if affected:
                for value in values:
                    if value is not reader:
                        # Keep the entire write mask: a fixed value may be
                        # copied into another register to survive this clobber.
                        events.append(_Event(value, position, _Kind.CLOBBER, units))

    for value in liveness[block].live_out:
        add(value)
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
                live.get(units, set()).discard(result)
                events.append(_Event(result, position + 3, _Kind.DEFINE))
        clobber(position + 2, clobbered_register_units(operation))
        fixed_reads: list[tuple[Value, Register]] = []
        for operand, constraint in zip(
            operation.operands, operand_constraints(operation), strict=True
        ):
            value = operand.value
            if not possible_units.get(value) or is_arbitrary(value):
                # A read of an ARBITRARY value is not a use: it is never live
                # (mir/arbitrary.py).
                continue
            add(value)
            fixed = None
            tied = None
            folds = False
            if isinstance(constraint, FixedRegisterOperand):
                fixed = constraint.expected_register
                fixed_reads.append((value, fixed))
            elif isinstance(constraint, RegisterClassOperand):
                if constraint.tied_to is not None:
                    tied = operation.results[constraint.tied_to]
                elif folds_reload is not None:
                    folds = folds_reload(operation, operand.number)
            events.append(
                _Event(
                    value, position + 1, _Kind.USE, fixed=fixed, tied=tied, folds=folds
                )
            )
        for reader, register in fixed_reads:
            clobber(position, register.register_units, reader)
    # Stable order at equal positions; folds are commutative for repeated reads
    # and clobbers. No operand/constraint is read again after this snapshot.
    events.sort(key=lambda event: event.position, reverse=True)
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
        positions,
        events,
        end,
        outgoing,
        tuple(value for value in liveness[block].live_in if possible_units.get(value)),
        tuple(argument for argument in block.arguments if possible_units.get(argument)),
    )


@dataclass(slots=True)
class FlowInfo:
    blocks: dict[Block, _BlockFlow] = field(repr=False)
    entries: dict[Block, dict[Value, Summary]] = field(repr=False)
    loops: LoopInfo[Block] = field(repr=False)
    frequencies: BlockFrequencyInfo[Block] | None = field(default=None, repr=False)

    def weight(self, block: Block) -> float:
        return (
            1.0 if self.frequencies is None else self.frequencies.bounded_weight(block)
        )

    def _penalty(self, source: Block, target: Block) -> int:
        loop = self.loops.node2loop.get(source, self.loops.root)
        other = self.loops.node2loop.get(target, self.loops.root)
        while other.depth > loop.depth:
            assert other.parent is not None
            other = other.parent
        return 0 if other is loop else 4 * LOOP_EXIT_PENALTY

    def _exit(self, block: _BlockFlow) -> dict[Value, Summary]:
        result: dict[Value, Summary] = {}
        for target, transfers in block.outgoing:
            penalty = self._penalty(block.block, target)
            incoming = self.entries[target]
            target_loop = self.loops.node2loop.get(target, self.loops.root)
            enters_header = target_loop.depth > 0 and target_loop.members[0] is target
            pairs = [(value, value, False) for value in self.blocks[target].live_in]
            pairs.extend(
                (source, destination, True) for source, destination in transfers
            )
            for source, destination, is_transfer in pairs:
                summary = incoming.get(destination, EMPTY)
                if (
                    enters_header
                    and summary.next_use < summary.next_reload
                    and summary.next_use < 4 * LOOP_EXIT_PENALTY
                ):
                    # Read in the loop, by a fold first: the header has its
                    # register all the same. Taking the use for it, rather
                    # than this edge, keeps the fields from depending on
                    # themselves around the loop.
                    summary = replace(
                        summary,
                        next_reload=summary.next_use,
                        reload_weight=max(summary.reload_weight, summary.use_weight),
                    )
                summary = _shift(summary, penalty)
                summary = replace(summary, local_before_use=0)
                if is_transfer:
                    # Reconciliation may change the register at a phi. A
                    # clobber of the destination's later lifetime therefore
                    # does not constrain the source's current register.
                    summary = replace(summary, transfer=0, may_clobber=0)
                constraint = destination.type
                if is_transfer and isinstance(constraint, FixedRegisterResult):
                    summary = replace(
                        summary,
                        next_use=0,
                        use_weight=self.weight(block.block),
                        hints=_hints(
                            summary.hints,
                            (Hint(constraint.register, 0, self.weight(block.block)),),
                        ),
                        next_reload=0,
                        reload_weight=self.weight(block.block),
                    )
                result[source] = _merge(result.get(source, EMPTY), summary)
        return result

    def _summarize(self, block: _BlockFlow) -> dict[Value, Summary]:
        at_exit = self._exit(block)
        current = {value: (summary, block.end) for value, summary in at_exit.items()}
        definitions: dict[Value, Summary] = {}
        suffixes: dict[Value, tuple[list[int], list[Summary]]] = {}
        for event in block.events:
            value, position = event.value, event.position
            later, anchor = current.get(value, (EMPTY, block.end))
            summary = _shift(later, anchor - position)
            if event.kind is _Kind.CLOBBER:
                summary = replace(
                    summary,
                    may_clobber=summary.may_clobber | event.units,
                    affinity_clobbers=summary.affinity_clobbers | event.units,
                    local_before_use=summary.local_before_use | event.units,
                    hints=tuple(
                        h
                        for h in summary.hints
                        if not h.register.register_units & event.units
                    ),
                )
            elif event.kind is _Kind.USE:
                hints = summary.hints
                if event.fixed is not None:
                    hints = _hints(
                        hints, (Hint(event.fixed, 0, self.weight(block.block)),)
                    )
                if event.tied is not None:
                    # Its DEFINE was visited earlier in this reverse walk.
                    inherited = _shift(definitions[event.tied], 2)
                    hints = _hints(hints, inherited.hints)
                weight = self.weight(block.block)
                # A fold leaves the value in memory, for the next read that
                # needs a register to restore; a later read in this block
                # takes the reload here instead (the allocator's
                # _fold_reload()), and so does a second operand of this
                # operation, whose event came first.
                if event.folds and summary.next_use >= block.end - position:
                    next_reload = summary.next_reload
                    reload_weight = summary.reload_weight
                else:
                    next_reload = 0
                    reload_weight = weight
                summary = replace(
                    summary,
                    next_use=0,
                    use_weight=weight,
                    local_before_use=0,
                    hints=hints,
                    next_reload=next_reload,
                    reload_weight=reload_weight,
                )
            else:
                assert isinstance(value.owner, Operation)
                definitions[value] = summary
            current[value] = summary, position
            positions, summaries = suffixes.setdefault(value, ([], []))
            # Merge repeated operands at one phase into one cursor answer.
            if positions and positions[-1] == position:
                summaries[-1] = summary
            else:
                positions.append(position)
                summaries.append(summary)
        for positions, summaries in suffixes.values():
            positions.reverse()
            summaries.reverse()
        block.suffixes, block.at_exit = suffixes, at_exit
        entry = {}
        for value in (*block.live_in, *block.arguments):
            summary, anchor = current.get(value, (EMPTY, block.end))
            entry[value] = _shift(summary, anchor)
        return entry

    def cursor(self, block: Block) -> FlowCursor:
        return FlowCursor(self.blocks[block])


@dataclass(slots=True)
class FlowCursor:
    block: _BlockFlow = field(repr=False)
    position: int = 0

    def move(self, operation: Operation) -> None:
        position = self.block.positions.get(operation)
        if position is not None:
            assert position >= self.position
            self.position = position

    def lookahead(self, value: Value) -> Summary:
        suffix = self.block.suffixes.get(value)
        if suffix is not None:
            positions, summaries = suffix
            index = bisect_left(positions, self.position)
            if index < len(positions):
                return _shift(summaries[index], positions[index] - self.position)
        return _shift(
            self.block.at_exit.get(value, EMPTY), self.block.end - self.position
        )


def compute_flow(
    function: MIFunction,
    liveness: LivenessInfo,
    loops: LoopInfo[Block],
    frequencies: BlockFrequencyInfo[Block] | None = None,
    copy_register_class: Callable[[Value], RegisterClass | None] | None = None,
    folds_reload: Callable[[Operation, int], bool] | None = None,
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
            block: _events(block, liveness, possible_units, folds_reload)
            for block in function.blocks
        },
        {block: {} for block in function.blocks},
        loops,
        frequencies,
    )
    # This is a backward analysis: visit successors before predecessors on
    # the first sweep, independently of the function's storage order. Include
    # disconnected blocks too, just as the original all-block worklist did.
    worklist = deque(postorder(function.blocks, successor_blocks))
    pending = set(function.blocks)
    while worklist:
        block = worklist.popleft()
        pending.remove(block)
        entry = flow._summarize(flow.blocks[block])
        if entry == flow.entries[block]:
            continue
        flow.entries[block] = entry
        for predecessor in predecessor_blocks(block):
            if predecessor not in pending:
                pending.add(predecessor)
                worklist.append(predecessor)
    return flow
