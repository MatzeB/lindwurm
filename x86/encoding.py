from __future__ import annotations

from collections.abc import Iterable, Sequence
from dataclasses import dataclass
from enum import Enum

from mir.mioperation import MIOperandSpec, remapped_operand_index
from mir.mistack import StackObject


class RelocationType(Enum):
    ABSOLUTE = 0
    RIPREL = 1
    GOTPCREL = 2
    STACK_ADDRESS = 3
    PLT = 4


@dataclass(slots=True, unsafe_hash=True)
class ConstantAddress:
    offset: int
    relocation: RelocationType = RelocationType.ABSOLUTE
    symbol_or_stackaddress: str | StackObject | None = None

    def frame_objects(self) -> Iterable[StackObject | None]:
        if isinstance(self.symbol_or_stackaddress, StackObject):
            yield self.symbol_or_stackaddress
        elif self.relocation is RelocationType.STACK_ADDRESS:
            yield None


@dataclass(slots=True, unsafe_hash=True)
class AddressProperties:
    address: ConstantAddress | None = None
    base: int = -1  # operand index or -1
    index: int = -1  # operand index or -1
    scale: int = 0  # po2-scale (aka how much to left-shift "index" value)

    def frame_objects(self) -> Iterable[StackObject | None]:
        if self.address is not None:
            yield from self.address.frame_objects()

    def operand_indices(self) -> Iterable[int]:
        return (self.base, self.index)

    def remap_operands(self, mapping: Sequence[int | None]) -> None:
        self.base = remapped_operand_index(mapping, self.base)
        self.index = remapped_operand_index(mapping, self.index)


class CCODE(Enum):
    NEGATED = 0x1

    OVERFLOW = 0x0
    BELOW = 0x2
    CARRY = BELOW
    EQUAL = 0x4
    BELOW_EQUAL = 0x6
    SIGN = 0x8
    PARITY = 0xA
    LESS = 0xC
    LESS_EQUAL = 0xE

    NOT_OVERFLOW = NEGATED | OVERFLOW
    ABOVE_EQUAL = NEGATED | BELOW
    NOT_EQUAL = NEGATED | EQUAL
    ABOVE = NEGATED | BELOW_EQUAL
    NOT_SIGN = NEGATED | SIGN
    NOT_PARITY = NEGATED | PARITY
    GREATER_EQUAL = NEGATED | LESS
    GREATER = NEGATED | LESS_EQUAL


CCODE_ASMNAME: dict[CCODE, str] = {
    CCODE.OVERFLOW: "o",
    CCODE.NOT_OVERFLOW: "no",
    CCODE.SIGN: "s",
    CCODE.NOT_SIGN: "ns",
    CCODE.PARITY: "p",
    CCODE.NOT_PARITY: "np",
    CCODE.EQUAL: "e",
    CCODE.NOT_EQUAL: "ne",
    CCODE.LESS: "l",
    CCODE.LESS_EQUAL: "le",
    CCODE.GREATER: "g",
    CCODE.GREATER_EQUAL: "ge",
    CCODE.BELOW: "b",
    CCODE.BELOW_EQUAL: "be",
    CCODE.ABOVE: "a",
    CCODE.ABOVE_EQUAL: "ae",
}


# The condition that holds for swapped operands: `a < b` is `b > a`. This is
# not the negation, which is `CCODE.NEGATED` toggled.
CCODE_INVERTED: dict[CCODE, CCODE] = {
    CCODE.BELOW: CCODE.ABOVE,
    CCODE.EQUAL: CCODE.EQUAL,
    CCODE.BELOW_EQUAL: CCODE.ABOVE_EQUAL,
    CCODE.LESS: CCODE.GREATER,
    CCODE.LESS_EQUAL: CCODE.GREATER_EQUAL,
    CCODE.ABOVE_EQUAL: CCODE.BELOW_EQUAL,
    CCODE.NOT_EQUAL: CCODE.NOT_EQUAL,
    CCODE.ABOVE: CCODE.BELOW,
    CCODE.GREATER_EQUAL: CCODE.LESS_EQUAL,
    CCODE.GREATER: CCODE.LESS,
}


@dataclass(slots=True, frozen=True)
class ImmediateOperand(MIOperandSpec):
    size: int
    symbolic: bool = False


@dataclass(slots=True, frozen=True)
class CCodeOperand(MIOperandSpec):
    pass


@dataclass(slots=True, frozen=True)
class AddressOperand(MIOperandSpec):
    size: int


@dataclass(slots=True, frozen=True)
class BranchTargetOperand(MIOperandSpec):
    """Encoding of the target selected by the opcode's `control_flow`."""

    size: int


@dataclass(slots=True, frozen=True)
class CallTargetOperand(MIOperandSpec):
    pass
