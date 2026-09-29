"""Optional expression expansions for demand-driven instruction selection.

Targets choose which helpers to call; there is no function walk or fixed-point
rewrite driver. Return None when no pattern applies. Instructions belong to isel's
temporary blocks, never the input CFG. Keep these expressions pure; the caller
handles the original instruction's state separately.
"""

from __future__ import annotations

from isel.isel import ISelContext, isel_temporary_block
from llvm_ir.constants import ConstantExpr, ConstantExprOpcode, ConstantInt
from llvm_ir.instructions import (
    FLAG_NSW,
    FLAG_NUW,
    Add,
    And,
    BitCast,
    Call,
    FAdd,
    FMul,
    Freeze,
    ICmp,
    IntToPtr,
    LShr,
    Predicate,
    PtrToInt,
    Select,
    Sub,
    Trunc,
    Xor,
)
from llvm_ir.types import IntegerType, VectorType, typ_double, typ_float, typ_x86_fp80
from llvm_ir.values import Value


def expand_integer_intrinsic(ctx: ISelContext, value: Value) -> Value | None:
    """Baseline expansions for unsigned saturating subtract and population count."""
    if not isinstance(value, Call) or not isinstance(value.type, IntegerType):
        return None
    typ = value.type
    name = value.operands[Call.OP_target].name
    if name not in (f"llvm.usub.sat.i{typ.bits}", f"llvm.ctpop.i{typ.bits}"):
        return None
    count = 2 if name.startswith("llvm.usub") else 1
    if (
        typ.bits not in (8, 16, 32, 64)
        or len(value.arguments) != count
        or any(v.type != typ for v in value.arguments)
        or value.function_type.variable_arguments
    ):
        raise ValueError(f"Unsupported integer intrinsic {name}")
    block = isel_temporary_block(ctx, value)
    operands: list[Value] = []
    for argument in value.arguments:
        frozen = Freeze(typ, block, argument)
        block.append(frozen)
        operands.append(frozen)
    if count == 2:
        lhs, rhs = operands
        difference = Sub(block, typ, lhs, rhs)
        block.append(difference)
        underflow = ICmp(block, Predicate.ULT, lhs, rhs)
        block.append(underflow)
        result = Select(block, underflow, ConstantInt(typ, 0), difference)
        block.append(result)
        return result
    result = operands[0]
    shift = 1
    while shift < typ.bits:
        mask = ConstantInt(
            typ, sum(((1 << shift) - 1) << i for i in range(0, typ.bits, 2 * shift))
        )
        upper = LShr(block, typ, result, ConstantInt(typ, shift))
        block.append(upper)
        lower = And(block, typ, result, mask)
        block.append(lower)
        upper = And(block, typ, upper, mask)
        block.append(upper)
        result = Add(block, typ, lower, upper)
        block.append(result)
        shift *= 2
    return result


def expand_constant_expression(ctx: ISelContext, value: Value) -> Value | None:
    """Select scalar constant casts/arithmetic using ordinary instruction rules.

    Keep global initializers intact. Scratch instructions live at entry like
    other materialized constants and are removed by ISel's normal cleanup.
    GEP expressions are handled separately by preparation/address matching.
    """
    if not isinstance(value, ConstantExpr) or isinstance(value.type, VectorType):
        return None
    casts = {
        ConstantExprOpcode.INTTOPTR: IntToPtr,
        ConstantExprOpcode.PTRTOINT: PtrToInt,
        ConstantExprOpcode.PTRTOADDR: PtrToInt,
        ConstantExprOpcode.BITCAST: BitCast,
        ConstantExprOpcode.TRUNC: Trunc,
    }
    binary = {
        ConstantExprOpcode.ADD: Add,
        ConstantExprOpcode.SUB: Sub,
        ConstantExprOpcode.XOR: Xor,
    }
    if value.opcode not in casts and value.opcode not in binary:
        return None
    block = isel_temporary_block(ctx, ctx.llvm_function.basic_blocks[0].terminator())
    if value.opcode in casts:
        result = casts[value.opcode](value.type, block, value.operands[0])
    else:
        result = binary[value.opcode](block, value.type, *value.operands)
    result.flags = (FLAG_NSW if value.nsw else 0) | (FLAG_NUW if value.nuw else 0)
    block.append(result)
    return result


def expand_fmuladd(ctx: ISelContext, value: Value) -> Value | None:
    """Expand scalar fmuladd when the target chooses separate mul/add.

    This is not valid for llvm.fma, which requires a single rounding.
    """
    if not isinstance(value, Call):
        return None
    name = value.operands[Call.OP_target].name
    if name not in ("llvm.fmuladd.f32", "llvm.fmuladd.f64", "llvm.fmuladd.f80"):
        return None
    typ = {
        "llvm.fmuladd.f32": typ_float,
        "llvm.fmuladd.f64": typ_double,
        "llvm.fmuladd.f80": typ_x86_fp80,
    }[name]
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
