"""Optional expression expansions for demand-driven instruction selection.

Targets choose which helpers to call; there is no function walk or fixed-point
rewrite driver. Return None when no pattern applies. Instructions belong to isel's
temporary blocks, never the input CFG. Keep these expressions pure; the caller
handles the original instruction's state separately.
"""

from __future__ import annotations

from isel.isel import ISelContext, isel_temporary_block
from llvm_ir.constants import ConstantInt
from llvm_ir.instructions import (
    FLAG_NSW,
    Call,
    FAdd,
    FMul,
    Freeze,
    ICmp,
    Predicate,
    Select,
    Sub,
)
from llvm_ir.types import IntegerType, typ_double, typ_float
from llvm_ir.values import Value


def expand_fmuladd(ctx: ISelContext, value: Value) -> Value | None:
    """Expand scalar fmuladd when the target chooses separate mul/add.

    This is not valid for llvm.fma, which requires a single rounding.
    """
    if not isinstance(value, Call):
        return None
    name = value.operands[Call.OP_target].name
    if name not in ("llvm.fmuladd.f32", "llvm.fmuladd.f64"):
        return None
    typ = typ_float if name.endswith("f32") else typ_double
    if (
        value.type is not typ
        or len(value.arguments) != 3
        or any(argument.type is not typ for argument in value.arguments)
        or value.function_type.variable_arguments
    ):
        raise ValueError(f"Invalid floating-point intrinsic {name}")
    block = isel_temporary_block(ctx, value)
    a, b, c = value.arguments
    product = FMul(block, typ, a, b)
    block.append(product)
    result = FAdd(block, typ, product, c)
    block.append(result)
    return result


def expand_minmax(ctx: ISelContext, value: Value) -> Value | None:
    """Expand scalar integer min/max to a comparison and select.

    Width legalization belongs to the target's ordinary comparison selector.
    Malformed recognized intrinsics are rejected before allocating expressions.
    """
    if not isinstance(value, Call):
        return None
    name = value.operands[Call.OP_target].name
    if name is None:
        return None
    stem = name.rsplit(".", 1)[0]
    predicates = {
        "llvm.smin": Predicate.SLT,
        "llvm.smax": Predicate.SGT,
        "llvm.umin": Predicate.ULT,
        "llvm.umax": Predicate.UGT,
    }
    if stem not in predicates:
        return None
    typ = value.type
    arguments = value.arguments
    if (
        not isinstance(typ, IntegerType)
        or name != f"{stem}.i{typ.bits}"
        or len(arguments) != 2
        or any(argument.type != typ for argument in arguments)
        or value.function_type.variable_arguments
    ):
        raise ValueError(f"Invalid integer min/max intrinsic {name}")
    block = isel_temporary_block(ctx, value)
    operands: list[Value] = []
    for argument in arguments:
        # The comparison and select must see the same choice for undef.
        # Keep integer constants visible to immediate-operand matching.
        if not isinstance(argument, ConstantInt):
            argument = Freeze(typ, block, argument)
            block.append(argument)
        operands.append(argument)
    lhs, rhs = operands
    condition = ICmp(block, predicates[stem], lhs, rhs)
    block.append(condition)
    result = Select(block, condition, lhs, rhs)
    block.append(result)
    return result


def expand_abs_difference(ctx: ISelContext, value: Value) -> Value | None:
    """Expand abs(sub nsw a, b) into a signed absolute-difference expression."""
    if not isinstance(value, Call):
        return None
    typ = value.type
    if not isinstance(typ, IntegerType):
        return None
    if value.operands[Call.OP_target].name != f"llvm.abs.i{typ.bits}":
        return None
    arguments = value.arguments
    if len(arguments) != 2:
        return None
    difference = arguments[0]
    if not isinstance(difference, Sub) or not difference.flags & FLAG_NSW:
        return None
    lhs, rhs = difference.operands
    block = isel_temporary_block(ctx, value)
    # Duplicated operands must have consistent values even if they are undef.
    lhs = Freeze(typ, block, lhs)
    block.append(lhs)
    rhs = Freeze(typ, block, rhs)
    block.append(rhs)
    forward = Sub(block, typ, lhs, rhs)
    block.append(forward)
    # The reverse subtraction must wrap: even a non-overflowing a-b may be
    # INT_MIN, whose negation is INT_MIN when abs's poison flag is false.
    reverse = Sub(block, typ, rhs, lhs)
    block.append(reverse)
    # Test the result's sign so selection can reuse the subtraction's flags.
    # For INT_MIN both differences are equal, so either arm is correct.
    condition = ICmp(block, Predicate.SLT, reverse, ConstantInt(typ, 0))
    block.append(condition)
    result = Select(block, condition, forward, reverse)
    block.append(result)
    return result
