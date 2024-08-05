from __future__ import annotations

from dataclasses import dataclass
from enum import Enum

from ir.mioperation import MIOperandSpec


@dataclass(slots=True, unsafe_hash=True)
class AddressProperties:
    # TODO: segment register?
    offset: int = 0
    base: int = -1  # operand index or -1
    index: int = -1  # operand index or -1
    scale: int = 0  # po2-scale (aka how much to left-shift "index" value)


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


@dataclass(slots=True, frozen=True)
class Relocation:
    symbol: str


CCODE_ASMNAME: dict[CCODE, str] = {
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


CCODE_INVERTED: dict[CCODE, CCODE] = {
    CCODE.BELOW: CCODE.ABOVE,
    CCODE.EQUAL: CCODE.EQUAL,
    CCODE.BELOW_EQUAL: CCODE.ABOVE_EQUAL,
    CCODE.LESS: CCODE.GREATER_EQUAL,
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


@dataclass(slots=True, frozen=True)
class CCodeOperand(MIOperandSpec):
    pass


@dataclass(slots=True, frozen=True)
class AddressOperand(MIOperandSpec):
    size: int


@dataclass(slots=True, frozen=True)
class BranchTargetOperand(MIOperandSpec):
    operand_index: int
    size: int


@dataclass(slots=True, frozen=True)
class CallTargetOperand(MIOperandSpec):
    pass
