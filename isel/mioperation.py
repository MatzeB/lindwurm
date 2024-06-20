from __future__ import annotations

from dataclasses import dataclass, field
from typing import TypeAlias

from target.registers import Register, RegisterClass

from .mlir import (
    Block,
    BlockOperand,
    Operation,
    OperationName,
    OpOperand,
    StateType,
    Trait,
    Type,
    Value,
)

MIOperation: TypeAlias = Operation


@dataclass(slots=True)
class FixedRegisterConstraint(Type):
    register: Register


@dataclass(slots=True)
class RegisterClassConstraint(Type):
    register_class: RegisterClass


RegisterConstraint: TypeAlias = Register | RegisterClass

ConstraintType: TypeAlias = (
    FixedRegisterConstraint | RegisterClassConstraint | StateType
)

MI_OPERATION = Trait("mi_operation")


@dataclass(slots=True)
class MIOperationName(OperationName):
    asmstring: str
    in_constraints: tuple[RegisterConstraint | None, ...]
    in_names: tuple[str, ...]
    out_constraints: tuple[RegisterConstraint | None, ...]
    out_names: tuple[str, ...]
    properties_type: type | None

    def __init__(
        self,
        name: str,
        asmstring: str,
        in_constraints: tuple[RegisterConstraint | None, ...],
        in_names: tuple[str, ...],
        out_constraints: tuple[RegisterConstraint | None, ...],
        out_names: tuple[str, ...],
        properties_type: type | None,
        traits: tuple[Trait, ...],
    ) -> None:
        OperationName.__init__(self, name)
        self.asmstring = asmstring
        self.in_constraints = in_constraints
        self.in_names = in_names
        self.out_constraints = out_constraints
        self.out_names = out_names
        self.properties_type = properties_type
        self.traits.add(MI_OPERATION)
        self.traits.update(traits)


@dataclass(slots=True)
class MIOperationProperties:
    operand_constraints: list[ConstraintType | None] = field(
        init=False, default_factory=list
    )


def is_mi_operation(operation: Operation) -> bool:
    return operation.name.has_trait(MI_OPERATION)


def operand_constraints(
    operation: MIOperation,
) -> list[ConstraintType | None]:
    assert is_mi_operation(operation)
    properties = operation.properties
    assert isinstance(properties, MIOperationProperties)
    return properties.operand_constraints


def add_mi_operand(
    operation: MIOperation,
    constraint: ConstraintType | StateType | None,
    value: Value | None = None,
) -> OpOperand:
    operands = operation.operands
    constraints = operand_constraints(operation)
    assert len(operands) == len(constraints)
    operand = operation.add_operand(value)
    constraints.append(constraint)
    return operand


def add_mi_block_operand(operation: MIOperation, block: Block) -> BlockOperand:
    operand = operation.add_block_operand(block)
    constraints = operand_constraints(operation)
    constraints.append(None)
    return operand
