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
    RegisterClassOperand,
    operand_constraints,
)
from mir.registers import (
    RegisterUnits,
)

from .context import (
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


def _reads_in_place(ctx: RegAllocContext, value: Value, loop: Loop[Block]) -> bool:
    """Whether `loop` reads `value` where it could use its register as it is.

    For single-instruction recipes a read in a fixed register, a tied
    one that the instruction overwrites,
    and an edge operand feeding a block argument need a copy anyway, which
    recreating the constant in their place costs no more instructions than.
    Those do not make keeping it in a register through the loop worthwhile,
    but for a tied read of a value whose copy is cheaper (`copy_cheaper`)
    where the loop's peak demand leaves its bank a register for it: the
    saving is in bytes, too little to spill another value for. With
    keep_long_recreations, count frequent fixed or tied uses of long
    recipes too.
    """
    cheaper = ctx.copy_cheaper(value) and _has_room(ctx, value, loop)
    long = ctx.keep_long_recreations and ctx.long_recreation(value)
    members = ctx.loop_members[loop]
    for use in value.uses:
        if not isinstance(use, OpOperand) or use.owner.block not in members:
            continue
        if long:
            # Even a fixed argument can take a copy instead of several
            # instructions. Charge a full iteration only for a read on
            # at least half the rounds, not for every cold arm of a switch.
            header = loop.members[0]
            assert isinstance(header, Block)
            if 2 * _weight(ctx, use.owner.block) >= _weight(ctx, header):
                return True
        constraint = operand_constraints(use.owner)[use.number]
        if isinstance(constraint, RegisterClassOperand) and (
            constraint.tied_to is None or cheaper
        ):
            return True
    return False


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
    to restore there."""
    if distance < NO_NEXT_USE:
        distance %= LOOP_EXIT_PENALTY
    if _is_rematerializable(value):
        return _rematerialization_cost(state, value) / max(distance, 1)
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
