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
from mir.registers import Register, RegisterClass, RegisterUnits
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

    @property
    def distance(self) -> int:
        return self.next_use // 4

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


@dataclass(slots=True)
class _LiveClobbers:
    """During the reverse walk, keep the last clobber of each unit before a use."""

    domains: dict[Value, RegisterUnits] = field(repr=False)
    events: list[_Event] = field(repr=False)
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
                self.events.append(_Event(value, position, _Kind.CLOBBER, units))


def _events(
    block: Block, liveness: LivenessInfo, possible_units: dict[Value, RegisterUnits]
) -> _BlockFlow:
    events: list[_Event] = []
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
                events.append(_Event(result, position + 3, _Kind.DEFINE))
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
            events.append(
                _Event(value, position + 1, _Kind.USE, fixed=fixed, tied=tied)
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
            pairs = [(value, value, False) for value in self.blocks[target].live_in]
            pairs.extend(
                (source, destination, True) for source, destination in transfers
            )
            for source, destination, is_transfer in pairs:
                summary = _shift(incoming.get(destination, EMPTY), penalty)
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
                summary = replace(
                    summary,
                    next_use=0,
                    use_weight=self.weight(block.block),
                    local_before_use=0,
                    hints=hints,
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
        {block: _events(block, liveness, possible_units) for block in function.blocks},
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
