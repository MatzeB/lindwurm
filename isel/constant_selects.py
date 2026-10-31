"""Turn selects between two integer constants into arithmetic on the condition.

`fold_constant_select()` is a rule of `rewrite_generic_mir()` that a target
includes (`R_FOLD_CONSTANT_SELECT`). With `d = A - B`, `select c, A, B` becomes

- `B + zext(c)` for d = 1, `B - zext(c)` for d = -1;
- `B + (zext(c) << k)` for d = 2**k, with `-` for d = -2**k;
- `B + zext(c) * d` where d is a cheap factor of the target or splits into
  them (see `split_factor()`), again with `-` for a negative d.

The base is left out where it is zero. Where d is negative and the
condition is a comparison, the comparison is inverted instead, so the term
adds; a copy with the inverse predicate compares the same operands, so the
target's CSE can share the comparison itself with remaining users. With
another condition, only `c ? -1 : 0` becomes `0 - zext(c)`. Other selects
stay, for a conditional move.

The rule also takes the selects that bound a value by 0 or 1, as min/max
expand to: `umax(x, 1)` becomes `x + zext(x == 0)` (on x86 `cmp $1; adc`),
`smax(x, 0)` `x & ~(x >>s n-1)` and `smin(x, 0)` `x & (x >>s n-1)`. LLVM's
DAGCombiner::foldSelectOfConstants and X86's combineSelectOfTwoConstants do
the same; see doc/isel.md. A target's selection then picks `setcc` for a
`zext`, `adc`/`sbb` for adding or subtracting the zero-extended outcome of a
comparison whose result is the carry, and an address computation for the
multiples.
"""

from __future__ import annotations

from typing import Protocol

from ir.ir import Operation, OperationName, Value
from ir.mutate import invalidate_operation
from isel.generic_ops import CompareProperties
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, typ_i1

from . import generic_ops as ops
from . import matchers as g
from .generic_ops import LLVMValueType

# The comparison that holds exactly when the given one does not. `ult` and
# its relatives mean unsigned for `icmp` and unordered for `fcmp`.
INVERSE_ICMP: dict[Predicate, Predicate] = {
    Predicate.EQ: Predicate.NE,
    Predicate.NE: Predicate.EQ,
    Predicate.SLT: Predicate.SGE,
    Predicate.SGE: Predicate.SLT,
    Predicate.SGT: Predicate.SLE,
    Predicate.SLE: Predicate.SGT,
    Predicate.ULT: Predicate.UGE,
    Predicate.UGE: Predicate.ULT,
    Predicate.UGT: Predicate.ULE,
    Predicate.ULE: Predicate.UGT,
}
INVERSE_FCMP: dict[Predicate, Predicate] = {
    Predicate.OEQ: Predicate.UNE,
    Predicate.UNE: Predicate.OEQ,
    Predicate.ONE: Predicate.UEQ,
    Predicate.UEQ: Predicate.ONE,
    Predicate.OLT: Predicate.UGE,
    Predicate.UGE: Predicate.OLT,
    Predicate.OGT: Predicate.ULE,
    Predicate.ULE: Predicate.OGT,
    Predicate.OLE: Predicate.UGT,
    Predicate.UGT: Predicate.OLE,
    Predicate.OGE: Predicate.ULT,
    Predicate.ULT: Predicate.OGE,
    Predicate.ORD: Predicate.UNO,
    Predicate.UNO: Predicate.ORD,
}


class RewriteEmitter(Protocol):
    """What the generic rewrite context offers its rules."""

    def emit(
        self,
        anchor: Operation,
        name: OperationName,
        operands: tuple[Value, ...],
        result_type: LLVMValueType,
        *,
        flags: int = 0,
        predicate: Predicate | None = None,
    ) -> Value: ...

    def constant(self, anchor: Operation, typ: IntegerType, value: int) -> Value: ...

    def replace(self, operation: Operation, result: Value) -> None: ...


def split_factor(factor: int, cheap: tuple[int, ...]) -> tuple[int, int] | None:
    """(f, rest): `factor` as a cheap f times a power of two or another cheap
    factor, largest f first; None if it is neither. A cheap factor stays
    whole, and so does a power of two, which is a shift."""
    if factor in cheap or factor & (factor - 1) == 0:
        return None
    for first in sorted(cheap, reverse=True):
        if factor % first:
            continue
        rest = factor // first
        if rest > 1 and (rest & (rest - 1) == 0 or rest in cheap):
            return first, rest
    return None


def _signed(value: int, bits: int) -> int:
    value &= (1 << bits) - 1
    return value - (1 << bits) if bits > 1 and value >= 1 << (bits - 1) else value


def _cheap(magnitude: int, cheap: tuple[int, ...]) -> bool:
    """Whether multiplying by `magnitude` is a shift or cheap factors."""
    return (
        magnitude & (magnitude - 1) == 0
        or magnitude in cheap
        or split_factor(magnitude, cheap) is not None
    )


def _inverse(condition: Value) -> tuple[Operation, Predicate] | None:
    """The comparison computing `condition` and its inverse predicate. A
    copy with that predicate compares the same operands, which a target's
    CSE can share with the original if that one stays for other users."""
    if not g.matches(condition, ops.I_ICmp, ops.I_FCmp):
        return None
    comparison = g.defining_op(condition)
    assert comparison is not None
    inverses = INVERSE_ICMP if comparison.name is ops.I_ICmp else INVERSE_FCMP
    inverse = inverses.get(comparison.props(CompareProperties).pred)
    return None if inverse is None else (comparison, inverse)


def _fold_bound(ctx: RewriteEmitter, operation: Operation) -> bool:
    """A select that bounds a value by 0 or 1, as min/max expand to,
    without the select: `umax(x, 1)` is `x + zext(x == 0)`, `smax(x, 0)`
    is `x & ~(x >>s n-1)` and `smin(x, 0)` is `x & (x >>s n-1)`."""
    condition, if_true, if_false = g.data_inputs(operation)
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType) or not g.matches(condition, ops.I_ICmp):
        return False
    comparison = g.defining_op(condition)
    assert comparison is not None
    lhs, rhs = g.data_inputs(comparison)
    predicate = comparison.props(CompareProperties).pred
    bound = g.int_constant(rhs)
    # Constants are not uniqued: compare the bounds by value.
    if lhs is not if_true or bound is None or g.int_constant(if_false) != bound:
        return False
    value = lhs
    result_type = LLVMValueType(typ)
    if predicate is Predicate.UGT and bound == 1:
        zero = ctx.emit(
            operation,
            ops.I_ICmp,
            (value, ctx.constant(operation, typ, 0)),
            LLVMValueType(typ_i1),
            predicate=Predicate.EQ,
        )
        extended = ctx.emit(operation, ops.I_ZExt, (zero,), result_type)
        result = ctx.emit(operation, ops.I_Add, (value, extended), result_type)
    elif predicate in (Predicate.SGT, Predicate.SLT) and bound == 0:
        sign = ctx.emit(
            operation,
            ops.I_AShr,
            (value, ctx.constant(operation, typ, typ.bits - 1)),
            result_type,
        )
        if predicate is Predicate.SGT:
            sign = ctx.emit(
                operation,
                ops.I_Xor,
                (sign, ctx.constant(operation, typ, -1)),
                result_type,
            )
        result = ctx.emit(operation, ops.I_And, (value, sign), result_type)
    else:
        return False
    ctx.replace(operation, result)
    if not condition.uses:
        invalidate_operation(comparison)
    return True


def fold_constant_select(
    ctx: RewriteEmitter, operation: Operation, cheap: tuple[int, ...]
) -> bool:
    """Rewrite `operation` if it selects between two integer constants in a
    form the module docstring lists, multiplying only by `cheap` factors."""
    if operation.name is not ops.I_Select:
        return False
    if _fold_bound(ctx, operation):
        return True
    condition, if_true, if_false = g.data_inputs(operation)
    typ = g.value_type(operation.results[0])
    true_value, false_value = g.int_constant(if_true), g.int_constant(if_false)
    if (
        not isinstance(typ, IntegerType)
        or typ.bits < 2
        or typ.bits > 64
        or g.value_type(condition) != typ_i1
        or true_value is None
        or false_value is None
        or g.int_constant(condition) is not None
    ):
        return False
    bits = typ.bits
    difference = _signed(true_value - false_value, bits)
    if difference == 0 or not _cheap(abs(difference), cheap):
        return False
    base = false_value
    inverted: Operation | None = None
    inverse = _inverse(condition) if difference < 0 else None
    if difference < 0 and inverse is None and (false_value or difference != -1):
        # Subtracting from a base costs more than the conditional move. Only
        # `c ? -1 : 0` gains, as a negation.
        return False
    if inverse is not None:
        inverted, predicate = inverse
        condition = ctx.emit(
            operation,
            inverted.name,
            tuple(g.data_inputs(inverted)),
            LLVMValueType(typ_i1),
            flags=inverted.props(CompareProperties).flags,
            predicate=predicate,
        )
        base, difference = true_value, -difference
    result_type = LLVMValueType(typ)
    term = ctx.emit(operation, ops.I_ZExt, (condition,), result_type)
    magnitude = abs(difference)
    if magnitude > 1:
        if magnitude & (magnitude - 1) == 0:
            amount = ctx.constant(operation, typ, magnitude.bit_length() - 1)
            term = ctx.emit(operation, ops.I_Shl, (term, amount), result_type)
        else:
            factor = ctx.constant(operation, typ, magnitude)
            term = ctx.emit(operation, ops.I_Mul, (term, factor), result_type)
    base = _signed(base, bits)
    if difference > 0:
        if base:
            term = ctx.emit(
                operation,
                ops.I_Add,
                (term, ctx.constant(operation, typ, base)),
                result_type,
            )
    else:
        term = ctx.emit(
            operation,
            ops.I_Sub,
            (ctx.constant(operation, typ, base), term),
            result_type,
        )
    ctx.replace(operation, term)
    if inverted is not None and not inverted.results[0].uses:
        invalidate_operation(inverted)
    return True
