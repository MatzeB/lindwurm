"""x86 scalar integer legality choices for the generic MIR legalizer."""

from __future__ import annotations

from ir.ir import OperationName
from isel import generic_ops as ops
from isel.legalize import IntegerLegalizationPolicy

_WIDENED_BINARY = (
    ops.I_Add,
    ops.I_Sub,
    ops.I_Mul,
    ops.I_And,
    ops.I_Or,
    ops.I_Xor,
)


class X86IntegerLegalization(IntegerLegalizationPolicy):
    def carrier_bits(self, source_bits: int) -> int | None:
        if 1 <= source_bits <= 32:
            return 32
        if source_bits <= 64:
            return 64
        return None

    def comparison_bits(self, source_bits: int) -> int | None:
        if source_bits in (8, 16, 32, 64):
            return source_bits
        return self.carrier_bits(source_bits)

    def binary_bits(self, name: OperationName, source_bits: int) -> int | None:
        if name not in _WIDENED_BINARY:
            return None
        return self.carrier_bits(source_bits)

    def memory_bits(self, source_bits: int) -> int:
        access_bits = ((source_bits + 7) // 8) * 8
        if access_bits not in (8, 16, 32, 64):
            raise ValueError(
                f"x86 cannot legalize i{source_bits} memory access "
                f"({access_bits} bits) yet"
            )
        return access_bits

    def abi_extension_bits(self, source_bits: int) -> int | None:
        # LLVM's x86-64 signext/zeroext parameter and result contract reaches
        # 32 bits; the upper half of a 64-bit argument register is separate.
        return 32 if source_bits < 32 else None


X86_INTEGER_LEGALIZATION = X86IntegerLegalization()
