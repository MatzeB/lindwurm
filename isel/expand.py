"""Generic expression builders used by MIR rewrites before legalization.

Return a replacement in the anchor's real block, or None when no rule applies.
The caller replaces data/state uses and erases the original operation.
"""

from __future__ import annotations

from ir.ir import Operation
from isel import generic as g
from isel import generic_ops
from isel.rewrite import emit_before
from llvm_ir.constants import ConstantExpr, ConstantExprOpcode, ConstantInt
from llvm_ir.instructions import FLAG_NSW, FLAG_NUW, Predicate
from llvm_ir.types import IntegerType, VectorType, typ_double, typ_float, typ_x86_fp80


def expand_integer_intrinsic(value: Operation) -> Operation | None:
    """Baseline expansions for unsigned saturating subtract and population count."""
    if not g.matches(value, generic_ops.I_Call) or not isinstance(
        g.value_type(value), IntegerType
    ):
        return None
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    name = g.attr(g.input_value(value, 0), "name")
    if name not in (f"llvm.usub.sat.i{typ.bits}", f"llvm.ctpop.i{typ.bits}"):
        return None
    count = 2 if name.startswith("llvm.usub") else 1
    if (
        typ.bits not in (8, 16, 32, 64)
        or len(g.call_arguments(value)) != count
        or any(g.value_type(v) != typ for v in g.call_arguments(value))
        or g.attr(value, "function_type").variable_arguments
    ):
        raise ValueError(f"Unsupported integer intrinsic {name}")
    operands: list[Operation] = []
    for argument in g.call_arguments(value):
        frozen = emit_before(value, generic_ops.I_Freeze, typ, (argument,))

        operands.append(frozen)
    if count == 2:
        lhs, rhs = operands
        difference = emit_before(
            value,
            generic_ops.I_Sub,
            typ,
            (
                lhs,
                rhs,
            ),
        )

        underflow = emit_before(
            value,
            generic_ops.I_ICmp,
            IntegerType(1),
            (
                lhs,
                rhs,
            ),
            pred=Predicate.ULT,
        )

        result = emit_before(
            value,
            generic_ops.I_Select,
            g.value_type(ConstantInt(typ, 0)),
            (
                underflow,
                ConstantInt(typ, 0),
                difference,
            ),
        )

        return result
    result = operands[0]
    shift = 1
    while shift < typ.bits:
        mask = ConstantInt(
            typ, sum(((1 << shift) - 1) << i for i in range(0, typ.bits, 2 * shift))
        )
        upper = emit_before(
            value,
            generic_ops.I_LShr,
            typ,
            (
                result,
                ConstantInt(typ, shift),
            ),
        )

        lower = emit_before(
            value,
            generic_ops.I_And,
            typ,
            (
                result,
                mask,
            ),
        )

        upper = emit_before(
            value,
            generic_ops.I_And,
            typ,
            (
                upper,
                mask,
            ),
        )

        result = emit_before(
            value,
            generic_ops.I_Add,
            typ,
            (
                lower,
                upper,
            ),
        )

        shift *= 2
    return result


def expand_constant_expression(value: Operation) -> Operation | None:
    """Select scalar constant casts/arithmetic using ordinary instruction rules.

    Keep global initializers intact; only expand an I_Constant in this function.
    Child constants become ordinary MIR definitions and are expanded in turn.
    """
    constant = g.payload(value)
    if not isinstance(constant, ConstantExpr) or isinstance(
        g.value_type(value), VectorType
    ):
        return None
    casts = {
        ConstantExprOpcode.INTTOPTR: generic_ops.I_IntToPtr,
        ConstantExprOpcode.PTRTOINT: generic_ops.I_PtrToInt,
        ConstantExprOpcode.PTRTOADDR: generic_ops.I_PtrToInt,
        ConstantExprOpcode.BITCAST: generic_ops.I_BitCast,
        ConstantExprOpcode.TRUNC: generic_ops.I_Trunc,
    }
    binary = {
        ConstantExprOpcode.ADD: generic_ops.I_Add,
        ConstantExprOpcode.SUB: generic_ops.I_Sub,
        ConstantExprOpcode.XOR: generic_ops.I_Xor,
    }
    if g.attr(value, "opcode") not in casts and g.attr(value, "opcode") not in binary:
        return None
    if g.attr(value, "opcode") in casts:
        result = emit_before(
            value,
            casts[g.attr(value, "opcode")],
            g.value_type(value),
            (g.input_value(constant, 0),),
        )
    else:
        result = emit_before(
            value,
            binary[g.attr(value, "opcode")],
            g.value_type(value),
            g.data_inputs(constant),
        )
    g.set_attribute(
        result,
        "flags",
        (FLAG_NSW if g.attr(value, "nsw") else 0)
        | (FLAG_NUW if g.attr(value, "nuw") else 0),
    )

    return result


def expand_fmuladd(value: Operation) -> Operation | None:
    """Expand scalar fmuladd when the target chooses separate mul/add.

    This is not valid for llvm.fma, which requires a single rounding.
    """
    if not g.matches(value, generic_ops.I_Call):
        return None
    name = g.attr(g.input_value(value, 0), "name")
    if name not in ("llvm.fmuladd.f32", "llvm.fmuladd.f64", "llvm.fmuladd.f80"):
        return None
    typ = {
        "llvm.fmuladd.f32": typ_float,
        "llvm.fmuladd.f64": typ_double,
        "llvm.fmuladd.f80": typ_x86_fp80,
    }[name]
    if (
        g.value_type(value) is not typ
        or len(g.call_arguments(value)) != 3
        or any(
            g.value_type(argument) is not typ for argument in g.call_arguments(value)
        )
        or g.attr(value, "function_type").variable_arguments
    ):
        raise ValueError(f"Invalid floating-point intrinsic {name}")
    a, b, c = g.call_arguments(value)
    product = emit_before(
        value,
        generic_ops.I_FMul,
        typ,
        (
            a,
            b,
        ),
    )

    result = emit_before(
        value,
        generic_ops.I_FAdd,
        typ,
        (
            product,
            c,
        ),
    )

    return result


def expand_minmax(value: Operation) -> Operation | None:
    """Expand scalar integer min/max to a comparison and select.

    Width legalization follows this expansion.
    Malformed recognized intrinsics are rejected before allocating expressions.
    """
    if not g.matches(value, generic_ops.I_Call):
        return None
    name = g.attr(g.input_value(value, 0), "name")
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
    typ = g.value_type(value)
    arguments = g.call_arguments(value)
    if (
        not isinstance(typ, IntegerType)
        or name != f"{stem}.i{typ.bits}"
        or len(arguments) != 2
        or any(g.value_type(argument) != typ for argument in arguments)
        or g.attr(value, "function_type").variable_arguments
    ):
        raise ValueError(f"Invalid integer min/max intrinsic {name}")
    operands: list[g.SourceValue] = []
    for argument in arguments:
        # The comparison and select must see the same choice for undef.
        # Keep integer constants visible to immediate-operand matching.
        if g.int_constant(argument) is None:
            argument = emit_before(value, generic_ops.I_Freeze, typ, (argument,))

        operands.append(argument)
    lhs, rhs = operands
    condition = emit_before(
        value,
        generic_ops.I_ICmp,
        IntegerType(1),
        (
            lhs,
            rhs,
        ),
        pred=predicates[stem],
    )

    result = emit_before(
        value,
        generic_ops.I_Select,
        g.value_type(lhs),
        (
            condition,
            lhs,
            rhs,
        ),
    )

    return result


def expand_abs_difference(value: Operation) -> Operation | None:
    """Expand abs(sub nsw a, b) into a signed absolute-difference expression."""
    if not g.matches(value, generic_ops.I_Call):
        return None
    typ = g.value_type(value)
    if not isinstance(typ, IntegerType):
        return None
    if g.attr(g.input_value(value, 0), "name") != f"llvm.abs.i{typ.bits}":
        return None
    arguments = g.call_arguments(value)
    if len(arguments) != 2:
        return None
    difference = arguments[0]
    if (
        not g.matches(difference, generic_ops.I_Sub)
        or not g.attr(difference, "flags") & FLAG_NSW
    ):
        return None
    lhs, rhs = g.data_inputs(difference)
    # Duplicated operands must have consistent values even if they are undef.
    lhs = emit_before(value, generic_ops.I_Freeze, typ, (lhs,))

    rhs = emit_before(value, generic_ops.I_Freeze, typ, (rhs,))

    forward = emit_before(
        value,
        generic_ops.I_Sub,
        typ,
        (
            lhs,
            rhs,
        ),
    )

    # The reverse subtraction must wrap: even a non-overflowing a-b may be
    # INT_MIN, whose negation is INT_MIN when abs's poison flag is false.
    reverse = emit_before(
        value,
        generic_ops.I_Sub,
        typ,
        (
            rhs,
            lhs,
        ),
    )

    # Test the result's sign so selection can reuse the subtraction's flags.
    # For INT_MIN both differences are equal, so either arm is correct.
    condition = emit_before(
        value,
        generic_ops.I_ICmp,
        IntegerType(1),
        (
            reverse,
            ConstantInt(typ, 0),
        ),
        pred=Predicate.SLT,
    )

    result = emit_before(
        value,
        generic_ops.I_Select,
        g.value_type(forward),
        (
            condition,
            forward,
            reverse,
        ),
    )

    return result
