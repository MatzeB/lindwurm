"""Lane transfers between NEON registers and scalar registers."""

from __future__ import annotations

from collections import Counter

from ir.ir import Operation, OpOperand, Value
from isel import matchers as g
from isel.generic_ops import (
    I_ExtractElement,
    I_InsertElement,
    I_SExt,
    I_ShuffleVector,
    I_Trunc,
)
from isel.isel import Forward
from llvm_ir.types import IntegerType, VectorType
from passes.refusal import RefusedInputError

from ..gen.instructions import I_FMOVXDr
from ..instruction_lists import LANE_FORMS, SMOV_FORMS, VECTOR_ALU
from .context import Context, _instruction
from .vector_legalize import float_lane, pointer_pair
from .vectors import (
    float_splat,
    literal,
    low_lane,
    narrowed_low,
    narrowing_mask,
    narrowing_shift,
    native_cast,
    uniform_constant,
    vector_width,
)


def shuffle_mask(value: Value) -> bool:
    """Mask constants have no register use and may have a non-native size."""
    return bool(value.uses) and all(
        isinstance(u, OpOperand) and u.owner.name is I_ShuffleVector and u.number == 2
        for u in value.uses
    )


def lane_bits(value: Value) -> int:
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    if bits := float_lane(typ):
        return bits
    if pointer_pair(typ):
        return 64
    assert isinstance(typ.element_type, IntegerType)
    return typ.element_type.bits


def _index(op: Operation, vector: Value) -> int:
    index = g.int_constant(op.operands[-1].value)
    if index is None:
        raise RefusedInputError("unsupported AArch64 variable vector lane")
    if not 0 <= index < vector_width(vector) // lane_bits(vector):
        return 0  # The result is poison.
    return index


def _dup(ctx: Context, size: int, bits: int, source: Value) -> Value:
    if bits == size:
        return _instruction(ctx, I_FMOVXDr, source)
    return _instruction(ctx, LANE_FORMS["dup", size, bits, 0], source)


def sign_extended_lane(ctx: Context, source: Value, width: int) -> Value | None:
    """SMOV for the sign extension of `source` to `width` bits where it is
    an integer lane taken out of a vector, as llc: also through further
    sign extensions, each value read only by the next. The extraction and
    the extensions between are left without readers."""
    while g.matches(source, I_SExt) and len(source.uses) == 1:
        (source,) = g.data_inputs(g.operation(source))
    if not g.matches(source, I_ExtractElement) or len(source.uses) != 1:
        return None
    op = g.operation(source)
    vector = op.operands[0].value
    typ = g.value_type(vector)
    if not isinstance(typ, VectorType) or not isinstance(typ.element_type, IntegerType):
        return None
    bits = typ.element_type.bits
    form = SMOV_FORMS.get((vector_width(vector), bits, width))
    if form is None or bits != g.integer_bits(source):
        return None
    if g.int_constant(op.operands[-1].value) is None:
        return None
    return _instruction(ctx, form, vector, idx=_index(op, vector))


def element(ctx: Context, op: Operation) -> Value | Forward:
    vector = op.operands[0].value
    size, bits = vector_width(vector), lane_bits(vector)
    index = _index(op, vector)
    typ = g.value_type(vector)
    assert isinstance(typ, VectorType)
    if float_lane(typ):
        if op.name is I_ExtractElement:
            if size == bits:
                return Forward(vector)
            if not index:
                return low_lane(ctx, vector, size, bits, extract=True)
            return _instruction(
                ctx, LANE_FORMS["mov", bits, bits, size], vector, idx=index
            )
        scalar = op.operands[1].value
        if size == bits:
            return Forward(scalar)
        source = low_lane(ctx, scalar, size, bits, extract=False)
        if g.is_undef_or_poison(vector) and not index:
            return source
        return _instruction(
            ctx, LANE_FORMS["ins", size, bits, size], vector, source, idx=index, idx2=0
        )
    if op.name is I_ExtractElement:
        return _instruction(ctx, LANE_FORMS["umov", size, bits, 0], vector, idx=index)
    scalar = op.operands[1].value
    if bits == size or g.is_undef_or_poison(vector):
        return _dup(ctx, size, bits, scalar)
    return _instruction(
        ctx, LANE_FORMS["ins", size, bits, 0], vector, scalar, idx=index
    )


def _reverse_bytes(
    ctx: Context, source: Value, size: int, defined: list[tuple[int, int]]
) -> Value | None:
    count = size // 8
    for group in (2, 4, 8):
        if all(k % count == (i ^ (group - 1)) for i, k in defined):
            return _instruction(ctx, VECTOR_ALU[f"rev{8 * group}", size, 8], source)
    if size == 128 and all(k % count == 15 - i for i, k in defined):
        halves = _instruction(ctx, VECTOR_ALU["rev64", 128, 8], source)
        return _instruction(ctx, VECTOR_ALU["ext", 128, 8], halves, halves, imm=8)
    return None


def _insert_lanes(
    ctx: Context,
    inputs: tuple[Value, Value],
    size: int,
    bits: int,
    defined: list[tuple[int, int]],
) -> Value:
    """Keep the input with the most lanes in place, or duplicate a
    repeated lane, and insert the others; or look the lanes up in tables
    (`_table_lanes()`) where that takes fewer instructions. Read the
    original inputs even for a permutation that overwrites a lane before
    its last use."""
    count = size // bits
    if inputs[0] is not inputs[1]:
        for s in (0, 1):
            if uniform_constant(ctx.source, inputs[s], bits):
                # Every lane of a splat is in place.
                defined = [
                    (i, s * count + i if k // count == s else k) for i, k in defined
                ]
    side = max((0, 1), key=lambda s: sum(k == s * count + i for i, k in defined))
    pending = [(i, k) for i, k in defined if k != side * count + i]
    result = inputs[side]
    ((common, uses),) = Counter(k for _, k in defined).most_common(1)
    duplicate = len(defined) - uses + 1 < len(pending)
    if duplicate:
        pending = [(i, k) for i, k in defined if k != common]
    # Inserting into the input kept in place, or TBX into it, overwrites
    # it: a copy where it has other readers.
    copy = int(len(inputs[side].uses) > 1)
    cost, steps = _table_lanes(ctx, inputs, size, bits, defined, side)
    if steps[0][0] == "tbx":
        cost += copy
    if cost < len(pending) + (1 if duplicate else copy):
        return _build_tables(ctx, inputs, size, side, steps)
    if duplicate:
        result = _instruction(
            ctx,
            LANE_FORMS["dup", size, bits, size],
            inputs[common // count],
            idx=common % count,
        )
    for i, k in pending:
        result = _instruction(
            ctx,
            LANE_FORMS["ins", size, bits, size],
            result,
            inputs[k // count],
            idx=i,
            idx2=k % count,
        )
    return result


# A table lookup: TBL or TBX, the input it looks up, and its mask with
# the register size.
_TableStep = tuple[str, int, tuple[int, int]]


def _table_lanes(
    ctx: Context,
    inputs: tuple[Value, Value],
    size: int,
    bits: int,
    defined: list[tuple[int, int]],
    side: int,
) -> tuple[int, list[_TableStep]]:
    """The lanes of a permutation by one-register tables, no register
    groups: TBL of one input, where the lanes of `side` stay in place TBX
    of the other into it, else TBL of one and TBX of the other. An index
    past the table makes TBL zero a lane and TBX keep it. The cost in
    instructions, each mask new to the function counting as the two of
    its load, and the steps for `_build_tables()`."""
    count = size // bits
    if inputs[0] is inputs[1]:
        defined = [(i, k % count) for i, k in defined]
    sources = {k // count for _, k in defined}
    moved = any(k // count == side and k % count != i for i, k in defined)
    if len(sources) == 1:
        plan = [("tbl", next(iter(sources)))]
    elif not moved:
        plan = [("tbx", 1 - side)]
    else:
        plan = [("tbl", side), ("tbx", 1 - side)]
    steps = [
        (form, source, (_table_indices(defined, size, bits, source), size))
        for form, source in plan
    ]
    masks = {mask for _, _, mask in steps}
    return len(steps) + 2 * len(masks - ctx.table_masks), steps


def _table_indices(
    defined: list[tuple[int, int]], size: int, bits: int, source: int
) -> int:
    """The byte indices that look up the lanes input `source` gives, past
    the table for the others."""
    count = size // bits
    width = bits // 8
    table = bytearray(b"\xff" * (size // 8))
    for i, k in defined:
        if k // count == source:
            start = (k % count) * width
            table[i * width : (i + 1) * width] = range(start, start + width)
    return int.from_bytes(table, "little")


def _build_tables(
    ctx: Context,
    inputs: tuple[Value, Value],
    size: int,
    side: int,
    steps: list[_TableStep],
) -> Value:
    result = inputs[side]
    for form, source, mask in steps:
        ctx.table_masks.add(mask)
        table = inputs[source]
        if size == 64:
            # The table is a Q register; the indices stay in its low half.
            table = low_lane(ctx, table, 128, 64, extract=False)
        lookup = literal(ctx, mask[0], size)
        if form == "tbl":
            result = _instruction(ctx, VECTOR_ALU["tbl", size, 8], table, lookup)
        else:
            result = _instruction(
                ctx, VECTOR_ALU["tbx", size, 8], result, table, lookup
            )
    return result


def _narrow_pair(ctx: Context, lhs: Value, rhs: Value, bits: int) -> Value:
    """Two truncations joined into one Q register: SHRN and SHRN2 where both
    narrow a right shift, else UZP1 of their inputs, which reads the input
    of an AND that keeps the narrow bits, as llc. A truncation with another
    reader is selected anyway, so its source stays as it is."""
    sources = [g.input_value(v, 0) for v in (lhs, rhs)]
    private = all(len(v.uses) == 1 for v in (lhs, rhs))
    shifts = [narrowing_shift(ctx, v, bits) if private else None for v in sources]
    if shifts[0] is not None and shifts[1] is not None:
        low = narrowed_low(ctx, shifts[0][0], shifts[0][1], bits)
        value, count = shifts[1]
        return _instruction(
            ctx, VECTOR_ALU["shrn", 128, bits], low, value, imm=count - 1
        )
    if private:
        sources = [
            masked if (masked := narrowing_mask(ctx, v, bits)) is not None else v
            for v in sources
        ]
    return _instruction(ctx, VECTOR_ALU["uzp1", 128, bits], *sources)


def _permutation(
    ctx: Context, op: Operation, mask: tuple[int | None, ...], size: int, bits: int
) -> Value | Forward:
    """Use the wider of input and output as the permutation width.
    Widening leaves the upper lanes unspecified. Narrowing only needs
    the low D result, so the upper output lanes impose no constraint."""
    lhs, rhs = (v.value for v in op.operands[:2])
    width = vector_width(lhs)
    defined = [(i, k) for i, k in enumerate(mask) if k is not None]
    if width < size:
        if all(k == i for i, k in defined) and all(
            g.matches(v, I_Trunc) and native_cast(g.operation(v)) for v in (lhs, rhs)
        ):
            return _narrow_pair(ctx, lhs, rhs, bits)
        half = 64 // bits
        if all(k == i < half for i, k in defined):
            # The D register is the low half of a Q one.
            return low_lane(ctx, lhs, 128, 64, extract=False)
        if all(k == i % half for i, k in defined):
            return _instruction(ctx, LANE_FORMS["dup", 128, 64, 64], lhs, idx=0)
        defined = [(i, k if k < half else k + half) for i, k in defined]
        lhs = low_lane(ctx, lhs, 128, 64, extract=False)
        rhs = low_lane(ctx, rhs, 128, 64, extract=False)
    if width > size:
        for index in (0, 1):
            if all(k == index * len(mask) + i for i, k in defined):
                return _instruction(ctx, LANE_FORMS["mov", 64, 64, 128], lhs, idx=index)
    result = _permute_registers(ctx, lhs, rhs, max(width, size), bits, defined)
    if width > size:
        return low_lane(ctx, result, 128, 64, extract=True)
    if width == size and (result is lhs or result is rhs):
        return Forward(result)
    return result


def _permute_registers(
    ctx: Context,
    lhs: Value,
    rhs: Value,
    size: int,
    bits: int,
    defined: list[tuple[int, int]],
) -> Value:
    # Neighbouring lanes that always move together can use one
    # wider ZIP, DUP or INS, e.g. two groups of four bytes in a D.
    while bits < size // 2 and all(i % 2 == k % 2 for i, k in defined):
        pairs = dict.fromkeys((i // 2, k // 2) for i, k in defined)
        if len({i for i, _ in pairs}) != len(pairs):
            break
        defined = list(pairs)
        bits *= 2
    count = size // bits
    i, k = defined[0]
    # Repeating one register lets EXT wrap around, ZIP duplicate
    # adjacent lanes and UZP narrow to the even or odd lanes.
    period = 2 * count
    if all(j // count == k // count for _, j in defined):
        lhs = rhs = (lhs, rhs)[k // count]
        period = count
        defined = [(i, j % count) for i, j in defined]
    start = (k - i) % period
    if all(j == (start + i) % period for i, j in defined):
        if start >= count:
            lhs, rhs, start = rhs, lhs, start - count
        if not start:
            return lhs
        return _instruction(
            ctx, VECTOR_ALU["ext", size, 8], lhs, rhs, imm=start * bits // 8
        )
    if (
        period == count
        and bits == 8
        and (rev := _reverse_bytes(ctx, lhs, size, defined))
    ):
        return rev
    for part in (0, 1):
        if all(
            k == ((i % 2) * count + i // 2 + part * (count // 2)) % period
            for i, k in defined
        ):
            family = "zip"
        elif all(k == (2 * i + part) % period for i, k in defined):
            family = "uzp"
        elif all(k == ((i % 2) * count + (i & ~1) + part) % period for i, k in defined):
            family = "trn"
        else:
            continue
        return _instruction(
            ctx, VECTOR_ALU[f"{family}{part + 1}", size, bits], lhs, rhs
        )
    return _insert_lanes(ctx, (lhs, rhs), size, bits, defined)


def shuffle(ctx: Context, op: Operation) -> Value | Forward:
    result = op.results[0]
    size, bits = vector_width(result), lane_bits(result)
    mask = g.vector_mask(result)
    if mask is None:
        raise RefusedInputError(f"@{ctx.source.name}: unsupported AArch64 shuffle mask")
    typ = g.value_type(result)
    assert isinstance(typ, VectorType)
    if float_lane(typ) and size != bits:
        if broadcast := float_splat(ctx, result, bits):
            source, width, index = broadcast
            return _instruction(
                ctx, LANE_FORMS["dup", size, bits, width], source, idx=index
            )
        return _permutation(ctx, op, mask, size, bits)
    lane = next((k for k in mask if k is not None), 0)
    if not all(k is None or k == lane for k in mask):
        return _permutation(ctx, op, mask, size, bits)
    count = vector_width(op.operands[0].value) // bits
    side, index = divmod(lane, count)
    source = op.operands[side].value
    if size == bits:
        if count == 1:
            return Forward(source)
        return _instruction(ctx, LANE_FORMS["mov", 64, 64, 128], source, idx=index)
    if (
        source.owner.name is I_InsertElement
        and g.int_constant(g.input_value(source, 2)) == index
    ):
        scalar = g.input_value(source, 1)
        return _dup(ctx, size, bits, scalar)
    return _instruction(
        ctx, LANE_FORMS["dup", size, bits, vector_width(source)], source, idx=index
    )
