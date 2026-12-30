"""Constant-pool entries of a function and the rule that loads float
constants from them.

The pool of an MIFunction holds private globals named after the function
and their contents (`pool_name_prefix()`), interned by exact bits and
emitted with the function. `R_POOL_FLOAT_CONSTANTS` turns an `I_FConst` of
float or double into a load from such an entry, unless the target selects
it directly (`ScalarLegalizationPolicy.float_immediate()`).
"""

from __future__ import annotations

from ir.ir import Operation
from isel import matchers as g
from isel.generic_build import build_constant
from isel.generic_ops import (
    FConstProperties,
    I_FConst,
    I_Load,
    LegalizedScalarType,
    LoadProperties,
)
from isel.legalize import ScalarLegalizationContext
from isel.rewrite import RewriteRule
from isel.rewrite_utils import append_operation
from llvm_ir.constants import ConstantFP, ConstantInt, ConstantVector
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


def pool_name_prefix(function_name: str) -> str:
    """The start of every constant-pool name of a function.

    A pool entry is named after its function and contents, with a suffix
    that steps around symbols of the source module. Only symbols with this
    prefix can therefore change a name, which is what lets a MIR capture
    reserve just those.
    """
    return f"const.{function_name}."


def float_pool_entry(function: MIFunction, typ: Type, bits: int) -> GlobalVariable:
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
    """Intern `size` bits (64, 128, 256 or 512) in the MIR pool, aligned to
    their size: 8 bytes for a D register, 16 for a Q or XMM one, 32 and 64
    for whole cache lines of YMM and ZMM ones."""
    assert size in (64, 128, 256, 512) and 0 <= bits < 1 << size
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
    assert isinstance(operation.properties, FConstProperties)
    typ = g.value_type(operation.results[0])
    if typ not in (typ_float, typ_double):
        return False
    bits = operation.properties.bits
    if ctx.policy.float_immediate(typ, bits):
        return False
    entry = float_pool_entry(function, typ, bits)
    pointer = build_constant(function, entry, LegalizedScalarType(PointerType(0), 64))
    block = operation.block
    arbitrary = Operation(ARBITRARY_STATE, block, MIOperationProperties())
    state = arbitrary.add_result(type_state)
    append_operation(block, arbitrary)
    # Keep the data result identity, including its current type and uses.
    operation.name = I_Load
    operation.properties = LoadProperties(align=entry.alignment)
    operation.add_operand(pointer)
    operation.add_operand(state)
    operation.add_result(type_state)  # Unused: nothing can modify the pool.
    return True


R_POOL_FLOAT_CONSTANTS = RewriteRule(_legalize_float_constant, operations=(I_FConst,))
