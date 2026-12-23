"""Deferred spill placement: one store per evicted value, at its definition,
at a block top that dominates every point that needs the slot, or at each
of those points, whichever runs least (`_emit_deferred_spills()`).

Runs once every eviction point and every edge that needs a slot is on
record: after the walk over the blocks and after edge reconciliation
(regalloc/reconcile.py), which records the edges it leaves to placement.
Requires the entry states, which say where a slot is filled already."""

from __future__ import annotations

from graph.dominance import DominatorTree
from ir.ir import (
    Block,
    Operation,
    Value,
    value_block,
)
from mir import analyses
from mir.mifunction import (
    MIFunction,
    get_value_name,
)
from mir.mioperation import (
    ControlFlowShape,
    MIOperationName,
)
from passes.analysis import AnalysisManager

from .context import (
    AllocState,
    RegAllocContext,
    RegAllocState,
    SpillPoint,
    _top_of,
)
from .costs import (
    _weight,
)
from .reconcile import _check_shared_branch_store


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
