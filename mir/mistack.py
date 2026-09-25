from __future__ import annotations

from dataclasses import dataclass

from ir.ir import KEEP, OperationName, Type
from mir.traits import CONSTANT


@dataclass(slots=True)
class StackAddressType(Type):
    pass


@dataclass(slots=True, eq=False)
class StackObject:
    """A distinct storage object, even when another has the same size/alignment."""

    size_bytes: int
    alignment: int
    name: str | None = None
    # Fixed ABI locations, relative to entry rsp or the body's rsp. Neither
    # consumes a separately allocated local slot. Outgoing slots may overlap
    # across calls; state chains order their stores and consumers.
    incoming_offset: int | None = None
    outgoing_offset: int | None = None


FRAME_LAYOUT_OP = OperationName("FrameLayout")
FRAME_LAYOUT_OP.traits.add(CONSTANT)
FRAME_LAYOUT_OP.traits.add(KEEP)
