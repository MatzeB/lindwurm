"""x86 scalar carriers, operation legality and float constant materialization."""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import fields, is_dataclass

from ir.ir import Operation, OperationName
from isel import generic_ops as ops
from isel import matchers as g
from isel.extensions import ExtensionKind
from isel.generic_build import build_constant
from isel.generic_ops import (
    LegalizedScalarType,
)
from isel.legalize import (
    R_FORM_EXTENDING_LOAD,
    SCALAR_LEGALIZATION_RULES,
    ScalarLegalizationContext,
    ScalarLegalizationPolicy,
)
from isel.rewrite import RewriteRule
from isel.rewrite_utils import append_operation
from isel.wide_integers import WideIntegerPolicy
from llvm_ir.constants import ConstantFP, ConstantInt, ConstantVector
from llvm_ir.data_layout import DataLayout
from llvm_ir.globals import GlobalVariable
from llvm_ir.linkage import Linkage
from llvm_ir.types import (
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
)
from llvm_ir.unnamed_addr import UnnamedAddr
from mir.arbitrary import ARBITRARY_STATE
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties
from mir.mistate import type_state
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


def pool_name_prefix(function_name: str) -> str:
    """The start of every constant-pool name of a function.

    A pool entry is named after its function and contents, with a suffix
    that steps around symbols of the source module. Only symbols with this
    prefix can therefore change a name, which is what lets a MIR capture
    reserve just those.
    """
    return f"const.{function_name}."


def _float_pool_entry(function: MIFunction, typ: Type, bits: int) -> GlobalVariable:
    """Intern exact bits in the MIR pool, without modifying the LLVM module."""
    assert typ in (typ_float, typ_double)
    width = 32 if typ is typ_float else 64
    assert 0 <= bits < 1 << width
    base = f"{pool_name_prefix(function.name)}f{width}.{bits:0{width // 4}x}"
    symbols = g.function_declaration(function).parent.symbols
    name, suffix = base, 0
    while name in symbols:
        suffix += 1
        name = f"{base}.{suffix}"
    for entry in function.constant_pool:
        if isinstance(entry, GlobalVariable) and entry.name == name:
            return entry
    entry = GlobalVariable(
        type=typ,
        name=name,
        linkage=Linkage.PRIVATE,
        thread_local_mode=None,
        constant=True,
        initializer=ConstantFP(type=typ, bits=bits),
        dso_local=True,
        unnamed_addr=UnnamedAddr.GLOBAL,
    )
    entry.alignment = width // 8
    function.constant_pool.append(entry)
    return entry


def vector_pool_entry(
    function: MIFunction, bits: int, size: int = 128
) -> GlobalVariable:
    """Intern `size` bits (128, 256 or 512) in the MIR pool, aligned to their
    size: 16 bytes for SSE loads, 32 and 64 for whole cache lines of YMM and
    ZMM ones."""
    assert size in (128, 256, 512) and 0 <= bits < 1 << size
    base = f"{pool_name_prefix(function.name)}v{size}.{bits:0{size // 4}x}"
    symbols = g.function_declaration(function).parent.symbols
    name, suffix = base, 0
    while name in symbols:
        suffix += 1
        name = f"{base}.{suffix}"
    for entry in function.constant_pool:
        if isinstance(entry, GlobalVariable) and entry.name == name:
            return entry
    qword = IntegerType(64)
    halves = [(bits >> shift) & ((1 << 64) - 1) for shift in range(0, size, 64)]
    typ = VectorType(qword, size // 64)
    entry = GlobalVariable(
        type=typ,
        name=name,
        linkage=Linkage.PRIVATE,
        thread_local_mode=None,
        constant=True,
        initializer=ConstantVector(
            typ,
            [ConstantInt(qword, h - (1 << 64) if h >> 63 else h) for h in halves],
        ),
        dso_local=True,
        unnamed_addr=UnnamedAddr.GLOBAL,
    )
    entry.alignment = size // 8
    function.constant_pool.append(entry)
    return entry


def _legalize_float_constant(
    ctx: ScalarLegalizationContext, operation: Operation
) -> bool:
    function = ctx.function
    assert not operation.operands and len(operation.results) == 1
    assert isinstance(operation.properties, ops.FConstProperties)
    typ = g.value_type(operation.results[0])
    if typ not in (typ_float, typ_double):
        return False
    bits = operation.properties.bits
    if bits == 0:
        # +0.0 is directly selectable as a zeroing idiom. -0.0 is not.
        return False
    entry = _float_pool_entry(function, typ, bits)
    pointer = build_constant(function, entry, LegalizedScalarType(PointerType(0), 64))
    block = operation.block
    arbitrary = Operation(ARBITRARY_STATE, block, MIOperationProperties())
    state = arbitrary.add_result(type_state)
    append_operation(block, arbitrary)
    # Keep the data result identity, including its current type and uses.
    operation.name = ops.I_Load
    operation.properties = ops.LoadProperties(align=entry.alignment)
    operation.add_operand(pointer)
    operation.add_operand(state)
    operation.add_result(type_state)  # Unused: nothing can modify the pool.
    return True


R_POOL_FLOAT_CONSTANTS = RewriteRule(
    _legalize_float_constant, operations=(ops.I_FConst,)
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
