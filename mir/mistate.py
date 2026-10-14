from __future__ import annotations

from dataclasses import dataclass

from ir.ir import KEEP, OperationName, Type
from mir.traits import UNSCHEDULED


@dataclass(slots=True)
class StateType(Type):
    pass


@dataclass(slots=True)
class AntiDependencyType(Type):
    pass


type_anti_dependency = AntiDependencyType()
type_state = StateType()


# The state a terminator that makes none hands on. It orders like any other
# state: what is ordered after nothing, such as a load of the constant pool or
# the GOT, takes the ARBITRARY state instead (mir/arbitrary.py).
ANY_STATE_OP = OperationName("any_state", namespace="generic")
ANY_STATE_OP.traits.add(UNSCHEDULED)
ANY_STATE_OP.traits.add(KEEP)
