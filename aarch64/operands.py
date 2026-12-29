"""Integer instruction fields. Shifts use LLVM's MIR encoding."""

from __future__ import annotations

from dataclasses import dataclass

from mir.mioperation import MIOperandSpec


@dataclass(slots=True, frozen=True)
class ImmediateOperand(MIOperandSpec):
    """Unsigned field, in units of step (12 for ADD, 16 for MOVZ/MOVK)."""

    bits: int
    step: int = 1

    def accepts(self, value: int) -> bool:
        return 0 <= value < self.step * (1 << self.bits) and value % self.step == 0


@dataclass(slots=True, frozen=True)
class ShiftOperand(MIOperandSpec):
    """Kind in bits 7:6 (LSL, LSR, ASR, ROR), amount in bits 5:0."""

    width: int
    logical: bool

    def accepts(self, value: int) -> bool:
        return 0 <= value >> 6 <= (3 if self.logical else 2) and value & 63 < self.width
