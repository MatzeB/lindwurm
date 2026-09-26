"""`IMPLICIT_DEF`: a register whose contents nobody may rely on.

LLVM's pseudo of the same name. Instruction selection uses it for `undef` and
`poison`, where any bits are correct, and on edges into a landing pad, whose
fixed-register arguments the unwinder sets. It emits no code.

There is one per register class, in the start block: KEEP keeps it there
when nothing reads it and away from CSE, and as UNSCHEDULED it has no
position of its own, which also keeps placement from moving it. The result
carries its class in its own type; the class is a property too, so the
definitions of different classes print apart.

It is never live, which is what makes one definition for the whole function
free. Liveness and the allocator's next uses ignore its reads. The register
allocator gives the definition no register and treats every operation that
reads it as the last use: the operand gets a fresh copy in front of that
operation, in a register free there, which is gone again behind it (LLVM
marks such reads `undef` instead). An edge operand of it transfers nothing:
the block argument takes whatever its register holds.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import KEEP, OpResult, Value
from target.registers import RegisterClass

from .mioperation import MIOperationProperties, mioperation_name
from .traits import UNSCHEDULED


@dataclass(slots=True, unsafe_hash=True)
class ImplicitDefProperties(MIOperationProperties):
    register_class: RegisterClass | None = None


IMPLICIT_DEF = mioperation_name(
    "IMPLICIT_DEF", "", ImplicitDefProperties, (KEEP, UNSCHEDULED)
)


def is_implicit_def(value: Value | None) -> bool:
    return isinstance(value, OpResult) and value.owner.name is IMPLICIT_DEF
