"""What reassociation for the critical path needs of x86
(ir_transform/reassociate.py).

The families are the register forms of the associative and commutative
integer operations by width, with a LEA of base plus index counted as an
addition: `lea (%a,%b), %t` computes what `add` does, without flags.
For example `LEA64r [(#0,#1)] %a, %b` and `ADD64rr %a, %b` are both
`("add", 64)` with the operand pair (0, 1). The latencies are those of
`instruction_latency()`, and a plain load with one reader may be read from
memory by it (`x86_folded_load()`).
"""

from __future__ import annotations

from typing import cast

from ir.ir import Operation, OperationName, Value
from ir_transform.reassociate import Family, ReassociationTarget

from .gen.instructions import (
    I_ADD32rr,
    I_ADD64rr,
    I_AND32rr,
    I_AND64rr,
    I_IMUL32rr,
    I_IMUL64rr,
    I_LEA64_32r,
    I_LEA64r,
    I_MOV32rm,
    I_MOV64rm,
    I_OR32rr,
    I_OR64rr,
    I_XOR32rr,
    I_XOR64rr,
)
from .latency import instruction_latency
from .operands import AddressProperties, MemorySourceProperties, RelocationType
from .register_pressure import x86_pressure_banks

_REGISTER_FORMS: dict[OperationName, tuple[str, int]] = {
    I_ADD64rr: ("add", 64),
    I_ADD32rr: ("add", 32),
    I_AND64rr: ("and", 64),
    I_AND32rr: ("and", 32),
    I_OR64rr: ("or", 64),
    I_OR32rr: ("or", 32),
    I_XOR64rr: ("xor", 64),
    I_XOR32rr: ("xor", 32),
    I_IMUL64rr: ("mul", 64),
    I_IMUL32rr: ("mul", 32),
}
_LEAS: dict[OperationName, tuple[str, int]] = {
    I_LEA64r: ("add", 64),
    I_LEA64_32r: ("add", 32),
}


def x86_family(operation: Operation) -> Family | None:
    """The associative kind of `operation` with its operand pair, or None."""
    kind = _REGISTER_FORMS.get(operation.name)
    if kind is not None:
        return (kind, 0, 1) if len(operation.operands) == 2 else None
    kind = _LEAS.get(operation.name)
    if kind is None or len(operation.operands) != 2:
        return None
    lea = cast(MemorySourceProperties, operation.properties).src
    assert isinstance(lea, AddressProperties)
    constant = lea.address
    if (
        lea.base is None
        or lea.index is None
        or lea.base == lea.index
        or lea.scale != 0
        or lea.segment is not None
        or (
            constant is not None
            and (
                constant.offset != 0
                or constant.relocation is not RelocationType.ABSOLUTE
                or constant.symbol_or_stackaddress is not None
            )
        )
    ):
        return None
    return (kind, lea.base, lea.index)


def x86_folded_load(value: Value) -> bool:
    """A plain load with one reader, which can read the memory itself."""
    owner = value.owner
    return (
        isinstance(owner, Operation)
        and owner.name in (I_MOV64rm, I_MOV32rm)
        and len(value.uses) == 1
    )


X86_REASSOCIATION = ReassociationTarget(
    family=x86_family,
    latency=instruction_latency,
    folded_load=x86_folded_load,
    banks=x86_pressure_banks,
)
