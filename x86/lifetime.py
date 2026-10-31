"""Whole-object lifetime boundaries retained through scheduling and coloring.

These state-threaded pseudos emit no code. Their symbolic frame addresses do
not materialize pointers. Stack contents reconstruction treats a boundary as
a fresh, undefined contents version, but only after proving complete direct
access coverage for the object. Proven scoped indirect uses can instead use
the separate region coloring described in doc/x86_stack_coloring.md.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, field

from ir.ir import Operation
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mioperation import (
    MIOperationProperties,
    ReadState,
    WriteState,
    mioperation_name,
)
from mir.traits import NO_CODE

from .operands import AddressOperand, AddressProperties


@dataclass(slots=True, unsafe_hash=True)
class LifetimeProperties(MIOperationProperties):
    address: AddressProperties = field(default_factory=AddressProperties)


LIFETIME_START = mioperation_name(
    "LIFETIME_START",
    None,
    LifetimeProperties,
    (NO_CODE,),
    namespace="x86",
    OP_state=ReadState(None, 0),
    OP_address=AddressOperand("address", 0),
    RES_state=WriteState(None, 0),
)
LIFETIME_END = mioperation_name(
    "LIFETIME_END",
    None,
    LifetimeProperties,
    (NO_CODE,),
    namespace="x86",
    OP_state=ReadState(None, 0),
    OP_address=AddressOperand("address", 0),
    RES_state=WriteState(None, 0),
)

LIFETIME_MARKERS = (LIFETIME_START, LIFETIME_END)


def discard_unused_lifetimes(
    references: Sequence[tuple[Operation, str, AddressProperties]],
) -> None:
    """Do not allocate storage for objects referenced only by markers."""
    used = {
        properties.address.symbol_or_stackaddress
        for operation, _, properties in references
        if operation.name not in LIFETIME_MARKERS and properties.address is not None
    }
    for operation, _, properties in references:
        if operation.name not in LIFETIME_MARKERS:
            continue
        assert properties.address is not None
        if properties.address.symbol_or_stackaddress not in used:
            replace_uses_with(operation.results[0], operation.operands[0].value)
            invalidate_operation(operation)
