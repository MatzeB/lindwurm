"""Form fused multiply-adds from products and sums that may be contracted.

## Interface

`contract_sum_rule()` makes a rewrite rule that replaces an `fadd` or `fsub`
of `float` or `double`, scalar or vector, by `I_FMA` where it and an `fmul`
it reads both carry `contract`: the product's rounding goes. Its arguments
are the latencies of the CPU, if loops matter, and the target's operations
that a negation may be lowered to already; with `scalar_half` a scalar
`half` fuses too, for a target with its fused operations.
`R_NEGATE_FUSED` takes the sign off the result of a fused operation. A
target with fused multiply-adds lists both; the types must be legal by then.
`R_FORM_FMA` makes `I_FMA` of `llvm.fma` and `llvm.fmuladd` of `float` and
`double`, scalar or vector, for a target that computes them in one rounding;
`R_FORM_FMA_HALF` also of a scalar `half`.

## Which products are taken

The conditions follow DAGCombiner's visitFADDForFMACombine() and
visitFSUBForFMACombine() of LLVM, but for the last section:

- A product that only the sum reads. If others read it too, it has to be
  computed anyway, and where they all could take it, the operations saved
  are about those that keeping its factors costs.
- `-(a * b)` as the product, if nothing else reads the negation either.
- A product in the sum's own block. Elsewhere it may be computed less often
  than the sum, such as before a loop, and has its latency behind it.
- With `reassoc`, `(a * b + c * d) + e`, whose inner sum is fused already,
  becomes `a * b + (c * d + e)`: the second product has a sum to fuse with.

`x + x` of a product is no fused operation: the product would remain.

## Sums that a loop carries

A fused operation takes longer than an addition on most CPUs, and waits for
its addend as long as for its factors. In `sum += a[i] * b[i]` the loop
carries the addend, so every iteration takes the latency of the fused
operation instead of that of the addition, while the product would have been
computed ahead, beside the chain. LLVM fuses there all the same.

With `latencies`, the rule compares the longest recurrences through the sum
(isel/recurrences.py), by its addend and by the product's factors, with and
without the fusion, and keeps sum and product where fusing makes the longer
of them longer. `x = x * a + b`, which carries a factor, is fused: its chain
gets shorter. So are sums of no loop, and all where both operations take the
same time. The second product of a chain is not fused with a carried value,
which would go through every fused operation of the chain then.

Without `latencies`, as when optimizing for size, every sum is fused.

Two kinds of chains are not seen, and fused although each sum waits for the
one before: a long one without a loop, such as the inner product of an
unrolled loop, and one that a loop carries in memory.

## Flags

The fused operation carries the flags that sum and product share, without
`nnan` and `ninf`: the rounding these were stated for is gone. Reassociation
needs `reassoc` of both sums and of the product it moves, and `nsz` where it
moves a minus into a sum: `-(x + y)` and `-x - y` differ in an exact zero.
"""

from __future__ import annotations

from dataclasses import dataclass, replace
from functools import partial

from ir.ir import Operation, OperationName, Value
from ir.mutate import invalidate_operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.calls import callee_name
from isel.generic_build import build_value
from isel.generic_ext_ops import I_FMA, FMAProperties
from isel.generic_ops import BinOpProperties, FNegProperties
from isel.generic_rewrite import GenericRewriteContext
from isel.recurrences import FloatLatencies, cycles_around_loop
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import replace_pure
from llvm_ir.instructions import (
    FLAG_CONTRACT,
    FLAG_NINF,
    FLAG_NNAN,
    FLAG_NSZ,
    FLAG_REASSOC,
)
from llvm_ir.types import Type, VectorType, typ_double, typ_float, typ_half


def _flags(operation: Operation) -> int:
    return operation.props(BinOpProperties).flags


def _fused_type(typ: Type, scalar_half: bool) -> bool:
    """Whether a fused operation of `typ` is to be formed: float or double,
    scalar or vector, and a scalar half with `scalar_half`."""
    element = typ.element_type if isinstance(typ, VectorType) else typ
    return (
        element is typ_float
        or element is typ_double
        or (scalar_half and typ is typ_half)
    )


def _is_contractable(operation: Operation | None, *names: OperationName) -> bool:
    return (
        operation is not None
        and operation.name in names
        and bool(_flags(operation) & FLAG_CONTRACT)
    )


@dataclass(slots=True, frozen=True)
class _Target:
    """The target's lowered negations, and its latencies unless every sum
    is to be fused."""

    negations: tuple[OperationName, ...]
    latencies: FloatLatencies | None
    scalar_half: bool = False


def _slows_recurrence(
    ctx: GenericRewriteContext,
    total: Operation,
    product: Operation,
    addend: Value,
    latencies: FloatLatencies | None,
) -> bool:
    """Whether the longest recurrence through `total` gets longer if it
    takes `product`."""
    if latencies is None or latencies.fused <= latencies.add:
        return False
    loops = ctx.loops()
    by_addend = cycles_around_loop(loops, total, addend, latencies)
    if by_addend is None:
        return False
    by_factors = max(
        (
            cycles
            for factor in g.data_inputs(product)
            if (cycles := cycles_around_loop(loops, total, factor, latencies))
            is not None
        ),
        default=None,
    )
    if by_factors is None:
        return True
    separate = max(by_addend, by_factors + latencies.multiply) + latencies.add
    return max(by_addend, by_factors) + latencies.fused > separate


def _product(
    ctx: GenericRewriteContext, value: Value, total: Operation, target: _Target
) -> tuple[Operation, bool] | None:
    """The `fmul` that `value`, an operand of `total`, is or negates, and
    whether it is negated, if the sum can take it."""
    addend = total.operands[total.operands[0].value is value].value
    negated = g.matches(value, *target.negations)
    if len(value.uses) != 1:
        return None
    if negated:
        value = g.input_value(value, 0)
        if len(value.uses) != 1:
            return None
    product = g.defining_op(value)
    if (
        product is None
        or not _is_contractable(product, ops.I_FMul)
        or product.block is not total.block
        or _slows_recurrence(ctx, total, product, addend, target.latencies)
    ):
        return None
    return product, negated


def _fused(
    total: Operation,
    factors: tuple[Value, Value],
    addend: Value,
    properties: FMAProperties,
) -> Value:
    return build_value(
        total.block,
        I_FMA,
        g.value_type(total.results[0]),
        (*factors, addend),
        properties,
    )


def _shared_flags(total: Operation, product: Operation) -> int:
    return _flags(total) & _flags(product) & ~(FLAG_NNAN | FLAG_NINF)


def _discard(value: Value, negations: tuple[OperationName, ...]) -> None:
    """Remove what nothing reads any more of a product, its negation or a
    chain of fused operations. A product left behind would count as a reader
    of its factors, and keep their loads out of the fused operation."""
    pending = [value]
    while pending:
        operation = g.defining_op(pending.pop())
        if (
            operation is None
            or operation.results[0].uses
            or operation.name not in (ops.I_FMul, I_FMA, *negations)
        ):
            continue
        inputs = g.data_inputs(operation)
        invalidate_operation(operation)
        pending.extend(inputs)


def _contract_sum(
    ctx: GenericRewriteContext, total: Operation, target: _Target
) -> bool:
    if not _flags(total) & FLAG_CONTRACT or not _fused_type(
        g.value_type(total.results[0]), target.scalar_half
    ):
        return False
    left, right = (operand.value for operand in total.operands)
    if left is right:
        return False
    subtraction = total.name is ops.I_FSub
    candidates = [
        (found, n)
        for n, value in enumerate((left, right))
        if (found := _product(ctx, value, total, target)) is not None
    ]
    if not candidates:
        return bool(_flags(total) & FLAG_REASSOC) and _contract_into_chain(
            ctx, total, target.latencies
        )
    (product, negated), n = candidates[0]
    a, b = g.data_inputs(product)
    taken = right if n else left
    replace_pure(
        total,
        _fused(
            total,
            (a, b),
            left if n else right,
            FMAProperties(
                negate_product=negated != (subtraction and n == 1),
                negate_addend=subtraction and n == 0,
                flags=_shared_flags(total, product),
            ),
        ),
    )
    _discard(taken, target.negations)
    return True


def _contract_into_chain(
    ctx: GenericRewriteContext, total: Operation, latencies: FloatLatencies | None
) -> bool:
    """`(a * b + c * d) + e`, `total`, as `a * b + (c * d + e)`, through any
    number of fused operations that only the next one reads."""
    for n in range(2):
        outer = g.defining_op(total.operands[n].value)
        rest = total.operands[1 - n].value
        # The signs of the chain's value and of `rest` in the total.
        subtracted = total.name is ops.I_FSub
        chain_sign = subtracted and n == 1
        rest_sign = subtracted and n == 0
        links: list[Operation] = []
        while (
            outer is not None
            and outer.name is I_FMA
            and outer.block is total.block
            and len(outer.results[0].uses) == 1
            and outer.props(FMAProperties).flags & FLAG_REASSOC
        ):
            links.append(outer)
            outer = g.defining_op(outer.operands[2].value)
        if (
            not links
            or outer is None
            or not _is_contractable(outer, ops.I_FMul)
            or not _flags(outer) & FLAG_REASSOC
            or outer.block is not total.block
            or len(outer.results[0].uses) != 1
            or (
                latencies is not None
                and cycles_around_loop(ctx.loops(), total, rest, latencies) is not None
            )
        ):
            continue
        # The sign each link's product has in the total, outermost first,
        # and then that of the plain product.
        signs = []
        sign = chain_sign
        negated_sum = False
        for link in links:
            properties = link.props(FMAProperties)
            negated_sum |= sign
            signs.append(sign != properties.negate_product)
            sign = sign != properties.negate_addend
        if negated_sum and not _flags(total) & FLAG_NSZ:
            continue
        a, b = g.data_inputs(outer)
        result = _fused(
            total,
            (a, b),
            rest,
            FMAProperties(
                negate_product=sign,
                negate_addend=rest_sign,
                flags=_shared_flags(total, outer),
            ),
        )
        for link, link_sign in zip(reversed(links), reversed(signs), strict=True):
            a, b, _ = g.data_inputs(link)
            result = _fused(
                total,
                (a, b),
                result,
                FMAProperties(
                    negate_product=link_sign,
                    flags=_flags(total) & link.props(FMAProperties).flags,
                ),
            )
        replace_pure(total, result)
        _discard(links[0].results[0], ())
        return True
    return False


def _negate_fused(_ctx: RewriteContext, negation: Operation) -> bool:
    """`-(a * b + c)` as `-(a * b) - c`, which differs only in the sign of an
    exact zero, where the negation's `nsz` ignores it."""
    (value,) = g.data_inputs(negation)
    fused = g.defining_op(value)
    if (
        not negation.props(FNegProperties).flags & FLAG_NSZ
        or fused is None
        or fused.name is not I_FMA
        or len(value.uses) != 1
    ):
        return False
    properties = fused.props(FMAProperties)
    a, b, c = g.data_inputs(fused)
    replace_pure(
        negation,
        _fused(
            fused,
            (a, b),
            c,
            replace(
                properties,
                negate_product=not properties.negate_product,
                negate_addend=not properties.negate_addend,
            ),
        ),
    )
    _discard(value, ())
    return True


def contract_sum_rule(
    latencies: FloatLatencies | None,
    *lowered_negations: OperationName,
    scalar_half: bool = False,
) -> RewriteRule[GenericRewriteContext]:
    target = _Target((ops.I_FNeg, *lowered_negations), latencies, scalar_half)
    return RewriteRule(
        partial(_contract_sum, target=target),
        operations=(ops.I_FAdd, ops.I_FSub),
    )


R_NEGATE_FUSED = RewriteRule(_negate_fused, operations=(ops.I_FNeg,))


def _form_native_fma(
    _ctx: RewriteContext, operation: Operation, scalar_half: bool = False
) -> bool:
    """`llvm.fma` and `llvm.fmuladd` of `float` or `double`, scalar or
    vector, and with `scalar_half` of a scalar `half`, as `I_FMA`."""
    call = g.call_properties(operation)
    if call.bundles:
        return False
    signature = call.function_type
    typ = signature.return_type
    lane_type = typ.element_type if isinstance(typ, VectorType) else typ
    if not _fused_type(typ, scalar_half):
        return False
    width = {typ_half: 16, typ_float: 32, typ_double: 64}[lane_type]
    vector = f"v{typ.num_elements}" if isinstance(typ, VectorType) else ""
    name = callee_name(operation)
    if name.rsplit(".", 1)[-1] != f"{vector}f{width}":
        return False
    arguments = g.call_arguments(operation)
    if (
        len(arguments) != 3
        or any(g.value_type(argument) != typ for argument in arguments)
        or signature.variable_arguments
    ):
        raise ValueError(f"Invalid floating-point intrinsic {name}")
    replace_pure(
        operation,
        build_value(
            operation.block,
            I_FMA,
            typ,
            arguments,
            FMAProperties(flags=call.flags & ~(FLAG_NNAN | FLAG_NINF)),
        ),
    )
    return True


R_FORM_FMA = RewriteRule(
    _form_native_fma,
    callees=("llvm.fmuladd.f32", "llvm.fmuladd.f64"),
    callee_prefixes=("llvm.fma.", "llvm.fmuladd.v"),
)
R_FORM_FMA_HALF = RewriteRule(
    partial(_form_native_fma, scalar_half=True),
    callees=("llvm.fmuladd.f16", "llvm.fmuladd.f32", "llvm.fmuladd.f64"),
    callee_prefixes=("llvm.fma.", "llvm.fmuladd.v"),
)
