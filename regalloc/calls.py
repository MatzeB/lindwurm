"""Values across calls: which registers a value living across a call must
avoid (`_avoid_units()`), preservation in a free register rather than a
spill (`_try_preserve()`), turning out a caller's value waiting for the
return to make room at a call (`_exchange_entry_value()`), and the reloads
after the calls of a block that price that exchange (`_call_reloads()`).
The optional preference for keeping expensive recipes across calls uses
`_prepare_address_recreations()` before the walk too.

allocate_registers() runs `_call_reloads()` once before the walk over the
blocks, with the dominator tree and the block frequencies. Each block
uses the results during the walk, on its `RegAllocState`."""

from __future__ import annotations

from graph.dominance import DominatorTree
from ir.ir import (
    Block,
    Operation,
    Value,
    value_block,
)
from mir.mifunction import (
    MIFunction,
)
from mir.mioperation import (
    IS_CALL,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperation,
    RegisterClassOperand,
    RegisterClassResult,
    clobbered_register_units,
    operand_constraints,
)
from mir.registers import (
    Register,
    RegisterClass,
    RegisterUnits,
    assigned_register,
)

from .context import (
    RegAllocContext,
    RegAllocState,
    SpillPoint,
    _available,
    _cfg_rpo,
    _clobbered,
    _is_rematerializable,
    _iter_bits,
    _origin,
    _stand_in,
)
from .costs import (
    _edge_weight,
    _rematerialization_cost,
    _spill_restore_cost,
    _spill_store_cost,
    _waits_for_return,
    _weight,
)
from .liveness import (
    ValueSet,
)
from .state import (
    _assign_register,
    _available_from_class,
    _copy_value,
    _free_register,
    _register_occupant,
    _spill_value,
)

DEBUG = False


def _keeps_address(state: RegAllocState, original: Value) -> bool:
    """Whether a rematerializable `original` is worth a register that the
    calls ahead leave, although it could be recreated behind each: an
    address that the calls would have recreated often enough to pay for
    saving and restoring that register, once per call of the function."""
    ctx = state.ctx
    saved = ctx.address_recreations.get(original)
    if saved is None:
        return False
    function = state.block.parent
    assert isinstance(function, MIFunction)
    if saved < 2.0 * _weight(ctx, function.entry()):
        return False
    if not ctx.keep_long_recreations:
        # The original keep-addresses experiment permits eviction.
        return True
    # Saving a caller's untouched value is included in the price above.
    # Moving a live value out of its register would cost extra.
    typ = original.type
    assert isinstance(typ, RegisterClassResult)
    blocked = (
        ctx.unallocatable_units
        | state.held_units
        | state.next_uses.lookahead(original).may_clobber
    )
    for register in typ.register_class:
        if _clobbered(blocked, register):
            continue
        if _available(state.assigned_units, register):
            return True
        occupant = _register_occupant(state, register)
        if occupant is not None and _waits_for_return(occupant):
            return True
    return False


def _prepare_address_recreations(ctx: RegAllocContext, function: MIFunction) -> None:
    """For each value with a long recreation that is read several times, how
    often it is recreated when every call drops it: the weight of the reads
    that a call lies in front of on a path from its definition or the read
    before. A forward walk over the function finds them for all such values
    at once; a bit per value says whether a register holds it."""
    bits: dict[Value, int] = {}
    for block in function.blocks:
        for operation in block.operations:
            for result in operation.results:
                if (
                    len(result.uses) >= 3
                    and _is_rematerializable(result)
                    and ctx.long_recreation(result)
                ):
                    bits[result] = 1 << len(bits)
    if not bits:
        return
    everything = (1 << len(bits)) - 1
    order = _cfg_rpo(function.entry())
    held_at_end: dict[Block, int] = {}
    recreations: dict[Value, float] = {}
    changed = True
    while changed:
        # Loops start with the best case and lose what their calls drop.
        changed = False
        recreations = dict.fromkeys(bits, 0.0)
        for block in order:
            held = everything
            for edge in block.ins:
                held &= held_at_end.get(edge.source, everything)
            weight = _weight(ctx, block)
            for operation in block.operations:
                for operand in operation.operands:
                    held = _read_address(bits, recreations, operand.value, held, weight)
                if operation.name.has_trait(IS_CALL):
                    held = 0
                for result in operation.results:
                    held |= bits.get(result, 0)
            for edge in block.outs:
                for edge_operand in edge.operands:
                    held = _read_address(
                        bits, recreations, edge_operand.value, held, weight
                    )
            if held_at_end.get(block) != held:
                held_at_end[block] = held
                changed = True
    ctx.address_recreations = recreations


def _read_address(
    bits: dict[Value, int],
    recreations: dict[Value, float],
    value: Value,
    held: int,
    weight: float,
) -> int:
    bit = bits.get(value, 0)
    if bit and not held & bit:
        recreations[value] += weight
    return held | bit


def _avoid_units(state: RegAllocState, value: Value) -> RegisterUnits:
    # Most constants are cheap to recreate. A repeated loop-entry recreation
    # can cost more than a store/reload pair around their definition, though.
    original = _origin(state.ctx, value)
    rematerializable = _is_rematerializable(original)
    if (
        rematerializable
        and (
            original not in state.ctx.loop_rematerialization
            or _rematerialization_cost(state, original)
            <= 4.0 * _weight(state.ctx, value_block(original))
        )
        and not _keeps_address(state, original)
    ):
        return 0
    ahead = state.next_uses.lookahead(original)
    # A phi can change the value's register, but choosing a surviving register
    # at the definition can avoid that edge copy. This is a preference only;
    # actual preservation checks still use this SSA lifetime's may_clobber.
    return ahead.may_clobber if rematerializable else ahead.affinity_clobbers


def _try_preserve(
    state: RegAllocState,
    original: Value,
    before: Operation,
    preferred: Register | None = None,
    *,
    until_read: bool = False,
) -> bool:
    """Move a live value to a surviving register at an actual conflict.

    Free registers are the candidates; only at a call, `_exchange_entry_value()`
    may spill a caller's value waiting in a surviving register for the return
    to make room. The new representative can cross blocks.
    Operand locations remain intact for this instruction; future uses remap
    through `current`. Include dead inputs and unused outputs in the exclusion
    mask: they can have been freed in the allocation state already.
    With until_read, a temporary for an input permutation dies at the
    call. It can use a clobbered register and needs no exchange.
    """
    ctx = state.ctx
    if _is_rematerializable(original):
        return False
    current = state.current[original]
    register_class = ctx.copy_register_class(current)
    if register_class is None:
        return False
    forbidden = ctx.unallocatable_units
    if until_read:
        if original in state.in_memory:
            return False
    else:
        if _weight(ctx, state.block) >= _spill_restore_cost(state, original):
            return False
        forbidden |= clobbered_register_units(before)
    for constraint in operand_constraints(before):
        if isinstance(constraint, FixedRegisterOperand):
            forbidden |= constraint.expected_register.register_units
    for value in (*[operand.value for operand in before.operands], *before.results):
        register = assigned_register(value)
        if register is not None:
            forbidden |= register.register_units
    if preferred is not None:
        register = preferred
        if register not in register_class or not _available(
            forbidden | state.assigned_units, register
        ):
            return False
    else:
        register = _available_from_class(
            forbidden | state.assigned_units,
            register_class,
            _avoid_units(state, original),
            ctx.cheaper_registers.get(register_class),
        )
        if register is None and not until_read and before.name.has_trait(IS_CALL):
            # _call_reloads() noted every call before the walk. An operation
            # that takes a call's place, such as a reload folded into its
            # target, has to take over its entry in ctx.call_positions.
            assert before in ctx.call_positions, (
                f"{before.name.name} is a call unknown to the call exchange"
            )
            register = _exchange_entry_value(
                state, original, before, register_class, forbidden
            )
    if register is None:
        return False
    # Later stores must not read the original register after it has been reused.
    # Remember the point before inserting the copy, without yet requiring a slot.
    if original not in state.in_memory:
        operations = before.block.operations
        index = operations.index(before)
        state.preservation_points.setdefault(
            original,
            SpillPoint(before.block, operations[index - 1] if index else None, current),
        )
    saved = _copy_value(state, current, before)
    assert isinstance(saved.owner, Operation)
    _stand_in(ctx, saved, original)
    _free_register(state, current, state.register[original], " (preserved)")
    _assign_register(state, saved, register, " (preserved)")
    return True


def _exchange_entry_value(
    state: RegAllocState,
    original: Value,
    before: Operation,
    register_class: RegisterClass,
    forbidden: RegisterUnits,
) -> Register | None:
    """A surviving register for `original` at the call `before`, made by
    spilling the caller's value that waits in it for the return
    (_waits_for_return()), if that is cheaper than spilling `original`.

    Spilling `original` costs its store and a reload after this call and
    each later one in this block that `original` is read after, in a
    register, before another call comes (_later_call_reloads()); under
    call-exchange, after the later calls in the blocks reachable from it as
    well, whatever reads it (_call_reloads()). The exchange
    costs the copy, the entry value's store, if it has no valid slot yet,
    and its restore on the way out, at the weight of the block the save
    lands in (_save_block()): shrink-wrapping sets the save up where the
    frame's users begin, and reconciliation restores the entry value on the
    paths through there only. A tie goes to
    the exchange, which is shorter. The first register in the class's order
    that pays goes, as free registers are taken in that order: on x86 that
    keeps RBP and R13, which need a displacement byte as address bases, for
    last.
    """
    ctx = state.ctx
    copy_weight = _weight(ctx, state.block)
    local = "call-exchange" not in ctx.experiments
    benefit = _spill_store_cost(state, original) + _later_call_reloads(
        state, original, before, local=local
    )
    for register in register_class:
        if _clobbered(forbidden, register):
            continue
        victim = _register_occupant(state, register)
        if victim is None or not _waits_for_return(victim):
            continue
        if not _available(
            state.assigned_units & ~state.register[victim].register_units, register
        ):
            continue
        save_weight = _weight(ctx, _save_block(state, victim))
        stored = victim in state.in_memory
        cost = copy_weight + save_weight * (1.0 if stored else 2.0)
        if DEBUG:
            print(f"  Call exchange {original} for {victim}: {cost} <= {benefit}")
        if cost <= benefit:
            _spill_value(state, victim, before, " (call exchange)")
            return register
    return None


def _save_block(state: RegAllocState, victim: Value) -> Block:
    """Where the save of the caller's value `victim` lands if it is spilled
    here: the nearest common dominator of this block and its other spill
    points, outside every loop, as stores of a value are placed above their
    points and shrink-wrapping keeps the frame setup out of loops."""
    ctx = state.ctx
    assert ctx.dominators is not None and ctx.flow is not None
    block = state.block
    for point in ctx.spill_points.get(victim, ()):
        block = ctx.dominators.nearest_common_dominator(block, point.block)
    loop = ctx.flow.loops.node2loop[block]
    if loop.depth == 0:
        return block
    header = ctx.outermost_loops[loop].members[0]
    assert isinstance(header, Block)
    above = ctx.dominators.immediate_dominator(header)
    return header if above is None else above


def _later_call_reloads(
    state: RegAllocState, value: Value, before: Operation, *, local: bool = False
) -> float:
    """The weights of the calls from `before` on, in its block and the blocks
    reachable from it, after which `value` would be reloaded; with `local`,
    in its block only, which every path through the call runs, and as often
    as a read that needs the value in a register follows them: a reload that
    folds into its reader, or one into a register that a copy from the
    callee-saved register would fill as well, is no instruction the
    exchange saves, nor is one on a path that seldom reads the value
    (_reads_before_call())."""
    ctx = state.ctx
    position = ctx.call_positions[before]
    origin = _origin(ctx, value)
    total = 0.0
    if local:
        records = ctx.call_reloads.get(state.block, {}).get(origin, ())
        for index, _, in_register in records:
            if index < position:
                break
            total += in_register
        return total
    reachable = ctx.reachable[state.block]
    for block, values in ctx.call_reloads.items():
        follows = reachable >> ctx.block_indices[block] & 1
        if not follows and block is not state.block:
            continue
        for index, weight, _ in values.get(origin, ()):
            if follows or index >= position:
                total += weight
    return total


def _call_reloads(
    tree: DominatorTree[Block], ctx: RegAllocContext, function: MIFunction
) -> None:
    """For the exchange at calls: record, for every value, the calls it
    lives across and is read after before any other call, on some path,
    which a spilled value would be reloaded after. Edge operands are reads
    at the end of their block. Also note the blocks a call follows, found
    back from the calls."""
    ctx.dominators = tree
    blocks = list(function.blocks)
    if not any(
        operation.name.has_trait(IS_CALL)
        for block in blocks
        for operation in block.operations
    ):
        return
    entries: dict[Block, tuple[set[Value], dict[Value, float]]] = {
        block: (set(), {}) for block in blocks
    }
    order = list(reversed(_cfg_rpo(function.entry())))
    local_reads = {
        block: _reads_before_call(ctx, block, entries, None) for block in order
    }
    # A call cuts off every successor read. For the other blocks, successor
    # reads survive unless a definition in this block shadows them.
    definitions = {
        block: {
            *block.arguments,
            *(result for op in block.operations for result in op.results),
        }
        for block in order
        if not any(op.name.has_trait(IS_CALL) for op in block.operations)
    }
    # The weights converge only in the limit around a loop; the sets of
    # values do not depend on them.
    for _ in range(_CALL_RELOAD_ROUNDS):
        changed = False
        for block in order:
            local, local_weights = local_reads[block]
            defined = definitions.get(block)
            if defined is None:
                reads = local, local_weights
            else:
                incoming, weights = _successor_reload_reads(ctx, block, entries)
                incoming.difference_update(defined)
                incoming.update(local)
                weights = {
                    value: weight
                    for value, weight in weights.items()
                    if value not in defined
                }
                weights.update(local_weights)
                reads = incoming, weights
            old_reads, old_weights = entries[block]
            if reads[0] != old_reads or any(
                abs(weight - old_weights.get(value, 0.0)) > 1e-6 * (1.0 + weight)
                for value, weight in reads[1].items()
            ):
                changed = True
            entries[block] = reads
        if not changed:
            break
    for block in blocks:
        records: dict[Value, list[tuple[int, float, float]]] = {}
        _reads_before_call(ctx, block, entries, records)
        if records:
            ctx.call_reloads[block] = records
    calls_ahead = {operation.block for operation in ctx.call_positions}
    pending = list(calls_ahead)
    while pending:
        for edge in pending.pop().ins:
            if edge.source not in calls_ahead:
                calls_ahead.add(edge.source)
                pending.append(edge.source)
    ctx.calls_ahead = calls_ahead
    if "call-exchange" in ctx.experiments:
        _reachable_blocks(ctx, blocks, order)


def _reachable_blocks(
    ctx: RegAllocContext, blocks: list[Block], order: list[Block]
) -> None:
    """Fill `ctx.reachable`, for `_later_call_reloads()` under the
    call-exchange experiment: a set as large as the function for each
    block, iterated to a fixed point in postorder `order`."""
    ctx.block_indices = {block: index for index, block in enumerate(blocks)}
    reachable = dict.fromkeys(blocks, 0)
    changed = True
    while changed:
        changed = False
        for block in order:
            bits = 0
            for edge in block.outs:
                bits |= reachable[edge.dest] | 1 << ctx.block_indices[edge.dest]
            if bits != reachable[block]:
                reachable[block] = bits
                changed = True
    ctx.reachable = reachable


# Rounds of _call_reloads() at most, for the reload weights around loops.
_CALL_RELOAD_ROUNDS = 16


def _successor_reload_reads(
    ctx: RegAllocContext,
    block: Block,
    entries: dict[Block, tuple[set[Value], dict[Value, float]]],
) -> tuple[set[Value], dict[Value, float]]:
    reads: set[Value] = set()
    in_register: dict[Value, float] = {}
    weight = _weight(ctx, block)
    for edge in block.outs:
        later, later_in_register = entries[edge.dest]
        reads |= later
        dest_weight = _weight(ctx, edge.dest)
        share = _edge_weight(ctx, edge) / dest_weight if dest_weight > 0 else 0.0
        for value, reload_weight in later_in_register.items():
            in_register[value] = in_register.get(value, 0.0) + reload_weight * share
    for value, reload_weight in in_register.items():
        in_register[value] = min(reload_weight, weight)
    return reads, in_register


def _reads_before_call(
    ctx: RegAllocContext,
    block: Block,
    entries: dict[Block, tuple[set[Value], dict[Value, float]]],
    record: dict[Value, list[tuple[int, float, float]]] | None,
) -> tuple[set[Value], dict[Value, float]]:
    """The values read in `block`, or in a block after it, before any call,
    from the block's start, and for those with a read that needs the value
    in a register, how often a reload for it would run; with `record`, note
    each call's reloads.

    A read needs the register unless it is an edge operand, a fixed-register
    or tied operand, which take a copy where they do not take the reload,
    or an operand the target folds a reload into (`folds_reload`). The
    reload runs at the first such read on each path: in this block at its
    weight, after it as often as the successors' reloads run through the
    edges from here."""
    reads: set[Value]
    in_register: dict[Value, float]
    reads, in_register = _successor_reload_reads(ctx, block, entries)
    weight = _weight(ctx, block)
    for edge in block.outs:
        reads.update(operand.value for operand in edge.operands)
    operations = block.operations
    for index in range(len(operations) - 1, -1, -1):
        operation = operations[index]
        reads.difference_update(operation.results)
        for result in operation.results:
            in_register.pop(result, None)
        if operation.name.has_trait(IS_CALL):
            if record is not None:
                ctx.call_positions[operation] = index
                for value in reads:
                    record.setdefault(value, []).append(
                        (index, weight, in_register.get(value, 0.0))
                    )
            reads = set()
            in_register = {}
        constraints = operand_constraints(operation)
        for operand in operation.operands:
            reads.add(operand.value)
            constraint = constraints[operand.number]
            if (
                isinstance(constraint, RegisterClassOperand)
                and constraint.tied_to is None
                and not ctx.folds_reload(operation, operand.number)
            ):
                in_register[operand.value] = weight
    reads.difference_update(block.arguments)
    for argument in block.arguments:
        in_register.pop(argument, None)
    return reads, in_register


def _displace_register(
    state: RegAllocState,
    register: Register,
    before: Operation,
    pinned: ValueSet = frozenset(),  # ty: ignore[invalid-parameter-default]
) -> None:
    """Empty `register`, whatever is in it, because something needs exactly it."""
    regunit2value = state.regunit2value
    for unit_index in _iter_bits(register.register_units):
        value = regunit2value.get(unit_index)
        if value is None:
            continue
        assert value not in pinned, (
            f"${register.name} is needed by this operation and holds "
            f"{value}, which it also reads"
        )
        if not _try_preserve(state, value, before):
            _spill_value(state, value, before, " (displaced)")


def _maybe_free_unused_value(state: RegAllocState, value: Value) -> None:
    if value.uses:
        return
    if value in state.ctx.liveness[state.block].live_out:
        # No uses left in the IR, but the value still has to reach a successor:
        # the operand that fed a block argument is removed when the argument is
        # demoted to memory, and the store happens at the edge.
        return
    value_type = value.type
    if isinstance(value_type, FixedRegisterResult):
        assigned_register = value_type.register
        if assigned_register in state.ctx.unallocatable_modeled:
            return
    elif isinstance(value_type, RegisterClassResult):
        assigned_register = value_type.register
    else:
        return
    _free_register(state, value, assigned_register, " (no uses)")


def _spill_across_call(state: RegAllocState, operation: MIOperation) -> None:
    """Get everything that outlives a call out of the registers it trashes.

    _avoid_units() keeps such values in callee-saved registers to begin with,
    and that is much the better answer, but it cannot always win: there may be
    no callee-saved register left, and a value the calling convention pinned --
    an incoming argument in RSI, say -- was never free to move. Storing it
    before the call and restoring it at its next use always works.
    """
    clobbered = clobbered_register_units(operation)
    # What the operation defines is not at risk from it, and everything else
    # still holding a register here is live past it -- a dead value's register
    # was freed at its last use.
    defined = {_origin(state.ctx, result) for result in operation.results}
    at_risk = [
        value
        for value, register in state.register.items()
        if value not in defined and _clobbered(clobbered, register)
    ]
    for value in at_risk:
        # The store goes in front of the call, so an operand of the call itself
        # still reads the register it was put in.
        if not _try_preserve(state, value, operation):
            _spill_value(state, value, operation, " (across call)")
