"""Which vector masks live in AVX-512 mask registers.

`isel/vector_masks.py` gives every mask integer lanes of all ones or zeros. A
compare of 512-bit vectors has no such result: it writes a mask register,
and its lanes take a `vpmovm2*` more. For

    %a = sext <16 x i1> (icmp ult <16 x i32> %x, %y) to <16 x i32>
    %b = sext <16 x i1> (icmp eq <16 x i32> %z, %w) to <16 x i32>
    %m = trunc <16 x i32> (or %a, %b) to <16 x i16>
    %r = blend of two <16 x i16> under %m

the lanes cost two `vpmovm2d`, a `vpord`, a `vpmovdw` and a `vpblendvb`; in
mask registers it is one `korw` and a `vpblendmw`.

`in_mask_register(ctx, value)` says whether the mask `value` is selected
there (`_isel_vectors.mask_group_register()`). The decision is one for a
group of masks, those connected by lane-wise casts and by the logic of
masks, so that none of them is computed both ways: all or none. A group can
live in mask registers where

- each mask is made by a compare, a constant, a cast or logic of masks, and
- is read only by these and by an `and` with data: one side of a blend
  `(m & a) | (~m & b)`, which becomes `vpblendm*`, or lanes to keep, a
  zero-masking move.

It does where that takes fewer instructions (`_saves()`). The answer holds
for the function being selected and is remembered in `ctx.mask_groups`.
"""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from isel import generic_ops
from isel import matchers as g
from isel.generic_analysis.known_bits import known_bits
from isel.generic_ops import BuiltinCallProperties, CompareProperties
from llvm_ir.constants import ConstantAggregateZero, ConstantInt, ConstantVector
from llvm_ir.instructions import FLAG_SAMESIGN
from llvm_ir.instructions import Predicate as LLVMPredicate
from llvm_ir.types import IntegerType, VectorType

from ..gen.features import X86Feature
from .isel_context import X86ISel
from .vector import element_bits, vector_bits

_LOGIC = (generic_ops.I_And, generic_ops.I_Or, generic_ops.I_Xor)
_COMPARES = (generic_ops.I_ICmp, generic_ops.I_FCmp)

# All forms: lanes of any width in registers of any size, and masks back to
# lanes. CPUs with AVX-512 have them, but for the first ones.
_FEATURES = (
    X86Feature.FeatureAVX512
    | X86Feature.FeatureBWI
    | X86Feature.FeatureDQI
    | X86Feature.FeatureVLX
)

# Loops with more compares than this would keep masks on the stack: there are
# seven mask registers that can guard an instruction.
_MAX_COMPARES = 7


def constant_lane(lane: object) -> int | None:
    """The bits of an integer constant lane, None for anything else."""
    if not isinstance(lane, ConstantInt) or not isinstance(lane.type, IntegerType):
        return None
    return lane.value & ((1 << lane.type.bits) - 1)


def _mask_lane(lane: object) -> bool:
    bits = constant_lane(lane)
    return bits is not None and (bits == 0 or bits == ones_of(lane))


def ones_of(lane: object) -> int:
    assert isinstance(lane, ConstantInt) and isinstance(lane.type, IntegerType)
    return (1 << lane.type.bits) - 1


def is_mask(value: Value, depth: int = 0) -> bool:
    """Whether every lane of `value` is all ones or all zeros: a compare's
    mask (isel/vector_masks.py), logic, integer casts and shuffles of
    masks, and constants of such lanes."""
    if depth > 8:
        return False
    constant = g.payload(value)
    if isinstance(constant, ConstantAggregateZero):
        return True
    if isinstance(constant, ConstantVector):
        return all(_mask_lane(lane) for lane in constant.operands)
    if not isinstance(value.owner, Operation):
        return False
    owner = value.owner
    if owner.name in (generic_ops.I_SExt, generic_ops.I_Trunc):
        source = owner.operands[0].value
        source_type = g.value_type(source)
        if isinstance(
            source_type, VectorType
        ) and source_type.element_type == IntegerType(1):
            return True
        return is_mask(source, depth + 1)
    if owner.name is generic_ops.I_BitCast:
        return False
    if owner.name in (generic_ops.I_And, generic_ops.I_Or, generic_ops.I_Xor):
        return all(is_mask(v, depth + 1) for v in g.data_inputs(owner))
    if owner.name is generic_ops.I_ShuffleVector:
        # Lanes of masks, such as the pieces of one put together.
        return all(
            g.is_undef_or_poison(v) or is_mask(v, depth + 1)
            for v in g.data_inputs(owner)[:2]
        )
    return False


def complemented(value: Value) -> Value | None:
    """`x` where `value` is `x ^ -1` of vector lanes."""
    if not g.matches(value, generic_ops.I_Xor):
        return None
    for x, ones in (
        g.data_inputs(g.operation(value)),
        g.data_inputs(g.operation(value))[::-1],
    ):
        constant = g.payload(ones)
        if isinstance(constant, ConstantVector) and all(
            constant_lane(lane) is not None and constant_lane(lane) == ones_of(lane)
            for lane in constant.operands
        ):
            return x
    return None


def cast_lanes(value: Value) -> Value | None:
    """The vector that `value` is a bitcast of lane by lane, as of floats to
    integers. One that regroups the lanes, as of `<8 x i32>` to `<4 x i64>`,
    has the signs of some of them only."""
    if not g.matches(value, generic_ops.I_BitCast):
        return None
    source = g.input_value(value, 0)
    typ, source_type = g.value_type(value), g.value_type(source)
    if (
        not isinstance(typ, VectorType)
        or not isinstance(source_type, VectorType)
        or typ.num_elements != source_type.num_elements
    ):
        return None
    return source


def is_zero_vector(value: Value) -> bool:
    """Whether every lane of `value` is the integer constant zero."""
    if not g.matches(value, generic_ops.I_Constant):
        return False
    payload = g.payload(value)
    return isinstance(payload, ConstantAggregateZero) or (
        isinstance(payload, ConstantVector)
        and all(constant_lane(lane) == 0 for lane in payload.operands)
    )


def constant_mask_bits(value: Value) -> int | None:
    """The sign bits of the lanes of constant `value`, lane 0 in bit 0;
    None where `value` is not a constant of integer lanes."""
    if not g.matches(value, generic_ops.I_Constant):
        return None
    payload = g.payload(value)
    if isinstance(payload, ConstantAggregateZero):
        return 0
    if not isinstance(payload, ConstantVector) or not all(
        isinstance(lane, ConstantInt) for lane in payload.operands
    ):
        return None
    return sum(
        1 << k
        for k, lane in enumerate(payload.operands)
        if isinstance(lane, ConstantInt) and lane.value < 0
    )


def sign_bits_clear(value: Value) -> bool:
    """Whether no lane of integer vector `value` has its sign bit set, also
    the bits of an `llvm.fabs`."""
    known = known_bits(value)
    if known is not None and known.zero >> (known.bits - 1):
        return True
    source = cast_lanes(value)
    if source is None or not g.matches(source, generic_ops.I_BuiltinCall):
        return False
    name = g.operation(source).props(BuiltinCallProperties).callee_name
    return name.startswith("llvm.fabs.")


def in_mask_register(ctx: X86ISel, value: Value) -> bool:
    """Whether the mask `value`, integer lanes of all ones or zeros, is
    selected into a mask register."""
    known = ctx.mask_groups.get(value)
    if known is not None:
        return known
    if _FEATURES not in ctx.policy.features or not is_mask(value):
        return False
    members: dict[Value, None] = {value: None}
    possible = _collect(members)
    decision = possible and _saves(members)
    for member in members:
        ctx.mask_groups[member] = decision
    return decision


def compare_of(value: Value) -> Operation | None:
    """The compare whose mask `value` is, sign-extended to lanes."""
    if not g.matches(value, generic_ops.I_SExt):
        return None
    source = g.input_value(value, 0)
    typ = g.value_type(source)
    if not isinstance(typ, VectorType) or typ.element_type != IntegerType(1):
        return None
    owner = source.owner
    return owner if isinstance(owner, Operation) and owner.name in _COMPARES else None


def _shape(value: Value) -> VectorType:
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    return typ


def cast_of(value: Value) -> Value | None:
    """The mask that `value` is, at another lane width or as other lanes of
    the same one: in a mask register both are the same."""
    if compare_of(value) is None and g.matches(
        value, generic_ops.I_SExt, generic_ops.I_Trunc
    ):
        return None if element_bits(_shape(value)) == 1 else g.input_value(value, 0)
    return cast_lanes(value)


def _made_of(value: Value) -> tuple[Value, ...] | None:
    """The masks that the mask `value` is made of in mask registers, none for
    a compare or a constant; None where it cannot be made there."""
    if compare_of(value) is not None or constant_mask_bits(value) is not None:
        return ()
    if not isinstance(value.owner, Operation):
        return None
    if (source := cast_of(value)) is not None:
        return (source,)
    if value.owner.name not in _LOGIC or not is_mask(value):
        return None
    negated = complemented(value)
    return tuple(g.data_inputs(value.owner)) if negated is None else (negated,)


def _collect(members: dict[Value, None]) -> bool:
    """Add to `members` all masks connected with the first one. Whether the
    group can live in mask registers; the members found until then are not
    the whole group where it cannot."""
    lanes = _shape(next(iter(members))).num_elements
    worklist = list(members)
    while worklist:
        value = worklist.pop()
        sources = _made_of(value)
        if sources is None or _shape(value).num_elements != lanes:
            return False
        connected = list(sources)
        if constant_mask_bits(value) is None:  # One may be shared with others.
            connected += [v for use in value.uses if (v := _connected(value, use))]
        if (compare := compare_of(value)) is not None:
            for use in compare.results[0].uses:
                if (
                    not isinstance(use, OpOperand)
                    or use.owner.name is not generic_ops.I_SExt
                ):
                    return False
                connected.append(use.owner.results[0])
        for mask in connected:
            if mask not in members:
                members[mask] = None
                worklist.append(mask)
    return True


def _connected(value: Value, use: object) -> Value | None:
    """The mask that `use` of the mask `value` makes of it."""
    if not isinstance(use, OpOperand) or not use.owner.results:
        return None
    result = use.owner.results[0]
    return result if value in (_made_of(result) or ()) else None


def _reads_lanes(value: Value) -> bool:
    """Whether anything outside the group of the mask `value` reads its lanes
    rather than keeps data under it, which takes a `vpmovm2*`."""
    return any(
        _connected(value, use) is None
        and not (isinstance(use, OpOperand) and use.owner.name is generic_ops.I_And)
        for use in value.uses
    )


def _saves(members: dict[Value, None]) -> bool:
    """Whether the group takes fewer instructions in mask registers than as
    lanes. Logic counts in favor of lanes: there `vpternlog` takes two
    operations at once, and the complement in a blend is free either way.
    A complement that others read counts against mask registers. Without
    that the group of the rounding and overflow tests in fbgemm's conversion
    to half moves there too: 2% fewer instructions, but 10% more cycles on
    Zen 5. Its logic is then one chain of `kandn`, `kand` and `kor`, and a
    mask register is spilled in the middle of it; which of the two costs
    the cycles is not known."""
    lanes = registers = compares = logic = 0
    seen: set[Operation] = set()
    for value in members:
        owner = value.owner
        assert isinstance(owner, Operation)
        registers += _reads_lanes(value)
        registers += sum(_folds_memory(value, use) for use in value.uses)
        compare = compare_of(value)
        if compare is not None:
            if compare not in seen:
                seen.add(compare)
                compares += 1
            lanes += _extra_for_lanes(compare, _shape(value))
        elif constant_mask_bits(value) is not None:
            registers += 2
        elif owner.name in (generic_ops.I_SExt, generic_ops.I_Trunc):
            lanes += 1
        elif owner.name in _LOGIC:
            if complemented(value) is None:
                logic += 1
            elif not all(_takes_complement(use) for use in value.uses):
                registers += 1
    return compares <= _MAX_COMPARES and lanes > registers + logic // 2


def _folds_memory(mask: Value, use: object) -> bool:
    """Whether `use` is an `and` of the lanes of `mask` with a constant or a
    load, which it reads from memory where a masked move takes a register."""
    if (
        not isinstance(use, OpOperand)
        or use.owner.name is not generic_ops.I_And
        or _takes_complement(use)
    ):
        return False
    return any(
        data is not mask and g.matches(data, generic_ops.I_Constant, generic_ops.I_Load)
        for data in g.data_inputs(use.owner)
    )


def _takes_complement(use: object) -> bool:
    """Whether `use` reads a complemented mask for free: an `and` of masks,
    `kandn`, or one that only an `or` reads, the other side of a blend."""
    return (
        isinstance(use, OpOperand)
        and use.owner.name is generic_ops.I_And
        and (
            is_mask(use.owner.results[0])
            or all(
                isinstance(reader, OpOperand) and reader.owner.name is generic_ops.I_Or
                for reader in use.owner.results[0].uses
            )
        )
    )


def _extra_for_lanes(compare: Operation, typ: VectorType) -> int:
    """The instructions that `compare` takes beyond one to make the lanes of
    `typ` (`_isel_vectors.select_mask()`). With none the packed compare and
    its variable blend stay: their latency is lower."""
    a, b = g.data_inputs(compare)
    compared = _shape(a)
    if vector_bits(compared) >= 512:
        return 1
    extra = int(element_bits(compared) != element_bits(typ))
    properties = compare.props(CompareProperties)
    predicate = properties.pred
    if compare.name is generic_ops.I_FCmp:
        simple = predicate not in (LLVMPredicate.UEQ, LLVMPredicate.ONE)
    elif predicate in (LLVMPredicate.UGT, LLVMPredicate.ULT):
        simple = bool(properties.flags & FLAG_SAMESIGN) or (
            sign_bits_clear(a) and sign_bits_clear(b)
        )
    else:
        simple = predicate in (
            LLVMPredicate.EQ,
            LLVMPredicate.SGT,
            LLVMPredicate.SLT,
        )
    return extra + (not simple)
