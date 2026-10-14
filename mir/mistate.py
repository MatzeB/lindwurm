from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Type


@dataclass(slots=True)
class StateType(Type):
    pass


@dataclass(slots=True)
class AntiDependencyType(Type):
    pass


type_anti_dependency = AntiDependencyType()
type_state = StateType()
