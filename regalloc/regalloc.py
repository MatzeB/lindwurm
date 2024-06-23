from __future__ import annotations

from abc import ABC
from dataclasses import dataclass, field
from typing import TypeAlias

from isel.mimlir import MIFunction, get_value_name
from isel.mioperation import (
    FixedRegisterConstraint,
    MIOperation,
    RegisterClassConstraint,
    operand_constraints,
)
from isel.mlir import Block, Operand, Operation, Value
from target.registers import Register

from .liveness import LivenessInfo, ValueSet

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


@dataclass
class RegAllocContext(ABC):
    liveness: LivenessInfo
    allocatable_regs: tuple[Register, ...]

    # @abstractmethod
    # def spill(self, before: InsertionPoint, value: Value) -> None:
    #    ...


@dataclass(slots=True)
class RegAllocState:
    reg2value: dict[Register, Value] = field(default_factory=dict)
    unassigned: list[Register] = field(default_factory=list)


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


def _allocate_block(
    ctx: RegAllocContext, state: RegAllocState, block: Block
) -> None:
    live_info = ctx.liveness[block]
    last_uses: set[Operand] = _compute_last_uses(block, live_info.live_out)
    # sanity check state at begin / live-ins should already be allocated
    for value in live_info.live_in:
        register = maybe_get_register(value)
        if register is None:
            continue
        assert state.reg2value[register] == value
        assert register not in state.unassigned

    for operation in block.operations:
        assert isinstance(operation, MIOperation)
        # First pass free registers on last-use and check constraints.
        operands = operation.operands
        constraints = operand_constraints(operation)
        num_constraints = len(constraints)
        for index in range(len(operands)):
            operand = operands[index]
            # extra operands must not use registers without a constraint
            if index >= num_constraints:
                break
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
                if register not in state.unassigned:
                    raise Exception(
                        f"TODO: Shuffle to free register {register.name}"
                    )
                state.unassigned.remove(register)
            elif isinstance(result_type, RegisterClassConstraint):
                if len(state.unassigned) == 0:
                    raise Exception("TODO: Displace reg")
                register = state.unassigned.pop()
                register_class = result_type.register_class
                if register not in register_class.members:
                    raise Exception(
                        f"TODO: Pick {register.name} not in regclass "
                        f"{register_class.name} for {get_value_name(result)}"
                    )
            else:
                continue
            assign_register(state, result, register)


def allocate_registers(ctx: RegAllocContext, function: MIFunction) -> None:
    entry = function.entry()
    state = RegAllocState(unassigned=list(ctx.allocatable_regs))
    for block in _cfg_rpo(entry):
        _allocate_block(ctx, state, block)
