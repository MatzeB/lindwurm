"""Remainders by a constant compared for equality, as divisibility tests.

`x % c == k` needs neither the quotient nor the remainder: a multiplication
by the modular inverse of `c` and an unsigned range comparison answer it
(`divisibility_test()` of isel/magic_division.py has the arithmetic). For
example, with `x` an i8,

    %r = urem i8 %x, 7               %m = mul i8 %x, -73       ; 7^-1
    %t = icmp eq i8 %r, 0     ->     %t = icmp ule i8 %m, 36   ; 255/7

which x86 selects as `imul` and `cmp`, where the remainder takes a
multiply-high, a shift, a multiplication by 7 and a subtraction. This is
LLVM's `TargetLowering::buildUREMEqFold` and `buildSREMEqFold`. As LLVM
does, an unsigned remainder may be compared with any constant below `c`,
a signed one only with zero. An even divisor adds a rotate right (an
`llvm.fshr` of the value with itself) by its trailing zero bits.

## Interface

`R_DIVISIBILITY_TEST` is a rewrite rule on `icmp`, which a target opts in
to (x86 in `x86_rewrites()`, AArch64 in `lower_aarch64_remainders()`).
It applies to a scalar `icmp eq` or `ne` of 8, 16, 32 or 64 bits whose
one operand is a `urem` or `srem` by a constant that is neither a power
of two nor ±1, with the comparison its only user, and whose other
operand is a constant. The remainder, which
the constant divisor keeps from trapping, goes.

The dividend is read once, so an undef or poison one gives what the
remainder's comparison gave: any truth value, or poison. See doc/isel.md,
"Divisibility tests".
"""

from __future__ import annotations

from functools import partial

from ir.ir import Operation, Value
from llvm_ir.constants import ConstantAggregateZero
from llvm_ir.instructions import Predicate
from llvm_ir.types import FunctionType, IntegerType, VectorType

from . import generic_ops as ops
from . import matchers as g
from .calls import build_call, build_call_properties
from .gather import splat_constant
from .generic_build import (
    build_constant,
    build_iconst,
    build_splat,
    build_value,
    function_of,
)
from .generic_ops import BinOpProperties, CompareProperties, LegalizedScalarType
from .magic_division import divisibility_test, is_power_of_two
from .rewrite import RewriteContext, RewriteRule
from .rewrite_utils import declare_function, replace_pure

_WIDTHS = (8, 16, 32, 64)


def _signed(value: int, bits: int) -> int:
    value &= (1 << bits) - 1
    return value - (1 << bits) if value >> (bits - 1) else value


def _constant(operation: Operation, carrier: Value, bits: int, value: int) -> Value:
    """`value` as a constant of `carrier`'s MIR type, which has `bits`."""
    return build_iconst(
        function_of(operation.block),
        carrier.type,  # ty: ignore[invalid-argument-type]
        _signed(value, bits),
    )


def _rotate_right(
    operation: Operation, value: Value, typ: IntegerType, amount: int
) -> Value:
    """`llvm.fshr(value, value, amount)`, a rotate right, at the end of
    `operation`'s block."""
    block = operation.block
    function = function_of(block)
    function_type = FunctionType(typ, (typ, typ, typ), False)
    callee = declare_function(function, f"llvm.fshr.i{typ.bits}", function_type)
    carrier = value.type
    call = build_call(
        block,
        carrier if isinstance(carrier, LegalizedScalarType) else typ,
        (
            build_constant(function, callee),
            value,
            value,
            _constant(operation, value, typ.bits, amount),
        ),
        build_call_properties(
            ops.I_BuiltinCall,
            {
                "function_type": function_type,
                "num_arguments": 3,
                "argument_attributes": ((),) * 3,
            },
        ),
    )
    result = g.result_value(call)
    assert isinstance(result, Value)
    return result


def _vector_constant(value: Value) -> int | None:
    return (
        0
        if isinstance(g.payload(value), ConstantAggregateZero)
        else splat_constant(value)
    )


def _divisibility_test(
    _ctx: RewriteContext,
    operation: Operation,
    vector_widths: tuple[int, ...] = (),
) -> bool:
    """`icmp eq/ne (urem x, c), k` with `k < c`, or `icmp eq/ne (srem x,
    c), 0`: `icmp ule/ugt (ror(x * inverse + bias, t)), limit`."""
    predicate = operation.props(CompareProperties).pred
    if predicate not in (Predicate.EQ, Predicate.NE):
        return False
    first, second = g.data_inputs(operation)
    typ = g.value_type(first)
    if isinstance(typ, VectorType):
        lane = typ.element_type
        if (
            typ.scalable
            or not isinstance(lane, IntegerType)
            or lane.bits not in vector_widths
        ):
            return False
        constant_value = _vector_constant
    elif not vector_widths and isinstance(typ, IntegerType) and typ.bits in _WIDTHS:
        lane = typ
        constant_value = g.int_constant
    else:
        return False
    if constant_value(first) is not None:
        first, second = second, first
    compared = constant_value(second)
    if (
        compared is None
        or not g.matches(first, ops.I_URem, ops.I_SRem)
        or len(first.uses) != 1
    ):
        return False
    remainder = g.operation(first)
    dividend, divisor_value = g.data_inputs(remainder)
    divisor = constant_value(divisor_value)
    if divisor is None:
        return False
    bits = lane.bits
    mask = (1 << bits) - 1
    signed = remainder.name is ops.I_SRem
    divisor = _signed(divisor, bits) if signed else divisor & mask
    if abs(divisor) < 2 or is_power_of_two(abs(divisor)):
        return False
    compared &= mask
    if (signed and compared != 0) or (not signed and compared >= divisor):
        return False
    plan = divisibility_test(divisor, bits, signed=signed, remainder=compared)
    if isinstance(typ, VectorType) and plan.rotate:
        return False
    block = operation.block
    if isinstance(typ, VectorType):
        const = partial(_build_vector_constant, operation, typ, bits)
    else:
        const = partial(_constant, operation, first, bits)
    value = build_value(
        block,
        ops.I_Mul,
        first.type,  # ty: ignore[invalid-argument-type]
        (dividend, const(plan.inverse)),
        BinOpProperties(),
    )
    if plan.bias:
        value = build_value(
            block,
            ops.I_Add,
            first.type,  # ty: ignore[invalid-argument-type]
            (value, const(plan.bias)),
            BinOpProperties(),
        )
    if plan.rotate:
        value = _rotate_right(operation, value, lane, plan.rotate)
    test = build_value(
        block,
        ops.I_ICmp,
        operation.results[0].type,  # ty: ignore[invalid-argument-type]
        (value, const(plan.limit)),
        CompareProperties(
            pred=Predicate.ULE if predicate is Predicate.EQ else Predicate.UGT
        ),
    )
    replace_pure(operation, test)
    # Nothing reads the remainder now; a state it passes on goes around it.
    replace_pure(remainder, test)
    return True


# combinespec: none; LLVM's buildUREMEqFold and buildSREMEqFold (backend,
# target-dependent). A target opts in by registering it, as x86 and AArch64 do.
R_DIVISIBILITY_TEST = RewriteRule(_divisibility_test, operations=(ops.I_ICmp,))


def _build_vector_constant(
    operation: Operation, typ: VectorType, bits: int, value: int
) -> Value:
    return build_splat(function_of(operation.block), typ, _signed(value, bits))


def vector_divisibility_rule(widths: tuple[int, ...]) -> RewriteRule[RewriteContext]:
    """Fold splatted odd divisors before a target splits or unrolls vectors."""
    return RewriteRule(
        partial(_divisibility_test, vector_widths=widths),
        operations=(ops.I_ICmp,),
        name="vector_divisibility",
    )
