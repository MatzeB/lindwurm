"""Selection of float and double values for AArch64: constants and the
bit casts between S or D and W or X registers.

A float lives in an FPR32 value, a double in an FPR64 one (S and D of the
V registers). A constant is made as llc makes it (isFPImmLegal): +0.0 by
MOVI D or from WZR, the 256 values of the FMOV immediate by FMOV, any other
with at most two integer moves into W or X and an FMOV from there. The
rest are loads from the function's constant pool, which scalar
legalization makes (`float_immediate()`, isel/pool_entries.py). A plain
store of a constant stores its bits from a general register instead
(`R_STORE_FLOAT_BITS`).
"""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from ir.mutate import invalidate_operation
from isel import matchers as g
from isel.generic_build import build_iconst, function_of
from isel.generic_ops import (
    FConstProperties,
    I_FConst,
    I_Store,
    LegalizedScalarType,
    MemoryAccessProperties,
)
from isel.legalize import ScalarLegalizationContext
from isel.rewrite import RewriteRule
from llvm_ir.types import IntegerType, Type, typ_double, typ_float

from ..constants import materialize
from ..gen.instructions import (
    I_MOVID,
    I_FMOVDi,
    I_FMOVDXr,
    I_FMOVSi,
    I_FMOVSWr,
    I_FMOVWSr,
    I_FMOVXDr,
)
from ..operands import encode_fp_immediate
from .context import Context, _instruction, _materialize
from .matchers import _bits, data_bits, is_float_value


def float_immediate(typ: Type, bits: int) -> bool:
    """Whether selection makes the float or double constant with these bits
    without a load: at most two integer moves before an FMOV."""
    if typ is typ_float:
        return True
    assert typ is typ_double
    return (
        bits == 0
        or encode_fp_immediate(bits, 64) is not None
        or len(materialize(bits, 64)) <= 2
    )


def _store_float_bits(_ctx: ScalarLegalizationContext, op: Operation) -> bool:
    """Store the bits of a float or double constant from a general register,
    as llc does for every plain store (replaceStoreOfFPConstant), before
    the constant pool takes the constant."""
    value = op.results[0]
    stores = [
        use.owner
        for use in value.uses
        if isinstance(use, OpOperand)
        and use.owner.name is I_Store
        and use.owner.operands[0] is use
        and not use.owner.props(MemoryAccessProperties).volatile
        and use.owner.props(MemoryAccessProperties).ordering is None
    ]
    if not stores:
        return False
    width = data_bits(value)
    carrier = LegalizedScalarType(IntegerType(width), width)
    bits = op.props(FConstProperties).bits
    number = build_iconst(
        function_of(op), carrier, bits - (bits >> (width - 1) << width)
    )
    for store in stores:
        store.operands[0].set(number)
    if not value.uses:
        invalidate_operation(op)
    return True


R_STORE_FLOAT_BITS = RewriteRule(_store_float_bits, operations=(I_FConst,))


def float_zero(ctx: Context, value: Value) -> Value:
    """+0.0 of the type of `value`, also for an arbitrary one."""
    if data_bits(value) == 64:
        return _instruction(ctx, I_MOVID, imm8=0)
    return _instruction(ctx, I_FMOVWSr, None)


def float_constant(ctx: Context, op: Operation) -> Value:
    value = op.results[0]
    width = data_bits(value)
    bits = op.props(FConstProperties).bits
    if bits == 0:
        return float_zero(ctx, value)
    imm = encode_fp_immediate(bits, width)
    if imm is not None:
        return _instruction(ctx, I_FMOVSi if width == 32 else I_FMOVDi, imm=imm)
    word = _materialize(ctx, bits, width)
    return _instruction(ctx, I_FMOVWSr if width == 32 else I_FMOVXDr, word)


def float_bitcast(ctx: Context, op: Operation) -> Value:
    """FMOV between an S or D register and a W or X one of the same size."""
    (source,) = g.data_inputs(op)
    if is_float_value(source):
        name = I_FMOVSWr if data_bits(source) == 32 else I_FMOVDXr
    else:
        name = I_FMOVWSr if _bits(source) == 32 else I_FMOVXDr
    return _instruction(ctx, name, source)


def is_float_bitcast(op: Operation) -> bool:
    """Whether the bit cast `op` moves between a float or double and an
    integer of its size, which `float_bitcast()` selects."""
    (source,) = g.data_inputs(op)
    result = op.results[0]
    if is_float_value(source) == is_float_value(result):
        return False
    number = result if is_float_value(source) else source
    return isinstance(g.value_type(number), IntegerType) and data_bits(
        source
    ) == data_bits(result)
