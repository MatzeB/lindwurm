"""Only full-width symbolic frame addresses are reusable during selection."""

from __future__ import annotations

import pytest

from ir.ir import Operation, Value
from mir.mioperation import MIOperationName, RegisterClassResult
from mir.mistack import StackObject
from x86.gen.instructions import (
    I_LEA64_32r,
    I_LEA64r,
    LEA64_32rProperties,
    LEA64rProperties,
)
from x86.gen.registers import CLS_GR64
from x86.isel._isel_address import selected_stack_address
from x86.operands import AddressProperties, ConstantAddress, RelocationType, Segment


def _address_value(name: MIOperationName, properties: AddressProperties) -> Value:
    attributes = name.properties_type()
    assert isinstance(attributes, (LEA64rProperties, LEA64_32rProperties))
    attributes.src = properties
    operation = Operation(name, properties=attributes)
    return operation.add_result(RegisterClassResult(CLS_GR64))


@pytest.mark.parametrize("initial,offset", [(0, 8), (16, -8), (-8, 8), (8, 24)])
def test_stack_offset_keeps_object_and_original_properties(
    initial: int, offset: int
) -> None:
    slot = StackObject(32, 8)
    address = ConstantAddress(initial, RelocationType.STACK_ADDRESS, slot)
    value = _address_value(I_LEA64r, AddressProperties(address=address))
    folded = selected_stack_address(value, offset)
    assert folded is not None
    assert folded.symbol_or_stackaddress is slot
    assert folded.relocation is RelocationType.STACK_ADDRESS
    assert folded.offset == initial + offset
    assert address.offset == initial


@pytest.mark.parametrize(
    "name,base,index,segment,relocation,offset",
    [
        (I_LEA64_32r, -1, -1, None, RelocationType.STACK_ADDRESS, 0),
        (I_LEA64r, 0, -1, None, RelocationType.STACK_ADDRESS, 0),
        (I_LEA64r, -1, 0, None, RelocationType.STACK_ADDRESS, 0),
        (I_LEA64r, -1, -1, Segment.FS, RelocationType.STACK_ADDRESS, 0),
        (I_LEA64r, -1, -1, None, RelocationType.ABSOLUTE, 0),
        (I_LEA64r, -1, -1, None, RelocationType.STACK_ADDRESS, 1 << 31),
        (I_LEA64r, -1, -1, None, RelocationType.STACK_ADDRESS, -(1 << 31) - 1),
    ],
)
def test_register_truncation_segment_and_displacement_limits(
    name: MIOperationName,
    base: int,
    index: int,
    segment: Segment | None,
    relocation: RelocationType,
    offset: int,
) -> None:
    slot = StackObject(32, 8) if relocation is RelocationType.STACK_ADDRESS else None
    properties = AddressProperties(
        address=ConstantAddress(0, relocation, slot),
        base=base,
        index=index,
        segment=segment,
    )
    assert selected_stack_address(_address_value(name, properties), offset) is None
