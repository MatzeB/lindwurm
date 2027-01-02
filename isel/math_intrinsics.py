"""Rewrite rules for the floating-point math intrinsics that have to become
something else while their types are whole: before `fp128` is its bits
(isel/quad.py), `half` is promoted and vectors are legalized.

Most math intrinsics need nothing here. `llvm.atan` of a vector is one
`llvm.atan` per lane (isel/vector_legalize.py), of a `half` one in `float`
(isel/half_promotion.py), of an `fp128` a call of `atanf128`
(isel/quad.py), and what is left the target calls in its C library.
`math_intrinsic_rules()` are for the others; the target runs them with its
rewrites of library calls:

- `llvm.powi` with a constant exponent becomes the products of its binary
  digits, the squares from the right, as compiler-rt's `__powidf2` and LLVM
  multiply them, so that the result is the same to the bit; a negative
  exponent divides one by the result:

      %r = call double @llvm.powi.f64.i32(double %x, i32 -6)

      %x2 = fmul %x, %x
      %x4 = fmul %x2, %x2
      %x6 = fmul %x2, %x4
      %r = fdiv 1.0, %x6

  When optimizing for size only a short chain does, else the call stays.
- `llvm.sincos`, `llvm.modf` and `llvm.frexp` return two values. Those of
  vectors become the scalar intrinsic of each lane, those of `half` are
  computed in `float`, and those of `fp128` call the C library
  (`call_float_pair()`, which the target uses for its other types).
- `llvm.canonicalize` is a product with one, which quiets a signaling NaN
  and flushes a subnormal where the mode says so. The one is behind an
  `llvm.arithmetic.fence`: nothing may simplify the product away.
- `llvm.arithmetic.fence` of `half` and `fp128` is its operand: their
  arithmetic rounds or calls at each step, nothing is regrouped across it.
  Others stay a call, which no pattern looks through, until selection.
- Minimum and maximum of `x86_fp80` and `fp128`, but for `maxnum` and
  `minnum`, which the C library has, become compares and selects, tests of
  the class of `half`, `bfloat` and `fp128` tests of their bits, and
  saturating conversions of `fp128` a conversion and selects.
- Ordered reductions of `half` round at each step, so they are taken apart
  while the lanes are still `half`.
"""

from __future__ import annotations

from fractions import Fraction
from functools import partial

from ir.ir import Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import build_call, build_call_properties, callee_name
from isel.expand import (
    FLOAT_MINMAX_OPERATIONS,
    expand_saturating_conversion,
    float_class_test,
    float_minmax,
)
from isel.generic_build import (
    build_constant,
    build_fconst,
    build_iconst,
    build_poison,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ops import (
    AllocaProperties,
    BinOpProperties,
    CastProperties,
    IndicesProperties,
    LoadProperties,
)
from isel.half_bits import HALF_TYPES
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import declare_function, replace_pure
from isel.vector_intrinsics import FLOAT_REDUCTIONS, expand_float_reduction
from llvm_ir.constants import ConstantFP, ConstantVector
from llvm_ir.float_format import FORMATS, encode
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    StructType,
    Type,
    VectorType,
    typ_double,
    typ_float,
    typ_fp128,
    typ_void,
    typ_x86_fp80,
)
from mir.arbitrary import arbitrary_state, is_arbitrary
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import input_state, type_state

_I32 = IntegerType(32)
_FORMAT_NAMES = {
    typ_float: "f32",
    typ_double: "f64",
    typ_x86_fp80: "f80",
    typ_fp128: "f128",
}
_LIBM_SUFFIXES = {typ_float: "f", typ_double: "", typ_x86_fp80: "l", typ_fp128: "f128"}
# The intrinsics with two results: whether each is written through a
# pointer, the others being what the C function returns, and whether the
# second is an i32.
_PAIRS = {
    "frexp": (1, True),
    "modf": (1, False),
    "sincos": (2, False),
}
# With `optsize` an exponent expands while its digits and the ones among them
# are fewer than this, as LLVM's isBeneficialToExpandPowI() has it.
_SIZE_LIMIT = 7


def _element(typ: Type) -> Type:
    return typ.element_type if isinstance(typ, VectorType) else typ


def _intrinsic_name(typ: Type) -> str:
    lanes = f"v{typ.num_elements}" if isinstance(typ, VectorType) else ""
    return f"{lanes}{_FORMAT_NAMES[_element(typ)]}"


def build_math_call(
    block: Block, name: str, result: Type, arguments: tuple[Value, ...]
) -> Value:
    """A call of the intrinsic or C function `name`, which has no effects."""
    function = function_of(block)
    signature = FunctionType(
        result, tuple(g.value_type(value) for value in arguments), False
    )
    callee = declare_function(function, name, signature)
    call = build_call(
        block,
        result,
        (build_constant(function, callee), *arguments),
        build_call_properties(
            ops.I_Call,
            {
                "function_type": signature,
                "num_arguments": len(arguments),
                "attributes": UNORDERED_ATTRIBUTES,
            },
        ),
    )
    call.add_operand(arbitrary_state(function))
    call.add_result(type_state)
    return call.results[0]


def _fence(block: Block, value: Value) -> Value:
    typ = g.value_type(value)
    return build_math_call(
        block, f"llvm.arithmetic.fence.{_intrinsic_name(typ)}", typ, (value,)
    )


def _float_one(block: Block, typ: Type) -> Value:
    """1.0, in every lane of a vector."""
    element = _element(typ)
    bits, _ = encode(FORMATS[element], False, Fraction(1))
    if isinstance(typ, VectorType):
        lanes = [ConstantFP(element, bits)] * typ.num_elements
        return build_constant(function_of(block), ConstantVector(typ, lanes))
    return build_fconst(function_of(block), typ, bits)


def _cast(block: Block, name: MIOperationName, typ: Type, value: Value) -> Value:
    return build_value(block, name, typ, (value,), CastProperties())


def _expand_powi(for_size: bool, _ctx: RewriteContext, call: Operation) -> bool:
    base, power = g.call_arguments(call)
    exponent = g.int_constant(power)
    if exponent is None or g.call_properties(call).bundles:
        return False
    magnitude = abs(exponent)
    steps = magnitude.bit_length() - 1 + magnitude.bit_count()
    typ = g.value_type(base)
    # A product of `fp128` is a call itself.
    if _element(typ) is typ_fp128 and steps > 2:
        return False
    if for_size and steps >= _SIZE_LIMIT:
        return False
    block = call.block
    flags = g.call_properties(call).flags
    result: Value | None = None
    square = base
    left = magnitude
    while left:
        if left & 1:
            result = (
                square
                if result is None
                else build_value(
                    block,
                    ops.I_FMul,
                    typ,
                    (result, square),
                    BinOpProperties(flags=flags),
                )
            )
        left >>= 1
        if left:
            square = build_value(
                block, ops.I_FMul, typ, (square, square), BinOpProperties(flags=flags)
            )
    if result is None:
        result = _float_one(block, typ)
    elif exponent < 0:
        result = build_value(
            block,
            ops.I_FDiv,
            typ,
            (_float_one(block, typ), result),
            BinOpProperties(flags=flags),
        )
    replace_pure(call, result)
    return True


def call_float_pair(
    block: Block, stem: str, argument: Value, state: Value | None = None
) -> tuple[Value, Value, Value]:
    """The two results of `sincos`, `modf` or `frexp` of the C library for a
    scalar `argument`, and the state after it. The function writes into
    slots of its own. Without a `state` that orders the intrinsic, the call
    and the loads go in a chain of their own from the block's rather than
    from the arbitrary one, which a call that writes memory may not read
    (isel/call_state.py)."""
    first, second, after, _ = _call_float_pair(block, stem, argument, state)
    return first, second, after


def _call_float_pair(
    block: Block,
    stem: str,
    argument: Value,
    state: Value | None,
    suffix: str | None = None,
) -> tuple[Value, Value, Value, Operation]:
    function = function_of(block)
    typ = g.value_type(argument)
    stored, integer = _PAIRS[stem]
    stored_type = _I32 if integer else typ
    entry = function.entry()
    slots = [
        build_value(
            entry,
            ops.I_Alloca,
            PointerType(0),
            (build_iconst(function, _I32, 1),),
            AllocaProperties(allocated_type=stored_type, align=0),
        )
        for _ in range(stored)
    ]
    result = typ if stored == 1 else typ_void
    signature = FunctionType(
        result, (typ, *(PointerType(0) for _ in range(stored))), False
    )
    symbol = stem + (_LIBM_SUFFIXES[typ] if suffix is None else suffix)
    call = build_call(
        block,
        result,
        (
            build_constant(function, declare_function(function, symbol, signature)),
            argument,
            *slots,
        ),
        build_call_properties(
            ops.I_Call,
            {
                "function_type": signature,
                "num_arguments": 1 + stored,
                "runtime_call": True,
            },
        ),
    )
    call.add_operand(block.arguments[0] if state is None else state)
    after = call.add_result(type_state)
    values = [] if stored == 2 else [call.results[0]]
    for slot in slots:
        value, after = build_values(
            block,
            ops.I_Load,
            (stored_type, type_state),
            (slot, after),
            LoadProperties(
                align=function.data_layout.abi_alignment(stored_type),
                volatile=False,
                ordering=None,
                elementwise=False,
            ),
        )
        values.append(value)
    first, second = values
    return first, second, after, call


def lower_float_pair(
    operation: Operation, *, extracts: bool = False, suffix: str | None = None
) -> Operation:
    """A scalar `llvm.frexp`, `llvm.modf` or `llvm.sincos` as the call of
    the C library's function (`call_float_pair()`), which this returns for
    the target to lower as any call. With `extracts`, each `extractvalue`
    of the pair reads its value instead, for a target without aggregate
    values; a pair is built only for other readers. `suffix` replaces that
    of the type's C functions (`l` for an `fp128` that is `long double`)."""
    name = callee_name(operation)
    (argument,) = g.call_arguments(operation)
    pair_type = g.call_properties(operation).function_type.return_type
    state = input_state(operation)
    first, second, after, call = _call_float_pair(
        operation.block,
        name.split(".")[1],
        argument,
        None if is_arbitrary(state) else state,
        suffix,
    )
    if pair_type != StructType((g.value_type(first), g.value_type(second))):
        raise ValueError(f"Invalid signature for {name}")
    value = next(r for r in operation.results if r.type is not type_state)
    if extracts:
        for use in list(value.uses):
            if not isinstance(use, OpOperand):
                continue
            reader = use.owner
            if reader.name is ops.I_ExtractValue:
                (index,) = reader.props(IndicesProperties).indices
                replace_uses_with(reader.results[0], (first, second)[index])
                invalidate_operation(reader)
    if value.uses:
        pair = build_pair(operation.block, pair_type, first, second)
        replace_uses_with(value, pair)
    for result in operation.results:
        if result.type is type_state:
            replace_uses_with(result, after)
    invalidate_operation(operation)
    return call


def build_pair(block: Block, typ: Type, first: Value, second: Value) -> Value:
    pair = build_poison(function_of(block), typ)
    for index, value in enumerate((first, second)):
        pair = build_value(
            block,
            ops.I_InsertValue,
            typ,
            (pair, value),
            IndicesProperties(indices=(index,)),
        )
    return pair


def _scalar_pair(block: Block, stem: str, argument: Value) -> tuple[Value, Value]:
    """Both results of the intrinsic `stem` for a scalar."""
    typ = g.value_type(argument)
    if typ in HALF_TYPES:
        first, second = _scalar_pair(
            block, stem, _cast(block, ops.I_FPExt, typ_float, argument)
        )
        first = _cast(block, ops.I_FPTrunc, typ, first)
        if not _PAIRS[stem][1]:
            second = _cast(block, ops.I_FPTrunc, typ, second)
        return first, second
    if typ is typ_fp128:
        first, second, _ = call_float_pair(block, stem, argument)
        return first, second
    integer = _PAIRS[stem][1]
    pair_type = StructType((typ, _I32 if integer else typ))
    name = f"llvm.{stem}.{_intrinsic_name(typ)}{'.i32' if integer else ''}"
    pair = build_math_call(block, name, pair_type, (argument,))
    first, second = (
        build_value(
            block,
            ops.I_ExtractValue,
            member,
            (pair,),
            IndicesProperties(indices=(index,)),
        )
        for index, member in enumerate(pair_type.contained_types)
    )
    return first, second


def _expand_pair(_ctx: RewriteContext, call: Operation) -> bool:
    properties = g.call_properties(call)
    stem = callee_name(call).split(".")[1]
    (argument,) = g.call_arguments(call)
    typ = g.value_type(argument)
    element = _element(typ)
    if properties.bundles or (
        not isinstance(typ, VectorType)
        and element not in HALF_TYPES
        and element is not typ_fp128
    ):
        return False
    pair_type = properties.function_type.return_type
    exponent: Type = _I32
    if isinstance(typ, VectorType):
        exponent = VectorType(_I32, typ.num_elements)
    if pair_type != StructType((typ, exponent if _PAIRS[stem][1] else typ)):
        raise ValueError(f"Invalid signature for {callee_name(call)}")
    assert isinstance(pair_type, StructType)
    block = call.block
    if isinstance(typ, VectorType):
        function = function_of(block)
        results = [build_poison(function, t) for t in pair_type.contained_types]
        for number in range(typ.num_elements):
            index = build_iconst(function, IntegerType(64), number)
            lane = build_value(
                block,
                ops.I_ExtractElement,
                element,
                (argument, index),
                MIOperationProperties(),
            )
            results = [
                build_value(
                    block,
                    ops.I_InsertElement,
                    g.value_type(result),
                    (result, value, index),
                    MIOperationProperties(),
                )
                for result, value in zip(
                    results, _scalar_pair(block, stem, lane), strict=True
                )
            ]
        first, second = results
    else:
        first, second = _scalar_pair(block, stem, argument)
    replace_pure(call, build_pair(block, pair_type, first, second))
    return True


def _expand_canonicalize(_ctx: RewriteContext, call: Operation) -> bool:
    (argument,) = g.call_arguments(call)
    typ = g.value_type(argument)
    block = call.block
    value = argument
    half = _element(typ) in HALF_TYPES
    wide = typ
    if half:
        wide = (
            VectorType(typ_float, typ.num_elements)
            if isinstance(typ, VectorType)
            else typ_float
        )
        value = _cast(block, ops.I_FPExt, wide, value)
    one = _float_one(block, wide)
    if wide is typ_fp128:
        result = build_math_call(block, "__multf3", typ_fp128, (value, one))
    else:
        one = _fence(block, one)
        result = build_value(block, ops.I_FMul, wide, (value, one), BinOpProperties())
    if half:
        result = _cast(block, ops.I_FPTrunc, typ, result)
    replace_pure(call, result)
    return True


def _drop_fence(_ctx: RewriteContext, call: Operation) -> bool:
    (argument,) = g.call_arguments(call)
    element = _element(g.value_type(argument))
    if element not in HALF_TYPES and element is not typ_fp128:
        return False
    replace_pure(call, argument)
    return True


def _expand_wide_minmax(_ctx: RewriteContext, call: Operation) -> bool:
    stem = callee_name(call).split(".")[1]
    typ = g.value_type(call.results[0])
    if typ not in (typ_x86_fp80, typ_fp128) or stem in ("maxnum", "minnum"):
        return False
    first, second = g.call_arguments(call)
    replace_pure(
        call,
        float_minmax(
            call.block, stem, typ, first, second, g.call_properties(call).flags
        ),
    )
    return True


def _expand_class_test(_ctx: RewriteContext, call: Operation) -> bool:
    source, mask_value = g.call_arguments(call)
    typ = g.value_type(source)
    element = _element(typ)
    if element not in HALF_TYPES and typ is not typ_fp128:
        return False
    mask = g.int_constant(mask_value)
    if mask is None:
        raise ValueError(f"Invalid {callee_name(call)}")
    block = call.block
    if not isinstance(typ, VectorType):
        replace_pure(call, float_class_test(block, typ, source, mask))
        return True
    function = function_of(block)
    result_type = g.value_type(call.results[0])
    result = build_poison(function, result_type)
    for number in range(typ.num_elements):
        index = build_iconst(function, IntegerType(64), number)
        lane = build_value(
            block,
            ops.I_ExtractElement,
            element,
            (source, index),
            MIOperationProperties(),
        )
        result = build_value(
            block,
            ops.I_InsertElement,
            result_type,
            (result, float_class_test(block, element, lane, mask), index),
            MIOperationProperties(),
        )
    replace_pure(call, result)
    return True


def _expand_quad_saturation(_ctx: RewriteContext, call: Operation) -> bool:
    (source,) = g.call_arguments(call)
    if g.value_type(source) is not typ_fp128:
        return False
    replacement = expand_saturating_conversion(call)
    if replacement is None:
        return False
    replace_pure(call, replacement)
    return True


def _expand_half_reduction(_ctx: RewriteContext, call: Operation) -> bool:
    if g.value_type(call.results[0]) not in HALF_TYPES:
        return False
    replace_pure(call, expand_float_reduction(call))
    return True


def math_intrinsic_rules(*, for_size: bool) -> tuple[RewriteRule[RewriteContext], ...]:
    """The rules of this module; `for_size` where the function is optimized
    for size."""
    return (
        RewriteRule(partial(_expand_powi, for_size), callee_prefixes=("llvm.powi.",)),
        RewriteRule(
            _expand_pair, callee_prefixes=tuple(f"llvm.{stem}." for stem in _PAIRS)
        ),
        RewriteRule(_expand_canonicalize, callee_prefixes=("llvm.canonicalize.",)),
        RewriteRule(_drop_fence, callee_prefixes=("llvm.arithmetic.fence.",)),
        RewriteRule(
            _expand_wide_minmax,
            callee_prefixes=tuple(
                f"llvm.{stem}." for stem in FLOAT_MINMAX_OPERATIONS.values()
            ),
        ),
        RewriteRule(_expand_class_test, callee_prefixes=("llvm.is.fpclass.",)),
        RewriteRule(
            _expand_quad_saturation,
            callee_prefixes=("llvm.fptosi.sat.", "llvm.fptoui.sat."),
        ),
        RewriteRule(
            _expand_half_reduction,
            callee_prefixes=tuple(
                f"llvm.vector.reduce.{kind}." for kind in FLOAT_REDUCTIONS
            ),
        ),
    )
