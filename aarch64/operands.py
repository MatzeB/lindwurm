"""Integer instruction fields. Shifts use LLVM's MIR encoding."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Protocol

from ir.ir import OperationName
from mir.mioperation import MIOperandSpec, MIOperationProperties
from mir.symbol import SymbolName


@dataclass(slots=True, unsafe_hash=True, kw_only=True)
class MemoryProperties(MIOperationProperties):
    align: int = 0
    volatile: bool = False


class Displacement(Protocol):
    offset: int | PageReference


@dataclass(slots=True, frozen=True)
class PageReference:
    """The same symbol on ADRP and its low operand. Private names use
    the object format's temporary label prefix."""

    symbol: SymbolName
    got: bool = False
    private: bool = False
    addend: int = 0

    def symbol_references(self, _kind: OperationName) -> tuple[SymbolName]:
        return (self.symbol,)


@dataclass(slots=True, frozen=True)
class PageOperand(MIOperandSpec):
    """ADRP label."""


@dataclass(slots=True, frozen=True)
class ImmediateOperand(MIOperandSpec):
    """Integer field, in units of step (12 for ADD, 16 for MOVZ/MOVK)."""

    bits: int
    step: int = 1
    signed: bool = False
    minimum: int = 0

    def accepts(self, value: int) -> bool:
        limit = self.step << (self.bits - self.signed)
        return (
            -limit if self.signed else self.minimum
        ) <= value < limit and value % self.step == 0


@dataclass(slots=True, frozen=True)
class FPImmediateOperand(ImmediateOperand):
    """The eight-bit immediate of FMOV: a sign, three bits of exponent and
    four of fraction (`encode_fp_immediate()`)."""


def encode_fp_immediate(bits: int, width: int) -> int | None:
    """The FMOV immediate of the half (width 16), float (32) or double (64)
    with these bits, or None if FMOV cannot make it: +-(16 + f) / 16 * 2**e
    for f in 0..15 and e in -3..4."""
    fraction_bits = {16: 10, 32: 23, 64: 52}[width]
    exponent_bits = width - 1 - fraction_bits
    bias = (1 << (exponent_bits - 1)) - 1
    sign = bits >> (width - 1)
    exponent = (bits >> fraction_bits) & ((1 << exponent_bits) - 1)
    fraction = bits & ((1 << fraction_bits) - 1)
    if fraction & ((1 << (fraction_bits - 4)) - 1) or not -3 <= exponent - bias <= 4:
        return None
    # The exponent field is NOT(b):b...b:c:d, so b:c:d is (e - 1) mod 8.
    return (
        (sign << 7)
        | (((exponent - bias - 1) & 7) << 4)
        | (fraction >> (fraction_bits - 4))
    )


def fp_immediate_value(imm: int) -> float:
    """The number an FMOV immediate stands for."""
    fraction = 16 + (imm & 15)
    exponent = (imm >> 4) & 7
    exponent = exponent + 1 if exponent <= 3 else exponent - 7
    value = fraction / 16 * 2.0**exponent
    return -value if imm >> 7 else value


@dataclass(slots=True, frozen=True)
class ExtendOperand(ImmediateOperand):
    """A W input extended before a shift of zero through four bits."""

    def accepts(self, value: int) -> bool:
        return 0 <= value < 64 and value & 7 <= 4 and (value >> 3) & 3 != 3


@dataclass(slots=True, frozen=True)
class LowOperand(ImmediateOperand):
    """Also accepts the low twelve bits of a symbol."""


@dataclass(slots=True, frozen=True)
class ShiftOperand(MIOperandSpec):
    """Kind in bits 7:6 (LSL, LSR, ASR, ROR), amount in bits 5:0."""

    width: int
    logical: bool

    def accepts(self, value: int) -> bool:
        return 0 <= value >> 6 <= (3 if self.logical else 2) and value & 63 < self.width


def element_size(value: int, width: int) -> int:
    """Smallest power-of-two period of the bits, down to two bits."""
    while width > 2:
        half = width // 2
        if (value ^ (value >> half)) & ((1 << half) - 1):
            break
        width = half
    return width


def encode_logical(value: int, width: int) -> int | None:
    """Encode an unsigned mask as N:immr:imms, or None if it cannot fit."""
    assert width in (32, 64)
    if not 0 < value < (1 << width) - 1:
        return None
    size = element_size(value, width)
    element = value & ((1 << size) - 1)
    # A rotated run of ones has a single 0-to-1 transition on the ring.
    starts = element & ~((element << 1) | (element >> (size - 1)))
    if starts.bit_count() != 1:
        return None
    rotation = (1 - starts.bit_length()) % size
    imms = (-2 * size & 63) | (element.bit_count() - 1)
    return (int(size == 64) << 12) | (rotation << 6) | imms


def decode_logical(encoding: int, width: int) -> int | None:
    """Decode LLVM's logical immediate, including redundant rotation bits."""
    assert width in (32, 64)
    if not 0 <= encoding < (4096 if width == 32 else 8192):
        return None
    length = ((encoding >> 12 << 6) | (~encoding & 63)).bit_length() - 1
    if length < 1:
        return None
    size = 1 << length
    ones = (encoding & (size - 1)) + 1
    if ones == size:
        return None
    rotation = (encoding >> 6) & (size - 1)
    run = (1 << ones) - 1
    mask = (1 << size) - 1
    element = (run | (run << size)) >> rotation & mask
    return element * (((1 << width) - 1) // mask)


@dataclass(slots=True, frozen=True)
class LogicalImmediateOperand(MIOperandSpec):
    """A repeated rotated bit mask, stored as an encoded immediate."""

    width: int

    def accepts(self, value: int) -> bool:
        return decode_logical(value, self.width) is not None
