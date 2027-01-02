"""Values that cross a function boundary in several registers, one value for
each register (`split_aarch64_boundaries()`).

LLVM passes each leaf of a struct or array argument or result on its own and
an i128 as two i64 halves, low first; `abi_groups()` says which, in the
groups AAPCS64 places together (`_locations()` in aarch64/isel/leaf.py):

    i64, ptr, i8            one register or stack slot each
    float, double           an S or D register of V0 through V7, counted
                            apart from X0 through X7, or a stack slot
    <4 x float>, <8 x i8>   a Q or D register of V0 through V7, counted
                            with the floats, or a 16 or 8 byte stack slot
    i128                    a pair: an even register first on Linux, or 16
                            aligned bytes of stack, never split
    [2 x i64], [2 x i128],
    [4 x float],
    [2 x <4 x float>]       a block: consecutive registers, or all on the
                            stack, which closes the registers to later ones
    [2 x i32], { i64, i64 } two leaves, placed one by one: an array of
                            integers of up to 32 bits is no block

The pass runs before `split_aggregates()` and wide integer lowering: the
entry and exit take one argument for each register, calls one operand and
one result. An `insertvalue` chain or a join of limbs rebuilds the whole
value where it arrives, `extractvalue`, truncations and shifts take it apart
where it leaves, and the passes after connect the parts to their leaves.
A call keeps its LLVM function type, from which its locations follow; a
variadic call whose unnamed arguments are split keeps their types in
`variadic_types`.

A result in more than X0 through X7, or V0 through V7, returns in memory
(`returns_in_memory()`),
through a pointer in X8 that comes first: the entry takes it as its first
argument and the exit stores the result there, a call passes a frame slot
and loads the result from it. For a call with an abnormal successor, the
normal continuation holds the result load or the join of register parts.
"""

from __future__ import annotations

from dataclasses import dataclass, replace
from enum import Enum, auto

from ir.ir import Block, Operation, Value
from ir.mutate import invalidate_operation, remove_block_argument, replace_uses_with
from isel import matchers as g
from isel.aggregates import leaves
from isel.dynamic_stack import STACK_ALIGNMENT
from isel.exceptions import R_LOWER_RESUME, R_LOWER_TYPE_ID
from isel.generic_build import (
    build,
    build_constant,
    build_iconst,
    build_poison,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ext_ops import I_JoinIntegers
from isel.generic_ops import (
    SPECIAL_CALLS,
    AllocaProperties,
    BinOpProperties,
    BranchProperties,
    CastProperties,
    GetElementPtrProperties,
    I_Add,
    I_Alloca,
    I_And,
    I_Br,
    I_Call,
    I_ExtractElement,
    I_ExtractValue,
    I_GetElementPtr,
    I_InsertElement,
    I_InsertValue,
    I_IntToPtr,
    I_Invoke,
    I_Load,
    I_LShr,
    I_Or,
    I_PtrToInt,
    I_Shl,
    I_ShuffleVector,
    I_Store,
    I_Trunc,
    I_VAArg,
    I_ZExt,
    IndicesProperties,
    LLVMValueType,
    LoadProperties,
    StoreProperties,
)
from isel.generic_print import type_text
from isel.returns_twice import returns_twice
from isel.rewrite import RewriteContext, apply_rewrites, rewrites_of
from isel.wide_integers import MAX_WIDE_BITS
from llvm_ir.constants import ConstantInt, ConstantVector, PoisonValue
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import (
    ArrayType,
    IntegerType,
    PointerType,
    StructType,
    Type,
    VectorType,
    typ_double,
    typ_float,
    typ_fp128,
    typ_half,
    typ_void,
)
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.critical_edges import split_edges
from mir.mifunction import MIFunction, inherit_value_name, is_landing_pad
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import input_state, state_result, type_state
from passes.refusal import RefusedInputError

_I32 = IntegerType(32)
_I64 = IntegerType(64)
_I128 = IntegerType(128)


def wide_words(typ: Type) -> int:
    """The X registers an integer wider than 64 bits takes, one for each 64
    bits begun, as llc splits it; 0 for any other type."""
    if isinstance(typ, IntegerType) and 64 < typ.bits <= MAX_WIDE_BITS:
        return (typ.bits + 63) // 64
    return 0


# fp128 is passed as the 16 bytes of a Q register, the value its bits after
# lower_fp128() of isel/quad.py.
_QUAD_BITS = VectorType(_I64, 2)


class GroupKind(Enum):
    SINGLE = auto()
    PAIR = auto()
    BLOCK = auto()


@dataclass(frozen=True, slots=True)
class AbiGroup:
    """Parts AAPCS64 places together, in the order they are passed."""

    kind: GroupKind
    parts: tuple[Type, ...]
    # The alignment of the first part on the stack, of an i128 16.
    stack_align: int = 8
    # Of a block of V register parts, the type of one array element, whose
    # data layout alignment places the block on the stack (llc's MemAlign).
    member: Type | None = None


def _scalar(typ: Type) -> bool:
    return (
        (isinstance(typ, IntegerType) and typ.bits <= 64)
        or (isinstance(typ, PointerType) and typ.address_space_id == 0)
        or is_register_part(typ)
    )


def is_float_part(typ: Type) -> bool:
    """Whether `typ` is passed in an H, S or D register: bfloat, fp128 and
    vectors are not yet."""
    return typ is typ_half or typ is typ_float or typ is typ_double


def float_bits(typ: Type) -> int:
    """16 for half, 32 for float, 64 for double."""
    return 16 if typ is typ_half else 32 if typ is typ_float else 64


def vector_part_bits(typ: Type) -> int:
    """64 or 128 for a vector passed in a D or Q register: integer lanes of
    8 to 64 bits, float, double or two or more address lanes, filling one;
    else 0."""
    if not isinstance(typ, VectorType) or typ.scalable:
        return 0
    lane = typ.element_type
    if isinstance(lane, IntegerType) and lane.bits in (8, 16, 32, 64):
        bits = lane.bits
    elif (lane is typ_float or lane is typ_double) and typ.num_elements > 1:
        bits = float_bits(lane)
    elif (
        isinstance(lane, PointerType)
        and lane.address_space_id == 0
        and typ.num_elements > 1
    ):
        bits = 64
    else:
        return 0
    size = bits * typ.num_elements
    return size if size in (64, 128) else 0


def _singleton(typ: Type) -> bool:
    """A vector of one double, which LLVM passes as that double and
    selection takes apart (scalarized): the boundary does too. One float
    is widened to `<2 x float>` instead (`vector_breakdown()`), eight bytes
    on the stack."""
    return (
        isinstance(typ, VectorType)
        and not typ.scalable
        and typ.num_elements == 1
        and typ.element_type is typ_double
    )


def is_register_part(typ: Type) -> bool:
    """Whether `typ` is passed in a V register: a float of `is_float_part()`
    or a vector of `vector_part_bits()`."""
    return is_float_part(typ) or bool(vector_part_bits(typ))


def register_part_bits(typ: Type) -> int:
    """The bits of a part in a V register: its H, S, D or Q view."""
    return vector_part_bits(typ) or float_bits(typ)


class Breakdown(Enum):
    """How a vector that fills no register is passed (`vector_breakdown()`)."""

    PROMOTE = auto()  # one register with wider integer lanes
    WIDEN = auto()  # one register with more lanes, the extra ones undefined
    SPLIT = auto()  # several registers of consecutive lanes
    SCALARS = auto()  # one value for each lane


def _legal_lane(lane: Type) -> bool:
    return (
        (isinstance(lane, IntegerType) and lane.bits in (8, 16, 32, 64))
        or lane is typ_float
        or lane is typ_double
        or (isinstance(lane, PointerType) and lane.address_space_id == 0)
    )


def vector_breakdown(typ: Type) -> tuple[Breakdown, Type, int] | None:
    """How LLVM passes a fixed vector that fills no D or Q register
    (getVectorTypeBreakdown), as the kind, the type of each part and their
    number; None for one that does or that is refused:

        <4 x i8>, <2 x i16>, <4 x i1>   PROMOTE: the lanes widened to fill D
                                        or Q, as <4 x i16>, <2 x i32>
        <1 x i32>, <1 x float>, <3 x float>
                                        WIDEN: to D or Q, as <2 x i32>,
                                        <2 x float>, <4 x float>
        <8 x float>, <32 x i8>          SPLIT: halved until legal, each half
                                        a part of its own
        <3 x i8>, <3 x double>, <6 x ptr>
                                        SCALARS: a count that is no power of
                                        two and widens to no register, or one
                                        float, lane by lane (`_lane_part()`)
    """
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or vector_part_bits(typ)
        or _singleton(typ)
    ):
        return None
    lane, count = typ.element_type, typ.num_elements
    integer = isinstance(lane, IntegerType)
    if not (_legal_lane(lane) or (integer and 1 <= lane.bits <= 64)):
        return None
    # One lane of 8 to 32 bits, float included, widens to a D register
    # (AArch64's getPreferredVectorAction); one address goes as a one-lane
    # D vector of i64.
    if count == 1:
        if lane is typ_float:
            return (Breakdown.WIDEN, VectorType(lane, 2), 1)
        if isinstance(lane, PointerType) and lane.address_space_id == 0:
            return (Breakdown.SCALARS, _lane_part(lane), 1)
        if integer and lane.bits in (8, 16, 32):
            return (Breakdown.WIDEN, VectorType(lane, 64 // lane.bits), 1)
        return None
    pow2 = count & (count - 1) == 0
    if pow2 and integer:
        # Promote the lanes to the narrowest width that fills a register.
        for bits in (8, 16, 32, 64):
            if bits >= lane.bits and count * bits in (64, 128):
                return (Breakdown.PROMOTE, VectorType(IntegerType(bits), count), 1)
    if not pow2:
        wide = VectorType(lane, 1 << count.bit_length())
        if vector_part_bits(wide):
            return (Breakdown.WIDEN, wide, 1)
        return (Breakdown.SCALARS, _lane_part(lane), count)
    # Halve until legal, as far as single lanes.
    pieces, part_count = count, 1
    while pieces > 1 and not vector_part_bits(VectorType(lane, pieces)):
        pieces //= 2
        part_count *= 2
    if pieces > 1:
        return (Breakdown.SPLIT, VectorType(lane, pieces), part_count)
    return (Breakdown.SCALARS, _lane_part(lane), count)


def _lane_part(lane: Type) -> Type:
    """The part of one lane: a float or double itself, a 64-bit integer or
    an address as the one-lane D vector of i64 LLVM keeps it in, a narrower
    integer in a general register as its register type, i32 or i64, so on
    Darwin's stack an i8 lane takes four bytes."""
    if lane == _I64 or isinstance(lane, PointerType):
        return VectorType(_I64, 1)
    if isinstance(lane, IntegerType):
        return _I32 if lane.bits <= 32 else _I64
    return lane


def _leaves(typ: Type) -> list[Type]:
    if typ is typ_fp128:
        return [_QUAD_BITS]
    if isinstance(typ, StructType):
        return [leaf for member in typ.element_types for leaf in _leaves(member)]
    if isinstance(typ, ArrayType):
        return _leaves(typ.element_type) * typ.num_elements
    return [typ]


def abi_groups(name: str, typ: Type) -> list[AbiGroup]:
    """The groups `typ` is passed in, or a refusal for a type no integer
    register holds."""
    if typ is typ_fp128:
        typ = _QUAD_BITS
    if _singleton(typ):
        assert isinstance(typ, VectorType)
        return [AbiGroup(GroupKind.SINGLE, (typ.element_type,))]
    if (breakdown := vector_breakdown(typ)) is not None:
        # Each part on its own: a split one may end in V7 and on the stack.
        _, part, count = breakdown
        return [group for _ in range(count) for group in abi_groups(name, part)]
    if _scalar(typ):
        return [AbiGroup(GroupKind.SINGLE, (typ,))]
    if words := wide_words(typ):
        return [AbiGroup(GroupKind.PAIR, (_I64,) * words, 16)]
    if isinstance(typ, (StructType, ArrayType)):
        members = _leaves(typ)
        # LLVM keeps the leaves of an array of one type of 64 or 128 bits
        # together, as integers of up to 32 bits are not
        # (functionArgumentNeedsConsecutiveRegisters).
        if (
            isinstance(typ, ArrayType)
            and members
            and all(m == members[0] for m in members)
        ):
            first = members[0]
            if first == _I128:
                return [AbiGroup(GroupKind.BLOCK, (_I64, _I64) * len(members), 16)]
            if is_register_part(first):
                return [AbiGroup(GroupKind.BLOCK, tuple(members), member=first)]
            if _singleton(first):
                assert isinstance(first, VectorType)
                parts = (first.element_type,) * len(members)
                return [AbiGroup(GroupKind.BLOCK, parts, member=first)]
            if vector_breakdown(first) is not None:
                parts = tuple(abi_parts(name, first) * len(members))
                if all(is_register_part(part) for part in parts):
                    return [AbiGroup(GroupKind.BLOCK, parts, member=first)]
            if isinstance(first, PointerType) or (
                isinstance(first, IntegerType) and 32 < first.bits <= 64
            ):
                return [AbiGroup(GroupKind.BLOCK, tuple(members))]
        return [group for m in members for group in abi_groups(name, m)]
    raise RefusedInputError(f"@{name}: unsupported ABI type {type_text(typ)}")


def abi_parts(name: str, typ: Type) -> list[Type]:
    """The parts of `typ`, one for each register or stack slot."""
    return [part for group in abi_groups(name, typ) for part in group.parts]


# X0 through X7 carry integer results, V0 through V7 float ones.
RESULT_REGISTERS = 8


def returns_in_memory(name: str, result: Type) -> bool:
    """Whether a function returns `result` through a pointer in X8 that its
    caller passes, as LLVM demotes a result for which X0 through X7 do not
    suffice (CanLowerReturn): `split_aarch64_boundaries()` stores it there
    and loads it back."""
    if result is typ_void:
        return False
    parts = abi_parts(name, result)
    floats = sum(is_register_part(part) for part in parts)
    return floats > RESULT_REGISTERS or len(parts) - floats > RESULT_REGISTERS


def _splits(typ: Type) -> bool:
    return (
        isinstance(typ, (StructType, ArrayType))
        or wide_words(typ) > 0
        or _singleton(typ)
        or vector_breakdown(typ) is not None
    )


def _shuffle(
    block: Block, first: Value, second: Value, lanes: list[int | None], typ: Type
) -> Value:
    """A shuffle of `first` and `second` into `typ`, None for an undefined
    lane."""
    i32 = IntegerType(32)
    mask = ConstantVector(
        VectorType(i32, len(lanes)),
        [
            PoisonValue(i32) if lane is None else ConstantInt(i32, lane)
            for lane in lanes
        ],
    )
    function = function_of(block)
    return build_value(
        block,
        I_ShuffleVector,
        typ,
        (first, second, build_constant(function, mask)),
        MIOperationProperties(),
    )


def _vector_parts(block: Block, value: Value) -> list[Value]:
    """The parts of a vector of `vector_breakdown()`."""
    typ = g.value_type(value)
    breakdown = vector_breakdown(typ)
    assert isinstance(typ, VectorType) and breakdown is not None
    kind, part, count = breakdown
    # The second shuffle operand is the value itself, never read: a poison
    # vector of an odd type is a constant selection may not have.
    if kind is Breakdown.PROMOTE:
        return [build_value(block, I_ZExt, part, (value,), CastProperties())]
    if kind is Breakdown.WIDEN:
        assert isinstance(part, VectorType)
        lanes: list[int | None] = list(range(typ.num_elements))
        lanes += [None] * (part.num_elements - typ.num_elements)
        return [_shuffle(block, value, value, lanes, part)]
    if kind is Breakdown.SPLIT:
        assert isinstance(part, VectorType)
        size = part.num_elements
        return [
            _shuffle(block, value, value, list(range(k * size, (k + 1) * size)), part)
            for k in range(count)
        ]
    function = function_of(block)
    if isinstance(part, VectorType):
        if isinstance(typ.element_type, PointerType):
            typ = VectorType(_I64, count)
            value = build_value(block, I_PtrToInt, typ, (value,), CastProperties())
        return [_shuffle(block, value, value, [k], part) for k in range(count)]
    lanes = [
        build_value(
            block,
            I_ExtractElement,
            typ.element_type,
            (value, build_iconst(function, _I64, k)),
            MIOperationProperties(),
        )
        for k in range(count)
    ]
    if part == typ.element_type:
        return lanes
    return [
        build_value(block, I_ZExt, part, (lane,), CastProperties()) for lane in lanes
    ]


def _vector_whole(block: Block, typ: Type, parts: list[Value]) -> Value:
    """The vector of `vector_breakdown()` with `parts`, which this consumes
    from the front."""
    breakdown = vector_breakdown(typ)
    assert isinstance(typ, VectorType) and breakdown is not None
    kind, part, count = breakdown
    taken = [parts.pop(0) for _ in range(count)]
    function = function_of(block)
    if kind is Breakdown.PROMOTE:
        return build_value(block, I_Trunc, typ, (taken[0],), CastProperties())
    if kind is Breakdown.WIDEN:
        poison = build_poison(function, part)
        return _shuffle(block, taken[0], poison, list(range(typ.num_elements)), typ)
    if kind is Breakdown.SPLIT:
        while len(taken) > 1:
            pairs = []
            for first, second in zip(taken[::2], taken[1::2], strict=True):
                pair_type = g.value_type(first)
                assert isinstance(pair_type, VectorType)
                lanes = 2 * pair_type.num_elements
                pairs.append(
                    _shuffle(
                        block,
                        first,
                        second,
                        list(range(lanes)),
                        VectorType(typ.element_type, lanes),
                    )
                )
            taken = pairs
        return taken[0]
    pointers = isinstance(typ.element_type, PointerType)
    carrier = VectorType(_I64, count) if pointers else typ
    whole = build_poison(function, carrier)
    for k, value in enumerate(taken):
        if isinstance(part, VectorType):
            value = build_value(
                block,
                I_ExtractElement,
                carrier.element_type,
                (value, build_iconst(function, _I64, 0)),
                MIOperationProperties(),
            )
        elif part != typ.element_type:
            value = build_value(
                block, I_Trunc, typ.element_type, (value,), CastProperties()
            )
        whole = build_value(
            block,
            I_InsertElement,
            carrier,
            (whole, value, build_iconst(function, _I64, k)),
            MIOperationProperties(),
        )
    if pointers:
        return build_value(block, I_IntToPtr, typ, (whole,), CastProperties())
    return whole


def _wide_parts(block: Block, value: Value, words: int) -> list[Value]:
    """The words of a wide integer, low first; the last holds the bits
    above the type's width as anything, as llc passes them."""
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    function = function_of(block)
    parts = []
    for k in range(words):
        word = value
        if k:
            shift = build_iconst(function, typ, 64 * k)
            word = build_value(block, I_LShr, typ, (value, shift), BinOpProperties())
        parts.append(build_value(block, I_Trunc, _I64, (word,), CastProperties()))
    return parts


def _wide_whole(block: Block, typ: Type, parts: list[Value]) -> Value:
    """The wide integer of its words, low first; the bits of the last word
    above the type's width are dropped."""
    assert isinstance(typ, IntegerType)
    function = function_of(block)
    whole: Value | None = None
    for k, part in enumerate(parts):
        rest = typ.bits - 64 * k
        if rest < 64:
            part = build_value(
                block, I_Trunc, IntegerType(rest), (part,), CastProperties()
            )
        word = build_value(block, I_ZExt, typ, (part,), CastProperties())
        if k:
            shift = build_iconst(function, typ, 64 * k)
            word = build_value(block, I_Shl, typ, (word, shift), BinOpProperties())
            assert whole is not None
            word = build_value(block, I_Or, typ, (whole, word), BinOpProperties())
        whole = word
    assert whole is not None
    return whole


def _take_apart(block: Block, value: Value, layout: DataLayout) -> list[Value]:
    """The parts of `value`, built in `block`."""
    typ = g.value_type(value)
    if typ == _I128:
        low = build_value(block, I_Trunc, _I64, (value,), CastProperties())
        shift = build_iconst(function_of(block), _I128, 64)
        high_wide = build_value(block, I_LShr, _I128, (value, shift), BinOpProperties())
        high = build_value(block, I_Trunc, _I64, (high_wide,), CastProperties())
        return [low, high]
    if words := wide_words(typ):
        return _wide_parts(block, value, words)
    if vector_breakdown(typ) is not None:
        return _vector_parts(block, value)
    if _singleton(typ):
        assert isinstance(typ, VectorType)
        index = build_iconst(function_of(block), _I64, 0)
        return [
            build_value(
                block,
                I_ExtractElement,
                typ.element_type,
                (value, index),
                MIOperationProperties(),
            )
        ]
    if not _splits(typ):
        return [value]
    parts: list[Value] = []
    for leaf in leaves(typ, layout):
        member = build_value(
            block,
            I_ExtractValue,
            leaf.typ,
            (value,),
            IndicesProperties(indices=leaf.path),
        )
        parts.extend(_take_apart(block, member, layout))
    return parts


def _put_together(
    block: Block, typ: Type, parts: list[Value], layout: DataLayout
) -> Value:
    """The value of type `typ` with `parts`, which this consumes from the
    front, built in `block`."""
    if typ == _I128:
        low, high = parts.pop(0), parts.pop(0)
        return build_value(
            block, I_JoinIntegers, _I128, (low, high), MIOperationProperties()
        )
    if words := wide_words(typ):
        return _wide_whole(block, typ, [parts.pop(0) for _ in range(words)])
    if vector_breakdown(typ) is not None:
        return _vector_whole(block, typ, parts)
    if _singleton(typ):
        index = build_iconst(function_of(block), _I64, 0)
        return build_value(
            block,
            I_InsertElement,
            typ,
            (build_poison(function_of(block), typ), parts.pop(0), index),
            MIOperationProperties(),
        )
    if not _splits(typ):
        return parts.pop(0)
    whole = build_poison(function_of(block), typ)
    for leaf in leaves(typ, layout):
        member = _put_together(block, leaf.typ, parts, layout)
        whole = build_value(
            block,
            I_InsertValue,
            typ,
            (whole, member),
            IndicesProperties(indices=leaf.path),
        )
    return whole


def _split_entry(function: MIFunction, layout: DataLayout) -> None:
    entry = function.entry()
    old = list(entry.arguments[1:])
    if not any(_splits(g.value_type(a)) for a in old):
        return
    for argument in old:
        typ = g.value_type(argument)
        if not _splits(typ):
            new = entry.add_argument(argument.type)
            inherit_value_name(argument, new)
            replace_uses_with(argument, new)
            continue
        parts = [
            entry.add_argument(LLVMValueType(part))
            for part in abi_parts(function.name, typ)
        ]
        whole = _put_together(entry, typ, list(parts), layout)
        replace_uses_with(argument, whole)
    for argument in old:
        remove_block_argument(argument)


def _split_exit(function: MIFunction, layout: DataLayout) -> None:
    exit_block = function.exit()
    old = list(exit_block.arguments[1:])
    if not any(_splits(g.value_type(a)) for a in old):
        return
    for argument in old:
        typ = g.value_type(argument)
        if not _splits(typ):
            exit_block.add_argument(argument.type)
            continue
        for part in abi_parts(function.name, typ):
            exit_block.add_argument(LLVMValueType(part))
    for edge in list(exit_block.ins):
        values = [operand.value for operand in edge.operands[1 : 1 + len(old)]]
        for value in values:
            for part in _take_apart(edge.source, value, layout):
                edge.add_operand(part)
    for argument in old:
        remove_block_argument(argument)


def _result_block(function: MIFunction, call: Operation) -> Block:
    """An invoke result exists only on the normal path. The abnormal
    edge pass gives each such call a private continuation."""
    if call.name is not I_Invoke:
        return call.block
    normal = call.block.outs[0]
    if len(normal.dest.ins) != 1 or len(normal.operands) != 1:
        raise RefusedInputError(
            f"@{function.name}: multipart invoke result needs a private continuation"
        )
    return normal.dest


def _split_call(function: MIFunction, call: Operation, layout: DataLayout) -> None:
    props = g.call_properties(call)
    arguments = g.call_arguments(call)
    data = [r for r in call.results if r.type is not type_state]
    fixed = int(
        returns_in_memory(function.name, props.function_type.return_type)
    ) + len(tuple(props.function_type.parameter_types))
    if not any(_splits(g.value_type(v)) for v in (*arguments, *data)):
        return
    variadic = props.variadic_types
    if any(_splits(g.value_type(v)) for v in arguments[fixed:]):
        # Their types no longer follow from the operands: keep them.
        variadic = tuple(g.value_type(v) for v in arguments[fixed:])
    block = call.block
    assert isinstance(call.name, MIOperationName)
    flat = [part for v in arguments for part in _take_apart(block, v, layout)]
    target = [] if call.name in SPECIAL_CALLS else [call.operands[0].value]
    rest = [o.value for o in call.operands[len(target) + len(arguments) :]]
    new = build(
        block,
        call.name,
        (*target, *flat, *rest),
        replace(props, num_arguments=len(flat), variadic_types=variadic),
    )
    # Rebuilding a result can insert poison in the entry block. Keep just
    # the old terminator there until the replacement is complete.
    if new.name is I_Invoke:
        block.operations.remove(new)
    for result in call.results:
        if result.type is type_state:
            replace_uses_with(result, new.add_result(type_state))
            continue
        typ = g.value_type(result)
        if not _splits(typ):
            value = new.add_result(result.type)
            inherit_value_name(result, value)
            replace_uses_with(result, value)
            continue
        parts = [
            new.add_result(LLVMValueType(p)) for p in abi_parts(function.name, typ)
        ]
        replace_uses_with(
            result, _put_together(_result_block(function, call), typ, parts, layout)
        )
    invalidate_operation(call)
    if new.name is I_Invoke:
        block.operations.append(new)


def _demote_result(function: MIFunction, layout: DataLayout) -> None:
    """Store the result of `function` through a first argument, the pointer
    X8 brings, instead of returning it."""
    decl = function.declaration
    if decl is None:
        return
    result = decl.value_type.return_type  # ty: ignore[unresolved-attribute]
    if not returns_in_memory(function.name, result):
        return
    entry = function.entry()
    old = list(entry.arguments[1:])
    pointer = entry.add_argument(LLVMValueType(PointerType(0)))
    for argument in old:
        new = entry.add_argument(argument.type)
        inherit_value_name(argument, new)
        replace_uses_with(argument, new)
        remove_block_argument(argument)
    exit_block = function.exit()
    align = layout.abi_alignment(result)
    for edge in list(exit_block.ins):
        state, value = edge.operands[0], edge.operands[1]
        (stored,) = build_values(
            edge.source,
            I_Store,
            (type_state,),
            (value.value, pointer, state.value),
            StoreProperties(align=align),
        )
        state.set(stored)
    remove_block_argument(exit_block.arguments[1])


def _demote_call(function: MIFunction, call: Operation, layout: DataLayout) -> None:
    """Pass a call whose result returns in memory the address of a frame
    slot for it, and load the result from there behind the call."""
    props = g.call_properties(call)
    result = props.function_type.return_type
    if not returns_in_memory(function.name, result):
        return
    # At most the stack's alignment, so that the slot stays one of the
    # frame: allocation runs after over-aligned allocas are lowered, and
    # nothing that reads or writes the result needs more on AArch64.
    align = min(layout.abi_alignment(result), STACK_ALIGNMENT)
    slot = build_value(
        function.entry(),
        I_Alloca,
        PointerType(0),
        (build_iconst(function, IntegerType(32), 1),),
        AllocaProperties(allocated_type=result, align=align),
    )
    block = call.block
    assert isinstance(call.name, MIOperationName)
    target = [] if call.name in SPECIAL_CALLS else [call.operands[0].value]
    arguments = g.call_arguments(call)
    rest = [o.value for o in call.operands[len(target) + len(arguments) :]]
    new = build(
        block,
        call.name,
        (*target, slot, *arguments, *rest),
        replace(props, num_arguments=len(arguments) + 1),
    )
    state = new.add_result(type_state)
    (data,) = [r for r in call.results if r.type is not type_state]
    dest = _result_block(function, call)
    # The call state feeds both edges. Thread the result load only
    # through the normal continuation, never through the dispatch.
    incoming = state if dest is block else dest.arguments[0]
    readers = list(incoming.uses)
    value, after = build_values(
        dest,
        I_Load,
        (LLVMValueType(result), type_state),
        (slot, incoming),
        LoadProperties(align=align),
    )
    inherit_value_name(data, value)
    replace_uses_with(data, value)
    for use in readers:
        use.set(after)
    for old in call.results:
        if old.type is type_state:
            replace_uses_with(old, after if dest is block else state)
    invalidate_operation(call)


def split_aarch64_call(call: Operation) -> None:
    """Split the values of one call made after split_aarch64_boundaries(),
    such as a runtime helper's, as that splits those of the calls before."""
    function = function_of(call.block)
    _split_call(function, call, function.data_layout)


_EH_RULES = rewrites_of(R_LOWER_RESUME, R_LOWER_TYPE_ID)


def _split_pad(function: MIFunction, pad: Block) -> None:
    """Expose the two registers the unwinder supplies. The dispatch to
    the shared handler then splits like any other aggregate transfer."""
    if len(pad.arguments) == 1:
        return
    value = pad.arguments[1]
    typ = g.value_type(value)
    if not isinstance(typ, StructType) or tuple(typ.contained_types) != (
        PointerType(0),
        IntegerType(32),
    ):
        raise RefusedInputError(
            f"@{function.name}: unsupported landing pad {type_text(typ)}"
        )
    (edge,) = pad.ins
    parts = []
    for member in typ.contained_types:
        part = LLVMValueType(member)
        parts.append(pad.add_argument(part))
        (placeholder,) = build_values(
            edge.source, ARBITRARY, (part,), (), ArbitraryProperties()
        )
        edge.add_operand(placeholder)
    replace_uses_with(value, _put_together(pad, typ, parts, function.data_layout))
    old = g.operation(edge.operands[1].value)
    remove_block_argument(value)
    if not old.results[0].uses:
        invalidate_operation(old)


def _prepare_pads(function: MIFunction) -> None:
    """Rebuild aggregate results only after a successful invoke. Its
    normal edge can also pass the result to a phi in a shared successor."""
    apply_rewrites(_EH_RULES, RewriteContext(function), fixpoint=False)
    normal = []
    for pad in function.blocks:
        if not is_landing_pad(pad):
            continue
        _split_pad(function, pad)
        block = pad.ins[0].source
        typ = g.call_properties(block.terminator()).function_type.return_type
        edge = block.outs[0]
        if _splits(typ) and (len(edge.dest.ins) != 1 or len(edge.operands) != 1):
            normal.append(edge)
    for continuation in split_edges(function, normal):
        operand = continuation.outs[0].operands[0]
        continuation.ins[0].add_operand(operand.value)
        operand.set(continuation.add_argument(type_state))
        build(continuation, I_Br, (), BranchProperties())


def _va_arg_parts(name: str, typ: Type) -> list[Type] | None:
    """The parts `va_arg` reads for `typ` where it is no scalar: a D or Q
    vector, an i128 or a vector that is promoted or split, as llc reads
    them; None for the rest. llc fails on a widened or lane by lane vector
    and on an aggregate, which Clang expands itself."""
    breakdown = vector_breakdown(typ)
    if vector_part_bits(typ) or typ == _I128:
        return abi_parts(name, typ)
    if breakdown is not None and breakdown[0] in (Breakdown.PROMOTE, Breakdown.SPLIT):
        return abi_parts(name, typ)
    return None


def _address(block: Block, base: Value, offset: int) -> Value:
    function = function_of(block)
    return build_value(
        block,
        I_GetElementPtr,
        PointerType(0),
        (base, build_iconst(function, _I64, offset)),
        GetElementPtrProperties(source_element_type=IntegerType(8)),
    )


def _expand_va_arg(function: MIFunction, op: Operation, layout: DataLayout) -> None:
    """Read a `va_arg` of a vector or an i128 from the stack cursor in the
    first word of the list, as llc on Linux and Darwin: each part takes
    eight bytes, a Q part or an i128 sixteen at sixteen, the cursor
    aligned first; the cursor moves past them. The parts are put together
    as where an argument arrives."""
    (value,) = [r for r in op.results if r.type is not type_state]
    typ = g.value_type(value)
    parts = _va_arg_parts(function.name, typ)
    if parts is None:
        return
    block = op.block
    list_pointer, state = op.operands[0].value, input_state(op)
    cursor, state = build_values(
        block,
        I_Load,
        (LLVMValueType(PointerType(0)), type_state),
        (list_pointer, state),
        LoadProperties(align=8),
    )
    if typ == _I128 or any(register_part_bits(p) == 128 for p in parts):
        address = build_value(block, I_PtrToInt, _I64, (cursor,), CastProperties())
        address = build_value(
            block,
            I_Add,
            _I64,
            (address, build_iconst(function, _I64, 15)),
            BinOpProperties(),
        )
        address = build_value(
            block,
            I_And,
            _I64,
            (address, build_iconst(function, _I64, -16)),
            BinOpProperties(),
        )
        cursor = build_value(
            block, I_IntToPtr, PointerType(0), (address,), CastProperties()
        )
    loaded = []
    offset = 0
    for part in parts:
        size = 16 if is_register_part(part) and register_part_bits(part) == 128 else 8
        part_value, state = build_values(
            block,
            I_Load,
            (LLVMValueType(part), type_state),
            (_address(block, cursor, offset), state),
            LoadProperties(align=size),
        )
        loaded.append(part_value)
        offset += size
    (state,) = build_values(
        block,
        I_Store,
        (type_state,),
        (_address(block, cursor, offset), list_pointer, state),
        StoreProperties(align=8),
    )
    whole = _put_together(block, typ, loaded, layout)
    inherit_value_name(value, whole)
    replace_uses_with(value, whole)
    replace_uses_with(state_result(op), state)
    invalidate_operation(op)


def split_aarch64_boundaries(function: MIFunction) -> None:
    """Give the entry, the exit and the calls of `function` one value for
    each register or stack slot of a value AAPCS64 passes in several; a
    result for which X0 through X7 do not suffice goes through memory
    (`returns_in_memory()`)."""
    layout = function.data_layout
    if any(is_landing_pad(block) for block in function.blocks):
        _prepare_pads(function)
    _demote_result(function, layout)
    _split_entry(function, layout)
    _split_exit(function, layout)
    for block in function.blocks:
        for operation in list(block.operations):
            if operation.name is I_Invoke:
                typ = g.call_properties(operation).function_type.return_type
                if returns_twice(operation) and _splits(typ):
                    raise RefusedInputError(
                        f"@{function.name}: unsupported returns_twice result "
                        f"{type_text(typ)}"
                    )
            if operation.name in (I_Call, I_Invoke):
                _demote_call(function, operation, layout)
    for block in function.blocks:
        for operation in list(block.operations):
            if operation.name in (I_Call, I_Invoke):
                _split_call(function, operation, layout)
            elif operation.name is I_VAArg:
                _expand_va_arg(function, operation, layout)
