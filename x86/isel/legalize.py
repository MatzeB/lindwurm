"""x86 scalar carriers, operation legality and float constant materialization."""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import fields, is_dataclass

from ir.ir import OperationName
from isel import generic_ops as ops
from isel.extensions import ExtensionKind
from isel.legalize import (
    R_FORM_EXTENDING_LOAD,
    SCALAR_LEGALIZATION_RULES,
    ScalarLegalizationContext,
    ScalarLegalizationPolicy,
)
from isel.pool_entries import R_POOL_FLOAT_CONSTANTS
from isel.rewrite import RewriteRule
from isel.wide_integers import WideIntegerPolicy
from llvm_ir.data_layout import DataLayout
from llvm_ir.globals import GlobalVariable
from llvm_ir.types import (
    PointerType,
    Type,
)
from mir.mifunction import MIFunction
from x86.gen.instructions import (
    I_MOV32rm,
    I_MOVSX32rm8,
    I_MOVSX32rm16,
    I_MOVSX64rm8,
    I_MOVSX64rm16,
    I_MOVSX64rm32,
    I_MOVZX32rm8,
    I_MOVZX32rm16,
)
from x86.operands import SEGMENT_ADDRESS_SPACES, AddressProperties, ConstantAddress

_SIGNED = ExtensionKind.SIGN
_ZERO = ExtensionKind.ZERO
EXTENDING_LOAD_FORMS = {
    (_SIGNED, 8, 32): I_MOVSX32rm8,
    (_SIGNED, 8, 64): I_MOVSX64rm8,
    (_SIGNED, 16, 32): I_MOVSX32rm16,
    (_SIGNED, 16, 64): I_MOVSX64rm16,
    (_SIGNED, 32, 64): I_MOVSX64rm32,
    (_ZERO, 8, 32): I_MOVZX32rm8,
    (_ZERO, 8, 64): I_MOVZX32rm8,
    (_ZERO, 16, 32): I_MOVZX32rm16,
    (_ZERO, 16, 64): I_MOVZX32rm16,
    (_ZERO, 32, 64): I_MOV32rm,
}


_WIDENED_BINARY = (
    ops.I_Add,
    ops.I_Sub,
    ops.I_Mul,
    ops.I_And,
    ops.I_Or,
    ops.I_Xor,
)


X86_SCALAR_RULES = (
    *SCALAR_LEGALIZATION_RULES,
    R_POOL_FLOAT_CONSTANTS,
    R_FORM_EXTENDING_LOAD,
)


class X86ScalarLegalization(ScalarLegalizationPolicy):
    def __init__(
        self, rules: Iterable[RewriteRule[ScalarLegalizationContext]] = X86_SCALAR_RULES
    ) -> None:
        # A plain 32-bit load already zeroes the upper half.
        super().__init__(
            rules,
            extending_load_forms=frozenset(EXTENDING_LOAD_FORMS) - {(_ZERO, 32, 64)},
        )

    def carrier_bits(self, source_bits: int) -> int | None:
        if 1 <= source_bits <= 32:
            return 32
        if source_bits <= 64:
            return 64
        return None

    def pointer_carrier_bits(
        self, source_type: PointerType, layout: DataLayout
    ) -> int | None:
        space = source_type.address_space_id
        if (
            space != 0 and space not in SEGMENT_ADDRESS_SPACES
        ) or layout.pointer_size_bits(space) != 64:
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

    def float_immediate(self, typ: Type, bits: int) -> bool:
        # +0.0 is directly selectable as a zeroing idiom. -0.0 is not.
        return bits == 0

    def abi_extension_bits(self, source_bits: int) -> int | None:
        # LLVM's x86-64 signext/zeroext parameter and result contract reaches
        # 32 bits; the upper half of a 64-bit argument register is separate.
        return 32 if source_bits < 32 else None


X86_SCALAR_LEGALIZATION = X86ScalarLegalization()
# Carry chains of wide integers are `adc` and `sbb` (x86/isel/_isel_carry.py).
X86_WIDE_INTEGERS = WideIntegerPolicy(carry_operations=True)


def prune_constant_pool(function: MIFunction) -> None:
    """Drop constants whose only users were absorbed during selection.

    Inspect final address properties, including folded memory operands; a
    folded load need not have an individually selected global-address value.
    Pool entries currently contain scalar literals and cannot reference each
    other.
    """
    symbols: set[str] = set()
    for block in function:
        for operation in block:
            properties = operation.properties
            if not is_dataclass(properties) or isinstance(properties, type):
                continue
            for field in fields(properties):
                address = getattr(properties, field.name)
                if isinstance(address, AddressProperties):
                    address = address.address
                if isinstance(address, ConstantAddress) and isinstance(
                    address.symbol_or_stackaddress, str
                ):
                    symbols.add(address.symbol_or_stackaddress)
    function.constant_pool[:] = [
        entry
        for entry in function.constant_pool
        if not isinstance(entry, GlobalVariable) or entry.name in symbols
    ]
