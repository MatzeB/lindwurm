"""`IMPLICIT_DEF`: a register whose contents nobody may rely on.

LLVM's pseudo of the same name. Instruction selection uses it for `undef` and
`poison`, where any bits are correct, and it emits no code. The result carries
its register class in its own type, so one operation serves every class.

The class is also a property, so that CSE, which compares opcode, operands
and properties, never merges definitions of different classes.

The register allocator needs nothing special for it: the definition has one
result and no operands, so it is rematerialized rather than spilled, and a use
far from it gets a fresh copy. What it costs is a register while live.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import OpResult, Value
from target.registers import RegisterClass

from .mioperation import MIOperationProperties, mioperation_name


@dataclass(slots=True, unsafe_hash=True)
class ImplicitDefProperties(MIOperationProperties):
    register_class: RegisterClass | None = None


IMPLICIT_DEF = mioperation_name("IMPLICIT_DEF", "", ImplicitDefProperties, ())


def is_implicit_def(value: Value | None) -> bool:
    return isinstance(value, OpResult) and value.owner.name is IMPLICIT_DEF
