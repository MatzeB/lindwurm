from __future__ import annotations

from dataclasses import dataclass, field
from typing import TypeAlias

from target.registers import Register, RegisterClass, SubRegIndex

from .mistate import StateType
from .mlir import (
    Block,
    BlockOperand,
    Operation,
    OperationName,
    OpOperand,
    Trait,
    Type,
    Value,
)

MIOperation: TypeAlias = Operation


@dataclass(slots=True)
class FixedRegisterOperand(Type):
    expected_register: Register
    subregister_index: SubRegIndex | None = None


@dataclass(slots=True)
class FixedRegisterResult(Type):
    register: Register
    subregister_index: SubRegIndex | None = None


@dataclass(slots=True)
class RegisterClassOperand(Type):
    subregister_index: SubRegIndex | None = field(init=False, default=None)
    register_class: RegisterClass
    tied_to: int | None = None


@dataclass(slots=True)
class RegisterClassResult(Type):
    _register: Register | None = field(init=False, default=None)
    subregister_index: SubRegIndex | None = field(init=False, default=None)
    register_class: RegisterClass
    tied_to: int | None = None

    @property
    def register(self) -> Register:
        register = self._register
        assert register is not None
        return register


OperandConstraintType: TypeAlias = (
    FixedRegisterOperand | RegisterClassOperand | StateType
)
ResultConstraintType: TypeAlias = (
    FixedRegisterResult | RegisterClassResult | StateType
)

MI_OPERATION = Trait("MI_OPERATION")
MI_CLOBBERS = Trait("MI_CLOBBERS")


@dataclass(slots=True, frozen=True)
class MIOperandSpec:
    name: str | None


@dataclass(slots=True, frozen=True)
class ReadState(MIOperandSpec):
    operand_index: int


@dataclass(slots=True, frozen=True)
class WriteState(MIOperandSpec):
    result_index: int


@dataclass(slots=True, frozen=True)
class AntiDependencyState(MIOperandSpec):
    result_index: int


@dataclass(slots=True, frozen=True)
class ReadRegister(MIOperandSpec):
    operand_index: int
    constraint: Register | RegisterClass


@dataclass(slots=True, frozen=True)
class WriteRegister(MIOperandSpec):
    result_index: int
    constraint: Register | RegisterClass
    tied_to: int | None = None


class MIOperationName(OperationName):
    asmstring: str
    properties_type: type
    operands_results: list[MIOperandSpec]

    def __repr__(self) -> str:
        return self.name

    def __init__(
        self,
        name: str,
        asmstring: str,
        properties_type: type | None,
        traits: tuple[Trait, ...],
        **kwargs: MIOperandSpec,
    ) -> None:
        OperationName.__init__(self, name)
        self.asmstring = asmstring
        if properties_type is None:
            properties_type = MIOperationProperties
        self.properties_type = properties_type
        operands_results: list[MIOperandSpec] = []
        for key, value in kwargs.items():
            if key.startswith(("OP_", "RES_")):
                operands_results.append(value)
                setattr(self, key, value)
            else:
                raise ValueError(f"Expecte OP_ or RES_ value, got {key}")
        self.operands_results = operands_results
        self.traits.add(MI_OPERATION)
        self.traits.update(traits)

    # Overloading __getattr__ to suppress typechecker complaints when accessing
    # OP_xxx and RES_xxx.
    def __getattr__(self, name: str) -> MIOperandSpec:
        raise AttributeError(name)

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True, unsafe_hash=True)
class MIOperationProperties:
    operand_constraints: list[OperandConstraintType | None] = field(
        init=False, default_factory=list, hash=False
    )


def is_mi_operation(operation: Operation) -> bool:
    return operation.name.has_trait(MI_OPERATION)


def operand_constraints(
    operation: Operation,
) -> list[OperandConstraintType | None]:
    if not is_mi_operation(operation):
        return []
    properties = operation.properties
    assert isinstance(properties, MIOperationProperties)
    return properties.operand_constraints


def add_mi_operand(
    operation: MIOperation,
    constraint: OperandConstraintType,
    value: Value | None = None,
) -> OpOperand:
    operands = operation.operands
    constraints = operand_constraints(operation)
    assert len(operands) == len(constraints)
    constraints.append(constraint)
    return operation.add_operand(value)


def add_mi_block_operand(operation: MIOperation, block: Block) -> BlockOperand:
    operand = operation.add_block_operand(block)
    constraints = operand_constraints(operation)
    constraints.append(None)
    return operand
