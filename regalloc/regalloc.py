"""Allocate scheduled MIR using immutable lookahead and local spill
decisions.

Requires split critical edges, repaired unspillable register lifetimes and
every block but the exit reachable from the entry (mir/unreachable.py).
Target hooks create copies and stack operations. An optional copy-register
class hook enables preservation before spilling; boundary arguments and
edge reconciliation make every register transfer explicit in SSA. Edge code
goes in front of its source's terminator, also in front of a shared branch;
what another successor would see there is refused (`_check_split_edges()`,
`_check_shared_branch_store()`): allocation adds no blocks. Small
if-hammock joins share soft register homes from the first allocated
incoming path, including empty bypasses. Join arguments also prefer known
loop-header locations on backedges among their available incoming
registers. See doc/regalloc.md.

The phases are modules of their own, each stating what it requires:
regalloc/context.py holds the shared records, regalloc/costs.py,
regalloc/state.py and regalloc/calls.py what the walk weighs and does to
registers, regalloc/entry.py a block's entry state, regalloc/operation.py
one operation, regalloc/reconcile.py the edges, regalloc/deferred_spills.py
the spill stores and regalloc/post.py the passes around the walk. This
module is the driver, allocate_registers(), and the walk over the blocks.
Its order: carrying loop invariants, then the flow summaries, the loop
costs, the call reloads and slot coalescing, which uses liveness from
before allocation; the walk; `_keep_unused_loop_values_in_memory()`, edge
reconciliation and deferred spill placement, in that order; then the
boundary parameters, `remove_filled_stores()`, then
`remove_dead_slot_stores()`, before `_fold_allocated_reloads()`, and dead code before
`_fold_allocated_constants()`."""

from __future__ import annotations

from collections import Counter
from copy import copy

from analysis.register_pressure import (
    PressureBank,
    compute_register_pressure,
)
from graph.dominance import DominatorTree
from graph.loops import outermost_loops
from ir.ir import (
    Block,
    BlockEdge,
    Operation,
    OpOperand,
    Value,
    value_block,
)
from ir.mutate import (
    remove_block_argument,
)
from mir import analyses
from mir.dead_code import remove_dead_code
from mir.mifunction import (
    SCHEDULED,
    MIFunction,
    get_value_name,
)
from mir.mioperation import (
    MI_CLOBBERS,
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperation,
    MIOperationName,
    RegisterClassOperand,
    RegisterClassResult,
    clobbered_register_units,
    operand_constraints,
)
from mir.registers import (
    Register,
    RegisterClass,
    assigned_register,
)
from mir.returns_twice import is_abnormal_edge
from passes.analysis import AnalysisManager

from .calls import (
    _call_reloads,
    _prepare_address_recreations,
)
from .context import (
    AllocState,
    RegAllocContext,
    RegAllocState,
    _available,
    _block_arguments,
    _cfg_rpo,
    _is_rematerializable,
    _next_use_distance,
    _origin,
    _stand_in,
    _top_of,
)
from .costs import (
    _edge_weight,
    _prepare_loop_costs,
)
from .dead_slot_stores import remove_dead_slot_stores
from .deferred_spills import _emit_deferred_spills, _snapshot
from .entry import _check_demoted_arguments, _entry_state, _is_temporary
from .filled_stores import remove_filled_stores
from .flow import (
    FlowCursor,
    compute_flow,
)
from .liveness import (
    ValueSet,
    compute_liveness,
    print_liveness,
)
from .loop_invariants import carry_loop_invariants
from .operation import (
    _allocate_operation,
    _compute_last_uses,
    _fold_reload,
    _inherit_tied_preferences,
)
from .post import (
    _coalesce_spill_slots,
    _fold_allocated_constants,
    _fold_allocated_reloads,
    _keep_unused_loop_values_in_memory,
    _simplify_boundary_parameters,
    _value_order,
)
from .reconcile import _reconcile_from
from .state import (
    _assign_register,
    _free_register,
    _spill_value,
)

DEBUG = False


def _allocate_block(
    ctx: RegAllocContext,
    state: RegAllocState,
    block: Block,
) -> None:
    if DEBUG:
        print(f"Block {get_value_name(block)}")

    live_info = ctx.liveness[block]
    last_uses, later_reads = _compute_last_uses(block, live_info.live_out)
    _inherit_tied_preferences(state, last_uses)

    # An argument nothing reads, such as an unused parameter or a landing
    # pad's selector, would hold its register to the end of the block and be
    # spilled across calls on the way.
    for argument in block.arguments:
        register = state.register.get(argument)
        if (
            register is not None
            and not argument.uses
            and argument not in live_info.live_out
        ):
            _free_register(state, argument, register, " (no uses)")

    if "unread-out-first" in ctx.experiments:
        _turn_out_unread(state, block)

    operations = block.operations
    num_operations = len(operations)
    index = 0
    while index < num_operations:
        operation: MIOperation = operations[index]
        state.next_uses.move(operation)
        # Allocation edits the current operation and inserts copies and
        # reloads before it. The scheduled operands after it still name
        # the original values. Consume this operation before its folds.
        for operand in operation.operands:
            value = operand.value
            if later_reads.get(value) is operation:
                del later_reads[value]
        # One operand at a time: a trap may read several from their slots.
        while (
            folded := _fold_reload(state, last_uses, operation, later_reads)
        ) is not operation:
            operation = folded
        _allocate_operation(state, last_uses, operation)
        if state.instructions_inserted:
            index = operations.index(operation)
            num_operations = len(operations)
            state.instructions_inserted = False
        index += 1

    ctx.allocated_blocks.add(block)


def _block_demand(
    ctx: RegAllocContext, block: Block, bank: PressureBank, read: ValueSet
) -> int | None:
    """The most registers of `bank` that `block` needs at once for the values
    it defines and the values of `read` (originals) it reads, from the top to
    their last read there; None if the block clobbers registers, where calls
    decide what stays."""
    live: set[Value] = set()

    def counted(value: Value) -> Value | None:
        origin = _origin(ctx, value)
        if origin in read:
            return origin
        if _is_temporary(block, bank, value):
            return value
        return None

    for value in ctx.liveness[block].live_out:
        if (key := counted(value)) is not None:
            live.add(key)
    for edge in block.outs:
        for operand in edge.operands:
            if (key := counted(operand.value)) is not None:
                live.add(key)
    peak = len(live)
    for operation in reversed(block.operations):
        if operation.name.has_trait(MI_CLOBBERS):
            return None
        peak = max(peak, len(live))
        live.difference_update(operation.results)
        for operand in operation.operands:
            if (key := counted(operand.value)) is not None:
                live.add(key)
    return max(peak, len(live))


def _turn_out_unread(state: RegAllocState, block: Block) -> None:
    """Turn out, at the top of `block`, values that live through it unread,
    as many as the block's own demand leaves no room for (unread-out-first).

    Instruction-level eviction weighs one step: a value with a stack copy
    costs only its restore, divided by the distance to it, while one without
    costs its store in full. In a block that needs more registers than the
    values living through it unread leave, that turns out the values the
    block reads, one after another, each reloaded at its next read and
    turned out again; ECDH's inlined squaring reloaded its two limb pointers
    five times each while 17 values it never reads kept their registers.
    One store and one restore after the block cost less. Values with a
    recipe or a stack copy go first, then those needed latest. Blocks in
    loops are left to the loop-entry rules."""
    ctx = state.ctx
    # Inside a loop, the loop-entry rules have decided what stays in memory
    # for the whole loop; turning out at a block's top on every round
    # second-guesses them (SHA-256's rounds gained back-edge copies).
    if ctx.flow is not None and ctx.flow.loops.node2loop[block].depth:
        return
    reads: ValueSet = set()
    for operation in block.operations:
        for operand in operation.operands:
            reads.add(_origin(ctx, operand.value))
    for bank in ctx.pressure_banks:
        residents = [
            value
            for value in state.register
            if bank.domain(value.type) and value_block(value) is not block
        ]
        read = {value for value in residents if value in reads}
        unread = [
            value
            for value in residents
            if value not in reads and state.current.get(value, value) not in reads
        ]
        if not unread:
            continue
        demand = _block_demand(ctx, block, bank, read)
        if demand is None:
            continue
        excess = demand + len(unread) - len(bank.registers)
        if excess <= 0:
            continue
        unread.sort(
            key=lambda value: (
                not _is_rematerializable(value),
                value not in state.in_memory,
                -_next_use_distance(state.next_uses, value),
            )
        )
        top = _top_of(block)
        for value in unread[:excess]:
            _spill_value(state, value, top, " (unread in a full block)")


def _seed_state(
    ctx: RegAllocContext, block: Block, entry: AllocState, next_uses: FlowCursor
) -> RegAllocState:
    """Start a block's allocation from the state its edges agreed on."""
    state = RegAllocState(
        ctx=ctx,
        block=block,
        assigned_units=ctx.unallocatable_units,
        next_uses=next_uses,
        in_memory=set(entry.in_memory),
    )
    for value, register in entry.register.items():
        current = value
        if value_block(value) is not block:
            register_class = (
                value.type.register_class
                if isinstance(value.type, RegisterClassResult)
                else ctx.copy_register_class(value)
            )
            constraint = (
                ctx.stand_in_type(value, register_class)
                if register_class is not None
                else copy(value.type)
            )
            current = block.add_argument(constraint)
            for edge in block.ins:
                edge.add_operand()
            _stand_in(ctx, current, value)
            ctx.boundary_parameters.setdefault(block, {})[value] = current
        entry.current[value] = current
        _assign_register(state, current, register, " (live-in)")
    return state


# The blocks of an if region that side exits may leave (_hammock_joins()).
# A larger bound finds no more homes; it bounds the walk in huge functions.
_HOME_BLOCKS_WITH_SIDE_EXITS = 256


def _hammock_joins(
    entry: Block, dominators: DominatorTree[Block], side_exits: bool = False
) -> set[Block]:
    """Small if regions whose only exit is their join.

    Include nested conditionals, split edges and whole loops inside an arm,
    such as patternCompare's loop over a multibyte character's continuation
    bytes. The region is what the head dominates on the way to the join:
    every edge goes to the join or to a block the head strictly dominates,
    and an edge back in RPO is a loop's own back edge to a header inside
    the region. A side exit, an edge back to the head or a block without
    successors rejects the join, as does a join that is a loop header
    itself; its back edges are not allocated when its arguments are. The
    walk is bounded to 32 blocks.

    With `side_exits`, a path may leave the region, by an edge out of what
    the head dominates or at a block without successors: the join is then
    reached by the paths that stay, and their arms still share its home.
    The walk is then bounded to 256 blocks, a bound only huge functions
    reach.
    """
    order = _cfg_rpo(entry)
    positions = {block: index for index, block in enumerate(order)}
    joins: set[Block] = set()
    for join in order:
        if not 2 <= len(join.ins) <= 8:
            continue
        head = dominators.immediate_dominator(join)
        if head is None or len(head.outs) != 2:
            continue
        if any(dominators.dominates(join, edge.source) for edge in join.ins):
            continue
        pending = [head]
        seen: set[Block] = set()
        valid = True
        while pending and valid:
            block = pending.pop()
            if block is join or block in seen:
                continue
            seen.add(block)
            limit = _HOME_BLOCKS_WITH_SIDE_EXITS if side_exits else 32
            if len(seen) > limit or (not block.outs and not side_exits):
                valid = False
                break
            for edge in block.outs:
                dest = edge.dest
                if dest is join:
                    if positions[block] < positions[join]:
                        continue
                    valid = False
                    break
                leaves = dest is not head and not dominators.dominates(head, dest)
                if leaves and side_exits:
                    continue
                if (
                    dest is head
                    or leaves
                    or (
                        positions[dest] <= positions[block]
                        and not dominators.dominates(dest, block)
                    )
                ):
                    valid = False
                    break
                pending.append(dest)
        if valid:
            joins.add(join)
    return joins


def _record_join_preferences(
    ctx: RegAllocContext, block: Block, joins: set[Block], side_exits: bool
) -> None:
    """The first allocated incoming edge establishes a shared soft home.

    Later definitions consult this home before selecting their result registers,
    including non-tied instructions whose inputs die at the definition. Entry
    allocation remains authoritative if pressure prevents coalescing an edge.

    With `side_exits` (_hammock_joins()) a home is left out where it would
    make another arm move a value aside: a register whose value also lives
    through the join, and one that one value passed to two arguments holds.
    """
    boundary = ctx.exit_states[block]
    for outgoing in block.outs:
        edge = outgoing
        # A split bypass edge need not be allocated before the other arm.
        # Its jump changes no registers; consult the head's exit directly.
        bypass = edge.dest
        if (
            bypass not in joins
            and len(bypass.ins) == 1
            and len(bypass.outs) == 1
            and len(bypass.operations) == 1
            and not bypass.terminator().results
            and isinstance(name := bypass.terminator().name, MIOperationName)
            and name.control_flow is ControlFlowShape.JUMP
        ):
            edge = bypass.outs[0]
        if edge.dest not in joins:
            continue
        homes: dict[Value, Register] = {}
        live_in = ctx.liveness[edge.dest].live_in
        for operand, argument in zip(edge.operands, edge.dest.arguments, strict=True):
            value = operand.value
            if edge is not outgoing and value.owner is bypass:
                value = outgoing.operands[value.number].value
            # A fixed-register argument, such as a return value at the
            # exit, is at home in its own register, wherever the arm
            # happened to hold the value.
            argument_type = argument.type
            if isinstance(argument_type, FixedRegisterResult):
                register = argument_type.register
            elif side_exits and _origin(ctx, value) in live_in:
                # The value also lives through the join: its register stays
                # taken on the other arms as well.
                register = None
            else:
                register = boundary.register.get(_origin(ctx, value))
            if register is not None:
                homes[argument] = register
        # One value passed to two arguments is in one register at the exit.
        # That is a home for neither: the other arms would define both
        # arguments' values into it.
        counts = Counter(homes.values())
        for argument, register in homes.items():
            if counts[register] == 1 or not side_exits:
                ctx.join_preferences.setdefault(argument, register)


def _untied_read_classes(reads: list[OpOperand]) -> list[RegisterClass] | None:
    classes: list[RegisterClass] = []
    for use in reads:
        required = operand_constraints(use.owner)[use.number]
        if (
            not isinstance(required, RegisterClassOperand)
            or required.tied_to is not None
        ):
            return None
        classes.append(required.register_class)
    return classes


def _coalesce_header_registers(
    ctx: RegAllocContext, state: RegAllocState, block: Block
) -> None:
    """Share a spare register between disjoint header and backedge lifetimes.

    A header-local argument dies before its incoming next-round value is
    defined. An otherwise unused register can hold both, avoiding the hot
    backedge copy at the cost of a copy on entry. Other assignments stay put.
    """
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop[block]
    if loop.depth == 0 or loop.members[0] is not block:
        return
    backedges = [edge for edge in block.ins if edge.source in ctx.loop_members[loop]]
    if sum(_edge_weight(ctx, edge) for edge in backedges) <= sum(
        _edge_weight(ctx, edge) for edge in block.ins if edge not in backedges
    ):
        return
    positions = {operation: index for index, operation in enumerate(block.operations)}
    entry = ctx.entry_states[block]
    occupied = entry.assigned_units() | ctx.unallocatable_units
    for operation in block.operations:
        occupied |= clobbered_register_units(operation)
        for required in operand_constraints(operation):
            if isinstance(required, FixedRegisterOperand):
                occupied |= required.expected_register.register_units
        for value in (
            *operation.results,
            *(operand.value for operand in operation.operands),
        ):
            location = assigned_register(value)
            if location is not None:
                occupied |= location.register_units
    moved_sources: set[Value] = set()
    for argument in _block_arguments(ctx, block):
        constraint = argument.type
        if (
            not isinstance(constraint, RegisterClassResult)
            or argument not in entry.register
            or argument in ctx.spill_infos
            or argument in state.register
        ):
            continue
        reads = [
            use
            for use in argument.uses
            if isinstance(use, OpOperand) and use.owner.block is block
        ]
        if not reads or len(reads) != len(argument.uses):
            continue
        classes = _untied_read_classes(reads)
        if classes is None:
            continue
        sources = {edge.operands[argument.number].value for edge in backedges}
        if len(sources) != 1:
            continue
        source = next(iter(sources))
        source_type = source.type
        if (
            source in moved_sources
            or not isinstance(source.owner, Operation)
            or source.owner.block is not block
            or positions[source.owner] <= max(positions[use.owner] for use in reads)
            or not isinstance(source_type, RegisterClassResult)
            or source_type.tied_to is not None
            or source in ctx.spill_infos
            or state.current.get(source) is not source
            or state.register[source] is entry.register[argument]
        ):
            continue
        source_reads = [
            use
            for use in source.uses
            if isinstance(use, OpOperand) and use.owner.block is block
        ]
        source_classes = _untied_read_classes(source_reads)
        if source_classes is None:
            continue
        for register in constraint.register_class:
            if (
                not _available(occupied, register)
                or register not in source_type.register_class
                or any(register not in cls for cls in (*classes, *source_classes))
            ):
                continue
            _free_register(state, source, state.register[source])
            constraint._register = register
            entry.register[argument] = register
            source_type._register = register
            _assign_register(state, source, register)
            occupied |= register.register_units
            moved_sources.add(source)
            break


def _check_split_edges(function: MIFunction) -> None:
    """Allocation requires split critical edges: an edge from a block with
    several successors leads to a block with one predecessor, so that what
    the edge needs can be placed in front of the shared branch (see
    `_reserved_registers()`), unless it is abnormal, which carries nothing
    but state (doc/returns_twice.md)."""
    for block in function.blocks:
        if len(block.outs) < 2:
            continue
        for edge in block.outs:
            if len(edge.dest.ins) > 1 and not is_abnormal_edge(block, edge.dest):
                raise AssertionError(
                    f"critical edge {get_value_name(block)} -> "
                    f"{get_value_name(edge.dest)} reaches register allocation"
                )


def allocate_registers(
    ctx: RegAllocContext,
    function: MIFunction,
    *,
    am: AnalysisManager[MIFunction] | None = None,
    check_liveness: bool = False,
) -> None:
    assert function.has_property(SCHEDULED)
    _check_split_edges(function)
    if DEBUG:
        print_liveness(function, ctx.liveness)

    am = am or AnalysisManager(function)
    loop_info = am.get_analysis(analyses.loops)
    ctx.frequencies = am.get_analysis(analyses.frequencies)
    # Only loops ask for the pressure, of their own blocks; it stays valid
    # until carrying invariants changes the function.
    pressure = None
    in_loops = {block for block, loop in loop_info.node2loop.items() if loop.depth}
    if ctx.pressure_banks and in_loops:
        pressure = compute_register_pressure(
            function, ctx.pressure_banks, in_loops, liveness=ctx.liveness
        )
    if pressure is not None and ctx.carry_loop_invariants:
        ctx.carried, changed = carry_loop_invariants(
            function,
            pressure,
            ctx.liveness,
            loop_info,
            ctx.frequencies,
            ctx.copy_register_class,
            ctx.stand_in_type,
            _is_rematerializable,
            ctx.rematerialize,
            ctx.is_constant_pool_load,
            ctx.fold_constant,
            rebuild=ctx.rebuild_loop_invariants,
        )
        if changed:
            updated = compute_liveness(ctx.unallocatable_modeled, function)
            pressure.refresh(changed, ctx.liveness, updated)
            ctx.liveness = updated
        if check_liveness:
            # Discovery order can break ties during allocation.
            fresh = compute_liveness(ctx.unallocatable_modeled, function)
            assert list(ctx.liveness) == list(fresh)
            for block, info in fresh.items():
                cached = ctx.liveness[block]
                assert list(cached.live_in) == list(info.live_in), get_value_name(block)
                assert list(cached.live_out) == list(info.live_out), get_value_name(
                    block
                )
            assert pressure == compute_register_pressure(
                function, ctx.pressure_banks, in_loops, liveness=fresh
            )
            del fresh
    ctx.flow = compute_flow(
        function, ctx.liveness, loop_info, ctx.frequencies, ctx.copy_register_class
    )
    ctx.outermost_loops = outermost_loops(loop_info.root)
    ctx.value_order = _value_order(function)
    _prepare_loop_costs(ctx, pressure)
    if ctx.keep_long_recreations or "keep-addresses" in ctx.experiments:
        _prepare_address_recreations(ctx, function)
    _call_reloads(am.get_analysis(analyses.dominators), ctx, function)
    _coalesce_spill_slots(ctx, function)

    entry = function.entry()
    edges: list[BlockEdge] = []
    side_exits = ctx.side_exit_homes or "homes-side-exits" in ctx.experiments
    joins = _hammock_joins(entry, am.get_analysis(analyses.dominators), side_exits)
    for block in _cfg_rpo(entry):
        next_uses = ctx.flow.cursor(block)

        entry_state = _entry_state(ctx, block, next_uses)
        ctx.entry_states[block] = entry_state
        if DEBUG:
            print(f"Entry state {get_value_name(block)}: {entry_state.describe()}")
        # Record each edge once, when both endpoint assignments are known.
        # Emit transfers after unused loop register obligations are removed.
        for edge in block.ins:
            if edge.source in ctx.allocated_blocks:
                edges.append(edge)

        state = _seed_state(ctx, block, entry_state, next_uses)
        _allocate_block(ctx, state, block)
        live_out = ctx.liveness[block].live_out
        assert all(value in live_out for value in state.register), (
            f"a register holds a value that dies in {get_value_name(block)}"
        )
        _coalesce_header_registers(ctx, state, block)

        exit_state = _snapshot(state)
        ctx.exit_states[block] = exit_state
        _record_join_preferences(ctx, block, joins, side_exits)
        if DEBUG:
            print(f"Exit state {get_value_name(block)}: {exit_state.describe()}")
        for edge in block.outs:
            if edge.dest in ctx.allocated_blocks:
                edges.append(edge)

    _keep_unused_loop_values_in_memory(ctx)
    for edge in edges:
        _reconcile_from(ctx, edge)
    ctx.successor_reads.clear()

    # Last, so that every eviction point is on record before the stores that
    # have to reach them are placed.
    _emit_deferred_spills(ctx, function, am=am)
    _check_demoted_arguments(ctx)
    for block, parameters in ctx.boundary_parameters.items():
        for value, parameter in parameters.items():
            if value not in ctx.entry_states[block].register:
                assert not parameter.uses
                remove_block_argument(parameter)
    _simplify_boundary_parameters(ctx)
    # Before the folds: a restore read once more than by the store that goes
    # may fold into that reader.
    slots = set(ctx.spill_infos.values())
    remove_filled_stores(function, slots, ctx.classify)
    # After the stores that repeat what the slot holds: a store at the
    # definition that one of those repeated becomes live then, and the
    # repeated one goes rather than it.
    if slots and ctx.stack_references is not None:
        remove_dead_slot_stores(
            function, slots, ctx.classify, ctx.stack_references(function)
        )
    _fold_allocated_reloads(ctx, function)
    # Allocation leaves values nobody reads: a preservation chain a later
    # spill made unnecessary, a definition every use of which got its own
    # rematerialization, and block arguments that SSA reconstruction for
    # restored values created and the block then evicted before reading -- a
    # loop header's back edge recreating a constant for an argument it
    # overwrites at once (patternCompare) -- together with whatever only fed
    # them.
    remove_dead_code(function)
    if _fold_allocated_constants(ctx, function):
        remove_dead_code(function)
