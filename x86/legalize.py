"""x86 scalar carriers and integer operation legality for generic MIR."""

from __future__ import annotations

from ir.ir import OperationName
from isel import generic_ops as ops
from isel.legalize import ScalarLegalizationPolicy
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import PointerType

_WIDENED_BINARY = (
    ops.I_Add,
    ops.I_Sub,
    ops.I_Mul,
    ops.I_And,
    ops.I_Or,
    ops.I_Xor,
)


class X86ScalarLegalization(ScalarLegalizationPolicy):
    def carrier_bits(self, source_bits: int) -> int | None:
        if 1 <= source_bits <= 32:
            return 32
        if source_bits <= 64:
            return 64
        return None

    def pointer_carrier_bits(
        self, source_type: PointerType, layout: DataLayout
    ) -> int | None:
        if source_type.address_space_id != 0 or layout.pointer_size_bits(0) != 64:
            return None
        return 64

    def comparison_bits(self, source_bits: int) -> int | None:
        if source_bits in (8, 16, 32, 64):
            return source_bits
        return self.carrier_bits(source_bits)

    def binary_bits(self, name: OperationName, source_bits: int) -> int | None:
        if name not in _WIDENED_BINARY:
            return None
        return self.carrier_bits(source_bits)

    def memory_bits(self, source_bits: int) -> int | None:
        access_bits = ((source_bits + 7) // 8) * 8
        if access_bits not in (8, 16, 32, 64):
            return None
        return access_bits

    def abi_extension_bits(self, source_bits: int) -> int | None:
        # LLVM's x86-64 signext/zeroext parameter and result contract reaches
        # 32 bits; the upper half of a 64-bit argument register is separate.
        return 32 if source_bits < 32 else None


X86_SCALAR_LEGALIZATION = X86ScalarLegalization()
