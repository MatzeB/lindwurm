"""The register state of the block being allocated and the operations on it:
assign and free a register, copy, spill and restore a value, find who holds
a register, and take one, evicting an occupant if need be
(`_take_register()`, `_evict_register()`).

Works on a `RegAllocState` seeded from the block's entry state. Copies,
reloads and recreations go through the target's hooks in the context; a
spill only records its point, and deferred placement (regalloc/
deferred_spills.py) puts the store once the walk is complete. Eviction
ranks by the costs of regalloc/costs.py, so the loop costs must be prepared
first."""

from __future__ import annotations

import functools
from collections.abc import Iterable

from graph.loops import Loop
from ir.ir import (
    Block,
    Operation,
    OpOperand,
    Value,
    value_block,
)
from mir.mioperation import (
    FixedRegisterResult,
    MIOperation,
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
)
from mir.mistack import StackObject
from mir.registers import (
    Register,
    RegisterClass,
    RegisterUnits,
)
from mir.traits import AS_CHEAP_AS_MOVE

from .class_constraints import subclass_of
from .context import (
    NoRegisterError,
    RegAllocContext,
    RegAllocState,
    SpillPoint,
    _available,
    _clobbered,
    _is_rematerializable,
    _iter_bits,
    _next_use_distance,
    _origin,
    _stand_in,
    get_register,
)
from .costs import (
    _loop_reads,
    _two_part_cost,
)
from .liveness import (
    ValueSet,
)

DEBUG = False


def _assign_register(
    state: RegAllocState, value: Value, register: Register, reason: str = ""
) -> None:
    if DEBUG:
        print(f"  Assign ${register} to {value}{reason}")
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
        if original is not value:
            _keep_class(value_type, original, register)
        value_type._register = register
    else:
        assert (
            isinstance(value_type, FixedRegisterResult)
            and value_type.register is register
        )


def _keep_class(
    value_type: RegisterClassResult, original: Value, register: Register
) -> None:
    """A restore or copy of a value narrowed to a smaller class
    (regalloc/class_constraints.py) stays in that class where its register
    lies in it, so that moving it later keeps it there too."""
    original_type = original.type
    if (
        isinstance(original_type, RegisterClassResult)
        and original_type.register_class is not value_type.register_class
        and register in original_type.register_class
        and subclass_of(original_type.register_class, value_type.register_class)
    ):
        value_type.register_class = original_type.register_class


def _free_register(
    state: RegAllocState, value: Value, register: Register, reason: str = ""
) -> None:
    if DEBUG:
        print(f"  Free ${register} / {value}{reason}")
    register_units = register.register_units
    assigned_units = state.assigned_units
    assert (assigned_units & register_units) == register_units

    original = _origin(state.ctx, value)
    regunit2value = state.regunit2value
    for unit_index in _iter_bits(register_units):
        assert regunit2value.get(unit_index) is original
        regunit2value[unit_index] = None
    kept = register_units & state.held_units
    state.assigned_units = (assigned_units & ~register_units) | kept
    state.held_free |= kept
    assert state.register.get(original) is register, f"{original} is not in ${register}"
    del state.register[original]
    del state.current[original]


def _available_from_class(
    assigned_units: RegisterUnits,
    register_class: RegisterClass,
    avoid_units: RegisterUnits = 0,
    cheaper: tuple[RegisterClass, int] | None = None,
) -> Register | None:
    """Free register from `register_class`, preferring ones outside
    `avoid_units`; with `cheaper`, a subclass and a count, those of the
    subclass first while more than the count of them are free, and the
    others first once fewer are (RegAllocContext.cheaper_registers)."""
    fallback: Register | None = None
    order: Iterable[Register] = register_class
    if cheaper is not None:
        subclass, reserve = cheaper
        free = sum(1 for r in subclass if _available(assigned_units, r))
        if free <= reserve:
            order = (
                *(r for r in register_class if r not in subclass),
                *subclass,
            )
    for register in order:
        if not _available(assigned_units, register):
            continue
        if not _clobbered(avoid_units, register):
            return register
        if fallback is None:
            fallback = register
    return fallback


def duplicate_value(
    ctx: RegAllocContext,
    before: Operation,
    value: Value,
    register_class: RegisterClass | None = None,
) -> Value:
    """A new value with `value`'s contents in front of `before`, for a
    register of `register_class` (make_copy()): a copy, or the definition
    executed again where that is no dearer than a move (AS_CHEAP_AS_MOVE,
    LLVM's isAsCheapAsAMove). Recomputing does not read the register the
    value is in, so that one need not survive until here, and the zeroing
    `xor` a tied `setcc` result starts from turns into one more `mov $0`
    rather than a `mov` from another register. A class of smaller registers
    takes a copy of the part they hold: the definition would write all of
    the value."""
    original = _origin(ctx, value)
    owner = original.owner
    if (
        isinstance(owner, Operation)
        and owner.name.has_trait(AS_CHEAP_AS_MOVE)
        and _is_rematerializable(original)
        and not _narrower(original, register_class)
    ):
        return ctx.rematerialize(before, original)
    return ctx.make_copy(before, value, register_class)


def _narrower(value: Value, register_class: RegisterClass | None) -> bool:
    """Whether the registers of `register_class` are smaller than those of
    `value`'s class, and hold only a part of it."""
    constraint = value.type
    return (
        register_class is not None
        and isinstance(constraint, RegisterClassResult)
        and _class_units(register_class) < _class_units(constraint.register_class)
    )


@functools.cache
def _class_units(register_class: RegisterClass) -> int:
    """How many register units a register of `register_class` has: a YMM
    register those of the XMM register inside it and more."""
    return max(register.register_units.bit_count() for register in register_class)


def _read_copy_whole(operand: OpOperand, copy: Value) -> None:
    """Let `operand`, which read a part of a value, read all of `copy`
    where that holds just the part (a copy into a class of smaller
    registers, make_copy())."""
    constraint = operand_constraints(operand.owner)[operand.number]
    copy_type = copy.type
    if (
        isinstance(constraint, RegisterClassOperand)
        and constraint.subregister_index is not None
        and isinstance(copy_type, RegisterClassResult)
        and _class_units(copy_type.register_class)
        < _class_units(constraint.register_class)
    ):
        constraint.register_class = copy_type.register_class
        constraint.subregister_index = None


def _copy_value(
    state: RegAllocState,
    value: Value,
    insert_before: MIOperation,
    register_class: RegisterClass | None = None,
) -> Value:
    copy = duplicate_value(state.ctx, insert_before, value, register_class)
    if DEBUG:
        print(f"  {copy} = COPY {value}:${get_register(value)}")
    state.instructions_inserted = True
    return copy


def _stack_object(ctx: RegAllocContext, value: Value) -> StackObject:
    """The frame slot `value` spills to, created the first time it is asked for.

    Handing out the address does not fill the slot; the store that does is
    placed by _emit_deferred_spills().
    """
    stack_object = ctx.spill_infos.get(value)
    if stack_object is None:
        leader = ctx.spill_leader.get(value, value)
        stack_object = ctx.spill_infos.get(leader)
        if stack_object is None:
            # A slot as large as the largest of them (x86: a narrow value
            # sharing it with a wider one).
            stack_object = max(
                (
                    ctx.make_spill_slot(member)
                    for member in ctx.spill_groups.get(leader, (value,))
                ),
                key=_slot_size,
            )
            ctx.spill_infos[leader] = stack_object
        ctx.spill_infos[value] = stack_object
    return stack_object


def _slot_size(slot: StackObject) -> int:
    return slot.size_bytes


def _spill_value(
    state: RegAllocState, original: Value, before: Operation, reason: str = ""
) -> None:
    """Give up `original`'s register, noting that its slot has to be filled.

    `before` records where the value left the live set, not where the store
    goes: no instruction is emitted here. A value is defined once and never
    written again, so its bits are the same everywhere between the definition
    and any eviction, and _emit_deferred_spills() places the store once the
    whole function is allocated and every point that needs it is on record.

    Only an eviction that finds the slot still empty is recorded. Each point
    retains the actual SSA representative in a register there. If local
    preservation copies have moved it since, use the first preservation point,
    whose representative was still valid before those copies. A slot
    filled earlier still holds the right bits, and a rematerializable value
    needs no slot at all.
    """
    ctx = state.ctx
    value = state.current[original]
    register = state.register[original]
    rematerializable = _is_rematerializable(original)
    if not rematerializable:
        if original not in state.in_memory:
            point = state.preservation_points.get(original)
            stack_object = _stack_object(ctx, original)
            operations = before.block.operations
            index = operations.index(before)
            ctx.spill_points.setdefault(original, []).append(
                point
                if point is not None
                else SpillPoint(
                    before.block, operations[index - 1] if index else None, value
                )
            )
            if DEBUG:
                print(f"  Spilled {original} to {stack_object}")
        state.in_memory.add(original)
    elif DEBUG:
        print(f"  Dropped rematerializable {original}")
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
        ctx.local_reloads[reloaded] = stack_object
        action = "Reloaded"
    _stand_in(ctx, reloaded, original)
    _assign_register(state, reloaded, register, " (reload)")
    state.instructions_inserted = True
    if DEBUG:
        print(f"  {action} {original} into {reloaded}:${register.name}")
    return reloaded


def _register_occupant(state: RegAllocState, register: Register) -> Value | None:
    """The one value whose eviction frees `register`: the only value on any
    of its units. It may hold the whole register, a part of it (a 128-bit
    value in the XMM register inside a YMM one) or more (a 256-bit value
    when an XMM register is wanted)."""
    occupant: Value | None = None
    for unit_index in _iter_bits(register.register_units):
        value = state.regunit2value.get(unit_index)
        if value is None:
            continue
        if occupant is None:
            occupant = value
        elif occupant is not value:
            return None
    return occupant


def _register_occupants(state: RegAllocState, register: Register) -> ValueSet:
    """Values occupying any unit of `register`, including aliasing registers."""
    return {
        value
        for unit_index in _iter_bits(register.register_units)
        if (value := state.regunit2value.get(unit_index)) is not None
    }


def _doomed(state: RegAllocState, value: Value) -> bool:
    """A straight-line clobber will evict this register before its next use."""
    ahead = state.next_uses.lookahead(value)
    return _clobbered(ahead.local_before_use, state.register[value])


def _evict_register(
    state: RegAllocState,
    register_class: RegisterClass,
    before: Operation,
    keep: ValueSet,
    avoid_units: RegisterUnits = 0,
    farther_than: int = -1,
    loop: Loop[Block] | None = None,
) -> Register | None:
    """Free a register in `register_class` by spilling whoever holds it.

    Prefer an inevitable eviction, then values defined outside the loop and
    unused in it. Rank the remaining choices by their store plus their
    restores per instruction of next-use distance (_two_part_cost()). An
    inevitable eviction is free to make early, although a
    preservation copy may avoid it altogether. `loop` can describe an
    invariant's future loop while its definition is being allocated in a
    preheader.
    `farther_than` narrows that to values used further away than the one asking,
    for callers that would rather not evict at all than evict something needed
    sooner than what they are placing.
    """
    victim: Value | None = None
    victim_register: Register | None = None
    victim_key: tuple[bool, bool, float, int] | None = None
    if loop is None and state.ctx.flow is not None:
        loop = state.ctx.flow.loops.node2loop[state.block]
    for register in register_class:
        if _clobbered(avoid_units | state.held_units, register):
            continue
        occupant = _register_occupant(state, register)
        if occupant is None or occupant in keep:
            continue
        distance = _next_use_distance(state.next_uses, occupant)
        doomed = _doomed(state, occupant)
        if not doomed and distance <= farther_than:
            continue
        dormant = (
            loop is not None
            and loop.depth > 0
            and not _loop_reads(state.ctx, loop, occupant)
            and occupant not in state.ctx.demoted_arguments
            and value_block(occupant) not in state.ctx.loop_members[loop]
        )
        cost = 0.0 if doomed else _two_part_cost(state, occupant, distance)
        key = (doomed, dormant, -cost, distance)
        if victim_key is None or key > victim_key:
            victim = occupant
            victim_register = register
            victim_key = key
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
    distance: int = 0,
    loop: Loop[Block] | None = None,
) -> Register:
    """A register from `register_class`, spilling someone out of one if needed.

    `distance` is how far off the next use of whatever is being placed is, which
    decides who is worth turning out for it.
    """
    available = _available_from_class(
        state.assigned_units,
        register_class,
        avoid_units,
        state.ctx.cheaper_registers.get(register_class),
    )
    if available is not None and not _clobbered(avoid_units, available):
        return available
    if avoid_units != 0:
        # Only registers clobbered later are free. Taking one can cost a spill
        # around a call, or a copy into a surviving phi register. Evicting a
        # value that is needed later out of one it may keep is the cheaper
        # trade: it pays for itself once and leaves this value in a register
        # throughout.
        register = _evict_register(
            state,
            register_class,
            before,
            keep,
            avoid_units,
            farther_than=distance,
            loop=loop,
        )
        if register is not None:
            return register
    if available is not None:
        return available
    register = _evict_register(state, register_class, before, keep, avoid_units)
    if register is None and avoid_units != 0:
        # Better to spill around the call than to fail; _check_call_crossing()
        # is what makes sure we never quietly leave a value in a trashed
        # register instead.
        register = _evict_register(state, register_class, before, keep)
    if register is None:
        dialect = state.ctx.dialect
        spelling = (
            register_class.name.lower()
            if dialect is None
            else dialect.register_class(register_class)
        )
        raise NoRegisterError(register_class, before, spelling)
    return register
