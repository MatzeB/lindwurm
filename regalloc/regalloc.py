from __future__ import annotations

from collections import defaultdict
from dataclasses import dataclass, field
from typing import Callable, TypeAlias

from ir.mifunction import MIFunction, get_value_name
from ir.mioperation import (
    ConstraintType,
    FixedRegisterConstraint,
    MIOperation,
    RegisterClassConstraint,
    operand_constraints,
)
from ir.mlir import Block, BlockOperand, Operand, Operation, OpResult, Value
from target.registers import Register, RegisterClass

from .liveness import LivenessInfo, ValueSet, print_liveness

DEBUG_PRINT = False

InsertionPoint: TypeAlias = Operation


def _cfg_rpo_step(result: list[Block], seen: set[int], block: Block) -> None:
    seen.add(id(block))
    for successor in block.successors():
        successor_id = id(successor)
        if successor_id in seen:
            continue
        _cfg_rpo_step(result, seen, successor)
    result.append(block)


def _cfg_rpo(entry: Block) -> list[Block]:
    result: list[Block] = []
    seen: set[int] = set()
    _cfg_rpo_step(result, seen, entry)
    return list(reversed(result))


@dataclass(slots=True)
class NextUseInfo:
    constraint: ConstraintType | None = None
    next_use_distance: int = -1
    # TODO: next use block frequency?


NextUseInfos = defaultdict[Value, NextUseInfo]


@dataclass(slots=True)
class RegAllocState:
    ctx: RegAllocContext
    available_mask: int
    reg2value: dict[Register, Value] = field(default_factory=dict)
    moved_values: dict[Value, Value] = field(default_factory=dict)
    next_uses: NextUseInfos = field(
        init=False, default_factory=lambda: defaultdict(NextUseInfo)
    )


@dataclass(slots=True)
class RegAllocContext:
    liveness: LivenessInfo
    allocatable_mask: int
    make_copy: Callable[[MIOperation, Value], Value]

    allocated_blocks: set[Block] = field(default_factory=set)


def maybe_get_register(value: Value) -> Register | None:
    type = value.type
    if not isinstance(type, (FixedRegisterConstraint, RegisterClassConstraint)):
        return None
    return type.register


def get_register(value: Value) -> Register:
    type = value.type
    assert isinstance(type, (FixedRegisterConstraint, RegisterClassConstraint))
    register = type.register
    assert register is not None
    return register


def _assign_register(
    state: RegAllocState, value: Value, register: Register
) -> None:
    if DEBUG_PRINT:
        print(f"  Assign reg {register.name} to {get_value_name(value)}")
    register_unit_mask = register.register_unit_mask
    assert (state.available_mask & register_unit_mask) == register_unit_mask
    assert state.reg2value.get(register) is None
    state.reg2value[register] = value
    type = value.type
    if isinstance(type, RegisterClassConstraint):
        type.register = register


def _free_register(
    state: RegAllocState, value: Value, register: Register
) -> None:
    if DEBUG_PRINT:
        print(f"  Free reg {register.name} by {get_value_name(value)}")
    assert state.reg2value.get(register) is value
    del state.reg2value[register]
    state.available_mask |= register.register_unit_mask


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


def _desired_register(
    next_uses: NextUseInfos, result: OpResult
) -> Register | None:
    result_type = result.type
    if isinstance(result_type, RegisterClassConstraint):
        next_use = next_uses.get(result)
        if next_use is not None:
            next_use_constraint = next_use.constraint
            if isinstance(next_use_constraint, FixedRegisterConstraint):
                return next_use_constraint.register

    if isinstance(result_type, FixedRegisterConstraint):
        return result_type.register
    return None


def _available(available_mask: int, register: Register) -> bool:
    register_unit_mask = register.register_unit_mask
    return (available_mask & register_unit_mask) == register_unit_mask


def _available_from_class(
    available_mask: int, register_class: RegisterClass
) -> Register | None:
    for register in register_class:
        if _available(available_mask, register):
            return register
    return None


def _allocate_operation(
    state: RegAllocState,
    last_uses: set[Operand],
    operation: MIOperation,
) -> bool:
    next_uses = state.next_uses
    available_mask = state.available_mask

    operands = operation.operands
    results = operation.results
    constraints = operand_constraints(operation)
    num_constraints = len(constraints)
    assert num_constraints <= len(operands)

    instructions_inserted = False

    if DEBUG_PRINT:
        print(f" Allocating: {operation.name.name}")

    # Check for tied operands and fixed register operands
    for index in range(num_constraints):
        operand = operands[index]
        if isinstance(operand, BlockOperand):
            continue
        operand_value = operand.value
        assert operand_value is not None
        constraint = constraints[index]
        copy_to: Register | None = None
        if isinstance(constraint, FixedRegisterConstraint):
            desired: Register | None = constraint.register
            assert desired is not None
            current_register = get_register(operand_value)
            if current_register is desired:
                continue
            if not _available(available_mask, desired):
                raise Exception("TODO: displace for fixed reg")
            copy_to = desired
        elif isinstance(constraint, RegisterClassConstraint):
            tied_to = constraint.tied_to
            if tied_to is None:
                continue
            last_use = operand in last_uses
            # TODO: attempt commuting operands if not last_use

            result = results[tied_to]
            result_constraint = result.type
            desired = _desired_register(next_uses, result)
            if last_use:
                current_register = get_register(operand_value)
                if current_register is desired:
                    # all good
                    # TODO: "freeze" so reg isn't displaced by other tied ops
                    continue
                copy_to = desired
            elif desired is None:
                # Grab new register and copy into
                assert not last_use
                assert isinstance(result_constraint, RegisterClassConstraint)
                register_class = result_constraint.register_class
                copy_to = _available_from_class(available_mask, register_class)
            else:
                register = desired
                if not _available(available_mask, register):
                    raise Exception("TODO: free register for tied")
        else:
            continue

        if copy_to is not None:
            operand_value = operand.value
            assert isinstance(operand_value, Value)
            current_value = state.moved_values.get(operand_value, operand_value)
            copy = state.ctx.make_copy(operation, current_value)
            instructions_inserted = True
            _assign_register(state, copy, copy_to)
            state.moved_values[operand_value] = copy
            if DEBUG_PRINT:
                print(
                    f"  {get_value_name(copy)}:{copy_to} = COPY "
                    f"{get_value_name(operand_value)}:"
                    f"{get_register(operand_value)}"
                )

    # First pass: rewrite operands, check free registers on last-use.
    for index in range(num_constraints):
        operand = operands[index]
        if isinstance(operand, BlockOperand):
            continue
        constraint = constraints[index]
        operand_value = operand.value
        assert operand_value is not None
        moved_value = state.moved_values.get(operand_value)
        if moved_value is not None:
            operand.value = moved_value
            operand_value = moved_value

        if isinstance(constraint, FixedRegisterConstraint):
            assert isinstance(operand_value, Value)
            register = get_register(operand_value)
            if register is not constraint.register:
                raise Exception("Resolve constraint")
        elif isinstance(constraint, RegisterClassConstraint):
            assert isinstance(operand_value, Value)
            register = get_register(operand_value)
            if register not in constraint.register_class:
                print(f"Reg: {register} cls: {constraint.register_class}")
                raise Exception("Resolve class constraint")
        else:
            continue

        if operand in last_uses:
            _free_register(state, operand_value, register)

    # 2nd pass assign to results.
    for result in results:
        result_type = result.type
        if isinstance(result_type, FixedRegisterConstraint):
            register = result_type.register
            if not _available(available_mask, register):
                raise Exception(
                    f"TODO: displace to free register {register.name}"
                )
        elif isinstance(result_type, RegisterClassConstraint):
            desired_register = _desired_register(next_uses, result)

            if desired_register is not None and _available(
                available_mask, desired_register
            ):
                register = desired_register
            else:
                register_class = result_type.register_class
                available = _available_from_class(
                    available_mask, register_class
                )
                if available is None:
                    raise Exception("TODO: displace register")
                register = available
        else:
            continue
        _assign_register(state, result, register)
        available_mask = state.available_mask

    return instructions_inserted


def _allocate_block_arguments(state: RegAllocState, block: Block) -> None:
    # assign block arguments
    arguments = block.arguments
    predecessors = block.predecessors()
    if not predecessors:
        # entry block
        for argument in arguments:
            type = argument.type
            assert not isinstance(type, RegisterClassConstraint)
            if isinstance(type, FixedRegisterConstraint):
                _assign_register(state, argument, type.register)
        return

    num_arguments = len(arguments)
    allocated_blocks = state.ctx.allocated_blocks
    for predecessor in predecessors:
        if predecessor not in allocated_blocks:
            continue
        terminator = predecessor.terminator()
        operands = terminator.operands
        num_operands = len(operands)
        for index in range(num_operands):
            operand = operands[index]
            if operand.value is block:
                break
        for arg_index in range(num_arguments):
            operand_value = operands[index + 1 + arg_index].value
            assert isinstance(operand_value, Value)
            register = maybe_get_register(operand_value)
            if register:
                argument = arguments[arg_index]
                prev_register = maybe_get_register(argument)
                if prev_register is None:
                    _assign_register(state, argument, register)
                elif prev_register is not register:
                    print(f"{prev_register} vs {register}")
                    raise Exception("TODO: mimsatching arg regs")


def _allocate_block(
    ctx: RegAllocContext,
    state: RegAllocState,
    block: Block,
) -> None:
    if DEBUG_PRINT:
        print(f"Block {block.name}")

    live_info = ctx.liveness[block]
    last_uses: set[Operand] = _compute_last_uses(block, live_info.live_out)
    # sanity check state at begin / live-ins should already be allocated
    for value in live_info.live_in:
        register = maybe_get_register(value)
        if register is None:
            continue
        _assign_register(state, value, register)

    _allocate_block_arguments(state, block)

    operations = block.operations
    num_operations = len(operations)
    index = 0
    while index < num_operations:
        operation = operations[index]
        assert isinstance(operation, MIOperation)
        inserted = _allocate_operation(state, last_uses, operation)
        if inserted:
            index = operations.index(operation)
            num_operations = len(operations)
        index += 1

    ctx.allocated_blocks.add(block)


def _compute_next_use_infos(next_uses: NextUseInfos, block: Block) -> None:
    defs_in_block = set()
    new_uses: list[NextUseInfo] = []
    dist = 0
    for operation in reversed(block.operations):
        assert isinstance(operation, MIOperation)

        for result in operation.results:
            # TODO: update constraints on interfering values if necessary
            defs_in_block.add(result)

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
    if DEBUG_PRINT:
        print_liveness(function, ctx.liveness)

    entry = function.entry()
    for block in _cfg_rpo(entry):
        next_uses: NextUseInfos = defaultdict(NextUseInfo)
        _compute_next_use_infos(next_uses, block)
        state = RegAllocState(ctx=ctx, available_mask=ctx.allocatable_mask)
        state.next_uses = next_uses
        _allocate_block(ctx, state, block)
