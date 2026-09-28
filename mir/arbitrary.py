"""`ARBITRARY`: a value whose bits nobody may rely on.

What LLVM's IMPLICIT_DEF is for, but never live. Instruction selection uses
it for `undef` and `poison`, where any bits are correct, and on edges into a
landing pad, whose fixed-register arguments the unwinder sets. It emits no
code.

There is one per register class, in the start block: KEEP keeps it there
when nothing reads it and away from CSE, and as UNSCHEDULED it has no
position of its own, which also keeps placement from moving it. The result
carries its class in its own type; the class is a property too, so the
definitions of different classes print apart.

There is also one of the state type, without a class (printed `state`). An
operation that takes it as its state operand is ordered after nothing: a load
of data no store reaches, the constant pool, which may therefore move and be
recreated like a pure operation, as long as nothing reads its state result.

It is never live and has no register, which is what makes one definition
for the whole function free. Liveness and the allocator's next uses ignore
its reads, and the allocator neither places nor displaces anything for one:
reading any bits is correct. Emission names whatever register the operand
allows (`_arbitrary_register()` in x86/emit.py): a fixed-register operand
its register, a tied operand the result's, which the allocator places as if
the operation made it from nothing, another the first of its class. An edge
operand of it transfers nothing: the block argument takes whatever its
register holds. LLVM gets there differently, by marking such reads `undef`.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import KEEP, OpResult, Value
from target.registers import RegisterClass

from .mioperation import MIOperationProperties, mioperation_name
from .traits import UNSCHEDULED


@dataclass(slots=True, unsafe_hash=True)
class ArbitraryProperties(MIOperationProperties):
    register_class: RegisterClass | None = None


ARBITRARY = mioperation_name("ARBITRARY", "", ArbitraryProperties, (KEEP, UNSCHEDULED))


def is_arbitrary(value: Value | None) -> bool:
    return isinstance(value, OpResult) and value.owner.name is ARBITRARY
