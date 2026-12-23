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
registers. See doc/regalloc.md."""

from __future__ import annotations

from bisect import bisect_left
from copy import copy
from itertools import chain

from analysis.register_pressure import (
    PressureBank,
    compute_register_pressure,
)
from graph.dominance import DominatorTree
from graph.loops import Loop, outermost_loops
from ir.ir import (
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
    value_block,
)
from ir.mutate import (
    remove_block_argument,
    replace_block_arguments,
    replace_uses_with,
)
from mir import analyses
from mir.arbitrary import is_arbitrary
from mir.dead_code import remove_dead_code
from mir.infinite_loops import never_reached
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
    RegisterUnits,
    assigned_register,
    step_backward,
)
from mir.returns_twice import is_abnormal_edge
from passes.analysis import AnalysisManager

from .calls import (
    _call_reloads,
    _prepare_address_recreations,
)
from .context import (
    DEBUG,
    AllocState,
    RegAllocContext,
    RegAllocState,
    SpillPoint,
    _available,
    _block_arguments,
    _cfg_rpo,
    _is_rematerializable,
    _next_use_distance,
    _origin,
    _stand_in,
    _top_of,
    get_register,
)
from .costs import (
    _edge_weight,
    _prepare_loop_costs,
    _weight,
)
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
from .reconcile import _check_shared_branch_store, _emit_restore, _reconcile_from
from .state import (
    _assign_register,
    _free_register,
    _spill_value,
)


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


def _after_definition(value: Value) -> Operation:
    """The operation to insert in front of to land just after `value` is defined.

    A block argument is defined by the block itself, so its store goes at the
    top; anything else is defined by an operation and goes right behind it.
    Behind a terminator, which defines results only for its first edge, such
    as the call of an invoke, is the top of that edge's block: split critical
    edges make it the only way in.
    """
    if isinstance(value.owner, Block):
        return _top_of(value.owner)
    assert isinstance(value.owner, Operation)
    operation = value.owner
    block = operation.block
    operations = block.operations
    index = operations.index(operation) + 1
    if index < len(operations):
        return operations[index]
    # Inline assembly that may jump has its results on every edge, which
    # selection passes straight on into its successors' arguments.
    name = operation.name
    assert not (
        isinstance(name, MIOperationName)
        and name.control_flow is ControlFlowShape.ASM_GOTO
        and len(block.outs) > 1
    ), f"{value} would be stored behind the asm goto of {get_value_name(block)}"
    successor = block.outs[0].dest
    assert len(successor.ins) == 1, (
        f"{value} is defined by the terminator of "
        f"{get_value_name(block)}, "
        f"and {get_value_name(successor)} has other predecessors"
    )
    return _top_of(successor)


def _dominating_top(
    ctx: RegAllocContext,
    dominators: DominatorTree[Block],
    value: Value,
    needs: list[SpillPoint],
) -> tuple[Operation, float, Value] | None:
    """The least frequent block top that serves every point in `needs`.

    Such a block dominates all of them, lies below the definition, and has
    `value` in its register on entry, which the recorded entry state proves
    for every path into it: a store at its top reads the right bits. Walk the
    dominator tree from the points' nearest common dominator up to the
    definition's block, preferring the deepest block among equally frequent
    ones.
    """
    definition = value_block(value)
    block = needs[0].block
    for need in needs[1:]:
        block = dominators.nearest_common_dominator(block, need.block)
    best: tuple[Operation, float, Value] | None = None
    while block is not definition:
        state = ctx.entry_states.get(block)
        if (
            state is not None
            and value in state.register
            and value not in state.in_memory
            and (best is None or _weight(ctx, block) < best[1])
        ):
            best = (_top_of(block), _weight(ctx, block), state.representative(value))
        parent = dominators.immediate_dominator(block)
        if parent is None:
            break
        block = parent
    return best


def _first_needs(
    dominators: DominatorTree[Block], needs: list[SpillPoint]
) -> list[SpillPoint]:
    """The needs whose block no other need's block strictly dominates: a store
    at the dominating one has filled the slot on every path to the others."""
    return [
        need
        for need in needs
        if not any(
            dominators.strictly_dominates(other.block, need.block) for other in needs
        )
    ]


def _emit_deferred_spills(
    ctx: RegAllocContext,
    function: MIFunction,
    *,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """Fill the slot of every value that was evicted, now that all points known.

    The definition and recorded eviction points each retain a valid SSA
    representative and its physical location. Arbitrary intervening positions need
    a separate proof of register availability, even though the SSA definition
    dominates them.
    Whatever point it takes, the store has to come before every eviction
    point and before every edge that displaced the value at a boundary while
    it was still in its register: those are all the places its slot is first
    needed. The least frequent of these serves:

    - The one eviction point, when that is all there is. Nothing else reaches
      the slot, so the store belongs where the need arose -- often a path that
      is taken rarely, such as the call a value happens to cross.
    - A store at each eviction point and recorded edge, when there are
      several: the cases of a dispatch that each evict the value.
    - For a value only boundaries displaced, the edges into those boundaries
      that still had it in its register, which reconcile_edge() recorded.
      Every path to where it is expected in memory crosses one of them: back
      edges have it in memory already. A store on each of them serves when
      together they run less often than the other choices -- the entry of a
      loop only some calls reach, for a callee-saved register the loop needs.
    - A store at each eviction point and recorded edge together, when a
      value has both, leaving out those another of them dominates
      (_first_needs()). A value evicted on a rare path that boundaries also
      displace elsewhere otherwise has only the definition left, a store on
      every path; this choice loses ties against the definition, though,
      since stores on branches that are not exclusive could each run.
    - The top of a block below the definition that dominates all of them,
      where the value is still in its register (_dominating_top()). Early
      exits then need no store, and so no frame: the entry keeps a value that
      only the paths past them spill in its register.
    - The definition, which dominates every point.

    On ties the later point wins, which leaves the earlier paths alone.

    An eviction point whose block `_keep_unused_loop_values_in_memory()`
    later took to memory has no register to store from. Where every edge
    into that block brings the slot filled, from a predecessor that has the
    value in memory or across an edge need of its own, the point needs no
    store and drops out (`_entered_filled()`), and the stores below the
    definition remain choices, then only where strictly cheaper. Otherwise
    only the definition and the dominating top remain: Lua's dispatch
    stored its frame base every round that way, for handlers that call.
    """
    dominators = (am or AnalysisManager(function)).get_analysis(analyses.dominators)
    # Sorted, because `displaced` is a set of values: iterating it directly would
    # emit these in a different order from one run to the next.
    displaced_only = sorted(
        (
            value
            for value in ctx.displaced
            if value not in ctx.spill_points and value not in ctx.filled_on_entry
        ),
        key=lambda value: ctx.value_order[value],
    )
    for value in [*ctx.spill_points, *displaced_only]:
        points = ctx.spill_points.get(value, [])
        edges = ctx.displaced_edges.get(value, []) if value in ctx.displaced else []
        unavailable = [
            point for point in points if not _point_available(ctx, value, point)
        ]
        if unavailable and all(
            _entered_filled(ctx, value, point.block, edges) for point in unavailable
        ):
            # Their blocks are entered with the slot filled: the needs on the
            # way in stand for them, and the store can still go where those
            # arise rather than at a block that dominates them all.
            points = [point for point in points if point not in unavailable]
            unavailable = []
            lifted = True
        else:
            lifted = False
        available_points = not unavailable
        definition = _weight(ctx, value_block(value))
        # Candidates as (weight, preference, insertion points); later
        # positions prefer lower numbers.
        choices: list[tuple[float, int, list[tuple[Operation, Value]]]] = [
            (definition, 3, [(_after_definition(value), value)])
        ]
        # A carried argument and its entering value have identical bits.
        # When slot coalescing proved that they can share a home, filling it
        # at the entering definition also serves every eviction of the
        # argument. Follow enclosing carried arguments as well: a nested
        # loop need not store an unchanged value on every outer iteration.
        entering = value
        while (carried := ctx.carried.get(entering)) is not None:
            source = carried.value
            if ctx.spill_leader.get(source, source) is not ctx.spill_leader.get(
                value, value
            ):
                break
            choices.append(
                (
                    _weight(ctx, value_block(source)),
                    3,
                    [(_after_definition(source), source)],
                )
            )
            entering = source
        if available_points and len(points) == 1 and value not in ctx.displaced:
            choices.append(
                (
                    _weight(ctx, points[0].block),
                    0,
                    [(points[0].insertion_point(), points[0].value)],
                )
            )
        if not points and edges:
            choices.append(
                (
                    sum(_weight(ctx, edge.block) for edge in edges),
                    1,
                    [(edge.insertion_point(), edge.value) for edge in edges],
                )
            )
        elif available_points and points and edges:
            # Below the definition only when strictly less frequent: the
            # factor keeps sums of rounded weights from beating it on a tie.
            first = _first_needs(dominators, [*points, *edges])
            choices.append(
                (
                    sum(_weight(ctx, need.block) for need in first) * (1 + 1e-9),
                    4,
                    [(need.insertion_point(), need.value) for need in first],
                )
            )
        elif available_points and len(points) > 1 and not edges:
            # A store where each need arises: the cases of a dispatch that
            # evict a value only some of them need otherwise pay for a store
            # in the dispatch, every round.
            choices.append(
                (
                    sum(_weight(ctx, point.block) for point in points),
                    1,
                    [(point.insertion_point(), point.value) for point in points],
                )
            )
        # Complete: a slot is first expected full after an eviction, or at a
        # boundary that displaced the value, where an edge either records
        # that it still had the register or brings it in memory already.
        needs = [*points, *edges]
        if needs:
            top = _dominating_top(ctx, dominators, value, needs)
            if top is not None:
                choices.append((top[1], 2, [(top[0], top[2])]))
        if lifted:
            # Stores below the definition and the dominating top only where
            # strictly cheaper: a split of one block's weight into the needs
            # it covers would add a store and save none.
            choices = [
                (weight * (1 + 1e-9), preference, positions)
                if preference in (0, 1, 4)
                else (weight, preference, positions)
                for weight, preference, positions in choices
            ]
        _, _, positions = min(choices, key=lambda choice: choice[:2])
        for at, representative in positions:
            block = at.block
            if len(block.outs) > 1 and at is block.operations[-1]:
                _check_shared_branch_store(ctx, block, value, value, None)
            ctx.spill(at, representative, ctx.spill_infos[value])


def _point_available(ctx: RegAllocContext, value: Value, point: SpillPoint) -> bool:
    """Whether `point`'s representative still holds `value` in a register:
    a block argument does only while its block's entry has the value in
    one, which `_keep_unused_loop_values_in_memory()` may have taken back
    after the walk recorded the point."""
    representative = point.value
    return (
        representative not in ctx.origin
        or not isinstance(representative.owner, Block)
        or value in ctx.entry_states[representative.owner].register
    )


def _entered_filled(
    ctx: RegAllocContext, value: Value, block: Block, edges: list[SpillPoint]
) -> bool:
    """Whether every edge into `block` brings `value` with its slot filled:
    from a predecessor that has it in memory, or across an edge whose need
    deferred placement serves (`edges`)."""
    needs = {need.block for need in edges}
    for edge in block.ins:
        source = edge.source
        exit_state = ctx.exit_states.get(source)
        if exit_state is None:
            return False
        if value in exit_state.in_memory or source in needs:
            continue
        return False
    return bool(block.ins)


def _snapshot(state: RegAllocState | AllocState) -> AllocState:
    """Retain both logical identities and their current SSA definitions."""
    return AllocState(
        register=dict(state.register),
        in_memory=set(state.in_memory),
        current=dict(state.current),
    )


def _fold_allocated_reloads(ctx: RegAllocContext, function: MIFunction) -> None:
    """Fold adjacent single-read restores after actual residency is known.

    The early fold keeps a restore when a later instruction reads the same
    original value. Allocation may evict that register before the later read,
    leaving this particular restore with only one user after all. No lookahead
    estimate is needed now. Restrict folds to adjacent operations, after spill
    stores and edge transfers have been emitted: nothing can overwrite the
    shared stack slot between the load and its user.

    The hook must not write a register that holds a value living on. Where
    another input of the user has the register of one of its results, that
    input dies there, and the hook hears so with the registers live after
    the user, from a walk back over its block that takes every register as
    live at the block's end: a LEA adding the restore to such an input
    becomes an addition from memory into that register (x86 `_fold_lea()`),
    as selection's LEA ends up after allocation. Elsewhere every assigned
    register counts as living on, and no input as dying, which prohibits
    reties that would require choosing registers again. Existing untied
    memory forms keep their results and assignments. Edge and multiple-user
    restores stay put.
    """
    if not ctx.local_reloads:
        return
    assigned = frozenset(
        register
        for block in function.blocks
        for value in (
            *block.arguments,
            *(result for operation in block.operations for result in operation.results),
        )
        if (register := assigned_register(value)) is not None
    )
    live_after: dict[Block, dict[Operation, RegisterUnits]] = {}
    for reloaded, slot in ctx.local_reloads.items():
        uses = reloaded.uses
        if len(uses) != 1 or not isinstance(use := uses[0], OpOperand):
            continue
        operation = use.owner
        load = reloaded.owner
        assert isinstance(load, Operation)
        if operation.block is not load.block:
            continue
        operations = operation.block.operations
        if operations[operations.index(operation) - 1] is not load:
            continue
        constraint = operand_constraints(operation)[use.number]
        if (
            not isinstance(constraint, RegisterClassOperand)
            or constraint.tied_to is not None
        ):
            continue
        dying = _inputs_dying_into_results(operation, use.number)
        living_on = assigned
        if dying:
            block = operation.block
            if block not in live_after:
                live_after[block] = _registers_live_after(block, assigned)
            units = live_after[block].get(operation)
            if units is None:
                # An earlier fold replaced the user after the walk.
                dying = frozenset()
            else:
                living_on = frozenset(
                    register for register in assigned if register.register_units & units
                )
        ctx.fold_reload(operation, use.number, slot, dying, living_on)


def _inputs_dying_into_results(operation: Operation, skip: int) -> frozenset[int]:
    """The inputs other than `skip` whose register a result of `operation`
    takes: they cannot live on past it."""
    results = {
        register
        for result in operation.results
        if (register := assigned_register(result)) is not None
    }
    return frozenset(
        index
        for index, operand in enumerate(operation.operands)
        if index != skip and assigned_register(operand.value) in results
    )


def _registers_live_after(
    block: Block, assigned: frozenset[Register]
) -> dict[Operation, RegisterUnits]:
    """The units of `assigned` live after each operation of `block`, with all
    of them live at its end."""
    live: RegisterUnits = 0
    for register in assigned:
        live |= register.register_units
    after: dict[Operation, RegisterUnits] = {}
    for operation in reversed(block.operations):
        after[operation] = live
        live = step_backward(operation, live)
    return after


def _fold_allocated_constants(ctx: RegAllocContext, function: MIFunction) -> bool:
    """Fold each rematerializable value that ended up with one untied reader
    in its block into that reader, where the target can read it from memory
    as its definition does: from the constant pool, whose contents never
    change, so the reader need not follow the definition at once. A value
    that also feeds an edge or another read keeps its register. Runs once
    dead code is gone, block arguments nothing reads included; returns
    whether anything folded (doc/regalloc.md, "Reading a constant from
    memory")."""
    folded = False
    for block in function.blocks:
        for operation in list(block.operations):
            if len(operation.results) == 0 or operation.block is not block:
                continue
            for value in operation.results:
                uses = value.uses
                if (
                    len(uses) == 1
                    and isinstance(use := uses[0], OpOperand)
                    and use.owner.block is block
                    and _is_rematerializable(value)
                ):
                    break
            else:
                continue
            reader = use.owner
            constraint = operand_constraints(reader)[use.number]
            if (
                isinstance(constraint, RegisterClassOperand)
                and constraint.tied_to is None
            ):
                folded |= ctx.fold_constant(reader, use.number, value) is not None
    return folded


def _conflict_at_definition(
    conflicts: dict[Value, ValueSet], definitions: ValueSet, live: ValueSet
) -> None:
    """Note that `definitions` are made while `live`, themselves included, are
    live. No other point needs a look: of two values live at once, one is
    defined where the other is live."""
    for value in definitions:
        others = conflicts[value]
        others.update(live)
        others.discard(value)
    for value in live:
        conflicts[value].update(definitions)
        conflicts[value].discard(value)


def _coalesce_spill_slots(ctx: RegAllocContext, function: MIFunction) -> None:
    """Share slots across phi transfers only for noninterfering live ranges.

    Include definitions as well as reads: even a result unused locally can
    overwrite a slot when its deferred store is placed at the definition.
    Check every member when merging groups, not only the endpoints of an edge.
    This does not coalesce registers or change which values are spilled.
    """
    # A carried argument goes first into the slot of the value it stands in
    # for: it is the same bits, and the slot is filled before the loop.
    pairs: list[tuple[Value, Value]] = [
        (carried.value, argument) for argument, carried in ctx.carried.items()
    ]
    for block in function.blocks:
        for edge in block.outs:
            for operand, argument in zip(
                edge.operands, edge.dest.arguments, strict=True
            ):
                source = operand.value
                if (
                    source is not argument
                    and argument not in ctx.carried
                    and isinstance(source.type, RegisterClassResult)
                    and isinstance(argument.type, RegisterClassResult)
                    and source.type.register_class is argument.type.register_class
                    and not _is_rematerializable(source)
                ):
                    pairs.append((source, argument))
    candidates = {value for pair in pairs for value in pair}
    conflicts: dict[Value, ValueSet] = {value: set() for value in candidates}
    for block in function.blocks:
        live = ctx.liveness[block].live_out.keys() & candidates
        for operation in reversed(block.operations):
            if definitions := candidates.intersection(operation.results):
                live.update(definitions)
                _conflict_at_definition(conflicts, definitions, live)
                live.difference_update(definitions)
            live.update(
                operand.value
                for operand in operation.operands
                if operand.value in candidates
            )
        if definitions := candidates.intersection(block.arguments):
            live.update(definitions)
            _conflict_at_definition(conflicts, definitions, live)
    for argument, carried in ctx.carried.items():
        conflicts[argument].discard(carried.value)
        conflicts[carried.value].discard(argument)

    groups = {value: {value} for value in candidates}
    leaders = {value: value for value in candidates}
    for first, second in pairs:
        left, right = leaders[first], leaders[second]
        if left is right or any(
            conflicts[value] & groups[right] for value in groups[left]
        ):
            continue
        for value in groups[right]:
            leaders[value] = left
        groups[left].update(groups.pop(right))
    ctx.spill_leader = leaders
    # Members in the order of `pairs`, not of the sets: _stack_object() makes
    # the slot of the first largest member.
    spill_groups: dict[Value, list[Value]] = {}
    for value in dict.fromkeys(value for pair in pairs for value in pair):
        leader = leaders[value]
        if len(groups[leader]) > 1:
            spill_groups.setdefault(leader, []).append(value)
    ctx.spill_groups = spill_groups


def _value_order(function: MIFunction) -> dict[Value, int]:
    """Number every value by where it appears, for use as a tiebreak.

    Values hash by address, so ordering a set of them is not reproducible from
    one run to the next. Any decision that would otherwise come down to set
    iteration order sorts by this instead.
    """
    order: dict[Value, int] = {}
    for block in function.blocks:
        for argument in block.arguments:
            order[argument] = len(order)
        for operation in block.operations:
            for result in operation.results:
                order[result] = len(order)
    return order


def _simplify_boundary_parameters(ctx: RegAllocContext) -> None:
    """Remove trivial allocator arguments after all incoming edges are wired.

    A parameter whose incoming values other than itself are one value is
    replaced by it, and the parameters its uses on edges feed are looked at
    again, the last fed first. The replacements are worked out from
    summaries and made at the end (replace_block_arguments()): the incoming
    values of each parameter with their numbers of edges, and the
    parameters each one feeds, by its last use in its use list. Done on the
    IR, a block many calls unwind to, with a chain of parameters replaced
    from its end, would be looked at again for each use moved, its edges
    searched each time, and each replacement would move all uses gathered
    so far.
    """
    pending = [
        parameter
        for block, values in ctx.boundary_parameters.items()
        for value, parameter in values.items()
        if value in ctx.entry_states[block].register
    ]
    parameters = set(pending)
    incoming: dict[Value, dict[Value, int]] = {}
    feeds: dict[Value, dict[Value, int]] = {}
    for parameter in pending:
        block = parameter.owner
        assert isinstance(block, Block)
        counts: dict[Value, int] = {}
        for edge in block.ins:
            value = edge.operands[parameter.number].value
            if value is not parameter:
                counts[value] = counts.get(value, 0) + 1
        incoming[parameter] = counts
        fed: dict[Value, int] = {}
        for use in parameter.uses:
            if isinstance(use, BlockEdgeOperand):
                other = use.owner.dest.arguments[use.number]
                if other in parameters:
                    fed[other] = fed.pop(other, 0) + 1
        feeds[parameter] = fed
    # Popping a parameter whose incoming values did not change since it was
    # last looked at finds what it found then: several values.
    changed = set(parameters)
    steps: list[tuple[Value, Value]] = []
    while pending:
        parameter = pending.pop()
        if parameter not in changed or parameter not in parameters:
            continue
        changed.remove(parameter)
        counts = incoming[parameter]
        if len(counts) != 1:
            continue
        (replacement,) = counts
        fed = feeds.pop(parameter)
        for other, count in fed.items():
            if other not in parameters:
                continue
            pending.append(other)
            changed.add(other)
            if other is parameter:
                continue
            other_counts = incoming[other]
            left = other_counts.pop(parameter) - count
            if left:
                other_counts[parameter] = left
            if replacement is not other:
                other_counts[replacement] = other_counts.get(replacement, 0) + count
        into = feeds.get(replacement)
        if into is not None:
            # The uses of the parameter go after those of its replacement.
            # Those feeding parameters already replaced stay behind, or a
            # chain would carry them along to its end.
            for other, count in fed.items():
                if (
                    other in parameters
                    and other is not parameter
                    and other is not replacement
                ):
                    into[other] = into.pop(other, 0) + count
        steps.append((parameter, replacement))
        parameters.remove(parameter)
        del incoming[parameter]
    replace_block_arguments(steps)


def _keep_unused_loop_values_in_memory(ctx: RegAllocContext) -> None:
    """Drop register obligations for spilled values not read inside a loop.

    Run before edge transfers are emitted, when all local spills are known.
    Allocation may have reserved their registers, but no instruction in the
    loop depends on their contents. The deferred store must dominate every
    loop path, and reconciliation restores them on the way to an outside use.
    """
    assert ctx.flow is not None
    root = ctx.flow.loops.root
    demoted = set(ctx.demoted_arguments)
    spilled = ctx.spill_infos.keys() - demoted
    if len(ctx.loop_members) == 1 or not spilled:
        return
    reads = {
        block: {
            _origin(ctx, operand.value)
            for operation in block.operations
            for operand in operation.operands
        }
        | {
            _origin(ctx, operand.value)
            for edge in block.outs
            for operand in edge.operands
        }
        | {
            _origin(ctx, transfer.source)
            for edge in block.outs
            for transfer in ctx.pending_transfers.get(edge, ())
        }
        for block in ctx.entry_states
    }
    # Nested loops share the read and register sites. The register index
    # starts with every obligation. An outer loop can drop one, and forget
    # checks the current boundary states before changing them.
    read_sites: dict[Value, list[int]] = {}
    register_sites: dict[Value, list[int]] = {}
    for index, block in enumerate(ctx.loop_members[root]):
        if ctx.flow.loops.node2loop[block] is root:
            continue
        for value in reads[block] & spilled:
            read_sites.setdefault(value, []).append(index)
        entry = ctx.entry_states[block].register
        exit_registers = ctx.exit_states[block].register
        for value in entry.keys() | exit_registers.keys():
            if value in spilled:
                register_sites.setdefault(value, []).append(index)
    propagated: list[tuple[Block, Value]] = []
    # Count unresolved predecessors only for joins with a register to drop.
    # An absent value can never acquire a slot during this walk.
    blocked: dict[Block, dict[Value, int]] = {}

    def forget(block: Block, value: Value) -> bool:
        entry = ctx.entry_states[block]
        exit_state = ctx.exit_states[block]
        exited = value in exit_state.register
        entered = value in entry.register
        if entered:
            del entry.register[value]
            entry.in_memory.add(value)
        if exited:
            del exit_state.register[value]
            exit_state.in_memory.add(value)
        if entered or exited:
            for edge in block.outs:
                waiting = blocked.get(edge.dest)
                if exited and waiting is not None and waiting.get(value, 0) > 0:
                    waiting[value] -= 1
                propagated.append((edge.dest, value))
        return entered or exited

    pending = [root]
    while pending:
        loop = pending.pop()
        pending.extend(member for member in loop.members if isinstance(member, Loop))
        if loop.depth == 0:
            continue
        members = ctx.loop_members[loop]
        entry_weight = None
        # Visit only actual register obligations. Other blocks cannot change
        # for this value, and may pass thousands of unrelated spill slots.
        for value in ctx.spill_infos:
            retaining = register_sites.get(value)
            if retaining is None or value_block(value) in members:
                continue
            start = bisect_left(retaining, members.start)
            stop = bisect_left(retaining, members.stop, lo=start)
            if start == stop:
                continue
            sites = read_sites.get(value)
            if sites is not None and members.has_occurrence(sites):
                continue
            if not any(value in ctx.exit_states[block].in_memory for block in members):
                continue
            points = [
                point
                for point in ctx.spill_points.get(value, [])
                if point.block in members
            ]
            if points:
                if entry_weight is None:
                    entry_weight = sum(
                        _edge_weight(ctx, edge)
                        for member in members
                        for edge in member.ins
                        if edge.source not in members
                    )
                if sum(_weight(ctx, point.block) for point in points) < entry_weight:
                    # Only evicted on paths rarer than the loop's entry.
                    continue
            if stop - start == members.stop - members.start and all(
                value in ctx.entry_states[block].register
                and value in ctx.exit_states[block].register
                for block in members
            ):
                # Nothing in this loop took its register, so there is nothing
                # to restore on the back edges, and forgetting it would only
                # add a reload after the loop.
                continue
            changed = False
            for index in range(start, stop):
                changed |= forget(members.blocks[retaining[index]], value)
            if changed:
                ctx.displaced.add(value)

    # Continue through unused exit blocks so restores belong near the first
    # real use, not on the loop's conditional exit branch. Keep paths that
    # bypass the loop in registers if any predecessor still supplies one.
    # The block that reads the value gets its reload at its top when it has
    # one predecessor whose branch has another successor that does not want
    # the value in a register: the edge from that predecessor has no block
    # of its own, so the reload would otherwise sit in front of the branch,
    # where every round of a loop exited there executes it. Siblings that
    # all want it share the one reload in front of the branch as before.
    parameter_users: _ParameterUsers | None = None
    while propagated:
        block, value = propagated.pop()
        if value_block(value) is block:
            continue
        edges = block.ins
        if len(edges) == 1:
            boundary = ctx.exit_states[edges[0].source]
            if value not in boundary.in_memory or value in boundary.register:
                continue
            if value in reads[block]:
                if _sibling_edge_lacks(ctx, edges[0], value) or _sibling_needs_register(
                    ctx, edges[0], value
                ):
                    parameter_users = _restore_at_entry(
                        ctx, block, value, parameter_users
                    )
                continue
        elif edges:
            if value in reads[block] or (
                value not in ctx.entry_states[block].register
                and value not in ctx.exit_states[block].register
            ):
                continue
            waiting = blocked.setdefault(block, {})
            missing = waiting.get(value)
            if missing is None:
                missing = 0
                for edge in edges:
                    boundary = ctx.exit_states[edge.source]
                    if value in boundary.register:
                        missing += 1
                    elif value not in boundary.in_memory:
                        missing = -1
                        break
                waiting[value] = missing
            if missing:
                continue
        elif value in reads[block]:
            continue
        forget(block, value)


def _sibling_needs_register(
    ctx: RegAllocContext, edge: BlockEdge, value: Value
) -> bool:
    """Whether the register `edge.dest` expects `value` in is read by the
    terminator of `edge.source` or expected to hold another value by another
    successor: a reload into it in front of the branch would overwrite that
    (doc/regalloc.md, "Edge reconciliation")."""
    register = ctx.entry_states[edge.dest].register.get(value)
    if register is None:
        return False
    units = register.register_units
    for operand in edge.source.terminator().operands:
        if (
            isinstance(operand, OpOperand)
            and isinstance(
                operand.value.type, (FixedRegisterResult, RegisterClassResult)
            )
            and not is_arbitrary(operand.value)
            and get_register(operand.value).register_units & units
        ):
            return True
    origin = _origin(ctx, value)
    for other in edge.source.outs:
        state = ctx.entry_states.get(other.dest)
        if other is edge or state is None:
            continue
        for held, held_register in state.register.items():
            if (
                held_register.register_units & units
                and _origin(ctx, held) is not origin
            ):
                return True
    return False


def _sibling_edge_lacks(ctx: RegAllocContext, edge: BlockEdge, value: Value) -> bool:
    """Whether another edge out of `edge.source` leads to a block that does
    not expect `value` in a register."""
    return any(
        other is not edge and value not in ctx.entry_states[other.dest].register
        for other in edge.source.outs
        if other.dest in ctx.entry_states
    )


type _ParameterUsers = dict[tuple[Value, Value], list[AllocState]]


def _index_boundary_parameter_users(ctx: RegAllocContext) -> _ParameterUsers:
    """Index references by original value and its boundary parameter."""
    parameters = {
        parameter
        for originals in ctx.boundary_parameters.values()
        for parameter in originals.values()
    }
    users: _ParameterUsers = {}
    for boundary in chain(ctx.entry_states.values(), ctx.exit_states.values()):
        for original, representative in boundary.current.items():
            if representative in parameters:
                users.setdefault((original, representative), []).append(boundary)
    return users


def _restore_at_entry(
    ctx: RegAllocContext,
    block: Block,
    value: Value,
    parameter_users: _ParameterUsers | None,
) -> _ParameterUsers | None:
    """Reload `value` at the top of `block` rather than on its one incoming
    edge, which holds it only in memory.

    The block's reads were allocated against the parameter that carries the
    value in from the edge; they read the reload instead, which takes the
    parameter's register, and the parameter goes with the edge's register
    obligation. Later blocks that inherited the parameter as the value's
    representative read the reload too.
    """
    entry = ctx.entry_states[block]
    register = entry.register.get(value)
    parameter = ctx.boundary_parameters.get(block, {}).get(value)
    if register is None or parameter is None:
        return parameter_users
    if never_reached(block) and value in ctx.spill_infos:
        # The synthetic trap reads this value only to keep its unwind home
        # live. Read the slot in the trap's metadata without adding code.
        terminator = block.terminator()
        while parameter.uses:
            use = parameter.uses[0]
            assert isinstance(use, OpOperand) and use.owner is terminator
            folded = ctx.fold_reload(
                terminator, use.number, ctx.spill_infos[value], frozenset(), frozenset()
            )
            assert folded is not None
            terminator, _ = folded
        del entry.register[value]
        entry.in_memory.add(value)
        entry.current.pop(value, None)
        return parameter_users
    reloaded = _emit_restore(ctx, _top_of(block), value, register)
    _stand_in(ctx, reloaded, value)
    replace_uses_with(parameter, reloaded)
    del entry.register[value]
    entry.in_memory.add(value)
    entry.current.pop(value, None)
    if parameter_users is None:
        parameter_users = _index_boundary_parameter_users(ctx)
    # Restores only remove parameter references or replace one with a
    # reload. A trap or the entry above may have dropped an indexed one.
    for boundary in parameter_users.pop((value, parameter), ()):
        if boundary.current.get(value) is parameter:
            boundary.current[value] = reloaded
    return parameter_users


def _hammock_joins(entry: Block, dominators: DominatorTree[Block]) -> set[Block]:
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
            if len(seen) > 32 or not block.outs:
                valid = False
                break
            for edge in block.outs:
                dest = edge.dest
                if dest is join:
                    if positions[block] < positions[join]:
                        continue
                    valid = False
                    break
                if (
                    dest is head
                    or not dominators.dominates(head, dest)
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
    ctx: RegAllocContext, block: Block, joins: set[Block]
) -> None:
    """The first allocated incoming edge establishes a shared soft home.

    Later definitions consult this home before selecting their result registers,
    including non-tied instructions whose inputs die at the definition. Entry
    allocation remains authoritative if pressure prevents coalescing an edge.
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
            else:
                register = boundary.register.get(_origin(ctx, value))
            if register is not None:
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
    if "keep-addresses" in ctx.experiments:
        _prepare_address_recreations(ctx, function)
    _call_reloads(am.get_analysis(analyses.dominators), ctx, function)
    _coalesce_spill_slots(ctx, function)

    entry = function.entry()
    edges: list[BlockEdge] = []
    joins = _hammock_joins(entry, am.get_analysis(analyses.dominators))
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
        _record_join_preferences(ctx, block, joins)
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
    remove_filled_stores(function, set(ctx.spill_infos.values()), ctx.classify)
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
