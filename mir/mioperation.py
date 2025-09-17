from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import (
    Block,
    BlockOperand,
    Operation,
    OperationName,
    OpOperand,
    Trait,
    Type,
    Value,
)
from target.registers import Register, RegisterClass, SubRegIndex

from .mistate import StateType

type MIOperation = Operation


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


type OperandConstraintType = FixedRegisterOperand | RegisterClassOperand | StateType
type ResultConstraintType = FixedRegisterResult | RegisterClassResult | StateType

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


@dataclass(slots=False, frozen=True)
class MIOperationName(OperationName):
    asmstring: str
    properties_type: type
    operands_results: list[MIOperandSpec]

    def __repr__(self) -> str:
        return self.name

    # Overloading __getattr__ to suppress typechecker complaints when accessing
    # OP_xxx and RES_xxx.
    def __getattr__(self, name: str) -> MIOperandSpec:
        raise AttributeError(name)

    __eq__ = object.__eq__
    __hash__ = object.__hash__


def mioperation_name(
    name: str,
    asmstring: str,
    properties_type: type,
    traits: tuple[Trait, ...],
    **kwargs: MIOperandSpec,
) -> MIOperationName:
    if properties_type is None:
        properties_type = MIOperationProperties
    operands_results: list[MIOperandSpec] = []
    for key, value in kwargs.items():
        if not key.startswith(("OP_", "RES_")):
            raise ValueError(f"Expecte OP_ or RES_ value, got {key}")
        operands_results.append(value)
    opname = MIOperationName(
        name=name,
        asmstring=asmstring,
        properties_type=properties_type,
        operands_results=operands_results,
    )
    opname.traits.add(MI_OPERATION)
    opname.traits.update(traits)
    for key, value in kwargs.items():
        opname.__dict__[key] = value
    return opname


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
