"""`ARBITRARY`: a value whose bits nobody may rely on.

What LLVM's IMPLICIT_DEF is for, but never live. Scalar legalization uses
it for `undef` and `poison`, retaining their legalized result type until
instruction selection assigns a register class. Selection also uses it on
edges into a landing pad, whose fixed-register arguments the unwinder sets.
It emits no code.

After selection there is one per register class, in the start block: KEEP
keeps it there when nothing reads it and away from CSE, and as UNSCHEDULED it has no
position of its own, which also keeps placement from moving it. The result
carries its class in its own type; the class is a property too, so the
definitions of different classes print apart.

There is also one of the state type, without a class (printed `state`). An
operation that takes it as its state operand is ordered after nothing: a load
of data no store reaches, the constant pool or the GOT, which may therefore
move and be recreated like a pure operation, as long as nothing reads its state
result. Frame setup in hand-written MIR without a state argument takes it
too (`frame_setup()` in mir/mistack.py).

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
from typing import TYPE_CHECKING

from ir.ir import KEEP, Operation, Value
from mir.register import RegisterClass

from .mioperation import MIOperationProperties, RegisterClassResult, mioperation_name
from .mistate import StateType, type_state
from .traits import UNSCHEDULED

if TYPE_CHECKING:
    from .mifunction import MIFunction


@dataclass(slots=True, unsafe_hash=True)
class ArbitraryProperties(MIOperationProperties):
    register_class: RegisterClass | None = None


ARBITRARY = mioperation_name(
    "arbitrary",
    None,
    ArbitraryProperties,
    (KEEP, UNSCHEDULED),
    namespace="generic",
)


def is_arbitrary(value: Value | None) -> bool:
    return value is not None and value.owner.name is ARBITRARY


def arbitrary_state(function: MIFunction) -> Value:
    """The function's ARBITRARY value of the state type, made in the start
    block if it has none yet."""
    entry = function.entry()
    for operation in entry.operations:
        if (
            operation.name is ARBITRARY
            and operation.results
            and isinstance(operation.results[0].type, StateType)
        ):
            return operation.results[0]
    operation = Operation(ARBITRARY, entry, ArbitraryProperties())
    entry.operations.insert(0, operation)
    return operation.add_result(type_state)


def arbitrary_value(function: MIFunction, register_class: RegisterClass) -> Value:
    """The function's ARBITRARY value of `register_class`, made in the start
    block if it has none yet."""
    entry = function.entry()
    for operation in entry.operations:
        if (
            operation.name is ARBITRARY
            and operation.props(ArbitraryProperties).register_class is register_class
        ):
            return operation.results[0]
    operation = Operation(ARBITRARY, entry, ArbitraryProperties(register_class))
    value = operation.add_result(RegisterClassResult(register_class))
    entry.operations.insert(0, operation)
    return value
