"""vectors.md: the rules of `insertelement`, `extractelement`,
`shufflevector` and the generic vector intrinsics.

LLVM 23's simplifyInsertElementInst, simplifyExtractElementInst,
simplifyShuffleVectorInst with foldIdentityShuffles, the constant folding
of the three instructions, VectorUtils' getSplatValue, isSplatValue and
findScalarElement, and the vector intrinsic cases of simplifyIntrinsic
(`simplify_vector_call()`). Where LLVM's fold is not sound, the rule is
narrowed: an undef index is out of range only if its type can hold an
out-of-range value, a shuffle of a splat with an undef operand needs the
splat not to be poison, and so does `vector.insert` of a subvector into
undef.
"""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import Operation
from isel import generic_ops as ops
from isel.generic_analysis.known_bits import known_bits
from isel.generic_ops import (
    I_Add,
    I_And,
    I_AShr,
    I_ExtractElement,
    I_ExtractValue,
    I_FAdd,
    I_FDiv,
    I_FMul,
    I_FRem,
    I_FSub,
    I_InsertElement,
    I_LShr,
    I_Mul,
    I_Or,
    I_SDiv,
    I_Select,
    I_Shl,
    I_ShuffleVector,
    I_SRem,
    I_Sub,
    I_UDiv,
    I_URem,
    I_Xor,
)
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantInt,
    ConstantSplat,
    PoisonValue,
    UndefValue,
)
from llvm_ir.function import Function
from llvm_ir.types import IntegerType, VectorType
from llvm_ir.types import Type as LLVMType

from .constant_range import constant_range
from .context import (
    Simplified,
    SimplifyContext,
    Term,
    as_constant,
    constant_elements,
    int_lanes,
    intrinsic,
    is_zero,
    null_of,
    producer,
    same,
    term_type,
    undef,
    vector_constant,
)
from .poison import guaranteed_not_poison

# isSplatValue looks through these, and select (MaxAnalysisRecursionDepth).
_BINARY = frozenset(
    (
        I_Add,
        I_Sub,
        I_Mul,
        I_UDiv,
        I_SDiv,
        I_URem,
        I_SRem,
        I_Shl,
        I_LShr,
        I_AShr,
        I_And,
        I_Or,
        I_Xor,
        I_FAdd,
        I_FSub,
        I_FMul,
        I_FDiv,
        I_FRem,
    )
)
_SPLAT_DEPTH = 6


# Constants


def _is_null(constant: Constant) -> bool:
    if isinstance(constant, UndefValue):
        return False
    null = null_of(constant.type)
    return null is not None and same(constant, null)


def element_of(constant: Constant, index: int) -> Constant | None:
    """Constant::getAggregateElement of a vector constant."""
    typ = constant.type
    if not isinstance(typ, VectorType):
        return None
    if isinstance(constant, UndefValue):
        kind = PoisonValue if isinstance(constant, PoisonValue) else UndefValue
        return kind(type=typ.element_type)
    if isinstance(constant, ConstantAggregateZero):
        return null_of(typ.element_type)
    if isinstance(constant, ConstantSplat):
        value = constant.operands[0]
        return value if isinstance(value, Constant) else None
    lanes = constant_elements(constant)
    if lanes is None or not 0 <= index < len(lanes):
        return None
    return lanes[index]


def splat_constant(constant: Constant) -> Constant | None:
    """Constant::getSplatValue without poison lanes."""
    typ = constant.type
    if not isinstance(typ, VectorType):
        return None
    if isinstance(constant, ConstantAggregateZero):
        return null_of(typ.element_type)
    if isinstance(constant, ConstantSplat):
        return element_of(constant, 0)
    if isinstance(constant, UndefValue):
        return None
    lanes = constant_elements(constant)
    if not lanes or not all(same(lane, lanes[0]) for lane in lanes):
        return None
    return lanes[0]


def _splat_of(typ: VectorType, element: Constant) -> Constant:
    """ConstantVector::getSplat."""
    if not typ.scalable:
        return vector_constant([element] * typ.num_elements, typ)
    if isinstance(element, PoisonValue):
        return PoisonValue(type=typ)
    if isinstance(element, UndefValue):
        return UndefValue(type=typ)
    if _is_null(element):
        return ConstantAggregateZero(type=typ)
    return ConstantSplat(typ, operands=[element])


def _index(term: Term) -> int | None:
    """The unsigned value of a constant integer index."""
    constant = as_constant(term)
    if not isinstance(constant, ConstantInt):
        return None
    lanes = int_lanes(constant)
    return None if lanes is None or not isinstance(lanes[0], int) else lanes[0]


def _vscale_max(ctx: SimplifyContext) -> int | None:
    """The upper bound of the function's `vscale_range`, if it has one."""
    function = ctx.source
    if not isinstance(function, Function):
        return None
    attributes = [
        *function.attributes,
        *(a for group in function.attribute_groups for a in group.attributes),
    ]
    for attribute in attributes:
        if attribute.name == "vscale_range" and isinstance(attribute.argument, str):
            parts = [part.strip() for part in attribute.argument.split(",")]
            bound = parts[-1] if len(parts) > 1 else parts[0]
            value = int(bound) if bound.isdigit() else 0
            return value or None
    return None


def _undef_index_out_of_range(
    ctx: SimplifyContext, vector: VectorType, index: Term
) -> bool:
    """Whether an undef `index` can be chosen out of range: its type holds
    a value past the last lane. LLVM assumes so whatever the type."""
    typ = term_type(index)
    if not isinstance(typ, IntegerType):
        return False
    lanes = vector.num_elements
    if vector.scalable:
        maximum = _vscale_max(ctx)
        if maximum is None:
            # A vector has fewer than 2**32 lanes.
            return typ.bits >= 32
        lanes *= maximum
    return 1 << typ.bits > lanes


# insertelement


def _fold_insert(
    ctx: SimplifyContext, vector: Constant, value: Constant, index: Constant
) -> Simplified | None:
    """ConstantFoldInsertElementInstruction."""
    typ = vector.type
    assert isinstance(typ, VectorType)
    if isinstance(index, UndefValue):
        if _undef_index_out_of_range(ctx, typ, index):
            return PoisonValue(type=typ)
        return None
    if isinstance(vector, ConstantAggregateZero) and _is_null(value):
        return vector
    position = _index(index)
    if position is None or typ.scalable:
        return None
    if position >= typ.num_elements:
        return PoisonValue(type=typ)
    lanes = []
    for lane in range(typ.num_elements):
        element = value if lane == position else element_of(vector, lane)
        if element is None:
            return None
        lanes.append(element)
    return vector_constant(lanes, typ)


def simplify_insertelement(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    _properties: object,
) -> Simplified | None:
    """insertelt.*: simplifyInsertElementInst."""
    vector, value, index = operands[0], operands[1], operands[2]
    if not isinstance(typ, VectorType):
        return None
    vector_c, value_c, index_c = (
        as_constant(vector),
        as_constant(value),
        as_constant(index),
    )
    # insertelt.constant
    if vector_c is not None and value_c is not None and index_c is not None:
        return _fold_insert(ctx, vector_c, value_c, index_c)
    # insertelt.invalid-index
    position = _index(index)
    if position is not None and not typ.scalable and position >= typ.num_elements:
        return PoisonValue(type=typ)
    if undef(ctx, index) and _undef_index_out_of_range(ctx, typ, index):
        return PoisonValue(type=typ)
    # insertelt.identity
    if isinstance(value_c, PoisonValue) or (
        undef(ctx, value) and guaranteed_not_poison(vector)
    ):
        return vector
    if vector_c is not None and value_c is not None:
        splat = splat_constant(vector_c)
        if splat is not None and same(splat, value_c):
            return vector
    # insertelt.extract-roundtrip
    extract = producer(value, I_ExtractElement)
    if (
        extract is not None
        and same(extract.operands[0].value, vector)
        and same(extract.operands[1].value, index)
    ):
        return vector
    return None


# extractelement


def splat_value(term: Term) -> Term | None:
    """getSplatValue: the scalar of a constant splat, or of a broadcast of
    lane zero."""
    constant = as_constant(term)
    if constant is not None:
        return splat_constant(constant)
    shuffle = producer(term, I_ShuffleVector)
    if shuffle is None:
        return None
    mask = _mask(shuffle)
    if mask is None or not all(lane in (0, -1) for lane in mask):
        return None
    insert = producer(shuffle.operands[0].value, I_InsertElement)
    if insert is None or _index(insert.operands[2].value) != 0:
        return None
    return insert.operands[1].value


def find_scalar_element(term: Term, lane: int) -> Term | None:
    """findScalarElement."""
    while True:
        typ = term_type(term)
        if not isinstance(typ, VectorType):
            return None
        if not typ.scalable and lane >= typ.num_elements:
            return PoisonValue(type=typ.element_type)
        constant = as_constant(term)
        if constant is not None:
            return element_of(constant, lane)
        insert = producer(term, I_InsertElement)
        if insert is not None:
            position = _index(insert.operands[2].value)
            if position is None:
                return None
            if position == lane:
                return insert.operands[1].value
            if insert.operands[0].value is term:
                return None
            term = insert.operands[0].value
            continue
        shuffle = producer(term, I_ShuffleVector)
        if shuffle is not None and not typ.scalable:
            source_type = term_type(shuffle.operands[0].value)
            mask = _mask(shuffle)
            if not isinstance(source_type, VectorType) or mask is None:
                return None
            selected = mask[lane]
            if selected < 0:
                return PoisonValue(type=typ.element_type)
            width = source_type.num_elements
            if selected < width:
                term, lane = shuffle.operands[0].value, selected
            else:
                term, lane = shuffle.operands[1].value, selected - width
            continue
        addition = producer(term, I_Add)
        if addition is not None:
            addend = as_constant(addition.operands[1].value)
            element = None if addend is None else element_of(addend, lane)
            if element is not None and _is_null(element):
                term = addition.operands[0].value
                continue
        if typ.scalable and lane < typ.num_elements:
            return splat_value(term)
        return None


def _fold_extract(
    ctx: SimplifyContext, vector: Constant, index: Constant
) -> Simplified | None:
    """ConstantFoldExtractElementInstruction."""
    typ = vector.type
    assert isinstance(typ, VectorType)
    if isinstance(vector, PoisonValue) or (
        isinstance(index, UndefValue) and _undef_index_out_of_range(ctx, typ, index)
    ):
        return PoisonValue(type=typ.element_type)
    if isinstance(vector, UndefValue):
        return UndefValue(type=typ.element_type)
    position = _index(index)
    if position is None:
        return None
    if not typ.scalable:
        if position >= typ.num_elements:
            return PoisonValue(type=typ.element_type)
        return element_of(vector, position)
    if position < typ.num_elements and isinstance(vector, ConstantAggregateZero):
        return null_of(typ.element_type)
    return None


def simplify_extractelement(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    _typ: LLVMType,
    _properties: object,
) -> Simplified | None:
    """extractelt.*: simplifyExtractElementInst."""
    vector, index = operands[0], operands[1]
    typ = term_type(vector)
    if not isinstance(typ, VectorType):
        return None
    vector_c, index_c = as_constant(vector), as_constant(index)
    if vector_c is not None:
        # extractelt.constant
        if index_c is not None:
            return _fold_extract(ctx, vector_c, index_c)
        if undef(ctx, vector):
            return UndefValue(type=typ.element_type)
    # extractelt.invalid-index
    if undef(ctx, index) and _undef_index_out_of_range(ctx, typ, index):
        return PoisonValue(type=typ.element_type)
    position = _index(index)
    if position is not None:
        if not typ.scalable and position >= typ.num_elements:
            return PoisonValue(type=typ.element_type)
        # extractelt.splat
        if position < typ.num_elements:
            splat = splat_value(vector)
            if splat is not None:
                return splat
        # extractelt.insert-chain, extractelt.scalar-tracking
        return find_scalar_element(vector, position)
    insert = producer(vector, I_InsertElement)
    if insert is not None and same(insert.operands[2].value, index):
        return insert.operands[1].value
    return splat_value(vector)


# shufflevector


def _mask_lanes(mask: Term, count: int) -> list[int] | None:
    """The lanes of a shuffle mask constant, -1 for poison and undef."""
    constant = as_constant(mask)
    if constant is None:
        return None
    if isinstance(constant, UndefValue):
        return [-1] * count
    if isinstance(constant, ConstantAggregateZero):
        return [0] * count
    lanes = int_lanes(constant)
    if lanes is None:
        return None
    return [lane if isinstance(lane, int) else -1 for lane in lanes]


def _mask(shuffle: Operation) -> list[int] | None:
    typ = term_type(shuffle.results[0])
    if not isinstance(typ, VectorType):
        return None
    return _mask_lanes(shuffle.operands[2].value, typ.num_elements)


def _fold_shuffle(
    first: Constant, second: Constant, mask: Sequence[int], typ: VectorType
) -> Constant | None:
    """ConstantFoldShuffleVectorInstruction."""
    if all(lane == -1 for lane in mask):
        return PoisonValue(type=typ)
    source = first.type
    assert isinstance(source, VectorType)
    if all(lane == 0 for lane in mask):
        element = element_of(first, 0) if not source.scalable else None
        if source.scalable:
            if isinstance(first, UndefValue):
                element = element_of(first, 0)
            elif isinstance(first, ConstantAggregateZero):
                element = null_of(source.element_type)
        if element is not None:
            return _splat_of(typ, element)
    if source.scalable:
        return None
    width = source.num_elements
    lanes: list[Constant] = []
    for lane in mask:
        if lane == -1 or lane >= 2 * width:
            lanes.append(UndefValue(type=source.element_type))
            continue
        element = (
            element_of(first, lane)
            if lane < width
            else element_of(second, lane - width)
        )
        if element is None:
            return None
        lanes.append(element)
    return vector_constant(lanes, typ)


# How many shuffles a lane is followed through. LLVM stops after three, its
# limit for recursion that branches; this walk does not. A part of a load
# that vector legalization widens in steps and slices off again for a store
# takes four and more.
_SHUFFLE_CHAIN = 8


def _identity_root(
    lane: int,
    first: Term,
    second: Term,
    selected: int,
    root: Term | None,
) -> Term | None:
    """foldIdentityShuffles: the root vector lane `lane` of the result comes
    from, at the same lane."""
    for _ in range(_SHUFFLE_CHAIN):
        if selected == -1:
            return None
        source_type = term_type(first)
        if not isinstance(source_type, VectorType):
            return None
        width = source_type.num_elements
        element, source = selected, first
        if selected >= width:
            element, source = selected - width, second
        shuffle = producer(source, I_ShuffleVector)
        if shuffle is not None:
            mask = _mask(shuffle)
            if mask is None:
                return None
            first, second = shuffle.operands[0].value, shuffle.operands[1].value
            selected = mask[element]
            continue
        if root is None:
            root = source
        if not same(root, source) or element != lane:
            return None
        return root
    return None


def simplify_shufflevector(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    _properties: object,
) -> Simplified | None:
    """shuffle.*: simplifyShuffleVectorInst."""
    first, second = operands[0], operands[1]
    source = term_type(first)
    if not isinstance(typ, VectorType) or not isinstance(source, VectorType):
        return None
    mask = _mask_lanes(operands[2], typ.num_elements)
    if mask is None:
        return None
    # shuffle.constant
    if all(lane == -1 for lane in mask):
        return PoisonValue(type=typ)
    scalable = source.scalable
    width = source.num_elements
    if not scalable:
        # Inputs the mask does not select are poison.
        if not any(0 <= lane < width for lane in mask):
            first = PoisonValue(type=source)
        if not any(lane >= width for lane in mask):
            second = PoisonValue(type=source)
    first_c, second_c = as_constant(first), as_constant(second)
    if first_c is not None and second_c is not None:
        return _fold_shuffle(first_c, second_c, mask, typ)
    if not scalable and first_c is not None:
        first, second = second, first
        mask = [
            -1 if lane < 0 else (lane + width if lane < width else lane - width)
            for lane in mask
        ]
    # shuffle.inserted-constant-splat
    insert = producer(first, I_InsertElement)
    if not scalable and insert is not None:
        inserted = as_constant(insert.operands[1].value)
        position = _index(insert.operands[2].value)
        if (
            inserted is not None
            and position is not None
            and all(lane in (position, -1) for lane in mask)
        ):
            lanes: list[Constant] = [
                PoisonValue(type=inserted.type) if lane == -1 else inserted
                for lane in mask
            ]
            return vector_constant(lanes, typ)
    # shuffle.existing-splat
    inner = producer(first, I_ShuffleVector)
    if inner is not None and undef(ctx, second) and typ == source:
        inner_mask = _mask(inner)
        if (
            inner_mask is not None
            and len(set(inner_mask)) == 1
            and _no_poison_for_undef(first, second, inner_mask)
        ):
            return first
    if scalable or -1 in mask:
        return None
    # shuffle.identity, shuffle.chain
    root: Term | None = None
    for lane, selected in enumerate(mask):
        root = _identity_root(lane, first, second, selected, root)
        if root is None or term_type(root) != typ:
            return None
    return root


def _no_poison_for_undef(splat: Term, other: Term, mask: Sequence[int]) -> bool:
    """Can the splat replace lanes selected from undef?

    The mask belongs to the inner splat. A defined scalar suffices only
    when the splat itself has no poison lanes. Poison lanes of the outer
    shuffle can always be refined to the corresponding splat lanes.
    """
    if isinstance(as_constant(other), PoisonValue) or guaranteed_not_poison(splat):
        return True
    scalar = splat_value(splat)
    return scalar is not None and -1 not in mask and guaranteed_not_poison(scalar)


# Intrinsics


def is_splat(term: Term, depth: int = 0) -> bool:
    """isSplatValue without a lane."""
    typ = term_type(term)
    constant = as_constant(term)
    if isinstance(typ, VectorType) and constant is not None:
        return isinstance(constant, UndefValue) or splat_constant(constant) is not None
    shuffle = producer(term, I_ShuffleVector)
    if shuffle is not None:
        mask = _mask(shuffle)
        return mask is not None and len(set(mask)) == 1
    if depth >= _SPLAT_DEPTH or isinstance(term, Constant):
        return False
    operation = term.owner
    if not isinstance(operation, Operation):
        return False
    if operation.name in _BINARY:
        operands = [operation.operands[0].value, operation.operands[1].value]
    elif operation.name is I_Select:
        operands = [operand.value for operand in operation.operands]
    else:
        return False
    return all(is_splat(operand, depth + 1) for operand in operands)


def _offset_bounds(ctx: SimplifyContext, term: Term) -> tuple[int, int] | None:
    """The unsigned minimum and maximum of an integer, from its constant
    range and known bits (computeConstantRangeIncludingKnownBits)."""
    typ = term_type(term)
    if not isinstance(typ, IntegerType):
        return None
    mask = (1 << typ.bits) - 1
    known_range = constant_range(ctx, term, False)
    low, high = known_range.unsigned_min(), known_range.unsigned_max()
    known = known_bits(term)
    if known is not None:
        low, high = max(low, known.one), min(high, ~known.zero & mask)
    return low, high


def _splice(
    ctx: SimplifyContext, name: str, arguments: Sequence[Term], typ: VectorType
) -> Simplified | None:
    """vector.splice."""
    first, second, offset = arguments[0], arguments[1], arguments[2]
    if name == "llvm.vector.splice.right":
        found = intrinsic(first)
        if (
            found is not None
            and found[0] == "llvm.vector.splice.left"
            and isinstance(as_constant(found[1][0]), PoisonValue)
            and isinstance(as_constant(second), PoisonValue)
            and same(found[1][2], offset)
            and term_type(found[1][1]) == typ
        ):
            return found[1][1]
    if undef(ctx, offset):
        return PoisonValue(type=typ)
    offset_type = term_type(offset)
    bounds = _offset_bounds(ctx, offset)
    if not isinstance(offset_type, IntegerType) or bounds is None:
        return None
    mask = (1 << offset_type.bits) - 1
    lanes = typ.num_elements
    if typ.scalable:
        maximum = _vscale_max(ctx)
        lanes = mask if maximum is None else min(lanes * maximum, mask)
    low, high = bounds
    if low > lanes:
        return PoisonValue(type=typ)
    if high == 0:
        return first if name == "llvm.vector.splice.left" else second
    return None


def _interleave(
    arguments: Sequence[Term], typ: LLVMType, factor: int
) -> Simplified | None:
    """vector.interleave."""
    if len(arguments) != factor:
        return None
    tuple_value: Term | None = None
    for position, argument in enumerate(arguments):
        extract = producer(argument, I_ExtractValue)
        if extract is None:
            return None
        indices = extract.props(ops.IndicesProperties).indices
        if not isinstance(indices, tuple | list) or list(indices) != [position]:
            return None
        source = extract.operands[0].value
        if tuple_value is None:
            tuple_value = source
        elif source is not tuple_value:
            return None
    found = None if tuple_value is None else intrinsic(tuple_value)
    if found is None or found[0] != f"llvm.vector.deinterleave{factor}":
        return None
    result = found[1][0]
    return result if term_type(result) == typ else None


def _active_lane_mask(
    ctx: SimplifyContext, arguments: Sequence[Term], typ: VectorType
) -> Simplified | None:
    """vector.active-lane-mask, with ConstantFoldCall for fixed masks."""
    begin, end = arguments[0], arguments[1]
    if is_zero(end):
        return _splat_of(typ, ConstantInt(type=typ.element_type, value=0))
    first, limit = _index(begin), _index(end)
    if not typ.scalable:
        if first is None or limit is None:
            return None
        lanes = [
            ConstantInt(
                type=typ.element_type, value=int((first + i) % (1 << 64) < limit)
            )
            for i in range(typ.num_elements)
        ]
        return vector_constant(lanes, typ)
    maximum = _vscale_max(ctx)
    if maximum is None or first != 0 or limit is None:
        return None
    if limit >= typ.num_elements * maximum:
        return _splat_of(typ, ConstantInt(type=typ.element_type, value=1))
    return None


VECTOR_INTRINSICS = frozenset(
    (
        "llvm.vector.reverse",
        "llvm.experimental.vp.reverse",
        "llvm.vector.extract",
        "llvm.vector.insert",
        "llvm.vector.splice.left",
        "llvm.vector.splice.right",
        "llvm.get.active.lane.mask",
        *(f"llvm.vector.interleave{factor}" for factor in range(2, 9)),
    )
)


def simplify_vector_call(
    ctx: SimplifyContext,
    name: str,
    arguments: Sequence[Term],
    typ: LLVMType,
) -> Simplified | None:
    """The vector intrinsics of simplifyIntrinsic."""
    if not isinstance(typ, VectorType) or not arguments:
        return None
    if name == "llvm.vector.reverse":
        # vector.reverse
        found = intrinsic(arguments[0])
        if found is not None and found[0] == name:
            return found[1][0]
        return arguments[0] if is_splat(arguments[0]) else None
    if name == "llvm.experimental.vp.reverse" and len(arguments) == 3:
        # vector.vp-reverse
        found = intrinsic(arguments[0])
        if found is not None and found[0] == name and same(found[1][2], arguments[2]):
            return found[1][0]
        return arguments[0] if is_splat(arguments[0]) else None
    if name == "llvm.vector.extract" and len(arguments) == 2:
        # vector.extract-roundtrip
        found = intrinsic(arguments[0])
        if (
            found is not None
            and found[0] == "llvm.vector.insert"
            and _index(found[1][2]) == 0
            and _index(arguments[1]) == 0
            and term_type(found[1][1]) == typ
        ):
            return found[1][1]
        return None
    if name == "llvm.vector.insert" and len(arguments) == 3:
        # vector.insert-roundtrip
        base, part, offset = arguments
        found = intrinsic(part)
        if found is None or found[0] != "llvm.vector.extract" or _index(offset) != 0:
            return None
        whole = found[1][0]
        if _index(found[1][1]) != 0 or term_type(whole) != typ:
            return None
        # The lanes of an undef base past the subvector must not become
        # poison.
        if same(base, whole) or isinstance(as_constant(base), PoisonValue):
            return whole
        if undef(ctx, base) and (
            term_type(part) == typ or guaranteed_not_poison(whole)
        ):
            return whole
        return None
    if name in ("llvm.vector.splice.left", "llvm.vector.splice.right"):
        return _splice(ctx, name, arguments, typ) if len(arguments) == 3 else None
    if name == "llvm.get.active.lane.mask" and len(arguments) == 2:
        return _active_lane_mask(ctx, arguments, typ)
    if name.startswith("llvm.vector.interleave"):
        return _interleave(
            arguments, typ, int(name.removeprefix("llvm.vector.interleave"))
        )
    return None
