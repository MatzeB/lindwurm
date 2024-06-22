from __future__ import annotations

from dataclasses import dataclass
from enum import Enum


@dataclass(slots=True)
class I64IMM:
    value: int


@dataclass(slots=True)
class I32IMM:
    value: int


@dataclass(slots=True)
class I16IMM:
    value: int


@dataclass(slots=True)
class I8IMM:
    value: int


@dataclass(slots=True)
class AddressMode:
    # TODO: segment register?
    offset: int = 0
    base: int = -1  # operand index or -1
    index: int = -1  # operand index or -1
    scale: int = 1


class I8Mem(AddressMode):
    size = 32


class I16Mem(AddressMode):
    size = 32


class I32Mem(AddressMode):
    size = 32


class I64Mem(AddressMode):
    size = 32


class AnyMem(AddressMode):
    size = -1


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


IMMEDIATES: dict[str, type] = {
    "ccode": CCODE,
    "i64imm": I64IMM,
    "i32imm": I32IMM,
    "i16imm": I16IMM,
    "i8imm": I8IMM,
}

BRANCH_TARGET_IMMEDIATES: set[str] = {
    "brtarget",
    "brtarget8",
    "brtarget16",
    "brtarget32",
}

ADDRESS_MODES: dict[str, type[AddressMode]] = {
    "i8mem": I8Mem,
    "i16mem": I16Mem,
    "i32mem": I32Mem,
    "i64mem": I64Mem,
    "anymem": AnyMem,
}
