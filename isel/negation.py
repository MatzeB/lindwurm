"""Move generic MIR negations to multiply-add operands that absorb them.

Targets with signed fused multiply-add forms request this when forming an FMA.
The operands of `llvm.fma` absorb them as those of `llvm.fmuladd` do: a sign
flip is exact, so the single rounding stays the same.
Multiplication and lane splats commute with sign flips; other uses keep the
original negation. No reassociation of floating-point arithmetic is involved.

For example, a negated factor of a product that only feeds a multiply-add

    %n = fneg double %x
    %p = fmul double %n, %y
    %r = call double @llvm.fmuladd.f64(double %p, double %z, double %w)

moves behind the product, onto the multiply-add's operand:

    %p = fmul double %x, %y
    %n = fneg double %p
    %r = call double @llvm.fmuladd.f64(double %n, double %z, double %w)

x86 selection then folds that negation into the instruction, `vfnmadd`
instead of `vxorpd` and `vfmadd`. Were `%p` also stored, the negation would
stay where it is: the stored product needs its sign.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import replace

from ir.ir import Operand, Operation, OperationName, OpOperand, Value
from ir.mutate import invalidate_operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build
from isel.generic_ext_ops import I_FMA, FMAProperties
from isel.generic_ops import BuiltinCallProperties, FNegProperties


def fma_operands(
    arguments: Iterable[Value], *lowered_negations: OperationName
) -> tuple[tuple[Value, Value, Value], FMAProperties]:
    """Represent explicit operand negations with the fused operation's signs."""
    a, b, c = arguments
    negations = (ops.I_FNeg, *lowered_negations)
    neg_a = g.matches(a, *negations)
    neg_b = g.matches(b, *negations)
    neg_c = g.matches(c, *negations)
    return (
        g.input_value(a, 0) if neg_a else a,
        g.input_value(b, 0) if neg_b else b,
        g.input_value(c, 0) if neg_c else c,
    ), FMAProperties(negate_product=neg_a != neg_b, negate_addend=neg_c)


def _is_fmuladd_operand(user: Operation, index: int) -> bool:
    if index not in (0, 1, 2):
        return False
    return user.name is I_FMA or (
        user.name is ops.I_BuiltinCall
        and user.props(BuiltinCallProperties).callee_name.startswith(
            ("llvm.fmuladd.", "llvm.fma.")
        )
    )


def _splat_of(insert: Operation, index: int) -> Operation | None:
    if (
        insert.name is not ops.I_InsertElement
        or index != 1
        or not g.is_undef_or_poison(insert.operands[0].value)
        or g.int_constant(insert.operands[2].value) != 0
        or len(insert.results[0].uses) != 1
    ):
        return None
    use = insert.results[0].uses[0]
    if not isinstance(use, OpOperand):
        return None
    shuffle = use.owner
    if (
        shuffle.name is not ops.I_ShuffleVector
        or use.number != 0
        or not g.is_undef_or_poison(shuffle.operands[1].value)
        or (mask := g.vector_mask(shuffle.results[0])) is None
        or any(lane != 0 for lane in mask)
    ):
        return None
    return shuffle


def _absorbed(value: Value) -> bool:
    """Every use must lead to a fused multiply-add operand, without phi cycles."""
    pending = [value]
    visited: set[Value] = set()
    while pending:
        current = pending.pop()
        if current in visited:
            continue
        visited.add(current)
        for use in current.uses:
            if not isinstance(use, OpOperand):
                return False
            user, index = use.owner, use.number
            if _is_fmuladd_operand(user, index):
                continue
            if user.name is ops.I_FMul:
                pending.append(user.results[0])
            elif (shuffle := _splat_of(user, index)) is not None:
                pending.append(shuffle.results[0])
            else:
                return False
    return True


def _negate_result(operation: Operation) -> Operation | None:
    result = operation.results[0]
    remaining: list[Operand] = []
    for use in tuple(result.uses):
        if not isinstance(use, OpOperand) or use.owner.name is not I_FMA:
            remaining.append(use)
            continue
        fused = use.owner
        props = fused.props(FMAProperties)
        fused.properties = (
            replace(props, negate_product=not props.negate_product)
            if use.number < 2
            else replace(props, negate_addend=not props.negate_addend)
        )
    if not remaining:
        return None
    # The product might overflow or become NaN even when the original
    # FNeg's input satisfied its nnan/ninf promises.
    replacement = build(
        operation.block,
        ops.I_FNeg,
        g.value_type(operation.results[0]),
        (result,),
        FNegProperties(flags=0),
    )
    for use in remaining:
        use.set(replacement.results[0])
    return replacement


def _reachable_negations(
    arguments: Iterable[Value], negations: tuple[OperationName, ...]
) -> list[Operation]:
    pending = list(arguments)
    seen: set[Value] = set()
    candidates: list[Operation] = []
    while pending:
        value = pending.pop()
        if value in seen:
            continue
        seen.add(value)
        operation = g.defining_op(value)
        if operation is None:
            continue
        if operation.name in negations:
            candidates.append(operation)
        elif operation.name is ops.I_FMul:
            pending.extend(operand.value for operand in operation.operands)
        elif operation.name is ops.I_ShuffleVector:
            insert = g.defining_op(operation.operands[0].value)
            if insert is not None and _splat_of(insert, 1) is operation:
                pending.append(insert.operands[1].value)
    candidates.reverse()
    return candidates


def push_fma_negations(
    arguments: Iterable[Value], *lowered_negations: OperationName
) -> None:
    """Push signs reachable from an FMA, keeping other observed values intact."""
    worklist = _reachable_negations(arguments, (ops.I_FNeg, *lowered_negations))
    while worklist:
        negation = worklist.pop()
        source = negation.operands[0].value
        for use in list(negation.results[0].uses):
            if not isinstance(use, OpOperand):
                continue
            user, index = use.owner, use.number
            if user.name is ops.I_FMul and _absorbed(user.results[0]):
                use.set(source)
                replacement = _negate_result(user)
            elif (shuffle := _splat_of(user, index)) is not None and _absorbed(
                shuffle.results[0]
            ):
                use.set(source)
                replacement = _negate_result(shuffle)
            else:
                continue
            if replacement is not None:
                worklist.append(replacement)
        if not negation.results[0].uses:
            invalidate_operation(negation)
