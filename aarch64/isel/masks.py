"""Compare into full-width NEON lanes and blend on their bits."""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from isel import matchers as g
from isel.generic_build import (
    build_constant,
    build_iconst,
    build_splat,
    build_value,
    function_of,
)
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    I_And,
    I_BitCast,
    I_BuiltinCall,
    I_Constant,
    I_ExtractElement,
    I_FCmp,
    I_ICmp,
    I_InsertElement,
    I_IntToPtr,
    I_Or,
    I_PtrToInt,
    I_Select,
    I_SExt,
    I_Shl,
    I_Store,
    I_Trunc,
    I_Xor,
    I_ZExt,
    SelectProperties,
)
from isel.rewrite_utils import replace_pure
from isel.simplify.casts import fold_cast
from isel.simplify.floating import fp_matches
from isel.simplify.predicates import swapped
from isel.vector_legalize import expand_vector_operations
from isel.vector_masks import MaskTarget, lower_vector_masks
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantVector,
)
from llvm_ir.float_format import FloatClass, FloatValue
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, PointerType, VectorType
from mir.mifunction import MIFunction

from ..instruction_lists import VECTOR_ALU
from .boundary import float_bits
from .context import Context, _instruction
from .mask_bits import read_bits
from .vector_legalize import NEON, doubleword_minmax, float_lane
from .vectors import _bits, literal, vector_width


class NeonMasks(MaskTarget):
    __slots__ = ()

    def compare_width(self, compare: Operation) -> int | None:
        typ = g.value_type(compare.operands[0].value)
        if not isinstance(typ, VectorType) or typ.scalable:
            return None
        if compare.name is I_FCmp:
            return float_lane(typ) or None
        if (
            isinstance(typ.element_type, PointerType)
            and typ.element_type.address_space_id == 0
        ):
            # Addresses compare as doublewords, split into pairs.
            return 64
        # Legalization splits or pads the compare with its mask reader.
        lane = typ.element_type
        if (
            compare.name is I_ICmp
            and isinstance(lane, IntegerType)
            and lane.bits in (8, 16, 32, 64)
        ):
            return lane.bits
        return None

    def read_mask_bits(self, user: Operation, lanes: Value) -> Value:
        return read_bits(user, lanes)

    def movmsk(self, width: int) -> tuple[str, VectorType] | None:
        return None


_MASKS = NeonMasks()


def _not_nan(value: FloatValue) -> bool:
    return value.float_class is not FloatClass.NAN


def _prepare_float_mask(test: Operation) -> None:
    """Expose a self-compare before constants enter the pool. If only
    blends read an unordered comparison, reverse their arms together
    before mask lowering splits them into logic on integer lanes."""
    props = test.props(CompareProperties)
    if props.pred in (Predicate.ORD, Predicate.UNO):
        lhs, rhs = test.operands
        if lhs.value is not rhs.value:
            if fp_matches(rhs.value, _not_nan):
                rhs.set(lhs.value)
            elif fp_matches(lhs.value, _not_nan):
                lhs.set(rhs.value)
        if lhs.value is rhs.value:
            props.pred = Predicate.OEQ if props.pred is Predicate.ORD else Predicate.UNE
    ordered = _UNORDERED.get(props.pred)
    if ordered is None:
        return
    selects = []
    for use in test.results[0].uses:
        if (
            not isinstance(use, OpOperand)
            or use.owner.name is not I_Select
            or use.number != 0
        ):
            return
        selects.append(use.owner)
    props.pred = ordered
    for user in selects:
        _, a, b = user.operands
        first = a.value
        a.set(b.value)
        b.set(first)


def _select_addresses(op: Operation) -> None:
    """Choose between vectors of addresses as doublewords: the shared mask
    pass blends integer and floating lanes only."""
    typ = g.value_type(op.results[0])
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or not isinstance(typ.element_type, PointerType)
        or typ.element_type.address_space_id != 0
        or not isinstance(g.value_type(op.operands[0].value), VectorType)
    ):
        return
    block = op.block
    integer = VectorType(IntegerType(64), typ.num_elements)
    a, b = (
        build_value(block, I_PtrToInt, integer, [operand.value], CastProperties())
        for operand in op.operands[1:3]
    )
    chosen = build_value(
        block,
        I_Select,
        integer,
        [op.operands[0].value, a, b],
        op.props(SelectProperties),
    )
    replace_pure(op, build_value(block, I_IntToPtr, typ, [chosen], CastProperties()))


def _is_mask(value: Value) -> bool:
    typ = g.value_type(value)
    return (
        isinstance(typ, VectorType)
        and not typ.scalable
        and typ.element_type == IntegerType(1)
    )


def _fold_mask_cast(op: Operation) -> bool:
    """Make an extension of a constant mask, such as the boundary's of a
    returned one, the constant of its result type."""
    source = op.operands[0].value
    if not (g.matches(source, I_Constant) and _is_mask(source)):
        return False
    payload = g.payload(source)
    if not isinstance(payload, Constant):
        return False
    folded = fold_cast(op.name, payload, g.value_type(op.results[0]))
    if folded is None:
        return False
    replace_pure(op, build_constant(function_of(op), folded))
    return True


# How a reduction combines the lanes of a mask.
_MASK_REDUCTIONS = {"and": all, "or": any, "xor": lambda lanes: sum(lanes) % 2 == 1}


def _fold_mask_reduction(op: Operation) -> bool:
    """Make an and, or or xor reduction of a constant mask, such as a
    compare that mask lowering folded, the constant of its result."""
    if op.name is not I_BuiltinCall:
        return False
    parts = op.props(BuiltinCallProperties).callee_name.split(".")
    if parts[:3] != ["llvm", "vector", "reduce"] or len(op.operands) < 1:
        return False
    combine = _MASK_REDUCTIONS.get(parts[3])
    arguments = g.call_arguments(op)
    if combine is None or len(arguments) != 1:
        return False
    source = arguments[0]
    if not (g.matches(source, I_Constant) and _is_mask(source)):
        return False
    payload = g.payload(source)
    if isinstance(payload, ConstantAggregateZero):
        lanes = [False]
    elif isinstance(payload, ConstantVector) and all(
        isinstance(lane, ConstantInt) for lane in payload.operands
    ):
        lanes = [bool(lane.value) for lane in payload.operands]  # ty: ignore[unresolved-attribute]
    else:
        return False
    result = build_iconst(function_of(op), IntegerType(1), int(combine(lanes)))
    replace_pure(op, result)
    return True


def _truncate_to_mask(op: Operation) -> bool:
    """A truncation of integer lanes to i1 as a compare of their low bit,
    shifted to the sign, with zero, as llc's SHL and CMLT: the mask pass
    then takes it."""
    value = op.operands[0].value
    src, dst = g.value_type(value), g.value_type(op.results[0])
    if (
        not isinstance(src, VectorType)
        or not isinstance(dst, VectorType)
        or dst.element_type != IntegerType(1)
        or not isinstance(src.element_type, IntegerType)
    ):
        return False
    function = function_of(op)
    high = build_value(
        op.block,
        I_Shl,
        src,
        [value, build_splat(function, src, src.element_type.bits - 1)],
        BinOpProperties(),
    )
    test = build_value(
        op.block,
        I_ICmp,
        dst,
        [high, build_splat(function, src, 0)],
        CompareProperties(pred=Predicate.SLT),
    )
    replace_pure(op, test)
    return True


def _store_mask_bits(op: Operation) -> bool:
    """A store of a mask as one of its bits, an integer of as many: memory
    holds the lanes packed, which the bitcast of a mask gathers, as llc."""
    value = op.operands[0].value
    typ = g.value_type(value)
    if not _is_mask(value) or not isinstance(typ, VectorType):
        return False
    bits = build_value(
        op.block, I_BitCast, IntegerType(typ.num_elements), [value], CastProperties()
    )
    op.operands[0].set(bits)
    return True


def lower_masks(function: MIFunction) -> None:
    found = False
    expand = False
    for block in function:
        for op in list(block):
            if op.name is I_Trunc and _truncate_to_mask(op):
                found = True
                continue
            if op.name is I_Store and _store_mask_bits(op):
                continue
            if op.name is I_Select:
                _select_addresses(op)
                continue
            if op.name in (I_ZExt, I_SExt) and _fold_mask_cast(op):
                continue
            if _fold_mask_reduction(op):
                continue
            if op.name in (I_ICmp, I_FCmp) and _MASKS.compare_width(op):
                found = True
                if op.name is I_FCmp:
                    _prepare_float_mask(op)
            elif (
                op.name in (I_InsertElement, I_Constant) and _is_mask(op.results[0])
            ) and op.results[0].uses:
                # A mask made of scalar booleans or constant has no compare
                # of lanes.
                found = True
            elif doubleword_minmax(op):
                expand = True
    if expand:
        # No NEON integer min/max of doublewords. Let the mask pass see
        # the compare and select before legalization breaks them up.
        expand_vector_operations(function, NEON)
    if found or expand:
        lower_vector_masks(function, _MASKS)
        # The shared pass leaves a compare used only by extracts for
        # lane-wise legalization. NEON can read its lanes directly.
        for block in function:
            for op in list(block):
                if op.name is not I_ExtractElement:
                    continue
                value = op.operands[0].value
                if (
                    not g.matches(value, I_ICmp, I_FCmp)
                    or g.int_constant(op.operands[1].value) is None
                ):
                    continue
                test = g.operation(value)
                if width := _MASKS.compare_width(test):
                    typ = _mask_type(test, width)
                    lanes = build_value(block, I_SExt, typ, [value], CastProperties())
                    replace_pure(op, read_bits(op, lanes))


def _mask_type(test: Operation, width: int) -> VectorType:
    typ = g.value_type(test.operands[0].value)
    assert isinstance(typ, VectorType)
    return VectorType(IntegerType(width), typ.num_elements)


def mask_compare(op: Operation) -> bool:
    """An i1 vector has no register of its own. Every reader must
    consume the whole integer mask from a single comparison."""
    if op.name not in (I_ICmp, I_FCmp) or not (width := _MASKS.compare_width(op)):
        return False
    typ = _mask_type(op, width)
    return all(
        isinstance(use, OpOperand)
        and use.owner.name is I_SExt
        and g.value_type(use.owner.results[0]) == typ
        for use in op.results[0].uses
    )


_COMPARE = {
    Predicate.EQ: "cmeq",
    Predicate.NE: "cmeq",
    Predicate.SGE: "cmge",
    Predicate.SGT: "cmgt",
    Predicate.UGE: "cmhs",
    Predicate.UGT: "cmhi",
}


def compare(ctx: Context, op: Operation) -> Value:
    test = g.operation(op.operands[0].value)
    lhs, rhs = g.data_inputs(test)
    width = _MASKS.compare_width(test)
    assert width is not None
    size = vector_width(lhs)
    pred = test.props(CompareProperties).pred
    if test.name is I_FCmp:
        return _float_mask(ctx, lhs, rhs, pred, size, width)
    if _zero_vector(lhs):
        lhs, rhs, pred = rhs, lhs, swapped(pred)
    if _zero_vector(rhs):
        # The forms with #0, and CMTST of the value with itself for a
        # nonzero lane, as llc's.
        if name := _ZERO_COMPARE.get(pred):
            return _instruction(ctx, VECTOR_ALU[f"{name}0", size, width], lhs)
        if pred in (Predicate.NE, Predicate.UGT):
            return _instruction(ctx, VECTOR_ALU["cmtst", size, width], lhs, lhs)
    if pred not in _COMPARE:
        lhs, rhs, pred = rhs, lhs, swapped(pred)
    result = _instruction(ctx, VECTOR_ALU[_COMPARE[pred], size, width], lhs, rhs)
    if pred is Predicate.NE:
        return _instruction(ctx, VECTOR_ALU["not", size, 8], result)
    return result


_ZERO_COMPARE = {
    Predicate.EQ: "cmeq",
    Predicate.ULE: "cmeq",
    Predicate.SGT: "cmgt",
    Predicate.SGE: "cmge",
    Predicate.SLT: "cmlt",
    Predicate.SLE: "cmle",
}
# The predicate with the operands swapped, for a zero on the left.
_MIRRORED = {"fcmeq": "fcmeq", "fcmge": "fcmle", "fcmgt": "fcmlt"}


def _zero_vector(value: Value) -> bool:
    """Whether `value` is a constant vector of zeros; for float lanes either
    zero, which compares as the other does; null for pointer lanes, also
    split as the inttoptr of zeros."""
    if g.matches(value, I_IntToPtr):
        value = g.operation(value).operands[0].value
    if not g.matches(value, I_Constant):
        return False
    payload = g.payload(value)
    if isinstance(payload, ConstantAggregateZero):
        return True
    if not isinstance(payload, ConstantVector):
        return False
    for lane in payload.operands:
        if isinstance(lane, ConstantPointerNull):
            continue
        if isinstance(lane, ConstantInt):
            if lane.value:
                return False
        elif isinstance(lane, ConstantFP):
            if lane.bits & ~(1 << (float_bits(lane.type) - 1)):
                return False
        else:
            return False
    return True


def _float_compare(
    ctx: Context, name: str, lhs: Value, rhs: Value, size: int, bits: int
) -> Value:
    """FCMEQ, FCMGE or FCMGT, with #0.0 where an operand is zero."""
    if _zero_vector(rhs):
        return _instruction(ctx, VECTOR_ALU[f"{name}0", size, bits], lhs)
    if _zero_vector(lhs):
        return _instruction(ctx, VECTOR_ALU[f"{_MIRRORED[name]}0", size, bits], rhs)
    return _instruction(ctx, VECTOR_ALU[name, size, bits], lhs, rhs)


_UNORDERED = {
    Predicate.UNE: Predicate.OEQ,
    Predicate.UEQ: Predicate.ONE,
    Predicate.ULT: Predicate.OGE,
    Predicate.ULE: Predicate.OGT,
    Predicate.UGT: Predicate.OLE,
    Predicate.UGE: Predicate.OLT,
    Predicate.UNO: Predicate.ORD,
}


def _float_mask(
    ctx: Context, lhs: Value, rhs: Value, pred: Predicate, size: int, bits: int
) -> Value:
    """NEON gives ordered masks. Complement the opposite ordered
    predicate for an unordered relation, including pairs with NaNs."""
    if pred in (Predicate.FCMP_FALSE, Predicate.FCMP_TRUE):
        return literal(ctx, (1 << size) - 1 if pred is Predicate.FCMP_TRUE else 0, size)
    ordered = _UNORDERED.get(pred, pred)
    if ordered in (Predicate.ORD, Predicate.ONE):
        # Ordered means a >= b or b > a. For ordered inequality
        # exclude equality from the first comparison as well.
        first = "fcmge" if ordered is Predicate.ORD else "fcmgt"
        a = _float_compare(ctx, first, lhs, rhs, size, bits)
        b = _float_compare(ctx, "fcmgt", rhs, lhs, size, bits)
        result = _instruction(ctx, VECTOR_ALU["orr", size, 8], a, b)
    else:
        if ordered in (Predicate.OLT, Predicate.OLE):
            lhs, rhs = rhs, lhs
        if ordered is Predicate.OEQ:
            name = "fcmeq"
        elif ordered in (Predicate.OGE, Predicate.OLE):
            name = "fcmge"
        else:
            name = "fcmgt"
        result = _float_compare(ctx, name, lhs, rhs, size, bits)
    if ordered is not pred:
        return _instruction(ctx, VECTOR_ALU["not", size, 8], result)
    return result


def blend(ctx: Context, op: Operation) -> Value | None:
    """The shared mask lowering emits (mask & a) | (~mask & b). Choose
    a dying input for the tied operand when the mask has other readers."""
    if op.name is not I_Or:
        return None
    lhs, rhs = g.data_inputs(op)
    size = vector_width(lhs)
    if not (g.matches(lhs, I_And) and g.matches(rhs, I_And)):
        return None
    for direct, inverted in ((lhs, rhs), (rhs, lhs)):
        x, y = g.data_inputs(g.operation(direct))
        for index, other in enumerate(g.data_inputs(g.operation(inverted))):
            if not g.matches(other, I_Xor):
                continue
            source, ones = g.data_inputs(g.operation(other))
            if not g.matches(ones, I_Constant):
                source, ones = ones, source
            if (
                source not in (x, y)
                or not g.matches(ones, I_Constant)
                or _bits(ctx.source, ones) != (1 << size) - 1
            ):
                continue
            a = y if x is source else x
            b = g.input_value(inverted, 1 - index)
            return _blend(ctx, source, a, b, size)
    return None


def _blend(ctx: Context, mask: Value, a: Value, b: Value, size: int) -> Value:
    if len(mask.uses) > 2:
        if len(a.uses) == 1:
            return _instruction(ctx, VECTOR_ALU["bif", size, 8], a, b, mask)
        if len(b.uses) == 1:
            return _instruction(ctx, VECTOR_ALU["bit", size, 8], b, a, mask)
    return _instruction(ctx, VECTOR_ALU["bsl", size, 8], mask, a, b)
