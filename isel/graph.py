from __future__ import annotations

from dataclasses import dataclass, field
from typing import Sequence, TypeAlias

from ir.function import Function
from ir.types import Type
from ir.values import Value
from target.instructions import InstructionKind
from target.registers import Register, RegisterClass


@dataclass(slots=True)
class ISelType:
    pass


@dataclass(slots=True)
class ISelTypeWrapper:
    ir_type: Type


@dataclass(slots=True)
class ISelGraph:
    entry: ISelBlock | None = None
    exit: ISelBlock | None = None
    ir_function: Function | None = None


@dataclass(slots=True)
class ISelUse:
    value: ISelNode | None
    out_index: int
    # kill

    def set(self, value: ISelNode, out_index: int) -> None:
        self.value = value
        self.out_index = out_index


RegisterConstraint: TypeAlias = Register | RegisterClass


@dataclass(slots=True)
class ISelNode:
    ins: Sequence[ISelUse] = field(kw_only=True, default_factory=list)
    users: list[ISelUse] = field(init=False, default_factory=list)
    in_constraints: Sequence[RegisterConstraint] = field(
        kw_only=True, default=()
    )
    out_constraints: Sequence[RegisterConstraint] = field(
        kw_only=True, default=()
    )
    graph: ISelGraph | None = field(init=False, default=None)


@dataclass(slots=True)
class ISelBlockIn(ISelNode):
    parent: ISelBlock | None = field(init=False, default=None)
    partners: list[ISelBlockOut] = field(init=False, default_factory=list)
    name: str | None = field(init=False, default=None)


@dataclass(slots=True)
class ISelBlockOut(ISelNode):
    parent: ISelBlock
    partners: list[ISelBlockIn] = field(init=False, default_factory=list)


@dataclass(slots=True)
class ISelInstruction(ISelNode):
    kind: InstructionKind
    parent: ISelBlock


@dataclass(slots=True)
class ISelBlock:
    ins: list[ISelBlockIn] = field(init=False, default_factory=list)
    outs: list[ISelBlockOut] = field(init=False, default_factory=list)
    predecessors: list[ISelBlock] = field(init=False, default_factory=list)
    successors: list[ISelBlock] = field(init=False, default_factory=list)
    graph: ISelGraph
    terminators: Sequence[ISelNode] = field(init=False, default=())
    name: str | None = field(init=False, default=None)

    def __hash__(self) -> int:
        return id(self)

    def __eq__(self, other: object) -> bool:
        return self is other


@dataclass(slots=True)
class ISelValueWrapper:
    ir_value: Value
