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

    # After `ucomiss`/`ucomisd`, which sets ZF, PF and CF all three for an
    # unordered pair, the relations of floating-point operands, libfirm's
    # scheme. The low four bits are the hardware condition. FLOAT marks a
    # condition on floating-point flags: inverting one for swapped operands
    # has to keep the unordered case where it was, which the integer
    # conditions cannot say. FLOAT_PARITY also needs PF, which no single
    # instruction tests with another flag: a branch on one is two jumps, a
    # byte or a move two instructions and a combination.
    FLOAT = 0x10
    FLOAT_PARITY = 0x20

    FLOAT_UNORDERED_BELOW = FLOAT | BELOW  # CF=1
    FLOAT_UNORDERED_BELOW_EQUAL = FLOAT | BELOW_EQUAL  # ZF=1 or CF=1
    FLOAT_UNORDERED_EQUAL = FLOAT | EQUAL  # ZF=1
    FLOAT_UNORDERED = FLOAT | PARITY  # PF=1
    FLOAT_ABOVE_EQUAL = NEGATED | FLOAT_UNORDERED_BELOW  # CF=0
    FLOAT_ABOVE = NEGATED | FLOAT_UNORDERED_BELOW_EQUAL  # ZF=0 and CF=0
    FLOAT_ORDERED_NOT_EQUAL = NEGATED | FLOAT_UNORDERED_EQUAL  # ZF=0
    FLOAT_ORDERED = NEGATED | FLOAT_UNORDERED  # PF=0

    FLOAT_BELOW = FLOAT_PARITY | FLOAT | BELOW  # PF=0 and CF=1
    FLOAT_BELOW_EQUAL = FLOAT_PARITY | FLOAT | BELOW_EQUAL  # PF=0 and (ZF or CF)
    FLOAT_EQUAL = FLOAT_PARITY | FLOAT | EQUAL  # PF=0 and ZF=1
    FLOAT_UNORDERED_ABOVE_EQUAL = NEGATED | FLOAT_BELOW  # PF=1 or CF=0
    FLOAT_UNORDERED_ABOVE = NEGATED | FLOAT_BELOW_EQUAL  # PF=1 or (ZF=0, CF=0)
    FLOAT_NOT_EQUAL = NEGATED | FLOAT_EQUAL  # PF=1 or ZF=0


def ccode_hardware(ccode: CCODE) -> CCODE:
    """The condition an instruction encodes for `ccode`: for a FLOAT_PARITY
    one, the part besides the parity flag."""
    return CCODE(ccode.value & 0xF)


def ccode_needs_parity(ccode: CCODE) -> bool:
    """Whether `ccode` also tests the parity flag: PF=0 and the hardware
    condition, or negated, PF=1 or it."""
    return bool(ccode.value & CCODE.FLOAT_PARITY.value)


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
    # Unordered stays unordered with the operands swapped.
    CCODE.FLOAT_UNORDERED_BELOW: CCODE.FLOAT_UNORDERED_ABOVE,
    CCODE.FLOAT_UNORDERED_BELOW_EQUAL: CCODE.FLOAT_UNORDERED_ABOVE_EQUAL,
    CCODE.FLOAT_UNORDERED_ABOVE: CCODE.FLOAT_UNORDERED_BELOW,
    CCODE.FLOAT_UNORDERED_ABOVE_EQUAL: CCODE.FLOAT_UNORDERED_BELOW_EQUAL,
    CCODE.FLOAT_BELOW: CCODE.FLOAT_ABOVE,
    CCODE.FLOAT_BELOW_EQUAL: CCODE.FLOAT_ABOVE_EQUAL,
    CCODE.FLOAT_ABOVE: CCODE.FLOAT_BELOW,
    CCODE.FLOAT_ABOVE_EQUAL: CCODE.FLOAT_BELOW_EQUAL,
    CCODE.FLOAT_EQUAL: CCODE.FLOAT_EQUAL,
    CCODE.FLOAT_NOT_EQUAL: CCODE.FLOAT_NOT_EQUAL,
    CCODE.FLOAT_UNORDERED_EQUAL: CCODE.FLOAT_UNORDERED_EQUAL,
    CCODE.FLOAT_ORDERED_NOT_EQUAL: CCODE.FLOAT_ORDERED_NOT_EQUAL,
    CCODE.FLOAT_UNORDERED: CCODE.FLOAT_UNORDERED,
    CCODE.FLOAT_ORDERED: CCODE.FLOAT_ORDERED,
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
