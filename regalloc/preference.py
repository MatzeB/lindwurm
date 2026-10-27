"""Constraint feasibility and preference assignment for the two-phase allocator.

Spilling must make each instruction and block boundary feasible before this
module assigns registers. Assignment emits explicit SSA copies and parallel
transfers, but never chooses a value to spill for register pressure. A parallel
copy cycle may use a temporary stack slot. See doc/regalloc_two_phase.md.
"""

from __future__ import annotations

from collections.abc import Callable, Hashable
from dataclasses import dataclass, field

from ir.ir import TERMINATOR, Block, BlockEdgeOperand, Operation, OpOperand, Value
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
    clobbered_register_units,
    operand_constraints,
    stand_in_type,
)
from mir.register import Register
from mir.registers import assigned_register

from .affinities import affinity_costs
from .constraints import assign, locations, tracked
from .liveness import compute_liveness
from .matching import Costs, minimum_cost_match
from .order import allocation_frequencies, preference_block_order
from .regalloc import RegAllocContext
from .transfers import Move, TransferQueue

type Key = Hashable
type Choices = dict[Key, tuple[Register, ...]]
type Preferences = dict[Key, Register]


def match(
    choices: Choices,
    preferences: Preferences | None = None,
    costs: Costs | None = None,
    *,
    failure: set[Key] | None = None,
) -> dict[Key, Register] | None:
    """Find a feasible matching, minimizing costs when preferences are supplied.

    This targets scalar allocation units: distinct candidate registers must
    have disjoint units or alias one physical location. Packed subregister
    allocation is not supported. Unweighted matching can report the deficient
    set of roles reached by its failed augmenting search. Disjoint register
    banks cannot enter the same witness; overlapping operand subclasses can.
    """
    if failure is not None:
        failure.clear()
        assert not preferences and not costs, "failure witnesses require plain matching"
    preferences = preferences or {}
    if preferences or costs:
        weighted = {
            key: {
                reg: (costs or {}).get(key, {}).get(reg, 0.0)
                + float(key in preferences and reg is not preferences[key])
                for reg in allowed
            }
            for key, allowed in choices.items()
        }
        return minimum_cost_match(choices, weighted)
    result: dict[Key, Register] = {}

    def place(key: Key, seen: set[Key]) -> bool:
        if key in seen:
            return False
        seen.add(key)
        candidates = sorted(
            choices[key], key=lambda reg: reg is not preferences.get(key)
        )
        for occupied in (False, True):
            for reg in candidates:
                previous = result.get(key)
                if (
                    previous is not None
                    and previous.register_units & reg.register_units
                ):
                    continue
                conflicts = [
                    other
                    for other, assigned in result.items()
                    if other != key and assigned.register_units & reg.register_units
                ]
                if bool(conflicts) != occupied:
                    continue
                if not conflicts:
                    result[key] = reg
                    return True
                # x86's whole GPR/XMM locations have no partial packing.
                assert len(conflicts) == 1, "overlapping allocation units"
                other = conflicts[0]
                if place(other, seen):
                    result[key] = reg
                    return True
        return False

    for key in sorted(choices, key=lambda key: len(choices[key])):
        seen: set[Key] = set()
        if not place(key, seen):
            if failure is not None:
                failure.update(seen)
            return None
    return result


@dataclass(slots=True)
class InstructionAssignment:
    before: dict[Key, Register]
    after: dict[Key, Register]
    sources: dict[Key, Value] = field(repr=False)
    reads: dict[OpOperand, Key] = field(repr=False)
    through: tuple[Value, ...] = field(repr=False)


def instruction_assignment(
    ctx: RegAllocContext,
    operation: Operation,
    live_after: dict[Value, None],
    preferences: Preferences | None = None,
    result_costs: Costs | None = None,
    *,
    failure: set[Value] | None = None,
) -> InstructionAssignment | None:
    """Find feasible read and write locations without changing the MIR.

    Live-through values avoid clobbers and all outputs. A tied input that also
    lives through receives its own read copy. Fixed reads may likewise need a
    duplicate. Unused outputs still occupy locations at the write boundary.
    A failure witness reports only live-through values implicated in the
    failed matching: spilling a mandatory read or this instruction's own
    output cannot remove that role. An empty witness denotes a hard conflict.
    """
    if failure is not None:
        failure.clear()
        assert not preferences and not result_costs
    through = tuple(
        value
        for value in live_after
        if value not in operation.results and tracked(ctx, value)
    )
    forbidden = clobbered_register_units(operation)
    choices: Choices = {
        value: tuple(
            reg for reg in locations(ctx, value) if not reg.register_units & forbidden
        )
        for value in through
    }
    # ABI exit operands are read after the terminator. Put them in their
    # required locations now, so restoring a callee-save cannot overwrite an
    # indirect tail-call target or another terminator input later on.
    if operation.has_trait(TERMINATOR):
        for edge in operation.block.outs:
            if edge.dest.operations or edge.dest.outs:
                continue
            for argument, operand in zip(
                edge.dest.arguments, edge.operands, strict=True
            ):
                constraint = argument.type
                value = operand.value
                if isinstance(constraint, FixedRegisterResult) and value in choices:
                    choices[value] = tuple(
                        reg for reg in choices[value] if reg is constraint.register
                    )
    sources: dict[Key, Value] = {value: value for value in through}
    reads: dict[OpOperand, Key] = {}
    constraints = operand_constraints(operation)
    for operand, constraint in zip(operation.operands, constraints, strict=True):
        value = operand.value
        if not isinstance(constraint, (FixedRegisterOperand, RegisterClassOperand)):
            continue
        tied = (
            constraint.tied_to if isinstance(constraint, RegisterClassOperand) else None
        )
        if not tracked(ctx, value) and not (is_arbitrary(value) and tied is not None):
            continue
        key: Key = value
        allowed = locations(ctx, value)
        if isinstance(constraint, FixedRegisterOperand):
            allowed = (constraint.expected_register,)
            if ctx.copy_register_class(value) is not None:
                key = (value, constraint.expected_register)
        else:
            allowed = tuple(reg for reg in allowed if reg in constraint.register_class)
        if tied is not None:
            result = operation.results[tied]
            allowed = tuple(
                reg for reg in allowed if reg in locations(ctx, result, definition=True)
            )
            if value in through:
                key = (value, operand.number)
            # The tied write must not collide with another fixed output.
            other_outputs = 0
            for other in operation.results:
                if other is not result and isinstance(other.type, FixedRegisterResult):
                    other_outputs |= other.type.register.register_units
            allowed = tuple(
                reg for reg in allowed if not reg.register_units & other_outputs
            )
        if key in choices:
            allowed = tuple(reg for reg in choices[key] if reg in allowed)
        choices[key] = allowed
        sources[key] = value
        reads[operand] = key

    if preferences is not None:
        preferences = dict(preferences)
        for key, source in sources.items():
            if source in preferences:
                preferences[key] = preferences[source]
    tied_costs: Costs = {}
    for result in operation.results:
        ty = result.type
        if isinstance(ty, RegisterClassResult) and ty.tied_to is not None:
            key = reads.get(operation.operands[ty.tied_to])
            if key is not None and result_costs and result in result_costs:
                tied_costs[key] = result_costs[result]
    failed_roles: set[Key] | None = set() if failure is not None else None
    before = match(choices, preferences, tied_costs, failure=failed_roles)
    if before is None:
        if failure is not None:
            assert failed_roles is not None
            failure.update(value for value in through if value in failed_roles)
        return None
    outputs: Choices = {value: (before[value],) for value in through}
    for result in operation.results:
        if not tracked(ctx, result):
            continue
        constraint = result.type
        if (
            isinstance(constraint, RegisterClassResult)
            and constraint.tied_to is not None
        ):
            operand = operation.operands[constraint.tied_to]
            outputs[result] = (before[reads[operand]],)
        else:
            outputs[result] = locations(ctx, result, definition=True)
    after = match(outputs, preferences, result_costs, failure=failed_roles)
    if after is None:
        if failure is not None:
            assert failed_roles is not None
            failure.update(value for value in through if value in failed_roles)
        return None
    return InstructionAssignment(before, after, sources, reads, through)


def preferred_instruction_assignment(
    ctx: RegAllocContext,
    operation: Operation,
    live_after: dict[Value, None],
    preferences: Preferences,
    result_costs: Costs | None = None,
) -> InstructionAssignment:
    """Choose the cheaper feasible orientation using the target legality hook."""
    plan = instruction_assignment(ctx, operation, live_after, preferences, result_costs)
    if plan is None:
        # Read locations and untied outputs are matched separately. A soft
        # preference can consume the only domain of an output; retain the
        # feasible orientation/domain choice checked by pressure reduction.
        plan = instruction_assignment(ctx, operation, live_after)
    # Only tied outputs benefit from choosing a different destructive input.
    # Some target compare hooks additionally require invertible flag users;
    # probing those has no assignment benefit and needlessly changes users.
    tied = any(
        isinstance(result.type, RegisterClassResult) and result.type.tied_to is not None
        for result in operation.results
    )

    def cost(candidate: InstructionAssignment) -> float:
        return sum(
            candidate.before[key] is not preferences.get(source)
            for key, source in candidate.sources.items()
            if not is_arbitrary(source)
        ) + sum(
            (result_costs or {}).get(result, {}).get(reg, 0.0)
            for result, reg in candidate.after.items()
            if result in operation.results
        )

    # The cheapest of the orientations the target allows.
    chosen = None
    for commutation in ctx.can_commute(operation) if tied else ():
        commutation.commute(operation)
        try:
            alternate = instruction_assignment(
                ctx, operation, live_after, preferences, result_costs
            )
        finally:
            commutation.commute(operation)
        if alternate is not None and (plan is None or cost(alternate) < cost(plan)):
            chosen, plan = commutation, alternate
    if chosen is not None:
        chosen.commute(operation)
    assert plan is not None, "spill phase left an infeasible instruction"
    return plan


def live_points(
    ctx: RegAllocContext, function: MIFunction
) -> tuple[dict[Block, dict[Value, None]], dict[Operation, dict[Value, None]]]:
    """Live sets at entries and immediately after instructions, in stable order."""
    liveness = compute_liveness(ctx.unallocatable_modeled, function)
    entries: dict[Block, dict[Value, None]] = {}
    after: dict[Operation, dict[Value, None]] = {}
    for block in function.blocks:
        live = {
            value: None for value in liveness[block].live_out if tracked(ctx, value)
        }
        for operation in reversed(block.operations):
            after[operation] = dict(live)
            for result in operation.results:
                live.pop(result, None)
            for operand in operation.operands:
                if tracked(ctx, operand.value):
                    live[operand.value] = None
        entries[block] = live
    return entries, after


def localize_live_ins(ctx: RegAllocContext, function: MIFunction) -> None:
    """Expose live-throughs as parameters so blocks may choose independent registers."""
    liveness = compute_liveness(ctx.unallocatable_modeled, function)
    parameters: dict[Block, dict[Value, Value]] = {}
    for block in function.blocks:
        local: dict[Value, Value] = {}
        parameters[block] = local
        for value in liveness[block].live_in:
            if not tracked(ctx, value):
                continue
            cls = ctx.copy_register_class(value)
            if cls is None:
                constraint = value.type
                assert isinstance(constraint, FixedRegisterResult)
                ty = FixedRegisterResult(
                    constraint.register, constraint.subregister_index
                )
            else:
                ty = stand_in_type(value, cls)
            local[value] = block.add_argument(ty)
    for block in function.blocks:
        local = parameters[block]
        for operation in block.operations:
            for operand in operation.operands:
                replacement = local.get(operand.value)
                if replacement is not None:
                    operand.set(replacement)
        for edge in block.outs:
            for operand in edge.operands:
                replacement = local.get(operand.value)
                if replacement is not None:
                    operand.set(replacement)
    for block in function.blocks:
        for edge in block.ins:
            for value in parameters[block]:
                edge.add_operand(parameters[edge.source].get(value, value))


def allocate_preferences(
    ctx: RegAllocContext,
    function: MIFunction,
    edge_insertion_point: Callable[[BlockEdgeOperand], Operation],
) -> None:
    transfers = TransferQueue()
    localize_live_ins(ctx, function)
    entries, after = live_points(ctx, function)
    frequencies = allocation_frequencies(function)
    domains: dict[Value, tuple[Register, ...]] = {
        value: locations(ctx, value, definition=True)
        for block in function.blocks
        for value in (
            *block.arguments,
            *(r for op in block.operations for r in op.results),
        )
        if tracked(ctx, value)
    }
    future_costs = affinity_costs(function, after, frequencies, domains)
    for block in preference_block_order(function, frequencies.frequencies):
        current: dict[Value, Value] = {}
        choices: Choices = {
            value: locations(ctx, value, definition=True) for value in entries[block]
        }
        entry_costs: Costs = {
            value: dict(future_costs.get(value, {})) for value in choices
        }
        for argument in block.arguments:
            if not tracked(ctx, argument):
                continue
            for edge in block.ins:
                reg = assigned_register(edge.operands[argument.number].value)
                probabilities = frequencies.branches.probabilities.get(edge.source, ())
                if reg is not None and probabilities and argument in choices:
                    weight = (
                        frequencies.bounded_weight(edge.source)
                        * probabilities[edge.source.outs.index(edge)]
                    )
                    for candidate in choices[argument]:
                        if candidate is not reg:
                            entry_costs[argument][candidate] = (
                                entry_costs[argument].get(candidate, 0.0) + weight
                            )
        allocation = match(choices, costs=entry_costs)
        assert allocation is not None, "spill phase left an infeasible block entry"
        for argument in block.arguments:
            if tracked(ctx, argument):
                assign(
                    argument,
                    allocation.get(
                        argument, locations(ctx, argument, definition=True)[0]
                    ),
                )
                current[argument] = argument
        for operation in list(block.operations):
            preferences: Preferences = {
                value: reg
                for value, actual in current.items()
                if (reg := assigned_register(actual)) is not None
            }
            plan = preferred_instruction_assignment(
                ctx,
                operation,
                after[operation],
                preferences,
                {
                    result: {
                        reg: cost / max(frequencies.bounded_weight(block), 1e-9)
                        for reg, cost in future_costs.get(result, {}).items()
                    }
                    for result in operation.results
                    if result in future_costs
                },
            )
            moves = [
                Move(key, current.get(source, source), plan.before[key])
                for key, source in plan.sources.items()
            ]
            moved = transfers.add(ctx, operation, moves)
            for operand, key in plan.reads.items():
                operand.set(moved[key])
            current = {value: moved[value] for value in plan.through}
            for result in operation.results:
                if tracked(ctx, result):
                    assign(result, plan.after[result])
                    if result in after[operation]:
                        current[result] = result
        for edge in block.outs:
            for operand in edge.operands:
                if operand.value in current:
                    operand.set(current[operand.value])
    # All block assignments are now known, including backedge destinations.
    edges = [edge for block in function.blocks for edge in block.outs]
    for edge in edges:
        moves = [
            Move(operand, operand.value, reg)
            for argument, operand in zip(
                edge.dest.arguments, edge.operands, strict=True
            )
            if tracked(ctx, argument)
            and not is_arbitrary(operand.value)
            and (reg := assigned_register(argument)) is not None
        ]
        if not moves:
            continue
        if all(assigned_register(move.source) is move.destination for move in moves):
            continue
        at = edge_insertion_point(edge.operands[0])
        reserved = 0
        for operand in at.operands:
            reg = assigned_register(operand.value)
            if reg is not None:
                reserved |= reg.register_units
        moved = transfers.add(ctx, at, moves, reserved)
        for move in moves:
            operand = move.key
            assert isinstance(operand, BlockEdgeOperand)
            operand.set(moved[operand])

    _, allocated_after = live_points(ctx, function)
    transfers.lower(ctx, function, allocated_after)
