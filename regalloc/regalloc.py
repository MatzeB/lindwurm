from __future__ import annotations

from collections import defaultdict
from collections.abc import Callable, Iterator
from dataclasses import dataclass, field

from graph.postorder import postorder
from ir.ir import (
    Block,
    BlockOperand,
    Operand,
    Operation,
    OpOperand,
    OpResult,
    Value,
    predecessor_blocks,
    successor_blocks,
)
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
)
from mir.mistack import StackObject
from mir.mistate import StateType, type_state
from target.mutate import CommutationInfo
from target.registers import Register, RegisterClass, RegisterUnits

from .liveness import LivenessInfo, ValueSet, print_liveness

DEBUG = False

type InsertionPoint = Operation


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
class RegAllocState:
    ctx: RegAllocContext
    assigned_units: RegisterUnits
    spill_infos: dict[Value, StackObject]
    next_uses: NextUseInfos
    regunit2value: dict[int, Value | None] = field(default_factory=dict)
    value_map: dict[Value, Value] = field(default_factory=dict)
    instructions_inserted: bool = False


@dataclass(slots=True)
class RegAllocContext:
    liveness: LivenessInfo
    unallocatable_units: RegisterUnits
    unallocatable_modeled: set[Register]

    make_copy: Callable[[MIOperation, Value], Value]
    can_commute: Callable[[Operation], CommutationInfo | None]
    spill: Callable[[Operation, Value], tuple[Value, StackObject]]
    reload: Callable[[Operation, StackObject, Value], Value]

    allocated_blocks: set[Block] = field(default_factory=set)
    # Values live across a call and the units any call may trash. Filled in by
    # allocate_registers().
    call_crossing: ValueSet = field(default_factory=set)
    clobber_units: RegisterUnits = 0


def maybe_get_register(value: Value) -> Register | None:
    type = value.type
    if isinstance(type, RegisterClassResult):
        return type._register
    if isinstance(type, FixedRegisterResult):
        return type.register
    return None


def get_register(value: Value) -> Register:
    type = value.type
    assert isinstance(type, (FixedRegisterResult, RegisterClassResult))
    return type.register


def _iter_bits(value: int) -> Iterator[int]:
    while value > 0:
        bit = value & (~value + 1)
        value ^= bit
        yield bit.bit_length() - 1


def _assign_register(
    state: RegAllocState, value: Value, register: Register, reason: str = ""
) -> None:
    if DEBUG:
        print(f"  Assign {register} to {get_value_name(value)}{reason}")
    register_units = register.register_units
    assigned_units = state.assigned_units
    assert (assigned_units & register_units) == 0

    regunit2value = state.regunit2value
    for unit_index in _iter_bits(register_units):
        assert regunit2value.get(unit_index) is None
        regunit2value[unit_index] = value

    state.assigned_units = assigned_units | register_units
    type = value.type
    if isinstance(type, RegisterClassResult):
        type._register = register
    else:
        assert isinstance(type, FixedRegisterResult) and type.register is register


def _free_register(
    state: RegAllocState, value: Value, register: Register, reason: str = ""
) -> None:
    if DEBUG:
        print(f"  Free {register} / {get_value_name(value)}{reason}")
    register_units = register.register_units
    assigned_units = state.assigned_units
    assert (assigned_units & register_units) == register_units

    regunit2value = state.regunit2value
    for unit_index in _iter_bits(register_units):
        assert regunit2value.get(unit_index) is value
        regunit2value[unit_index] = None
    state.assigned_units = assigned_units & ~register_units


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
    if value in ctx.call_crossing:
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


def _copy_value(
    state: RegAllocState,
    value: Value,
    insert_before: MIOperation,
) -> Value:
    current_value = state.value_map.get(value, value)
    copy = state.ctx.make_copy(insert_before, current_value)
    if DEBUG:
        print(
            f"  {get_value_name(copy)} = COPY "
            f"{get_value_name(value)}:{get_register(value)}"
        )
    state.instructions_inserted = True
    return copy


def _displace_register(
    state: RegAllocState, register: Register, before: Operation
) -> None:
    regunit2value = state.regunit2value
    register_units = register.register_units
    for unit_index in _iter_bits(register_units):
        value = regunit2value.get(unit_index)
        if value is None:
            continue
        spill_memory, address = state.ctx.spill(before, value)
        if DEBUG:
            print(
                f"Spilled {get_value_name(value)} to address {address}, "
                f"memory {get_value_name(spill_memory)}"
            )

        state.spill_infos[value] = address
        state.value_map[value] = spill_memory

        register = get_register(value)
        _free_register(state, value, register, " (displaced)")


def _maybe_free_unused_value(state: RegAllocState, value: Value) -> None:
    if value.uses:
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


def _allocate_operation(
    state: RegAllocState,
    last_uses: set[Operand],
    operation: MIOperation,
) -> None:
    next_uses = state.next_uses

    operands = operation.operands
    results = operation.results
    constraints = operand_constraints(operation)
    num_constraints = len(constraints)
    assert num_constraints <= len(operands)

    if DEBUG:
        print(f" Allocating: {operation.name.name}")

    # First round: Accomodate fixed registers and tied operands.
    for index in range(num_constraints):
        operand = operands[index]
        if isinstance(operand, BlockOperand):
            continue
        constraint = constraints[index]
        if isinstance(constraint, StateType):
            continue
        operand_value = operand.value
        current_value = state.value_map.get(operand_value, operand_value)
        if current_value.type is type_state:
            current_register = None
        else:
            if current_value is not operand_value:
                operand.set(current_value)
            current_register = get_register(current_value)

        if isinstance(constraint, FixedRegisterOperand):
            expected_register = constraint.expected_register
            if current_register is expected_register:
                continue
            if not _available(state.assigned_units, expected_register):
                if expected_register in state.ctx.unallocatable_modeled:
                    continue
                _displace_register(state, expected_register, operation)
                assert _available(state.assigned_units, expected_register)
            if current_register is None:
                address = state.spill_infos[operand_value]
                reloaded = state.ctx.reload(operation, address, current_value)
                if DEBUG:
                    print(
                        f"Reloaded {get_value_name(operand_value)} into "
                        f"{get_value_name(reloaded)} {expected_register.name}"
                    )
                _assign_register(state, reloaded, expected_register, " (reload)")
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
                    other_register = get_register(other_value)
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
                register_class = tied_constraint.register_class
                available_register = _available_from_class(
                    state.assigned_units, register_class, tied_avoid_units
                )
                if available_register is None:
                    raise Exception("TODO: displace register for tied")
                copy_to_register = available_register

            copy = _copy_value(state, current_value, insert_before=operation)
            if last_use:
                assert current_register is not None
                _free_register(state, current_value, current_register, " (last use)")
            operand.set(copy)
            _assign_register(state, copy, copy_to_register)
            last_uses.add(operand)
            continue

    # First pass: rewrite operands, check free registers on last-use.
    for index in range(num_constraints):
        operand = operands[index]
        if isinstance(operand, BlockOperand):
            continue
        constraint = constraints[index]
        operand_value = operand.value
        current_value = state.value_map.get(operand_value, operand_value)
        if current_value is not operand_value:
            operand.set(current_value)
        if current_value.type is type_state:
            current_register = None
        else:
            current_register = get_register(current_value)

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
                reload_register = _available_from_class(
                    state.assigned_units, register_class
                )
                assert reload_register is not None  # TODO: displace to make room
                address = state.spill_infos[operand_value]
                reloaded = state.ctx.reload(operation, address, current_value)
                if DEBUG:
                    print(
                        f"Reloaded {get_value_name(operand_value)} into "
                        f"{get_value_name(reloaded)} {reload_register.name}"
                    )
                _assign_register(state, operand_value, reload_register, " (reload)")
                operand.set(reloaded)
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

    # 2nd pass assign to results.
    for result in results:
        result_type = result.type
        if isinstance(result_type, FixedRegisterResult):
            register = result_type.register
            if not _available(state.assigned_units, register):
                if register in state.ctx.unallocatable_modeled:
                    continue
                raise Exception(f"TODO: displace to free register {register.name}")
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
            if (
                desired_register is not None
                and _available(state.assigned_units, desired_register)
                and not _clobbered(avoid_units, desired_register)
            ):
                register = desired_register
            else:
                register_class = result_type.register_class
                available = _available_from_class(
                    state.assigned_units, register_class, avoid_units
                )
                if available is None:
                    raise Exception("TODO: displace register")
                register = available
            _assign_register(state, result, register)

    # free unused registers
    for result in results:
        _maybe_free_unused_value(state, result)


def _set_terminator_argument_constraints(block: Block, dest_block: Block) -> None:
    arguments = dest_block.arguments
    terminator = block.terminator()

    operands = terminator.operands
    num_operands = len(operands)
    block_operand_index = None
    for index in range(num_operands):
        operand = operands[index]
        if operand.value is dest_block:
            block_operand_index = index
            break
    assert block_operand_index is not None

    constraints = operand_constraints(terminator)
    num_arguments = len(arguments)
    for index in range(num_arguments):
        argument = arguments[index]
        argument_constraint = argument.type
        if not isinstance(argument_constraint, RegisterClassResult):
            continue
        terminator_operand_index = block_operand_index + 1 + index
        register = argument_constraint.register
        assert register is not None
        operand = operands[terminator_operand_index]
        assert isinstance(constraints[terminator_operand_index], RegisterClassOperand)
        constraints[terminator_operand_index] = FixedRegisterOperand(register, None)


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


def _end_of_block_units(ctx: RegAllocContext, block: Block) -> RegisterUnits:
    """Register units still occupied when `block` falls off its end."""
    units: RegisterUnits = 0
    for value in ctx.liveness[block].live_out:
        register = maybe_get_register(value)
        if register is None or register in ctx.unallocatable_modeled:
            continue
        units |= register.register_units
    return units


def _choose_argument_register(
    state: RegAllocState,
    argument: Value,
    proposals: list[tuple[Block, OpOperand, Register]],
) -> Register:
    """Pick the register a block argument lives in.

    Normally we take whatever register a predecessor already put its outgoing
    value in, which makes the edge a no-op. An argument that stays live across a
    call cannot use a caller-saved register though, and is worth a copy in the
    predecessors instead.
    """
    argument_type = argument.type
    if isinstance(argument_type, FixedRegisterResult):
        return argument_type.register
    assert isinstance(argument_type, RegisterClassResult)

    avoid_units = _avoid_units(state, argument)
    assigned_units = state.assigned_units
    # Reuse a predecessor's register when it is still free here; that makes the
    # edge a no-op. It may be taken already when two arguments are fed by the
    # same value, or when another live-in landed there.
    for _predecessor, _operand, register in proposals:
        if _available(assigned_units, register) and not _clobbered(
            avoid_units, register
        ):
            return register

    available = _available_from_class(
        assigned_units, argument_type.register_class, avoid_units
    )
    if available is None:
        raise Exception(
            f"TODO: no free register for block argument {get_value_name(argument)}"
        )
    return available


def _reconcile_block_argument(
    state: RegAllocState,
    predecessor: Block,
    operand: OpOperand,
    register: Register,
) -> None:
    """Copy a terminator's outgoing value into the register the block argument
    already got from another predecessor.

    The register is always free at the end of the predecessor. Splitting
    critical edges leaves every predecessor of a multi-predecessor block with a
    single successor, so live_out(predecessor) == live_in(block), and
    _choose_argument_register() picked a register free of exactly that set. The
    outgoing argument values are not in it either: live_in(block) drops the
    block's own arguments, and the values feeding them are not used inside it.
    """
    ctx = state.ctx
    value = operand.value
    assert isinstance(value, Value)
    current_register = get_register(value)

    occupied = _end_of_block_units(ctx, predecessor) & ~current_register.register_units
    assert _available(occupied | ctx.unallocatable_units, register), (
        f"{register.name} is taken at the end of {predecessor.name}, "
        f"cannot move {get_value_name(value)} there for a block argument"
    )

    copy = ctx.make_copy(predecessor.terminator(), value)
    copy_type = copy.type
    assert isinstance(copy_type, RegisterClassResult)
    copy_type._register = register
    operand.set(copy)
    if DEBUG:
        print(
            f"  Reconcile {get_value_name(value)}:{current_register} -> "
            f"{register} in {predecessor.name}"
        )


def _allocate_block_arguments(state: RegAllocState, block: Block) -> None:
    # assign block arguments
    arguments = block.arguments
    predecessors = predecessor_blocks(block)
    unallocatable_modeled = state.ctx.unallocatable_modeled
    if not predecessors:
        # entry block
        for argument in arguments:
            type = argument.type
            assert not isinstance(type, RegisterClassResult)
            if isinstance(type, FixedRegisterResult):
                register = type.register
                if register in unallocatable_modeled:
                    continue
                _assign_register(state, argument, register, " (block argument)")
    else:
        unallocated_predecessors = []
        allocated_predecessors = []
        allocated_blocks = state.ctx.allocated_blocks
        for predecessor in predecessors:
            if predecessor not in allocated_blocks:
                if DEBUG:
                    print(f"Unallocated predecessor: {predecessor.name}")
                unallocated_predecessors.append(predecessor)
            else:
                allocated_predecessors.append(predecessor)

        for arg_index, argument in enumerate(arguments):
            # Every already allocated predecessor proposes the register its
            # outgoing value happens to sit in. They have to agree, otherwise a
            # copy is needed on the disagreeing edge.
            proposals: list[tuple[Block, OpOperand, Register]] = []
            for predecessor in allocated_predecessors:
                operand = _terminator_argument_operand(predecessor, block, arg_index)
                operand_value = operand.value
                assert isinstance(operand_value, Value)
                operand_register = maybe_get_register(operand_value)
                if operand_register is None:
                    continue
                if operand_register in unallocatable_modeled:
                    continue
                proposals.append((predecessor, operand, operand_register))

            if not proposals:
                continue
            chosen = _choose_argument_register(state, argument, proposals)
            _assign_register(state, argument, chosen, " (block argument)")
            for predecessor, operand, operand_register in proposals:
                if operand_register is chosen:
                    continue
                _reconcile_block_argument(state, predecessor, operand, chosen)

        for predecessor in unallocated_predecessors:
            _set_terminator_argument_constraints(predecessor, block)

    for argument in arguments:
        _maybe_free_unused_value(state, argument)


def _allocate_block(
    ctx: RegAllocContext,
    state: RegAllocState,
    block: Block,
) -> None:
    if DEBUG:
        print(f"Block {block.name}")

    live_info = ctx.liveness[block]
    last_uses: set[Operand] = _compute_last_uses(block, live_info.live_out)
    # sanity check state at begin / live-ins should already be allocated
    for value in live_info.live_in:
        register = maybe_get_register(value)
        if register is None:
            continue
        if register in ctx.unallocatable_modeled:
            continue
        _assign_register(state, value, register, " (live-in)")

    _allocate_block_arguments(state, block)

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
    defs_in_block = set()
    new_uses: list[NextUseInfo] = []
    dist = 0
    for operation in reversed(block.operations):
        # TODO: update constraints on interfering values if necessary
        defs_in_block.update(operation.results)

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


def allocate_registers(ctx: RegAllocContext, function: MIFunction) -> None:
    assert function.has_property(SCHEDULED)
    if DEBUG:
        print_liveness(function, ctx.liveness)

    ctx.call_crossing, ctx.clobber_units = _compute_call_crossing(
        ctx.liveness, function
    )

    spill_infos: dict[Value, StackObject] = {}
    entry = function.entry()
    for block in _cfg_rpo(entry):
        next_uses: NextUseInfos = defaultdict(NextUseInfo)
        _compute_next_use_infos(next_uses, block)
        state = RegAllocState(
            ctx=ctx,
            assigned_units=ctx.unallocatable_units,
            spill_infos=spill_infos,
            next_uses=next_uses,
        )
        _allocate_block(ctx, state, block)
