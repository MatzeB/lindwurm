"""Move floating-point negations out to the multiply-adds that absorb them.

`fmul (fneg x), y` becomes `fneg (fmul x, y)`, and a splat of `fneg x` the
`fneg` of the splat of `x`, as LLVM's instcombine canonicalizes. Flipping the
sign commutes exactly with a multiplication and with moving lanes. A
multiply-add of a negated factor is one instruction on a target with fused
negative multiply-adds, x86's `vfnmadd`. Elsewhere the negation would only
move, or double where it has two users, so a target asks for the rewrite, and
it is done only where every use ends in such a factor.
"""

from __future__ import annotations

from llvm_ir.basic_block import Instruction
from llvm_ir.constants import ConstantAggregateZero, ConstantInt, UndefValue
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import Call, FMul, FNeg, InsertElement, ShuffleVector
from llvm_ir.transform import erase_instruction, insert_before, replace_all_uses_with
from llvm_ir.values import Value


def _is_fmuladd_factor(user: object, index: int) -> bool:
    """Whether operand `index` of `user` is a factor of an `llvm.fmuladd`."""
    if not isinstance(user, Call) or index not in (1, 2):
        return False
    target = user.operands[Call.OP_target]
    return isinstance(target, GlobalValue) and target.name.startswith("llvm.fmuladd.")


def _splat_of(insert: object, index: int) -> ShuffleVector | None:
    """The shuffle splatting lane 0 of `insert`, whose element is at `index`."""
    if (
        not isinstance(insert, InsertElement)
        or index != InsertElement.OP_element
        or not isinstance(insert.operands[InsertElement.OP_vector], UndefValue)
        or not isinstance(
            position := insert.operands[InsertElement.OP_index], ConstantInt
        )
        or position.value != 0
        or len(insert.uses) != 1
    ):
        return None
    shuffle = insert.uses[0].user
    if (
        not isinstance(shuffle, ShuffleVector)
        or insert.uses[0].index != ShuffleVector.OP_first
        or not isinstance(shuffle.operands[ShuffleVector.OP_second], UndefValue)
        or not isinstance(
            shuffle.operands[ShuffleVector.OP_mask], ConstantAggregateZero
        )
    ):
        return None
    return shuffle


def _absorbed(value: Value) -> bool:
    """Whether a negation of `value` ends up in multiply-add factors only."""
    for use in value.uses:
        user, index = use.user, use.index
        if _is_fmuladd_factor(user, index):
            continue
        if isinstance(user, FMul) and _absorbed(user):
            continue
        shuffle = _splat_of(user, index)
        if shuffle is not None and _absorbed(shuffle):
            continue
        return False
    return True


def _negate(anchor: Instruction, value: Value) -> FNeg:
    negation = FNeg(value.type, None, value)
    insert_before(anchor, negation)
    return negation


def push_negations(function: Function) -> bool:
    """Rewrite `function` in place; return whether anything changed."""
    changed = False
    worklist = [
        instruction
        for block in function
        for instruction in block.instructions
        if isinstance(instruction, FNeg)
    ]
    while worklist:
        negation = worklist.pop()
        if negation._parent is None:
            continue
        source = negation.operands[FNeg.OP_value]
        for use in list(negation.uses):
            user, index = use.user, use.index
            if not isinstance(user, Instruction) or user._parent is None:
                continue
            if isinstance(user, FMul) and _absorbed(user):
                lhs, rhs = user.operands
                product = FMul(
                    None,
                    user.type,
                    source if index == FMul.OP_lhs else lhs,
                    source if index == FMul.OP_rhs else rhs,
                )
                product.flags = user.flags
                insert_before(user, product)
                replacement = _negate(user, product)
                replace_all_uses_with(user, replacement)
                erase_instruction(user)
            elif (shuffle := _splat_of(user, index)) is not None and _absorbed(shuffle):
                insert = InsertElement(
                    None,
                    user.operands[InsertElement.OP_vector],
                    source,
                    user.operands[InsertElement.OP_index],
                )
                insert_before(shuffle, insert)
                splat = ShuffleVector(
                    None,
                    insert,
                    shuffle.operands[ShuffleVector.OP_second],
                    shuffle.operands[ShuffleVector.OP_mask],
                )
                insert_before(shuffle, splat)
                replacement = _negate(shuffle, splat)
                replace_all_uses_with(shuffle, replacement)
                erase_instruction(shuffle)
                erase_instruction(user)
            else:
                continue
            replacement.flags = negation.flags
            worklist.append(replacement)
            changed = True
        if not negation.uses:
            erase_instruction(negation)
    return changed
