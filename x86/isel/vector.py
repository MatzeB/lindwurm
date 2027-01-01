"""Fixed vector shape and feature queries for x86 selection.

MIR vector legalization and its target policy live in x86/isel/vector_legalize.py.
"""

from __future__ import annotations

from ir.ir import Operation
from isel import generic_ops as ops
from isel import matchers as g
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantFP,
    ConstantInt,
    ConstantVector,
    UndefValue,
)
from llvm_ir.function import Function
from llvm_ir.types import (
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_bfloat,
    typ_double,
    typ_float,
    typ_half,
    typ_i1,
    typ_x86_fp80,
)
from mir.mifunction import MIFunction
from mir.mistate import type_state
from passes.refusal import RefusedInputError
from x86.gen.features import X86Feature
from x86.gen.instructions import AES_INSTRUCTIONS as AES_INSTRUCTIONS
from x86.gen.instructions import TARGET_INSTRUCTIONS as TARGET_INSTRUCTIONS
from x86.isel.shuffle_plan import Plan, plan_shuffle
from x86.policy import X86Policy


def vector_register_bits(policy: X86Policy) -> int:
    """The widest vector register the calling convention passes a vector in
    for a function of these features: YMM with AVX, ZMM where 512-bit
    vectors are legal in LLVM (x86/calling_convention.py)."""
    if zmm_registers(policy):
        return 512
    return 256 if X86Feature.FeatureAVX in policy.features else 128


def zmm_registers(policy: X86Policy) -> bool:
    """Whether vector legalization may give a graph ZMM pieces.

    AVX-512F supplies the registers. LLVM 23 accepts the old EVEX512
    feature spelling but no longer tests it. As in LLVM's
    `useAVX512Regs()`, a required width above 256 overrides tuning, and
    a CPU without VL can use the full-width forms.
    """
    features = policy.features
    return X86Feature.FeatureAVX512 in features and (
        policy.min_legal_vector_width > 256
        or X86Feature.FeatureVLX not in features
        or (
            policy.prefer_vector_width >= 512
            if policy.prefer_vector_width
            else X86Feature.TuningPrefer256Bit not in features
        )
    )


def zero_lane_insert(operation: Operation) -> bool:
    """Whether `operation` puts a scalar into lane 0 of a vector of zeros
    (or undefined lanes): the vector a VEX move of the scalar into an XMM
    register makes of the ZMM register around it."""
    if operation.name is not ops.I_InsertElement:
        return False
    vector, _, index = g.data_inputs(operation)
    if g.int_constant(index) != 0:
        return False
    if g.is_undef_or_poison(vector):
        return True
    constant = g.payload(vector)
    if isinstance(constant, ConstantAggregateZero):
        return True
    return isinstance(constant, ConstantVector) and all(
        isinstance(lane, UndefValue)
        or (isinstance(lane, ConstantInt) and lane.value == 0)
        or (isinstance(lane, ConstantFP) and lane.bits == 0)
        for lane in constant.operands[1:]
    )


# What `zmm_subvector()` returns for two 256-bit vectors joined.
ZMM_JOIN = -1


def zmm_subvector(operation: Operation) -> int | None:
    """`ZMM_JOIN` for a shuffle that puts two 256-bit vectors together into
    one of 512 bits (`vinserti64x4`); for one that takes lanes of a 512-bit
    vector apart, the first of them, where they are its lower or upper half
    (`vextracti64x4`) or lie within one 128-bit part (`vextracti32x4` and a
    shift within it), as vector legalization takes the chunks of an
    operation apart; None for any other operation."""
    if operation.name is not ops.I_ShuffleVector:
        return None
    a = g.data_inputs(operation)[0]
    source = g.value_type(a)
    mask = g.vector_mask(operation.results[0])
    if mask is None or not isinstance(source, VectorType):
        return None
    lanes = source.num_elements
    width = element_bits(source)
    defined = [(i, lane) for i, lane in enumerate(mask) if lane is not None]
    if not defined:
        return None
    bits = width * lanes
    if bits == 256 and len(mask) == 2 * lanes:
        if all(lane == i for i, lane in defined):
            return ZMM_JOIN
        return None
    if bits != 512:
        return None
    first = defined[0][1] - defined[0][0]
    if first < 0 or any(lane != first + i for i, lane in defined):
        return None
    part = 128 // width
    if width * len(mask) == 256:
        return first if first in (0, lanes // 2) else None
    if width * len(mask) <= 128 and first % part + len(mask) <= part:
        return first
    return None


def zmm_truncation(operation: Operation, features: X86Feature) -> int | None:
    """The width of the wider lanes a shuffle truncates, where it takes
    every second, fourth or eighth lane of one 512-bit vector, from the
    first: the low part of each lane of that width, which one AVX-512
    `vpmov*` keeps (`vpmovwb` needs BW). The qword truncations that
    `_truncation_as_shuffle()` in x86/isel/vector_legalize.py makes even
    lanes of dwords are such a shuffle:

        shufflevector <16 x i32> %v, <16 x i32> poison,
                      <8 x i32> <0, 2, 4, 6, 8, 10, 12, 14>

    is `vpmovqd` of `%v`. None for any other operation."""
    if operation.name is not ops.I_ShuffleVector:
        return None
    a = g.data_inputs(operation)[0]
    source = g.value_type(a)
    mask = g.vector_mask(operation.results[0])
    if (
        mask is None
        or not isinstance(source, VectorType)
        or element_bits(source) * source.num_elements != 512
        or element_bits(source) not in (8, 16, 32)
        or not mask
        or source.num_elements % len(mask)
    ):
        return None
    step = source.num_elements // len(mask)
    wide = element_bits(source) * step
    if (
        step not in (2, 4, 8)
        or wide > 64
        or (wide == 16 and X86Feature.FeatureBWI not in features)
        or any(lane not in (None, step * i) for i, lane in enumerate(mask))
        or all(lane is None for lane in mask)
    ):
        return None
    return wide


def zmm_shuffle_plan(operation: Operation, features: X86Feature) -> Plan | None:
    """The plan (x86/isel/shuffle_plan.py) of a shuffle that puts lanes of one
    or two 512-bit vectors anywhere in a 512-bit result. Bytes and words
    need BW. None for any other operation."""
    if operation.name is not ops.I_ShuffleVector:
        return None
    inputs = g.data_inputs(operation)[:2]
    source = g.value_type(inputs[0])
    mask = g.vector_mask(operation.results[0])
    if (
        mask is None
        or not isinstance(source, VectorType)
        or source.element_type == typ_i1
        or element_bits(source) * source.num_elements != 512
        or len(mask) != source.num_elements
        or element_bits(source) not in (8, 16, 32, 64)
    ):
        return None
    count = source.num_elements
    mask = tuple(
        None if lane is None or g.is_undef_or_poison(inputs[lane // count]) else lane
        for lane in mask
    )
    return plan_shuffle(mask, element_bits(source), features)


def zmm_unit_broadcast(operation: Operation, features: X86Feature) -> int | None:
    """The bits of the unit a shuffle repeats in a 512-bit result: the first
    8, 16, 32, 64 or 128 bits of a source of at most 128 bits, in every unit
    of that width where the result's lanes are defined, the smallest such
    unit (`vpbroadcastb` to `vpbroadcastq`, `vshufi64x2 $0` or
    `vbroadcasti32x4`; bytes and words need BW). For example the dword of

        shufflevector <4 x i8> %v, <4 x i8> poison,
                      <64 x i32> <0, 1, 2, 3, poison x 12, 0, 1, 2, 3, ...>

    at the bottom of every 128-bit lane is `vpbroadcastd`. None for any
    other operation, and for a shuffle whose defined lanes all lie in the
    first unit: that only widens its source, which a broadcast would serve
    but is no reason to take ZMM pieces for (a reduction tree that widens a
    `<4 x i32>` sum to 16 lanes stays cheaper on YMM)."""
    if operation.name is not ops.I_ShuffleVector:
        return None
    source = g.value_type(g.data_inputs(operation)[0])
    mask = g.vector_mask(operation.results[0])
    if (
        mask is None
        or not isinstance(source, VectorType)
        or source.element_type == typ_i1
        or element_bits(source) not in (8, 16, 32, 64)
        or element_bits(source) * source.num_elements > 128
        or element_bits(source) * len(mask) != 512
    ):
        return None
    width = element_bits(source)
    defined = [(i, lane) for i, lane in enumerate(mask) if lane is not None]
    if not defined or any(lane >= source.num_elements for _, lane in defined):
        return None
    for unit in (8, 16, 32, 64, 128):
        if unit < width:
            continue
        step = unit // width
        if all(lane == i % step for i, lane in defined):
            if all(i < step for i, _ in defined):
                return None
            if unit < 32 and X86Feature.FeatureBWI not in features:
                return None
            return unit
    return None


def zmm_lane_splat(operation: Operation, features: X86Feature) -> int | None:
    """The lane of a vector of at most 256 bits that a shuffle repeats in
    all lanes of a 512-bit result, such as lane 1 of

        shufflevector <2 x float> %pair, <2 x float> poison,
                      <16 x i32> splat (i32 1)

    which is a shuffle of the XMM register and a broadcast, or a broadcast
    of the lane from memory; one of the upper half of a YMM register is
    taken out first. None for any other operation, and where only lanes of
    the first 128 bits are defined, as for `zmm_unit_broadcast()`."""
    if operation.name is not ops.I_ShuffleVector:
        return None
    source = g.value_type(g.data_inputs(operation)[0])
    mask = g.vector_mask(operation.results[0])
    if (
        mask is None
        or not isinstance(source, VectorType)
        or source.element_type == typ_i1
        or (width := element_bits(source)) not in (8, 16, 32, 64)
        or width * source.num_elements > 256
        or width * len(mask) != 512
        or (width < 32 and X86Feature.FeatureBWI not in features)
        or all(lane is None for lane in mask[128 // width :])
    ):
        return None
    used = {lane for lane in mask if lane is not None}
    if len(used) != 1:
        return None
    (lane,) = used
    return lane if lane < source.num_elements else None


def _zero_lane(constant: object, index: int) -> bool:
    """Whether lane `index` of the vector constant `constant` is zero or
    undefined."""
    if isinstance(constant, ConstantAggregateZero):
        return True
    if not isinstance(constant, ConstantVector):
        return False
    lane = constant.operands[index]
    return (
        isinstance(lane, UndefValue)
        or (isinstance(lane, ConstantInt) and lane.value == 0)
        or (isinstance(lane, ConstantFP) and lane.bits == 0)
    )


def zmm_zero_upper(operation: Operation) -> int | None:
    """The bits, 128 or 256, of a 512-bit vector that a shuffle keeps in
    place while it takes zeros for the other lanes from a constant, as
    `vmovdqa` of its XMM or YMM register zeroes the ZMM register above it;
    None for any other operation. For example

        shufflevector <16 x i32> %v, <16 x i32> zeroinitializer,
                      <16 x i32> <0, 1, 2, 3, 16, 16, ...>

    keeps 128 bits."""
    if operation.name is not ops.I_ShuffleVector:
        return None
    a, b = g.data_inputs(operation)[:2]
    source = g.value_type(a)
    mask = g.vector_mask(operation.results[0])
    if (
        mask is None
        or not isinstance(source, VectorType)
        or element_bits(source) * source.num_elements != 512
        or len(mask) != source.num_elements
    ):
        return None
    lanes = source.num_elements
    width = element_bits(source)
    undefined = g.is_undef_or_poison(b)
    constant = None if undefined else g.payload(b)
    if not undefined and not isinstance(
        constant, (ConstantAggregateZero, ConstantVector)
    ):
        return None
    for bits in (128, 256):
        kept = bits // width
        if all(lane is None or lane == i for i, lane in enumerate(mask[:kept])) and all(
            lane is None
            or (lane >= lanes and (undefined or _zero_lane(constant, lane - lanes)))
            for lane in mask[kept:]
        ):
            return bits
    return None


# The intrinsics that take the sign bits of a 512-bit vector of integer
# lanes, `vpmov*2m` into a mask register and `kmov` from it, by name: the
# lane width and the integer they return. Mask lowering takes them for the
# whole mask where ZMM registers may be used (`X86MaskTarget.whole_movmsk()`).
MASK_BITS: dict[str, tuple[int, int]] = {
    "llvm.x86.avx512.cvtq2mask.512": (64, 8),
    "llvm.x86.avx512.cvtd2mask.512": (32, 16),
    "llvm.x86.avx512.cvtb2mask.512": (8, 64),
}

_LANE_BITS = {"b": 8, "w": 16, "d": 32, "q": 64}

# Their inverses, `kmov` into a mask register and `vpmovm2*`: a vector of
# integer lanes from the bits of an integer, lane 0 from bit 0, by name: the
# lane width and the lanes, which are the bits of the integer they take. For
# example `llvm.x86.avx512.cvtmask2d.256(i8)` makes an `<8 x i32>`. Those of
# 128 and 256 bits need VL. Mask lowering takes them for a mask that is a
# `bitcast` of an integer (`X86MaskTarget.from_bits()`); a mask register
# that selection needs of one is the `kmov` alone (`mask_register()` in
# x86/isel/_isel_vectors.py).
MASK_LANES: dict[str, tuple[int, int]] = {
    f"llvm.x86.avx512.cvtmask2{letter}.{bits}": (width, bits // width)
    for bits in (512, 256, 128)
    for letter, width in _LANE_BITS.items()
}

# The masked truncating stores by name: the lane width of the data, the
# width each lane is stored with, the saturation of the instruction
# (`vpmovdb`, `vpmovsdb`, `vpmovusdb`) and the bits of the data, below 512
# with VL. For example
# `llvm.x86.avx512.mask.pmov.db.mem.512(ptr %p, <16 x i32> %v, i16 %m)`
# stores the low byte of each lane of `%v` whose bit of `%m` is set:
# `vpmovdb %zmm0, (%rdi) {%k1}`. Words need BW.
TRUNCATING_STORES: dict[str, tuple[int, int, str, int]] = {
    f"llvm.x86.avx512.mask.pmov{kind}.{wide}{narrow}.mem.{bits}": (
        _LANE_BITS[wide],
        _LANE_BITS[narrow],
        kind.upper(),
        bits,
    )
    for bits in (128, 256, 512)
    for kind in ("", "s", "us")
    for wide, narrow in (
        ("q", "b"),
        ("q", "w"),
        ("q", "d"),
        ("d", "b"),
        ("d", "w"),
        ("w", "b"),
    )
}


# vector width: PCLMULQDQ, and VPCLMULQDQ's YMM and ZMM forms. Those of 512
# bits stay whole where vector legalization gives their graph ZMM pieces,
# and are split into YMM halves otherwise (x86/isel/wide_intrinsics.py).
CARRYLESS_MULTIPLY: dict[str, int] = {
    "llvm.x86.pclmulqdq": 128,
    "llvm.x86.pclmulqdq.256": 256,
    "llvm.x86.pclmulqdq.512": 512,
}

# vector width: VPTERNLOGD and VPTERNLOGQ with VL, the same bits unmasked.
TERNARY_LOGIC: dict[str, int] = {
    "llvm.x86.avx512.pternlog.d.128": 128,
    "llvm.x86.avx512.pternlog.q.128": 128,
    "llvm.x86.avx512.pternlog.d.256": 256,
    "llvm.x86.avx512.pternlog.q.256": 256,
    "llvm.x86.avx512.pternlog.d.512": 512,
    "llvm.x86.avx512.pternlog.q.512": 512,
}


def element_bits(typ: VectorType) -> int:
    if typ.scalable:
        raise RefusedInputError("x86 does not support scalable vectors")
    element = typ.element_type
    if element is typ_float:
        return 32
    if element is typ_double:
        return 64
    if element is typ_half or element is typ_bfloat:
        # Only at calls and returns, which pass them as they are, and the
        # bitcasts to their bits: isel/half_promotion.py has converted
        # every other `half` lane.
        return 16
    if isinstance(element, IntegerType) and element.bits in (8, 16, 32, 64):
        return element.bits
    if isinstance(element, PointerType) and element.address_space_id == 0:
        return 64
    raise ValueError(f"Unsupported X86 vector element type: {element}")


def lane_only(typ: VectorType) -> bool:
    """Lanes no x86 vector register holds, including x86_fp80 and integers
    of odd widths or wider than 64 bits: vector legalization scalarizes them
    (doc/vector_legalization.md, "Type actions"), and `element_bits()` has
    no answer for them."""
    element = typ.element_type
    return element is typ_x86_fp80 or (
        isinstance(element, IntegerType)
        and element.bits != 1
        and element.bits not in (8, 16, 32, 64)
    )


def vector_bits(typ: Type) -> int:
    assert isinstance(typ, VectorType)
    bits = element_bits(typ) * typ.num_elements
    # 256 bits only in the graphs vector legalization gave YMM pieces, 512
    # in those it gave ZMM pieces.
    if bits not in (32, 64, 128, 256, 512):
        raise ValueError(f"X86 vector requires legalization: {bits} bits")
    return bits


def lane_index(index: ConstantInt) -> int:
    """LLVM lane indices are unsigned, including narrow integer indices."""
    typ = index.type
    assert isinstance(typ, IntegerType)
    return index.value & ((1 << typ.bits) - 1)


def require_vector_features(function: Function | MIFunction, policy: X86Policy) -> None:
    """The complete initial vector lowering requires SSE2, even for float lanes.

    Constants, general shuffles and integer lanes can use SSE2 instructions.
    Check before legalization so split/removed vector operations cannot hide the
    requirement. CPU and explicit feature dependencies are resolved by policy.
    """
    required = X86Feature.FeatureSSE1 | X86Feature.FeatureSSE2
    if required in policy.features:
        return
    has_vectors = False
    if isinstance(function, MIFunction):
        has_vectors = any(
            isinstance(g.value_type(value), VectorType)
            for block in function
            for instruction in block
            for value in (
                *instruction.results,
                *(o.value for o in instruction.operands),
            )
            if value.type is not type_state
        )
    else:
        has_vectors = any(
            isinstance(value.type, VectorType)
            for block in function
            for instruction in block
            for value in (instruction, *instruction.operands)
        )
    if has_vectors:
        raise ValueError(
            f"@{function.name}: X86 vector selection requires SSE2 (and SSE)"
        )


def narrowing_permute(result: Type, source: Type, features: X86Feature) -> bool:
    """A shuffle of at most 128 bits of byte or word lanes from one or two
    vectors of 256 bits, with AVX-512VL's permute of such lanes across YMM
    registers (`vpermw` and `vpermt2w` with BW, `vpermb` with VBMI), whose
    low XMM half is the result: one instruction, where taking the halves
    apart costs two more. Dword and qword lanes keep their halves, whose
    shuffles are as cheap and need no YMM register."""
    if not (
        isinstance(result, VectorType)
        and isinstance(source, VectorType)
        and source.element_type != typ_i1
        and (X86Feature.FeatureAVX512 | X86Feature.FeatureVLX) in features
    ):
        return False
    bits = element_bits(source)
    if bits * source.num_elements != 256 or bits * result.num_elements > 128:
        return False
    needed = {8: X86Feature.FeatureVBMI, 16: X86Feature.FeatureBWI}.get(bits)
    return needed is not None and needed in features
