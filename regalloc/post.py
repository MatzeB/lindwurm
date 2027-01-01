"""The passes around the walk over the blocks that read only the context's
results and the IR.

- `_coalesce_spill_slots()` shares slots between values that do not live
  together, by liveness from before allocation: it runs before the walk,
  after carrying loop invariants has changed the function.
- `_keep_unused_loop_values_in_memory()` drops the register obligations of
  spilled values a loop does not read (`_restore_at_entry()`): after the
  walk, when every spill is known, and before edge reconciliation
  (regalloc/reconcile.py).
- `_simplify_boundary_parameters()`, `_fold_allocated_reloads()` and
  `_fold_allocated_constants()` clean up after deferred spill placement:
  `remove_filled_stores()` (regalloc/filled_stores.py) runs before the
  reload fold, since a restore read once more than by a store that goes
  may fold into that reader, and dead code goes before the constant
  fold."""

from __future__ import annotations

from bisect import bisect_left
from itertools import chain

from graph.loops import Loop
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
    replace_block_arguments,
    replace_uses_with,
)
from mir.arbitrary import is_arbitrary
from mir.infinite_loops import never_reached
from mir.mifunction import (
    MIFunction,
)
from mir.mioperation import (
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
)
from mir.registers import (
    Register,
    RegisterUnits,
    assigned_register,
    step_backward,
)

from .context import (
    AllocState,
    RegAllocContext,
    _is_rematerializable,
    _origin,
    _stand_in,
    _top_of,
    get_register,
)
from .costs import (
    _edge_weight,
    _weight,
)
from .liveness import (
    ValueSet,
)
from .reconcile import _emit_restore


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
    whether anything folded (doc/regalloc_operations.md, "Reading a constant from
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
