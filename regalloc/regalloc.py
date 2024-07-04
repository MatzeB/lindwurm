from __future__ import annotations

from abc import ABC
from collections import defaultdict
from dataclasses import dataclass, field
from typing import TypeAlias

from ir.mifunction import MIFunction, get_value_name
from ir.mioperation import (
    ConstraintType,
    FixedRegisterConstraint,
    MIOperation,
    RegisterClassConstraint,
    operand_constraints,
)
from ir.mlir import Block, Operand, Operation, Value
from target.registers import Register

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


NextUseInfos = defaultdict[Value, NextUseInfo]


@dataclass(slots=True)
class RegAllocState:
    reg2value: dict[Register, Value] = field(default_factory=dict)
    unassigned: list[Register] = field(default_factory=list)
    next_uses: NextUseInfos = field(
        init=False, default_factory=lambda: defaultdict(NextUseInfo)
    )


@dataclass
class RegAllocContext(ABC):
    liveness: LivenessInfo
    allocatable_regs: tuple[Register, ...]

    # @abstractmethod
    # def spill(self, before: InsertionPoint, value: Value) -> None:
    #    ...


def maybe_get_register(value: Value) -> Register | None:
    type = value.type
    if not isinstance(type, (FixedRegisterConstraint, RegisterClassConstraint)):
        return None
    register = type.register
    assert register is not None
    return register


def get_register(value: Value) -> Register:
    type = value.type
    assert isinstance(type, (FixedRegisterConstraint, RegisterClassConstraint))
    register = type.register
    assert register is not None
    return register


def assign_register(
    state: RegAllocState, value: Value, register: Register
) -> None:
    if DEBUG_PRINT:
        print(f"Assign reg {register.name} to {get_value_name(value)}")
    assert register not in state.unassigned  # caller should have removed it
    assert state.reg2value.get(register) is None
    state.reg2value[register] = value
    type = value.type
    if isinstance(type, RegisterClassConstraint):
        type.register = register


def free_register(
    state: RegAllocState, value: Value, register: Register
) -> None:
    if DEBUG_PRINT:
        print(f"Free reg {register.name} by {get_value_name(value)}")
    assert state.reg2value.get(register) is value
    del state.reg2value[register]
    state.unassigned.append(register)


def _compute_last_uses(block: Block, live_outs: ValueSet) -> set[Operand]:
    seen: ValueSet = set(live_outs)
    kills: set[Operand] = set()
    for operation in reversed(block.operations):
        # Mark rightmost operand as kill in case multiple ops use same value
        for operand in reversed(operation.operands):
            value = operand.value
            if value not in seen and isinstance(value, Value):
                seen.add(value)
                kills.add(operand)
    return kills


def _allocate_operation(
    state: RegAllocState,
    last_uses: set[Operand],
    operation: MIOperation,
) -> None:
    next_uses = state.next_uses
    unassigned = state.unassigned

    # First pass free registers on last-use and check constraints.
    operands = operation.operands
    constraints = operand_constraints(operation)
    num_constraints = len(constraints)
    assert num_constraints <= len(operands)
    for index in range(num_constraints):
        operand = operands[index]
        constraint = constraints[index]
        operand_value = operand.value
        if isinstance(constraint, FixedRegisterConstraint):
            assert isinstance(operand_value, Value)
            register = get_register(operand_value)
            if register is not constraint.register:
                raise Exception("Resolve constraint")
        elif isinstance(constraint, RegisterClassConstraint):
            assert isinstance(operand_value, Value)
            register = get_register(operand_value)
            if register not in constraint.register_class.members:
                raise Exception("Resolve class constraint")
            constraint.register = register
        else:
            continue

        if operand in last_uses:
            free_register(state, operand_value, register)

    # 2nd pass assign to results.
    for result in operation.results:
        result_type = result.type
        if isinstance(result_type, FixedRegisterConstraint):
            register = result_type.register
            if register not in unassigned:
                raise Exception(
                    f"TODO: Shuffle to free register {register.name}"
                )
            unassigned.remove(register)
        elif isinstance(result_type, RegisterClassConstraint):
            next_use = next_uses.get(result)
            desired_register: Register | None = None
            if next_use is not None:
                next_use_constraint = next_use.constraint
                if isinstance(next_use_constraint, FixedRegisterConstraint):
                    desired_register = next_use_constraint.register

            if len(unassigned) == 0:
                raise Exception("TODO: Displace reg")
            if desired_register in unassigned:
                register = desired_register
                unassigned.remove(register)
            else:
                register = unassigned.pop()
            register_class = result_type.register_class
            if register not in register_class.members:
                raise Exception(
                    f"TODO: Pick {register.name} not in regclass "
                    f"{register_class.name} for {get_value_name(result)}"
                )
        else:
            continue
        assign_register(state, result, register)


def _allocate_block(
    ctx: RegAllocContext,
    state: RegAllocState,
    block: Block,
) -> None:
    live_info = ctx.liveness[block]
    last_uses: set[Operand] = _compute_last_uses(block, live_info.live_out)
    unassigned = state.unassigned
    # sanity check state at begin / live-ins should already be allocated
    reg2value = state.reg2value
    for value in live_info.live_in:
        register = maybe_get_register(value)
        if register is None:
            continue
        assert reg2value[register] == value
        assert register not in unassigned
    # assign block arguments
    for value in block.arguments:
        type = value.type
        if isinstance(type, FixedRegisterConstraint):
            register = type.register
            assert type.subregister_index is None  # TODO
            assert reg2value.get(register) is None
            assert register in state.unassigned
            state.unassigned.remove(register)
            assign_register(state, value, register)

    for operation in block.operations:
        assert isinstance(operation, MIOperation)
        _allocate_operation(state, last_uses, operation)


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
    state = RegAllocState(unassigned=list(ctx.allocatable_regs))
    for block in _cfg_rpo(entry):
        next_uses: NextUseInfos = defaultdict(NextUseInfo)
        _compute_next_use_infos(next_uses, block)
        state.next_uses = next_uses
        _allocate_block(ctx, state, block)
