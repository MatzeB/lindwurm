from __future__ import annotations

from dataclasses import dataclass, field

from ir.function import Function
from ir.types import Type
from ir.values import Value
from target.registers import Register, RegisterClass


@dataclass(slots=True)
class ISelType:
    pass


@dataclass(slots=True)
class ISelTypeWrapper:
    ir_type: Type


@dataclass(slots=True)
class ISelGraph:
    ir_function: Function | None
    entry_block: ISelBlock | None = None
    exit_block: ISelBlock | None = None


@dataclass(slots=True)
class ISelUse:
    value: ISelNode
    out_index: int


@dataclass(slots=True)
class ISelNode:
    ins: list[Operand] = field(kw_only=True, default_factory=list)
    outs: list[Operand] = field(kw_only=True, default_factory=list)
    users: list[ISelUse] = field(init=False, default_factory=list)
    graph: ISelGraph | None = field(init=False, default=None)


@dataclass(slots=True)
class ISelArgument(ISelNode):
    parent: ISelBlock | None = field(init=False, default=None)


@dataclass(slots=True)
class ISelBlock(ISelNode):
    arguments: list[ISelArgument]
    predecessors: list[ISelBlock] = field(init=False, default_factory=list)
    successors: list[ISelBlock] = field(init=False, default_factory=list)


@dataclass(slots=True)
class ISelValueWrapper:
    ir_value: Value


@dataclass(slots=True)
class Operand:
    pass


@dataclass(slots=True)
class RegisterOperand(Operand):
    value: ISelUse | None
    register_class: RegisterClass


@dataclass(slots=True)
class FixedRegisterOperand(RegisterOperand):
    register: Register


@dataclass(slots=True)
class BlockRefOperand(Operand):
    block: ISelBlock
