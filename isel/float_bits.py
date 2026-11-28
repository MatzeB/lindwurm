"""Floating-point values that are only bits on their way.

`select_float_constant_bits()` selects the bits of a floating-point select
of two constants that is only stored as an integer, where the target does
such selects in integer registers: `select c, 1.0, 0.0` becomes
`bitcast (select c, 0x3ff0000000000000, 0)`, whose constants are integer
immediates rather than constant-pool loads moved to integer registers.
`store_value_type()` stores the source of a bitcast instead of its
result, and `store_float_constant_bits()` a floating-point constant whose
bits fit a store immediate as that integer. doc/load_store_combining.md,
"Floating-point bits", has the reasoning.
"""

from __future__ import annotations

from ir.ir import Operation, OpOperand
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build_iconst, build_value, function_of
from isel.generic_ops import CastProperties, MemoryAccessProperties, SelectProperties
from llvm_ir.types import IntegerType, PointerType, typ_double, typ_float


def select_float_constant_bits(operation: Operation) -> bool:
    """`select c, FC1, FC2` of floats or doubles, on a condition that is not
    a floating-point comparison and that only stores read, as the integer
    select of their bits, which the stores then store. A value computed
    with would need moving to a vector register again, and its integer
    select could become arithmetic on the condition that no branch replaces
    where a CMOV of the arms would become one; with one arm computed, the
    select may become a branch that computes the arm on its path alone."""
    if operation.name is not ops.I_Select:
        return False
    condition, true, false = g.data_inputs(operation)
    typ = g.value_type(operation.results[0])
    if typ not in (typ_float, typ_double) or g.matches(condition, ops.I_FCmp):
        # A select on a floating-point comparison stays in vector registers.
        return False
    for use in operation.results[0].uses:
        if (
            not isinstance(use, OpOperand)
            or use.owner.name is not ops.I_Store
            or use is not use.owner.operands[0]
        ):
            return False
    true_bits, false_bits = g.float_constant_bits(true), g.float_constant_bits(false)
    if true_bits is None or false_bits is None:
        return False
    integer = IntegerType(32 if typ is typ_float else 64)
    arms = []
    for bits in (true_bits, false_bits):
        if bits >> (integer.bits - 1):
            bits -= 1 << integer.bits
        arms.append(build_iconst(function_of(operation), integer, bits))
    hints = operation.props(SelectProperties)
    block = operation.block
    select = build_value(
        block,
        ops.I_Select,
        integer,
        (condition, *arms),
        SelectProperties(
            probabilities=hints.probabilities,
            unpredictable=hints.unpredictable,
            profiled=hints.profiled,
        ),
        simplify=False,
    )
    cast = build_value(
        block, ops.I_BitCast, typ, (select,), CastProperties(), simplify=False
    )
    replace_uses_with(operation.results[0], cast)
    invalidate_operation(operation)
    return True


def _scalar(typ: object) -> bool:
    return (
        isinstance(typ, (IntegerType, PointerType))
        or typ is typ_float
        or typ is typ_double
    )


def store_value_type(operation: Operation) -> bool:
    """`store (bitcast V), P` as `store V, P`: the same bytes, the cast's
    poison V's. Scalars only; the store is neither volatile nor atomic."""
    if operation.name is not ops.I_Store:
        return False
    access = operation.props(MemoryAccessProperties)
    if access.volatile or access.ordering is not None:
        return False
    value = operation.operands[0].value
    if not g.matches(value, ops.I_BitCast):
        return False
    source = g.data_inputs(g.operation(value))[0]
    if not _scalar(g.value_type(value)) or not _scalar(g.value_type(source)):
        return False
    operation.operands[0].set(source)
    cast = g.operation(value)
    if not cast.results[0].uses:
        invalidate_operation(cast)
    return True


def store_float_constant_bits(operation: Operation, immediate_bits: int) -> bool:
    """`store FC, P` of a float or double constant as the store of the
    integer of its bits, where those fit a signed immediate of
    `immediate_bits`, the widest the target stores directly: one store of an
    immediate in place of a constant-pool load or a zeroing idiom and a
    store (LLVM's DAGCombiner, replaceStoreOfFPConstant). Wider bits would
    need a register of their own, a general register in place of an XMM one
    and no shorter. The store is neither volatile nor atomic."""
    if operation.name is not ops.I_Store:
        return False
    access = operation.props(MemoryAccessProperties)
    if access.volatile or access.ordering is not None:
        return False
    value = operation.operands[0].value
    bits = g.float_constant_bits(value)
    typ = g.value_type(value)
    if bits is None or typ not in (typ_float, typ_double):
        return False
    width = 32 if typ is typ_float else 64
    if bits >> (width - 1):
        bits -= 1 << width
    if not -(1 << (immediate_bits - 1)) <= bits < 1 << (immediate_bits - 1):
        return False
    constant = build_iconst(function_of(operation), IntegerType(width), bits)
    operation.operands[0].set(constant)
    return True
