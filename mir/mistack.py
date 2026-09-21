from __future__ import annotations

from dataclasses import dataclass

from ir.ir import OperationName, Type
from mir.traits import CONSTANT, KEEP


@dataclass(slots=True)
class StackAddressType(Type):
    pass


@dataclass(slots=True, eq=False)
class StackObject:
    """A distinct storage object, even when another has the same size/alignment."""

    size_bytes: int
    alignment: int
    name: str | None = None


FRAME_LAYOUT_OP = OperationName("FrameLayout")
FRAME_LAYOUT_OP.traits.add(CONSTANT)
FRAME_LAYOUT_OP.traits.add(KEEP)
