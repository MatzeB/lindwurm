"""What allocation decisions weigh: how often a block or an edge runs
(`_weight()`, `_edge_weight()`), what a loop reads and clobbers and how much
room it leaves (`_prepare_loop_costs()`), and what storing, restoring or
recreating a value costs, also as an eviction's price (`_two_part_cost()`).

Requires the block frequencies and the flow summaries in the context
(`RegAllocContext.frequencies`, `RegAllocContext.flow`). allocate_registers()
runs `_prepare_loop_costs()` once, after carrying loop invariants and
computing the flow, and before the walk over the blocks reads the loop
costs."""

from __future__ import annotations

from dataclasses import dataclass, field
from math import fsum

from analysis.register_pressure import (
    RegisterPressure,
)
from graph.loops import Loop, loop_regions
from ir.ir import (
    Block,
    BlockEdge,
    BlockEdgeOperand,
    OpOperand,
    Value,
    value_block,
)
from mir.mioperation import (
    IS_CALL,
    ControlFlowShape,
    FixedRegisterResult,
    MIOperationName,
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
)
from mir.registers import (
    Register,
    RegisterClass,
    RegisterUnits,
    SubRegIndex,
)

from .context import (
    CallDemand,
    RegAllocContext,
    RegAllocState,
    _is_rematerializable,
    _operation_clobbers,
)
from .flow import (
    LOOP_EXIT_PENALTY,
    NO_NEXT_USE,
)
from .liveness import (
    ValueSet,
)


def _weight(ctx: RegAllocContext, block: Block) -> float:
    return 1.0 if ctx.frequencies is None else ctx.frequencies.bounded_weight(block)


def _loop_reads(ctx: RegAllocContext, loop: Loop[Block], value: Value) -> bool:
    sites = ctx.loop_read_positions.get(value)
    return sites is not None and ctx.loop_members[loop].has_occurrence(sites)


def _prepare_loop_costs(
    ctx: RegAllocContext, pressure: RegisterPressure | None
) -> None:
    """Cache loop regions, their peak register demand per bank, as libfirm's
    beloopana measures it, and the cost of rebuilding an invariant at entry.

    A spilled invariant expected in a register at the loop header must be
    recreated on backedges even if its next instruction use is conditional.
    That register obligation can cost more than the nearest actual use. It
    only exists for a value the loop reads where it could use the register as
    it is (_reads_in_place()); the others are rebuilt where they are needed.
    """
    assert ctx.flow is not None
    root = ctx.flow.loops.root
    ctx.loop_members = loop_regions(root)
    # Index reads once. An interval query replaces a set of all values read
    # by each loop, which would repeat the inner loops' reads at every level.
    block_clobbers: dict[Block, RegisterUnits] = {}
    calling_blocks: set[Block] = set()
    for index, block in enumerate(ctx.loop_members[root]):
        clobbers = 0
        reads: ValueSet = set()
        for operation in block.operations:
            clobbers |= _operation_clobbers(operation)
            if operation.name.has_trait(IS_CALL):
                calling_blocks.add(block)
            reads.update(operand.value for operand in operation.operands)
        reads.update(operand.value for edge in block.outs for operand in edge.operands)
        block_clobbers[block] = clobbers
        for value in reads:
            ctx.loop_read_positions.setdefault(value, []).append(index)

    for loop in ctx.loop_members:
        # Fold each child summary into its parent. Each operation and each
        # block's register pressure contribute to just one direct summary.
        clobbers = 0
        for member in loop.members:
            if isinstance(member, Loop):
                clobbers |= ctx.loop_clobbers[member]
                if member in ctx.calling_loops:
                    ctx.calling_loops.add(loop)
            else:
                clobbers |= block_clobbers[member]
                if member in calling_blocks:
                    ctx.calling_loops.add(loop)
        ctx.loop_clobbers[loop] = clobbers
        if loop is not root and pressure is not None:
            ctx.loop_pressure[loop] = {
                bank.name: max(
                    ctx.loop_pressure[member][bank.name]
                    if isinstance(member, Loop)
                    else pressure.blocks[member][bank.name].count
                    for member in loop.members
                )
                for bank in ctx.pressure_banks
            }

    _prepare_call_demand(ctx, calling_blocks)

    # Once the outer loops' summaries are known too (_has_room()), and inner
    # loops first: a value's first loop is the innermost one around it.
    for loop, members in ctx.loop_members.items():
        if loop is root:
            continue
        header = loop.members[0]
        assert isinstance(header, Block)
        for value in ctx.liveness[header].live_in:
            if not _is_rematerializable(value) or value_block(value) in members:
                continue
            if _reads_in_place(ctx, value, loop):
                ctx.loop_rematerialization.setdefault(value, {})[loop] = _weight(
                    ctx, header
                )


def _prepare_call_demand(ctx: RegAllocContext, calling_blocks: set[Block]) -> None:
    """Record, for each call in a loop and each loop around it, the values
    that cross the call and need a register the call leaves alone
    (`RegAllocContext.loop_call_demand`, read by _make_call_room()).

    One backward walk over each calling block in a loop. A value counts
    for a loop that defines or reads it; one living through that loop
    unread is what _make_call_room() may turn out, so it is no demand
    there. A value with a recipe is no demand either: it is recreated
    after the call. Live-ins and the header's arguments are kept by value,
    as only the entry knows which of them arrive in memory.

    Each value is classified once per loop and counted when it becomes
    live and when its definition ends it (_DemandWalk), so a call costs
    its own operands and results, and a block its live-out set. A bank in
    which no register survives a loop's clobbers records nothing for it,
    and a function whose loops have no such bank is not walked at all.
    """
    assert ctx.flow is not None
    loops = ctx.flow.loops
    # A loop holding an indirect branch is left alone: its joins carry the
    # values crossing different calls together, so registers counted per
    # call fall short, and what a turn-out frees can cost the dispatch a
    # carried argument's register.
    indirect: set[Loop[Block]] = set()
    for block in ctx.loop_members[loops.root]:
        name = block.terminator().name if block.operations else None
        if (
            isinstance(name, MIOperationName)
            and name.control_flow is ControlFlowShape.INDIRECT
        ):
            loop = loops.node2loop.get(block)
            while loop is not None and loop.depth:
                indirect.add(loop)
                loop = loop.parent
    # A bank in which no register survives the loop's clobbers has no
    # unread live-in to turn out: no demand is recorded for it.
    surviving: dict[Loop[Block], tuple[int, ...]] = {}
    for loop in ctx.loop_members:
        if loop is loops.root or loop in indirect or loop not in ctx.calling_loops:
            continue
        avoid_units = ctx.loop_clobbers[loop] | ctx.unallocatable_units
        kept = tuple(
            index
            for index, bank in enumerate(ctx.pressure_banks)
            if any(
                register.register_units & ~avoid_units for register in bank.registers
            )
        )
        if kept:
            surviving[loop] = kept
    if not surviving:
        return
    roles: dict[Value, dict[Loop[Block], int]] = {}
    banks: dict[Value, tuple[int, ...]] = {}
    held: dict[
        tuple[RegisterClass | Register, SubRegIndex | None, Loop[Block]], bool
    ] = {}
    for block in ctx.loop_members[loops.root]:
        loop = loops.node2loop.get(block)
        if block not in calling_blocks or loop is None or not loop.depth:
            continue
        chain: list[Loop[Block]] = []
        while loop is not None and loop.depth:
            if loop in surviving:
                chain.append(loop)
            loop = loop.parent
        if not chain:
            continue
        walk = _DemandWalk(ctx, chain, surviving, roles, banks, held)
        for value in ctx.liveness[block].live_out:
            walk.add(value)
        for edge in block.outs:
            for operand in edge.operands:
                walk.add(operand.value)
        weight = _weight(ctx, block)
        for operation in reversed(block.operations):
            for result in operation.results:
                walk.remove(result)
            if operation.name.has_trait(IS_CALL):
                walk.call(weight)
            for operand in operation.operands:
                walk.add(operand.value)
        walk.finish()


def _held_across(
    registers: tuple[Register, ...],
    index: SubRegIndex | None,
    avoid_units: RegisterUnits,
) -> bool:
    """Whether one of the `registers` a value may take (in their
    subregister `index`) survives `avoid_units` whole, or none survives in
    part either. Where the calls keep only a part of each, such as the low
    half of AArch64's Q8 to Q15 for a vector, the value crosses them in
    memory whatever the loop entry turns out: it is no demand."""
    partial = False
    for register in registers:
        # A value in a subregister needs only that part.
        if index is not None:
            register = register.sub_registers.get(index, register)
        if not register.register_units & avoid_units:
            return True
        partial = partial or bool(register.register_units & ~avoid_units)
    return not partial


# A value's role in a loop, for _DemandWalk.
_NO_DEMAND = 0
_DEFINED_INSIDE = 1
_ENTERING = 2


@dataclass(slots=True)
class _DemandWalk:
    """The backward walk of one block for _prepare_call_demand(): running
    counts of the values defined in each loop of `chain`, per pressure
    bank, and the open runs of the entering values."""

    ctx: RegAllocContext
    chain: list[Loop[Block]]
    # The pressure banks with a surviving register, per loop.
    surviving: dict[Loop[Block], tuple[int, ...]]
    # Shared by the blocks of a function: each value's role per loop and
    # the indices of its pressure banks.
    roles: dict[Value, dict[Loop[Block], int]]
    banks: dict[Value, tuple[int, ...]]
    # Per register class or fixed register, subregister and loop, whether
    # a register the loop's calls leave can hold its values
    # (`_held_across()`).
    held: dict[tuple[RegisterClass | Register, SubRegIndex | None, Loop[Block]], bool]
    demands: list[CallDemand] = field(init=False)
    counts: list[int] = field(init=False)
    # Per loop of `chain`, each surviving bank's slot in `demands`.
    slots: list[dict[int, int]] = field(init=False)
    # Each live value's slots in `demands` where it is defined inside, and
    # those where it enters, with the number of calls recorded before it
    # became live.
    live: dict[Value, tuple[list[int], list[tuple[int, int]]]] = field(
        default_factory=dict
    )

    def __post_init__(self) -> None:
        self.demands = []
        self.slots = []
        for loop in self.chain:
            per_loop = self.ctx.loop_call_demand.setdefault(loop, {})
            slots: dict[int, int] = {}
            for index in self.surviving[loop]:
                slots[index] = len(self.demands)
                self.demands.append(
                    per_loop.setdefault(
                        self.ctx.pressure_banks[index].name, CallDemand()
                    )
                )
            self.slots.append(slots)
        self.counts = [0] * len(self.demands)

    def _held(self, value: Value, loop: Loop[Block]) -> bool:
        constraint = value.type
        match constraint:
            case RegisterClassResult(register_class=cls):
                which: RegisterClass | Register = cls
                registers: tuple[Register, ...] = cls.members
            case FixedRegisterResult(register=register):
                which = register
                registers = (register,)
            case _:
                return True
        index = constraint.subregister_index
        key = (which, index, loop)
        held = self.held.get(key)
        if held is None:
            avoid_units = self.ctx.loop_clobbers[loop] | self.ctx.unallocatable_units
            held = self.held[key] = _held_across(registers, index, avoid_units)
        return held

    def _role(self, value: Value, loop: Loop[Block]) -> int:
        roles = self.roles.setdefault(value, {})
        role = roles.get(loop)
        if role is None:
            members = self.ctx.loop_members[loop]
            if value.owner is loop.members[0] or (
                value_block(value) not in members and _loop_reads(self.ctx, loop, value)
            ):
                role = _ENTERING
            elif value_block(value) in members:
                role = _DEFINED_INSIDE
            else:
                role = _NO_DEMAND
            roles[loop] = role
        return role

    def add(self, value: Value) -> None:
        if value in self.live:
            return
        inside: list[int] = []
        entering: list[tuple[int, int]] = []
        self.live[value] = (inside, entering)
        banks = self.banks.get(value)
        if banks is None:
            banks = ()
            if not _is_rematerializable(value):
                banks = tuple(
                    index
                    for index, bank in enumerate(self.ctx.pressure_banks)
                    if bank.domain(value.type)
                )
            self.banks[value] = banks
        if not banks:
            return
        for depth, loop in enumerate(self.chain):
            if not self._held(value, loop):
                continue
            role = self._role(value, loop)
            slots = self.slots[depth]
            for bank in banks:
                slot = slots.get(bank)
                if slot is None:
                    continue
                if role == _DEFINED_INSIDE:
                    self.counts[slot] += 1
                    inside.append(slot)
                elif role == _ENTERING:
                    entering.append((slot, len(self.demands[slot].calls)))

    def remove(self, value: Value) -> None:
        entry = self.live.pop(value, None)
        if entry is None:
            return
        inside, entering = entry
        for slot in inside:
            self.counts[slot] -= 1
        for slot, first in entering:
            self._close(value, slot, first)

    def call(self, weight: float) -> None:
        for demand, count in zip(self.demands, self.counts, strict=True):
            demand.calls.append((weight, count))

    def finish(self) -> None:
        for value, (_, entering) in self.live.items():
            for slot, first in entering:
                self._close(value, slot, first)
        self.live.clear()

    def _close(self, value: Value, slot: int, first: int) -> None:
        demand = self.demands[slot]
        end = len(demand.calls)
        if end > first:
            demand.runs.append((value, first, end))


def _reads_in_place(ctx: RegAllocContext, value: Value, loop: Loop[Block]) -> bool:
    """Whether `loop` reads `value` where it could use its register as it is.

    An ordinary register read saves a recreation. Fixed or overwritten
    operands need a copy anyway, except that a long recipe costs more
    than a copy, and a tied read may save bytes if its bank has room.
    Edge arguments never count.

    With release_sparse_recipes, a bank over capacity drops the
    obligation to keep a recipe at the loop header for reads
    totalling less than a quarter of a round. Otherwise keep ordinary reads
    even in cold arms. Fixed and tied reads of long recipes alone must
    meet the same frequency threshold even when the bank has room.
    """
    cheaper = ctx.copy_cheaper(value) and _has_room(ctx, value, loop)
    long = ctx.release_sparse_recipes and ctx.long_recreation(value)
    members = ctx.loop_members[loop]
    ordinary = False
    weights: list[float] = []
    for use in value.uses:
        if not isinstance(use, OpOperand) or use.owner.block not in members:
            continue
        constraint = operand_constraints(use.owner)[use.number]
        if isinstance(constraint, RegisterClassOperand) and (
            constraint.tied_to is None or cheaper
        ):
            if isinstance(value.owner, Block) or not ctx.release_sparse_recipes:
                return True
            ordinary = True
        elif not long:
            continue
        weights.append(_weight(ctx, use.owner.block))
    header = loop.members[0]
    assert isinstance(header, Block)
    return bool(weights) and (
        4 * fsum(weights) >= _weight(ctx, header)
        or (ordinary and _has_room(ctx, value, loop))
    )


def _has_room(ctx: RegAllocContext, value: Value, loop: Loop[Block]) -> bool:
    """Whether the registers of `value`'s bank hold the peak demand of `loop`,
    which counts `value` if it lives through the loop, but for the values
    that live through the outermost loop around it unread: those give up a
    register for a store before it and a reload after, at most, such as the
    callee-saved registers, pushed and popped once per call, and constants
    of later code."""
    peak = ctx.loop_pressure.get(loop)
    if peak is None:
        return False
    outermost = ctx.outermost_loops[loop]
    header = loop.members[0]
    assert isinstance(header, Block)
    passing = [
        live
        for live in ctx.liveness[header].live_in
        if not _loop_reads(ctx, outermost, live)
    ]
    return all(
        peak[bank.name] - sum(1 for live in passing if bank.domain(live.type))
        <= len(bank.registers)
        for bank in ctx.pressure_banks
        if bank.domain(value.type)
    )


def _rematerialization_cost(state: RegAllocState, value: Value) -> float:
    cost = state.next_uses.lookahead(value).use_weight
    for loop, weight in state.ctx.loop_rematerialization.get(value, {}).items():
        if (
            state.block is value_block(value)
            or state.block in state.ctx.loop_members[loop]
        ):
            cost = max(cost, weight)
    return cost


def _spill_store_cost(state: RegAllocState, value: Value) -> float:
    """The weighted store that spilling `value` adds: none for a value with a
    valid stack copy, otherwise one at its definition or here, whichever is
    colder. Not for rematerializable values."""
    if value in state.in_memory:
        return 0.0
    return min(
        _weight(state.ctx, value_block(value)),
        _weight(state.ctx, state.block),
    )


def _spill_restore_cost(state: RegAllocState, value: Value) -> float:
    """Additional work until the next restore, in weighted instruction units.

    A stack copy removes the store; a constant needs only rematerialization.
    Callee-save entry values participate in this calculation like any other
    value. Unlike eviction ranking, this includes the cost of spilling for
    an imminent clobber, which a preservation copy might avoid.
    """
    ahead = state.next_uses.lookahead(value)
    if _is_rematerializable(value):
        return _rematerialization_cost(state, value)
    return 2.0 * (_spill_store_cost(state, value) + ahead.use_weight)


def _two_part_cost(state: RegAllocState, value: Value, distance: int) -> float:
    """Eviction cost: the store in full, since it is paid once whatever
    comes next, and the restores per instruction of distance to the next use,
    as LLVM divides a live range's spill weight by its size: a nearer use
    wants the register back sooner, and another eviction follows.

    A value with a valid stack copy thus costs only its restores' density,
    and a value without one cannot become cheaper than its store by waiting
    long. Ranking by the whole cost instead makes a value that was reloaded
    once the cheapest victim of every later eviction, reloaded before each
    of its reads (doc/regalloc_ideas.md); dividing all of it by the distance
    spreads a store that is paid at the eviction, every round in a loop.

    A constant's rematerialization, its loop weight included, is divided
    like a restore: pricing a loop's recreation in full turns out other
    values of that loop instead, which cost more. A value that only waits
    for the return, the caller's value in a callee-saved register, pays its
    store at its definition, the entry, even where the evicting block is
    colder: every path to a return needs its slot, so the save lands on the
    hot paths into the function whatever block evicts it. Its restores stay
    spread like any other value's; counting them in full, too, ranks it on
    another scale than the values it competes with.

    The distance divides without its loop exit penalties, the instructions
    alone: a use beyond a loop exit is otherwise a million instructions off,
    and every value read next in the hot loop after a cold block looks free
    to restore there.

    A long recipe defined and read again in this block also pays for
    one recreation in full. Otherwise a distant read makes even a
    repeatedly rebuilt address cheaper to lose than a callee save.
    """
    next_read = distance
    if distance < NO_NEXT_USE:
        distance %= LOOP_EXIT_PENALTY
    if _is_rematerializable(value):
        cost = _rematerialization_cost(state, value) / max(distance, 1)
        if (
            state.ctx.keep_long_recreations
            and state.ctx.long_recreation(value)
            and value_block(value) is state.block
            and state.next_uses.within_block(next_read)
        ):
            cost += 2.0 * _weight(state.ctx, state.block)
        return cost
    ahead = state.next_uses.lookahead(value)
    if value not in state.in_memory and _waits_for_return(value):
        store = _weight(state.ctx, value_block(value))
    else:
        store = _spill_store_cost(state, value)
    return 2.0 * (store + ahead.use_weight / max(distance, 1))


def _waits_for_return(value: Value) -> bool:
    """Whether `value` is an argument of the entry block that nothing reads
    but the edges into the exit: the caller's value in a callee-saved
    register, which the function keeps or restores for its return.

    Turning it out costs a store on the way in and a restore on every way
    out, a push and a pop once frame layout is done, however far away the
    return is, also on the paths that return early without needing the
    register.
    """
    if not isinstance(value.owner, Block) or value.owner.ins:
        return False
    return all(
        isinstance(use, BlockEdgeOperand) and not use.owner.dest.outs
        for use in value.uses
    )


def _edge_weight(ctx: RegAllocContext, edge: BlockEdge) -> float:
    """How often `edge` runs, by block frequency and branch probability."""
    weight = _weight(ctx, edge.source)
    if ctx.frequencies is not None:
        slot = edge.source.outs.index(edge)
        weight *= ctx.frequencies.branches.probabilities[edge.source][slot]
    return weight
