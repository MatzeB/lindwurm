from __future__ import annotations

from dataclasses import dataclass

from .mlir import CONSTANT, KEEP, OperationName, Type


@dataclass(slots=True)
class StateType(Type):
    pass


@dataclass(slots=True)
class AntiDependencyType(Type):
    pass


type_anti_dependency = AntiDependencyType()
type_state = StateType()


ANY_STATE_OP = OperationName("AnyState")
ANY_STATE_OP.traits.add(CONSTANT)
ANY_STATE_OP.traits.add(KEEP)
