from __future__ import annotations

from collections import defaultdict
from collections.abc import Callable, Iterator
from dataclasses import dataclass, field

from graph.postorder import postorder
from ir.ir import (
    TERMINATOR,
    Block,
    BlockArgument,
    BlockOperand,
    Operand,
    Operation,
    OpOperand,
    OpResult,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import remove_block_argument
from mir.mifunction import SCHEDULED, MIFunction, get_value_name
from mir.mioperation import (
    MI_CLOBBERS,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperation,
    OperandConstraintType,
    RegisterClassOperand,
    RegisterClassResult,
    clobbered_register_units,
    operand_constraints,
    remap_mi_operands,
)
from mir.mistack import StackObject
from mir.mistate import StateType, type_state
from target.mutate import CommutationInfo
from target.registers import Register, RegisterClass, RegisterUnits

from .liveness import LivenessInfo, ValueSet, print_liveness

DEBUG = False

type InsertionPoint = Operation

# Stands in for "never used again in this block" when comparing next uses.
_NO_NEXT_USE = 1 << 30


def _cfg_rpo(entry: Block) -> list[Block]:
    result = postorder((entry,), successor_blocks)
    result.reverse()
    return result


@dataclass(slots=True)
class NextUseInfo:
    constraint: OperandConstraintType | None = None
    next_use_distance: int = -1
    # TODO: next use block frequency?


NextUseInfos = defaultdict[Value, NextUseInfo]


@dataclass(slots=True)
class AllocState:
    """Where each value is at a block boundary.

    A value's bits live in its own register, in its stack slot, or in both. A
    rematerializable value may be in neither because its definition is its
    recipe. Registers are keyed by the pre-regalloc value, which is also the
    value the instructions on the other side of the edge refer to, so a boundary
    register is always the one that value was assigned at its definition.
    Copies, reloads and rematerializations made inside a block are block-local.
    """

    register: dict[Value, Register] = field(default_factory=dict)
    in_memory: ValueSet = field(default_factory=set)

    def assigned_units(self) -> RegisterUnits:
        units: RegisterUnits = 0
        for register in self.register.values():
            units |= register.register_units
        return units

    def describe(self) -> str:
        parts = []
        for value, register in self.register.items():
            memory = "+mem" if value in self.in_memory else ""
            parts.append(f"{get_value_name(value)}:{register.name}{memory}")
        for value in self.in_memory:
            if value not in self.register:
                parts.append(f"{get_value_name(value)}:mem")
        return " ".join(sorted(parts))


@dataclass(slots=True)
class RegAllocState:
    """The allocator's view while walking one block.

    `register`/`in_memory` track the same thing `AllocState` does, plus
    `current`: the value naming a register right now, which inside a block may
    be a reload, rematerialization or copy rather than the pre-regalloc value
    itself.
    """

    ctx: RegAllocContext
    block: Block
    assigned_units: RegisterUnits
    next_uses: NextUseInfos
    regunit2value: dict[int, Value | None] = field(default_factory=dict)
    register: dict[Value, Register] = field(default_factory=dict)
    current: dict[Value, Value] = field(default_factory=dict)
    in_memory: ValueSet = field(default_factory=set)
    instructions_inserted: bool = False


@dataclass(slots=True)
class Transfer:
    """One value that has to arrive somewhere on the other side of an edge.

    An edge does not carry a shared set of values: a block argument renames, the
    source holding the terminator's operand value and the target the argument.
    For everything that lives straight through, `source` and `target` are the
    same value. `operand` is the terminator operand to repoint at whatever ends
    up in the target's register; it is None for straight-through values, which
    the successor still refers to by name, and for a demoted argument, whose
    operand is already gone.
    """

    source: Value
    target: Value
    operand: OpOperand | None = None


@dataclass(slots=True)
class RegAllocContext:
    liveness: LivenessInfo
    unallocatable_units: RegisterUnits
    unallocatable_modeled: set[Register]

    make_copy: Callable[[MIOperation, Value], Value]
    rematerialize: Callable[[Operation, Value], Value]
    can_commute: Callable[[Operation], CommutationInfo | None]
    spill: Callable[[Operation, Value, StackObject | None], tuple[Value, StackObject]]
    reload: Callable[[Operation, StackObject], Value]

    allocated_blocks: set[Block] = field(default_factory=set)
    # One slot per pre-regalloc value, for the whole function.
    spill_infos: dict[Value, StackObject] = field(default_factory=dict)
    # Reload/copy value -> the pre-regalloc value it stands in for. Scaffolding
    # for this pass only; nothing outside it looks at the relation.
    origin: dict[Value, Value] = field(default_factory=dict)
    # State at each allocated block's entry and exit, so an edge can be
    # reconciled from whichever end is allocated second.
    entry_states: dict[Block, AllocState] = field(default_factory=dict)
    exit_states: dict[Block, AllocState] = field(default_factory=dict)
    # Values feeding a block argument that was demoted to memory, per edge. The
    # terminator operand is gone by then, so the store is driven from here.
    pending_transfers: dict[tuple[Block, Block], list[Transfer]] = field(
        default_factory=dict
    )
    # The arguments that were demoted, to check nothing still refers to them.
    demoted_arguments: list[Value] = field(default_factory=list)
    # Values live across a call and the units any call may trash. Filled in by
    # allocate_registers().
    call_crossing: ValueSet = field(default_factory=set)
    clobber_units: RegisterUnits = 0


def get_register(value: Value) -> Register:
    value_type = value.type
    assert isinstance(value_type, (FixedRegisterResult, RegisterClassResult))
    return value_type.register


def _iter_bits(value: int) -> Iterator[int]:
    while value > 0:
        bit = value & (~value + 1)
        value ^= bit
        yield bit.bit_length() - 1


def _origin(ctx: RegAllocContext, value: Value) -> Value:
    """The pre-regalloc value a restore or copy stands in for."""
    return ctx.origin.get(value, value)


def _is_rematerializable(value: Value) -> bool:
    """Whether recreating `value` is cheaper and safer than storing it.

    Immediates and constant addresses are carried in operation properties, not
    register operands, so this recognizes them without naming target opcodes.
    Requiring one result and no operands excludes flags, memory/state
    dependencies, tied instructions, and every computation that reads a
    register.
    """
    if not isinstance(value, OpResult):
        return False
    operation = value.owner
    return (
        len(operation.results) == 1
        and operation.results[0] is value
        and isinstance(value.type, RegisterClassResult)
        and not operation.operands
        and not operation.name.has_trait(MI_CLOBBERS)
    )


def _assign_register(
    state: RegAllocState, value: Value, register: Register, reason: str = ""
) -> None:
    if DEBUG:
        print(f"  Assign {register} to {get_value_name(value)}{reason}")
    register_units = register.register_units
    assigned_units = state.assigned_units
    assert (assigned_units & register_units) == 0

    original = _origin(state.ctx, value)
    regunit2value = state.regunit2value
    for unit_index in _iter_bits(register_units):
        assert regunit2value.get(unit_index) is None
        regunit2value[unit_index] = original

    state.assigned_units = assigned_units | register_units
    state.register[original] = register
    state.current[original] = value
    value_type = value.type
    if isinstance(value_type, RegisterClassResult):
        # A value keeps one register for its whole life; a restored value is a
        # new value and gets its own.
        assert value_type._register is None or value_type._register is register
        value_type._register = register
    else:
        assert (
            isinstance(value_type, FixedRegisterResult)
            and value_type.register is register
        )


def _free_register(
    state: RegAllocState, value: Value, register: Register, reason: str = ""
) -> None:
    if DEBUG:
        print(f"  Free {register} / {get_value_name(value)}{reason}")
    register_units = register.register_units
    assigned_units = state.assigned_units
    assert (assigned_units & register_units) == register_units

    original = _origin(state.ctx, value)
    regunit2value = state.regunit2value
    for unit_index in _iter_bits(register_units):
        assert regunit2value.get(unit_index) is original
        regunit2value[unit_index] = None
    state.assigned_units = assigned_units & ~register_units
    if state.register.get(original) is register:
        del state.register[original]
        del state.current[original]


def _compute_last_uses(block: Block, live_outs: ValueSet) -> set[Operand]:
    seen: ValueSet = set(live_outs)
    last_uses: set[Operand] = set()
    for operation in reversed(block.operations):
        # Mark rightmost operand as kill in case multiple ops use same value
        for operand in reversed(operation.operands):
            value = operand.value
            if value not in seen and isinstance(value, Value):
                seen.add(value)
                last_uses.add(operand)
    return last_uses


def _desired_register(next_uses: NextUseInfos, result: OpResult) -> Register | None:
    result_type = result.type
    if isinstance(result_type, RegisterClassResult):
        next_use = next_uses.get(result)
        if next_use is not None:
            next_use_constraint = next_use.constraint
            if isinstance(next_use_constraint, FixedRegisterOperand):
                return next_use_constraint.expected_register

    if isinstance(result_type, FixedRegisterResult):
        return result_type.register
    return None


def _avoid_units(state: RegAllocState, value: Value) -> RegisterUnits:
    ctx = state.ctx
    if value in ctx.call_crossing and not _is_rematerializable(value):
        return ctx.clobber_units
    return 0


def _clobbered(clobbered_units: RegisterUnits, register: Register) -> bool:
    register_units = register.register_units
    return (clobbered_units & register_units) != 0


def _available(assigned_units: RegisterUnits, register: Register) -> bool:
    register_units = register.register_units
    return (assigned_units & register_units) == 0


def _available_from_class(
    assigned_units: RegisterUnits,
    register_class: RegisterClass,
    avoid_units: RegisterUnits = 0,
) -> Register | None:
    """Free register from `register_class`, preferring ones outside
    `avoid_units`."""
    fallback: Register | None = None
    for register in register_class:
        if not _available(assigned_units, register):
            continue
        if not _clobbered(avoid_units, register):
            return register
        if fallback is None:
            fallback = register
    return fallback


def _compute_call_crossing(
    liveness: LivenessInfo, function: MIFunction
) -> tuple[ValueSet, RegisterUnits]:
    """Values live across a clobbering operation, plus the units clobbered.

    Such a value must not end up in a register the callee may trash, otherwise
    it would have to be spilled around every call.
    """
    crossing: ValueSet = set()
    all_clobbered: RegisterUnits = 0
    for block in function.blocks:
        live: ValueSet = set(liveness[block].live_out)
        for operation in reversed(block.operations):
            for result in operation.results:
                live.discard(result)
            if operation.name.has_trait(MI_CLOBBERS):
                all_clobbered |= clobbered_register_units(operation)
                crossing.update(live)
            for operand in operation.operands:
                value = operand.value
                if isinstance(value, Value):
                    live.add(value)
    return crossing, all_clobbered


def _current_value(state: RegAllocState, value: Value) -> Value | None:
    """The value naming `value`'s register right now.

    Inside a block that may be a reload or rematerialization rather than the
    pre-regalloc value itself. None means the value is in its stack slot or can
    be rematerialized from its definition.
    """
    return state.current.get(_origin(state.ctx, value))


def _copy_value(
    state: RegAllocState,
    value: Value,
    insert_before: MIOperation,
) -> Value:
    copy = state.ctx.make_copy(insert_before, value)
    if DEBUG:
        print(
            f"  {get_value_name(copy)} = COPY "
            f"{get_value_name(value)}:{get_register(value)}"
        )
    state.instructions_inserted = True
    return copy


def _spill_value(
    state: RegAllocState, original: Value, before: Operation, reason: str = ""
) -> None:
    """Give up `original`'s register, preserving it first when necessary.

    A value is defined once and never written again, so a slot that was filled
    earlier still holds the right bits and the store can be skipped. A
    rematerializable value needs no slot.
    """
    ctx = state.ctx
    value = state.current[original]
    register = state.register[original]
    rematerializable = _is_rematerializable(original)
    if original not in state.in_memory and not rematerializable:
        _spill_memory, stack_object = ctx.spill(
            before, value, ctx.spill_infos.get(original)
        )
        ctx.spill_infos[original] = stack_object
        state.in_memory.add(original)
        state.instructions_inserted = True
        if DEBUG:
            print(f"  Spilled {get_value_name(original)} to {stack_object}")
    elif rematerializable and DEBUG:
        print(f"  Dropped rematerializable {get_value_name(original)}")
    _free_register(state, value, register, reason)


def _restore_value(
    state: RegAllocState, original: Value, before: Operation, register: Register
) -> Value:
    """Restore `original` into `register` as a new value."""
    ctx = state.ctx
    if _is_rematerializable(original):
        reloaded = ctx.rematerialize(before, original)
        action = "Rematerialized"
    else:
        stack_object = ctx.spill_infos[original]
        reloaded = ctx.reload(before, stack_object)
        action = "Reloaded"
    ctx.origin[reloaded] = original
    _assign_register(state, reloaded, register, " (reload)")
    state.instructions_inserted = True
    if DEBUG:
        print(
            f"  {action} {get_value_name(original)} into "
            f"{get_value_name(reloaded)}:{register.name}"
        )
    return reloaded


def _register_occupant(state: RegAllocState, register: Register) -> Value | None:
    """The value owning all of `register`'s units, if a single one does."""
    occupant: Value | None = None
    for unit_index in _iter_bits(register.register_units):
        value = state.regunit2value.get(unit_index)
        if value is None:
            return None
        if occupant is None:
            occupant = value
        elif occupant is not value:
            return None
    if occupant is not None and state.register.get(occupant) is not register:
        # A sub- or super-register of something else; not ours to spill.
        return None
    return occupant


def _register_occupants(state: RegAllocState, register: Register) -> ValueSet:
    """Values occupying any unit of `register`, including aliasing registers."""
    return {
        value
        for unit_index in _iter_bits(register.register_units)
        if (value := state.regunit2value.get(unit_index)) is not None
    }


def _next_use_distance(next_uses: NextUseInfos, value: Value) -> int:
    """How far away `value`'s next use in this block is; huge if it has none."""
    next_use = next_uses.get(value)
    if next_use is None or next_use.next_use_distance < 0:
        return _NO_NEXT_USE
    return next_use.next_use_distance


def _evict_register(
    state: RegAllocState,
    register_class: RegisterClass,
    before: Operation,
    keep: ValueSet,
    avoid_units: RegisterUnits = 0,
) -> Register | None:
    """Free a register in `register_class` by spilling whoever holds it.

    The victim is the one used again furthest away, which is the standard
    choice: it is the value we are least likely to need back before the others.
    """
    victim: Value | None = None
    victim_register: Register | None = None
    victim_distance = -1
    for register in register_class:
        if _clobbered(avoid_units, register):
            continue
        occupant = _register_occupant(state, register)
        if occupant is None or occupant in keep:
            continue
        distance = _next_use_distance(state.next_uses, occupant)
        if distance > victim_distance:
            victim = occupant
            victim_register = register
            victim_distance = distance
    if victim is None:
        return None
    assert victim_register is not None
    _spill_value(state, victim, before, " (evicted)")
    return victim_register


def _take_register(
    state: RegAllocState,
    register_class: RegisterClass,
    before: Operation,
    keep: ValueSet,
    avoid_units: RegisterUnits = 0,
) -> Register:
    """A register from `register_class`, spilling someone out of one if needed."""
    available = _available_from_class(state.assigned_units, register_class, avoid_units)
    if available is not None:
        return available
    register = _evict_register(state, register_class, before, keep, avoid_units)
    if register is None and avoid_units != 0:
        # Better to spill around the call than to fail; _check_call_crossing()
        # is what makes sure we never quietly leave a value in a trashed
        # register instead.
        register = _evict_register(state, register_class, before, keep)
    if register is None:
        raise Exception(f"No register in {register_class.name} can be freed")
    return register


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
            f"{register.name} is needed by this operation and holds "
            f"{get_value_name(value)}, which it also reads"
        )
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
        _spill_value(state, value, operation, " (across call)")


def _successor_argument_operands(operation: MIOperation) -> set[int]:
    """Operand indices of a terminator that feed a successor's block arguments.

    reconcile_edge() decides where those values have to be and puts them there,
    so allocating the terminator leaves them alone.
    """
    argument_operands: set[int] = set()
    for operand in operation.operands:
        if not isinstance(operand, BlockOperand):
            continue
        successor = operand.value
        start = operand.number + 1
        argument_operands.update(range(start, start + len(successor.arguments)))
    return argument_operands


def _remap_operand(
    state: RegAllocState, operand: OpOperand
) -> tuple[Value, Register | None]:
    """Point `operand` at the value that holds it in a register right now.

    Mutates the operand if the current holder differs from the original value.
    The register is None for a state value, which has none, and for a value
    that currently exists only in its stack slot or defining recipe.
    """
    operand_value = operand.value
    if operand_value.type is type_state:
        return operand_value, None
    current_value = _current_value(state, operand_value)
    if current_value is None:
        return operand_value, None
    if current_value is not operand_value:
        operand.set(current_value)
    return current_value, get_register(current_value)


def _pin_fixed_and_tied(
    state: RegAllocState,
    operation: MIOperation,
    operands: list[Operand],
    results: list[OpResult],
    constraints: list[OperandConstraintType | None],
    num_constraints: int,
    skip_operands: set[int],
    pinned: ValueSet,
    last_uses: set[Operand],
) -> None:
    """Pass 1: Pin fixed registers and tied operands."""
    next_uses = state.next_uses
    for index in range(num_constraints):
        if index in skip_operands:
            continue
        operand = operands[index]
        if isinstance(operand, BlockOperand):
            continue
        constraint = constraints[index]
        if isinstance(constraint, StateType):
            continue
        operand_value = operand.value
        current_value, current_register = _remap_operand(state, operand)

        if isinstance(constraint, FixedRegisterOperand):
            expected_register = constraint.expected_register
            if current_register is expected_register:
                continue
            if not _available(state.assigned_units, expected_register):
                if expected_register in state.ctx.unallocatable_modeled:
                    continue
                _displace_register(
                    state, expected_register, operation, pinned - {operand_value}
                )
                assert _available(state.assigned_units, expected_register)
            if current_register is None:
                original = _origin(state.ctx, operand_value)
                reloaded = _restore_value(state, original, operation, expected_register)
                operand.set(reloaded)
                continue
            copy = _copy_value(state, current_value, insert_before=operation)
            if operand in last_uses:
                # TODO: did we protect the register for previous
                # operands?
                _free_register(state, current_value, current_register, " (last use)")
            operand.set(copy)
            _assign_register(state, copy, expected_register)
            last_uses.add(operand)
            # TODO: remember that this copy exists, could potentially
            # re-use it for other things and not immediate free on the op.
            continue

        if isinstance(constraint, RegisterClassOperand):
            tied_to = constraint.tied_to
            if tied_to is None:
                continue
            last_use = operand in last_uses

            # TODO: reload if necessary?

            # TODO: attempt commuting operands if not last_use

            # Decide early on register for tied result.
            tied_result = results[tied_to]
            tied_constraint = tied_result.type
            assert isinstance(tied_constraint, RegisterClassResult)
            # The tied result inherits this operand's register, so a result
            # living across a call constrains where the operand may sit too.
            tied_avoid_units = _avoid_units(state, tied_result)
            desired_register = _desired_register(next_uses, tied_result)
            if desired_register is not None and _clobbered(
                tied_avoid_units, desired_register
            ):
                desired_register = None
            if (
                last_use
                and current_register is not None
                and current_register is desired_register
                and not _clobbered(tied_avoid_units, current_register)
            ):
                # all good
                # TODO: "freeze" so reg isn't displaced by other tied ops
                continue
            # Commute to get desired register
            commutation_info = state.ctx.can_commute(operation)
            if commutation_info is not None:
                other: int | None
                if commutation_info.index0 == index:
                    other = commutation_info.index1
                elif commutation_info.index1 == index:
                    other = commutation_info.index0
                else:
                    other = None
                if other is not None:
                    # TODO: do not commute frozen operands...
                    other_operand = operands[other]
                    other_value = other_operand.value
                    assert isinstance(other_value, Value)
                    other_current = _current_value(state, other_value)
                    other_register = (
                        None if other_current is None else get_register(other_current)
                    )
                    if (
                        other_operand in last_uses
                        and other_register is desired_register
                    ):
                        commutation_info.commute(operation)
                        if not last_use:
                            last_uses.remove(other_operand)
                            last_uses.add(operand)
                        # No need to update `value`, `current_register`, etc.
                        # as we immediately continue
                        continue

            # Grab new or desired_register register and copy into
            copy_to_register = None
            if desired_register is not None and _available(
                state.assigned_units, desired_register
            ):
                copy_to_register = desired_register
            if copy_to_register is None:
                copy_to_register = _take_register(
                    state,
                    tied_constraint.register_class,
                    operation,
                    pinned,
                    tied_avoid_units,
                )

            if current_register is None:
                # Only in memory: the reload lands in the register the tied
                # result wants straight away, so no copy is needed on top.
                original = _origin(state.ctx, operand_value)
                reloaded = _restore_value(state, original, operation, copy_to_register)
                operand.set(reloaded)
                last_uses.add(operand)
                continue

            copy = _copy_value(state, current_value, insert_before=operation)
            if last_use:
                _free_register(state, current_value, current_register, " (last use)")
            operand.set(copy)
            _assign_register(state, copy, copy_to_register)
            last_uses.add(operand)
            continue


def _resolve_operands(
    state: RegAllocState,
    operation: MIOperation,
    operands: list[Operand],
    results: list[OpResult],
    constraints: list[OperandConstraintType | None],
    num_constraints: int,
    skip_operands: set[int],
    pinned: ValueSet,
    last_uses: set[Operand],
) -> None:
    """Pass 2: Resolve remaining operands, free last uses."""
    for index in range(num_constraints):
        if index in skip_operands:
            continue
        operand = operands[index]
        if isinstance(operand, BlockOperand):
            continue
        constraint = constraints[index]
        operand_value = operand.value
        current_value, current_register = _remap_operand(state, operand)

        if isinstance(constraint, FixedRegisterOperand):
            assert isinstance(current_value, Value)
            # should already be resolved by first pass...
            assert current_register is constraint.expected_register
            if operand in last_uses:
                if current_register in state.ctx.unallocatable_modeled:
                    continue
                _free_register(state, current_value, current_register, " (last use)")
            continue

        if isinstance(constraint, RegisterClassOperand):
            register_class = constraint.register_class
            if current_register is None:
                original = _origin(state.ctx, operand_value)
                reload_register = _take_register(
                    state, register_class, operation, pinned
                )
                reloaded = _restore_value(state, original, operation, reload_register)
                operand.set(reloaded)
                current_value = reloaded
                current_register = reload_register
            elif current_register not in register_class:
                print(f"Reg: {current_register} cls: {register_class}")
                raise Exception("Resolve class constraint")

            if operand in last_uses:
                _free_register(state, current_value, current_register, " (last use)")
            tied_to = constraint.tied_to
            if tied_to is not None:
                # immediate allocate register to tied result
                tied_result = results[tied_to]
                tied_constraint = tied_result.type
                assert isinstance(tied_constraint, RegisterClassResult)
                # TODO: deal with subregisters?
                _assign_register(state, tied_result, current_register)
            continue


def _assign_results(
    state: RegAllocState,
    operation: MIOperation,
    results: list[OpResult],
    pinned: ValueSet,
) -> None:
    """Pass 3: Assign registers to results."""
    next_uses = state.next_uses
    for result in results:
        result_type = result.type
        if isinstance(result_type, FixedRegisterResult):
            register = result_type.register
            if not _available(state.assigned_units, register):
                if register in state.ctx.unallocatable_modeled:
                    continue
                # The operation is about to overwrite the register anyway, so
                # whoever is in it has to go somewhere. Reading it as an operand
                # is fine: the store goes in front of the operation.
                _displace_register(state, register, operation)
            _assign_register(state, result, register)
            continue
        if isinstance(result_type, RegisterClassResult):
            tied_to = result_type.tied_to
            if tied_to is not None:
                # Should already be assigned.
                result_register = result_type._register
                assert result_register is not None
                regunit2value = state.regunit2value
                for unit_index in _iter_bits(result_register.register_units):
                    assert regunit2value.get(unit_index) is result
                continue

            # A value that stays live across a call has to survive in a
            # callee-saved register, so ignore a desired register the callee
            # would trash.
            avoid_units = _avoid_units(state, result)
            desired_register = _desired_register(next_uses, result)
            can_use_desired = desired_register is not None and not _clobbered(
                avoid_units, desired_register
            )
            if can_use_desired and not _available(
                state.assigned_units, desired_register
            ):
                occupants = _register_occupants(state, desired_register)
                if occupants.isdisjoint(pinned):
                    _displace_register(state, desired_register, operation, pinned)
            if can_use_desired and _available(state.assigned_units, desired_register):
                register = desired_register
            else:
                register = _take_register(
                    state,
                    result_type.register_class,
                    operation,
                    pinned,
                    avoid_units,
                )
            _assign_register(state, result, register)
            pinned.add(result)


def _allocate_operation(
    state: RegAllocState,
    last_uses: set[Operand],
    operation: MIOperation,
) -> None:
    operands = operation.operands
    results = operation.results
    constraints = operand_constraints(operation)
    num_constraints = len(constraints)
    assert num_constraints <= len(operands)

    if DEBUG:
        print(f" Allocating: {operation.name.name}")

    skip_operands = (
        _successor_argument_operands(operation)
        if operation.has_trait(TERMINATOR)
        else set()
    )
    # Values this operation reads or defines, whose registers must survive until
    # it has run: making room for one operand must not evict another.
    pinned: ValueSet = set()
    for index in range(num_constraints):
        if index in skip_operands:
            continue
        operand = operands[index]
        if isinstance(operand, BlockOperand):
            continue
        operand_value = operand.value
        if operand_value.type is type_state:
            continue
        pinned.add(_origin(state.ctx, operand_value))

    _pin_fixed_and_tied(
        state,
        operation,
        operands,
        results,
        constraints,
        num_constraints,
        skip_operands,
        pinned,
        last_uses,
    )
    _resolve_operands(
        state,
        operation,
        operands,
        results,
        constraints,
        num_constraints,
        skip_operands,
        pinned,
        last_uses,
    )
    _assign_results(state, operation, results, pinned)

    # free unused registers
    for result in results:
        _maybe_free_unused_value(state, result)

    if operation.name.has_trait(MI_CLOBBERS):
        _spill_across_call(state, operation)


def _emit_store(
    ctx: RegAllocContext, at: Operation, value: Value, target: Value
) -> None:
    """Store `value`'s register into `target`'s slot, creating it if needed."""
    _memory, stack_object = ctx.spill(at, value, ctx.spill_infos.get(target))
    ctx.spill_infos[target] = stack_object


def _emit_restore(
    ctx: RegAllocContext, at: Operation, source: Value, register: Register
) -> Value:
    """Restore `source` into `register` from its slot or defining recipe."""
    if _is_rematerializable(source):
        reloaded = ctx.rematerialize(at, source)
    else:
        stack_object = ctx.spill_infos[source]
        reloaded = ctx.reload(at, stack_object)
    reloaded_type = reloaded.type
    assert isinstance(reloaded_type, RegisterClassResult)
    assert register in reloaded_type.register_class
    reloaded_type._register = register
    return reloaded


def _emit_move(
    ctx: RegAllocContext, at: Operation, value: Value, register: Register
) -> Value:
    """Copy `value` into `register` as a new value."""
    copy = ctx.make_copy(at, value)
    copy_type = copy.type
    assert isinstance(copy_type, RegisterClassResult)
    assert register in copy_type.register_class
    copy_type._register = register
    return copy


def reconcile_edge(
    ctx: RegAllocContext,
    source: AllocState,
    target: AllocState,
    transfers: list[Transfer],
    at: Operation,
    reserved: set[Register] = frozenset(),  # ty: ignore[invalid-parameter-default]
) -> None:
    """Emit the moves that turn `source` into `target` along one edge.

    Everything goes in front of `at`, the source block's terminator. Split
    critical edges guarantee that is a legal home: a block with several
    predecessors only has predecessors with a single successor, so code at the
    end of one of them belongs to this edge alone. `reserved` names registers
    that still have to reach another successor and may not be borrowed, for the
    remaining case of a source block that branches two ways.

    The phases exist to keep every step from destroying something a later one
    still needs. Stores only read registers, so they invalidate nothing; the
    register permutation then runs with the sources that survive; and by the
    time the loads run their destinations are empty, because whatever sat in one
    either moved or was stored. Cycles in the permutation, and a shortage of
    scratch registers, are both broken the same way: send one value through its
    slot, which turns it into a store now and a load at the end.
    """
    stores: list[Transfer] = []
    memory_moves: list[Transfer] = []
    loads: list[tuple[Transfer, Register]] = []
    moves: dict[Register, Transfer] = {}
    # Values that are already in the register the target wants them in. Nothing
    # has to be emitted for them, but their registers are in use all the same.
    in_place: dict[Register, Transfer] = {}

    for transfer in transfers:
        source_register = source.register.get(transfer.source)
        target_register = target.register.get(transfer.target)
        if target_register is None:
            if transfer.source is transfer.target and (
                transfer.source in source.in_memory
                or _is_rematerializable(transfer.source)
            ):
                # The same slot is already filled, or the successor can recreate
                # the same SSA value whenever it needs it.
                continue
            if source_register is not None:
                stores.append(transfer)
            else:
                memory_moves.append(transfer)
            continue
        if source_register is target_register:
            # Already in place, and a block argument keeps the operand it has.
            in_place[target_register] = transfer
            continue
        assert target_register not in reserved, (
            f"{target_register.name} still has to reach another successor"
        )
        if source_register is None:
            loads.append((transfer, target_register))
        else:
            assert target_register not in moves, "two values into one register"
            moves[target_register] = transfer

    def blocked_registers() -> set[Register]:
        """Registers that may not be overwritten right now.

        What another successor still needs, what is already sitting where the
        target wants it, and what a pending move has yet to read.
        """
        blocked = set(reserved)
        blocked.update(in_place)
        for transfer in moves.values():
            register = source.register.get(transfer.source)
            if register is not None:
                blocked.add(register)
        return blocked

    def via_memory(target_register: Register) -> None:
        """Send one transfer into a register through its source's slot instead.

        That is a store now and a load at the end, which leaves the register
        free in between -- the way out of a permutation cycle and of a shortage
        of scratch registers alike.
        """
        transfer = moves.pop(target_register, None) or in_place.pop(target_register)
        if transfer.source not in source.in_memory:
            _emit_store(ctx, at, transfer.source, transfer.source)
        loads.append((transfer, target_register))

    def scratch_register(transfer: Transfer) -> Register:
        """A register free to clobber, for a value that has to pass through one."""
        value_type = transfer.source.type
        assert isinstance(value_type, RegisterClassResult)
        while True:
            blocked = blocked_registers()
            for register in value_type.register_class:
                if _clobbered(ctx.unallocatable_units, register):
                    continue
                if register not in blocked:
                    return register
            # Every register holds something this edge still needs. Park one of
            # them in its slot and pick it up again at the end.
            assert moves or in_place, "no register to move memory through"
            via_memory(next(iter(moves or in_place)))

    for transfer in stores:
        _emit_store(ctx, at, transfer.source, transfer.target)

    for transfer in memory_moves:
        scratch = scratch_register(transfer)
        loaded = _emit_restore(ctx, at, transfer.source, scratch)
        _emit_store(ctx, at, loaded, transfer.target)

    while moves:
        blocked = blocked_registers()
        ready = [register for register in moves if register not in blocked]
        if not ready:
            # Only cycles left: break one open through memory.
            via_memory(next(iter(moves)))
            continue
        for target_register in ready:
            transfer = moves.pop(target_register)
            moved = _emit_move(ctx, at, transfer.source, target_register)
            if transfer.operand is not None:
                transfer.operand.set(moved)

    for transfer, target_register in loads:
        loaded = _emit_restore(ctx, at, transfer.source, target_register)
        if transfer.operand is not None:
            transfer.operand.set(loaded)


def _terminator_argument_operand(
    predecessor: Block, dest_block: Block, arg_index: int
) -> OpOperand:
    """Operand of `predecessor`'s terminator feeding `dest_block`'s argument."""
    operands = predecessor.terminator().operands
    for index, operand in enumerate(operands):
        if operand.value is dest_block:
            argument_operand = operands[index + 1 + arg_index]
            assert isinstance(argument_operand, OpOperand)
            return argument_operand
    raise AssertionError(f"{predecessor.name} does not branch to {dest_block.name}")


def _tracked(ctx: RegAllocContext, value: Value) -> bool:
    """Whether the allocator places this value at all.

    State values have no register, and a value pinned to a register the target
    models but does not hand out -- the stack pointer -- is always where it
    belongs.
    """
    value_type = value.type
    if isinstance(value_type, RegisterClassResult):
        return True
    if isinstance(value_type, FixedRegisterResult):
        return value_type.register not in ctx.unallocatable_modeled
    return False


def _block_arguments(ctx: RegAllocContext, block: Block) -> list[BlockArgument]:
    """The block's arguments that need a place.

    Read `argument.index` rather than the position in this list to find the
    operand feeding one: demoting an argument renumbers the rest.
    """
    return [argument for argument in block.arguments if _tracked(ctx, argument)]


def _edge_transfers(
    ctx: RegAllocContext, predecessor: Block, block: Block
) -> list[Transfer]:
    """Everything that has to arrive at `block` when coming from `predecessor`.

    Values living straight through transfer to themselves; a block argument is a
    rename, from the operand feeding it on this edge. Arguments that were
    demoted to memory kept their transfer when the operand was removed.
    """
    transfers = list(ctx.pending_transfers.get((predecessor, block), ()))
    for value in ctx.liveness[block].live_in:
        if _tracked(ctx, value):
            transfers.append(Transfer(value, value))
    for argument in _block_arguments(ctx, block):
        operand = _terminator_argument_operand(predecessor, block, argument.index)
        operand_value = operand.value
        assert isinstance(operand_value, Value)
        transfers.append(Transfer(operand_value, argument, operand))
    return transfers


def _reserved_registers(
    ctx: RegAllocContext, predecessor: Block, block: Block
) -> set[Register]:
    """Registers at the end of `predecessor` that this edge may not touch.

    A predecessor with a single successor hands everything it has to `block`, so
    nothing is reserved. One that branches two ways also has to keep the other
    successor's values intact.
    """
    successors = successor_blocks(predecessor)
    if len(successors) <= 1:
        return set()
    exit_state = ctx.exit_states.get(predecessor)
    if exit_state is None:
        return set()
    keep: ValueSet = set()
    for successor in successors:
        if successor is block:
            continue
        keep.update(ctx.liveness[successor].live_in)
    return {
        register for value, register in exit_state.register.items() if value in keep
    }


def _reconcile_from(ctx: RegAllocContext, predecessor: Block, block: Block) -> None:
    """Emit the edge code for predecessor -> block, at the end of predecessor."""
    if DEBUG:
        print(f"Reconcile {predecessor.name} -> {block.name}")
    reconcile_edge(
        ctx,
        ctx.exit_states[predecessor],
        ctx.entry_states[block],
        _edge_transfers(ctx, predecessor, block),
        predecessor.terminator(),
        _reserved_registers(ctx, predecessor, block),
    )


def _demote_argument(
    ctx: RegAllocContext, block: Block, index: int, argument: Value
) -> None:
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
        print(f"  Demote block argument {get_value_name(argument)} to memory")
    for predecessor in predecessor_blocks(block):
        operand = _terminator_argument_operand(predecessor, block, index)
        operand_value = operand.value
        assert isinstance(operand_value, Value)
        edge = (predecessor, block)
        ctx.pending_transfers.setdefault(edge, []).append(
            Transfer(operand_value, argument)
        )
    remove_block_argument(block, index, remap_mi_operands)
    ctx.demoted_arguments.append(argument)


def _entry_state(
    ctx: RegAllocContext, block: Block, next_uses: NextUseInfos
) -> AllocState:
    """Where every live value is when `block` starts.

    Live-ins are inherited from the first allocated predecessor: it is a valid
    allocation already, so taking it whole never runs out of registers, and it
    makes that edge free. Block arguments are then placed on top, nearest next
    use first; whatever no longer fits goes to memory, which always fits.
    """
    state = AllocState()
    predecessors = predecessor_blocks(block)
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
    assert allocated, f"{block.name} is allocated before any of its predecessors"
    model = ctx.exit_states[allocated[0]]
    live_in = ctx.liveness[block].live_in
    for value in live_in:
        if not _tracked(ctx, value):
            continue
        register = model.register.get(value)
        if register is not None:
            state.register[value] = register
        if value in model.in_memory:
            state.in_memory.add(value)
        assert (
            register is not None
            or value in state.in_memory
            or _is_rematerializable(value)
        ), (
            f"{get_value_name(value)} is live into {block.name} but has no "
            f"register, stack slot, or rematerialization recipe at the end of "
            f"{allocated[0].name}"
        )

    # Nearest next use first, so what ends up in memory is what we need last.
    arguments = _block_arguments(ctx, block)
    arguments.sort(key=lambda argument: _next_use_distance(next_uses, argument))
    assigned_units = state.assigned_units() | ctx.unallocatable_units
    for argument in arguments:
        argument_type = argument.type
        if isinstance(argument_type, FixedRegisterResult):
            # Entry and exit arguments are pinned by the calling convention.
            register = argument_type.register
            assert _available(assigned_units, register)
            state.register[argument] = register
            assigned_units |= register.register_units
            continue
        assert isinstance(argument_type, RegisterClassResult)
        register = _argument_register(
            ctx, block, argument, argument_type, assigned_units, allocated
        )
        if register is None:
            _demote_argument(ctx, block, argument.index, argument)
            # Every predecessor stores into the slot on its way here, so the
            # argument arrives in memory.
            state.in_memory.add(argument)
            continue
        state.register[argument] = register
        assigned_units |= register.register_units
    return state


def _argument_register(
    ctx: RegAllocContext,
    block: Block,
    argument: BlockArgument,
    argument_type: RegisterClassResult,
    assigned_units: RegisterUnits,
    allocated: list[Block],
) -> Register | None:
    """The register a block argument gets, or None to put it in memory.

    An incoming value's own register is worth taking: that predecessor's edge
    then needs nothing at all. A value that stays live across a call cannot use
    a caller-saved register and is worth a copy in the predecessors instead.
    """
    avoid_units = ctx.clobber_units if argument in ctx.call_crossing else 0
    for predecessor in allocated:
        operand = _terminator_argument_operand(predecessor, block, argument.index)
        operand_value = operand.value
        assert isinstance(operand_value, Value)
        register = ctx.exit_states[predecessor].register.get(operand_value)
        if register is None:
            continue
        if _available(assigned_units, register) and not _clobbered(
            avoid_units, register
        ):
            return register
    available = _available_from_class(
        assigned_units, argument_type.register_class, avoid_units
    )
    if available is None and avoid_units != 0:
        available = _available_from_class(assigned_units, argument_type.register_class)
    return available


def _check_demoted_arguments(ctx: RegAllocContext) -> None:
    """Nothing may still read a block argument that went to memory.

    Every use of one turns into a reload while its block is allocated, which
    happens after the argument itself is gone -- so this is the check that the
    IR is whole again at the end.
    """
    for argument in ctx.demoted_arguments:
        assert not argument.uses, (
            f"demoted block argument {get_value_name(argument)} is still used"
        )


def _allocate_block(
    ctx: RegAllocContext,
    state: RegAllocState,
    block: Block,
) -> None:
    if DEBUG:
        print(f"Block {block.name}")

    live_info = ctx.liveness[block]
    last_uses: set[Operand] = _compute_last_uses(block, live_info.live_out)

    operations = block.operations
    num_operations = len(operations)
    index = 0
    while index < num_operations:
        operation: MIOperation = operations[index]
        _allocate_operation(state, last_uses, operation)
        if state.instructions_inserted:
            index = operations.index(operation)
            num_operations = len(operations)
            state.instructions_inserted = False
        index += 1

    ctx.allocated_blocks.add(block)


def _compute_next_use_infos(next_uses: NextUseInfos, block: Block) -> None:
    new_uses: list[NextUseInfo] = []
    dist = 0
    for operation in reversed(block.operations):
        # TODO: update constraints on interfering values if necessary

        operands = operation.operands
        constraints = operand_constraints(operation)
        num_constraints = len(constraints)
        assert num_constraints <= len(operands)
        for index in range(num_constraints):
            operand = operands[index]
            constraint = constraints[index]
            if constraint is None:
                continue
            operand_value = operand.value
            if operand_value is None:
                continue

            assert isinstance(operand_value, Value)
            next_use = next_uses[operand_value]
            next_use.constraint = constraint
            next_use.next_use_distance = -1 - dist
            new_uses.append(next_use)

        dist += 1

    # We stored distance to end of block into newly created next_use. Convert
    # to distance from beginning of block (now that we know the amount of
    # operations in the block).
    block_dist = dist
    for next_use in new_uses:
        next_use_distance = next_use.next_use_distance
        if next_use_distance < 0:
            next_use_distance += 1 + block_dist
            next_use.next_use_distance = next_use_distance


def _seed_state(
    ctx: RegAllocContext, block: Block, entry: AllocState, next_uses: NextUseInfos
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
        _assign_register(state, value, register, " (live-in)")
    return state


def _snapshot(state: RegAllocState) -> AllocState:
    """The state as an edge sees it.

    Only a pre-regalloc value crosses an edge in a register: the instructions on
    the other side name it, and it emits as the register it was given at its
    definition. A value that currently lives in a reload or rematerialization
    made inside this block travels through its stack slot or defining recipe
    instead.
    """
    register = {
        value: value_register
        for value, value_register in state.register.items()
        if state.current[value] is value
    }
    return AllocState(register=register, in_memory=set(state.in_memory))


def allocate_registers(ctx: RegAllocContext, function: MIFunction) -> None:
    assert function.has_property(SCHEDULED)
    if DEBUG:
        print_liveness(function, ctx.liveness)

    ctx.call_crossing, ctx.clobber_units = _compute_call_crossing(
        ctx.liveness, function
    )

    entry = function.entry()
    for block in _cfg_rpo(entry):
        next_uses: NextUseInfos = defaultdict(NextUseInfo)
        _compute_next_use_infos(next_uses, block)

        entry_state = _entry_state(ctx, block, next_uses)
        ctx.entry_states[block] = entry_state
        if DEBUG:
            print(f"Entry state {block.name}: {entry_state.describe()}")
        # Edges from blocks that are already done can be settled now; the rest
        # are settled when their source block finishes, below. Between the two,
        # every edge is covered exactly once.
        for predecessor in predecessor_blocks(block):
            if predecessor in ctx.allocated_blocks:
                _reconcile_from(ctx, predecessor, block)

        state = _seed_state(ctx, block, entry_state, next_uses)
        _allocate_block(ctx, state, block)

        exit_state = _snapshot(state)
        ctx.exit_states[block] = exit_state
        if DEBUG:
            print(f"Exit state {block.name}: {exit_state.describe()}")
        for successor in successor_blocks(block):
            if successor in ctx.allocated_blocks:
                _reconcile_from(ctx, block, successor)

    _check_demoted_arguments(ctx)
