"""Move generic MIR negations to multiply-add operands that absorb them.

Targets with signed fused multiply-add forms request this before lowering FNeg.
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

from ir.ir import Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.rewrite import emit_before
from llvm_ir.globals import GlobalValue
from mir.mifunction import MIFunction


def _is_fmuladd_operand(user: Operation, index: int) -> bool:
    if user.name is not ops.I_Call or index not in (1, 2, 3):
        return False
    target = g.payload(user.operands[0].value)
    return isinstance(target, GlobalValue) and (target.name or "").startswith(
        ("llvm.fmuladd.", "llvm.fma.")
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


def _negate_result(operation: Operation) -> Operation:
    # Redirect uses before adding the negation's own input. Do not move the
    # old FNeg's nnan/ninf promises to a product that might overflow or become
    # NaN even when the original input satisfied those promises.
    replacement = emit_before(
        operation,
        ops.I_FNeg,
        g.value_type(operation.results[0]),
        (),
        flags=0,
    )
    replace_uses_with(operation.results[0], replacement.results[0])
    replacement.add_operand(operation.results[0])
    return replacement


def push_negations(function: MIFunction) -> bool:
    """Rewrite unscheduled generic MIR in place; return whether it changed."""
    changed = False
    worklist = [op for block in function for op in block if op.name is ops.I_FNeg]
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
            worklist.append(replacement)
            changed = True
        if not negation.results[0].uses:
            invalidate_operation(negation)
            changed = True
    return changed
