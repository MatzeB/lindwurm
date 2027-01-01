"""Local ordering by measured register demand and live-value area.

Input is scheduled, unallocated SSA MIR with repaired unspillable lifetimes.
Build a fresh dependency DAG per block, explore schedules from the bottom, and
retain the input order unless a complete legal candidate improves the objective
without raising a bank's peak above the input's and its capacity. No
instruction, edge or block
membership changes, and no operand but where a requested pair is rebased
(`RebaseRead`). `PressureScheduleStatistics` says what the searches did.
See doc/pressure_scheduler.md for research and design limits.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field
from itertools import starmap
from typing import TYPE_CHECKING, TextIO, cast

from analysis.register_pressure import PressureBank, instruction_pressure
from ir.ir import (
    TERMINATOR,
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operation,
    Value,
)
from mir.arbitrary import is_arbitrary
from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction
from mir.mioperation import (
    MI_CLOBBERS,
    ClobberProperties,
    FixedRegisterResult,
    RegisterClassOperand,
    clobbered_register_units,
    operand_constraints,
)
from mir.registers import Register
from mir.traits import NO_CODE, UNSCHEDULED
from regalloc.liveness import LivenessInfo, compute_liveness
from scheduler.adjacency import (
    NEIGHBOUR_REACH,
    NeighbourKey,
    RebaseRead,
    ShouldScheduleAdjacent,
    adjacent,
    clustered_order,
    emits_instruction,
    neighbour_order,
    requested_neighbours,
    requested_pairs,
)

if TYPE_CHECKING:
    from regalloc.context import CommutationInfo

CanCommute = Callable[[Operation], tuple["CommutationInfo", ...]]


@dataclass(slots=True, frozen=True)
class PressureScheduleOptions:
    beam_width: int = 4
    beam_max_operations: int = 48
    # Retry short, still-over-capacity blocks; zero disables the retry.
    retry_beam_width: int = 16
    # Beams tried in turn on a still-over-capacity block of more than
    # `beam_max_operations` operations, which the ordinary beam leaves to
    # the greedy run; none disables that retry.
    large_retry_beam_widths: tuple[int, ...] = (4, 16)
    # Evaluations of a block's retries together.
    retry_max_evaluations: int = 100_000
    max_operations: int = 512
    ready_limit: int = 32
    # Evaluations of each ordinary search of a block.
    max_evaluations: int = 20_000
    # Orders tried per block by moving work in front of a call.
    max_call_hoists: int = 64

    def __post_init__(self) -> None:
        if self.retry_beam_width < 0 or (
            min(
                self.beam_width,
                self.beam_max_operations,
                self.max_operations,
                self.ready_limit,
                self.max_evaluations,
                self.retry_max_evaluations,
                self.max_call_hoists,
                *self.large_retry_beam_widths,
            )
            < 1
        ):
            raise ValueError(
                "pressure scheduling limits must be positive; retry width may be zero"
            )


@dataclass(slots=True)
class PressureScheduleStatistics:
    blocks_considered: int = 0
    blocks_changed: int = 0
    candidate_evaluations: int = 0
    budget_exhaustions: int = 0
    # Searches given up because no ready operation stayed within the peak
    # bound and the unspillable lifetimes.
    dead_ends: int = 0
    oversized_blocks: int = 0
    blocks_retried: int = 0
    retry_improvements: int = 0
    retry_evaluations: int = 0


DEFAULT_OPTIONS = PressureScheduleOptions()


def print_schedule_statistics(
    function_name: str, statistics: PressureScheduleStatistics, out: TextIO
) -> None:
    """One line on what the pressure scheduler did in a function."""
    out.write(
        f"Pressure scheduler for {function_name}: "
        f"{statistics.blocks_considered} blocks searched, "
        f"{statistics.blocks_changed} reordered, "
        f"{statistics.oversized_blocks} too large, "
        f"{statistics.dead_ends} dead ends, "
        f"{statistics.budget_exhaustions} budgets exhausted, "
        f"{statistics.blocks_retried} retried "
        f"({statistics.retry_improvements} improved), "
        f"{statistics.candidate_evaluations} evaluations\n"
    )


def _bits(mask: int) -> list[int]:
    result: list[int] = []
    while mask:
        bit = mask & -mask
        result.append(bit.bit_length() - 1)
        mask ^= bit
    return result


@dataclass(slots=True, frozen=True)
class _Order:
    """An operation prepended to the already scheduled suffix."""

    operation: int
    rest: _Order | None = field(repr=False)


def _order(first: _Order | None) -> list[int]:
    result: list[int] = []
    while first is not None:
        result.append(first.operation)
        first = first.rest
    return result


@dataclass(slots=True, frozen=True)
class _State:
    remaining: int
    live: int
    order: _Order | None
    peaks: tuple[int, ...]
    excess_area: int = 0
    copies: int = 0
    # Values live across some clobbering operation, as bits.
    crossed: int = 0
    live_area: int = 0
    unspillable_area: int = 0
    adjacency_misses: int = 0
    pending_first: int = -1
    # Per carried value: the values that may take its old value's register
    # before it is defined, as bits, while the old value's last read is
    # still to come above; 0 once decided.
    carried_watch: tuple[int, ...] = ()
    carried_copies: int = 0


@dataclass(slots=True, frozen=True)
class _Carried:
    """A value of the block that an edge passes back as the next value of an
    argument the block reads, the old value."""

    definition: int
    new: int
    old: int
    # The bank's values, which compete for the old value's register.
    bank: int


@dataclass(slots=True)
class _BlockProblem:
    operations: tuple[Operation, ...] = field(repr=False)
    banks: tuple[PressureBank, ...]
    values: list[Value] = field(repr=False)
    bank_values: tuple[int, ...]
    unspillable_values: dict[int, int]
    uses: list[int]
    definitions: list[int]
    # The dependencies in both directions: what must follow each operation,
    # and what must precede it.
    successors: list[int]
    predecessors: list[int]
    clobbers: list[int]
    # Per operation: each tied input's bit and the bits of the inputs it can
    # be commuted with.
    ties: list[tuple[tuple[int, int], ...]]
    # Per operation: the banks, as bits of their indices, whose registers it
    # clobbers.
    clobbered_banks: list[int]
    adjacency_predecessors: dict[int, int] = field(default_factory=dict)
    carried: tuple[_Carried, ...] = ()
    # All banks' footprints for one operation and its crossing operands.
    footprints: dict[tuple[int, int], tuple[int, ...]] = field(default_factory=dict)

    def key(self, state: _State) -> tuple[int, ...]:
        """Rank partial schedules: peaks below capacity still predict the
        excess the rest of the block may add."""
        return (
            self._excess(state),
            state.carried_copies,
            state.adjacency_misses,
            state.excess_area,
            sum(state.peaks),
            state.live_area,
            state.unspillable_area,
            state.copies + state.crossed.bit_count(),
        )

    def final_key(self, state: _State) -> tuple[int, ...]:
        """Rank complete schedules: a copy is an instruction, a lower peak
        within capacity is not."""
        return (
            *self.cost_key(state),
            sum(state.peaks),
            state.live_area,
            state.unspillable_area,
        )

    def cost_key(self, state: _State) -> tuple[int, ...]:
        """The part of the final key that predicts instructions: spills,
        copies on loop edges, separated pairs, other copies and values saved
        around calls. A loop edge's copy executes every iteration, where a
        separated pair only loses a fused decode."""
        return (
            self._excess(state),
            state.carried_copies,
            state.adjacency_misses,
            state.excess_area,
            state.copies + state.crossed.bit_count(),
        )

    def _excess(self, state: _State) -> int:
        return sum(
            max(0, peak - len(bank.registers))
            for peak, bank in zip(state.peaks, self.banks, strict=True)
        )

    def sources(self) -> int:
        """The operations nothing has to follow: the first ready set."""
        ready = 0
        for index, successors in enumerate(self.successors):
            if not successors:
                ready |= 1 << index
        return ready

    def ready_after(self, ready: int, state: _State) -> int:
        """The ready set of `state`, given that of the state it was stepped
        from: only a predecessor of the operation placed last can have
        become ready."""
        assert state.order is not None
        index = state.order.operation
        ready ^= 1 << index
        for predecessor in _bits(self.predecessors[index]):
            if not self.successors[predecessor] & state.remaining:
                ready |= 1 << predecessor
        return ready

    def step(self, state: _State, index: int) -> _State | None:
        through = state.live & ~self.definitions[index]
        # Nothing can clobber an unspillable value required by the suffix. Reading a
        # second, different value of that same physical register also conflicts.
        for bit, units in self.unspillable_values.items():
            if through & bit and units & self.clobbers[index]:
                return None
        live = through | self.uses[index]
        unspillable_units = 0
        unspillable_count = 0
        for bit, units in self.unspillable_values.items():
            if live & bit:
                if unspillable_units & units:
                    return None
                unspillable_units |= units
                unspillable_count += 1
        crossing_reads = through & self.uses[index]
        cache_key = (index, crossing_reads)
        footprints = self.footprints.get(cache_key)
        if footprints is None:
            crossing = [self.values[i] for i in _bits(crossing_reads)]
            footprints = tuple(
                instruction_pressure(bank, self.operations[index], crossing)
                - (crossing_reads & mask).bit_count()
                for bank, mask in zip(self.banks, self.bank_values, strict=True)
            )
            self.footprints[cache_key] = footprints
        pressure = [
            (through & mask).bit_count() + footprint
            for mask, footprint in zip(self.bank_values, footprints, strict=True)
        ]
        weight = 0 if self.operations[index].has_trait(NO_CODE) else 1
        # A tied input that outlives its instruction is copied first, unless
        # the allocator can commute in an input that dies here instead.
        copies = 0
        for tied, partners in self.ties[index]:
            if tied & through and not partners & ~through:
                copies += 1
        # Every value of a bank a call clobbers that lives past it takes a
        # callee-saved register, saved and restored, or a spill. Either is
        # paid once, however many calls the value lives across.
        crossed = state.crossed
        clobbered_banks = self.clobbered_banks[index]
        if clobbered_banks:
            for bank_index in _bits(clobbered_banks):
                crossed |= through & self.bank_values[bank_index]
        watch, carried_copies = self._carry(state, index, through)
        misses, pending = state.adjacency_misses, state.pending_first
        if weight:
            if pending >= 0 and pending != index:
                misses += 1
            pending = self.adjacency_predecessors.get(index, -1)
        return _State(
            state.remaining & ~(1 << index),
            live,
            _Order(index, state.order),
            tuple(starmap(max, zip(state.peaks, pressure, strict=True))),
            state.excess_area
            + weight
            * sum(
                max(0, count - len(bank.registers))
                for count, bank in zip(pressure, self.banks, strict=True)
            ),
            state.copies + copies,
            crossed,
            state.live_area
            + weight * sum((live & mask).bit_count() for mask in self.bank_values),
            state.unspillable_area + weight * unspillable_count,
            misses,
            pending,
            watch,
            carried_copies,
        )

    def _carry(
        self, state: _State, index: int, through: int
    ) -> tuple[tuple[int, ...], int]:
        """Follow each carried value upwards from its definition to the last
        read of its old value. The edge needs a copy if the old value is
        still live where the new one is defined, or if something defined
        in between lives across that definition: it can take the old
        value's register, which the new value then cannot have."""
        if not self.carried:
            return state.carried_watch, state.carried_copies
        copies = state.carried_copies
        watch = list(state.carried_watch)
        defined, used = self.definitions[index], self.uses[index]
        for k, carried in enumerate(self.carried):
            competitors = watch[k]
            if competitors:
                if defined & competitors:
                    copies += 1
                    competitors = 0
                elif used & carried.old:
                    competitors = 0
            if index == carried.definition:
                if through & carried.old:
                    copies += 1
                elif not used & carried.old:
                    competitors = through & ~used & carried.bank
            watch[k] = competitors
        return tuple(watch), copies


def _problem(
    block: Block,
    live_out: dict[Value, None],
    banks: tuple[PressureBank, ...],
    unspillable: frozenset[Register],
    can_commute: CanCommute | None = None,
) -> tuple[_BlockProblem, _State]:
    operations = tuple(op for op in block.operations if not op.has_trait(UNSCHEDULED))
    positions = {op: i for i, op in enumerate(operations)}
    values: list[Value] = []
    value_bits: dict[Value, int] = {}
    bank_values = [0] * len(banks)
    unspillable_values: dict[int, int] = {}
    unspillable_units = 0
    for register in unspillable:
        unspillable_units |= register.register_units

    def value_bit(value: Value) -> int:
        if value in value_bits:
            return value_bits[value]
        memberships = [bool(bank.domain(value.type)) for bank in banks]
        units = (
            value.type.register.register_units & unspillable_units
            if isinstance(value.type, FixedRegisterResult)
            else 0
        )
        if is_arbitrary(value) or not (any(memberships) or units):
            value_bits[value] = 0
            return 0
        bit = 1 << len(values)
        value_bits[value] = bit
        values.append(value)
        for i, member in enumerate(memberships):
            if member:
                bank_values[i] |= bit
        if units:
            unspillable_values[bit] = units
        return bit

    successors = [0] * len(operations)
    predecessors = [0] * len(operations)
    uses: list[int] = []
    definitions: list[int] = []
    clobbers: list[int] = []
    ties: list[tuple[tuple[int, int], ...]] = []
    clobbered_banks: list[int] = []
    for i, operation in enumerate(operations):
        inputs = [operand.value for operand in operation.operands]
        dependencies = list(inputs)
        if operation.has_trait(TERMINATOR):
            dependencies.extend(
                operand.value for edge in block.outs for operand in edge.operands
            )
            # The terminator is last even when it has no data dependency on
            # an operation whose result is live in another block.
            for j in range(len(operations)):
                if j != i:
                    successors[j] |= 1 << i
                    predecessors[i] |= 1 << j
        for value in dependencies:
            if isinstance(value.owner, Operation) and value.owner in positions:
                predecessor = positions[value.owner]
                if predecessor != i:
                    successors[predecessor] |= 1 << i
                    predecessors[i] |= 1 << predecessor
        read_bits = 0
        for value in inputs:
            read_bits |= value_bit(value)
        uses.append(read_bits)
        result_bits = 0
        for value in operation.results:
            result_bits |= value_bit(value)
        definitions.append(result_bits)
        clobbers.append(clobbered_register_units(operation) & unspillable_units)
        ties.append(_ties(operation, value_bit, can_commute))
        banks_clobbered = 0
        if operation.has_trait(MI_CLOBBERS):
            for bank_index, bank in enumerate(banks):
                if bank.mask(cast(ClobberProperties, operation.properties).clobbers):
                    banks_clobbered |= 1 << bank_index
        clobbered_banks.append(banks_clobbered)
    live = 0
    for value in live_out:
        # A value that only passes through costs the allocator nothing here
        # when it gives up its register: its next read is beyond the block,
        # so it is the first to go. Only unspillable ones stay in the model.
        if value in value_bits or _unspillable(value, unspillable_units):
            live |= value_bit(value)
    carried = _carried(block, operations, value_bits, live, bank_values)
    problem = _BlockProblem(
        operations,
        banks,
        values,
        tuple(bank_values),
        unspillable_values,
        uses,
        definitions,
        successors,
        predecessors,
        clobbers,
        ties,
        clobbered_banks,
        carried=carried,
    )
    initial = _State(
        (1 << len(operations)) - 1,
        live,
        None,
        tuple((live & mask).bit_count() for mask in bank_values),
        carried_watch=(0,) * len(carried),
    )
    return problem, initial


def _keep_clusters(
    problem: _BlockProblem,
    baseline: _State,
    pairs: list[tuple[Operation, Operation]],
) -> None:
    """Make the requested pairs `baseline`, the input order, has adjacent hard
    constraints if it is within capacity. Overfull blocks keep a soft
    preference, allowing the search to split a pair to reduce spill demand.
    All hard edges follow the valid incumbent."""
    if problem._excess(baseline):
        return
    operations = problem.operations
    for first, second in pairs:
        if not adjacent(operations, first, second):
            continue
        a, b = operations.index(first), operations.index(second)
        for index, operation in enumerate(operations):
            if not emits_instruction(operation):
                continue
            if index < a:
                problem.successors[index] |= 1 << a
                problem.predecessors[a] |= 1 << index
            elif index > b:
                problem.successors[b] |= 1 << index
                problem.predecessors[index] |= 1 << b


def _unspillable(value: Value, unspillable_units: int) -> bool:
    return isinstance(value.type, FixedRegisterResult) and bool(
        value.type.register.register_units & unspillable_units
    )


def _carried(
    block: Block,
    operations: tuple[Operation, ...],
    value_bits: dict[Value, int],
    live_out: int,
    bank_values: list[int],
) -> tuple[_Carried, ...]:
    """The values of the block that edges pass as the next value of an
    argument the block reads and does not pass on.

    As for the loop-carried order of `scheduler/schedule.py`, the edges of
    a successor only this block reaches count too: critical edge splitting
    leaves the operands of a split edge there. So do the edges into the
    block from elsewhere, for a loop header that computes a next value the
    rest of the loop carries to its back edge.

    Found from the uses of the block's results, as a block can have far more
    edges than its values have uses. Their order, that of the use lists, does
    not matter: `_carry()` follows each value on its own and adds up copies.
    """
    carried: list[_Carried] = []
    for definition, operation in enumerate(operations):
        for value in operation.results:
            new = value_bits.get(value, 0)
            if not new:
                continue
            for use in value.uses:
                if not isinstance(use, BlockEdgeOperand):
                    continue
                edge = use.owner
                old = value_bits.get(edge.dest.arguments[use.number], 0)
                if not old or old & live_out or not _passes_on(block, edge):
                    continue
                bank = 0
                for mask in bank_values:
                    if mask & new:
                        bank |= mask
                carried.append(_Carried(definition, new, old, bank))
    return tuple(carried)


def _passes_on(block: Block, edge: BlockEdge) -> bool:
    """Whether `edge` leaves or enters `block`, or leaves a successor that
    only `block` reaches."""
    source = edge.source
    return (
        source is block
        or edge.dest is block
        or (len(source.ins) == 1 and source.ins[0].source is block)
    )


def _ties(
    operation: Operation,
    value_bit: Callable[[Value], int],
    can_commute: CanCommute | None,
) -> tuple[tuple[int, int], ...]:
    operands = operation.operands
    commutations = can_commute(operation) if can_commute is not None else ()
    ties: list[tuple[int, int]] = []
    for index, constraint in enumerate(operand_constraints(operation)):
        if (
            not isinstance(constraint, RegisterClassOperand)
            or constraint.tied_to is None
        ):
            continue
        tied = value_bit(operands[index].value)
        if not tied:
            continue
        partners = 0
        for commutation in commutations:
            if commutation.index0 == index:
                partners |= value_bit(operands[commutation.index1].value)
            elif commutation.index1 == index:
                partners |= value_bit(operands[commutation.index0].value)
        ties.append((tied, partners & ~tied))
    return tuple(ties)


def _evaluate_order(
    problem: _BlockProblem, initial: _State, operations: list[Operation]
) -> _State | None:
    positions = {operation: index for index, operation in enumerate(problem.operations)}
    state = initial
    for operation in reversed(operations):
        if operation.has_trait(UNSCHEDULED):
            continue
        next_state = problem.step(state, positions[operation])
        if next_state is None:
            return None
        state = next_state
    return state


def schedule_adjacent(
    function: MIFunction,
    banks: tuple[PressureBank, ...],
    unspillable_registers: frozenset[Register],
    policy: ShouldScheduleAdjacent | None,
    rebase: RebaseRead | None = None,
    liveness: LivenessInfo | None = None,
    neighbour_key: NeighbourKey | None = None,
) -> None:
    """Cluster requested pairs after flag repair, within a pressure budget.

    Prefer adjacency over smaller live areas/peaks while a bank still fits.
    If it already exceeds capacity, do not increase its peak, and never add
    a copy on a loop edge (`_carry()`). SSA dependencies
    and physical unspillable lifetimes always take precedence. Pressure is an
    estimate before allocation, not a guarantee about fixed-register spills.

    Where the clustered order fails those checks, `rebase` may let the
    pair's first operation read the result of an instruction between them
    instead of that instruction's input: a compare that reads a loop index
    before its increment then moves after it without keeping both indices
    live (doc/scheduling.md, "Loop-carried values").

    `liveness` is that of the function, computed when first needed if not
    given; only its block boundaries are read, which neither an order nor
    `rebase` changes.

    `neighbour_key` asks for pairs without an edge between them, after the
    requested ones and under the same budget; the second moves up behind
    the first, or the first down to the second (`neighbour_order()`).
    """
    for block in function.blocks:
        pairs = requested_pairs(block.operations, policy) if policy else []
        neighbours = (
            requested_neighbours(block.operations, neighbour_key, NEIGHBOUR_REACH)
            if neighbour_key
            else []
        )
        if all(
            adjacent(block.operations, first, second)
            for first, second in (*pairs, *neighbours)
        ):
            continue
        if liveness is None:
            liveness = compute_liveness(set(), function)
        live_out = liveness[block].live_out
        problem, initial = _problem(block, live_out, banks, unspillable_registers)
        baseline = _evaluate_order(problem, initial, block.operations)
        if baseline is None:
            raise ValueError(
                "adjacency scheduling requires repaired unspillable lifetimes"
            )
        limits = tuple(
            max(peak, len(bank.registers))
            for peak, bank in zip(baseline.peaks, banks, strict=True)
        )
        for first, second in pairs:
            if adjacent(block.operations, first, second):
                continue
            candidate = clustered_order(block.operations, first, second)
            if candidate is None:
                continue
            score = _evaluate_order(problem, initial, candidate)
            if _acceptable(score, baseline, limits):
                assert score is not None
                block.operations[:] = candidate
                baseline = score
                continue
            if rebase is None:
                continue
            rebased = _rebased_order(
                block,
                first,
                second,
                rebase,
                (live_out, banks, unspillable_registers),
                baseline,
                limits,
            )
            if rebased is not None:
                problem, initial, baseline = rebased
        if neighbours:
            _Suffix(block.operations, problem, initial).cluster(neighbours, limits)


class _Suffix:
    """The walk's states of a block's order from the bottom up, kept for
    reorders that permute one window: outside it the live values stay the
    same, so only the window is stepped again, and above it only until the
    states agree on what decides loop-edge copies. `states[k]` is the state
    above operation k; those from `valid` down are those of the order."""

    __slots__ = ("initial", "operations", "positions", "problem", "states", "valid")

    def __init__(
        self, operations: list[Operation], problem: _BlockProblem, initial: _State
    ) -> None:
        self.operations = operations
        self.problem = problem
        self.initial = initial
        self.positions = {op: index for index, op in enumerate(problem.operations)}
        self.states: list[_State | None] = [None] * len(operations)
        self.valid = len(operations)

    def _step(self, state: _State, op: Operation) -> _State | None:
        if op.has_trait(UNSCHEDULED):
            return state
        return self.problem.step(state, self.positions[op])

    def at(self, k: int) -> _State:
        """The state above operation `k` in the current order."""
        if k >= len(self.operations):
            return self.initial
        while self.valid > k:
            below = (
                self.states[self.valid] if self.valid < len(self.operations) else None
            )
            index = self.valid - 1
            state = self._step(below or self.initial, self.operations[index])
            assert state is not None
            self.states[index] = state
            self.valid = index
        state = self.states[k]
        assert state is not None
        return state

    def cluster(
        self, pairs: list[tuple[Operation, Operation]], limits: tuple[int, ...]
    ) -> None:
        """Bring each pair together where no bank's peak passes its limit
        and no copy on a loop edge is added, from the bottom up."""
        operations = self.operations
        index = {op: k for k, op in enumerate(operations)}
        pairs = sorted(pairs, key=lambda pair: -index[pair[1]])
        for first, second in pairs:
            if adjacent(operations, first, second):
                continue
            candidate = neighbour_order(operations, first, second)
            if candidate is None:
                continue
            start = operations.index(first)
            end = operations.index(second)
            window = self._window(candidate, start, end)
            if window is None or not self._fits(candidate, start, window, limits):
                continue
            operations[:] = candidate
            self.states[start : end + 1] = window
            self.valid = start

    def _window(
        self, candidate: list[Operation], start: int, end: int
    ) -> list[_State | None] | None:
        states: list[_State | None] = [None] * (end - start + 1)
        state = self.at(end + 1)
        for k in range(end, start - 1, -1):
            stepped = self._step(state, candidate[k])
            if stepped is None:
                return None
            state = stepped
            states[k - start] = state
        return states

    def _fits(
        self,
        candidate: list[Operation],
        start: int,
        window: list[_State | None],
        limits: tuple[int, ...],
    ) -> bool:
        new = window[0]
        assert new is not None
        # Above the window the same values are live, so the peaks there
        # stay below the limits they met before.
        if any(peak > limit for peak, limit in zip(new.peaks, limits, strict=True)):
            return False
        old = self.at(start)
        k = start
        while new.carried_watch != old.carried_watch and k > 0:
            k -= 1
            stepped = self._step(new, candidate[k])
            assert stepped is not None
            new, old = stepped, self.at(k)
        return new.carried_copies <= old.carried_copies


def _acceptable(
    score: _State | None, baseline: _State, limits: tuple[int, ...]
) -> bool:
    return (
        score is not None
        and score.carried_copies <= baseline.carried_copies
        and all(peak <= limit for peak, limit in zip(score.peaks, limits, strict=True))
    )


def _rebased_order(
    block: Block,
    first: Operation,
    second: Operation,
    rebase: RebaseRead,
    context: tuple[dict[Value, None], tuple[PressureBank, ...], frozenset[Register]],
    baseline: _State,
    limits: tuple[int, ...],
) -> tuple[_BlockProblem, _State, _State] | None:
    """Try `rebase` with each instruction between `first` and `second`, and
    cluster the pair behind it. Keep the first rewrite whose order passes
    the checks against `baseline`, and return the block problem of that
    order with its score; undo the others and leave the block as it was."""
    live_out, banks, unspillable_registers = context
    operations = list(block.operations)
    start, end = operations.index(first), operations.index(second)
    for mover in operations[start + 1 : end]:
        if not emits_instruction(mover):
            continue
        undo = rebase(first, mover)
        if undo is None:
            continue
        candidate = clustered_order(operations, first, second)
        if candidate is not None:
            block.operations[:] = candidate
            problem, initial = _problem(block, live_out, banks, unspillable_registers)
            score = _evaluate_order(problem, initial, candidate)
            if _acceptable(score, baseline, limits):
                assert score is not None
                return problem, initial, score
            block.operations[:] = operations
        undo()
    return None


def _evaluate_indices(
    problem: _BlockProblem, initial: _State, order: list[int]
) -> _State | None:
    state: _State | None = initial
    for index in reversed(order):
        state = problem.step(state, index)
        if state is None:
            return None
    return state


def _hoist_above_calls(
    problem: _BlockProblem,
    initial: _State,
    state: _State,
    options: PressureScheduleOptions,
    statistics: PressureScheduleStatistics,
) -> _State:
    """Move work that follows a call, with what it needs from behind the
    call, in front of it, where that improves the cost key.

    The search builds schedules from the bottom: it places such work below
    the call while the call is still unscheduled and only sees what living
    across the call costs once it reaches the call. A comparison and the
    `cmov` reading its flags, both behind the call, keep their two inputs
    live across it where the selected value alone would do.
    """
    if not any(problem.clobbered_banks):
        return state
    order = _order(state.order)
    calls = [i for i in order if problem.clobbered_banks[i]]
    predecessors = problem.predecessors
    best = state
    tries = 0
    for call in calls:
        position = order.index(call)
        after = 0
        for index in order[position + 1 :]:
            after |= 1 << index
        for candidate in order[position + 1 :]:
            if not after >> candidate & 1:
                continue
            # What the candidate needs from behind the call moves with it.
            group = 0
            pending = 1 << candidate
            while pending:
                bit = pending & -pending
                pending ^= bit
                if not group & bit:
                    group |= bit
                    pending |= predecessors[bit.bit_length() - 1] & after
            if any(predecessors[i] >> call & 1 for i in _bits(group)):
                continue
            # Only a group in which an input from in front of the call dies
            # can shorten what crosses it.
            reads = defined = later = 0
            for i in _bits(group):
                reads |= problem.uses[i]
                defined |= problem.definitions[i]
            for i in _bits(after & ~group):
                later |= problem.uses[i]
            if not reads & ~defined & ~later & ~initial.live:
                continue
            if tries == options.max_call_hoists:
                statistics.budget_exhaustions += 1
                statistics.candidate_evaluations += tries
                return best
            tries += 1
            behind = order[position + 1 :]
            trial = [
                *order[:position],
                *(i for i in behind if group >> i & 1),
                call,
                *(i for i in behind if not group >> i & 1),
            ]
            score = _evaluate_indices(problem, initial, trial)
            # Lower peaks alone do not pay for moving work: what lives
            # across a call is stored and reloaded whatever the peak.
            if score is not None and problem.cost_key(score) < problem.cost_key(best):
                # The rest of the loop walks the old order behind the call;
                # what moved is no longer behind it.
                order = trial
                best = score
                position = order.index(call)
                after &= ~group
    statistics.candidate_evaluations += tries
    return best


def _dominates(first: _State, second: _State) -> bool:
    """Only compare equivalent suffix sets; future live sets then agree."""
    return (
        first.remaining == second.remaining
        and first.live == second.live
        and all(a <= b for a, b in zip(first.peaks, second.peaks, strict=True))
        and first.excess_area <= second.excess_area
        and first.copies <= second.copies
        and not first.crossed & ~second.crossed
        and first.live_area <= second.live_area
        and first.unspillable_area <= second.unspillable_area
        and first.adjacency_misses <= second.adjacency_misses
        and first.pending_first == second.pending_first
        and first.carried_copies <= second.carried_copies
        and first.carried_watch == second.carried_watch
    )


def _search(
    problem: _BlockProblem,
    initial: _State,
    baseline: _State,
    options: PressureScheduleOptions,
    statistics: PressureScheduleStatistics,
    width: int,
    *,
    max_evaluations: int | None = None,
) -> _State:
    beam = [initial]
    # Of each state in the beam: the operations it can place next, as bits.
    ready_sets = [problem.sources()]
    evaluations = 0
    budget = options.max_evaluations if max_evaluations is None else max_evaluations
    # No bank's peak goes beyond the baseline's, but for one that fits and
    # stays within capacity: such a peak costs nothing (`final_key()`).
    bound = tuple(
        max(peak, len(bank.registers))
        for peak, bank in zip(baseline.peaks, problem.banks, strict=True)
    )
    for _ in problem.operations:
        # Each with its key, its number, which keeps the order of exact ties,
        # and the ready set of the state it continues.
        candidates: list[tuple[tuple[int, ...], int, _State, int]] = []
        for state, ready in zip(beam, ready_sets, strict=True):
            # Prefer the original suffix on exact ties; the choice is stable
            # across processes and independent of object hashes.
            pending = ready
            legal = 0
            while pending:
                index = pending.bit_length() - 1
                pending ^= 1 << index
                if evaluations >= budget:
                    statistics.budget_exhaustions += 1
                    statistics.candidate_evaluations += evaluations
                    return baseline
                evaluations += 1
                candidate = problem.step(state, index)
                if candidate is None:
                    continue
                if any(a > b for a, b in zip(candidate.peaks, bound, strict=True)):
                    continue
                candidates.append(
                    (problem.key(candidate), len(candidates), candidate, ready)
                )
                legal += 1
                if legal >= options.ready_limit:
                    break
        if not candidates:
            statistics.dead_ends += 1
            statistics.candidate_evaluations += evaluations
            return baseline
        candidates.sort()
        beam = []
        ready_sets = []
        for _key, _number, candidate, ready in candidates:
            if any(_dominates(other, candidate) for other in beam):
                continue
            beam.append(candidate)
            # Only the states that go on need their ready sets.
            ready_sets.append(problem.ready_after(ready, candidate))
            if len(beam) == width:
                break
    statistics.candidate_evaluations += evaluations
    best = min(beam, key=problem.key)
    return best if problem.final_key(best) < problem.final_key(baseline) else baseline


def _retry_pressure(
    problem: _BlockProblem,
    initial: _State,
    incumbent: _State,
    options: PressureScheduleOptions,
    statistics: PressureScheduleStatistics,
) -> _State:
    """Restart a search that still exceeds capacity with wider beams, within
    the retry budget: the beam of `retry_beam_width` for a block the
    ordinary beam searched, `large_retry_beam_widths` in turn for a longer
    one.

    Clobbers can force unavoidable excess: those blocks keep their ordinary
    result, as do blocks whose excess is that of their exit already, which
    no order lowers. Partial schedules cannot replace a complete incumbent;
    a failed or exhausted retry returns it unchanged.
    """
    if len(problem.operations) > options.beam_max_operations:
        widths = options.large_retry_beam_widths
    elif options.retry_beam_width > options.beam_width:
        widths = (options.retry_beam_width,)
    else:
        widths = ()
    budget = options.retry_max_evaluations
    # Every schedule has at least the peaks of the block's exit.
    floor = problem._excess(initial)
    if (
        not widths
        or problem._excess(incumbent) <= floor
        or any(problem.clobbered_banks)
    ):
        return incumbent
    statistics.blocks_retried += 1
    improved = False
    for width in widths:
        if budget <= 0 or problem._excess(incumbent) <= floor:
            break
        before = statistics.candidate_evaluations
        candidate = _search(
            problem,
            initial,
            incumbent,
            options,
            statistics,
            width,
            max_evaluations=budget,
        )
        used = statistics.candidate_evaluations - before
        statistics.retry_evaluations += used
        budget -= used
        if (
            problem._excess(candidate) >= problem._excess(incumbent)
            or candidate.carried_copies > incumbent.carried_copies
            or candidate.adjacency_misses > incumbent.adjacency_misses
            or candidate.copies + candidate.crossed.bit_count()
            > incumbent.copies + incumbent.crossed.bit_count()
        ):
            continue
        incumbent = candidate
        improved = True
    if improved:
        statistics.retry_improvements += 1
    return incumbent


def _single_order(operations: list[Operation]) -> bool:
    """Whether each scheduled operation reads a result of the one before it,
    or is the terminator, so that no other order is legal."""
    previous: Operation | None = None
    for operation in operations:
        if operation.has_trait(UNSCHEDULED):
            continue
        if (
            previous is not None
            and not operation.has_trait(TERMINATOR)
            and not any(
                operand.value.owner is previous for operand in operation.operands
            )
        ):
            return False
        previous = operation
    return True


def schedule_pressure(
    function: MIFunction,
    banks: tuple[PressureBank, ...],
    unspillable_registers: frozenset[Register] = frozenset(),
    options: PressureScheduleOptions = DEFAULT_OPTIONS,
    *,
    should_schedule_adjacent: ShouldScheduleAdjacent | None = None,
    can_commute: CanCommute | None = None,
    rebase_read: RebaseRead | None = None,
    statistics: PressureScheduleStatistics | None = None,
) -> PressureScheduleStatistics:
    """Improve block orders after flag normalization, with bounded search.

    Input order is always a candidate. Large blocks use a width-one search;
    oversized blocks and incomplete searches retain the input. An additional
    greedy run makes the beam experiment at least as good as that run's score.
    Blocks still exceeding capacity retry with wider beams, within a budget
    of their own. Healthy blocks, blocks with bank clobbers and blocks whose
    excess their exit forces retain their ordinary result. `options` holds
    the limits.
    `can_commute` gives the operand swaps the allocator may make, so that a
    tied input it can swap for one that dies costs no copy. `rebase_read`
    lets requested pairs cluster behind an instruction their first operation
    can read the result of instead (`schedule_adjacent()`). The counts are
    added to `statistics` where given, and returned.
    """
    if not function.has_property(SCHEDULED) or function.has_property(
        REGISTERS_ASSIGNED
    ):
        raise ValueError("pressure scheduling requires scheduled MIR before allocation")
    if statistics is None:
        statistics = PressureScheduleStatistics()
    # Nothing here moves an operation to another block, so this stays valid.
    liveness = compute_liveness(set(), function)
    if should_schedule_adjacent is not None:
        schedule_adjacent(
            function,
            banks,
            unspillable_registers,
            should_schedule_adjacent,
            rebase_read,
            liveness,
        )
    for block in function.blocks:
        size = sum(not op.has_trait(UNSCHEDULED) for op in block.operations)
        if size < 2:
            continue
        if size > options.max_operations:
            statistics.oversized_blocks += 1
            continue
        if _single_order(block.operations):
            continue
        statistics.blocks_considered += 1
        problem, initial = _problem(
            block,
            liveness[block].live_out,
            banks,
            unspillable_registers,
            can_commute,
        )
        pairs = (
            requested_pairs(problem.operations, should_schedule_adjacent)
            if should_schedule_adjacent is not None
            else []
        )
        problem.adjacency_predecessors = {
            problem.operations.index(second): problem.operations.index(first)
            for first, second in pairs
        }
        baseline = _evaluate_indices(problem, initial, list(range(size)))
        if baseline is None:
            raise ValueError(
                "pressure scheduling requires repaired unspillable lifetimes"
            )
        _keep_clusters(problem, baseline, pairs)
        best = _search(problem, initial, baseline, options, statistics, 1)
        if size <= options.beam_max_operations and options.beam_width > 1:
            alternative = _search(
                problem, initial, baseline, options, statistics, options.beam_width
            )
            if problem.final_key(alternative) < problem.final_key(best):
                best = alternative
        best = _retry_pressure(problem, initial, best, options, statistics)
        best = _hoist_above_calls(problem, initial, best, options, statistics)
        if best is baseline:
            continue
        unscheduled = [op for op in block.operations if op.has_trait(UNSCHEDULED)]
        block.operations[:] = unscheduled + [
            problem.operations[i] for i in _order(best.order)
        ]
        statistics.blocks_changed += 1
    if should_schedule_adjacent is not None:
        schedule_adjacent(
            function,
            banks,
            unspillable_registers,
            should_schedule_adjacent,
            rebase_read,
            liveness,
        )
    return statistics
