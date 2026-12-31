"""Lower integers wider than 64 bits to i64 limbs before scalar legalization.

As LLVM's LegalizeTypes: a width is promoted to the next power of two (at
least 128) and expanded into that many i64 limbs, low first; the bits above
the width are zero in every limb. Up to MAX_WIDE_BITS, wider is rejected.

Join/extract operations retain logical values at CFG and ABI boundaries; a target
must select those boundaries as limbs, low first; intrinsics of more than two
limbs are rejected. Memory is little-endian, accesses exactly the
store size, with the original access attributes; the pieces of a volatile
load or of any store pass state serially, those of other loads, with
`parallel_loads`, read in parallel.
Atomic accesses are not split. Poison-producing arithmetic flags may be
dropped, but all generated shifts have counts below the word width,
including the zero-count case. Multiplication stops at 128 bits.

A WideIntegerPolicy says what a target selects beyond the limb operations
every target has: with `carry_operations`, addition and subtraction chain
g.add_carry and g.sub_borrow, which it must select; without, they compute
each carry with unsigned comparisons.

Loads left unread once the limbs nothing reads are gone are removed at the
end, as unread-load removal does after vector legalization.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from dataclasses import dataclass
from itertools import pairwise
from math import gcd

from ir.ir import INVALID_BLOCK, Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, remove_block_argument, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.aggregates import program_argument
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.expand import count_in_width
from isel.generic_analysis.demanded_bits import demanded_low_bits
from isel.generic_build import (
    build_constant,
    build_iconst,
    build_poison,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ext_ops import (
    I_AddCarry,
    I_ExtractInteger,
    I_JoinIntegers,
    I_PtrAdd,
    I_SMulHigh,
    I_SubBorrow,
    I_UMulHigh,
    I_WideCompare,
)
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    IndicesProperties,
    LLVMValueType,
    LoadProperties,
    MemoryAccessProperties,
    SelectProperties,
    StoreProperties,
)
from isel.phases import GenericPhase
from isel.rewrite_utils import declare_function, replace_pure
from isel.unread_loads import remove_unread_loads
from llvm_ir.constants import (
    Constant,
    ConstantExpr,
    ConstantExprOpcode,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.instructions import Predicate
from llvm_ir.types import FunctionType, IntegerType, Type, VectorType
from mir.arbitrary import ARBITRARY
from mir.definition_order import sort_into_definition_order
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import input_state, join_states, type_state

_BIT = LLVMValueType(IntegerType(1))
_LIMB = LLVMValueType(IntegerType(64))


# The widest integer lowered. Bitwise operations, memory and comparisons
# grow linearly with the limbs, shifts with limbs times their logarithm;
# beyond this an expansion would be a block of thousands of operations.
MAX_WIDE_BITS = 4096


@dataclass(slots=True, frozen=True)
class WideIntegerPolicy:
    """Target choices for lower_wide_integers(). `carry_operations`: the
    target selects g.add_carry and g.sub_borrow on i64 limbs, as x86 does
    with `adc` and `sbb`, and g.wide_compare, an ordered comparison as a
    chain of them that ends in a condition. `signed_high`: it selects
    g.smul_high, which takes the high limb of a product of two sign
    extended limbs, as AArch64 does with SMULH. `limb_arguments`: a wide
    block argument the program may split becomes one argument for each
    limb, for a target whose selection takes no wide value across an edge
    (x86 selects one as its parts)."""

    carry_operations: bool = False
    signed_high: bool = False
    limb_arguments: bool = False


# Comparison carries, which every target selects.
DEFAULT_WIDE_INTEGERS = WideIntegerPolicy()


def _wide(value: Value) -> bool:
    return (
        value.type is not type_state
        and isinstance(typ := g.value_type(value), IntegerType)
        and typ.bits > 64
    )


def _limbs(typ: IntegerType) -> int:
    """How many i64 limbs an integer wider than 64 bits takes: as LLVM's
    LegalizeTypes, the next power of two, promoted, then halved until the
    halves are legal. The bits above the width are zero in every limb."""
    return max(128, 1 << (typ.bits - 1).bit_length()) // 64


def _used_limbs(typ: IntegerType) -> int:
    """The limbs up to the one with the top bit; those above hold zero."""
    return (typ.bits - 1) // 64 + 1


def _constant(block: Block, value: int) -> Value:
    value &= (1 << 64) - 1
    if value >= 1 << 63:
        value -= 1 << 64
    return build_iconst(function_of(block), _LIMB, value)


def _parts(block: Block, value: Value) -> list[Value]:
    """The limbs of a wide value, low first, with the bits above its width
    zero: those of a join, or extracted from a boundary value, whose upper
    bits are unspecified."""
    if value.owner.name is I_JoinIntegers:
        assert isinstance(value.owner, Operation)
        return list(g.data_inputs(value.owner))
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType) and typ.bits > 64
    words = [
        build_value(
            block,
            I_ExtractInteger,
            _LIMB,
            (value,),
            IndicesProperties(indices=(index,)),
        )
        for index in range(_limbs(typ))
    ]
    return _mask_top(block, words, typ)


def _mask_top(block: Block, words: list[Value], typ: IntegerType) -> list[Value]:
    """Clear the bits above `typ`'s width: in the limb holding its top bit,
    and every limb above, which the promotion to a power of two added."""
    top, used = divmod(typ.bits, 64)
    words = list(words)
    if used:
        words[top] = build_value(
            block,
            ops.I_And,
            _LIMB,
            (words[top], _constant(block, (1 << used) - 1)),
            BinOpProperties(),
        )
        top += 1
    for index in range(top, len(words)):
        words[index] = _constant(block, 0)
    return words


def _signed_top(block: Block, words: list[Value], value: Value) -> list[Value]:
    """The limbs of `value` sign-extended over the bits above its width."""
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType) and typ.bits > 64
    top, used = divmod(typ.bits - 1, 64)
    words = list(words)
    if used != 63:
        count = _constant(block, 63 - used)
        shifted = build_value(
            block, ops.I_Shl, _LIMB, (words[top], count), BinOpProperties()
        )
        words[top] = build_value(
            block, ops.I_AShr, _LIMB, (shifted, count), BinOpProperties()
        )
    if top + 1 < len(words):
        sign = build_value(
            block,
            ops.I_AShr,
            _LIMB,
            (words[top], _constant(block, 63)),
            BinOpProperties(),
        )
        words[top + 1 :] = [sign] * (len(words) - top - 1)
    return words


def _join(anchor: Operation, words: list[Value]) -> Value:
    typ = g.value_type(anchor.results[0])
    assert isinstance(typ, IntegerType) and typ.bits > 64
    assert len(words) == _limbs(typ)
    return build_value(
        anchor.block,
        I_JoinIntegers,
        typ,
        (*_mask_top(anchor.block, words, typ),),
        MIOperationProperties(),
    )


def wide_bitcast_integer(source: Type, result: Type) -> IntegerType | None:
    """The integer of a bitcast that needs a bridge through i64 lanes."""
    if isinstance(source, VectorType):
        source, result = result, source
    if isinstance(source, IntegerType) and isinstance(result, VectorType):
        bits = source.bits
        if 128 <= bits <= MAX_WIDE_BITS and not bits & (bits - 1):
            return source
    return None


def lower_wide_integer_bitcasts(function: MIFunction) -> bool:
    """Bridge power-of-two wide integers and vectors through i64 lanes.

    Keeping the vector-to-vector bitcast lets that legalizer regroup unusual
    lanes and masks. Packed vectors can keep their representation while the
    scalar words pass through the ordinary integer legalization later.
    """
    layout = function.data_layout
    changed = False
    pending = [operation for block in function for operation in block]
    while pending:
        operation = pending.pop()
        block = operation.block
        constant = (
            g.payload(operation.results[0])
            if operation.name is ops.I_Constant
            else None
        )
        if (
            isinstance(constant, ConstantExpr)
            and constant.opcode is ConstantExprOpcode.BITCAST
        ):
            operand = constant.operands[0]
            assert isinstance(operand, Constant)
            source_type = operand.type
        elif operation.name is ops.I_BitCast:
            source_type = g.value_type(operation.operands[0].value)
        else:
            continue
        typ = g.value_type(operation.results[0])
        integer_type = wide_bitcast_integer(source_type, typ)
        if integer_type is None:
            continue
        to_vector = isinstance(typ, VectorType)
        bits = integer_type.bits
        limbs = bits // 64
        word_vector = LLVMValueType(VectorType(_LIMB.llvm_type, limbs))
        if not layout.little_endian:
            raise ValueError("Wide integer/vector bitcasts require little endian")
        if isinstance(constant, ConstantExpr):
            source = build_constant(function_of(block), operand)
            assert isinstance(source.owner, Operation)
            pending.append(source.owner)
        else:
            source = operation.operands[0].value
        if to_vector:
            result = build_poison(function_of(block), word_vector)
            for index, part in enumerate(_parts(block, source)):
                result = build_value(
                    operation.block,
                    ops.I_InsertElement,
                    word_vector,
                    (result, part, _constant(operation.block, index)),
                    MIOperationProperties(),
                )
            if typ != word_vector.llvm_type:
                result = build_value(
                    operation.block, ops.I_BitCast, typ, (result,), CastProperties()
                )
        else:
            if source_type != word_vector.llvm_type:
                source = build_value(
                    operation.block,
                    ops.I_BitCast,
                    word_vector,
                    (source,),
                    CastProperties(),
                )
            parts = [
                build_value(
                    operation.block,
                    ops.I_ExtractElement,
                    _LIMB,
                    (source, _constant(operation.block, index)),
                    MIOperationProperties(),
                )
                for index in range(limbs)
            ]
            result = _join(operation, parts)
        replace_pure(operation, result)
        changed = True
    return changed


def _limb(block: Block, name: MIOperationName, lhs: Value, rhs: Value) -> Value:
    return build_value(block, name, _LIMB, (lhs, rhs), BinOpProperties())


def _cmp(block: Block, pred: Predicate, lhs: Value, rhs: Value) -> Value:
    return build_value(
        block, ops.I_ICmp, _BIT, (lhs, rhs), CompareProperties(pred=pred)
    )


def _select(
    block: Block,
    cond: Value,
    yes: Value,
    no: Value,
    hints: ops.SelectProperties | None = None,
) -> Value:
    """A word select; `hints` are those of the wide select it is a part of,
    which describe the same condition."""
    if hints is None:
        return build_value(
            block, ops.I_Select, _LIMB, (cond, yes, no), SelectProperties()
        )
    return build_value(
        block,
        ops.I_Select,
        _LIMB,
        (cond, yes, no),
        SelectProperties(
            probabilities=hints.probabilities,
            unpredictable=hints.unpredictable,
            profiled=hints.profiled,
        ),
    )


_I128_BIT_INTRINSICS = {
    "llvm.ctlz.i128": "llvm.ctlz.i64",
    "llvm.cttz.i128": "llvm.cttz.i64",
    "llvm.bswap.i128": "llvm.bswap.i64",
    "llvm.bitreverse.i128": "llvm.bitreverse.i64",
}


def _limb_intrinsic(block: Block, name: str, inputs: tuple[Value, ...]) -> Value:
    signature = FunctionType(_LIMB.llvm_type, tuple(map(g.value_type, inputs)), False)
    declare_function(function_of(block), name, signature)
    return build_value(
        block,
        ops.I_BuiltinCall,
        _LIMB,
        inputs,
        BuiltinCallProperties(
            function_type=signature,
            callee_name=name,
            num_arguments=len(inputs),
            attributes=UNORDERED_ATTRIBUTES,
        ),
    )


def expand_i128_bit_intrinsic(operation: Operation) -> Value | None:
    """Expose the two scalar limbs while the target can still lower i64 calls."""
    props = operation.props(BuiltinCallProperties)
    name = _I128_BIT_INTRINSICS.get(props.callee_name)
    if name is None:
        return None
    block = operation.block
    wide = IntegerType(128)
    args = g.call_arguments(operation)
    scans = name in ("llvm.ctlz.i64", "llvm.cttz.i64")
    if (
        props.function_type.return_type != wide
        or props.function_type.variable_arguments
        or len(args) != (2 if scans else 1)
        or g.value_type(args[0]) != wide
    ):
        raise ValueError(f"Invalid signature for {props.callee_name}")
    if scans and (
        g.value_type(args[1]) != _BIT.llvm_type or g.int_constant(args[1]) is None
    ):
        raise ValueError(
            f"Invalid {props.callee_name}: expected a constant i1 zero flag"
        )

    # Splitting an undef must choose one input for both limbs and the scan's
    # zero test. The wide freeze legalizes into independent freezes of its limbs.
    value = build_value(block, ops.I_Freeze, wide, (args[0],), MIOperationProperties())
    lo, hi = _parts(block, value)
    if name in ("llvm.bswap.i64", "llvm.bitreverse.i64"):
        return _join(operation, [_limb_intrinsic(block, name, (v,)) for v in (hi, lo)])
    first, second = (hi, lo) if name == "llvm.ctlz.i64" else (lo, hi)
    nonzero = _cmp(block, Predicate.NE, first, _constant(block, 0))
    # The first count is only selected for a nonzero word. The second
    # can see zero on that path's complement, exactly when all i128 bits
    # are zero; retain the input's zero-is-poison policy there.
    true = build_iconst(function_of(block), _BIT, 1)
    near = _limb_intrinsic(block, name, (first, true))
    far = _limb_intrinsic(block, name, (second, args[1]))
    far = build_value(
        block, ops.I_Add, _LIMB, (far, _constant(block, 64)), BinOpProperties()
    )
    count = _select(block, nonzero, near, far)
    return _join(operation, [count, _constant(block, 0)])


def expand_wide_population_count(operation: Operation) -> Value | None:
    """The sum of the limbs' population counts, of any wide integer."""
    props = operation.props(BuiltinCallProperties)
    typ = props.function_type.return_type
    if not isinstance(typ, IntegerType) or not 64 < typ.bits <= MAX_WIDE_BITS:
        return None
    (value,) = g.call_arguments(operation)
    block = operation.block
    words = _parts(block, value)
    count: Value | None = None
    for word in words[: _used_limbs(typ)]:
        part = _limb_intrinsic(block, "llvm.ctpop.i64", (word,))
        count = (
            part
            if count is None
            else build_value(block, ops.I_Add, _LIMB, (count, part), BinOpProperties())
        )
    assert count is not None
    return _join(operation, [count] + [_constant(block, 0)] * (len(words) - 1))


def expand_wide_saturating(operation: Operation) -> Value | None:
    """`{u,s}{add,sub}.sat` of any wide integer, for a target with carry
    operations: the limbs' carry chain, and the bound selected for each limb
    where it overflowed.

    An unsigned difference overflows where it borrows, an unsigned sum where
    it carries out of its last limb or sets a bit above the width there. A
    signed sum overflows where the result's sign is neither operand's, a
    signed difference where the first operand's sign is neither the second's
    nor the result's. The result's sign is then the wrong one, so the bound is
    that sign in every bit, the top bit flipped."""
    props = operation.props(BuiltinCallProperties)
    typ = props.function_type.return_type
    if not isinstance(typ, IntegerType) or not 64 < typ.bits <= MAX_WIDE_BITS:
        return None
    kind = props.callee_name.split(".")[1]
    add = kind.endswith("add")
    block = operation.block
    # Both operands are read by the sum and by the test for overflow.
    left, right = (
        _parts(
            block,
            build_value(block, ops.I_Freeze, typ, (value,), MIOperationProperties()),
        )[: _used_limbs(typ)]
        for value in g.call_arguments(operation)
    )
    words, carry = _carry_chain(operation, left, right, add)
    top = words[-1]
    used = (typ.bits - 1) % 64 + 1
    if kind.startswith("u"):
        if add and used < 64:
            overflow = _cmp(
                block, Predicate.UGT, top, _constant(block, (1 << used) - 1)
            )
        else:
            overflow = carry or build_iconst(function_of(block), _BIT, 0)
        bounds = [_constant(block, -1 if add else 0)] * len(words)
    else:
        # The bits of the width's sign, moved to the limb's.
        unused = _constant(block, 64 - used)
        wrong = _limb(
            block,
            ops.I_And,
            _limb(block, ops.I_Xor, left[-1], top),
            _limb(block, ops.I_Xor, right[-1], top if add else left[-1]),
        )
        sign = top
        if used < 64:
            wrong, sign = (
                _limb(block, ops.I_Shl, wrong, unused),
                _limb(block, ops.I_Shl, top, unused),
            )
        overflow = _cmp(block, Predicate.SLT, wrong, _constant(block, 0))
        smeared = _limb(block, ops.I_AShr, sign, _constant(block, 63))
        bounds = [smeared] * (len(words) - 1) + [
            _limb(block, ops.I_Xor, smeared, _constant(block, 1 << (used - 1)))
        ]
    selected = [
        _select(block, overflow, bound, word)
        for bound, word in zip(bounds, words, strict=True)
    ]
    return _join(
        operation, selected + [_constant(block, 0)] * (_limbs(typ) - len(selected))
    )


def expand_wide_funnel_shift(operation: Operation) -> Value | None:
    """`fshl`/`fshr` of any wide integer by a variable count, as LLVM's
    LegalizeTypes expands them.

    The two inputs side by side are twice as many limbs as the result. The
    bits of the count from 64 up choose the run of limbs the result comes
    from, its highest first, each halving what is left to choose from: one
    limb more than the result has remains, and every pair of neighbors takes
    an i64 funnel shift by the count's low six bits.

    A width between powers of two is promoted: `fshl iN x, y, n` is the
    promoted `fshl iM x, y << (M - N), n`, and `fshr` shifts by `M - N` more,
    for a count modulo N."""
    props = operation.props(BuiltinCallProperties)
    typ = props.function_type.return_type
    if not isinstance(typ, IntegerType) or not 64 < typ.bits <= MAX_WIDE_BITS:
        return None
    first, second, count = g.call_arguments(operation)
    if g.int_constant(count) is not None:
        return None
    block = operation.block
    name = props.callee_name.split(".")[1]
    left = name == "fshl"
    # All three are read more than once.
    first, second, count = (
        build_value(block, ops.I_Freeze, typ, (value,), MIOperationProperties())
        for value in (first, second, count)
    )
    count = count_in_width(block, count, typ.bits)
    limbs = _limbs(typ)
    promoted = IntegerType(64 * limbs)
    if (added := promoted.bits - typ.bits) > 0:
        function = function_of(block)
        second = build_value(block, ops.I_ZExt, promoted, (second,), CastProperties())
        second = build_value(
            block,
            ops.I_Shl,
            promoted,
            (second, build_iconst(function, promoted, added)),
            BinOpProperties(),
        )
        if not left:
            count = _limb(block, ops.I_Add, count, _constant(block, added))
    # The limbs of the result at a count of zero first: for fshl from the
    # top down, for fshr from the bottom up.
    words = _parts(block, second) + _parts(block, first)
    if left:
        words.reverse()
    step = limbs // 2
    while step:
        bit = _limb(block, ops.I_And, count, _constant(block, 64 * step))
        further = _cmp(block, Predicate.NE, bit, _constant(block, 0))
        words = [
            _select(block, further, words[index + step], words[index])
            for index in range(limbs + step)
        ]
        step //= 2
    if left:
        words.reverse()
    return _join(
        operation,
        [
            _limb_intrinsic(block, f"llvm.{name}.i64", (high, low, count))
            for low, high in pairwise(words)
        ],
    )


def _bitwise(operation: Operation, lhs: Value, rhs: Value) -> Value:
    block = operation.block
    name = operation.name
    assert isinstance(name, MIOperationName)
    return _join(
        operation,
        [
            build_value(block, name, _LIMB, (left, right), BinOpProperties())
            for left, right in zip(_parts(block, lhs), _parts(block, rhs), strict=True)
        ],
    )


def _add_sub(
    operation: Operation, lhs: Value, rhs: Value, policy: WideIntegerPolicy
) -> Value:
    """A carry chain over the limbs up to the one with the top bit: each
    carry or borrow comes from an unsigned comparison, the incoming one is
    added to the next limb; or, as the policy allows, the target's carry
    operations."""
    block = operation.block
    name = operation.name
    assert isinstance(name, MIOperationName)
    add = name is ops.I_Add
    typ = g.value_type(operation.results[0])
    assert isinstance(typ, IntegerType)
    # The limbs above the one with the top bit keep nothing (_join()).
    count = _used_limbs(typ)
    left, right = _parts(block, lhs), _parts(block, rhs)
    words = _add_sub_words(operation, left[:count], right[:count], add, policy)
    return _join(operation, words + left[count:])


def _add_sub_words(
    operation: Operation,
    left: list[Value],
    right: list[Value],
    add: bool,
    policy: WideIntegerPolicy,
) -> list[Value]:
    if not left:
        return []
    if policy.carry_operations:
        words, _ = _carry_chain(operation, left, right, add)
        return words
    block = operation.block
    name = ops.I_Add if add else ops.I_Sub
    sums = [
        build_value(block, name, _LIMB, (a, b), BinOpProperties())
        for a, b in zip(left, right, strict=True)
    ]
    words = [sums[0]]
    carry: Value | None = None
    for index in range(1, len(sums)):
        a, b, before = left[index - 1], right[index - 1], sums[index - 1]
        # Out of the previous limb: of its own two operands, then of
        # adding (subtracting) the carry it received.
        out = _cmp(block, Predicate.ULT, before if add else a, a if add else b)
        if carry is not None:
            through = (
                _cmp(block, Predicate.ULT, words[-1], before)
                if add
                else _cmp(block, Predicate.ULT, before, carry)
            )
            out = build_value(block, ops.I_Or, _BIT, (out, through), BinOpProperties())
        carry = build_value(block, ops.I_ZExt, _LIMB, (out,), CastProperties())
        words.append(
            build_value(block, name, _LIMB, (sums[index], carry), BinOpProperties())
        )
    return words


def _carry_chain(
    operation: Operation, left: list[Value], right: list[Value], add: bool
) -> tuple[list[Value], Value | None]:
    """The limbs of `left` plus or minus `right` as a chain of g.add_carry
    or g.sub_borrow. While no carry can come in, a zero limb leaves the
    other operand as it is: adding it, or taking it away, carries nothing."""
    name = I_AddCarry if add else I_SubBorrow
    carry: Value | None = None
    words = []
    for a, b in zip(left, right, strict=True):
        if carry is None and g.int_constant(b) == 0:
            words.append(a)
            continue
        if carry is None and add and g.int_constant(a) == 0:
            words.append(b)
            continue
        if carry is None:
            carry = build_iconst(function_of(operation), _BIT, 0)
        word, carry = build_values(
            operation.block,
            name,
            (_LIMB, _BIT),
            (a, b, carry),
            MIOperationProperties(),
        )
        words.append(word)
    return words, carry


def _i128_unsigned_product(
    block: Block, first: Value, second: Value
) -> tuple[Value, Value]:
    """A two-limb product overflows if any partial product or carry reaches limb two."""
    alo, ahi = _parts(block, first)
    blo, bhi = _parts(block, second)
    low = build_value(block, ops.I_Mul, _LIMB, (alo, blo), BinOpProperties())
    high = build_value(block, I_UMulHigh, _LIMB, (alo, blo), MIOperationProperties())
    zero = _constant(block, 0)
    zero_bit = build_iconst(function_of(block), _BIT, 0)
    both_high = build_value(
        block,
        ops.I_And,
        _BIT,
        (_cmp(block, Predicate.NE, ahi, zero), _cmp(block, Predicate.NE, bhi, zero)),
        BinOpProperties(),
    )
    overflow = both_high
    for left, right in ((ahi, blo), (alo, bhi)):
        cross_low = build_value(
            block, ops.I_Mul, _LIMB, (left, right), BinOpProperties()
        )
        cross_high = build_value(
            block, I_UMulHigh, _LIMB, (left, right), MIOperationProperties()
        )
        high, carry = build_values(
            block,
            I_AddCarry,
            (_LIMB, _BIT),
            (high, cross_low, zero_bit),
            MIOperationProperties(),
        )
        for flag in (carry, _cmp(block, Predicate.NE, cross_high, zero)):
            overflow = build_value(
                block, ops.I_Or, _BIT, (overflow, flag), BinOpProperties()
            )
    product = build_value(
        block,
        I_JoinIntegers,
        IntegerType(128),
        (low, high),
        MIOperationProperties(),
    )
    return product, overflow


def i128_overflow_parts(
    operation: Operation, kind: str, first: Value, second: Value
) -> tuple[Value, Value]:
    """Compute an i128 result and overflow bit using carry operations."""
    block = operation.block
    if kind == "umul":
        return _i128_unsigned_product(block, first, second)
    if kind == "smul":
        return _i128_signed_product(block, first, second)

    left, right = _parts(block, first), _parts(block, second)
    add = kind.endswith("add")
    words, carry = _carry_chain(operation, left, right, add)
    result = build_value(
        block, I_JoinIntegers, IntegerType(128), words, MIOperationProperties()
    )
    if kind.startswith("u"):
        return result, carry or build_iconst(function_of(block), _BIT, 0)

    # Signed addition overflows if the inputs agree in sign and the result
    # disagrees. Signed subtraction requires the inputs to differ in sign.
    a, b, top = left[1], right[1], words[1]
    different_inputs = build_value(block, ops.I_Xor, _LIMB, (a, b), BinOpProperties())
    different_result = build_value(block, ops.I_Xor, _LIMB, (a, top), BinOpProperties())
    zero = _constant(block, 0)
    input_condition = _cmp(
        block, Predicate.SGE if add else Predicate.SLT, different_inputs, zero
    )
    result_condition = _cmp(block, Predicate.SLT, different_result, zero)
    overflow = build_value(
        block, ops.I_And, _BIT, (input_condition, result_condition), BinOpProperties()
    )
    return result, overflow


def _i128_signed_product(
    block: Block, first: Value, second: Value
) -> tuple[Value, Value]:
    """Multiply the unsigned magnitudes and check the result's signed limit."""
    typ = IntegerType(128)
    function = function_of(block)
    zero = build_iconst(function, typ, 0)
    signs = [_cmp(block, Predicate.SLT, value, zero) for value in (first, second)]
    magnitudes = []
    for value, sign in zip((first, second), signs, strict=True):
        negated = build_value(block, ops.I_Sub, typ, (zero, value), BinOpProperties())
        magnitudes.append(
            build_value(
                block, ops.I_Select, typ, (sign, negated, value), SelectProperties()
            )
        )
    negative = build_value(block, ops.I_Xor, _BIT, signs, BinOpProperties())
    magnitude, excess = _i128_unsigned_product(block, *magnitudes)
    limit = build_value(
        block,
        ops.I_Select,
        typ,
        (
            negative,
            build_iconst(function, typ, -(1 << 127)),
            build_iconst(function, typ, (1 << 127) - 1),
        ),
        SelectProperties(),
    )
    overflow = build_value(
        block,
        ops.I_Or,
        _BIT,
        (excess, _cmp(block, Predicate.UGT, magnitude, limit)),
        BinOpProperties(),
    )
    negated = build_value(block, ops.I_Sub, typ, (zero, magnitude), BinOpProperties())
    result = build_value(
        block, ops.I_Select, typ, (negative, negated, magnitude), SelectProperties()
    )
    return result, overflow


def _sign_copy(high: Value, low: Value) -> bool:
    """Whether the limb `high` copies the sign of `low`, as a sign extension
    makes it."""
    if not g.matches(high, ops.I_AShr):
        return False
    source, amount = g.data_inputs(g.operation(high))
    return source is low and g.int_constant(amount) == 63


def _multiply(
    operation: Operation, lhs: Value, rhs: Value, policy: WideIntegerPolicy
) -> Value:
    block = operation.block
    typ = g.value_type(operation.results[0])
    assert isinstance(typ, IntegerType)
    if _limbs(typ) > 2:
        return _multiply_words(
            operation, _parts(block, lhs), _parts(block, rhs), policy
        )
    lo, hi = _parts(block, lhs)
    rlo, rhi = _parts(block, rhs)
    low = build_value(block, ops.I_Mul, _LIMB, (lo, rlo), BinOpProperties())
    if policy.signed_high and _sign_copy(hi, lo) and _sign_copy(rhi, rlo):
        high = build_value(block, I_SMulHigh, _LIMB, (lo, rlo), MIOperationProperties())
        return _join(operation, [low, high])
    # Only the low 128 bits matter: the high*high product falls outside.
    high = build_value(block, I_UMulHigh, _LIMB, (lo, rlo), MIOperationProperties())
    cross1 = build_value(block, ops.I_Mul, _LIMB, (lo, rhi), BinOpProperties())
    cross2 = build_value(block, ops.I_Mul, _LIMB, (hi, rlo), BinOpProperties())
    high = build_value(block, ops.I_Add, _LIMB, (high, cross1), BinOpProperties())
    high = build_value(block, ops.I_Add, _LIMB, (high, cross2), BinOpProperties())
    return _join(operation, [low, high])


def _multiply_words(
    operation: Operation,
    left: list[Value],
    right: list[Value],
    policy: WideIntegerPolicy,
) -> Value:
    """Accumulate truncated schoolbook rows. A high partial product belongs
    one limb above its low half. Neither contributes beyond the result."""
    block = operation.block
    words = [_constant(block, 0)] * len(left)
    for index, limb in enumerate(left):
        row = right[: len(left) - index]
        low = [
            build_value(block, ops.I_Mul, _LIMB, (limb, other), BinOpProperties())
            for other in row
        ]
        words[index:] = _add_sub_words(operation, words[index:], low, True, policy)
        high = [
            build_value(
                block, I_UMulHigh, _LIMB, (limb, other), MIOperationProperties()
            )
            for other in row[:-1]
        ]
        words[index + 1 :] = _add_sub_words(
            operation, words[index + 1 :], high, True, policy
        )
    return _join(operation, words)


def _shift_limbs(
    operation: Operation, name: MIOperationName, words: list[Value], count: Value
) -> list[Value]:
    """Shift limbs by `count`, below their total width, by halves as LLVM's
    ExpandShiftWithUnknownAmountBit: whether the count reaches the low
    half picks between the halves shifted by the rest of it, each shift
    of a half expanded the same way down to single limbs."""
    block = operation.block
    if len(words) == 1:
        return [build_value(block, name, _LIMB, (words[0], count), BinOpProperties())]
    half = len(words) // 2
    bits = 64 * half
    zero = _constant(block, 0)
    small = _cmp(block, Predicate.ULT, count, _constant(block, bits))
    within = build_value(
        block,
        ops.I_And,
        _LIMB,
        (count, _constant(block, bits - 1)),
        BinOpProperties(),
    )
    inverse = build_value(block, ops.I_Sub, _LIMB, (zero, within), BinOpProperties())
    inverse = build_value(
        block,
        ops.I_And,
        _LIMB,
        (inverse, _constant(block, bits - 1)),
        BinOpProperties(),
    )
    nonzero = _cmp(block, Predicate.NE, within, zero)
    left = name is ops.I_Shl
    low, high = words[:half], words[half:]
    outgoing = low if left else high
    incoming = high if left else low
    shifted_out = _shift_limbs(operation, name, outgoing, within)
    shifted_in = _shift_limbs(
        operation, ops.I_Shl if left else ops.I_LShr, incoming, within
    )
    # A zero count shifts by the whole half the other way, which is
    # no shift: the select drops that.
    crossed = _shift_limbs(
        operation, ops.I_LShr if left else ops.I_Shl, outgoing, inverse
    )
    joined = [
        build_value(
            block,
            ops.I_Or,
            _LIMB,
            (word, _select(block, nonzero, cross, zero)),
            BinOpProperties(),
        )
        for word, cross in zip(shifted_in, crossed, strict=True)
    ]
    fill = (
        build_value(
            block,
            ops.I_AShr,
            _LIMB,
            (high[-1], _constant(block, 63)),
            BinOpProperties(),
        )
        if name is ops.I_AShr
        else zero
    )
    out = [_select(block, small, word, fill) for word in shifted_out]
    into = [
        _select(block, small, word, other)
        for word, other in zip(joined, shifted_out, strict=True)
    ]
    return out + into if left else into + out


def _wide_constant(value: Value) -> int | None:
    """The value of a wide constant, or of the limbs it became."""
    constant = g.int_constant(value)
    if constant is not None or value.owner.name is not I_JoinIntegers:
        return constant
    assert isinstance(value.owner, Operation)
    result = 0
    for index, limb in enumerate(g.data_inputs(value.owner)):
        word = g.int_constant(limb)
        if word is None:
            return None
        result |= (word & ((1 << 64) - 1)) << (64 * index)
    return result


def _shift_by_constant(
    operation: Operation,
    name: MIOperationName,
    words: list[Value],
    count: int,
    demanded: int,
) -> list[Value]:
    """Shift limbs by a constant below their total width, as LLVM's
    ExpandShiftByConstant: whole limbs move, and each takes the bits the
    rest of the count carries over from its neighbor. Of a right shift
    whose readers tell only the low `demanded` bits apart, a limb leaves
    out the carried bits that lie above them: the test of one bit of a
    packed mask, `trunc i1 (lshr i256 %mask, 191)`, is a shift of one limb
    and no pair for a double shift."""
    block = operation.block
    limbs, bits = divmod(count, 64)
    zero = _constant(block, 0)
    if name is ops.I_Shl:
        # Below the limbs, zeros come in.
        extended = [zero] * len(words) + words
        base = len(words) - limbs
        step = -1
    else:
        fill = (
            build_value(
                block,
                ops.I_AShr,
                _LIMB,
                (words[-1], _constant(block, 63)),
                BinOpProperties(),
            )
            if name is ops.I_AShr
            else zero
        )
        extended = words + [fill] * len(words)
        base = limbs
        step = 1
    result = []
    for index in range(len(words)):
        word = extended[base + index]
        if bits:
            neighbor = extended[base + index + step]
            if name is ops.I_Shl:
                word = build_value(
                    block,
                    ops.I_Shl,
                    _LIMB,
                    (word, _constant(block, bits)),
                    BinOpProperties(),
                )
                carried = build_value(
                    block,
                    ops.I_LShr,
                    _LIMB,
                    (neighbor, _constant(block, 64 - bits)),
                    BinOpProperties(),
                )
            else:
                word = build_value(
                    block,
                    ops.I_LShr,
                    _LIMB,
                    (word, _constant(block, bits)),
                    BinOpProperties(),
                )
                if demanded <= 64 * index + 64 - bits:
                    # The neighbor's bits come in above what is read.
                    result.append(word)
                    continue
                carried = build_value(
                    block,
                    ops.I_Shl,
                    _LIMB,
                    (neighbor, _constant(block, 64 - bits)),
                    BinOpProperties(),
                )
            word = build_value(
                block, ops.I_Or, _LIMB, (word, carried), BinOpProperties()
            )
        result.append(word)
    return result


def _shift(operation: Operation, value: Value, amount: Value) -> Value:
    block = operation.block
    name = operation.name
    assert isinstance(name, MIOperationName)
    words = _parts(block, value)
    if operation.name is ops.I_AShr:
        words = _signed_top(block, words, value)
    constant = _wide_constant(amount)
    if constant is not None:
        # A count beyond the width makes poison, so may do anything.
        count = constant % (64 * len(words))
        demanded = demanded_low_bits(operation.results[0])
        return _join(
            operation,
            _shift_by_constant(operation, name, words, count, demanded),
        )
    # Counts outside the type's width make poison, so may do anything.
    count = _parts(block, amount)[0]
    count = build_value(
        block,
        ops.I_And,
        _LIMB,
        (count, _constant(block, 64 * len(words) - 1)),
        BinOpProperties(),
    )
    return _join(operation, _shift_limbs(operation, name, words, count))


def _comparison_user(value: Value, name: MIOperationName) -> Operation | None:
    """The single local reader of a comparison or its extension."""
    if len(value.uses) == 1:
        use = value.uses[0]
        if (
            isinstance(use, OpOperand)
            and use.owner.name is name
            and use.owner.block is g.value_block(value)
        ):
            return use.owner
    return None


def _accumulate_comparison(
    operation: Operation, lhs: Value, rhs: Value, policy: WideIntegerPolicy
) -> bool:
    """Count a two-limb unsigned comparison without materializing its result."""
    if not policy.carry_operations or g.value_type(lhs) != IntegerType(128):
        return False
    pred = operation.props(CompareProperties).pred
    if pred not in (Predicate.ULT, Predicate.UGE, Predicate.UGT, Predicate.ULE):
        return False
    extension = _comparison_user(operation.results[0], ops.I_ZExt)
    if extension is None or g.value_type(extension.results[0]) != _LIMB.llvm_type:
        return False
    add = _comparison_user(extension.results[0], ops.I_Add)
    if add is None:
        return False
    first, second = g.data_inputs(add)
    count = second if first is extension.results[0] else first
    block = operation.block
    if pred in (Predicate.UGT, Predicate.ULE):
        lhs, rhs = rhs, lhs
    lo, hi = _parts(block, lhs)
    rlo, rhi = _parts(block, rhs)
    # The low comparison produces a borrow. Subtract the high limbs with
    # it and keep only the second borrow, which is the full unsigned <.
    low = _cmp(block, Predicate.ULT, lo, rlo)
    _, borrow = build_values(
        block, I_SubBorrow, (_LIMB, _BIT), (hi, rhi, low), MIOperationProperties()
    )
    invert = pred in (Predicate.UGE, Predicate.ULE)
    # For the complement, count - (-1) - borrow is count + (1 - borrow).
    result, _ = build_values(
        block,
        I_SubBorrow if invert else I_AddCarry,
        (_LIMB, _BIT),
        (count, _constant(block, -int(invert)), borrow),
        MIOperationProperties(),
    )
    replace_pure(add, result)
    invalidate_operation(extension)
    invalidate_operation(operation)
    return True


# The ordered predicates as the strict or non-strict comparison a borrow
# chain computes, and whether its operands trade places for it: `a > b` is
# `b < a`, `a <= b` is `b >= a`.
_BORROW_PREDICATES = {
    Predicate.ULT: (Predicate.ULT, False),
    Predicate.UGE: (Predicate.UGE, False),
    Predicate.UGT: (Predicate.ULT, True),
    Predicate.ULE: (Predicate.UGE, True),
    Predicate.SLT: (Predicate.SLT, False),
    Predicate.SGE: (Predicate.SGE, False),
    Predicate.SGT: (Predicate.SLT, True),
    Predicate.SLE: (Predicate.SGE, True),
}


def _compare(
    operation: Operation, lhs: Value, rhs: Value, policy: WideIntegerPolicy
) -> Value:
    block = operation.block
    typ = g.value_type(lhs)
    assert isinstance(typ, IntegerType)
    # The limbs above the one with the top bit are zero, or copies of the
    # sign once restored, and decide nothing.
    used = -(-typ.bits // 64)
    left, right = (
        _parts(block, lhs)[:used],
        _parts(block, rhs)[:used],
    )
    pred = operation.props(CompareProperties).pred
    if pred in (Predicate.EQ, Predicate.NE):
        # As LLVM: the differences of the limbs or-ed together, compared
        # with zero once (in a chain, where LLVM's halves make a tree:
        # selection folds loads into it alike).
        difference: Value | None = None
        for a, b in zip(left, right, strict=True):
            word = build_value(block, ops.I_Xor, _LIMB, (a, b), BinOpProperties())
            difference = (
                word
                if difference is None
                else build_value(
                    block, ops.I_Or, _LIMB, (difference, word), BinOpProperties()
                )
            )
        assert difference is not None
        return _cmp(block, pred, difference, _constant(block, 0))
    if pred in (Predicate.SLT, Predicate.SLE, Predicate.SGT, Predicate.SGE):
        left = _signed_top(block, left, lhs)
        right = _signed_top(block, right, rhs)
    if policy.carry_operations:
        # A comparison of the low limbs and a subtraction with borrow of each
        # above, as LLVM's SETCCCARRY: `cmp` and `sbb` on x86, where the limbs
        # can come straight from memory.
        borrow, swap = _BORROW_PREDICATES[pred]
        if swap:
            left, right = right, left
        return build_value(
            block,
            I_WideCompare,
            _BIT,
            (*left, *right),
            CompareProperties(pred=borrow),
        )
    strict = {
        Predicate.SLT: Predicate.SLT,
        Predicate.SLE: Predicate.SLT,
        Predicate.SGT: Predicate.SGT,
        Predicate.SGE: Predicate.SGT,
        Predicate.ULT: Predicate.ULT,
        Predicate.ULE: Predicate.ULT,
        Predicate.UGT: Predicate.UGT,
        Predicate.UGE: Predicate.UGT,
    }[pred]
    unsigned = {
        Predicate.SLT: Predicate.ULT,
        Predicate.SLE: Predicate.ULE,
        Predicate.SGT: Predicate.UGT,
        Predicate.SGE: Predicate.UGE,
    }.get(pred, pred)
    unsigned_strict = {
        Predicate.SLT: Predicate.ULT,
        Predicate.SGT: Predicate.UGT,
    }.get(strict, strict)
    # A higher limb decides unless it is equal; only the top one compares
    # signed, the lowest with the original predicate's equality.
    decisions = []
    for index in range(len(left) - 1, 0, -1):
        decided = _cmp(
            block,
            strict if index == len(left) - 1 else unsigned_strict,
            left[index],
            right[index],
        )
        equal = _cmp(block, Predicate.EQ, left[index], right[index])
        decisions.append((decided, equal))
    result = _cmp(block, unsigned, left[0], right[0])
    for decided, equal in reversed(decisions):
        tied = build_value(block, ops.I_And, _BIT, (equal, result), BinOpProperties())
        result = build_value(block, ops.I_Or, _BIT, (decided, tied), BinOpProperties())
    return result


def _memory(operation: Operation, layout: DataLayout, parallel_loads: bool) -> None:
    words, state = _split_memory(operation, layout, parallel_loads)
    replacement = None if words is None else _join(operation, words)
    for result in operation.results:
        value = state if result.type is type_state else replacement
        assert value is not None
        replace_uses_with(result, value)
    invalidate_operation(operation)


def _split_memory(
    operation: Operation, layout: DataLayout, parallel_loads: bool
) -> tuple[list[Value] | None, Value]:
    """Emit the word accesses of a wide load or store in front of it: the
    loaded words, low first, or None for a store, and the state after them.
    With `parallel_loads`, the pieces of a load that is not volatile read in
    parallel, from the load's own state, so that each may fold into its
    reader."""
    block = operation.block
    inputs = g.data_inputs(operation)
    load = operation.name is ops.I_Load
    typ = g.value_type(operation.results[0] if load else inputs[0])
    assert isinstance(typ, IntegerType)
    access = operation.props(MemoryAccessProperties)
    if access.ordering is not None:
        raise ValueError(
            f"Atomic i{typ.bits} accesses require atomic wide-integer lowering"
        )
    if not layout.little_endian:
        raise ValueError("Wide integer memory legalization requires little endian")
    pointer = inputs[0] if load else inputs[1]
    words = None if load else _parts(block, inputs[0])
    state = incoming = input_state(operation)
    parallel = parallel_loads and load and not access.volatile
    reads: list[Value] = []
    results: list[Value | None] = [None] * -(-typ.bits // 64)
    alignment = access.align or layout.abi_alignment(typ)
    size = layout.store_size(typ)
    offset = 0
    while offset < size:
        # One full low word, then power-of-two pieces of the partial high
        # word. Never read or write the padding of the type's allocation.
        piece_size = min(8, 1 << ((size - offset).bit_length() - 1))
        piece_type = (
            _LIMB if piece_size == 8 else LLVMValueType(IntegerType(piece_size * 8))
        )
        index, shift = offset // 8, (offset % 8) * 8
        address = (
            pointer
            if offset == 0
            else build_value(
                block,
                I_PtrAdd,
                g.value_type(pointer),
                (pointer, _constant(block, offset)),
                MIOperationProperties(),
            )
        )
        if load:
            operands = [address, state]
        else:
            assert words is not None
            word = words[index]
            if shift:
                word = build_value(
                    block,
                    ops.I_LShr,
                    _LIMB,
                    (word, _constant(block, shift)),
                    BinOpProperties(),
                )
            if piece_size != 8:
                word = build_value(
                    block, ops.I_Trunc, piece_type, (word,), CastProperties()
                )
            operands = [word, address, state]
        piece_results = build_values(
            block,
            ops.I_Load if load else ops.I_Store,
            (piece_type, type_state) if load else (type_state,),
            operands,
            LoadProperties(
                align=gcd(alignment, offset),
                volatile=access.volatile,
                min_object_offset=access.piece_offset(offset),
            )
            if load
            else StoreProperties(
                align=gcd(alignment, offset),
                volatile=access.volatile,
                min_object_offset=access.piece_offset(offset),
            ),
        )
        state = piece_results[-1]
        if parallel:
            reads.append(state)
            state = incoming
        if load:
            word, _ = piece_results
            if piece_size != 8:
                word = build_value(block, ops.I_ZExt, _LIMB, (word,), CastProperties())
            if shift:
                word = build_value(
                    block,
                    ops.I_Shl,
                    _LIMB,
                    (word, _constant(block, shift)),
                    BinOpProperties(),
                )
            previous = results[index]
            results[index] = (
                word
                if previous is None
                else build_value(
                    block, ops.I_Or, _LIMB, (previous, word), BinOpProperties()
                )
            )
        offset += piece_size
    if not load:
        return None, state
    if parallel:
        state = join_states(block, reads)
    words = [word for word in results if word is not None]
    assert len(words) == len(results)
    # The limbs the promotion to a power of two adds are zero.
    if len(words) < _limbs(typ):
        words += [_constant(block, 0)] * (_limbs(typ) - len(words))
    return words, state


def _too_wide(operation: Operation) -> IntegerType | None:
    for value in (*operation.results, *g.data_inputs(operation)):
        if (
            _wide(value)
            and isinstance(typ := g.value_type(value), IntegerType)
            and typ.bits > MAX_WIDE_BITS
        ):
            return typ
    return None


def _boundary_limbs(operation: Operation) -> int:
    """The most limbs a wide value at a call or return takes."""
    return max(
        _limbs(typ)
        for value in (*operation.results, *g.data_inputs(operation))
        if _wide(value) and isinstance(typ := g.value_type(value), IntegerType)
    )


def _rewrite(
    operation: Operation,
    layout: DataLayout,
    policy: WideIntegerPolicy,
    parallel_loads: bool,
) -> None:
    block = operation.block
    name = operation.name
    assert isinstance(name, MIOperationName)
    inputs = g.data_inputs(operation)
    if (typ := _too_wide(operation)) is not None:
        raise ValueError(
            f"Unsupported i{typ.bits} value: wide integers are lowered up to "
            f"i{MAX_WIDE_BITS} (isel/wide_integers.py:MAX_WIDE_BITS)"
        )
    if name in (ops.I_Load, ops.I_Store):
        _memory(operation, layout, parallel_loads)
        return
    if name in (ops.I_InsertValue, ops.I_ExtractValue):
        # A member of a struct or array that crosses a boundary: its limbs
        # are among those the target passes for the whole.
        return
    if name in (I_JoinIntegers, I_ExtractInteger) or name is ARBITRARY:
        # An ARBITRARY feeds an argument the target sets, as the result
        # of a second return is (doc/returns_twice.md): it stays one value.
        return
    if name in (*ops.NONTERMINATING_CALLS, ops.I_Invoke, ops.I_Return):
        # The target passes the limbs as its ABI says; an intrinsic of more
        # than two limbs has no expansion yet.
        if name is ops.I_BuiltinCall and _boundary_limbs(operation) > 2:
            callee_name = operation.props(BuiltinCallProperties).callee_name
            raise ValueError(
                f"Unsupported intrinsic @{callee_name}: intrinsics on "
                "integers wider than 128 bits are not expanded (TODO.md, wide "
                "integers)"
            )
        return
    if name in (ops.I_Constant, ops.I_IConst):
        constant = g.int_constant(operation.results[0])
        if constant is None:
            raise ValueError(
                "Unsupported wide integer constant expression; a target expands "
                "constant expressions before lower_wide_integers (x86: "
                "lower_x86_mir)"
            )
        typ = g.value_type(operation.results[0])
        assert isinstance(typ, IntegerType)
        result = _join(
            operation,
            [
                _constant(block, constant >> shift)
                for shift in range(0, 64 * _limbs(typ), 64)
            ],
        )
    elif name in (ops.I_UndefValue, ops.I_PoisonValue):
        typ = g.value_type(operation.results[0])
        assert isinstance(typ, IntegerType)
        result = _join(operation, [_constant(block, 0)] * _limbs(typ))
    elif name in (ops.I_And, ops.I_Or, ops.I_Xor):
        result = _bitwise(operation, *inputs)
    elif name in (ops.I_Add, ops.I_Sub):
        lhs, rhs = inputs
        result = _add_sub(operation, lhs, rhs, policy)
    elif name is ops.I_Mul:
        lhs, rhs = inputs
        result = _multiply(operation, lhs, rhs, policy)
    elif name in (ops.I_Shl, ops.I_LShr, ops.I_AShr):
        result = _shift(operation, *inputs)
    elif name is ops.I_ICmp:
        if _accumulate_comparison(operation, inputs[0], inputs[1], policy):
            return
        result = _compare(operation, inputs[0], inputs[1], policy)
    elif name is ops.I_Select:
        cond, yes, no = inputs
        hints = operation.props(ops.SelectProperties)
        result = _join(
            operation,
            [
                _select(block, cond, a, b, hints)
                for a, b in zip(
                    _parts(block, yes),
                    _parts(block, no),
                    strict=True,
                )
            ],
        )
    elif name is ops.I_Freeze:
        result = _join(
            operation,
            [
                build_value(block, name, _LIMB, (word,), MIOperationProperties())
                for word in _parts(block, inputs[0])
            ],
        )
    elif name in (ops.I_ZExt, ops.I_SExt, ops.I_PtrToInt, ops.I_PtrToAddr):
        typ = g.value_type(operation.results[0])
        assert isinstance(typ, IntegerType)
        if _wide(inputs[0]):
            words = _parts(block, inputs[0])
            if name is ops.I_SExt:
                words = _signed_top(block, words, inputs[0])
        else:
            words = [
                inputs[0]
                if name in (ops.I_ZExt, ops.I_SExt)
                and g.value_type(inputs[0]) == _LIMB.llvm_type
                else build_value(block, name, _LIMB, (inputs[0],), CastProperties())
            ]
        if len(words) < _limbs(typ):
            fill = (
                build_value(
                    block,
                    ops.I_AShr,
                    _LIMB,
                    (words[-1], _constant(block, 63)),
                    BinOpProperties(),
                )
                if name is ops.I_SExt
                else _constant(block, 0)
            )
            words += [fill] * (_limbs(typ) - len(words))
        result = _join(operation, words)
    elif name in (ops.I_Trunc, ops.I_IntToPtr):
        words = _parts(block, inputs[0])
        typ = g.value_type(operation.results[0])
        if _wide(operation.results[0]):
            assert isinstance(typ, IntegerType)
            result = _join(operation, words[: _limbs(typ)])
        else:
            low = words[0]
            result = (
                low
                if typ == _LIMB.llvm_type
                else build_value(block, name, typ, (low,), CastProperties())
            )
    elif name is ops.I_GetElementPtr:
        raise ValueError(
            "A wide GEP index: rewrite_generic_mir lowers GEPs, truncating "
            "their indices, before lower_wide_integers"
        )
    elif name is ops.I_BitCast:
        raise ValueError(
            "A wide integer bitcast: lower_wide_integer_bitcasts() bridges them "
            "before vector legalization, which runs before lower_wide_integers"
        )
    else:
        widths = sorted(
            {
                typ.bits
                for value in (*operation.results, *inputs)
                if _wide(value) and isinstance(typ := g.value_type(value), IntegerType)
            }
        )
        raise ValueError(
            f"Unsupported wide integer operation {name.name} on "
            + ", ".join(f"i{bits}" for bits in widths)
            + " (TODO.md, wide integers)"
        )
    replace_pure(operation, result)


# What may still read or make a wide integer once lower_wide_integers() has
# run: the boundaries a target selects as limbs, and the joins of limbs.
_WIDE_BOUNDARIES = frozenset(
    (
        *ops.NONTERMINATING_CALLS,
        ops.I_Invoke,
        ops.I_Return,
        ops.I_InsertValue,
        ops.I_ExtractValue,
        I_JoinIntegers,
        I_ExtractInteger,
        ARBITRARY,
    )
)


def wide_computation(operation: Operation) -> bool:
    """Does a wide integer occur outside the boundaries that accept limbs?"""
    if operation.name in _WIDE_BOUNDARIES:
        return False
    for result in operation.results:
        if isinstance(result.type, LLVMValueType) and _wide(result):
            return True
    for operand in operation.operands:
        if isinstance(operand.value.type, LLVMValueType) and _wide(operand.value):
            return True
    return False


def check_wide_integers_lowered(function: MIFunction, before: str) -> None:
    """Raise if a wide integer computation is left for `before`, a pass that
    has to run after lower_wide_integers(): unlowered, such values would keep
    their LLVM types through scalar legalization and leave their calls out
    of the ABI plan."""
    for block in function:
        for operation in block:
            if wide_computation(operation):
                raise AssertionError(
                    f"@{function.name}: {operation.name.name} on a wide integer "
                    f"reached {before}; lower_wide_integers has to run first"
                )


def lower_wide_integers(
    function: MIFunction,
    policy: WideIntegerPolicy = DEFAULT_WIDE_INTEGERS,
    *,
    parallel_loads: bool = True,
) -> None:
    """Expand computations on integers wider than 64 bits into i64 limbs;
    leave joins of limbs for target boundaries. `parallel_loads` as for
    llvm2mir: whether the pieces of a load read from the same state.

    The operations are expanded in their definition order: the limbs come
    out in the order in which the wide operations are visited."""
    GenericPhase.WIDE_INTEGERS_LOWERED.enter(function)
    sort_into_definition_order(function.blocks)
    layout = function.data_layout
    existing = {operation for block in function for operation in block}
    arguments = (
        [
            (argument, _limb_arguments(argument))
            for block in function
            for argument in tuple(block.arguments)
            if _wide(argument) and program_argument(function, argument)
        ]
        if policy.limb_arguments
        else []
    )
    wide = [
        operation
        for block in function
        for operation in block
        if any(
            _wide(value) for value in (*operation.results, *g.data_inputs(operation))
        )
    ]
    if not wide:
        return
    for operation in wide:
        if operation.block is not INVALID_BLOCK:
            _rewrite(operation, layout, policy, parallel_loads)
    for argument, limbs in arguments:
        _feed_limbs(argument, limbs)
    # A producer need not precede its consumer in unscheduled MIR. Resolve
    # extractions after every producer has acquired its explicit pair.
    for block in function:
        for operation in tuple(block.operations):
            if operation.name is I_ExtractInteger:
                value = operation.operands[0].value
                if value.owner.name is I_JoinIntegers:
                    assert isinstance(value.owner, Operation)
                    index = operation.props(ops.IndicesProperties).indices[0]
                    replace_pure(operation, value.owner.operands[index].value)
    _remove_unread(function, existing)
    # Limbs nothing reads leave their loads unread: the lanes of a vector
    # cast to a wide integer that a shift and a truncation take only some
    # of (n-body under full LTO). Unread-load removal ran before.
    remove_unread_loads(function)


def _limb_arguments(argument: Value) -> list[Value]:
    """Arguments for the limbs of a block's wide `argument`, whose readers
    take their join instead; `_feed_limbs()` connects them."""
    block = argument.owner
    assert isinstance(block, Block)
    typ = g.value_type(argument)
    assert isinstance(typ, IntegerType)
    limbs = [block.add_argument(_LIMB) for _ in range(_limbs(typ))]
    join = build_value(block, I_JoinIntegers, typ, limbs, MIOperationProperties())
    replace_uses_with(argument, join)
    return limbs


def _feed_limbs(argument: Value, limbs: list[Value]) -> None:
    """Pass the limbs of what each edge passes to `argument`, with the bits
    above its width zero, and remove it."""
    block = argument.owner
    assert isinstance(block, Block)
    for edge in block.ins:
        value = edge.operands[argument.number].value
        for limb, passed in zip(limbs, _parts(edge.source, value), strict=True):
            operand = edge.add_operand(passed)
            assert operand.number == limb.number
    remove_block_argument(argument)


def _remove_unread(function: MIFunction, existing: set[Operation]) -> None:
    """Remove the pure operations the pass made that nothing reads: limb
    constants that folding or the bits above a width left unused, and the
    joins and masks of limbs whose readers took the limbs. Such a read
    would keep a load from folding into the instruction that uses it."""
    pending = [
        operation
        for block in function
        for operation in block
        if operation not in existing
    ]
    while pending:
        operation = pending.pop()
        if (
            operation.block is INVALID_BLOCK
            or any(result.uses for result in operation.results)
            or any(result.type is type_state for result in operation.results)
            or any(operand.value.type is type_state for operand in operation.operands)
        ):
            continue
        producers = [operand.value.owner for operand in operation.operands]
        invalidate_operation(operation)
        pending.extend(
            producer
            for producer in producers
            if isinstance(producer, Operation) and producer not in existing
        )
