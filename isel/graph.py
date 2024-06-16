from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Sequence

from ir.function import Function
from ir.types import Type
from ir.values import Value
from target.instructions import InstructionKind, RegisterConstraint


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


@dataclass(slots=True, frozen=True)
class ISelValue:
    node: ISelNode
    index: int
    users: list[ISelUse] = field(init=False, default_factory=list)


@dataclass(slots=True)
class ISelUse:
    value: ISelValue | None
    user: ISelNode
    index: int


@dataclass(slots=True)
class ISelNode:
    ins: Sequence[ISelUse] = field(kw_only=True, default=())
    outs: Sequence[ISelValue] = field(kw_only=True, default=())
    in_constraints: Sequence[RegisterConstraint] = field(
        kw_only=True, default=()
    )
    out_constraints: Sequence[RegisterConstraint] = field(
        kw_only=True, default=()
    )
    graph: ISelGraph | None = field(init=False, default=None)

    def __hash__(self) -> int:
        return hash(id(self))

    def __eq__(self, other: object) -> bool:
        return self is other


@dataclass(slots=True)
class ISelBlockIn(ISelNode):
    parent: ISelBlock | None = field(init=False, default=None)
    block_outs: list[ISelBlockOut] = field(init=False, default_factory=list)
    name: str | None = field(init=False, default=None)

    def __hash__(self) -> int:
        return hash(id(self))

    def __eq__(self, other: object) -> bool:
        return self is other


@dataclass(slots=True)
class ISelBlockOut(ISelNode):
    parent: ISelBlock
    block_in: ISelBlockIn


@dataclass(slots=True)
class ISelInstruction(ISelNode):
    kind: InstructionKind
    parent: ISelBlock
    data: Any | None = None


@dataclass(slots=True)
class ISelBlock:
    ins: list[ISelBlockIn] = field(init=False, default_factory=list)
    outs: list[ISelBlockOut] = field(init=False, default_factory=list)
    predecessors: list[ISelBlock] = field(init=False, default_factory=list)
    successors: list[ISelBlock] = field(init=False, default_factory=list)
    graph: ISelGraph
    terminators: Sequence[ISelInstruction] = field(init=False, default=())
    name: str | None = field(init=False, default=None)

    def __hash__(self) -> int:
        return hash(id(self))

    def __eq__(self, other: object) -> bool:
        return self is other


@dataclass(slots=True)
class ISelValueWrapper:
    ir_value: Value
