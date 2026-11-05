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

from ir.ir import INVALID_BLOCK, Operation
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mifunction import MIFunction
from mir.mioperation import (
    MIOperationProperties,
    ReadState,
    WriteState,
    mioperation_name,
)
from mir.stack_model import StackContentsType
from mir.traits import NO_CODE

from .mutate import insert_before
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


# A boundary's undefined contents version can outlive its symbolic address.
# After coloring, keep that definition without requiring a physical frame.
LIFETIME_CONTENTS = mioperation_name(
    "LIFETIME_CONTENTS", None, MIOperationProperties, (NO_CODE,), namespace="x86"
)


def discard_lifetimes(function: MIFunction) -> None:
    """Drop addresses/readiness after contents reconstruction and coloring.

    Forward memory state. Retain any fresh contents versions as a NO_CODE
    definition, since subsequent accesses and joins may still consume them.
    No boundary materializes an address or needs a physical frame.
    """
    for block in function:
        for operation in tuple(block.operations):
            if operation.name not in LIFETIME_MARKERS:
                continue
            if len(operation.results) > 1:
                contents = Operation(
                    LIFETIME_CONTENTS, INVALID_BLOCK, MIOperationProperties()
                )
                for result in operation.results[1:]:
                    assert isinstance(result.type, StackContentsType)
                    replace_uses_with(result, contents.add_result(result.type))
                insert_before(operation, contents)
            replace_uses_with(operation.results[0], operation.operands[0].value)
            invalidate_operation(operation)
