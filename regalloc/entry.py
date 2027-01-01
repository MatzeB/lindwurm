"""A block's entry state: where each value living into the block, and each
of its arguments, is when it starts (`_entry_state()`). An ordinary join
takes the location bundle of one incoming edge (`_join_model_edge()`) and
admits arguments from the registers they arrive in; a loop entry, with
predecessors not yet allocated, places its values in a shared priority
order against the loop's demand (`_place_loop_live_in()`), and demotes
arguments to memory where that pays (`_demote_argument()`).

Requires the exit states of the block's allocated predecessors: the walk
visits the blocks in reverse postorder and computes each entry state before
allocating the block (regalloc/operation.py). Requires the flow summaries,
the loop costs and the call reloads; the stack copies it promises are
filled by deferred spill placement (regalloc/deferred_spills.py)."""

from __future__ import annotations

from collections.abc import Iterable, Iterator
from dataclasses import dataclass, field
from itertools import chain, groupby

from analysis.register_pressure import (
    PressureBank,
)
from graph.loops import Loop
from ir.ir import (
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
    value_block,
)
from ir.mutate import (
    remove_block_argument,
)
from mir.arbitrary import is_arbitrary
from mir.mifunction import (
    MIFunction,
    get_value_name,
    has_profiled_probabilities,
    is_abnormal_entry,
)
from mir.mioperation import (
    IS_CALL,
    MI_CLOBBERS,
    ControlFlowShape,
    FixedRegisterResult,
    MIOperationName,
    RegisterClassResult,
)
from mir.registers import (
    Register,
    RegisterClass,
    RegisterUnits,
)

from .context import (
    DISPATCH_SUCCESSORS,
    AllocState,
    RegAllocContext,
    Transfer,
    _available,
    _block_arguments,
    _clobbered,
    _edge_operand_values,
    _is_rematerializable,
    _next_use_distance,
    _operation_clobbers,
    _origin,
    _tracked,
    get_register,
)
from .costs import (
    _edge_weight,
    _has_room,
    _loop_reads,
    _reads_in_place,
    _waits_for_return,
    _weight,
)
from .flow import (
    LOOP_EXIT_PENALTY,
    FlowCursor,
    Hint,
    Summary,
)
from .liveness import (
    ValueSet,
)
from .operation import (
    _allocated_header_preferences,
    _arrivals,
)
from .state import (
    _available_from_class,
    _stack_object,
)

DEBUG = False


def _demote_argument(ctx: RegAllocContext, block: Block, argument: Value) -> None:
    """Decide a block argument lives in memory rather than a register.

    A value in memory needs no block argument at all: the slot is the same one
    on every path into the block, so there is nothing to merge, and a reload
    inside the block is a new value dominated by it.

    What each predecessor has to store is recorded before the IR changes,
    because removing the argument takes the operand naming that value with it.
    Uses of the argument elsewhere turn into reloads as those blocks are
    allocated, which is why the value keeps its identity as a key in
    spill_infos long after it has left the IR.
    """
    if DEBUG:
        print(f"  Demote block argument {argument} to memory")
    _stack_object(ctx, argument)
    loop = ctx.flow.loops.node2loop.get(block) if ctx.flow is not None else None
    if loop is not None and (not loop.depth or loop.members[0] is not block):
        loop = None
    index = argument.number
    for edge in block.ins:
        operand = edge.operands[index]
        operand_value = operand.value
        assert isinstance(operand_value, Value)
        if is_arbitrary(operand_value):
            continue
        ctx.pending_transfers.setdefault(edge, []).append(
            Transfer(operand_value, argument)
        )
        if loop is not None and edge.source in ctx.loop_members[loop]:
            leader = ctx.spill_leader.get(argument, argument)
            ctx.back_edge_order.setdefault(edge, len(ctx.back_edge_order))
            ctx.slot_back_edges.setdefault(leader, []).append(
                (loop, edge, operand_value)
            )
    remove_block_argument(argument)
    ctx.demoted_arguments.append(argument)
    # Incoming transfers define this value in memory. A later boundary may
    # drop a reloaded register copy, but must not store from the removed phi.
    ctx.filled_on_entry.add(argument)


def _join_model_edge(
    ctx: RegAllocContext, block: Block, live_ins: list[Value], next_uses: FlowCursor
) -> BlockEdge:
    """Choose an existing complete location bundle by summed edge frequency.

    Voting independently for each value can create register permutations that
    no predecessor has. Keep registers and stack-copy promises together, and
    ignore dead values and SSA representatives when matching bundles. A tie
    keeps the hottest individual edge, as before.
    """
    voted = _voted_model_edge(ctx, block, live_ins)
    edges = [edge for edge in block.ins if edge.source in ctx.allocated_blocks]
    cheapest = _call_free_join_model(ctx, block, live_ins, edges, voted, next_uses)
    return voted if cheapest is None else cheapest


def _voted_model_edge(
    ctx: RegAllocContext, block: Block, live_ins: list[Value]
) -> BlockEdge:
    """The bundle of the most frequent edges, as _join_model_edge() says."""
    edges = [edge for edge in block.ins if edge.source in ctx.allocated_blocks]
    hottest = max(edges, key=lambda edge: _edge_weight(ctx, edge))
    # With at most two edges the sum cannot change the chosen bundle. Keep
    # loop entries' memory promises unchanged until every edge is known.
    if len(edges) < 3 or len(edges) != len(block.ins) or not live_ins:
        return hottest
    edges.sort(key=lambda edge: _edge_weight(ctx, edge), reverse=True)
    bundles: dict[
        tuple[tuple[Register | None, bool], ...], tuple[float, BlockEdge]
    ] = {}
    for edge in edges:
        incoming = ctx.exit_states[edge.source]
        locations = tuple(
            (incoming.register.get(value), value in incoming.in_memory)
            for value in live_ins
        )
        weight, representative = bundles.get(locations, (0.0, edge))
        bundles[locations] = weight + _edge_weight(ctx, edge), representative
    return max(bundles.values(), key=lambda bundle: bundle[0])[1]


def _reaches_call_or_loop(ctx: RegAllocContext, block: Block) -> bool:
    """Whether a call or a loop is reachable from the start of `block`: in
    it or in a block after it. Tail calls count; unreachable blocks, which
    the loop forest leaves out, do not."""
    assert ctx.flow is not None
    if ctx.reaching_calls is None:
        function = block.parent
        assert isinstance(function, MIFunction)
        node2loop = ctx.flow.loops.node2loop
        reaching = {
            candidate
            for candidate in function.blocks
            if (loop := node2loop.get(candidate)) is not None
            and (
                loop.depth > 0
                or any(
                    operation.name.has_trait(IS_CALL)
                    for operation in candidate.operations
                )
            )
        }
        work = list(reaching)
        while work:
            for predecessor in predecessor_blocks(work.pop()):
                if predecessor not in reaching:
                    reaching.add(predecessor)
                    work.append(predecessor)
        ctx.reaching_calls = reaching
    return block in ctx.reaching_calls


def _call_free_join_model(
    ctx: RegAllocContext,
    block: Block,
    live_ins: list[Value],
    edges: list[BlockEdge],
    voted: BlockEdge,
    next_uses: FlowCursor,
) -> BlockEdge | None:
    """The edge whose location bundle `block`, a join
    outside loops from which neither a call nor a loop is reachable, had
    better take: the one that costs the least reconciliation, None to keep
    the vote's.

    Without a call ahead every live value is read in a register before the
    function returns, or folded as a memory operand. A bundle that keeps a
    value in a register costs a restore or a copy on each edge that brings
    it elsewhere; one that keeps it in memory costs a store on each edge
    that brings it only in a register, and a restore before its next use,
    which may run on fewer paths than the join or fold into the reader
    (gobmk's komaster_trymove and is_ko). Voting by edge frequency counts
    neither: a return join that most paths reach with the caller's values
    in memory made the paths that never left their registers store them,
    and kept the frame setup from moving off those paths
    (doc/regalloc_ideas.md). Without a loop ahead the bundle decides only
    the join's own reconciliation: a loop after it would take the
    registers the bundle leaves it, at a cost this one does not see (zstd's
    ZSTD_btGetAllMatches).

    A bundle may not keep in a register an ordinary value that the vote
    keeps only in memory; the caller's values in callee-saved registers and
    values recreated rather than restored may move either way. An ordinary
    value's restore may fold into its reader, and restoring it on the hot
    edges into the register the cold path left it in pays off only if the
    cold path is taken as often as the static estimate says, which a loop
    guard rarely is (paq8p's ContextMap::mix1, obsequi's pack_safe and
    pack_vuln). The other way, sparing a hot path the store of a value its
    edge brings in a register, stays open (gcc's ggc_alloc).
    """
    if (
        len(edges) < 2
        or len(edges) != len(block.ins)
        or not live_ins
        or _reaches_call_or_loop(ctx, block)
    ):
        return None
    restores = {
        value: min(_weight(ctx, block), next_uses.lookahead(value).use_weight)
        for value in live_ins
    }
    weights = {edge: _edge_weight(ctx, edge) for edge in edges}
    voted_bundle = ctx.exit_states[voted.source]
    others = [
        value
        for value in live_ins
        if not _waits_for_return(value) and not _is_rematerializable(value)
    ]
    candidates = [
        edge
        for edge in edges
        if all(
            value in voted_bundle.register
            or value not in ctx.exit_states[edge.source].register
            for value in others
        )
    ]
    costs = {
        edge: _join_bundle_cost(ctx, edge, live_ins, weights, restores)
        for edge in candidates
    }
    cheapest = min(candidates, key=lambda edge: (costs[edge], -weights[edge]))
    return cheapest if costs[cheapest] < costs[voted] else None


def _join_bundle_cost(
    ctx: RegAllocContext,
    model: BlockEdge,
    live_ins: list[Value],
    weights: dict[BlockEdge, float],
    restores: dict[Value, float],
) -> float:
    """The reconciliation a join costs with `model`'s location bundle, as
    _call_free_join_model() prices it; `restores` holds what restoring or
    recreating a value the bundle keeps in no register costs."""
    bundle = ctx.exit_states[model.source]
    total = 0.0
    for value in live_ins:
        register = bundle.register.get(value)
        in_memory = value in bundle.in_memory
        if register is None:
            total += restores[value]
        for edge, weight in weights.items():
            if edge is model:
                continue
            incoming = ctx.exit_states[edge.source]
            if register is not None and incoming.register.get(value) is not register:
                total += weight
            if (
                in_memory
                and value not in incoming.in_memory
                and value in incoming.register
            ):
                total += weight
    return total


def _entry_state(
    ctx: RegAllocContext, block: Block, next_uses: FlowCursor
) -> AllocState:
    """Where every live value is when `block` starts.

    Live-ins inherit a complete incoming location bundle: the cheapest to
    reconcile at a join outside loops with neither a call nor a loop ahead
    (`_call_free_join_model()`), the most frequent elsewhere.
    Block arguments inherit incoming registers where available, without
    evicting live-ins or filling values that arrive only in memory. Other edges
    reconcile both register and memory requirements using their own actual
    representatives. Joins and loop-header PHIs avoid registers for rare uses
    likely to require another spill or reload. Fixed-register arguments still
    enforce ABI constraints.

    With an unallocated predecessor, rank arguments and live-through values
    together by next use. The pressure budget limits only values needed after
    the loop. A resident value keeps the register it arrives in over body
    preferences unless another loop value claims it; the others follow the
    body's preferences before entry-edge locations.
    Single-predecessor blocks keep inherited locations until pressure or an
    instruction constraint requires a change.
    """
    state = AllocState()
    predecessors = predecessor_blocks(block)
    if is_abnormal_entry(block):
        # Entered with every register clobbered: what lives in is in memory,
        # fixed arguments in their registers (doc/returns_twice.md).
        for value in ctx.liveness[block].live_in:
            if value.owner is not block and _tracked(ctx, value):
                # Stored at the definition, which dominates the block.
                _yield_register(ctx, state, value)
        for argument in _block_arguments(ctx, block):
            argument_type = argument.type
            assert isinstance(argument_type, FixedRegisterResult)
            state.register[argument] = argument_type.register
        return state
    if not predecessors:
        for argument in _block_arguments(ctx, block):
            argument_type = argument.type
            assert isinstance(argument_type, FixedRegisterResult)
            state.register[argument] = argument_type.register
        return state

    allocated = [
        predecessor
        for predecessor in predecessors
        if predecessor in ctx.allocated_blocks
    ]
    assert allocated, (
        f"{get_value_name(block)} is allocated before any of its predecessors"
    )
    live_ins = [value for value in ctx.liveness[block].live_in if _tracked(ctx, value)]
    model_edge = _join_model_edge(ctx, block, live_ins, next_uses)
    model = ctx.exit_states[model_edge.source]
    loop_entry = len(allocated) < len(predecessors)
    if loop_entry:
        # What follows treats the block as its loop's header, which it is
        # while graph/loops.py and _cfg_rpo walk successors in one order: of
        # an irreducible loop, that order picks the header.
        assert ctx.flow is not None
        loop = ctx.flow.loops.node2loop[block]
        assert loop.depth and loop.members[0] is block, (
            f"{get_value_name(block)} is entered before its predecessors "
            "but does not head its loop"
        )
    for value in live_ins:
        assert (
            value in model.register
            or value in model.in_memory
            or _is_rematerializable(value)
        ), (
            f"{value} is live into {get_value_name(block)} but has no "
            f"register, stack slot, or rematerialization recipe at the end of "
            f"{get_value_name(model_edge.source)}"
        )
        if value in model.in_memory:
            state.in_memory.add(value)

        if loop_entry:
            continue

        # Reserved before any argument is placed, so an argument only ever takes
        # a register that is free -- or takes one deliberately, below.
        inherited = model.register.get(value)
        if (
            inherited is not None
            and len(block.ins) > 1
            and _lost_before_use(
                ctx, block, value, inherited, next_uses.lookahead(value)
            )
        ):
            if value not in state.in_memory:
                _yield_register(ctx, state, value)
        elif inherited is not None and _exchanged_on_entry(
            ctx, block, allocated, value
        ):
            state.in_memory.add(value)
        elif inherited is not None:
            state.register[value] = inherited

    # Nearest next use first, so what ends up in memory is what we need last.
    arguments = _block_arguments(ctx, block)
    assigned_units = state.assigned_units() | ctx.unallocatable_units
    entries = [*arguments, *live_ins] if loop_entry else arguments
    budgets = (
        _loop_entry_budgets(ctx, block, entries) if loop_entry else LoopEntryBudget({})
    )
    pending_locations = (
        _loop_entry_locations(ctx, block, entries, next_uses) if loop_entry else {}
    )
    claims: dict[Value, RegisterUnits] = {}
    if loop_entry:
        # Values that arrive in a register are placed before the arguments
        # and anything restored from memory: restoring a loop value into the
        # register of an outer one costs a store and a restore of the outer
        # value around the loop as well as the restore itself, and pays only
        # with enough rounds. Arguments and memory values take what is left.
        # A resident value keeps its register where it can: moving it for a
        # preference of another value costs the move on every entry.
        resident = [
            value
            for value in entries
            if value.owner is not block
            and any(
                value in ctx.exit_states[predecessor].register
                for predecessor in allocated
            )
        ]
        others = [value for value in entries if value not in resident]
        claims = _loop_entry_claims(ctx, block, entries, next_uses, allocated)
        wanted = _loop_entry_claims(
            ctx, block, entries, next_uses, allocated, clobbered_too=True
        )
        homes = {value: _incoming_home(ctx, block, value) for value in resident}
    # The arguments of an ordinary join after the one being placed, for its
    # ties (_argument_register()); None at a loop entry, which does not read
    # them.
    joining: list[Value] | None = None
    if loop_entry:
        # Lazy on purpose: _loop_entry_order() reads the assigned registers
        # again for each pick, so every value sees what the ones placed
        # before it took. Never turn it into a list up front.
        ordered: Iterable[Value] = chain(
            _loop_entry_order(ctx, state, next_uses, resident),
            _loop_entry_order(ctx, state, next_uses, others),
        )
    else:
        joining = sorted(
            entries,
            key=lambda value: (
                _next_use_distance(next_uses, value),
                ctx.value_order[value],
            ),
        )
        ordered = joining
    for position, argument in enumerate(ordered):
        pending_locations.pop(argument, None)
        reserved_units = 0
        for units in pending_locations.values():
            reserved_units |= units
        if loop_entry and argument.owner is block:
            for other, units in wanted.items():
                if other is not argument:
                    reserved_units |= units
        if loop_entry and argument.owner is not block:
            claimed_units = 0
            for other, units in claims.items():
                if other is not argument:
                    claimed_units |= units
            # Taking another resident's home usually only moves the cost.
            # An untouched caller value can instead be saved once, avoiding
            # a shuffle on every round for a recipe kept across a call.
            take_caller = (
                ctx.keep_long_recreations
                and ctx.long_recreation(argument)
                and loop in ctx.loop_rematerialization.get(argument, {})
                and _loop_entry_clobbers(
                    ctx, block, next_uses.lookahead(argument).may_clobber
                )
                and _has_room(ctx, argument, loop)
            )
            reserved_homes = 0
            for other, home in homes.items():
                if other is argument or home is None:
                    continue
                if take_caller and _waits_for_return(other):
                    continue
                reserved_homes |= home.register_units
            _place_loop_live_in(
                ctx,
                block,
                state,
                argument,
                allocated,
                next_uses,
                budgets,
                reserved_units,
                claimed_units,
                reserved_homes,
            )
            homes.pop(argument, None)
            assigned_units = state.assigned_units() | ctx.unallocatable_units
            continue
        carried = ctx.carried.get(argument)
        if (
            carried is not None
            and carried.value in model.in_memory
            and ctx.spill_leader.get(argument)
            is ctx.spill_leader.get(carried.value, carried.value)
        ):
            # The slot it shares already holds its bits: losing the register
            # inside the loop needs no store.
            _stack_object(ctx, argument)
            state.in_memory.add(argument)
            ctx.filled_on_entry.add(argument)
        if carried is None and isinstance(argument.type, RegisterClassResult):
            incoming = _origin(ctx, model_edge.operands[argument.number].value)
            ahead = next_uses.lookahead(argument)
            if (
                incoming in model.in_memory
                and ctx.spill_leader.get(argument, argument)
                is ctx.spill_leader.get(incoming, incoming)
                and all(
                    _clobbered(ahead.affinity_clobbers, register)
                    for register in argument.type.register_class
                )
            ):
                # Preserve the existing stack copy when no register can
                # avoid a later clobber, including across phi transfers.
                # Other edges reconcile both the register and stack copy.
                _stack_object(ctx, argument)
                state.in_memory.add(argument)
                ctx.filled_on_entry.add(argument)
        if (
            carried is None
            and not loop_entry
            and argument not in state.in_memory
            and isinstance(argument.type, RegisterClassResult)
            and _join_keeps_slot(ctx, block, argument)
        ):
            # The edges that bring the argument in its slot outweigh those
            # that store it there, and its bits reach that slot downstream
            # anyway: keeping the copy saves the store where it is due.
            _stack_object(ctx, argument)
            state.in_memory.add(argument)
            ctx.filled_on_entry.add(argument)
        argument_type = argument.type
        if isinstance(argument_type, FixedRegisterResult):
            # Entry and exit arguments are pinned by the calling convention.
            register = argument_type.register
            assert _available(assigned_units, register)
            state.register[argument] = register
            assigned_units |= register.register_units
            continue
        assert isinstance(argument_type, RegisterClassResult)
        banks = [bank for bank in ctx.pressure_banks if bank.domain(argument.type)]
        if (
            loop_entry
            and "entry-unread-to-memory" in ctx.experiments
            and budgets.fits(banks, next_uses, argument)
            and not budgets.header_fits(banks)
            and argument.owner is block
            and not _read_in_block(ctx, block, argument)
        ):
            # The header has no register for it even with every dormant
            # resident out: one of theirs would be taken back as well.
            _demote_argument(ctx, block, argument)
            state.in_memory.add(argument)
            continue
        if loop_entry and not (
            budgets.fits(banks, next_uses, argument)
            and (
                budgets.header_fits(banks)
                or argument.owner is not block
                or _read_in_block(ctx, block, argument)
            )
        ):
            # A dormant resident's register leaves the loop's pressure as it
            # is: trade it where turning that value out costs less.
            exchanged = _exchange_dormant_live_in(
                ctx,
                block,
                state,
                next_uses,
                argument,
                argument_type.register_class,
                assigned_units,
                allocated,
            )
            if exchanged is None:
                _demote_argument(ctx, block, argument)
                state.in_memory.add(argument)
                continue
            state.register[argument] = exchanged
            assigned_units = state.assigned_units() | ctx.unallocatable_units
            continue
        register = _argument_register(
            ctx,
            block,
            argument,
            argument_type,
            assigned_units,
            allocated,
            reserved_units,
            None if joining is None else joining[position + 1 :],
        )
        avoid_units = 0
        if loop_entry:
            avoid_units = _loop_entry_clobbers(
                ctx,
                block,
                next_uses.lookahead(argument).affinity_clobbers
                | _carried_preferences(ctx, block, argument, allocated)[0],
            )
        if loop_entry and (register is None or _clobbered(avoid_units, register)):
            displaced = _displaced_live_in(
                ctx,
                state,
                next_uses,
                argument_type.register_class,
                assigned_units,
                avoid_units,
                _next_use_distance(next_uses, argument),
                _incoming_units(ctx, block, argument),
            )
            if displaced is not None:
                assigned_units &= ~_turn_out(ctx, state, displaced).register_units
                register = _argument_register(
                    ctx,
                    block,
                    argument,
                    argument_type,
                    assigned_units,
                    allocated,
                    reserved_units,
                )
        elif loop_entry and _takes_pending_home(
            ctx,
            block,
            argument,
            register,
            pending_locations,
            allocated,
            next_uses,
            assigned_units,
        ):
            assert register is not None
            owners = [
                _next_use_distance(next_uses, other)
                for other, units in pending_locations.items()
                if _clobbered(units, register)
            ]
            displaced = _displaced_live_in(
                ctx,
                state,
                next_uses,
                argument_type.register_class,
                assigned_units,
                avoid_units | reserved_units,
                max(_next_use_distance(next_uses, argument), *owners),
                _incoming_units(ctx, block, argument),
            )
            if displaced is not None:
                register = _turn_out(ctx, state, displaced)
                assigned_units &= ~register.register_units
        if (
            register is None
            and not loop_entry
            and carried is None
            and _next_use_distance(next_uses, argument) < LOOP_EXIT_PENALTY
            and _stored_on_some_edge(ctx, block, argument, allocated)
        ):
            # No edge brings the argument in a register, but it is read
            # before the loop is left: in memory, an edge stores it into its
            # slot and the read reloads it. A free register costs at most
            # the edge's reload. Where every edge has its value in memory
            # already, the read folds or reloads it as cheaply. Failing a
            # free register, Belady at a join as at a loop entry: a value
            # living through that is read later gives up its register.
            register = _available_from_class(
                assigned_units | reserved_units,
                argument_type.register_class,
                _awaited_units(
                    ctx, block, None if joining is None else joining[position + 1 :]
                ),
            )
            displaced = (
                None
                if register is not None
                else _displaced_live_in(
                    ctx,
                    state,
                    next_uses,
                    argument_type.register_class,
                    assigned_units,
                    reserved_units,
                    _next_use_distance(next_uses, argument),
                    _incoming_units(ctx, block, argument),
                )
            )
            if displaced is not None:
                register = _turn_out(ctx, state, displaced)
                assigned_units &= ~register.register_units
        # An invariant read only by fixed/tied operands gains nothing from
        # a header register that the loop clobbers: it forces restoration on
        # the fast backedges even when only the slow call needs its bits.
        # A carried argument has no recipe, so even a rare ordinary
        # read counts here: dropping the register would require a slot.
        if (
            register is None
            or (
                loop_entry
                and carried is not None
                and _clobbered(avoid_units, register)
                and not _reads_in_place(ctx, argument, carried.loop)
            )
            or (
                len(block.ins) > 1
                and carried is None
                and _lost_before_use(
                    ctx, block, argument, register, next_uses.lookahead(argument)
                )
            )
            or (
                not loop_entry
                and carried is None
                and "join-skips-memory" not in ctx.experiments
                and _memory_cheaper(ctx, block, argument)
            )
        ):
            _demote_argument(ctx, block, argument)
            # Every predecessor stores into the slot on its way here, so the
            # argument arrives in memory.
            state.in_memory.add(argument)
            continue
        state.register[argument] = register
        assigned_units |= register.register_units
        if loop_entry:
            budgets.consume(banks)
            if argument.owner is block and not _read_in_block(ctx, block, argument):
                budgets.consume_header(banks)
    if loop_entry:
        _make_call_room(ctx, block, state, next_uses)
    return state


def _join_keeps_slot(ctx: RegAllocContext, block: Block, argument: Value) -> bool:
    """Whether a join argument should keep the stack copy that some of its
    edges bring: the edges whose value is not in the slot then store it, and
    so do those of the joins it feeds in the same slot, and that is cheaper
    than the store due where its bits flow into a slot downstream
    (_slot_needed_after()).

    An interpreter's dispatch join takes the operand pointer of the last
    round from its slot on most edges and a new one on the edge that computes
    it; the back edge passes it on to the header argument, demoted into the
    same slot. Without the copy the back edge stores it on every round, and
    every case that evicts it stores it again. A store on an edge out of a
    block that only jumps costs that jump too.
    """
    if "join-drops-slot" in ctx.experiments:
        return False
    leader = ctx.spill_leader.get(argument, argument)
    if leader not in ctx.spill_groups:
        return False
    filled = unfilled = 0.0
    for edge in block.ins:
        if edge.source not in ctx.allocated_blocks:
            return False
        incoming = _origin(ctx, edge.operands[argument.number].value)
        if is_arbitrary(incoming):
            continue
        weight = _edge_weight(ctx, edge)
        if (
            incoming in ctx.exit_states[edge.source].in_memory
            and ctx.spill_leader.get(incoming, incoming) is leader
        ):
            filled += weight
        else:
            unfilled += _store_weight(edge, weight)
    if filled == 0.0:
        return False
    need, downstream = _slot_needed_after(ctx, block, argument, leader)
    return unfilled + downstream < need


def _memory_cheaper(ctx: RegAllocContext, block: Block, argument: Value) -> bool:
    """Whether an ordinary join argument costs less in memory than in a
    register: in a register, every edge that brings it only in its slot
    reloads it; in memory, every edge that does not bring it there stores
    it, and every read loads it, as often as the reading block runs. A
    single edge with a register should not decide for a join whose other
    edges have the value spilled and whose read is rare (xz's
    lzma_decode)."""
    leader = ctx.spill_leader.get(argument, argument)
    reloads = stores = 0.0
    # Static counts as well: a value read in several places reloads at each,
    # which frequencies near zero or tied cannot tell from one edge reload.
    reloading = storing = 0
    for edge in block.ins:
        if edge.source not in ctx.allocated_blocks:
            return False
        incoming = _origin(ctx, edge.operands[argument.number].value)
        if is_arbitrary(incoming) or _is_rematerializable(incoming):
            continue
        weight = _edge_weight(ctx, edge)
        exit_state = ctx.exit_states[edge.source]
        in_slot = (
            incoming in exit_state.in_memory
            and ctx.spill_leader.get(incoming, incoming) is leader
        )
        if in_slot:
            if exit_state.register.get(incoming) is None:
                reloads += weight
                reloading += 1
        else:
            # A value in neither register nor slot is loaded either way.
            stores += _store_weight(edge, weight)
            storing += 1
    if reloads <= stores or reloading < storing + len(argument.uses):
        return False
    reads = 0.0
    for use in argument.uses:
        if isinstance(use, OpOperand):
            reads += _weight(ctx, use.owner.block)
        elif isinstance(use, BlockEdgeOperand):
            reads += _edge_weight(ctx, use.owner)
    return reloads > stores + reads


def _store_weight(edge: BlockEdge, weight: float) -> float:
    """What a store on `edge` costs, by frequency. A block with only its
    jump, as critical edge splitting leaves them, goes in layout while
    empty; a store keeps it, and it jumps unless it falls through, in place
    of another block."""
    return 2 * weight if len(edge.source.operations) == 1 else weight


def _slot_needed_after(
    ctx: RegAllocContext, block: Block, argument: Value, leader: Value
) -> tuple[float, float]:
    """How often the bits of `argument` are stored into its slot on the back
    edges of the loops around `block`: the edges that pass it, or a join
    argument it feeds in the same slot, to a header argument demoted into
    that slot. A store on an edge into a loop runs once per entry, no more
    often than those into the join.

    Second, what the joins it feeds on the way cost if they keep the copy
    too, as they must for the back edge to find it in the slot: their edges
    that bring another value store it. A chain of conditional updates, one
    join after the other, pays that at every join for one store saved."""
    demoted: dict[Value, list[BlockEdge]] = {}
    for loop, edge, source in ctx.slot_back_edges.get(leader, ()):
        if block in ctx.loop_members[loop]:
            demoted.setdefault(source, []).append(edge)
    if not demoted:
        return 0.0, 0.0
    need = 0.0
    # In walk order: the downstream costs are summed in it.
    chain: dict[Value, None] = {argument: None}
    feeders: dict[Value, list[Value]] = {}
    work = [argument]
    while work:
        value = work.pop()
        # A previous argument may have skipped an ARBITRARY input. Restore
        # pending edge order even when this slot saw the edges in another order.
        if edges := demoted.get(value):
            edges.sort(key=ctx.back_edge_order.__getitem__)
            for edge in edges:
                need += _edge_weight(ctx, edge)
        for use in value.uses:
            if not isinstance(use, BlockEdgeOperand):
                continue
            target = use.owner.dest.arguments[use.number]
            if ctx.spill_leader.get(target, target) is not leader:
                continue
            feeders.setdefault(target, []).append(value)
            if target not in chain:
                chain[target] = None
                work.append(target)
    if need == 0.0:
        return 0.0, 0.0
    if "join-slot-whole-chain" not in ctx.experiments:
        chain = _reaching_priced_edges(chain, demoted, feeders)
    in_slot = set(ctx.demoted_arguments) | ctx.filled_on_entry
    downstream = 0.0
    for target in chain:
        if target is not argument:
            downstream += _chain_join_cost(ctx, target, chain, in_slot, leader)
    return need, downstream


def _reaching_priced_edges(
    chain: dict[Value, None],
    demoted: dict[Value, list[BlockEdge]],
    feeders: dict[Value, list[Value]],
) -> dict[Value, None]:
    """The members of `chain` whose bits reach an edge in `demoted`: only
    their joins have to keep the copy for that edge to find it in the slot.
    A join behind the loop's exits, such as a return block most paths reach
    without this value, or one on a branch whose value never gets to a
    priced back edge, may drop it."""
    work = [value for value in chain if value in demoted]
    reaching = set(work)
    while work:
        for feeder in feeders.get(work.pop(), ()):
            if feeder not in reaching:
                reaching.add(feeder)
                work.append(feeder)
    return {value: None for value in chain if value in reaching}


def _chain_join_cost(
    ctx: RegAllocContext,
    target: Value,
    chain: dict[Value, None],
    in_slot: ValueSet,
    leader: Value,
) -> float:
    """What the argument `target` of a join downstream stores on its edges
    when it keeps the stack copy too: those that bring neither a value of
    the chain nor one already in the slot."""
    join = target.owner
    assert isinstance(join, Block)
    cost = 0.0
    for edge in join.ins:
        incoming = _origin(ctx, edge.operands[target.number].value)
        if is_arbitrary(incoming) or incoming in chain:
            continue
        if ctx.spill_leader.get(incoming, incoming) is leader and (
            incoming in in_slot
            or (
                edge.source in ctx.allocated_blocks
                and incoming in ctx.exit_states[edge.source].in_memory
            )
        ):
            continue
        cost += _store_weight(edge, _edge_weight(ctx, edge))
    return cost


def _exchanged_on_entry(
    ctx: RegAllocContext, block: Block, allocated: list[Block], value: Value
) -> bool:
    """With the exchange at calls, whether a join outside loops had better
    take the caller's value `value` waiting for the return
    (_waits_for_return()) in memory, since a predecessor brings it there
    only: an exchange at a call gave its register to a value read after
    calls, and restoring it at the join would undo that for the calls after
    it. The other predecessors
    store it on their edges, so only where they run no more often than the
    edges bringing it in memory, which would otherwise restore it; it is
    restored at the returns. Without a call in or after the join, restoring
    it on the edges that bring it in memory costs less, and keeps the store
    off the paths that have no call.
    """
    assert ctx.flow is not None
    if (
        not ctx.call_positions
        or len(allocated) < 2
        or ctx.flow.loops.node2loop[block].depth > 0
        or not _waits_for_return(value)
        or block not in ctx.calls_ahead
    ):
        return False
    in_memory = in_register = 0.0
    for edge in block.ins:
        if edge.source not in ctx.allocated_blocks:
            continue
        incoming = ctx.exit_states[edge.source]
        if value in incoming.register:
            in_register += _edge_weight(ctx, edge)
        elif value in incoming.in_memory:
            in_memory += _edge_weight(ctx, edge)
    return in_memory > 0.0 and in_register <= in_memory


def _lost_before_use(
    ctx: RegAllocContext, block: Block, value: Value, register: Register, ahead: Summary
) -> bool:
    """Whether a loop join's incoming register cannot profitably reach a use.

    An unavoidable local clobber before its first read makes the register
    useless even for hot later reads. Otherwise keep the cold-use policy:
    reject a register only when the next reads run less than a quarter as
    often as the join and it may be clobbered, or arrives mostly in memory.
    Keeping the stack home stores only where the value changes, rather than
    restoring it at a join merely to spill it again before a call.
    """
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop.get(block)
    if (
        loop is None
        or loop.depth == 0
        or not isinstance(value.type, RegisterClassResult)
    ):
        return False
    # A clobber in this block before the first use destroys the incoming
    # register on every path. Restoring it at the join can only feed a spill,
    # regardless of how often a later block is expected to read the value.
    if _clobbered(ahead.local_before_use, register):
        return True
    use_weight = ahead.use_weight
    if (
        "dispatch-nearest-reader" not in ctx.experiments
        and len(block.outs) >= DISPATCH_SUCCESSORS
    ):
        # The nearest reader is one successor of many, and how often it
        # runs says nothing of the others: the rounds that read the value
        # do (_dispatch_reads()).
        share = _dispatch_reads(ctx, block).get(value, 0.0)
        use_weight = max(use_weight, share * _weight(ctx, block))
    if 4 * use_weight >= _weight(ctx, block):
        return False
    if _header_keeps(ctx, block, loop, value, register):
        return False
    return _clobbered(ahead.may_clobber, register) or _arrives_in_memory(
        ctx, block, value
    )


# Blocks _header_keeps() walks from a join to its loop's header at most.
_HEADER_WALK_BLOCKS = 32


def _header_keeps(
    ctx: RegAllocContext,
    block: Block,
    loop: Loop[Block],
    value: Value,
    register: Register,
) -> bool:
    """Whether the header of `loop`, the innermost loop of join `block`,
    already holds live-through `value` in `register` and nothing between the
    join and the back edges to the header takes that register: for a value
    with a home in memory, in a loop that calls, where some edge into the
    join has its stack copy; for a rematerializable value, in any
    loop, where every edge into the join brings it in `register`.

    The header then wants the value in `register` on every round. Turning it
    out at the join for a rare read does not spare a restore: it moves the
    restore from the edges that bring the value here in memory to the back
    edges, which run whenever the join does, or adds one there where every
    edge brings it in `register`. Stanford Queens' `Try` reloaded two
    invariants on every round for a recursive call that few rounds make,
    which had stored them; libjpeg-turbo's `consume_data` reloaded two on
    every round of a scan whose every edge into the latch held them.

    A rematerializable value turned out there is recreated in the header's
    register by the back edges on every round. Puzzle's `Trial` under PGO
    recreated three symbol addresses on each round of an inner loop that
    never reads them, for the outer loop's rare reads.
    """
    header = loop.members[0]
    assert isinstance(header, Block)
    boundary = ctx.entry_states.get(header)
    if boundary is None or boundary.register.get(value) is not register:
        return False
    recipe = _is_rematerializable(value)
    if not recipe and loop not in ctx.calling_loops:
        return False
    if recipe and any(
        incoming.register.get(value) is not register
        for incoming in (ctx.exit_states.get(edge.source) for edge in block.ins)
        if incoming is not None
    ):
        # An edge that lost the register would recreate the value on its
        # way back to the header on every round that takes it.
        return False
    if not recipe and not any(
        value in incoming.in_memory
        for incoming in (ctx.exit_states.get(edge.source) for edge in block.ins)
        if incoming is not None
    ):
        # No stack copy to fall back on: the join rule decides.
        return False
    members = ctx.loop_members[loop]
    seen = {block}
    work = [block]
    while work:
        current = work.pop()
        for operation in current.operations:
            if _clobbered(_operation_clobbers(operation), register):
                return False
        for successor in successor_blocks(current):
            if successor is header or successor in seen or successor not in members:
                # Paths that leave the loop take the value along as it is.
                continue
            if len(seen) == _HEADER_WALK_BLOCKS:
                return False
            seen.add(successor)
            work.append(successor)
    return True


def _arrives_in_memory(ctx: RegAllocContext, block: Block, value: Value) -> bool:
    """Whether most of what flows into argument `value` of `block`, weighed by
    how often each allocated predecessor runs, comes from memory: a join that
    the paths through a loop reach mostly with the value of a demoted loop
    argument, unchanged."""
    if value.owner is not block:
        return False
    in_memory = in_register = 0.0
    for edge in block.ins:
        exit_state = ctx.exit_states.get(edge.source)
        if exit_state is None:
            continue
        incoming = edge.operands[value.number].value
        weight = _weight(ctx, edge.source)
        if incoming in exit_state.register:
            in_register += weight
        elif incoming in exit_state.in_memory:
            in_memory += weight
    return in_memory > in_register


def _loop_entry_clobbers(
    ctx: RegAllocContext, block: Block, clobbers: RegisterUnits
) -> RegisterUnits:
    """Prefer survival across hazards in the loop, not after its exits."""
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop[block]
    return clobbers & ctx.loop_clobbers[loop]


def _loop_entry_priority(
    ctx: RegAllocContext,
    next_uses: FlowCursor,
    assigned: RegisterUnits,
    value: Value,
) -> tuple[int, bool, int]:
    ahead = next_uses.lookahead(value)
    preferred = any(
        _available(assigned, hint.register)
        and not _clobbered(
            _loop_entry_clobbers(ctx, next_uses.block.block, ahead.may_clobber),
            hint.register,
        )
        for hint in ahead.hints
    )
    # Among equally urgent values, satisfy available use preferences before
    # letting an unpreferred choice consume one of those registers.
    return _next_use_distance(next_uses, value), not preferred, ctx.value_order[value]


def _takes_pending_home(
    ctx: RegAllocContext,
    block: Block,
    argument: Value,
    register: Register | None,
    pending_locations: dict[Value, RegisterUnits],
    allocated: list[Block],
    next_uses: FlowCursor,
    assigned_units: RegisterUnits,
) -> bool:
    """Whether loop entry `block` gives `argument`, for want of another, a
    register another loop value still to be placed arrives in, while the
    loop calls, and more of the values that live across its clobbers remain
    than free registers survive them, but no more than survive them at all.

    That value then has to move as well, and whatever it takes in turn, a
    chain of copies on every entry into the loop. With registers short,
    some value goes out of its register for the loop anyway; taking it out
    now leaves the arriving one where it is. A register `argument` arrives
    in itself or wants for a use of its own is no such case.
    """
    if register is None or _clobbered(_incoming_units(ctx, block, argument), register):
        return False
    argument_type = argument.type
    assert isinstance(argument_type, RegisterClassResult)
    hints = (
        *next_uses.lookahead(argument).hints,
        *_carried_preferences(ctx, block, argument, allocated)[1],
    )
    if any(hint.register is register for hint in hints):
        return False
    pending = [
        other
        for other in pending_locations
        if other is not argument
        and isinstance(other.type, RegisterClassResult)
        and any(
            member in argument_type.register_class
            for member in other.type.register_class
        )
        # Only values living across a clobber of the loop compete for the
        # registers that survive it.
        and _loop_entry_clobbers(
            ctx, block, next_uses.lookahead(other).affinity_clobbers
        )
    ]
    if not any(_clobbered(pending_locations[other], register) for other in pending):
        return False
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop[block]
    if loop not in ctx.calling_loops:
        # Without a call, the values the loop has no room for can go to
        # memory instead; nothing says a resident has to.
        return False
    clobbers = ctx.loop_clobbers[loop]
    surviving = sum(
        1
        for candidate in argument_type.register_class
        if _available(assigned_units, candidate) and not _clobbered(clobbers, candidate)
    )
    # Where more values cross the loop's clobbers than registers survive
    # them at all, the next-use order decides which go to memory, and an
    # early displacement only hands one of them a register another wanted:
    # Lua's dispatch loop then reloaded a value on its hot paths.
    room = sum(
        1
        for candidate in argument_type.register_class
        if not _clobbered(clobbers | ctx.unallocatable_units, candidate)
    )
    return surviving < len(pending) + 1 <= room


def _loop_entry_locations(
    ctx: RegAllocContext, block: Block, entries: list[Value], next_uses: FlowCursor
) -> dict[Value, RegisterUnits]:
    """Soft reservations for incoming locations of pending loop-used values."""
    locations: dict[Value, RegisterUnits] = {}
    for value in entries:
        # Dormant values may use spare registers, but should not redirect the
        # loop's working values just to preserve an incoming callee-save value.
        if _next_use_distance(next_uses, value) >= LOOP_EXIT_PENALTY:
            continue
        locations[value] = _incoming_units(ctx, block, value)
    return locations


def _loop_entry_order(
    ctx: RegAllocContext,
    state: AllocState,
    next_uses: FlowCursor,
    values: list[Value],
) -> Iterator[Value]:
    """Reevaluate register preferences as each equally urgent value is placed."""
    values.sort(key=lambda value: _next_use_distance(next_uses, value))
    for _, group in groupby(
        values, key=lambda value: _next_use_distance(next_uses, value)
    ):
        pending = list(group)
        while pending:
            assigned = state.assigned_units() | ctx.unallocatable_units
            index = min(
                range(len(pending)),
                key=lambda i: _loop_entry_priority(
                    ctx, next_uses, assigned, pending[i]
                ),
            )
            yield pending.pop(index)


@dataclass(slots=True)
class LoopEntryBudget:
    remaining: dict[str, int]
    # The registers the header block leaves for the arguments it does not
    # read, at the point where its temporaries and the entering values it
    # reads need the most. Empty under entry-admits-unread and for a header
    # that clobbers registers.
    header: dict[str, int] = field(default_factory=dict)

    def header_fits(self, banks: list[PressureBank]) -> bool:
        return all(self.header.get(bank.name, 1) > 0 for bank in banks)

    def fits(
        self, banks: list[PressureBank], next_uses: FlowCursor, value: Value
    ) -> bool:
        return _next_use_distance(next_uses, value) < LOOP_EXIT_PENALTY or all(
            self.remaining[bank.name] > 0 for bank in banks
        )

    def consume(self, banks: list[PressureBank]) -> None:
        for bank in banks:
            self.remaining[bank.name] -= 1

    def consume_header(self, banks: list[PressureBank]) -> None:
        for bank in banks:
            if bank.name in self.header:
                self.header[bank.name] -= 1


def _entering(ctx: RegAllocContext, value: Value) -> Value:
    """The value that `value` holds the bits of where it is a header
    argument standing in for one through a loop, itself otherwise. The
    operations of the loop name that value until its blocks are allocated.
    """
    while (carried := ctx.carried.get(value)) is not None:
        value = carried.value
    return value


def _read_in_block(ctx: RegAllocContext, block: Block, value: Value) -> bool:
    """Whether an operation of `block` reads `value`, or the value it
    stands in for (_entering())."""
    while True:
        for use in value.uses:
            if isinstance(use, OpOperand) and use.owner.block is block:
                return True
        carried = ctx.carried.get(value)
        if carried is None:
            return False
        value = carried.value


def _loop_entry_budgets(
    ctx: RegAllocContext, block: Block, entries: list[Value]
) -> LoopEntryBudget:
    """Reserve loop demand before admitting values only needed after the loop."""
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop[block]
    peak = ctx.loop_pressure.get(loop, {})
    budgets = LoopEntryBudget({})
    for bank in ctx.pressure_banks:
        incoming = sum(
            1
            for value in entries
            if bank.domain(value.type)
            and (
                value.owner is block or value_block(value) not in ctx.loop_members[loop]
            )
        )
        internal = max(0, peak.get(bank.name, 0) - incoming)
        budgets.remaining[bank.name] = max(0, len(bank.registers) - internal)
        if "entry-admits-unread" not in ctx.experiments:
            demand = _header_demand(ctx, block, bank)
            if demand is not None:
                budgets.header[bank.name] = len(bank.registers) - demand
    return budgets


def _header_demand(
    ctx: RegAllocContext, block: Block, bank: PressureBank
) -> int | None:
    """The most registers of `bank` that `block` needs at once for the
    values it defines and the arguments it reads, or None if the block
    clobbers registers.

    An argument counts from the block's start to its last read there, or
    to the end if it lives on. A value the block defines counts while it
    is live. Neither counts with a recipe: such a value yields its
    register at no cost and is recreated where it is read, as the
    constants hoisted in front of an inner loop are. Values that live
    through the block do not count either, read there or not: one that
    yields is restored for its read, or read in its slot, which costs
    less than keeping an argument out that changes on every round. Across
    a call the question is which registers survive, not how many are
    left, and other rules answer it.
    """
    # An argument standing in for a value and that value are one.
    counted = {
        _entering(ctx, argument)
        for argument in _block_arguments(ctx, block)
        if bank.domain(argument.type)
        and _read_in_block(ctx, block, argument)
        and not _is_rematerializable(_origin(ctx, _entering(ctx, argument)))
    }
    live = set()
    for value in ctx.liveness[block].live_out:
        entering = _entering(ctx, value)
        if entering in counted:
            live.add(entering)
        elif _is_temporary(block, bank, value):
            live.add(value)
    for edge in block.outs:
        for operand in edge.operands:
            value = operand.value
            entering = _entering(ctx, value)
            if entering in counted:
                live.add(entering)
            elif _is_temporary(block, bank, value):
                live.add(value)
    peak = len(live)
    for operation in reversed(block.operations):
        if operation.name.has_trait(MI_CLOBBERS):
            return None
        peak = max(peak, len(live))
        live.difference_update(operation.results)
        for operand in operation.operands:
            value = operand.value
            entering = _entering(ctx, value)
            if entering in counted:
                live.add(entering)
            elif _is_temporary(block, bank, value):
                live.add(value)
    return max(peak, len(live))


def _is_temporary(block: Block, bank: PressureBank, value: Value) -> bool:
    return (
        isinstance(value.owner, Operation)
        and value.owner.block is block
        and bool(bank.domain(value.type))
        and not _is_rematerializable(value)
    )


def _loop_entry_claims(
    ctx: RegAllocContext,
    block: Block,
    entries: list[Value],
    next_uses: FlowCursor,
    allocated: list[Block],
    clobbered_too: bool = False,
) -> dict[Value, RegisterUnits]:
    """The registers each loop-used value wants on most rounds: those of its
    fixed-register uses, and for an argument those its back edges carry the
    next value in. A resident live-in leaves such a register to that value:
    a copy there would recur every round, where its own costs once at entry.

    A register the loop clobbers serves a value's use in it on the first
    round only, so it is no claim against a resident value: that value is
    placed there again on every round whatever register it enters in. It
    still counts with `clobbered_too`, for an argument choosing among
    registers it has no preference of its own for: one that is wanted
    afresh every round is best left free, or the value wanting it copies
    there every round."""
    assert ctx.flow is not None
    claims: dict[Value, RegisterUnits] = {}
    threshold = 0.5 * _weight(ctx, block)
    clobbered = (
        0 if clobbered_too else ctx.loop_clobbers[ctx.flow.loops.node2loop[block]]
    )
    for value in entries:
        if _next_use_distance(next_uses, value) >= LOOP_EXIT_PENALTY:
            continue
        hints = next_uses.lookahead(value).hints
        if clobbered_too:
            # Only what the next value's definition wants: a use of the
            # entering value itself in a clobbered register is served from
            # wherever the value survives the clobber, every round alike.
            hints = ()
        if value.owner is block:
            hints = (*hints, *_carried_preferences(ctx, block, value, allocated)[1])
        units = 0
        for hint in hints:
            if hint.weight >= threshold and not _clobbered(clobbered, hint.register):
                units |= hint.register.register_units
        if units:
            claims[value] = units
    return claims


def _incoming_units(ctx: RegAllocContext, block: Block, value: Value) -> RegisterUnits:
    """The registers `value` arrives in on the allocated edges into `block`
    (_arrivals())."""
    units = 0
    for register in _arrivals(ctx, block, value):
        units |= register.register_units
    return units


def _incoming_home(ctx: RegAllocContext, block: Block, value: Value) -> Register | None:
    """The register `value` arrives in on the most frequent allocated edges
    (_arrivals()), the first of those on a tie."""
    arrivals = _arrivals(ctx, block, value)
    return max(arrivals, key=arrivals.__getitem__, default=None)


def _dispatch_reads(ctx: RegAllocContext, block: Block) -> dict[Value, float]:
    """For each value, the share of `block`'s outgoing edges, by frequency, from
    which a path reads it before coming back to `block`. A successor counts
    by how often its round reads the value, the frequencies of the reading
    blocks relative to the successor's and at most one: a read on a path
    that hardly ever runs, such as the comparison of a promoted indirect
    call in a deallocation, weighs what that path does.
    `dispatch-counts-any-read` counts the successor whole for any read."""
    known = ctx.dispatch_reads.get(block)
    if known is not None:
        return known
    total = sum(_edge_weight(ctx, edge) for edge in block.outs)
    by_frequency = "dispatch-counts-any-read" not in ctx.experiments
    shares: dict[Value, float] = {}
    for edge in block.outs:
        read: dict[Value, float] = {}
        entry = _weight(ctx, edge.dest)
        seen = {block}
        pending = [edge.dest]
        while pending:
            current = pending.pop()
            if current in seen:
                continue
            seen.add(current)
            values = {
                _origin(ctx, operand.value)
                for operation in current.operations
                for operand in operation.operands
            }
            for out in current.outs:
                values.update(_origin(ctx, operand.value) for operand in out.operands)
                pending.append(out.dest)
            reads = 1.0
            if by_frequency and entry > 0:
                reads = min(_weight(ctx, current) / entry, 1.0)
            for value in values:
                read[value] = min(read.get(value, 0.0) + reads, 1.0)
        share = _edge_weight(ctx, edge) / total if total else 0.0
        for value, reads in read.items():
            shares[value] = shares.get(value, 0.0) + share * reads
    ctx.dispatch_reads[block] = shares
    return shares


def _rarely_read_after_dispatch(
    ctx: RegAllocContext, block: Block, state: AllocState, value: Value
) -> bool:
    """Whether loop entry `block`, a dispatch to many successors, does better
    without `value` in a register: it costs nothing to leave there, having
    a stack copy or a recipe, `block` does not read it, and fewer than a
    quarter of the successors do before the dispatch runs again.

    The nearest next use is that of the handler that reads the value
    soonest, however few of them do. Restoring such a value in front of the
    dispatch costs every round what only those handlers need.
    """
    if len(block.outs) < DISPATCH_SUCCESSORS:
        return False
    if value not in state.in_memory and not _is_rematerializable(value):
        return False
    if any(
        _origin(ctx, operand.value) is value
        for operation in block.operations
        for operand in operation.operands
    ):
        return False
    if "dispatch-keeps-recipes" not in ctx.experiments and _is_rematerializable(value):
        # Made again where it is read, it costs one instruction there, in
        # the rounds that read it; held here, it costs the register every
        # round and its recipe again behind every handler that lost it.
        return True
    return 4 * _dispatch_reads(ctx, block).get(value, 0.0) < 1.0


def _defer_guarded_recipe(
    ctx: RegAllocContext, block: Block, value: Value, next_uses: FlowCursor
) -> bool:
    """Keep recipes out of a profiled loop header that rarely reaches a read.

    A register at the header obliges every incoming edge to supply it. If
    the other arm skips all the reads, restoring at those reads can cost
    less than recreating it on a hot backedge that lost the register.
    Require an exclusive cold successor that dominates every read so a
    short next-use distance on one arm does not stand for both.
    """
    if (
        len(block.outs) != 2
        or not has_profiled_probabilities(block)
        or not _is_rematerializable(value)
    ):
        return False
    weight = _weight(ctx, block)
    if 4 * next_uses.lookahead(value).use_weight >= weight:
        return False
    left, right = block.outs
    left_weight = _edge_weight(ctx, left)
    right_weight = _edge_weight(ctx, right)
    cold = left.dest if left_weight <= right_weight else right.dest
    if len(cold.ins) != 1 or 8 * min(left_weight, right_weight) > weight:
        return False
    assert ctx.dominators is not None
    for use in value.uses:
        if isinstance(use, OpOperand):
            reader = use.owner.block
        else:
            assert isinstance(use, BlockEdgeOperand)
            reader = use.owner.source
        if not ctx.dominators.dominates(cold, reader):
            return False
    return True


def _place_loop_live_in(
    ctx: RegAllocContext,
    block: Block,
    state: AllocState,
    value: Value,
    allocated: list[Block],
    next_uses: FlowCursor,
    budgets: LoopEntryBudget,
    reserved_units: RegisterUnits,
    claimed_units: RegisterUnits = 0,
    reserved_homes: RegisterUnits = 0,
) -> None:
    """Place one live-through value in the shared loop-entry priority order.

    A value keeps the register it arrives in when that one is free, survives
    the loop's clobbers and no other loop value claims it; otherwise it
    chooses like an argument among the unclaimed registers, leaving those
    other resident values arrive in (`reserved_homes`) alone. For a long
    recipe the caller may have left a return-only home unreserved. With
    no register left, a resident value goes to memory rather than displacing
    another, except in a loop of this block alone (and jump-only blocks), where a
    value read in the loop turns out one needed only after it
    (`_displaced_live_in()`).
    """
    if (
        "dispatch-keeps-rare-reads" not in ctx.experiments
        and _rarely_read_after_dispatch(ctx, block, state, value)
    ):
        return
    if "defer-guarded-recipes" in ctx.experiments and _defer_guarded_recipe(
        ctx, block, value, next_uses
    ):
        return
    # Spare registers can carry an existing value through a loop, but filling
    # them for a value only needed afterwards creates entry/backedge work.
    if _next_use_distance(next_uses, value) >= LOOP_EXIT_PENALTY and not any(
        value in ctx.exit_states[predecessor].register for predecessor in allocated
    ):
        return
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop[block]
    assigned = state.assigned_units() | ctx.unallocatable_units
    if (
        _is_rematerializable(value)
        and _loop_reads(ctx, loop, value)
        and value_block(value) not in ctx.loop_members[loop]
        and loop not in ctx.loop_rematerialization.get(value, {})
    ):
        # Fixed, tied, and phi uses need a copy anyway. Recreating a cheap
        # constant there costs no more, without reserving a loop register.
        return
    # A dormant value that arrives in a register keeps one if any is free, no
    # matter the loop's peak demand: that peak may be on a cold path, and
    # turning the value out here stores it on every entry and restores it on
    # every exit. Where pressure does arise, instruction-level eviction
    # prefers dormant values and places their store where it is cheapest.
    banks = [bank for bank in ctx.pressure_banks if bank.domain(value.type)]
    constraint = value.type
    register_class = (
        constraint.register_class
        if isinstance(constraint, RegisterClassResult)
        else ctx.copy_register_class(value)
    )
    if register_class is None:
        assert isinstance(constraint, FixedRegisterResult)
        candidates = (
            [constraint.register] if _available(assigned, constraint.register) else []
        )
    else:
        candidates = [
            register for register in register_class if _available(assigned, register)
        ]
    ahead = next_uses.lookahead(value)
    votes = {hint.register: hint.weight for hint in ahead.hints}
    incoming = _arrivals(ctx, block, value)
    avoid_units = _loop_entry_clobbers(ctx, block, ahead.may_clobber)
    home = max(incoming, key=lambda register: incoming[register], default=None)
    if (
        home is not None
        and home in candidates
        and not _clobbered(avoid_units, home)
        and not _clobbered(claimed_units, home)
    ):
        register = home
    else:
        unclaimed = [
            register
            for register in candidates
            if not _clobbered(claimed_units | reserved_homes, register)
        ]
        if not unclaimed and not reserved_homes:
            unclaimed = candidates
        register = (
            _loop_entry_register(
                unclaimed, avoid_units, votes, incoming, reserved_units
            )
            if unclaimed
            else None
        )
        if (
            register is not None
            and _clobbered(avoid_units, register)
            and "entry-takes-clobbered" not in ctx.experiments
            and (
                value in state.in_memory
                or (register is not home and _is_rematerializable(value))
            )
        ):
            # The loop clobbers the register before the next read on the
            # rounds that run the clobber, and each of them restores the
            # value there or rebuilds it, on the way back to the header too.
            # A value with a filled slot reads it instead, a recipe is
            # rebuilt where it is read; one keeps such a register only when
            # it arrives in it.
            register = None
    # A simple inner loop can restore a hot invariant once at entry by
    # turning out a value needed only after it. Keep complex control flow's
    # conservative residency policy, where local next use cannot price all
    # paths and an admitted value may immediately lose its new register.
    if (
        register is None
        and register_class is not None
        and _next_use_distance(next_uses, value) < LOOP_EXIT_PENALTY
        and all(
            member is block
            or (
                isinstance(member, Block)
                and len(member.operations) == 1
                and isinstance(name := member.terminator().name, MIOperationName)
                and name.control_flow is ControlFlowShape.JUMP
            )
            for member in loop.members
        )
    ):
        displaced = _displaced_live_in(
            ctx,
            state,
            next_uses,
            register_class,
            assigned,
            avoid_units | reserved_units | claimed_units,
            _next_use_distance(next_uses, value),
        )
        if (
            displaced is not None
            and _next_use_distance(next_uses, displaced[0]) >= LOOP_EXIT_PENALTY
        ):
            register = _turn_out(ctx, state, displaced)
    if register is None:
        if value not in state.in_memory:
            _yield_register(ctx, state, value)
        return
    state.register[value] = register
    budgets.consume(banks)


def _loop_entry_register(
    candidates: list[Register],
    avoid_units: RegisterUnits,
    uses: dict[Register, float],
    incoming: dict[Register, float],
    reserved_units: RegisterUnits = 0,
) -> Register | None:
    """Prefer survival, body uses, and entry locations before avoiding shuffles."""
    if not candidates:
        return None
    surviving = [
        register for register in candidates if not _clobbered(avoid_units, register)
    ]
    candidates = surviving or candidates
    preferred = [register for register in candidates if uses.get(register, 0.0) > 0]
    if preferred:
        best_weight = max(uses[register] for register in preferred)
        candidates = [r for r in preferred if uses[r] == best_weight]
    else:
        # Without a preference of its own, the value leaves the registers
        # other loop values want every round, even the one it arrives in:
        # that copy runs once at the entry, theirs would run every round.
        unwanted = [r for r in candidates if not _clobbered(reserved_units, r)]
        candidates = unwanted or candidates
    return max(
        candidates,
        key=lambda register: (
            incoming.get(register, 0.0),
            not _clobbered(reserved_units, register),
        ),
    )


def _displaced_live_in(
    ctx: RegAllocContext,
    state: AllocState,
    next_uses: FlowCursor,
    register_class: RegisterClass,
    assigned_units: RegisterUnits,
    avoid_units: RegisterUnits,
    distance: int,
    preferred_units: RegisterUnits = 0,
) -> tuple[Value, Register] | None:
    """A live-in worth turning out for something needed `distance` from here.

    Belady at the boundary: the value used furthest away yields, and only when
    it is used further away than the one asking for its register. Among
    values not needed before the loop is left, one in a register the asker
    arrives in (`preferred_units`) yields first: that saves the asker a copy
    at the entry, and any such victim costs the same store and reload.
    Registers are walked in class order so which value is picked does not
    depend on the iteration order of a set of values.
    """
    occupants = {register: value for value, register in state.register.items()}
    victim: tuple[Value, Register] | None = None
    best: tuple[bool, int, int] | None = None
    for register in register_class:
        if _clobbered(avoid_units, register):
            continue
        value = occupants.get(register)
        if value is None or value_block(value) is next_uses.block.block:
            continue
        if not _available(assigned_units & ~register.register_units, register):
            # An aliasing register still holds something else.
            continue
        value_distance = _next_use_distance(next_uses, value)
        key = (
            value_distance >= LOOP_EXIT_PENALTY
            and _clobbered(preferred_units, register),
            value_distance,
            ctx.value_order[value],
        )
        if value_distance <= distance:
            continue
        if best is None or key > best:
            best = key
            victim = (value, register)
    return victim


def _memory_writes(
    ctx: RegAllocContext,
    block: Block,
    argument: Value,
    value: Value,
    weight: float,
    allocated: list[Block],
    depth: int = 4,
) -> float:
    """How often `value`, passed to `argument` on an edge of `weight`, has to
    be stored into the argument's slot were the argument kept in memory.

    Passing the argument itself stores nothing, nor does a value arriving in
    the slot it shares. A join of the loop not allocated yet stores only on
    those of its own edges that bring something new: a loop updating a value
    on a rare path passes it through unchanged on the others.
    """
    if value is argument:
        return 0.0
    carried = ctx.carried.get(argument)
    if carried is not None and value is carried.value:
        return 0.0
    owner = value.owner
    if (
        isinstance(owner, Block)
        and owner is not block
        and owner not in ctx.allocated_blocks
        and depth > 0
    ):
        writes = 0.0
        for edge in owner.ins:
            writes += _memory_writes(
                ctx,
                block,
                argument,
                edge.operands[value.number].value,
                _edge_weight(ctx, edge),
                allocated,
                depth - 1,
            )
        return min(weight, writes)
    return weight


def _argument_memory_cost(
    ctx: RegAllocContext,
    block: Block,
    argument: Value,
    next_uses: FlowCursor,
    allocated: list[Block],
) -> float:
    """Stores into a loop header argument's slot and reloads at its next uses,
    in the weighted units of _spill_restore_cost(), were it kept in memory."""
    writes = 0.0
    for edge in block.ins:
        operand_value = edge.operands[argument.number].value
        if is_arbitrary(operand_value):
            continue
        if edge.source in allocated:
            exit_state = ctx.exit_states[edge.source]
            if (
                operand_value in exit_state.in_memory
                and operand_value not in exit_state.register
                and ctx.spill_leader.get(operand_value, operand_value)
                is ctx.spill_leader.get(argument, argument)
            ):
                continue
        writes += _memory_writes(
            ctx, block, argument, operand_value, _edge_weight(ctx, edge), allocated
        )
    return 2.0 * (writes + next_uses.lookahead(argument).use_weight)


def _dormant_eviction_cost(
    ctx: RegAllocContext,
    block: Block,
    state: AllocState,
    next_uses: FlowCursor,
    value: Value,
) -> float:
    """What turning a dormant live-in out of its register at a loop entry
    costs: its store, unless it has a stack copy, and its restores after the
    loop, or recreation for a constant -- the measure of _spill_restore_cost().
    For a callee-saved entry value that is one store at the entry and one
    restore at the return: a push and a pop."""
    ahead = next_uses.lookahead(value)
    if _is_rematerializable(value):
        return ahead.use_weight
    store = (
        0.0
        if value in state.in_memory
        else min(_weight(ctx, value_block(value)), _weight(ctx, block))
    )
    return 2.0 * (store + ahead.use_weight)


def _exchange_dormant_live_in(
    ctx: RegAllocContext,
    block: Block,
    state: AllocState,
    next_uses: FlowCursor,
    argument: Value,
    register_class: RegisterClass,
    assigned_units: RegisterUnits,
    allocated: list[Block],
) -> Register | None:
    """Give a loop header argument the register of a dormant live-in where
    that costs less than keeping the argument in memory.

    The loop entry budget leaves no room for another value only needed after
    the loop, but a live-in not read before the loop is left holds such a
    register already: exchanging the two does not add to the loop's
    pressure. The cheapest such live-in yields when the argument in memory
    would cost more -- a store on every round that brings it a new value
    against one store and one restore outside the loop for the caller's
    callee-saved values. Returns the register taken, or None.
    """
    assert ctx.flow is not None
    cost = _argument_memory_cost(ctx, block, argument, next_uses, allocated)
    # Living through all of the loop, the argument would lose any register
    # the loop overwrites.
    avoid_units = ctx.loop_clobbers[ctx.flow.loops.node2loop[block]]
    occupants = {register: value for value, register in state.register.items()}
    best: tuple[float, int] | None = None
    victim: tuple[Value, Register] | None = None
    for register in register_class:
        if _clobbered(avoid_units, register):
            continue
        value = occupants.get(register)
        if (
            value is None
            or value.owner is block
            or value_block(value) is block
            or _next_use_distance(next_uses, value) < LOOP_EXIT_PENALTY
        ):
            continue
        if not _available(assigned_units & ~register.register_units, register):
            # An aliasing register still holds something else.
            continue
        key = (
            _dormant_eviction_cost(ctx, block, state, next_uses, value),
            ctx.value_order[value],
        )
        if key[0] < cost and (best is None or key < best):
            best = key
            victim = (value, register)
    if victim is None:
        return None
    return _turn_out(ctx, state, victim)


def _make_call_room(
    ctx: RegAllocContext, block: Block, state: AllocState, next_uses: FlowCursor
) -> None:
    """Turn out values living through the loop that `block` heads unread
    where more values cross one of its calls than registers survive them.

    The demand of each call is what _prepare_call_demand() recorded: the
    values defined in the loop that cross it, and the live-ins the loop
    reads that arrive in a register. The supply is the registers the
    loop's calls leave alone, less those its unread live-ins hold. Each
    such live-in taken out serves the calls still short of a register,
    each of which would otherwise store and reload a crossing value: it
    goes if that is dearer than turning it out (_dormant_eviction_cost()),
    a constant first, then the cheapest, never one read where it runs more
    often than the header. With `call_room_recipes`, a recipe the loop
    reads is a candidate too, at one rebuild in each block reading it
    (_recipe_rebuild_cost()): a constant one instruction rebuilds leaves a
    register that survives calls before a value that would be stored and
    reloaded around them. Ties stay.
    """
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop[block]
    demand = ctx.loop_call_demand.get(loop)
    if not demand:
        return
    members = ctx.loop_members[loop]
    header_weight = _weight(ctx, block)
    avoid_units = ctx.loop_clobbers[loop] | ctx.unallocatable_units
    for bank in ctx.pressure_banks:
        calls = demand.get(bank.name)
        if calls is None or not (
            calls.runs or any(internal for _, internal in calls.calls)
        ):
            continue
        # A bank register of which the calls leave a part, such as the low
        # half that AArch64 keeps of V8 to V15, holds a value that fits in
        # that part across them: its occupant is the value whose own
        # register overlaps it and survives whole.
        surviving = [
            register
            for register in bank.registers
            if register.register_units & ~avoid_units
        ]
        occupants: dict[Register, Value] = {}
        for value, assigned in state.register.items():
            if _clobbered(avoid_units, assigned):
                continue
            for register in surviving:
                if assigned.register_units & register.register_units:
                    occupants[register] = value
        unread: list[tuple[bool, float, int, Value, Register]] = []
        for register in surviving:
            value = occupants.get(register)
            if value is None or value.owner is block or value_block(value) in members:
                continue
            if not _loop_reads(ctx, loop, value):
                if next_uses.lookahead(value).use_weight > header_weight:
                    continue
                cost = _dormant_eviction_cost(ctx, block, state, next_uses, value)
            elif ctx.call_room_recipes and _is_rematerializable(value):
                # A recipe the loop reads is rebuilt in each block reading it.
                cost = _recipe_rebuild_cost(ctx, loop, value)
            else:
                continue
            unread.append(
                (
                    not _is_rematerializable(value),
                    cost,
                    ctx.value_order[value],
                    value,
                    register,
                )
            )
        if not unread:
            continue
        # The registers the calls leave, less those of the candidates,
        # serve the values crossing a call and the recipes the loop keeps
        # in such a register for its reads. A live-in arriving in memory is
        # read from its slot after the call and needs none.
        unread_values = {entry[3] for entry in unread}
        recipes = sum(
            1
            for register in surviving
            if (value := occupants.get(register)) is not None
            and value not in unread_values
            and _is_rematerializable(value)
        )
        supply = len(surviving) - len(unread) - recipes
        # The entering values in registers that cross each call, as a
        # difference array over their runs.
        crossing = [0] * (len(calls.calls) + 1)
        for value, first, end in calls.runs:
            if value in state.register:
                crossing[first] += 1
                crossing[end] -= 1
        shortages: list[tuple[int, float]] = []
        entering = 0
        for index, (weight, internal) in enumerate(calls.calls):
            entering += crossing[index]
            shortages.append((internal + entering - supply, weight))
        unread.sort(key=lambda entry: entry[:3])
        taken = 0
        for _, cost, _, value, register in unread:
            benefit = sum(2.0 * weight for short, weight in shortages if short > taken)
            if not cost < benefit:
                continue
            if DEBUG:
                print(f"  Call room: turn out {value} ({cost} < {benefit})")
            _turn_out(ctx, state, (value, register))
            taken += 1


def _recipe_rebuild_cost(
    ctx: RegAllocContext, loop: Loop[Block], value: Value
) -> float:
    """What rebuilding a recipe at its reads in `loop` costs: once in each
    block of the loop that reads it."""
    region = ctx.loop_members[loop]
    return sum(
        _weight(ctx, region.blocks[index])
        for index in ctx.loop_read_positions[value]
        if region.start <= index < region.stop
    )


def _turn_out(
    ctx: RegAllocContext, state: AllocState, victim: tuple[Value, Register]
) -> Register:
    """Turn the value of `victim` out of its register at a block's entry
    (_yield_register()) and give that register to the caller."""
    value, register = victim
    del state.register[value]
    _yield_register(ctx, state, value)
    return register


def _yield_register(ctx: RegAllocContext, state: AllocState, value: Value) -> None:
    """Turn `value` out of its register, filling its slot from the definition.

    Nothing is emitted here. Leaving it to the edges would put a store on each
    one that still holds the value in a register, and an edge into a loop header
    runs every iteration -- whereas the definition dominates all of them and runs
    once. Recording it as a spill point is what gets it there, and `displaced`
    is what tells reconcile_edge() the slot is already taken care of.

    A rematerializable value needs no slot, so it arrives as neither.
    """
    if _is_rematerializable(value):
        return
    state.in_memory.add(value)
    ctx.displaced.add(value)
    _stack_object(ctx, value)


def _carried_preferences(
    ctx: RegAllocContext,
    block: Block,
    argument: Value,
    allocated: list[Block],
) -> tuple[RegisterUnits, tuple[Hint, ...]]:
    """What the values that edges not allocated yet will carry into `argument`
    have to survive, and where they are wanted.

    Those are the back edges of a loop, typically, and the value one carries
    is best in the argument's register: then the edge needs no copy. So a
    call it lives across counts for the argument, even when the argument
    itself dies before the call, as when the loop's first instruction
    updates the counter it carries.

    If every pending edge can recreate its input at the transfer, no
    register has to survive from the original definition. Keep the
    preferences of any other inputs when the edges disagree.

    That holds only while the two can share a register: where the argument
    is read after the carried value is defined, as a list walk's pointer is
    by the call that frees it after the next one is loaded, its clobbers do
    not keep the argument from a register it is wanted in and keeps until
    those reads, the call's argument register there.

    The register the carried value is defined in counts too, as often as
    the edge runs (`_defined_registers()`): a loop that carries a call's
    result, as ackermann's does, wants the argument in the call's result
    register, where the entry edge would vote for whatever its own value
    is in.
    """
    assert ctx.flow is not None
    units: RegisterUnits = 0
    hints: list[Hint] = []
    own = ctx.flow.cursor(block).lookahead(argument)
    # The registers the argument is wanted in and keeps until those reads.
    wanted: RegisterUnits = 0
    for hint in own.hints:
        wanted |= hint.register.register_units
    wanted &= ~own.may_clobber
    for edge in block.ins:
        if edge.source in allocated:
            continue
        value = edge.operands[argument.number].value
        weight = _edge_weight(ctx, edge)
        for register, share in _defined_registers(value, ctx.allocated_blocks):
            hints.append(Hint(register, 0, weight * share))
        if not isinstance(value.owner, Operation):
            continue
        definition = value.owner
        if definition.block not in ctx.flow.blocks:
            continue
        cursor = ctx.flow.cursor(definition.block)
        cursor.move(definition)
        carried = cursor.lookahead(value)
        # Where the argument is read after the carried value is defined,
        # the two overlap and never share a register: what the carried
        # value must survive keeps the argument from none it is wanted in.
        cursor.move_past(definition)
        if not cursor.lookahead(argument).used:
            units |= carried.may_clobber
        else:
            units |= carried.may_clobber & ~wanted
        # A register the carried value cannot keep until the back edge is
        # no preference for the argument: the copy happens either way.
        # mandel's inner loop passes its next coordinates to hypot in
        # XMM0 and XMM1 on every round, which that call then clobbers.
        hints.extend(
            hint
            for hint in carried.hints
            if not _clobbered(carried.may_clobber, hint.register)
        )
    if units:
        loop = ctx.flow.loops.node2loop[block]
        # An invariant used only on edges, without a register obligation
        # at the header, can be recreated after the last clobber. Charging
        # that clobber can force a copy into a call argument every round.
        pending = dict.fromkeys(
            edge.operands[argument.number].value
            for edge in block.ins
            if edge.source not in allocated
        )
        if all(
            _is_rematerializable(value)
            and value_block(value) not in ctx.loop_members[loop]
            and loop not in ctx.loop_rematerialization.get(value, {})
            and all(isinstance(use, BlockEdgeOperand) for use in value.uses)
            for value in pending
        ):
            units = 0
    return units, tuple(hints)


def _defined_registers(
    value: Value, allocated: set[Block]
) -> list[tuple[Register, float]]:
    """The fixed registers `value` is defined in, each with the share of
    `value` it defines: one for a call's result; for a block argument, the
    fixed results its edges pass it, by how often each edge runs among
    them. Already allocated definitions are entry preferences, not evidence
    about the unknown backedge. Static branch probabilities are not at hand
    here, so the remaining edges count alike.
    """
    if value_block(value) in allocated:
        return []
    value_type = value.type
    if isinstance(value_type, FixedRegisterResult):
        return [(value_type.register, 1.0)]
    # An argument demoted to memory is gone from its block already; its
    # reads become reloads once their block is allocated.
    if not isinstance(value.owner, Block):
        return []
    arguments = value.owner.arguments
    if not (0 <= value.number < len(arguments) and arguments[value.number] is value):
        return []
    edges = [edge for edge in value.owner.ins if edge.source not in allocated]
    found: list[tuple[Register, float]] = []
    for edge in edges:
        incoming = edge.operands[value.number].value.type
        if isinstance(incoming, FixedRegisterResult):
            found.append((incoming.register, 1.0 / len(edges)))
    return found


def _light_constant_arrivals(
    ctx: RegAllocContext,
    block: Block,
    argument: Value,
    incoming: dict[Register, float],
) -> dict[Register, float]:
    """`incoming` with the registers that only recreatable values arrive in
    weighed next to nothing: their edges recreate them in whichever register
    the join chooses, at the price of the copy they would otherwise need,
    so the edges that bring a computed value decide. They stay candidates
    for a join no other register arrives at."""
    computed: set[Register] = set()
    for edge in block.ins:
        boundary = ctx.exit_states.get(edge.source)
        if boundary is None:
            continue
        value = edge.operands[argument.number].value
        register = boundary.register.get(value)
        if register is not None and not _is_rematerializable(
            boundary.representative(value)
        ):
            computed.add(register)
    return {
        register: weight if register in computed else weight * 1e-6
        for register, weight in incoming.items()
    }


def _argument_register(
    ctx: RegAllocContext,
    block: Block,
    argument: Value,
    argument_type: RegisterClassResult,
    assigned_units: RegisterUnits,
    allocated: list[Block],
    reserved_units: RegisterUnits = 0,
    unassigned: list[Value] | None = None,
) -> Register | None:
    """The register a block argument gets, or None to put it in memory.

    Ordinary joins choose among existing incoming locations, weighted by edge
    frequency and known loop-header destinations. Of equally weighted ones
    they leave a register to `unassigned`, the join's arguments still to
    come, that arrive in it. With an unknown backedge, body preferences
    decide first; already allocated predecessors only break otherwise
    unpreferred choices.
    """
    assert ctx.flow is not None
    incoming = _arrivals(ctx, block, argument)
    if any(edge.source not in ctx.allocated_blocks for edge in block.ins):
        ahead = ctx.flow.cursor(block).lookahead(argument)
        carried_units, carried_hints = _carried_preferences(
            ctx, block, argument, allocated
        )
        avoid_units = ahead.affinity_clobbers | carried_units
        votes: dict[Register, float] = {}
        for hint in carried_hints:
            votes[hint.register] = votes.get(hint.register, 0.0) + hint.weight
        for hint in ahead.hints:
            votes[hint.register] = votes.get(hint.register, 0.0) + hint.weight
        candidates = [
            register
            for register in argument_type.register_class
            if _available(assigned_units, register)
        ]
        return _loop_entry_register(
            candidates,
            _loop_entry_clobbers(ctx, block, avoid_units),
            votes,
            incoming,
            reserved_units,
        )
    # Ordinary boundaries reconcile existing residency; they do not reload a
    # value merely because a future use would prefer it in a register.
    if ctx.light_join_constants or "join-constants-light" in ctx.experiments:
        incoming = _light_constant_arrivals(ctx, block, argument, incoming)
    awaited_units = _awaited_units(ctx, block, unassigned)
    if not incoming:
        if _rematerialized_on_every_edge(ctx, block, argument):
            # Each edge recreates its constant in a register as cheaply as
            # it would for a store into the slot, which then needs a reload.
            return _available_from_class(
                assigned_units | _shared_branch_units(ctx, block),
                argument_type.register_class,
                awaited_units,
            )
        return None
    candidates = [
        register
        for register in argument_type.register_class
        if register in incoming and _available(assigned_units, register)
    ]
    if candidates:
        hints = _allocated_header_preferences(ctx, argument)
        if hints:
            # Retain ordinary join admission: only an existing incoming
            # register may win, and inherited live-ins have priority. A
            # header location lost before the backedge saves no copy.
            ahead = ctx.flow.cursor(block).lookahead(argument)
            for hint in hints:
                if not _clobbered(ahead.may_clobber, hint.register):
                    incoming[hint.register] = (
                        incoming.get(hint.register, 0.0) + hint.weight
                    )
        # On a tie the arms' shared home wins: SQLite's patternCompare
        # weighs its two ASCII arms, which agree on the character's
        # register, exactly as much as the multibyte arm, which cannot.
        home = ctx.join_preferences.get(argument)
        # An argument still to come that arrives in a register loses it
        # to a tie and needs a copy on all its edges; this one keeps the
        # copy it needs anyway on the other edges.
        awaited = {
            register
            for other in unassigned or ()
            if other.owner is block
            for register in _arrivals(ctx, block, other)
        }
        return max(
            candidates,
            key=lambda register: (
                incoming[register],
                register not in awaited,
                register is home,
            ),
        )
    # Two distinct destination identities may share one incoming value, or
    # different predecessors may use the same register for different values.
    # Preserve residency with a copy if a compatible register remains free.
    return _available_from_class(
        assigned_units | _shared_branch_units(ctx, block),
        argument_type.register_class,
        awaited_units,
    )


def _awaited_units(
    ctx: RegAllocContext, block: Block, unassigned: list[Value] | None
) -> RegisterUnits:
    """The registers that the arguments of the ordinary join `block` still
    to be placed arrive in, which an argument taking any free register leaves
    to them where it can: taking one moves that argument to another register,
    whose owner moves on in turn, a copy on every edge each (lzma_decode's
    resumption labels). Nothing where the target does not opt in
    (`spare_join_arrivals`) or under `join-takes-arrivals`."""
    if (
        not ctx.spare_join_arrivals
        or "join-takes-arrivals" in ctx.experiments
        or not unassigned
    ):
        return 0
    units = 0
    for other in unassigned:
        if other.owner is block:
            for register in _arrivals(ctx, block, other):
                units |= register.register_units
    return units


def _shared_branch_units(ctx: RegAllocContext, block: Block) -> RegisterUnits:
    """What edge code for `block` may not write when it stands in front of
    the shared branch of its one predecessor: the registers the terminator
    reads and those another successor holds or expects a value in. Nothing
    for a block with several predecessors, whose edges have blocks of their
    own (doc/regalloc.md, "Edge reconciliation")."""
    if len(block.ins) != 1:
        return 0
    edge = block.ins[0]
    source = edge.source
    if len(source.outs) < 2:
        return 0
    units = 0
    for operand in source.terminator().operands:
        if (
            isinstance(operand, OpOperand)
            and isinstance(
                operand.value.type, (FixedRegisterResult, RegisterClassResult)
            )
            and not is_arbitrary(operand.value)
        ):
            units |= get_register(operand.value).register_units
    exit_state = ctx.exit_states[source]
    for other in source.outs:
        if other is edge:
            continue
        state = ctx.entry_states.get(other.dest)
        if state is not None:
            for register in state.register.values():
                units |= register.register_units
            continue
        live = ctx.liveness[other.dest].live_in
        passed = _edge_operand_values(other)
        for value, register in exit_state.register.items():
            if value in live or value in passed:
                units |= register.register_units
    return units


def _rematerialized_on_every_edge(
    ctx: RegAllocContext, block: Block, argument: Value
) -> bool:
    """Whether every defined value flowing into `argument` is rematerializable,
    such as the constants of a phi that placement hoisted out of the loop."""
    found = False
    for edge in block.ins:
        value = edge.operands[argument.number].value
        assert isinstance(value, Value)
        if is_arbitrary(value):
            continue
        if not _is_rematerializable(_origin(ctx, value)):
            return False
        found = True
    return found


def _stored_on_some_edge(
    ctx: RegAllocContext, block: Block, argument: Value, allocated: list[Block]
) -> bool:
    """Whether an allocated edge into `block` has the value it passes to
    `argument` outside memory, such as a constant, and so would store it
    into the argument's slot if the argument went to memory."""
    for edge in block.ins:
        if edge.source not in allocated:
            continue
        value = edge.operands[argument.number].value
        assert isinstance(value, Value)
        if is_arbitrary(value):
            continue
        if value not in ctx.exit_states[edge.source].in_memory:
            return True
    return False


def _check_demoted_arguments(ctx: RegAllocContext) -> None:
    """Nothing may still read a block argument that went to memory.

    Every use of one turns into a reload while its block is allocated, which
    happens after the argument itself is gone -- so this is the check that the
    IR is whole again at the end.
    """
    for argument in ctx.demoted_arguments:
        assert not argument.uses, f"demoted block argument {argument} is still used"
