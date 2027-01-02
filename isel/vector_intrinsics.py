"""Expand vector intrinsics into other vector operations before vector
legalization, independent of how legalization then treats their types, as
LLVM expands them before type legalization:

- `llvm.vector.reduce.fadd` and `fmul` take a start value and become one
  `extractelement` and one `fadd` or `fmul` per lane, in lane order from
  the start value, as ExpandReductions' ordered reduction does. With
  `reassoc` the high half of the lanes is combined with the low half until
  one is left, a chain of log2(lanes) operations, and the start value comes
  last, unless it is the operation's neutral element.
- `llvm.vector.reduce.{fmax,fmin,fmaximum,fminimum}` halve the same way, and
  vectors of `llvm.maxnum` and its relatives stay whole: both are the
  compares and selects of `float_minmax()` (isel/expand.py), one of each
  where the fast-math flags leave no NaN and no zero to care for.
- `llvm.experimental.vector.extract.last.active` selects each lane over the
  preceding result, in increasing lane order, starting from the fallback.
  The highest active lane wins; an all-false mask returns the fallback.
- `llvm.experimental.cttz.elts`, the number of the first set lane of a mask
  or the number of lanes if none is, becomes `llvm.cttz` of the mask
  bitcast to an integer of one bit per lane, zero-extended or truncated to
  the result: the count of a zero mask is the number of lanes, as the
  intrinsic's is. Fewer than 32 bits count as `i32` with the bit above the
  lanes set, unless a zero mask is poison. A mask that a compare makes
  reads its sign bits for that with one `movmsk`, which a test whether any
  lane is set shares. Masks of more than 32 lanes, other than 64, take
  SelectionDAGBuilder's expansion instead, as LLVM does for every mask:
  the lanes' numbers counted down from the number of lanes, selected under
  the mask, their unsigned maximum taken from the number of lanes.
- `llvm.vector.reduce.mul` of integer lanes halves like a reassociated
  `fmul` reduction, and `llvm.vector.partial.reduce.add` adds the pieces
  of the input that have the accumulator's lane count, in halving order,
  and then the accumulator, a grouping the intrinsic leaves open. Both are
  for targets without such an instruction; `R_INTEGER_REDUCTIONS` holds
  their rules, outside `VECTOR_INTRINSIC_RULES`.
- `llvm.{u,s}{add,sub,mul}.with.overflow` of vectors become the vector
  arithmetic and a vector compare for the overflow lanes, as LLVM's
  expandUADDSUBO, expandSADDSUBO and expandMULO: an unsigned sum overflows
  where it is below an operand, a difference where the minuend is below the
  subtrahend; a signed sum where `sum < a` differs from `b < 0`, a
  difference where `difference < a` differs from `b > 0`. Products of lanes
  up to 32 bits are taken in twice the width: the unsigned one overflows
  where its high half is not zero, the signed one where it is not the sign
  extension of its low half. Wider lanes call the scalar intrinsic each,
  `mul` and `seto` on x86. The `{vector, mask}` result is put together with
  `insertvalue`, whose `extractvalue`s read the two vectors.

`VECTOR_INTRINSIC_RULES` holds a rewrite rule for each, keyed by the
intrinsics it expands; the caller replaces nothing else. The reductions'
rule, `R_FLOAT_REDUCTIONS`, stands alone: it runs with the promotion of
`half` (isel/half_promotion.py), which takes their arithmetic, not them.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import replace
from functools import partial

from ir.ir import Block, Operation, OpOperand, Value, ValueProducer
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.calls import build_call, build_call_properties
from isel.expand import FLOAT_MINMAX_OPERATIONS, float_minmax
from isel.generic_build import (
    build_constant,
    build_iconst,
    build_poison,
    build_undef,
    build_value,
    function_of,
)
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    IndicesProperties,
    SelectProperties,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import replace_pure
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantInt,
    ConstantVector,
)
from llvm_ir.instructions import (
    FLAG_NINF,
    FLAG_NNAN,
    FLAG_NSZ,
    FLAG_REASSOC,
    Predicate,
)
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    StructType,
    Type,
    VectorType,
    typ_double,
    typ_float,
)
from mir.mioperation import MIOperationName, MIOperationProperties

from .rewrite_utils import declare_function
from .simplify.floating import is_any_zero, is_fp_one, is_positive_zero

# The name parts of the arithmetic intrinsics with an overflow flag.
_WITH_OVERFLOW = [
    [kind, "with", "overflow"]
    for kind in ("uadd", "usub", "sadd", "ssub", "umul", "smul")
]

# Floating-point reductions with a start value, by the step of each lane.
FLOAT_REDUCTIONS = {"fadd": ops.I_FAdd, "fmul": ops.I_FMul}


def _is_neutral_start(kind: str, start: Value, flags: int) -> bool:
    """Whether a reduction by `kind` that starts from `start` has the result
    of one without it: 1.0 for `fmul`, -0.0 for `fadd`, and 0.0 as well where
    the sign of a zero does not matter."""
    if kind == "fmul":
        return is_fp_one(start)
    return is_any_zero(start) and (
        bool(flags & FLAG_NSZ) or not is_positive_zero(start)
    )


def _lanes(block: Block, vector: Value, first: int, count: int) -> Value:
    """`count` lanes of `vector` from `first` on, a single one as a scalar."""
    function = function_of(block)
    typ = g.value_type(vector)
    assert isinstance(typ, VectorType)
    if count == 1:
        return build_value(
            block,
            ops.I_ExtractElement,
            typ.element_type,
            (vector, build_iconst(function, IntegerType(64), first)),
            MIOperationProperties(),
        )
    if count == typ.num_elements:
        return vector
    i32 = IntegerType(32)
    mask = ConstantVector(
        VectorType(i32, count), [ConstantInt(i32, first + n) for n in range(count)]
    )
    return build_value(
        block,
        ops.I_ShuffleVector,
        VectorType(typ.element_type, count),
        (vector, build_poison(function, typ), build_constant(function, mask)),
        MIOperationProperties(),
    )


def _arithmetic_step(
    block: Block,
    name: MIOperationName,
    properties: BinOpProperties,
    low: Value,
    high: Value,
) -> Value:
    # Each step owns its properties.
    return build_value(block, name, g.value_type(low), (low, high), replace(properties))


def halving_reduction(
    block: Block, step: Callable[[Value, Value], Value], vector: Value
) -> Value:
    """The lanes of `vector` combined by `step`, the high half with the low
    half until one lane is left.

    Lanes behind the highest power of two join in groups of one, once the
    others are down to that many: twelve lanes are 8, then 4 and the last 4,
    seven are 4, 2 and lanes 4 and 5, 1 and lane 6. Every group starts at a
    multiple of its size, so that taking it apart crosses no register.
    """
    typ = g.value_type(vector)
    assert isinstance(typ, VectorType)
    lanes = typ.num_elements
    width = 1 << (lanes.bit_length() - 1)
    joined = width
    result = _lanes(block, vector, 0, width)
    while width > 1:
        width //= 2
        low, high = (_lanes(block, result, n, width) for n in (0, width))
        result = step(low, high)
        if lanes & width:
            others = _lanes(block, vector, joined, width)
            result = step(result, others)
            joined += width
    return result


def expand_float_reduction(operation: Operation) -> Value:
    name = operation.props(BuiltinCallProperties).callee_name
    step = FLOAT_REDUCTIONS[name.split(".")[3]]
    arguments = g.call_arguments(operation)
    vector_type = g.value_type(arguments[1]) if len(arguments) == 2 else None
    if not isinstance(vector_type, VectorType) or vector_type.scalable:
        raise ValueError(f"Invalid vector reduction {name}")
    start, vector = arguments
    element = vector_type.element_type
    flags = g.call_properties(operation).flags
    if flags & FLAG_REASSOC:
        # What holds for the lanes and the result need not hold for the sums
        # in between.
        properties = BinOpProperties(flags=flags & ~(FLAG_NNAN | FLAG_NINF))
        result = halving_reduction(
            operation.block,
            partial(_arithmetic_step, operation.block, step, properties),
            vector,
        )
        if _is_neutral_start(name.split(".")[3], start, flags):
            return result
        return build_value(operation.block, step, element, (start, result), properties)
    result = start
    for n in range(vector_type.num_elements):
        lane = build_value(
            operation.block,
            ops.I_ExtractElement,
            element,
            (vector, build_iconst(function_of(operation), IntegerType(64), n)),
            MIOperationProperties(),
        )
        result = build_value(
            operation.block,
            step,
            element,
            (result, lane),
            BinOpProperties(),
        )
    return result


def _fixed_integer_vector(value: Value) -> VectorType | None:
    typ = g.value_type(value)
    if (
        isinstance(typ, VectorType)
        and not typ.scalable
        and isinstance(typ.element_type, IntegerType)
    ):
        return typ
    return None


def _mul_reduction(_ctx: RewriteContext, operation: Operation) -> bool:
    (vector,) = g.call_arguments(operation)
    if _fixed_integer_vector(vector) is None:
        return False
    block = operation.block
    step = partial(_arithmetic_step, block, ops.I_Mul, BinOpProperties())
    replace_pure(operation, halving_reduction(block, step, vector))
    return True


def _partial_add_reduction(_ctx: RewriteContext, operation: Operation) -> bool:
    accumulator, vector = g.call_arguments(operation)
    typ = _fixed_integer_vector(accumulator)
    source = _fixed_integer_vector(vector)
    if (
        typ is None
        or source is None
        or typ.num_elements < 2
        or source.num_elements % typ.num_elements
    ):
        return False
    block = operation.block
    count = typ.num_elements
    pieces = [
        _lanes(block, vector, first, count)
        for first in range(0, source.num_elements, count)
    ]
    while len(pieces) > 1:
        half = (len(pieces) + 1) // 2
        pieces = [
            _arithmetic_step(
                block, ops.I_Add, BinOpProperties(), pieces[n], pieces[n + half]
            )
            if n + half < len(pieces)
            else pieces[n]
            for n in range(half)
        ]
    result = _arithmetic_step(
        block, ops.I_Add, BinOpProperties(), accumulator, pieces[0]
    )
    replace_pure(operation, result)
    return True


R_INTEGER_REDUCTIONS = (
    RewriteRule(_mul_reduction, callee_prefixes=("llvm.vector.reduce.mul.",)),
    RewriteRule(
        _partial_add_reduction, callee_prefixes=("llvm.vector.partial.reduce.add.",)
    ),
)


def _minmax_step(block: Block, stem: str, flags: int, low: Value, high: Value) -> Value:
    return float_minmax(block, stem, g.value_type(low), low, high, flags)


def _float_minmax_reduction(_ctx: RewriteContext, operation: Operation) -> bool:
    """Halves, whatever the flags: the order shows only in which of several
    NaNs and, without an order of the zeros, which zero is the result."""
    if _reads_or_returns_scalable(operation):
        return False
    (vector,) = g.call_arguments(operation)
    if _element_type(vector) not in (typ_float, typ_double):
        return False
    kind = operation.props(BuiltinCallProperties).callee_name.split(".")[3]
    step = partial(
        _minmax_step,
        operation.block,
        FLOAT_MINMAX_OPERATIONS[kind],
        g.call_properties(operation).flags,
    )
    replace_pure(operation, halving_reduction(operation.block, step, vector))
    return True


def _float_minmax(_ctx: RewriteContext, operation: Operation) -> bool:
    """Scalars are left to scalar legalization (`expand_float_minmax()`)."""
    if _reads_or_returns_scalable(operation):
        return False
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, VectorType) or typ.element_type not in (
        typ_float,
        typ_double,
    ):
        return False
    stem = operation.props(BuiltinCallProperties).callee_name.split(".")[1]
    lhs, rhs = g.call_arguments(operation)
    flags = g.call_properties(operation).flags
    replace_pure(operation, float_minmax(operation.block, stem, typ, lhs, rhs, flags))
    return True


def _scalable(typ: Type) -> bool:
    if isinstance(typ, VectorType):
        return typ.scalable
    if isinstance(typ, StructType):
        return any(_scalable(member) for member in typ.contained_types)
    return False


def _reads_or_returns_scalable(call: Operation) -> bool:
    """Whether `call` takes or gives a scalable vector. The expansions
    here take fixed vectors apart lane by lane, so they leave such a call
    alone, and the target refuses its type as it refuses every other
    scalable value."""
    return _scalable(g.call_properties(call).function_type.return_type) or any(
        _scalable(g.value_type(argument)) for argument in g.call_arguments(call)
    )


def _element_type(vector: Value) -> Type | None:
    typ = g.value_type(vector)
    return typ.element_type if isinstance(typ, VectorType) else None


def _first_set_lane(operation: Operation) -> Value:
    block = operation.block
    function = function_of(block)
    name = operation.props(BuiltinCallProperties).callee_name
    arguments = g.call_arguments(operation)
    mask_type = g.value_type(arguments[0]) if len(arguments) == 2 else None
    typ = g.value_type(operation.results[0])
    if (
        not isinstance(mask_type, VectorType)
        or mask_type.scalable
        or mask_type.element_type != IntegerType(1)
        or not isinstance(typ, IntegerType)
    ):
        raise ValueError(f"Invalid {name}")
    lanes = mask_type.num_elements
    if lanes <= 32 or lanes == 64:
        return _count_mask_bits(operation, arguments[0], arguments[1], typ)
    counts_type = VectorType(typ, lanes)
    counts = ConstantVector(
        counts_type, [ConstantInt(typ, lanes - n) for n in range(lanes)]
    )
    selected = build_value(
        block,
        ops.I_Select,
        counts_type,
        (
            arguments[0],
            build_constant(function, counts),
            build_constant(function, ConstantAggregateZero(counts_type)),
        ),
        SelectProperties(),
    )
    reduction_type = FunctionType(typ, (counts_type,), False)
    reduction = declare_function(
        function,
        f"llvm.vector.reduce.umax.v{lanes}i{typ.bits}",
        reduction_type,
    )
    maximum = build_call(
        block,
        typ,
        (build_constant(function, reduction), selected),
        build_call_properties(
            ops.I_BuiltinCall,
            {
                "function_type": reduction_type,
                "num_arguments": 1,
                "argument_attributes": (),
            },
        ),
    )
    return build_value(
        block,
        ops.I_Sub,
        typ,
        (build_iconst(function, typ, lanes), maximum.results[0]),
        BinOpProperties(),
    )


def _count_mask_bits(
    operation: Operation, mask: Value, zero_is_poison: Value, typ: IntegerType
) -> Value:
    """`llvm.cttz` of `mask`'s bits, extended or truncated to `typ`. Fewer
    than 32 bits count as `i32`, with the bit above them set unless a zero
    mask is poison."""
    block = operation.block
    mask_type = g.value_type(mask)
    assert isinstance(mask_type, VectorType)
    lanes = mask_type.num_elements
    bits = build_value(
        block,
        ops.I_BitCast,
        IntegerType(lanes),
        (mask,),
        CastProperties(),
    )
    count_type = IntegerType(max(lanes, 32))
    flag = zero_is_poison
    if lanes < 32:
        bits = build_value(
            block,
            ops.I_ZExt,
            count_type,
            (bits,),
            CastProperties(),
        )
        if g.int_constant(zero_is_poison) != 1:
            bits = build_value(
                block,
                ops.I_Or,
                count_type,
                (
                    bits,
                    build_iconst(function_of(operation), count_type, 1 << lanes),
                ),
                BinOpProperties(),
            )
        flag = build_iconst(function_of(operation), IntegerType(1), 1)
    function_type = FunctionType(count_type, (count_type, IntegerType(1)), False)
    function = declare_function(
        function_of(operation), f"llvm.cttz.i{count_type.bits}", function_type
    )
    count = build_call(
        block,
        count_type,
        (build_constant(function_of(operation), function), bits, flag),
        build_call_properties(
            ops.I_BuiltinCall,
            {
                "function_type": function_type,
                "num_arguments": 2,
                "argument_attributes": (),
            },
        ),
    )
    if typ.bits == count_type.bits:
        return count.results[0]
    extend = ops.I_ZExt if typ.bits > count_type.bits else ops.I_Trunc
    return build_value(
        block,
        extend,
        typ,
        (count.results[0],),
        CastProperties(),
    )


def _last_active_lane(operation: Operation) -> Value:
    block = operation.block
    function = function_of(block)
    name = operation.props(BuiltinCallProperties).callee_name
    arguments = g.call_arguments(operation)
    typ = g.value_type(arguments[0]) if len(arguments) == 3 else None
    if not isinstance(typ, VectorType) or typ.scalable:
        raise ValueError(f"Invalid {name}")
    vector, mask, fallback = arguments
    element = typ.element_type
    if (
        g.value_type(mask) != VectorType(IntegerType(1), typ.num_elements)
        or g.value_type(fallback) != element
        or g.call_properties(operation).function_type.return_type != element
    ):
        raise ValueError(f"Invalid {name}")
    result: Value = fallback
    for n in range(typ.num_elements):
        index = ConstantInt(IntegerType(64), n)
        lane = build_value(
            block,
            ops.I_ExtractElement,
            element,
            (vector, build_constant(function, index)),
            MIOperationProperties(),
        )
        active = build_value(
            block,
            ops.I_ExtractElement,
            IntegerType(1),
            (mask, build_constant(function, index)),
            MIOperationProperties(),
        )
        result = build_value(
            block,
            ops.I_Select,
            element,
            (active, lane, result),
            SelectProperties(),
        )
    return result


def _with_overflow(operation: Operation) -> None:
    name = operation.props(BuiltinCallProperties).callee_name
    arguments = g.call_arguments(operation)
    typ = g.call_properties(operation).function_type.return_type
    if (
        not isinstance(typ, StructType)
        or len(typ.contained_types) != 2
        or len(arguments) != 2
    ):
        raise ValueError(f"Invalid {name}")
    vector_type, mask_type = typ.contained_types
    if (
        not isinstance(vector_type, VectorType)
        or vector_type.scalable
        or not isinstance(vector_type.element_type, IntegerType)
        or mask_type != VectorType(IntegerType(1), vector_type.num_elements)
        or any(g.value_type(argument) != vector_type for argument in arguments)
    ):
        raise ValueError(f"Invalid {name}")
    a, b = arguments
    kind = name.split(".")[1]
    result: Value
    overflow: Value
    if kind in ("umul", "smul"):
        if vector_type.element_type.bits <= 32:
            result, overflow = _wide_product(operation.block, kind == "smul", a, b)
        else:
            result, overflow = _lane_products(operation.block, name, a, b)
    else:
        arithmetic = ops.I_Add if kind.endswith("add") else ops.I_Sub
        result = build_value(
            operation.block,
            arithmetic,
            vector_type,
            (a, b),
            BinOpProperties(),
        )
        if kind == "uadd":
            overflow = _compare(operation.block, Predicate.ULT, result, a)
        elif kind == "usub":
            overflow = _compare(operation.block, Predicate.ULT, a, b)
        else:
            below = _compare(operation.block, Predicate.SLT, result, a)
            zero = build_constant(
                function_of(operation), ConstantAggregateZero(vector_type)
            )
            sign = _compare(
                operation.block,
                Predicate.SLT if kind == "sadd" else Predicate.SGT,
                b,
                zero,
            )
            overflow = build_value(
                operation.block,
                ops.I_Xor,
                mask_type,
                (below, sign),
                BinOpProperties(),
            )
    parts = (result, overflow)
    for use in list(g.result_value(operation).uses):
        if not isinstance(use, OpOperand):
            continue
        user = use.owner
        if user.name is ops.I_ExtractValue:
            indices = user.props(ops.IndicesProperties).indices
            if indices in ((0,), (1,)):
                replace_uses_with(user.results[0], parts[indices[0]])
                invalidate_operation(user)
    for part in parts:
        _forward_lanes(part)
    if g.result_value(operation).uses:
        pair = build_value(
            operation.block,
            ops.I_InsertValue,
            typ,
            (build_undef(function_of(operation), typ), result),
            IndicesProperties(indices=(0,)),
        )
        replace_pure(
            operation,
            build_value(
                operation.block,
                ops.I_InsertValue,
                typ,
                (pair, overflow),
                IndicesProperties(indices=(1,)),
            ),
        )
    else:
        # Nothing reads the struct any more; only its state goes on.
        replace_pure(operation, result)


def _forward_lanes(vector: Value) -> None:
    """Read the lanes that `vector`'s readers extract at a constant index
    from the `insertelement`s that put them in, so that lanes nobody reads
    need not be computed and the mask is not a vector for one lane."""
    for use in list(vector.uses):
        if not isinstance(use, OpOperand) or use.number != 0:
            continue
        user = use.owner
        if user.name is not ops.I_ExtractElement:
            continue
        index = g.int_constant(user.operands[1].value)
        source: ValueProducer = vector.owner
        while (
            index is not None
            and isinstance(source, Operation)
            and source.name is ops.I_InsertElement
        ):
            if g.int_constant(source.operands[2].value) == index:
                replace_uses_with(user.results[0], source.operands[1].value)
                invalidate_operation(user)
                break
            source = source.operands[0].value.owner


def _compare(
    block: Block,
    predicate: Predicate,
    left: Value,
    right: Value,
) -> Value:
    typ = g.value_type(left)
    assert isinstance(typ, VectorType)
    mask_type = VectorType(IntegerType(1), typ.num_elements)
    return build_value(
        block,
        ops.I_ICmp,
        mask_type,
        (left, right),
        CompareProperties(pred=predicate),
    )


def _wide_product(
    block: Block, signed: bool, a: Value, b: Value
) -> tuple[Value, Value]:
    """The product of lanes of at most 32 bits, and whether it does not fit
    their width, from its high half, taken in twice the width."""
    function = function_of(block)
    typ = g.value_type(a)
    assert isinstance(typ, VectorType) and isinstance(typ.element_type, IntegerType)
    bits = typ.element_type.bits
    wide_element = IntegerType(2 * bits)
    wide = VectorType(wide_element, typ.num_elements)
    extend = ops.I_SExt if signed else ops.I_ZExt
    product = build_value(
        block,
        ops.I_Mul,
        wide,
        (
            build_value(
                block,
                extend,
                wide,
                (a,),
                CastProperties(),
            ),
            build_value(
                block,
                extend,
                wide,
                (b,),
                CastProperties(),
            ),
        ),
        BinOpProperties(),
    )
    low = build_value(
        block,
        ops.I_Trunc,
        typ,
        (product,),
        CastProperties(),
    )
    shift = ConstantVector(wide, [ConstantInt(wide_element, bits)] * typ.num_elements)
    high = build_value(
        block,
        ops.I_Trunc,
        typ,
        (
            build_value(
                block,
                ops.I_LShr,
                wide,
                (product, build_constant(function, shift)),
                BinOpProperties(),
            ),
        ),
        CastProperties(),
    )
    if not signed:
        zero = build_constant(function, ConstantAggregateZero(typ))
        return low, _compare(block, Predicate.NE, high, zero)
    sign_shift = ConstantVector(
        typ, [ConstantInt(typ.element_type, bits - 1)] * typ.num_elements
    )
    sign = build_value(
        block,
        ops.I_AShr,
        typ,
        (low, build_constant(function, sign_shift)),
        BinOpProperties(),
    )
    return low, _compare(block, Predicate.NE, high, sign)


def _lane_products(block: Block, name: str, a: Value, b: Value) -> tuple[Value, Value]:
    """The scalar intrinsic for each lane, its two results put into vectors."""
    typ = g.value_type(a)
    assert isinstance(typ, VectorType) and isinstance(typ.element_type, IntegerType)
    element = typ.element_type
    flag = IntegerType(1)
    mask_type = VectorType(flag, typ.num_elements)
    pair = StructType((element, flag))
    function_type = FunctionType(pair, (element, element), False)
    stem = name.rsplit(".", 1)[0]
    function = declare_function(
        function_of(block), f"{stem}.i{element.bits}", function_type
    )
    result: Value = build_undef(function_of(block), typ)
    overflow: Value = build_undef(function_of(block), mask_type)
    for n in range(typ.num_elements):
        index = ConstantInt(IntegerType(64), n)
        call = build_call(
            block,
            pair,
            (
                build_constant(function_of(block), function),
                build_value(
                    block,
                    ops.I_ExtractElement,
                    element,
                    (a, build_constant(function_of(block), index)),
                    MIOperationProperties(),
                ),
                build_value(
                    block,
                    ops.I_ExtractElement,
                    element,
                    (b, build_constant(function_of(block), index)),
                    MIOperationProperties(),
                ),
            ),
            build_call_properties(
                ops.I_BuiltinCall,
                {
                    "function_type": function_type,
                    "num_arguments": 2,
                    "argument_attributes": (),
                },
            ),
        )
        lane = build_value(
            block,
            ops.I_ExtractValue,
            element,
            (call.results[0],),
            IndicesProperties(indices=(0,)),
        )
        bit = build_value(
            block,
            ops.I_ExtractValue,
            flag,
            (call.results[0],),
            IndicesProperties(indices=(1,)),
        )
        result = build_value(
            block,
            ops.I_InsertElement,
            typ,
            (
                result,
                lane,
                build_constant(function_of(block), index),
            ),
            MIOperationProperties(),
        )
        overflow = build_value(
            block,
            ops.I_InsertElement,
            mask_type,
            (
                overflow,
                bit,
                build_constant(function_of(block), index),
            ),
            MIOperationProperties(),
        )
    return result, overflow


def _fixed_vector_splice(_ctx: RewriteContext, operation: Operation) -> bool:
    """A fixed-vector splice of a constant offset is a shuffle."""
    typ = g.value_type(g.result_value(operation))
    if not isinstance(typ, VectorType) or typ.scalable:
        return False
    first, second, offset = g.call_arguments(operation)
    count = g.int_constant(offset)
    if count is None:
        return False
    name = operation.props(BuiltinCallProperties).callee_name
    lanes = typ.num_elements
    if name.startswith("llvm.vector.splice.right."):
        start = lanes - count if count >= 0 else -1
    elif name.startswith("llvm.vector.splice.left."):
        start = count
    else:
        # LLVM 21 used one intrinsic and signed offsets for both directions.
        start = lanes + count if count < 0 else count
    block = operation.block
    function = function_of(block)
    if not 0 <= start <= lanes:
        result = build_poison(function, typ)
    else:
        i32 = IntegerType(32)
        mask = build_constant(
            function,
            ConstantVector(
                VectorType(i32, lanes),
                [ConstantInt(i32, index) for index in range(start, start + lanes)],
            ),
        )
        result = build_value(
            block,
            ops.I_ShuffleVector,
            typ,
            (first, second, mask),
            MIOperationProperties(),
        )
    replace_pure(operation, result)
    return True


def _replace_by(
    _ctx: RewriteContext,
    operation: Operation,
    expand: Callable[[Operation], Value],
) -> bool:
    if _reads_or_returns_scalable(operation):
        return False
    replace_pure(operation, expand(operation))
    return True


def _vector_with_overflow(_ctx: RewriteContext, operation: Operation) -> bool:
    if _reads_or_returns_scalable(operation):
        return False
    if not isinstance(g.value_type(g.call_arguments(operation)[0]), VectorType):
        return False
    _with_overflow(operation)
    return True


R_FLOAT_REDUCTIONS = RewriteRule(
    partial(_replace_by, expand=expand_float_reduction),
    callee_prefixes=tuple(f"llvm.vector.reduce.{kind}." for kind in FLOAT_REDUCTIONS),
)
R_FLOAT_MINMAX_REDUCTIONS = RewriteRule(
    _float_minmax_reduction,
    callee_prefixes=tuple(
        f"llvm.vector.reduce.{kind}."
        for kind in ("fmax", "fmin", "fmaximum", "fminimum")
    ),
)
R_FLOAT_MINMAX = RewriteRule(
    _float_minmax,
    callee_prefixes=tuple(f"llvm.{stem}." for stem in FLOAT_MINMAX_OPERATIONS.values()),
)
R_LAST_ACTIVE_LANE = RewriteRule(
    partial(_replace_by, expand=_last_active_lane),
    callee_prefixes=("llvm.experimental.vector.extract.last.active.",),
)
R_FIRST_SET_LANE = RewriteRule(
    partial(_replace_by, expand=_first_set_lane),
    callee_prefixes=("llvm.experimental.cttz.elts.",),
)
R_VECTOR_WITH_OVERFLOW = RewriteRule(
    _vector_with_overflow,
    callee_prefixes=tuple(
        f"llvm.{kind}.with.overflow." for kind, _, _ in _WITH_OVERFLOW
    ),
)


# The expansions of this module, each under the intrinsics it expands.
def _three_way_compare(_ctx: RewriteContext, call: Operation) -> bool:
    """`llvm.scmp` and `llvm.ucmp` of vectors: -1, 0 or 1 in each lane, the
    mask of `a < b` minus that of `a > b`, whose lanes are 0 and -1. Both
    comparisons read one choice of an undefined lane."""
    if _reads_or_returns_scalable(call):
        return False
    name = call.props(BuiltinCallProperties).callee_name
    result_type = g.value_type(call.results[0])
    first, second = g.call_arguments(call)
    typ = g.value_type(first)
    if not isinstance(result_type, VectorType) or not isinstance(typ, VectorType):
        return False  # `expand_three_way_compare()`
    assert isinstance(result_type.element_type, IntegerType)
    # Lanes of less than a byte are computed in bytes.
    lanes = result_type
    if result_type.element_type.bits < 8:
        lanes = VectorType(IntegerType(8), result_type.num_elements)
    signed = name.startswith("llvm.scmp.")
    block = call.block
    first, second = (
        build_value(block, ops.I_Freeze, typ, (value,), MIOperationProperties())
        for value in (first, second)
    )
    masks = [
        build_value(
            block,
            ops.I_SExt,
            lanes,
            (
                build_value(
                    block,
                    ops.I_ICmp,
                    VectorType(IntegerType(1), typ.num_elements),
                    (first, second),
                    CompareProperties(pred=predicate),
                ),
            ),
            CastProperties(),
        )
        for predicate in (
            (Predicate.SLT, Predicate.SGT) if signed else (Predicate.ULT, Predicate.UGT)
        )
    ]
    result = build_value(block, ops.I_Sub, lanes, masks, BinOpProperties())
    if lanes is not result_type:
        result = build_value(
            block, ops.I_Trunc, result_type, (result,), CastProperties()
        )
    replace_pure(call, result)
    return True


R_THREE_WAY_COMPARE = RewriteRule(
    _three_way_compare, callee_prefixes=("llvm.scmp.", "llvm.ucmp.")
)
R_FIXED_VECTOR_SPLICE = RewriteRule(
    _fixed_vector_splice,
    callee_prefixes=("llvm.vector.splice.", "llvm.experimental.vector.splice."),
)

VECTOR_INTRINSIC_RULES = (
    R_THREE_WAY_COMPARE,
    R_FIXED_VECTOR_SPLICE,
    R_FLOAT_MINMAX_REDUCTIONS,
    R_FLOAT_MINMAX,
    R_LAST_ACTIVE_LANE,
    R_FIRST_SET_LANE,
    R_VECTOR_WITH_OVERFLOW,
)
