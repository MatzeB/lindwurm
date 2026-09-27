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
)
from mir.registers import assigned_register
from target.registers import Register

from .liveness import compute_liveness
from .order import preference_block_order
from .regalloc import RegAllocContext

type Key = Hashable
type Choices = dict[Key, tuple[Register, ...]]
type Preferences = dict[Key, Register]


def tracked(ctx: RegAllocContext, value: Value) -> bool:
    constraint = value.type
    return not is_arbitrary(value) and (
        isinstance(constraint, RegisterClassResult)
        or (
            isinstance(constraint, FixedRegisterResult)
            and constraint.register not in ctx.unallocatable_modeled
        )
    )


def locations(
    ctx: RegAllocContext, value: Value, *, definition: bool = False
) -> tuple[Register, ...]:
    constraint = value.type
    if isinstance(constraint, FixedRegisterResult) and (
        definition or ctx.copy_register_class(value) is None
    ):
        return (constraint.register,)
    cls = ctx.copy_register_class(value)
    if cls is None:
        assert isinstance(constraint, RegisterClassResult)
        cls = constraint.register_class
    return tuple(reg for reg in cls if not reg.register_units & ctx.unallocatable_units)


def match(
    choices: Choices, preferences: Preferences | None = None
) -> dict[Key, Register] | None:
    """Deterministic augmenting-path matching; prefer free, preferred locations.

    This targets scalar allocation units: distinct candidate registers must
    have disjoint units or alias one physical location. Packed subregister
    allocation is not supported.
    """
    preferences = preferences or {}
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
        if not place(key, set()):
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
) -> InstructionAssignment | None:
    """Find feasible read and write locations without changing the MIR.

    Live-through values avoid clobbers and all outputs. A tied input that also
    lives through receives its own read copy. Fixed reads may likewise need a
    duplicate. Unused outputs still occupy locations at the write boundary.
    """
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
    before = match(choices, preferences)
    if before is None:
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
    after = match(outputs, preferences)
    if after is None:
        return None
    return InstructionAssignment(before, after, sources, reads, through)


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


def assign(value: Value, register: Register) -> None:
    constraint = value.type
    if isinstance(constraint, RegisterClassResult):
        constraint._register = register
    else:
        assert isinstance(constraint, FixedRegisterResult)
        assert constraint.register is register


@dataclass(slots=True)
class Move:
    key: Key
    source: Value = field(repr=False)
    destination: Register


def parallel_moves(
    ctx: RegAllocContext,
    before: Operation,
    moves: list[Move],
    reserved: int = 0,
) -> dict[Key, Value]:
    """Serialize a parallel copy, preserving fan-out and cyclic sources."""
    result: dict[Key, Value] = {}
    pending: list[Move] = []
    destination_units = reserved
    for move in moves:
        destination_units |= move.destination.register_units
        if (
            is_arbitrary(move.source)
            or assigned_register(move.source) is move.destination
        ):
            result[move.key] = move.source
        else:
            pending.append(move)
    while pending:
        source_units = 0
        for move in pending:
            reg = assigned_register(move.source)
            assert reg is not None
            source_units |= reg.register_units
        ready = next(
            (
                move
                for move in pending
                if not move.destination.register_units & source_units
            ),
            None,
        )
        if ready is not None:
            copied = ctx.make_copy(before, ready.source)
            assign(copied, ready.destination)
            result[ready.key] = copied
            pending.remove(ready)
            continue
        first = pending[0]
        if len(pending) == 2:
            second = pending[1]
            if (
                assigned_register(first.source) is second.destination
                and assigned_register(second.source) is first.destination
            ):
                swapped = ctx.swap(before, first.source, second.source)
                if swapped is not None:
                    for move, value in zip(pending, swapped, strict=True):
                        assign(value, move.destination)
                        result[move.key] = value
                    break
        scratch = next(
            (
                reg
                for reg in locations(ctx, first.source)
                if not reg.register_units & (source_units | destination_units)
            ),
            None,
        )
        if scratch is not None:
            saved = ctx.make_copy(before, first.source)
            assign(saved, scratch)
            old = first.source
            for move in pending:
                if move.source is old:
                    move.source = saved
            continue
        # This is a permutation temporary, not a pressure-spill decision.
        old = first.source
        slot = ctx.make_spill_slot(old)
        ctx.spill(before, old, slot)
        deferred = [move for move in pending if move.source is old]
        remaining = [move for move in pending if move.source is not old]
        result.update(parallel_moves(ctx, before, remaining, destination_units))
        for move in deferred:
            restored = ctx.reload(before, slot)
            assign(restored, move.destination)
            result[move.key] = restored
        break
    return result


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
                ty = RegisterClassResult(cls)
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
    localize_live_ins(ctx, function)
    entries, after = live_points(ctx, function)
    for block in preference_block_order(function):
        current: dict[Value, Value] = {}
        choices: Choices = {
            value: locations(ctx, value, definition=True) for value in entries[block]
        }
        preferences: Preferences = {}
        for argument in block.arguments:
            if not tracked(ctx, argument):
                continue
            votes: dict[Register, int] = {}
            for edge in block.ins:
                reg = assigned_register(edge.operands[argument.index].value)
                if reg is not None:
                    votes[reg] = votes.get(reg, 0) + 1
            if votes:
                preferences[argument] = max(votes, key=lambda reg: votes[reg])
        allocation = match(choices, preferences)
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
            preferences = {
                value: reg
                for value, actual in current.items()
                if (reg := assigned_register(actual)) is not None
            }
            plan = instruction_assignment(ctx, operation, after[operation], preferences)
            if plan is None:
                plan = instruction_assignment(ctx, operation, after[operation])
            assert plan is not None, "spill phase left an infeasible instruction"
            moves = [
                Move(key, current.get(source, source), plan.before[key])
                for key, source in plan.sources.items()
            ]
            moved = parallel_moves(ctx, operation, moves)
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
        moved = parallel_moves(ctx, at, moves, reserved)
        for move in moves:
            operand = move.key
            assert isinstance(operand, BlockEdgeOperand)
            operand.set(moved[operand])
