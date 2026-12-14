"""SSE2 vector legality choices for the generic MIR vector legalizer.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from collections.abc import Sequence
from collections.abc import Set as AbstractSet
from dataclasses import replace
from functools import partial
from math import prod
from typing import cast

from graph.disjoint_sets import DisjointSets
from ir.ir import Block, Operand, Operation, OpOperand, Value
from ir.mutate import invalidate_operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import build_call, build_call_properties
from isel.divisibility import vector_divisibility_rule
from isel.extracted_lanes import R_LOAD_WORD_FOR_LANES
from isel.generic_build import (
    build,
    build_constant,
    build_iconst,
    build_poison,
    build_value,
    function_of,
)
from isel.generic_ext_ops import I_Gather, I_Scatter
from isel.generic_ops import (
    BinOpProperties,
    BranchProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    LLVMValueType,
)
from isel.half_promotion import half_promotion_rules
from isel.loaded_bytes import combine_loaded_bytes
from isel.masked_memory import (
    MaskedKind,
    expand_constant_masked,
    lower_masked_memory_masks,
    masked_kind,
    masked_parts,
)
from isel.permuted_reductions import R_REDUCE_WITHOUT_PERMUTATIONS
from isel.rewrite import RewriteContext, RewriteRule, apply_rewrites, rewrites_of
from isel.rewrite_utils import append_operation, declare_function, replace_pure
from isel.shuffle_chains import R_COMPOSE_SHUFFLE_CHAINS
from isel.truncated_lanes import R_EXTRACT_TRUNCATED_LANE
from isel.vector_cuts import GraphCuts, cut_graph
from isel.vector_intrinsics import VECTOR_INTRINSIC_RULES
from isel.vector_legalize import (
    OperationAction,
    TypeAction,
    VectorLegalizationPolicy,
    chunk_lanes,
    expand_vector_operations,
    lane_intrinsic,
    legalize_vectors,
    rejects,
    shared_vector,
    vector_components,
)
from isel.vector_masks import MaskTarget, extend_mask_arguments, lower_vector_masks
from isel.vector_saturation import saturating_kind
from isel.wide_integers import lower_wide_integer_bitcasts
from llvm_ir.constants import (
    Constant,
    ConstantInt,
    ConstantVector,
    PoisonValue,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.gep import signed_index
from llvm_ir.instructions import FLAG_NNEG, Predicate
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    Type,
    VectorType,
    is_floating_point_type,
    typ_double,
    typ_float,
    typ_i1,
)
from mir.critical_edges import split_edge
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import type_state
from x86.calling_convention import check_boundary_lanes, promoted_mask
from x86.gen.features import X86Feature
from x86.instruction_lists import ROUNDING_IMMEDIATES
from x86.isel._isel_gather import gather_wide_index, gather_zmm_legal
from x86.isel.byte_shuffles import byte_shuffle_rule
from x86.isel.compress_expand import (
    compress_expand,
    compress_expand_legal,
    require_compress_expand,
)
from x86.isel.half_conversions import x86_half_conversions
from x86.isel.integer_minmax import (
    abs_opcode,
    expands_abs,
    expands_minmax,
    folded_saturation_only,
    minmax_opcode,
    packed_minmax,
)
from x86.isel.integer_multiply import (
    PMADD_INTRINSICS,
    narrow_word_intrinsic,
    word_high_product_rule,
    word_product_rule,
)
from x86.isel.integer_saturation import expands_saturation, saturation_opcode
from x86.isel.lower_generic import R_SPLIT_VOLATILE_AGGREGATE_STORE, expand_round
from x86.isel.memops import has_narrow_masked_moves
from x86.isel.scatter_intrinsics import (
    MASK_INDEX,
    require_scatters,
    scatter_intrinsic,
)
from x86.isel.shuffle_plan import Plan, lane_splat, plan_shuffle
from x86.isel.shuffle_plan import cost as shuffle_cost
from x86.isel.shuffle_plan import price as shuffle_price
from x86.isel.simd_intrinsics import SIMD_INTRINSICS
from x86.isel.vector import (
    AES_INSTRUCTIONS,
    CARRYLESS_MULTIPLY,
    MASK_BITS,
    MASK_LANES,
    TARGET_INSTRUCTIONS,
    TERNARY_LOGIC,
    TRUNCATING_STORES,
    element_bits,
    lane_only,
    require_vector_features,
    vector_bits,
    zmm_registers,
    zmm_subvector,
    zmm_truncation,
    zmm_unit_broadcast,
    zmm_zero_upper,
)
from x86.isel.vector_shifts import (
    funnel_shift_form,
    scalar_splat,
    uniform_shift_opcode,
    variable_shift_opcode,
    word_shift_multiply,
)
from x86.isel.wide_intrinsics import (
    WIDE_INTRINSICS,
    narrowest_simd_form,
    split_lane_local_ymm,
    split_simd_intrinsic,
    split_wide_intrinsic,
    splits_to_generic,
)
from x86.isel.zero_tests import zero_test_rules
from x86.policy import X86Policy


def _shuffle_reduction(operation: Operation, features: X86Feature) -> bool:
    """Whether a power-of-two integer reduction has a packed tree step."""
    if operation.name is not ops.I_BuiltinCall:
        return False
    target = operation.props(BuiltinCallProperties).callee_name
    if not target.startswith("llvm.vector.reduce."):
        return False
    arguments = g.call_arguments(operation)
    if len(arguments) != 1:
        return False
    typ = g.value_type(arguments[0])
    return (
        isinstance(typ, VectorType)
        and isinstance(typ.element_type, IntegerType)
        and (
            (
                target.split(".")[3] == "mul"
                and (
                    typ.element_type.bits == 16
                    or (
                        typ.element_type.bits == 32
                        and X86Feature.FeatureSSE41 in features
                    )
                )
            )
            or packed_minmax(target.split(".")[3], typ.element_type.bits, features)
        )
        and typ.num_elements > 1
        and typ.num_elements & (typ.num_elements - 1) == 0
    )


def _expanded_minmax(operation: Operation, features: X86Feature) -> bool:
    """Whether a lane-wise integer min/max becomes a compare and a select
    (`expands_minmax()`), for vectors of at least 32 bits, which the
    compare takes (`compare_width()`). A clamp that selection folds into a
    saturating pack stays (`folded_saturation_only()`)."""
    if operation.name is not ops.I_BuiltinCall:
        return False
    # Mask users include void calls such as llvm.assume, which have no
    # data result (and may have no state result either).
    typ = g.call_properties(operation).function_type.return_type
    if not isinstance(typ, VectorType) or not isinstance(typ.element_type, IntegerType):
        return False
    width = typ.element_type.bits
    callee_name = operation.props(BuiltinCallProperties).callee_name
    kind = callee_name.removeprefix("llvm.").split(".")[0]
    return (
        callee_name == f"llvm.{kind}.v{typ.num_elements}i{width}"
        and width * typ.num_elements >= 32
        and expands_minmax(kind, width, features)
        and not folded_saturation_only(operation)
    )


def _expanded_saturation(operation: Operation, features: X86Feature) -> bool:
    """Whether a lane-wise saturating sum or difference becomes other vector
    operations (`expands_saturation()`), for vectors of at least 32 bits,
    which the compares take (`compare_width()`)."""
    kind = saturating_kind(operation)
    if kind is None:
        return False
    # saturating_kind already established an integer vector signature.
    typ = cast(VectorType, g.call_properties(operation).function_type.return_type)
    width = element_bits(typ)
    return width * typ.num_elements >= 32 and expands_saturation(
        f"{kind}.sat", width, features
    )


def _expanded_abs(operation: Operation, features: X86Feature) -> bool:
    """Whether a lane-wise `llvm.abs` becomes a shift, an xor and a
    subtraction (`expands_abs()`)."""
    if operation.name is not ops.I_BuiltinCall:
        return False
    typ = g.call_properties(operation).function_type.return_type
    if not isinstance(typ, VectorType) or not isinstance(typ.element_type, IntegerType):
        return False
    width = typ.element_type.bits
    callee_name = operation.props(BuiltinCallProperties).callee_name
    return callee_name == f"llvm.abs.v{typ.num_elements}i{width}" and expands_abs(
        width, features
    )


def _native_intrinsic(operation: Operation, name: str, features: X86Feature) -> bool:
    """Whether vector selection has a packed form of element-wise intrinsic
    `name` (`select_intrinsic()`): floating sqrt/fabs/fmuladd, fma with
    FMA3 (without, its lanes call `fma()` or `fmaf()`), with SSE4.1
    the floating roundings of `ROUNDING_IMMEDIATES`, integer bitreverse
    with GFNI or SSSE3, integer ctpop, ctlz and cttz, integer abs and
    min/max where the CPU has the lane width and signedness, byte/word
    saturating addition and subtraction, and funnel shifts that are
    rotates with AVX-512VL or have a constant count (`funnel_shift_form()`).
    Selection checks the rest.
    """
    typ = g.call_properties(operation).function_type.return_type
    kind = name.removeprefix("llvm.").split(".")[0]
    if isinstance(typ, VectorType) and kind in ("fshl", "fshr"):
        first, second, count = g.call_arguments(operation)
        return funnel_shift_form(kind, typ, first, second, count, features) is not None
    if (
        isinstance(typ, VectorType)
        and isinstance(typ.element_type, IntegerType)
        and name.startswith("llvm.abs.")
    ):
        return abs_opcode(typ.element_type.bits, features) is not None
    if (
        isinstance(typ, VectorType)
        and isinstance(typ.element_type, IntegerType)
        and typ.element_type.bits in (8, 16, 32, 64)
        and name.startswith("llvm.bitreverse.")
    ):
        return bool(features & (X86Feature.FeatureGFNI | X86Feature.FeatureSSSE3))
    if (
        isinstance(typ, VectorType)
        and isinstance(typ.element_type, IntegerType)
        and typ.element_type.bits in (8, 16, 32, 64)
        and name.removeprefix("llvm.").split(".")[0] in ("ctpop", "ctlz", "cttz")
    ):
        return True  # `bit_count()` in x86/isel/_isel_vectors.py.
    if isinstance(typ, VectorType) and isinstance(typ.element_type, IntegerType):
        if (
            saturation_opcode(
                name.removeprefix("llvm.").rsplit(".", 1)[0], typ.element_type.bits
            )
            is not None
        ):
            return True
        return folded_saturation_only(operation) or (
            minmax_opcode(
                name.removeprefix("llvm.").split(".")[0],
                typ.element_type.bits,
                features,
            )
            is not None
        )
    base = name.removeprefix("llvm.").split(".")[0]
    return (
        isinstance(typ, VectorType)
        and typ.element_type in (typ_float, typ_double)
        and (
            base in ("sqrt", "fabs", "fmuladd")
            or (base == "fma" and X86Feature.FeatureFMA in features)
            or (base in ROUNDING_IMMEDIATES and X86Feature.FeatureSSE41 in features)
        )
    )


def _legal_bits(bits: int, ymm: bool = False, zmm: bool = False) -> bool:
    return bits in (32, 64, 128) or (ymm and bits == 256) or (zmm and bits == 512)


# Constant definitions, which take the form their users need.
_CONSTANTS = frozenset(
    (
        ops.I_Constant,
        ops.I_IConst,
        ops.I_FConst,
        ops.I_UndefValue,
        ops.I_PoisonValue,
    )
)

# Lane-wise operations with a packed form in selection for legal shapes.
_PACKED_LANEWISE = frozenset(
    (
        ops.I_Add,
        ops.I_Sub,
        ops.I_Mul,
        ops.I_And,
        ops.I_Or,
        ops.I_Xor,
        ops.I_Shl,
        ops.I_LShr,
        ops.I_AShr,
        ops.I_FAdd,
        ops.I_FSub,
        ops.I_FMul,
        ops.I_FDiv,
        ops.I_FNeg,
        ops.I_Freeze,
        ops.I_Trunc,
        ops.I_ZExt,
        ops.I_SExt,
        ops.I_FPTrunc,
        ops.I_FPExt,
        ops.I_FPToSI,
        ops.I_FPToUI,
        ops.I_SIToFP,
        ops.I_UIToFP,
        ops.I_PtrToInt,
        ops.I_IntToPtr,
        ops.I_BitCast,
    )
)


def compare_width(operation: Operation, features: X86Feature) -> int | None:
    """The lane width of the mask a packed compare makes from its operands,
    None for one selection cannot make: integer lanes need SSE4.1 to compare
    qwords for equality and SSE4.2 to order them."""
    operand = g.value_type(operation.operands[0].value)
    if not isinstance(operand, VectorType):
        return None
    element = operand.element_type
    if isinstance(element, PointerType):
        if element.address_space_id:
            return None
        bits = 64
    elif element is typ_float:
        bits = 32
    elif element is typ_double:
        bits = 64
    elif isinstance(element, IntegerType) and element.bits in (8, 16, 32, 64):
        bits = element.bits
    else:
        return None
    if bits * operand.num_elements < 32:
        return None
    if operation.name is ops.I_ICmp and bits == 64:
        equality = operation.props(CompareProperties).pred in (
            Predicate.EQ,
            Predicate.NE,
        )
        needed = X86Feature.FeatureSSE41 if equality else X86Feature.FeatureSSE42
        if needed not in features:
            return None
    return bits


_VL = X86Feature.FeatureAVX512 | X86Feature.FeatureVLX


class X86MaskTarget(MaskTarget):
    __slots__ = ("policy",)

    def __init__(self, policy: X86Policy) -> None:
        self.policy = policy

    def compare_width(self, compare: Operation) -> int | None:
        return compare_width(compare, self.policy.features)

    def movmsk(self, width: int) -> tuple[str, VectorType] | None:
        return _MOVMSKS.get(width)

    def from_bits(
        self, typ: VectorType, read: AbstractSet[int]
    ) -> tuple[str, int] | None:
        """`kmov` and `vpmovm2*` (`MASK_LANES`), of 512 bits where ZMM
        registers may be used, of 128 and 256 with VL: the widest whose
        lanes a reader takes, as a mask register of it serves the readers of
        narrower lanes too, else the widest. Its graph decides only later
        which registers it has, and `narrow_target_intrinsics()` expands it
        where they are too narrow (`_narrow_mask_lanes()`)."""
        features = self.policy.features
        widest = 512 if zmm_registers(self.policy) else 256
        made = [
            (name, width)
            for name, (width, lanes) in MASK_LANES.items()
            if lanes == typ.num_elements
            and width * lanes <= widest
            and (width * lanes == 512 or _VL in features)
            and _zmm_mask_lanes(width, features)
        ]
        return next((m for m in made if m[1] in read), made[0] if made else None)

    def mask_argument(self, call: Operation) -> tuple[int, int] | None:
        """Compress and expand (x86/isel/compress_expand.py) and the scatter
        intrinsics (x86/isel/scatter_intrinsics.py) read their mask in a mask
        register, from integer lanes of the data's width, or of the index's
        where that is wider."""
        if (scatter := scatter_intrinsic(call)) is not None:
            return MASK_INDEX, scatter.wide
        parts = compress_expand(call)
        if parts is None or not compress_expand_legal(parts, self.policy.features):
            return None
        return parts.mask_index, element_bits(parts.typ)

    def whole_movmsk(self, typ: VectorType) -> tuple[str, IntegerType] | None:
        """`vpmovq2m`, `vpmovd2m` or `vpmovb2m` and a `kmov` for a mask of 512
        bits where ZMM registers may be used: its graph decides that only
        later, and `narrow_target_intrinsics()` takes it apart into the
        `movmsk` of the pieces where it does not take them."""
        if (
            not zmm_registers(self.policy)
            or not isinstance(typ.element_type, IntegerType)
            or element_bits(typ) * typ.num_elements != 512
        ):
            return None
        for name, (width, bits) in MASK_BITS.items():
            if width == element_bits(typ) and _zmm_mask_lanes(
                width, self.policy.features
            ):
                return name, IntegerType(bits)
        return None


_MOVMSKS = {
    8: ("llvm.x86.sse2.pmovmskb.128", VectorType(IntegerType(8), 16)),
    32: ("llvm.x86.sse.movmsk.ps", VectorType(typ_float, 4)),
    64: ("llvm.x86.sse2.movmsk.pd", VectorType(typ_double, 2)),
}
# The `movmsk` of 256 bits for that of each 128-bit one.
_WIDE_MOVMSKS = {
    "llvm.x86.sse2.pmovmskb.128": (
        "llvm.x86.avx2.pmovmskb",
        VectorType(IntegerType(8), 32),
    ),
    "llvm.x86.sse.movmsk.ps": ("llvm.x86.avx.movmsk.ps.256", VectorType(typ_float, 8)),
    "llvm.x86.sse2.movmsk.pd": (
        "llvm.x86.avx.movmsk.pd.256",
        VectorType(typ_double, 4),
    ),
}


def _join_movmsk_pair(_ctx: RewriteContext, operation: Operation) -> bool:
    """Make `movmsk(lo) | movmsk(hi) << lanes` of the two halves of a vector
    that stayed 256 bits, as `_sign_bits()` in isel/vector_masks.py builds
    a mask's bits, one `vmovmskps` and the like of the whole YMM register,
    as LLVM's `combineBitcastvXi1()` takes a 256-bit mask with AVX."""
    joined = _movmsk_pair(*g.data_inputs(operation))
    if joined is None:
        return False
    vector, name, typ = joined
    if g.value_type(vector) != typ:
        vector = build_value(
            operation.block,
            ops.I_BitCast,
            typ,
            (vector,),
            CastProperties(),
        )
    signature = FunctionType(IntegerType(32), (typ,), False)
    replace_pure(
        operation,
        build_call(
            operation.block,
            IntegerType(32),
            (
                build_constant(
                    function_of(operation),
                    declare_function(function_of(operation), name, signature),
                ),
                vector,
            ),
            build_call_properties(
                ops.I_BuiltinCall,
                {
                    "attributes": UNORDERED_ATTRIBUTES,
                    "function_type": signature,
                    "num_arguments": 1,
                    "argument_attributes": ((),),
                },
            ),
        ),
    )
    return True


R_JOIN_MOVMSK_PAIRS = RewriteRule(_join_movmsk_pair, operations=(ops.I_Or,))


def _movmsk_pair(low: Value, high: Value) -> tuple[Value, str, VectorType] | None:
    """The 256-bit vector whose halves `low` and `high << lanes` take the
    `movmsk` of, the name of its 256-bit `movmsk` and the type that takes."""
    shift = g.defining_op(high)
    if shift is None or shift.name is not ops.I_Shl or len(high.uses) != 1:
        return None
    high, amount = g.data_inputs(shift)
    halves = []
    for value in (low, high):
        call = g.defining_op(value)
        if call is None or call.name is not ops.I_BuiltinCall or len(value.uses) != 1:
            return None
        name = call.props(BuiltinCallProperties).callee_name
        arguments = g.call_arguments(call)
        # Only a 128-bit movmsk, not another call with an `or` and a shift
        # around it.
        if name not in _WIDE_MOVMSKS or len(arguments) != 1:
            return None
        (argument,) = arguments
        if g.matches(argument, ops.I_BitCast):
            argument = g.operation(argument).operands[0].value
        argument = _through_identities(argument)
        if not g.matches(argument, ops.I_ShuffleVector):
            return None
        shuffle = g.operation(argument)
        halves.append((name, g.data_inputs(shuffle)[0], g.vector_mask(argument)))
    (name, vector, low_mask), (high_name, high_vector, high_mask) = halves
    typ = g.value_type(vector)
    if (
        name not in _WIDE_MOVMSKS
        or high_name != name
        or high_vector is not vector
        or not isinstance(typ, VectorType)
        or element_bits(typ) * typ.num_elements != 256
    ):
        return None
    lanes = typ.num_elements // 2
    if (
        low_mask != tuple(range(lanes))
        or high_mask != tuple(range(lanes, 2 * lanes))
        or g.int_constant(amount) != _MOVMSKS_LANES[name]
    ):
        return None
    return vector, *_WIDE_MOVMSKS[name]


def _through_identities(value: Value) -> Value:
    """`value` without the shuffles that leave every lane of their first
    input in place, which legalization leaves between pieces."""
    while g.matches(value, ops.I_ShuffleVector):
        source = g.data_inputs(g.operation(value))[0]
        typ = g.value_type(value)
        if g.value_type(source) != typ or g.vector_mask(value) != tuple(
            range(typ.num_elements)  # ty: ignore[unresolved-attribute]
        ):
            break
        value = source
    return value


# The lanes of the 128-bit operand of each `movmsk`.
_MOVMSKS_LANES = {name: typ.num_elements for name, typ in _MOVMSKS.values()}


def _mask_compare(operation: Operation, features: X86Feature) -> bool:
    """Whether `operation` is a vector compare that only `sext` to its mask
    width reads, which selection makes as one packed mask."""
    if operation.name not in (ops.I_ICmp, ops.I_FCmp):
        return False
    width = compare_width(operation, features)
    if width is None:
        return False
    result = operation.results[0]
    return bool(result.uses) and all(
        isinstance(use, OpOperand)
        and use.owner.name is ops.I_SExt
        and _lane_bits(use.owner) == width
        for use in result.uses
    )


def _lane_bits(operation: Operation) -> int | None:
    typ = g.value_type(operation.results[0])
    return element_bits(typ) if isinstance(typ, VectorType) else None


_DIVISIONS = (ops.I_UDiv, ops.I_SDiv, ops.I_URem, ops.I_SRem)

# Operations whose selection keeps each lane in its 128-bit half of the
# register, so that the 256-bit forms of the same instructions select them
# for YMM pieces.
_YMM_LANEWISE = frozenset(
    (
        ops.I_Add,
        ops.I_Sub,
        ops.I_Mul,
        ops.I_And,
        ops.I_Or,
        ops.I_Xor,
        ops.I_Shl,
        ops.I_LShr,
        ops.I_AShr,
        ops.I_FAdd,
        ops.I_FSub,
        ops.I_FMul,
        ops.I_FDiv,
        ops.I_FNeg,
        ops.I_Freeze,
        ops.I_Load,
        ops.I_Store,
        *_CONSTANTS,
        *_DIVISIONS,
    )
)


_YMM_CONVERSIONS = frozenset(
    (
        ops.I_SIToFP,
        ops.I_UIToFP,
        ops.I_FPToSI,
        ops.I_FPToUI,
        ops.I_FPExt,
        ops.I_FPTrunc,
        ops.I_ZExt,
        ops.I_SExt,
        ops.I_Trunc,
    )
)


def _ymm_conversion(operation: Operation, features: X86Feature) -> bool:
    """Conversions with a 256-bit form: between i32 and float lanes of one
    width (`vcvtdq2ps`, `vcvttps2dq`, unsigned in two halves of 16 bits
    or native with AVX-512F/VL);
    from a vector of at most 128 bits to one of 256 (`vpmovzx`/`vpmovsx`,
    `vcvtps2pd`, `vcvtdq2pd` of signed or non-negative lanes, or
    `vcvtudq2pd` with AVX-512F/VL); and from 256
    bits to fewer (`vcvtpd2ps`, `vcvttpd2dq`, truncations in each half joined
    by a pack). Wider vectors convert in pieces of that size, taking halves
    of the narrower side apart or putting them together."""
    source = g.value_type(operation.operands[0].value)
    result = g.value_type(operation.results[0])
    if not isinstance(source, VectorType) or not isinstance(result, VectorType):
        return False
    if (
        lane_only(source)
        or lane_only(result)
        or typ_i1 in (source.element_type, result.element_type)
        or source.num_elements != result.num_elements
    ):
        return False
    name = operation.name
    unsigned_native = (
        X86Feature.FeatureAVX512 in features and X86Feature.FeatureVLX in features
    )
    if name is ops.I_FPToUI and not unsigned_native:
        return False
    narrow, wide = sorted((source, result), key=element_bits)
    if element_bits(narrow) == element_bits(wide):
        integer, floating = (
            (result, source)
            if name in (ops.I_FPToSI, ops.I_FPToUI)
            else (source, result)
        )
        return (
            name in (ops.I_SIToFP, ops.I_UIToFP, ops.I_FPToSI, ops.I_FPToUI)
            and integer.element_type == IntegerType(32)
            and floating.element_type is typ_float
        )
    s, r = source.element_type, result.element_type
    if name in (ops.I_ZExt, ops.I_SExt, ops.I_Trunc):
        return isinstance(s, IntegerType) and isinstance(r, IntegerType)
    if name is ops.I_FPExt:
        return s is typ_float and r is typ_double
    if name is ops.I_FPTrunc:
        return s is typ_double and r is typ_float
    if name in (ops.I_SIToFP, ops.I_UIToFP):
        signed = name is ops.I_SIToFP or bool(
            operation.props(ops.CastProperties).flags & FLAG_NNEG
        )
        return (signed or unsigned_native) and s == IntegerType(32) and r is typ_double
    if name in (ops.I_FPToSI, ops.I_FPToUI):
        return s is typ_double and r == IntegerType(32)
    return False


def _register_lane_bits(typ: VectorType) -> int | None:
    """`element_bits()` of `typ`, or None for a lane no X86 register holds."""
    try:
        return element_bits(typ)
    except ValueError:
        return None


def _ymm_operation(operation: Operation, features: X86Feature) -> bool:
    """Whether `operation` has a selection for YMM pieces (`_YMM_LANEWISE`,
    mask compares and their extensions, bitcasts between vectors, native
    lane-wise intrinsics, masked loads and stores, lane inserts and
    extracts)."""
    name = operation.name
    if name in _YMM_LANEWISE or name in (I_Gather, I_Scatter):
        return True
    if name in (ops.I_ICmp, ops.I_FCmp):
        return _mask_compare(operation, features)
    source = operation.operands[0].value.owner if operation.operands else None
    if (
        name is ops.I_SExt
        and isinstance(source, Operation)
        and _mask_compare(source, features)
    ):
        return True
    if name in _YMM_CONVERSIONS:
        return _ymm_conversion(operation, features)
    if name in (ops.I_BitCast, ops.I_PtrToInt, ops.I_IntToPtr):
        # Pointers are qword lanes: the casts between them and integers of
        # that width are bitcasts.
        # Lanes of other widths (`<2 x i128>`) are no YMM lanes.
        result_type = g.value_type(operation.results[0])
        return all(
            isinstance(t := g.value_type(v), VectorType)
            and isinstance(result_type, VectorType)
            and _register_lane_bits(t) is not None
            and _register_lane_bits(t) == _register_lane_bits(result_type)
            for v in (operation.results[0], operation.operands[0].value)
        ) or (
            name is ops.I_BitCast
            and all(
                isinstance(g.value_type(v), VectorType)
                for v in (operation.results[0], operation.operands[0].value)
            )
        )
    if name is ops.I_BuiltinCall and masked_kind(operation) in (
        MaskedKind.LOAD,
        MaskedKind.STORE,
    ):
        # `vmaskmovps` and the rest, kept by `masked_memory_legality()`.
        return True
    if name is ops.I_BuiltinCall:
        if (parts := compress_expand(operation)) is not None:
            return vector_bits(parts.typ) == 256 and compress_expand_legal(
                parts, features
            )
        target = operation.props(BuiltinCallProperties).callee_name
        if target in TARGET_INSTRUCTIONS:
            # An AVX2 intrinsic of 256 bits is its YMM instruction.
            return TARGET_INSTRUCTIONS[target][1] == 256
        if (intrinsic := SIMD_INTRINSICS.get(target)) is not None:
            # One of 512 bits becomes two of 256 (`split_simd_intrinsic()`).
            return intrinsic.bits == 256 or (
                intrinsic.bits == 512
                and intrinsic.narrower is not None
                and SIMD_INTRINSICS[intrinsic.narrower].feature in features
            )
        if target in CARRYLESS_MULTIPLY:
            return CARRYLESS_MULTIPLY[target] == 256
        if target in AES_INSTRUCTIONS:
            return AES_INSTRUCTIONS[target][1] == 256
        if target in TERNARY_LOGIC:
            return TERNARY_LOGIC[target] == 256
        if target in PMADD_INTRINSICS:
            # One of ZMM registers becomes two of YMM ones
            # (`narrow_target_intrinsics()`).
            return PMADD_INTRINSICS[target] in (8, 16)
        if target in MASK_BITS:
            return True  # The `movmsk` of its pieces.
        if target in MASK_LANES:
            return True  # Compares of its pieces (`_narrow_mask_lanes()`).
        if target.startswith("llvm.vector.reduce."):
            # The halves added first (`_fold_halves()`), then as for 128.
            return target.split(".")[3] in ("add", "and", "or", "xor") and all(
                isinstance(g.value_type(v), VectorType)
                and isinstance(g.value_type(v).element_type, IntegerType)  # ty: ignore[unresolved-attribute]
                for v in g.call_arguments(operation)
            )
        return lane_intrinsic(target) is not None and _native_intrinsic(
            operation, target, features
        )
    if name is ops.I_ShuffleVector:
        return (
            _broadcast(operation)
            or _shuffle_plans(operation, features) is not None
            or _column_lanes(operation, 256) is not None
        )
    # Lane inserts and extracts: at a constant index in the 128-bit half that
    # holds the lane, which vextracti128 takes out (and vinserti128 puts
    # back); the scalar a broadcast repeats. At a variable index through a
    # stack slot, which takes the pieces whatever their width
    # (OperationAction.STACK).
    return name in (ops.I_InsertElement, ops.I_ExtractElement)


def _avx_operation(operation: Operation, features: X86Feature) -> bool:
    """Whether `operation` has a selection for YMM pieces with AVX but not
    AVX2, whose YMM instructions work on floating-point lanes only, besides
    memory accesses, moves and what takes halves apart or joins them."""
    name = operation.name
    types = _vector_types(operation)
    floating = all(t.element_type in (typ_float, typ_double) for t in types)
    if name in (ops.I_Load, ops.I_Store, ops.I_Freeze, *_CONSTANTS):
        return True
    if name in (ops.I_FAdd, ops.I_FSub, ops.I_FMul, ops.I_FDiv, ops.I_FNeg):
        return floating
    if name in (ops.I_ExtractElement, ops.I_BitCast):
        return _ymm_operation(operation, features)
    if name in (ops.I_FPExt, ops.I_FPTrunc):
        return _ymm_conversion(operation, features)
    if name in (ops.I_SIToFP, ops.I_FPToSI):
        return _ymm_conversion(operation, features)
    if name is ops.I_BuiltinCall:
        target = operation.props(BuiltinCallProperties).callee_name
        return _intrinsic_needs(operation, features) == 256 or (
            floating
            and target.removeprefix("llvm.").split(".")[0] in ("sqrt", "fabs")
            and _ymm_operation(operation, features)
        )
    return False


# Lane-wise operations whose AVX-512 form works on ZMM registers lane by lane.
_ZMM_LANEWISE = frozenset(
    (
        ops.I_Add,
        ops.I_Sub,
        ops.I_And,
        ops.I_Or,
        ops.I_Xor,
        ops.I_FAdd,
        ops.I_FSub,
        ops.I_FMul,
        ops.I_FDiv,
        ops.I_FNeg,
        ops.I_Freeze,
        ops.I_Load,
        ops.I_Store,
        *_CONSTANTS,
    )
)

# The lane-wise intrinsics that have such a form: floating-point ones, and
# integer ones whose 128-bit form is one instruction.
_ZMM_INTRINSICS = frozenset(
    (
        "fmuladd",
        "fma",
        "sqrt",
        "fabs",
        "smax",
        "smin",
        "umax",
        "umin",
        "abs",
        "sadd",
        "uadd",
        "ssub",
        "usub",
    )
)

# Conversions between a vector of at most 256 bits and one of 512.
_ZMM_CONVERSIONS = frozenset(
    (
        ops.I_SIToFP,
        ops.I_UIToFP,
        ops.I_FPToSI,
        ops.I_FPToUI,
        ops.I_FPExt,
        ops.I_FPTrunc,
        ops.I_ZExt,
        ops.I_SExt,
        ops.I_Trunc,
    )
)


def _zmm_conversion(operation: Operation, features: X86Feature) -> bool:
    """Conversions with an AVX-512 form of ZMM registers: those between i32
    and float or double lanes, float and double lanes (`vcvt*`), integer
    extensions from a vector of at most 256 bits (`vpmovsx`, `vpmovzx`), and
    truncations to one (`vpmov*`), each in one instruction."""
    source = g.value_type(operation.operands[0].value)
    result = g.value_type(operation.results[0])
    if not isinstance(source, VectorType) or not isinstance(result, VectorType):
        return False
    if (
        lane_only(source)
        or lane_only(result)
        or typ_i1 in (source.element_type, result.element_type)
        or source.num_elements != result.num_elements
    ):
        return False
    name = operation.name
    s, r = source.element_type, result.element_type
    if name in (ops.I_ZExt, ops.I_SExt, ops.I_Trunc):
        return (
            isinstance(s, IntegerType)
            and isinstance(r, IntegerType)
            and (max(s.bits, r.bits) >= 32 or X86Feature.FeatureBWI in features)
        )
    if name is ops.I_FPExt:
        return s is typ_float and r is typ_double
    if name is ops.I_FPTrunc:
        return s is typ_double and r is typ_float
    if name in (ops.I_SIToFP, ops.I_UIToFP):
        return s == IntegerType(32) and r in (typ_float, typ_double)
    if name in (ops.I_FPToSI, ops.I_FPToUI):
        return s in (typ_float, typ_double) and r == IntegerType(32)
    return False


def _zmm_broadcast_source(operation: Operation) -> bool:
    """Whether `operation` puts a scalar into lane 0 of an undefined vector
    of 512 bits that only splats of that lane read: the start of a splat,
    which selection takes the scalar of (`vpbroadcast`)."""
    if operation.name is not ops.I_InsertElement:
        return False
    vector, _, index = g.data_inputs(operation)
    return (
        g.is_undef_or_poison(vector)
        and g.int_constant(index) == 0
        and all(
            isinstance(use, OpOperand) and _zmm_broadcast(use.owner)
            for use in g.data_uses(operation.results[0])
        )
    )


def _zmm_broadcast(operation: Operation) -> bool:
    """Whether `operation` repeats lane 0 of such an insert in all lanes of
    a 512-bit vector."""
    if operation.name is not ops.I_ShuffleVector:
        return False
    source = g.data_inputs(operation)[0]
    mask = g.vector_mask(operation.results[0])
    insert = source.owner
    return (
        mask is not None
        and all(lane in (None, 0) for lane in mask)
        and isinstance(insert, Operation)
        and insert.name is ops.I_InsertElement
        and g.is_undef_or_poison(g.data_inputs(insert)[0])
        and g.int_constant(g.data_inputs(insert)[2]) == 0
    )


def _zmm_mask_lanes(width: int, features: X86Feature) -> bool:
    """Whether selection can move a ZMM vector's mask to and from lanes.

    Mask copies and spills use KMOVQ, which needs BW. VPMOVD/Q2M and
    VPMOVM2D/Q also need DQ.
    """
    return X86Feature.FeatureBWI in features and (
        width < 32 or X86Feature.FeatureDQI in features
    )


def _zmm_mask_compare(operation: Operation, features: X86Feature) -> bool:
    width = compare_width(operation, features)
    return (
        width is not None
        and _zmm_mask_lanes(width, features)
        and _mask_compare(operation, features)
    )


def _zmm_operation(operation: Operation, features: X86Feature) -> bool:
    """Whether `operation` has a selection for ZMM pieces: what
    `_ZMM_LANEWISE` lists, products of word, dword and qword lanes
    (`vpmullw`, `vpmulld`, `vpmullq`), shifts of such lanes, bitcasts
    between vectors, the lane-wise intrinsics of `_ZMM_INTRINSICS` and the
    512-bit ones of `SIMD_INTRINSICS`, integer
    add/and/or/xor reductions, conversions (`_zmm_conversion()`), splats of
    a scalar, a scalar put into lane 0 of zeros, the shuffles that join or
    take apart 256-bit halves, those that truncate wider lanes
    (`zmm_truncation()`) and those that repeat the start of a narrow vector
    (`zmm_unit_broadcast()`). The AVX-512 form of a lane-wise one works
    on the whole register, lane by lane, so the 128-bit selection of the
    operation means the same with it (`zmm_form()` in
    x86/isel/_isel_vectors.py)."""
    name = operation.name
    result = (
        g.value_type(operation.results[0])
        if operation.results and operation.results[0].type is not type_state
        else None
    )
    width = (
        element_bits(result)
        if isinstance(result, VectorType)
        and result.element_type != typ_i1
        and not lane_only(result)
        else None
    )
    has_bw = X86Feature.FeatureBWI in features
    if name is I_Gather:
        # A YMM register of data does not ask for ZMM ones by itself: only a
        # graph that needs them anyway takes it (`_component_policy()`).
        return gather_zmm_legal(operation, features) and not gather_wide_index(
            operation
        )
    if name is I_Scatter:
        return True
    if name in _ZMM_LANEWISE:
        return not (
            name in (ops.I_Add, ops.I_Sub) and width in (8, 16) and not has_bw
        ) and not (
            name in (ops.I_Load, ops.I_Store)
            and operation.props(ops.MemoryAccessProperties).ordering is not None
        )
    if name in (ops.I_Mul, ops.I_Shl, ops.I_LShr, ops.I_AShr):
        # The others the policy unrolls (`_unroll()`).
        return (
            width == 32
            or (width == 16 and has_bw)
            or (
                width == 64
                and (name is not ops.I_Mul or X86Feature.FeatureDQI in features)
            )
        )
    if name in _DIVISIONS:
        # Packed multiply-high for a single divisor shared by all lanes
        # (`select_constant_divrem()`), including synthesized qword products.
        return (
            width == 32
            or (width == 16 and has_bw)
            or (width == 64 and _zmm_qword_divrem(operation, features))
        ) and _splat_divisor(operation) is not None
    if name in (ops.I_ICmp, ops.I_FCmp):
        # Into a mask register, the mask's lanes from there (`vpmovm2*`).
        return _zmm_mask_compare(operation, features)
    source = operation.operands[0].value.owner if operation.operands else None
    if (
        name is ops.I_SExt
        and isinstance(source, Operation)
        and source.name in (ops.I_ICmp, ops.I_FCmp)
        and _zmm_mask_compare(source, features)
    ):
        return True
    if name in _ZMM_CONVERSIONS:
        return _zmm_conversion(operation, features)
    if name is ops.I_ExtractElement:
        # A lane at a constant index from the 128 bits that hold it, at a
        # variable one through a stack slot (OperationAction.STACK).
        return True
    if name is ops.I_InsertElement:
        # At a constant index into the 128 bits that hold the lane, at a
        # variable one through a stack slot.
        return True
    if name is ops.I_ShuffleVector:
        return (
            (_zmm_broadcast(operation) and (width not in (8, 16) or has_bw))
            or zmm_subvector(operation) is not None
            or zmm_zero_upper(operation) is not None
            or _shuffle_plans(operation, features, 512) is not None
            or zmm_truncation(operation, features) is not None
            or zmm_unit_broadcast(operation, features) is not None
        )
    if name in (ops.I_BitCast, ops.I_PtrToInt, ops.I_IntToPtr):
        # Between vectors of qword lanes or of any lanes: the same register.
        return all(
            isinstance(g.value_type(v), VectorType)
            for v in (operation.results[0], operation.operands[0].value)
        ) and (
            name is ops.I_BitCast
            or element_bits(g.value_type(operation.results[0]))  # ty: ignore[invalid-argument-type]
            == element_bits(g.value_type(operation.operands[0].value))  # ty: ignore[invalid-argument-type]
        )
    if name is ops.I_BuiltinCall:
        if masked_kind(operation) in (MaskedKind.LOAD, MaskedKind.STORE):
            # Under a mask register as write mask; the policy keeps those of
            # 32- and 64-bit lanes (`masked_memory_legality()`), those of
            # bytes come from x86/isel/masked_byte_gather.py.
            *_, typ = masked_parts(operation)
            return _zmm_mask_lanes(element_bits(typ), features)
        target = operation.props(BuiltinCallProperties).callee_name
        if (parts := compress_expand(operation)) is not None:
            return vector_bits(parts.typ) == 512 and compress_expand_legal(
                parts, features
            )
        if (intrinsic := SIMD_INTRINSICS.get(target)) is not None:
            return intrinsic.bits == 512 and intrinsic.feature in features
        if target in PMADD_INTRINSICS:
            return PMADD_INTRINSICS[target] == 16 and has_bw
        if target in MASK_BITS:
            return _zmm_mask_lanes(MASK_BITS[target][0], features)
        if target in MASK_LANES:
            width, lanes = MASK_LANES[target]
            return width * lanes == 512 and _zmm_mask_lanes(width, features)
        if target in TRUNCATING_STORES:
            wide, *_, bits = TRUNCATING_STORES[target]
            return bits == 512 and (wide != 16 or has_bw)
        if target in CARRYLESS_MULTIPLY:
            return CARRYLESS_MULTIPLY[target] == 512
        if target in TERNARY_LOGIC:
            return TERNARY_LOGIC[target] == 512
        if target in AES_INSTRUCTIONS:
            return AES_INSTRUCTIONS[target][1] == 512
        if target.startswith("llvm.vector.reduce."):
            # The upper half onto the lower one, then as for 256 bits.
            (source,) = g.call_arguments(operation)
            typ = g.value_type(source)
            kind = target.split(".")[3]
            return (
                isinstance(typ, VectorType)
                and isinstance(typ.element_type, IntegerType)
                and kind in ("add", "and", "or", "xor")
                and (kind != "add" or has_bw or typ.element_type.bits >= 32)
            )
        return (
            lane_intrinsic(target) is not None
            and target.removeprefix("llvm.").split(".")[0] in _ZMM_INTRINSICS
            and (width not in (8, 16) or has_bw)
            and _native_intrinsic(operation, target, features)
        )
    return False


def _column_lanes(operation: Operation, piece_bits: int) -> int | None:
    """The lanes of each result piece of a shuffle whose values are whole
    pieces of `piece_bits` bits, where each such piece is a column of a
    transpose: every lane from a different source piece, all at one lane
    index (`_transpose()` in isel/vector_legalize.py). None for any other
    shuffle."""
    result = g.value_type(operation.results[0])
    source = g.value_type(operation.operands[0].value)
    mask = g.vector_mask(operation.results[0])
    if (
        not isinstance(result, VectorType)
        or not isinstance(source, VectorType)
        or result.element_type == typ_i1
        or mask is None
    ):
        return None
    lanes = piece_bits // element_bits(result)
    if lanes < 2 or result.num_elements % lanes or source.num_elements % lanes:
        return None
    for first in range(0, result.num_elements, lanes):
        chunk = mask[first : first + lanes]
        if any(lane is None for lane in chunk):
            return None
        pieces = {lane // lanes for lane in chunk if lane is not None}
        positions = {lane % lanes for lane in chunk if lane is not None}
        if len(pieces) != lanes or len(positions) != 1:
            return None
    return lanes


def _shuffle_plans(
    operation: Operation, features: X86Feature, bits: int = 256
) -> list[Plan] | None:
    """The plans of a shuffle whose result and inputs are whole pieces of
    `bits` bits, 256 or 512, one per result piece and for one that reads more
    than two pieces one per two-input shuffle of `_fold_steps()`
    (`plan_shuffle()`), or `None` where a piece has no plan. For 256 bits
    also where a piece leaves its upper half undefined (128-bit pieces
    serve what reads it better)."""
    result_type = g.value_type(operation.results[0])
    inputs = g.data_inputs(operation)[:2]
    source_type = g.value_type(inputs[0])
    mask = g.vector_mask(operation.results[0])
    if (
        mask is None
        or not isinstance(result_type, VectorType)
        or not isinstance(source_type, VectorType)
        or result_type.element_type == typ_i1
    ):
        return None
    width = element_bits(result_type)
    if (width * result_type.num_elements) % bits or (
        width * source_type.num_elements
    ) % bits:
        return None
    lanes = bits // width
    plans: list[Plan] = []
    folded = False
    for start in range(0, len(mask), lanes):
        steps = _piece_steps(mask[start : start + lanes], inputs, lanes)
        if bits == 256 and all(lane is None for lane in steps[-1][lanes // 2 :]):
            # An undefined upper half: what reads it needs the lower half
            # only, which 128-bit pieces give, as a reduction tree's steps.
            return None
        folded = folded or len(steps) > 1
        for step in steps:
            plan = plan_shuffle(step, width, features)
            if plan is None:
                return None
            plans.append(plan)
    if (
        bits == 256
        and (folded or width < 32)
        and _halves_price(mask, inputs, lanes, features)
        <= sum(map(shuffle_price, plans))
    ):
        # 128-bit halves do better (`narrow_lanes()`), as the unpacks of
        # bytes do for an interleave of two vectors. Those of dwords share
        # their steps within the halves in pairs (R_SHARED_YMM_INTERLEAVES).
        return None
    return plans


def _piece_steps(
    mask: Sequence[int | None], inputs: list[Value], lanes: int
) -> list[tuple[int | None, ...]]:
    """The two-input shuffles of pieces of `lanes` lanes that make a result
    piece, whose lanes `mask` names in `inputs`. A piece reads the pieces in
    the order generic legalization gives them (`_shuffle()` of
    isel/vector_legalize.py): the first it reads is the first input."""
    count = g.value_type(inputs[0]).num_elements  # ty: ignore[unresolved-attribute]
    pieces: list[tuple[Value, int]] = []
    piece_mask: list[int | None] = []
    for lane in mask:
        if lane is None or g.is_undef_or_poison(inputs[lane // count]):
            piece_mask.append(None)
            continue
        piece = (inputs[lane // count], lane % count // lanes)
        if piece not in pieces:
            pieces.append(piece)
        piece_mask.append(lane % lanes + lanes * pieces.index(piece))
    return _fold_steps(piece_mask, lanes)


def _chunk_plans(
    mask: Sequence[int | None],
    inputs: list[Value],
    width: int,
    features: X86Feature,
) -> list[Plan | None]:
    """The plans of a shuffle of `width`-bit lanes on XMM registers, without
    what takes wider registers apart or puts them together; None for a
    shuffle without SSSE3 that has none."""
    lanes = 128 // width
    plans: list[Plan | None] = []
    for start in range(0, len(mask), lanes):
        chunk = mask[start : start + lanes]
        padded = (*chunk, *([None] * (lanes - len(chunk))))
        plans += [
            plan_shuffle(step, width, features)
            for step in _piece_steps(padded, inputs, lanes)
        ]
    return plans


def _halves_price(
    mask: tuple[int | None, ...],
    inputs: list[Value],
    lanes: int,
    features: X86Feature,
) -> int:
    """The price, as `shuffle_price()` counts, of a shuffle on 128-bit
    halves: one `vextracti128` per upper source half it reads, the shuffles
    of the halves, and a `vinserti128` per 256-bit result piece, of `lanes`
    lanes."""
    half = lanes // 2
    count = g.value_type(inputs[0]).num_elements  # ty: ignore[unresolved-attribute]
    upper = {
        (lane // count, lane % count // half)
        for lane in mask
        if lane is not None
        and not g.is_undef_or_poison(inputs[lane // count])
        and lane % count // half % 2
    }
    shuffles = sum(
        shuffle_price(plan)
        for plan in _chunk_plans(mask, inputs, 256 // lanes, features)
        if plan is not None
    )
    return 2 * len(upper) + shuffles + 2 * (len(mask) // lanes)


def _fold_steps(mask: list[int | None], lanes: int) -> list[tuple[int | None, ...]]:
    """The masks of the two-input shuffles that generic legalization makes of
    a result piece reading `mask`'s pieces (lane `lanes * k + i` is lane i
    of the k-th piece it reads, `_fold_sources()` of isel/vector_legalize.py):
    the first two pieces, then each further one into the lanes placed."""
    count = max((lane // lanes for lane in mask if lane is not None), default=0) + 1
    if count <= 2:
        return [tuple(mask)]
    steps = [
        tuple(None if lane is None or lane >= 2 * lanes else lane for lane in mask)
    ]
    for piece in range(2, count):
        steps.append(
            tuple(
                None
                if lane is None or lane // lanes > piece
                else lanes + lane % lanes
                if lane // lanes == piece
                else i
                for i, lane in enumerate(mask)
            )
        )
    return steps


def _whole_ymm(value: Value) -> bool:
    typ = g.value_type(value)
    return isinstance(typ, VectorType) and element_bits(typ) * typ.num_elements == 256


def _broadcast_source(operation: Operation) -> bool:
    """Whether `operation` puts a scalar into lane 0 of an undefined 256-bit
    vector, the start of a splat."""
    if operation.name is not ops.I_InsertElement:
        return False
    vector, _, index = g.data_inputs(operation)
    return (
        _whole_ymm(operation.results[0])
        and g.is_undef_or_poison(vector)
        and g.int_constant(index) == 0
    )


def _broadcast(operation: Operation) -> bool:
    """Whether `operation` repeats lane 0 of such an insert in all lanes of a
    256-bit vector: `vpbroadcast`/`vbroadcastss` of the scalar; or one lane
    of a vector of at most 128 bits (`lane_splat()`)."""
    if operation.name is not ops.I_ShuffleVector or not _whole_ymm(
        operation.results[0]
    ):
        return False
    source = g.data_inputs(operation)[0]
    mask = g.vector_mask(operation.results[0])
    if mask is None:
        return False
    if (
        all(lane in (None, 0) for lane in mask)
        and isinstance(source.owner, Operation)
        and _broadcast_source(source.owner)
    ):
        return True
    typ = g.value_type(source)
    return (
        isinstance(typ, VectorType)
        and lane_splat(mask, element_bits(typ), typ.num_elements) is not None
    )


def _zmm_qword_divrem(operation: Operation, features: X86Feature) -> bool:
    return operation.name is ops.I_UDiv or (
        operation.name is ops.I_URem and X86Feature.FeatureDQI in features
    )


def _splat_divisor(operation: Operation) -> int | None:
    """The divisor of every lane of a vector division, nonzero; `None` for
    differing or unknown ones."""
    constant = g.payload(g.data_inputs(operation)[1])
    if not isinstance(constant, ConstantVector):
        return None
    values = {
        lane.value if isinstance(lane, ConstantInt) else None
        for lane in constant.operands
    }
    if len(values) != 1:
        return None
    value = values.pop()
    return value or None


def _cheap_insert(typ: VectorType, features: X86Feature) -> bool:
    """Whether selection inserts a lane of `typ` in one instruction: qword
    lanes by shufpd, word lanes by pinsrw, others with SSE4.1's pinsrb/d/q
    and insertps."""
    bits = element_bits(typ)
    return bits in (16, 64) or X86Feature.FeatureSSE41 in features


class X86VectorLegalization(VectorLegalizationPolicy):
    """Vectors of 32, 64 or 128 bits are legal, one XMM register. Wider ones
    split into 128-bit pieces and a final 32- or 64-bit one; a lane-wise
    operation on them works on chunks of lanes that fit one piece of every
    operand (`chunk_lanes()`), and must have a packed form there."""

    __slots__ = (
        "allow_zmm",
        "cuts",
        "features",
        "narrow_zmm",
        "split_gather_lane_stores",
        "ymm",
        "zmm",
    )

    def __init__(
        self,
        features: X86Feature,
        *,
        ymm: bool = False,
        zmm: bool = False,
        allow_zmm: bool = False,
        narrow_zmm: bool = False,
        split_gather_lane_stores: bool = False,
        cuts: GraphCuts | None = None,
    ) -> None:
        self.features = features
        # 256-bit pieces in YMM registers (`for_component()`).
        self.ymm = ymm or zmm
        # 512-bit pieces in ZMM registers, and 256-bit vectors in YMM ones.
        self.zmm = zmm
        self.allow_zmm = allow_zmm
        # With ZMM pieces, operations without a ZMM form work on chunks.
        self.narrow_zmm = narrow_zmm
        self.split_gather_lane_stores = split_gather_lane_stores
        # Where `cut_misfits()` took graphs apart.
        self.cuts = GraphCuts() if cuts is None else cuts

    @property
    def bridges(self) -> AbstractSet[Operation]:
        return self.cuts.bridges

    def for_component(
        self, component: list[Operation], arguments: list[Value], layout: DataLayout
    ) -> VectorLegalizationPolicy:
        return _component_policy(self, component, arguments, layout)

    def native_saturation(self, kind: str, typ: VectorType) -> bool:
        """SSE2's `padds`, `paddus`, `psubs` and `psubus` of bytes and words."""
        return (
            isinstance(typ.element_type, IntegerType)
            and saturation_opcode(f"{kind}.sat", typ.element_type.bits) is not None
        )

    def native_minmax(self, kind: str, typ: VectorType) -> bool:
        return (
            isinstance(typ.element_type, IntegerType)
            and minmax_opcode(kind, typ.element_type.bits, self.features) is not None
        )

    def type_action(self, typ: VectorType, layout: DataLayout) -> TypeAction:
        """Vectors of 32, 64 or 128 bits (256 with YMM pieces) of 8- to
        64-bit lanes are legal, wider ones split, and those of another width
        widen their last piece to the next legal one (`pieces()`), as LLVM
        widens every short x86 vector. `<N x i1>` masks are legal where a
        compare makes them for its extensions (`operation_action()` rejects
        the others)."""
        if typ.element_type == typ_i1:
            return TypeAction.LEGAL
        if lane_only(typ):
            return TypeAction.SCALARIZE
        parts = self.pieces(typ, layout)
        if parts == (typ,):
            return TypeAction.LEGAL
        lanes = sum(t.num_elements for t in parts if isinstance(t, VectorType))
        return TypeAction.SPLIT if lanes == typ.num_elements else TypeAction.WIDEN

    def operation_action(
        self, operation: Operation, layout: DataLayout
    ) -> OperationAction:
        if (
            _shuffle_reduction(operation, self.features)
            or _expanded_minmax(operation, self.features)
            or _expanded_abs(operation, self.features)
            or _expanded_saturation(operation, self.features)
        ):
            return OperationAction.EXPAND
        if (
            operation.name in (ops.I_ExtractElement, ops.I_InsertElement)
            and g.int_constant(operation.operands[-1].value) is None
        ):
            # Through the stack, as LLVM's x86 lowering leaves them
            # (LowerEXTRACT_VECTOR_ELT, LowerINSERT_VECTOR_ELT).
            return OperationAction.STACK
        return (
            OperationAction.UNROLL
            if self._unroll(operation, layout)
            else OperationAction.LEGAL
        )

    def _unroll(self, operation: Operation, layout: DataLayout) -> bool:
        if operation.name in _CONSTANTS:
            return False
        if operation.name in (I_Gather, I_Scatter):
            # Their indexed memory forms cover the chunks of legal pieces.
            return False
        # A compare whose mask its sign extensions read, and those
        # extensions: one packed compare (isel/vector_masks.py).
        mask = _mask_compare(operation, self.features) or (
            operation.name is ops.I_SExt
            and isinstance(source := operation.operands[0].value.owner, Operation)
            and _mask_compare(source, self.features)
        )
        inputs = g.data_inputs(operation)
        if operation.name is ops.I_ShuffleVector:
            inputs = inputs[:2]  # The mask is an opaque constant, not vector data.
        vectors: list[VectorType] = []
        for value in (*operation.results, *inputs):
            if value.type is type_state:
                continue
            shape = g.value_type(value)
            if not isinstance(shape, VectorType):
                continue
            if shape.scalable:
                raise ValueError("X86 scalable vectors are not supported")
            if shape.element_type == typ_i1:
                if mask:
                    continue  # The mask has the lanes of the compare's operands.
                return True
            if self.type_action(shape, layout) is TypeAction.SCALARIZE:
                return True
            vectors.append(shape)
        if operation.name is ops.I_BuiltinCall:
            name = operation.props(BuiltinCallProperties).callee_name
            if name.startswith("llvm.vector.reduce."):
                # Integer add/and/or/xor reduce in one register (selection's
                # `_integer_reduce()`), split vectors after combining pieces.
                return not (
                    name.split(".")[3] in ("add", "and", "or", "xor")
                    and vectors
                    and isinstance(vectors[0].element_type, IntegerType)
                )
            if lane_intrinsic(name) is not None and not _native_intrinsic(
                operation, name, self.features
            ):
                return True
            if name.startswith("llvm.x86."):
                # Taken as it is, on legal types (`_check_target_intrinsics()`
                # in isel/vector_legalize.py): its lanes need not line up, as
                # PSADBW's quadwords of bytes do not.
                return False
        if not operation.results or operation.results[0].type is type_state:
            return False
        typ = g.value_type(operation.results[0])
        if not isinstance(typ, VectorType):
            return False
        if operation.name is ops.I_BitCast and isinstance(
            g.value_type(operation.operands[0].value), VectorType
        ):
            # Regrouping bits preserves the register width. Applying the
            # lane-wise chunk check would reject e.g. <2 x i64> to <16 x i8>
            # because two byte lanes are smaller than a legal vector.
            return False
        if operation.name is ops.I_FRem:
            return True  # Lane by lane `fmod` calls (x86/isel/lower_generic.py).
        if not mask and operation.name in (
            ops.I_ICmp,
            ops.I_FCmp,
            ops.I_Select,
            ops.I_GetElementPtr,
        ):
            return True
        # Packed multiply-high sequences for one divisor in all lanes
        # (`select_constant_divrem()`). Synthesized qword products need ZMM.
        if operation.name in _DIVISIONS:
            width = element_bits(typ)
            qword = (
                self.zmm
                and width == 64
                and _widest_bits(operation) >= 512
                and _zmm_qword_divrem(operation, self.features)
            )
            if (width not in (8, 16, 32) and not qword) or _splat_divisor(
                operation
            ) is None:
                return True
        if (
            operation.name is ops.I_InsertElement
            and element_bits(typ) * typ.num_elements > 128
            and not g.is_undef_or_poison(inputs[0])
            and not _cheap_insert(typ, self.features)
        ):
            # Building a split vector lane by lane costs a mask, shift and or
            # per lane in pieces on SSE2; its lanes are better off scalar. An
            # insert into poison, the start of a splat, is one move.
            return True
        if (
            operation.name in _PACKED_LANEWISE
            or operation.name in _DIVISIONS
            or operation.name is ops.I_BuiltinCall
            or mask
        ):
            lanes = chunk_lanes(self, layout, vectors)
            # A loaded source's lanes are better loaded extended one by one.
            extension = operation.name in (ops.I_ZExt, ops.I_SExt) and not g.matches(
                inputs[0], ops.I_Load
            )
            for number, shape in enumerate(vectors):
                chunk = element_bits(shape) * lanes
                # An extension's source chunk narrower than a register is
                # the low lanes of a wider one, extended in the register
                # (`_extend_in_register()` in isel/vector_legalize.py); the
                # result comes first.
                if extension and number and chunk < 32:
                    continue
                if not _legal_bits(chunk, self.ymm, self.zmm):
                    return True
        if operation.name in (ops.I_SIToFP, ops.I_UIToFP):
            source = g.value_type(operation.operands[0].value)
            assert isinstance(source, VectorType)
            if source.element_type != IntegerType(32):
                return True
        if operation.name in (
            ops.I_FPToSI,
            ops.I_FPToUI,
        ) and typ.element_type != IntegerType(32):
            return True
        if operation.name in (ops.I_Shl, ops.I_LShr, ops.I_AShr):
            # Constants, independent hardware counts, or a scalar splat
            # whose low-qword count can feed the uniform packed form.
            count_value = operation.operands[1].value
            counts = g.payload(count_value)
            bits = element_bits(typ)
            zmm = self.zmm and bits * typ.num_elements >= 512
            variable = variable_shift_opcode(
                operation.name, bits, self.features, zmm=zmm
            )
            if not isinstance(counts, ConstantVector) or not all(
                isinstance(v, ConstantInt) for v in counts.operands
            ):
                return variable is None and not (
                    uniform_shift_opcode(operation.name, bits, self.features, zmm=zmm)
                    is not None
                    and scalar_splat(count_value) is not None
                )
            if (
                variable is None
                and len(
                    {v.value for v in counts.operands if isinstance(v, ConstantInt)}
                )
                != 1
            ):
                lanes = chunk_lanes(self, layout, vectors)
                if not (
                    (bits == 16 and word_shift_multiply(operation.name, self.features))
                    or (
                        bits == 64
                        and operation.name is not ops.I_AShr
                        and min(lanes, typ.num_elements) == 2
                    )
                ):
                    return True
        return False

    def target_intrinsic(self, name: str) -> bool:
        return name.startswith("llvm.x86.")

    def narrow_lanes(self, operation: Operation, layout: DataLayout) -> int | None:
        """With YMM pieces, a lane-wise operation or a shuffle on a vector of
        256 bits or more that has no 256-bit form (`_ymm_operation()`) works
        on chunks of 128 bits, which `vextracti128` takes out and
        `vinserti128` puts together, as LLVM's x86 lowering splits such
        operations into halves. A chunk of a vector of 256 bits or more must
        be one of its halves. With `narrow_zmm`, one on a vector of 512 bits
        or more without a 512-bit form (`_zmm_operation()`) works on chunks
        of 256 bits where it has a form for those, else of 128."""
        if not self.ymm:
            return None
        wide = self.zmm and _widest_bits(operation) >= 512
        if wide and (not self.narrow_zmm or _zmm_operation(operation, self.features)):
            return None
        name = operation.name
        if not (
            name in _PACKED_LANEWISE
            or name is ops.I_ShuffleVector
            or (
                name is ops.I_BuiltinCall
                and lane_intrinsic(
                    target := operation.props(BuiltinCallProperties).callee_name
                )
                is not None
                and _native_intrinsic(operation, target, self.features)
            )
        ):
            return None
        inputs = g.data_inputs(operation)
        if name is ops.I_ShuffleVector:
            inputs = inputs[:2]
        vectors = [
            t
            for v in (*operation.results, *inputs)
            if v.type is not type_state
            and isinstance(t := g.value_type(v), VectorType)
            and t.element_type != typ_i1
        ]
        if (
            not vectors
            or any(lane_only(t) for t in vectors)
            or max(element_bits(t) * t.num_elements for t in vectors) < 256
        ):
            return None
        native = _ymm_operation(operation, self.features)
        if native and not wide:
            return None
        if wide and native and name is not ops.I_ShuffleVector:
            lanes = min(256 // element_bits(t) for t in vectors)
            if all(
                element_bits(t) * lanes
                in (128, min(256, element_bits(t) * t.num_elements))
                for t in vectors
            ):
                return lanes
        lanes = min(128 // element_bits(t) for t in vectors)
        if any(
            element_bits(t) * t.num_elements >= 256 and element_bits(t) * lanes != 128
            for t in vectors
        ):
            # A chunk of a wide vector would be less than a half, which no
            # instruction takes out of a YMM register.
            return None
        return lanes

    def interleave_lanes(self, typ: VectorType) -> int:
        """`vpunpck*` of YMM and ZMM registers interleave each 128-bit part by
        itself."""
        if element_bits(typ) * typ.num_elements in (256, 512):
            return 128 // element_bits(typ)
        return typ.num_elements

    def carried_lanes(self, element: Type) -> int:
        """Half the registers lanes of `element` take: 15 general purpose
        ones for integers, 16 XMM registers for floating-point lanes, 32
        where AVX-512 gives xmm16 to xmm31 (x86/evex.py)."""
        if not is_floating_point_type(element):
            return 15 // 2
        if (
            X86Feature.FeatureAVX512 in self.features
            and X86Feature.FeatureVLX in self.features
        ):
            return 32 // 2
        return 16 // 2

    def lane_costs(self, typ: VectorType) -> tuple[int, int]:
        """An insert is one instruction where `_cheap_insert()` says so,
        else a mask, a shift and an or. An extract is one `pextrw`, with
        SSE4.1 one `pextrb/d/q` or `extractps`, else a shuffle and a move,
        or for a byte a `pextrw` and, for an odd one, a shift."""
        if typ.element_type == typ_i1 or lane_only(typ):
            # Lanes of masks, or of a type that only goes lane by lane.
            return 3, 2
        bits = element_bits(typ)
        insert = 1 if _cheap_insert(typ, self.features) else 3
        extract = 1 if bits == 16 or X86Feature.FeatureSSE41 in self.features else 2
        return insert, extract

    def pieces(self, typ: VectorType, layout: DataLayout) -> tuple[Type, ...]:
        if typ.element_type == typ_i1:
            # A compare's mask, which only its extensions read: the pieces
            # are those of the extension.
            return (typ,)
        bits = element_bits(typ)
        if _legal_bits(bits * typ.num_elements, self.ymm, self.zmm):
            return (typ,)
        lanes = (512 if self.zmm else 256 if self.ymm else 128) // bits
        parts = []
        for start in range(0, typ.num_elements, lanes):
            count = min(lanes, typ.num_elements - start)
            while not _legal_bits(count * bits, self.ymm, self.zmm):
                count += 1  # Padding up to the next legal width.
            parts.append(VectorType(typ.element_type, count))
        return tuple(parts)


def _wide_abi_vector(value: Value, bits: int) -> bool:
    """A vector of more than `bits // 2` and up to `bits` bits, 256 or 512,
    which the calling convention passes in a YMM or ZMM register
    (x86/calling_convention.py)."""
    if value.type is type_state:
        return False
    typ = g.value_type(value)
    return (
        isinstance(typ, VectorType)
        and not typ.scalable
        and typ.element_type != typ_i1
        and not lane_only(typ)
        and bits // 2 < element_bits(typ) * typ.num_elements <= bits
    )


_ABI_CALLS = (ops.I_Call, ops.I_InlineAsmCall, ops.I_Invoke)


def _abi_boundary(operation: Operation) -> bool:
    """A call of a function that is no intrinsic, which passes its vectors
    as the calling convention says, or inline assembly, which takes each
    in one register; or a part of such a call's struct result, which
    arrives in the register of its own."""
    if operation.name is ops.I_ExtractValue:
        source = g.data_inputs(operation)[0]
        while g.matches(source, ops.I_ExtractValue):
            (source,) = g.data_inputs(g.operation(source))
        return g.matches(source, *_ABI_CALLS)
    return operation.name in _ABI_CALLS


def _touches_wide_abi_vector(
    component: list[Operation], arguments: list[Value], bits: int
) -> bool:
    """Whether a vector of `bits` bits, a YMM or ZMM value, crosses a
    function boundary.

    Entry and exit arguments are part of the component even when a
    returned constant leaves it with no operations.
    """
    for argument in arguments:
        block = argument.owner
        assert isinstance(block, Block)
        function = block.parent
        assert isinstance(function, MIFunction)
        if block in (function.entry(), function.exit()) and _wide_abi_vector(
            argument, bits
        ):
            return True
    return any(
        _wide_abi_vector(value, bits)
        for operation in component
        if _abi_boundary(operation)
        for value in (*operation.results, *g.data_inputs(operation))
    )


def _widest_bits(operation: Operation) -> int:
    """The bits of the widest vector of data `operation` defines or reads,
    masks and vectors of lanes no register holds left out."""
    return max(
        (element_bits(t) * t.num_elements for t in _vector_types(operation)),
        default=0,
    )


def _component_policy(
    policy: X86VectorLegalization,
    component: list[Operation],
    arguments: list[Value],
    layout: DataLayout,
) -> X86VectorLegalization:
    """The pieces of a graph: those of `_ymm_policy()`, or ZMM pieces where
    the target has them (`zmm_registers()`), every operation on vectors of
    512 bits or more has a ZMM form (`_zmm_operation()`) and those of 256
    bits could take YMM pieces, and that costs less (`_cost()`).

    A graph that only ZMM pieces can hold takes them whatever they cost
    (`_needed_bits()`). An operation without a ZMM form then works on halves
    or quarters of its vectors (`narrow_lanes()`), or is in a graph of its
    own by now (`cut_misfits()`)."""
    needed = _needed_bits(policy, component, arguments)
    if needed == 512:
        return X86VectorLegalization(policy.features, zmm=True, narrow_zmm=True)
    chosen = _ymm_policy(policy, component, layout, needed == 256)
    if policy.ymm or not policy.allow_zmm:
        return chosen
    # A target intrinsic of 512 bits is better whole, whatever the rest costs.
    forced = _target_intrinsic_bits(component) >= 512
    zmm = X86VectorLegalization(policy.features, zmm=True)
    wide = False
    for operation in component:
        for typ in _vector_types(operation):
            bits = element_bits(typ) * typ.num_elements
            if bits % 512 and not _legal_bits(bits, ymm=True):
                return chosen
        wide = wide or _widest_bits(operation) >= 512
        if _misfit(operation, zmm, layout):
            return chosen
    if not wide or any(
        rejects(zmm, op, layout) and not rejects(chosen, op, layout) for op in component
    ):
        return chosen
    if not forced and _cost(zmm, component, layout) >= _cost(chosen, component, layout):
        return chosen
    # A full-width gather and operation followed by scalar stores delays
    # the first stores from either half, even where packing cuts Ir.
    if (
        not forced
        and policy.split_gather_lane_stores
        and any(op.name is I_Gather for op in component)
        and _stores_all_lanes(component)
    ):
        return chosen
    return zmm


def _misfit(
    operation: Operation,
    policy: X86VectorLegalization,
    layout: DataLayout,
) -> bool:
    """Whether `operation` has no form in a graph of the YMM or ZMM pieces
    of `policy`: none for its vectors of 512 bits with ZMM pieces or of 256
    bits, none on halves or quarters of them (`narrow_lanes()`), nor lane by
    lane."""
    widest = _widest_bits(operation)
    features = policy.features
    if 0 < _intrinsic_needs(operation, features) <= (512 if policy.zmm else 256):
        return False  # As it is, or split (`narrow_target_intrinsics()`).
    if policy.zmm and widest >= 512:
        if _zmm_operation(operation, features):
            return False
        if policy.narrow_zmm and (
            _abi_boundary(operation)
            or (operation.name is I_Gather and gather_zmm_legal(operation, features))
            # Only the sign extensions are rewritten. They materialize their
            # masks with chunk-local compares.
            or _mask_compare(operation, features)
        ):
            return False
        return policy.narrow_lanes(operation, layout) is None and not rejects(
            policy, operation, layout
        )
    if widest < 256:
        return False
    ymm = X86VectorLegalization(features, ymm=True)
    if X86Feature.FeatureAVX2 not in features:
        return not (
            _avx_operation(operation, features)
            or _abi_boundary(operation)
            or rejects(ymm, operation, layout)
        )
    return (
        not _ymm_operation(operation, features)
        and not (policy.narrow_zmm and _abi_boundary(operation))
        and ymm.narrow_lanes(operation, layout) is None
        and not rejects(ymm, operation, layout)
    )


def _stores_all_lanes(component: list[Operation]) -> bool:
    """Whether a wide vector is consumed exclusively by scalar lane stores."""
    seen: set[Value] = set()
    for operation in component:
        if operation.name is not ops.I_ExtractElement:
            continue
        vector = operation.operands[0].value
        if vector in seen:
            continue
        seen.add(vector)
        typ = g.value_type(vector)
        assert isinstance(typ, VectorType)
        if (
            typ.element_type == typ_i1
            or lane_only(typ)
            or element_bits(typ) * typ.num_elements < 512
        ):
            continue
        if len(vector.uses) < typ.num_elements:
            continue
        lanes: set[int] = set()
        for use in vector.uses:
            if (
                not isinstance(use, OpOperand)
                or use.owner.name is not ops.I_ExtractElement
            ):
                break
            extract = use.owner
            lane = g.int_constant(extract.operands[1].value)
            store = _only_reader(extract.results[0])
            if (
                lane is None
                or not 0 <= lane < typ.num_elements
                or store is None
                or store.name is not ops.I_Store
                or store.operands[0].value is not extract.results[0]
            ):
                break
            lanes.add(lane)
        else:
            if len(lanes) == typ.num_elements:
                return True
    return False


def _intrinsic_needs(operation: Operation, features: X86Feature) -> int:
    """The narrowest pieces, in bits, that `narrow_target_intrinsics()` can
    split the target intrinsic `operation` for; 0 for any other operation.
    One that moves lanes across the register, as `vpermt2ps` and
    `vcompressps` do, needs its whole vectors, and so does one whose form of
    half the width the target does not have."""
    if operation.name is not ops.I_BuiltinCall:
        return 0
    if (parts := compress_expand(operation)) is not None:
        return vector_bits(parts.typ)
    name = operation.props(BuiltinCallProperties).callee_name
    if not name.startswith("llvm.x86."):
        return 0
    if name in PMADD_INTRINSICS or name in MASK_BITS or name in MASK_LANES:
        return 128
    if name in WIDE_INTRINSICS:
        return 128 if splits_to_generic(name, features) else 256
    if name in SIMD_INTRINSICS:
        return narrowest_simd_form(operation, features)
    return _widest_bits(operation)


def _needed_bits(
    policy: X86VectorLegalization, component: list[Operation], arguments: list[Value]
) -> int:
    """The pieces a graph cannot do without, 512 or 256 bits, else 128:
    those that hold the vectors a function boundary passes in one register
    (`_touches_wide_abi_vector()`), what a target intrinsic needs
    (`_intrinsic_needs()`), and the vectors that join the graph to another
    one it was cut from (`cut_misfits()`)."""
    needed = 128
    for operation in component:
        needed = max(needed, _operation_needs(policy, operation))
    for bits in (512, 256):
        if needed < bits and _touches_wide_abi_vector(component, arguments, bits):
            needed = bits
    if needed > 256 and not policy.allow_zmm:
        return 256
    if needed > 128 and X86Feature.FeatureAVX not in policy.features:
        return 128
    return min(needed, 512)


def _operation_needs(policy: X86VectorLegalization, operation: Operation) -> int:
    """`_needed_bits()` of one operation."""
    needed = _intrinsic_needs(operation, policy.features)
    bridges = policy.cuts.bridges
    if not bridges:
        return needed
    for value in (*operation.results, *(o.value for o in operation.operands)):
        if shared_vector(value) and (
            value.owner in bridges
            or any(
                isinstance(use, OpOperand) and use.owner in bridges
                for use in value.uses
            )
        ):
            typ = g.value_type(value)
            assert isinstance(typ, VectorType)
            needed = max(needed, element_bits(typ) * typ.num_elements)
    return needed


def _target_intrinsic_bits(component: list[Operation]) -> int:
    """The bits of the widest vector a target intrinsic of `component`
    reads or makes, 0 without one: the pieces of the graph must hold it
    whole (`_check_target_intrinsics()` in isel/vector_legalize.py)."""
    return max(
        (
            _widest_bits(operation)
            for operation in component
            if operation.name is ops.I_BuiltinCall
            and operation.props(BuiltinCallProperties).callee_name.startswith(
                "llvm.x86."
            )
        ),
        default=0,
    )


def cut_misfits(function: MIFunction, policy: X86VectorLegalization) -> bool:
    """Make every graph fit for the pieces it needs (`_needed_bits()`): the
    operations that have no form in such a graph (`_misfit()`) move into
    narrower graphs of their own (isel/vector_cuts.py), and with them what
    only they join to it. So what a target intrinsic needs decides the pieces
    of its graph, and none is ever asked for vectors it does not have. For
    example the bytes' shift of

        %s = g.shl <64 x i8> %v, %n
        %r = g.builtin_call @llvm.x86.avx512.permvar.qi.512(%s, %i)

    works on halves in YMM registers, which are joined for `vpermb`."""
    layout = function.data_layout
    position: dict[Operation, int] = {}
    changed = False
    for component, arguments in vector_components(function):
        needed = _needed_bits(policy, component, arguments)
        if needed == 128 or (
            needed == 256
            and cast(
                X86VectorLegalization,
                policy.for_component(component, arguments, layout),
            ).zmm
        ):
            continue
        wide = X86VectorLegalization(
            policy.features, ymm=True, zmm=needed == 512, narrow_zmm=True
        )
        misfits = {
            op
            for op in component
            if _operation_needs(policy, op) < needed
            and (
                _misfit(op, wide, layout)
                # Lane by lane at this width, packed on narrower pieces.
                or (rejects(wide, op, layout) and not rejects(policy, op, layout))
            )
        }
        if not misfits:
            continue
        if not position:
            position = {
                op: i for i, op in enumerate(op for block in function for op in block)
            }
        for group in _cut_groups(policy, component, arguments, misfits, needed, layout):
            group.sort(key=position.__getitem__)
            ymm = X86VectorLegalization(policy.features, ymm=True)
            narrow = (
                ymm
                if needed == 512
                and X86Feature.FeatureAVX2 in policy.features
                and not any(
                    _misfit(op, ymm, layout)
                    or (rejects(ymm, op, layout) and not rejects(policy, op, layout))
                    for op in group
                )
                else policy
            )
            cut_graph(
                group,
                partial(wide.pieces, layout=layout),
                partial(narrow.pieces, layout=layout),
                policy.cuts,
            )
            changed = True
    return changed


def _uncut(policy: X86VectorLegalization, value: Value, layout: DataLayout) -> bool:
    """Whether `value` is a vector that cannot pass from one graph to
    another: masks of `i1` lanes and lanes no register holds."""
    if not shared_vector(value):
        return False
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    return (
        typ.element_type == typ_i1
        or policy.type_action(typ, layout) is TypeAction.SCALARIZE
    )


def _cut_groups(
    policy: X86VectorLegalization,
    component: list[Operation],
    arguments: list[Value],
    misfits: set[Operation],
    needed: int,
    layout: DataLayout,
) -> list[list[Operation]]:
    """What `cut_misfits()` takes out of a graph, each group a graph of its
    own: the operations the misfits leave without a path to one that needs
    the pieces of `needed` bits, joined by the values they share. What an
    uncuttable value joins (`_uncut()`) goes together, unless it needs the
    pieces itself."""
    groups: DisjointSets[Operation | Value] = DisjointSets()
    # Operations and arguments joined by values that cannot cross.
    for operation in component:
        for value in (*operation.results, *(o.value for o in operation.operands)):
            if _uncut(policy, value, layout):
                groups.union(operation, value)
    for argument in arguments:
        if _uncut(policy, argument, layout):
            for passed in _passed(argument):
                groups.union(argument, passed)
    bound = {groups.find(op) for op in misfits}
    misfits = {op for op in component if groups.find(op) in bound}

    # What stays joined to an operation in need once the misfits are out.
    kept: DisjointSets[Operation | Value] = DisjointSets()
    for operation in component:
        if operation in misfits:
            continue
        for value in (*operation.results, *(o.value for o in operation.operands)):
            if shared_vector(value) and value.owner not in misfits:
                kept.union(operation, value)
    for argument in arguments:
        for passed in _passed(argument):
            if passed.owner not in misfits:
                kept.union(argument, passed)
    roots = {
        kept.find(op)
        for op in component
        if op not in misfits
        and (
            _operation_needs(policy, op) >= needed
            or _touches_wide_abi_vector([op], [], needed)
        )
    } | {
        kept.find(argument)
        for argument in arguments
        if _touches_wide_abi_vector([], [argument], needed)
    }
    out = {op for op in component if op in misfits or kept.find(op) not in roots}
    narrow: DisjointSets[Operation | Value] = DisjointSets()
    for operation in component:
        if operation not in out:
            continue
        for value in (*operation.results, *(o.value for o in operation.operands)):
            if shared_vector(value) and (
                (isinstance(value.owner, Operation) and value.owner in out)
                or (isinstance(value.owner, Block) and kept.find(value) not in roots)
                or _uncut(policy, value, layout)
            ):
                narrow.union(operation, value)
    for argument in arguments:
        if kept.find(argument) not in roots:
            for passed in _passed(argument):
                narrow.union(argument, passed)
    result: dict[Operation | Value, list[Operation]] = {}
    for operation in component:
        if operation in out:
            result.setdefault(narrow.find(operation), []).append(operation)
    return list(result.values())


def _passed(argument: Value) -> list[Value]:
    """The vectors the edges pass for block argument `argument`."""
    assert isinstance(argument.owner, Block)
    return [
        value
        for edge in argument.owner.ins
        if shared_vector(value := edge.operands[argument.number].value)
    ]


def narrow_target_intrinsics(
    function: MIFunction, policy: X86VectorLegalization
) -> bool:
    """Split each PMADDWD intrinsic wider than the pieces vector
    legalization gives its graph into intrinsics of their width
    (`narrow_word_intrinsic()`): `word_product_rule()` makes the widest
    form the target has, and a graph with an operation that has no form of
    that width takes narrower pieces. The same for the sign bits of a
    512-bit mask (`_narrow_mask_bits()`) and the 512-bit PCLMUL and ternary
    logic of a graph without ZMM pieces (`split_wide_intrinsic()`), and
    the 512-bit ones of `SIMD_INTRINSICS` (`split_simd_intrinsic()`). A
    target intrinsic is otherwise legal or an error."""
    layout = function.data_layout
    changed = cut_misfits(function, policy)
    for component, arguments in vector_components(function, policy.bridges):
        chosen = policy.for_component(component, arguments, layout)
        widest = max(
            lanes
            for lanes in (4, 8, 16)
            if chosen.type_action(VectorType(IntegerType(32), lanes), layout)
            is TypeAction.LEGAL
        )
        for operation in component:
            if operation.name is not ops.I_BuiltinCall:
                continue
            name = operation.props(BuiltinCallProperties).callee_name
            if name in PMADD_INTRINSICS:
                changed |= narrow_word_intrinsic(operation, widest)
            elif name in MASK_BITS and widest < 16:
                _narrow_mask_bits(operation)
                changed = True
            elif name in MASK_LANES and widest * 32 < prod(MASK_LANES[name]):
                _narrow_mask_lanes(operation)
                changed = True
            elif name in WIDE_INTRINSICS and widest < 16:
                split_wide_intrinsic(function, policy.features, operation)
                changed = True
            elif (
                widest < 16 and split_simd_intrinsic(function, operation, widest)
            ) or (
                widest < 8
                and split_lane_local_ymm(function, policy.features, operation)
            ):
                changed = True
            elif (
                widest < 16
                and _narrow_masked(operation)
                and not has_narrow_masked_moves(policy.features)
            ):
                # These specialized constant masks need ZMM without VL.
                expand_constant_masked(operation, layout)
                changed = True
    return changed


def _narrow_masked(operation: Operation) -> bool:
    """A byte or word masked access, including the constant masks formed by
    x86/isel/masked_byte_gather.py."""
    if masked_kind(operation) not in (MaskedKind.LOAD, MaskedKind.STORE):
        return False
    *_, typ = masked_parts(operation)
    return element_bits(typ) < 32


def _chunk_bits(block: Block, mask: Value, width: int, first: int) -> Value:
    """The `movmsk` of the 128 bits of the mask `mask` of `width`-bit lanes
    from lane `first` on, an `i32`."""
    movmsk, operand_type = _MOVMSKS[width]
    function = function_of(block)
    per_chunk = 128 // width
    i32 = IntegerType(32)
    indices = [ConstantInt(i32, first + i) for i in range(per_chunk)]
    chunk = build_value(
        block,
        ops.I_ShuffleVector,
        VectorType(IntegerType(width), per_chunk),
        (
            mask,
            build_poison(function, g.value_type(mask)),
            build_constant(
                function, ConstantVector(VectorType(i32, per_chunk), indices)
            ),
        ),
        MIOperationProperties(),
    )
    if g.value_type(chunk) != operand_type:
        chunk = build_value(
            block, ops.I_BitCast, operand_type, (chunk,), CastProperties()
        )
    function_type = FunctionType(i32, (operand_type,), False)
    callee = declare_function(function, movmsk, function_type)
    return build_call(
        block,
        i32,
        (build_constant(function, callee), chunk),
        build_call_properties(
            ops.I_Call,
            {
                "attributes": UNORDERED_ATTRIBUTES,
                "function_type": function_type,
                "num_arguments": 1,
                "argument_attributes": (),
            },
        ),
    ).results[0]


def _narrow_mask_lanes(operation: Operation) -> None:
    """The lanes of a mask from the bits of an integer (`MASK_LANES`) for a
    graph whose pieces are narrower, as LLVM expands a `bitcast` to `<N x
    i1>` without mask registers: the integer's bytes spread over the lanes,
    byte `i / 8` in lane `i`, each lane's bit `i % 8` tested by an `and` and
    a compare, which is extended to the lane width. An integer of up to 16
    bits is extended first: no register holds a vector of its bytes."""
    block = operation.block
    function = function_of(operation)
    width, lanes = MASK_LANES[operation.props(BuiltinCallProperties).callee_name]
    (source,) = g.call_arguments(operation)
    i8, i32 = IntegerType(8), IntegerType(32)
    if lanes < 32:
        source = build_value(block, ops.I_ZExt, i32, (source,), CastProperties())
    byte_vector = VectorType(i8, max(4, lanes // 8))
    lane_bytes = VectorType(i8, lanes)
    bytes_of = build_value(
        block, ops.I_BitCast, byte_vector, (source,), CastProperties()
    )
    spread = build_value(
        block,
        ops.I_ShuffleVector,
        lane_bytes,
        (
            bytes_of,
            build_poison(function, byte_vector),
            build_constant(
                function,
                ConstantVector(
                    VectorType(i32, lanes),
                    [ConstantInt(i32, i // 8) for i in range(lanes)],
                ),
            ),
        ),
        MIOperationProperties(),
    )
    bits = build_constant(
        function,
        ConstantVector(
            lane_bytes,
            [ConstantInt(i8, ((1 << (i % 8)) ^ 0x80) - 0x80) for i in range(lanes)],
        ),
    )
    tested = build_value(
        block, ops.I_And, lane_bytes, (spread, bits), BinOpProperties()
    )
    compare = build_value(
        block,
        ops.I_ICmp,
        VectorType(typ_i1, lanes),
        (tested, bits),
        CompareProperties(Predicate.EQ),
    )
    result = build_value(block, ops.I_SExt, lane_bytes, (compare,), CastProperties())
    if width > 8:
        result = build_value(
            block,
            ops.I_SExt,
            VectorType(IntegerType(width), lanes),
            (result,),
            CastProperties(),
        )
    replace_pure(operation, result)


def _narrow_mask_bits(operation: Operation) -> None:
    """The sign bits of a 512-bit mask (`MASK_BITS`) from the `movmsk` of
    each 128-bit chunk, as mask lowering takes them (`_sign_bits()` in
    isel/vector_masks.py), for a graph without ZMM pieces: each pair joined
    in 32 bits first, `movmsk(lo) | movmsk(hi) << lanes`, which
    `R_JOIN_MOVMSK_PAIRS` makes one `movmsk` of 256 bits where the graph
    has YMM pieces, then the pairs shifted into place."""
    name = operation.props(BuiltinCallProperties).callee_name
    width, bits = MASK_BITS[name]
    (mask,) = g.call_arguments(operation)
    block = operation.block
    function = function_of(block)
    per_chunk = 128 // width
    i32 = IntegerType(32)
    result_type = IntegerType(bits)

    result: Value | None = None
    for pair, first in enumerate(range(0, 512 // width, 2 * per_chunk)):
        high = build_value(
            block,
            ops.I_Shl,
            i32,
            (
                _chunk_bits(block, mask, width, first + per_chunk),
                build_iconst(function, i32, per_chunk),
            ),
            BinOpProperties(),
        )
        part = build_value(
            block,
            ops.I_Or,
            i32,
            (_chunk_bits(block, mask, width, first), high),
            BinOpProperties(),
        )
        if bits != 32:
            part = build_value(
                block,
                ops.I_ZExt if bits > 32 else ops.I_Trunc,
                result_type,
                (part,),
                CastProperties(),
            )
        if pair:
            shift = build_iconst(function, result_type, 2 * per_chunk * pair)
            part = build_value(
                block, ops.I_Shl, result_type, (part, shift), BinOpProperties()
            )
        result = (
            part
            if result is None
            else build_value(
                block, ops.I_Or, result_type, (result, part), BinOpProperties()
            )
        )
    assert result is not None
    replace_pure(operation, result)


def _ymm_policy(
    policy: X86VectorLegalization,
    component: list[Operation],
    layout: DataLayout,
    needed: bool,
) -> X86VectorLegalization:
    """With AVX2, a graph takes YMM pieces where every operation on vectors
    of 256 bits or more keeps its data in its 128-bit half or converts
    between such a vector and one of at most 128 bits (`_ymm_operation()`),
    goes lane by lane anyway, or works on 128-bit chunks of it
    (`narrow_lanes()`), and where that costs less than 128-bit pieces
    (`_cost()`): selection gives the first the 256-bit forms of their
    instructions, and vectors of up to 128 bits stay in XMM registers.
    Every vector is at most 128 bits or a whole number of 256-bit pieces.
    A graph that has `needed` of them (`_needed_bits()`) takes YMM pieces
    whatever they cost, and with AVX alone only that or a target intrinsic
    makes it."""
    if policy.ymm:
        return policy
    ymm = X86VectorLegalization(policy.features, ymm=True)
    if needed:
        return ymm
    if X86Feature.FeatureAVX2 not in policy.features and (
        X86Feature.FeatureAVX not in policy.features
        or _target_intrinsic_bits(component) != 256
    ):
        return policy
    wide = False
    for operation in component:
        for typ in _vector_types(operation):
            bits = element_bits(typ) * typ.num_elements
            if bits % 256 and not _legal_bits(bits):
                return policy
        wide = wide or _widest_bits(operation) >= 256
        if _misfit(operation, ymm, layout):
            return policy
    if _target_intrinsic_bits(component) == 256:
        # A target intrinsic of 256 bits is better whole.
        return ymm
    if not wide:
        return policy
    if any(
        rejects(ymm, op, layout) and not rejects(policy, op, layout) for op in component
    ):
        return policy
    if _cost(ymm, component, layout) >= _cost(policy, component, layout):
        return policy
    return ymm


def _vector_types(operation: Operation) -> list[VectorType]:
    inputs = g.data_inputs(operation)
    if operation.name is ops.I_ShuffleVector:
        inputs = inputs[:2]
    return [
        t
        for v in (*operation.results, *inputs)
        if v.type is not type_state
        and isinstance(t := g.value_type(v), VectorType)
        and t.element_type != typ_i1
        and not lane_only(t)
    ]


def _cost(
    policy: X86VectorLegalization, component: list[Operation], layout: DataLayout
) -> int:
    """An estimate of the instructions `policy` gives the packed operations
    of `component`: one per piece of its widest vector, and for one the
    policy narrows (`narrow_lanes()`) one per 128-bit chunk and one for
    each 256-bit piece it takes apart or puts together. A shuffle that has
    plans for YMM pieces costs their instructions, others by their result
    and the pieces their mask reads (`_shuffle_cost()`). With YMM pieces,
    the `movmsk` of both halves of a vector that `R_JOIN_MOVMSK_PAIRS`
    makes one costs one instruction for both. A lane taken out of a vector
    costs what `_extract_cost()` says.
    Operations that unroll cost the same with either policy."""
    total = 0
    joined = _joined_movmsk_halves(component) if policy.ymm else set()
    chunks_taken: set[tuple[Value, int]] = set()
    for operation in component:
        if operation.name is ops.I_ExtractElement:
            cost = _extract_cost(policy, operation, layout, chunks_taken)
            if cost is not None:
                total += cost
                continue
        if operation.name in _CONSTANTS:
            continue
        if operation in joined:
            continue
        types = _vector_types(operation)
        if not types or rejects(policy, operation, layout):
            continue
        if operation.name is ops.I_BitCast and len(types) == 2:
            # Between vectors: the same register.
            continue
        if operation.name is ops.I_ShuffleVector:
            # Legalization builds the columns of a transpose as trees
            # (`_transpose()`), whatever plans there are.
            plans = (
                _shuffle_plans(operation, policy.features, 512 if policy.zmm else 256)
                if (policy.ymm or policy.zmm)
                and not _broadcast(operation)
                and _column_lanes(operation, 512 if policy.zmm else 256) is None
                else None
            )
            total += (
                _shuffle_cost(policy, operation, layout)
                if plans is None
                # The instructions of each piece's plan.
                else sum(shuffle_cost(plan) for plan in plans)
            )
            continue
        pieces = [len(policy.pieces(t, layout)) for t in types]
        if policy.narrow_lanes(operation, layout) is None:
            total += max(pieces)
            continue
        chunks = max(-(-element_bits(t) * t.num_elements // 128) for t in types)
        wide = sum(
            count
            for t, count in zip(types, pieces, strict=True)
            if element_bits(t) * t.num_elements >= 256
        )
        total += chunks + wide
    return total


def _extract_cost(
    policy: X86VectorLegalization,
    operation: Operation,
    layout: DataLayout,
    chunks_taken: set[tuple[Value, int]],
) -> int | None:
    """The instructions of the extraction `operation` with `policy`'s
    pieces, as x86 selection emits them: one for the lane, and one for the
    128-bit chunk that holds it, once per vector and chunk
    (`chunks_taken`): `vextracti128` for the upper half of a YMM piece,
    `vextracti32x4` for a quarter of a ZMM one above the first. The low 128
    bits of a piece are read in place. None for a lane not known or a
    vector whose lanes no register holds whole."""
    source = operation.operands[0].value
    typ = g.value_type(source)
    lane = g.int_constant(operation.operands[1].value)
    if (
        not isinstance(typ, VectorType)
        or typ.element_type == typ_i1
        or lane_only(typ)
        or lane is None
        or not 0 <= lane < typ.num_elements
    ):
        return None
    bits = element_bits(typ)
    start = 0
    for piece in policy.pieces(typ, layout):
        if not isinstance(piece, VectorType):
            return None
        if lane < start + piece.num_elements:
            break
        start += piece.num_elements
    else:
        return None
    piece_bits = bits * piece.num_elements
    if piece_bits <= 128:
        return 1
    chunk = (lane - start) * bits // 128
    if chunk == 0:
        return 1
    key = (source, (start * bits + chunk * 128) // 128)
    if key in chunks_taken:
        return 1
    chunks_taken.add(key)
    return 2


def _joined_movmsk_halves(component: list[Operation]) -> set[Operation]:
    """The operations of `component` that a 256-bit `movmsk` replaces in
    `R_JOIN_MOVMSK_PAIRS`, once its vector stays 256 bits: the shuffles
    taking the halves, the bitcasts between them and the `movmsk` of each
    half but the low one's, which the new `movmsk` stands for."""
    members = set(component)
    joined: set[Operation] = set()
    for operation in component:
        if operation.name is not ops.I_BuiltinCall:
            continue
        user = _only_reader(operation.results[0])
        if user is not None and user.name is ops.I_Shl:
            user = _only_reader(user.results[0])
        if (
            user is None
            or user.name is not ops.I_Or
            or _movmsk_pair(*g.data_inputs(user)) is None
        ):
            continue
        if operation is not g.defining_op(g.data_inputs(user)[0]):
            joined.add(operation)
        # The bitcast and the shuffles from the call's operand to the half.
        value = g.call_arguments(operation)[0]
        while (producer := g.defining_op(value)) is not None and producer in members:
            if producer.name not in (ops.I_BitCast, ops.I_ShuffleVector):
                break
            joined.add(producer)
            if producer.name is ops.I_ShuffleVector and g.value_type(
                g.data_inputs(producer)[0]
            ) != g.value_type(value):
                break
            value = g.data_inputs(producer)[0]
    return joined


def _only_reader(value: Value) -> Operation | None:
    """The one operation reading `value`, if that is its only use."""
    if len(value.uses) != 1 or not isinstance(value.uses[0], OpOperand):
        return None
    return value.uses[0].owner


def _shuffle_cost(
    policy: X86VectorLegalization, operation: Operation, layout: DataLayout
) -> int:
    """A shuffle builds each result piece from the source pieces its lanes
    come from: on XMM pieces the plans of its 128-bit chunks, of which an
    undefined one is free, else one instruction per piece. Narrowed, it works on 128-bit
    chunks, takes each 256-bit source piece its mask reads apart, and puts
    each 256-bit result piece together; a splat of one lane of a wide
    vector reads one piece of it, not all."""
    result = g.value_type(operation.results[0])
    source = g.value_type(operation.operands[0].value)
    assert isinstance(result, VectorType) and isinstance(source, VectorType)
    result_pieces = len(policy.pieces(result, layout))
    narrowed = policy.narrow_lanes(operation, layout) is not None
    if not narrowed:
        lanes = _column_lanes(operation, 256 if policy.ymm else 128)
        if lanes is not None:
            # A transpose tree has log2(lanes) levels, which the columns of
            # one transpose share: that many instructions per column piece.
            return result_pieces * (lanes.bit_length() - 1)
        if policy.ymm or policy.zmm or _broadcast(operation):
            return result_pieces
    mask = g.vector_mask(operation.results[0]) or ()
    bits = element_bits(source)
    if not mask or bits not in (8, 16, 32, 64):
        return result_pieces
    # One without a plan takes at least a shift or mask of each input and an
    # `or`.
    shuffles = sum(
        3 if plan is None else shuffle_cost(plan)
        for plan in _chunk_plans(
            mask, g.data_inputs(operation)[:2], bits, policy.features
        )
    )
    if not narrowed:
        return shuffles
    piece_lanes = max(
        (
            t.num_elements
            for t in policy.pieces(source, layout)
            if isinstance(t, VectorType)
        ),
        default=1,
    )
    read = {
        (lane // source.num_elements, lane % source.num_elements // piece_lanes)
        for lane in mask
        if lane is not None
    }
    wide_source = len(read) if bits * piece_lanes >= 256 else 0
    result_bits = element_bits(result) * result.num_elements
    return shuffles + wide_source + (result_pieces if result_bits >= 256 else 0)


def legalize_x86_vectors(
    function: MIFunction,
    policy: X86Policy,
    *,
    parallel_loads: bool = True,
) -> bool:
    """Hold `half` values as their bits (isel/half_promotion.py, with F16C's
    conversions of x86/isel/half_conversions.py), check vector features,
    then legalize the function's vectors with the
    x86 policy (doc/vector_legalization.md): a small integer vector whose
    lanes scalar code reads in the load's block is loaded as one word
    (isel/extracted_lanes.py), a lane of a truncation read on its own is
    a narrow lane of the source (isel/truncated_lanes.py), whole-vector
    zero tests become
    or-reductions compared with zero (x86/isel/zero_tests.py), the bits of
    an `icmp ne` mask the inverted bits of `icmp eq`
    (`R_INVERTED_MASK_BITS`), complete
    byte reconstructions become native-order loads (isel/loaded_bytes.py), wide
    integers bitcast from vectors pairs of i64, shuffle chains of constants and
    one scalar become one blend (isel/shuffle_chains.py), chains of byte
    moves and byte masks one PSHUFB (x86/isel/byte_shuffles.py), vector intrinsics
    expand into other vector operations first, as LLVM expands them before
    type legalization, a reduction of shuffles that take every lane of one
    vector once reduces that vector (isel/permuted_reductions.py), and
    `llvm.round` of vectors with SSE4.1 into a
    packed truncation (`expand_round()`), as do the reductions and min/max
    that the policy expands (`expand_vector_operations()`), then masks
    become integer lanes; compress and expand, and the masked loads and
    stores the target keeps, read them so (`extend_mask_arguments()`,
    `lower_masked_memory_masks()`)."""
    ctx = RewriteContext(function)
    expanded = _promote_boundary_vectors(function, policy)
    expanded = _run_rules(ctx, R_SPLIT_VOLATILE_AGGREGATE_STORE) or expanded
    # `half` and `bfloat` as their bits, before the check meets vectors of
    # them; a comparison's extensions convert in a later scan.
    expanded = (
        apply_rewrites(
            rewrites_of(*half_promotion_rules(x86_half_conversions(policy.features))),
            ctx,
            fixpoint=True,
        )
        or expanded
    )
    require_vector_features(function, policy)
    require_compress_expand(function, policy)
    require_scatters(function, policy)
    features = policy.features
    expanded = combine_loaded_bytes(function, 32, policy.disambiguation) or expanded
    expanded = (
        _run_rules(ctx, R_LOAD_WORD_FOR_LANES, R_EXTRACT_TRUNCATED_LANE) or expanded
    )
    product_widths = (16, 32) if X86Feature.FeatureSSE41 in features else (16,)
    if (
        X86Feature.FeatureAVX512 | X86Feature.FeatureDQI | X86Feature.FeatureVLX
    ) in features:
        product_widths += (64,)
    expanded = (
        _run_rules(ctx, vector_divisibility_rule(product_widths), R_ADD_VECTOR_MASK)
        or expanded
    )
    expanded = _run_rules(ctx, *zero_test_rules(features)) or expanded
    expanded = _run_rules(ctx, R_MASK_BITS_AS_LANES) or expanded
    # After the zero tests, which take a mask's only test whole.
    expanded = _run_rules(ctx, R_INVERTED_MASK_BITS) or expanded
    expanded = lower_wide_integer_bitcasts(function) or expanded
    # One scan: a word product reads the shuffles composed before it, and a
    # reduction the shuffles and products before it; the calls' keys are
    # disjoint, and none of the rules matches what another one emits.
    expanded = (
        _run_rules(
            ctx,
            R_COMPOSE_SHUFFLE_CHAINS,
            R_SERIALIZED_SCALAR_BYTES,
            word_product_rule(policy),
            *VECTOR_INTRINSIC_RULES,
            R_REDUCE_WITHOUT_PERMUTATIONS,
            vector_round_rule(policy),
        )
        or expanded
    )
    # After the intrinsics: a vector umul/smul.with.overflow of words
    # expands into the products of dwords whose high halves this takes.
    expanded = _run_rules(ctx, word_high_product_rule(features)) or expanded
    # Byte moves and masks after what the scans above compose and expand.
    expanded = _run_rules(ctx, byte_shuffle_rule(features)) or expanded
    vectors = X86VectorLegalization(
        features,
        allow_zmm=zmm_registers(policy),
        split_gather_lane_stores=policy.tune_cpu.startswith("znver"),
    )
    expanded = expand_vector_operations(function, vectors) or expanded
    _convert_through_dwords(function)
    _step_casts(function, vectors)
    _run_rules(ctx, narrow_truncated_arithmetic_rule(features))
    _run_rules(ctx, truncation_shuffle_rule(features))
    target = X86MaskTarget(policy)
    changed = lower_vector_masks(
        function,
        target,
        exclude=_lane_bound_masks(function, vectors),
    )
    changed = extend_mask_arguments(function, target) or changed
    changed = lower_masked_memory_masks(function) or changed
    changed = narrow_target_intrinsics(function, vectors) or changed
    changed = (
        legalize_vectors(function, vectors, parallel_loads=parallel_loads) or changed
    )
    return _run_rules(ctx, R_JOIN_MOVMSK_PAIRS) or changed or expanded


def _boundary_type(value: Value, policy: X86Policy) -> VectorType | None:
    """The vector `value` crosses a function boundary in if it is not its
    own: a mask `<N x i1>` as `promoted_mask()`, of which 64 lanes do only
    with AVX-512BW, without which LLVM passes 64 scalars; a vector of up to
    128 bits that no register holds as it is, as `<2 x i8>` or `<3 x float>`,
    as the low lanes of one that fills an XMM register, as LLVM widens it."""
    if value.type is type_state:
        return None
    typ = g.value_type(value)
    promoted = promoted_mask(typ)
    if promoted is typ:
        if (
            not isinstance(typ, VectorType)
            or typ.element_type == typ_i1
            or lane_only(typ)
        ):
            return None
        bits = element_bits(typ)
        if bits * typ.num_elements > 128 or _legal_bits(bits * typ.num_elements):
            return None
        if typ.num_elements == 1:
            return None  # Refused: LLVM passes one lane as its scalar.
        # A call is planned by the types of its operands, widened by then.
        check_boundary_lanes(typ)
        return VectorType(typ.element_type, 128 // bits)
    assert isinstance(promoted, VectorType)
    if promoted.num_elements == 64 and not (
        X86Feature.FeatureBWI in policy.features and zmm_registers(policy)
    ):
        raise ValueError(
            "Unsupported argument or result type <64 x i1>: without avx512bw "
            "it takes 64 scalars"
        )
    return promoted


def _low_lanes(block: Block, value: Value, lanes: int, count: int) -> Value:
    """The low `lanes` lanes of `value` in a vector of `count`."""
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    function = function_of(block)
    i32 = IntegerType(32)
    return build_value(
        block,
        ops.I_ShuffleVector,
        VectorType(typ.element_type, count),
        (
            value,
            build_poison(function, typ),
            build_constant(
                function,
                ConstantVector(
                    VectorType(i32, count),
                    [
                        ConstantInt(i32, i) if i < lanes else PoisonValue(i32)
                        for i in range(count)
                    ],
                ),
            ),
        ),
        MIOperationProperties(),
    )


def _send_vector(block: Block, value: Value, boundary: VectorType) -> Value:
    """`value` as the vector it crosses a boundary in."""
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    if typ.element_type == typ_i1:
        return build_value(block, ops.I_SExt, boundary, (value,), CastProperties())
    return _low_lanes(block, value, typ.num_elements, boundary.num_elements)


def _receive_vector(block: Block, value: Value, boundary: VectorType) -> None:
    """Retype `value`, an argument or the result of a call in `block`, to the
    vector it arrives in, of which its users read the low lanes, and of a
    mask the lowest bits."""
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    uses = list(value.uses)
    value.type = LLVMValueType(boundary)
    if typ.element_type == typ_i1:
        own = build_value(block, ops.I_Trunc, typ, (value,), CastProperties())
    else:
        own = _low_lanes(block, value, typ.num_elements, typ.num_elements)
    for use in uses:
        use.set(own)


def _promote_boundary_vectors(function: MIFunction, policy: X86Policy) -> bool:
    """Masks `<N x i1>` and short vectors as arguments and results, of the
    function and of its calls, in the lanes the calling convention gives them
    (`_boundary_type()`). A sent mask is sign-extended, which is the
    comparison that makes most of them. What the function returns is on the
    edges into its exit block."""
    changed = False
    exit_block = function.exit()
    for result in exit_block.arguments:
        if (promoted := _boundary_type(result, policy)) is not None:
            result.type = LLVMValueType(promoted)
            changed = True
    for argument in function.entry().arguments:
        if (promoted := _boundary_type(argument, policy)) is not None:
            _receive_vector(function.blocks[0], argument, promoted)
            changed = True
    for block in function.blocks:
        for operation in list(block.operations):
            sent: Sequence[Operand]
            if operation.name is ops.I_Return:
                (edge,) = block.outs
                sent = edge.operands
            elif operation.name in (ops.I_Call, ops.I_Invoke):
                sent = operation.operands[1:]
            else:
                continue
            for operand in sent:
                if (promoted := _boundary_type(operand.value, policy)) is not None:
                    operand.set(_send_vector(block, operand.value, promoted))
                    changed = True
            receiver = block
            if operation.name is ops.I_Invoke:
                # Its results exist past the normal edge only.
                receiver = block.outs[0].dest
            for result in operation.results:
                if (promoted := _boundary_type(result, policy)) is not None:
                    if operation.name is ops.I_Invoke and len(receiver.ins) > 1:
                        receiver = split_edge(function, block.outs[0])
                        build(receiver, ops.I_Br, (), BranchProperties())
                    _receive_vector(receiver, result, promoted)
                    changed = True
    return changed


def _add_vector_mask(_ctx: RewriteContext, operation: Operation) -> bool:
    """Add a zero-extended mask by subtracting its all-ones form."""
    result = operation.results[0]
    typ = g.value_type(result)
    if not isinstance(typ, VectorType) or not isinstance(typ.element_type, IntegerType):
        return False
    a, b = g.data_inputs(operation)
    if g.matches(a, ops.I_ZExt):
        a, b = b, a
    if not g.matches(b, ops.I_ZExt) or len(b.uses) != 1:
        return False
    extend = g.operation(b)
    (mask,) = g.data_inputs(extend)
    mask_type = g.value_type(mask)
    if not isinstance(mask_type, VectorType) or mask_type.element_type != typ_i1:
        return False
    block = operation.block
    signed_mask = build_value(block, ops.I_SExt, typ, (mask,), CastProperties())
    result = build_value(block, ops.I_Sub, typ, (a, signed_mask), BinOpProperties())
    replace_pure(operation, result)
    replace_pure(extend, result)
    return True


R_ADD_VECTOR_MASK = RewriteRule(_add_vector_mask, operations=(ops.I_Add,))


def _mask_bits_as_lanes(_ctx: RewriteContext, operation: Operation) -> bool:
    """`bitcast <16 x i1> %m to <2 x i8>`, or back, through the integer of
    the bits, which `pmovmskb` and its kin make."""
    (source,) = g.data_inputs(operation)
    typ, result = g.value_type(source), g.value_type(operation.results[0])
    if not isinstance(typ, VectorType) or not isinstance(result, VectorType):
        return False
    mask, lanes = (typ, result) if typ.element_type == typ_i1 else (result, typ)
    if (
        mask.element_type != typ_i1
        or lanes.element_type == typ_i1
        or lane_only(lanes)
        or mask.num_elements not in (8, 16, 32, 64)
    ):
        return False
    block = operation.block
    bits = build_value(
        block,
        ops.I_BitCast,
        IntegerType(mask.num_elements),
        (source,),
        CastProperties(),
    )
    replace_pure(
        operation,
        build_value(block, ops.I_BitCast, result, (bits,), CastProperties()),
    )
    return True


R_MASK_BITS_AS_LANES = RewriteRule(_mask_bits_as_lanes, operations=(ops.I_BitCast,))


def _inverted_mask_bits(_ctx: RewriteContext, operation: Operation) -> bool:
    """`bitcast (icmp ne a, b) to iN` as `xor (bitcast (icmp eq a, b)),
    -1` where nothing else reads the compare: the lanes' `pcmpeq` and
    `movmsk`, then one `xor` of the bits, where the mask would need an
    inversion of the whole vector first (x86 has no lane-wise `pcmpne`
    without AVX-512's mask registers, which selection does not use). The
    `xor` also sets the flags a test of the bits reads, as llc's code has
    it. For example, a search for the first byte outside a set
    (`find_first_not_of`) tests and counts the bits of one compare:

        %ne = icmp ne <16 x i8> %a, %b         %eq = icmp eq <16 x i8> %a, %b
        %m = bitcast <16 x i1> %ne to i16  ->  %e = bitcast <16 x i1> %eq to i16
                                               %m = xor i16 %e, -1
    """
    (source,) = g.data_inputs(operation)
    result_type = g.value_type(operation.results[0])
    if (
        not isinstance(result_type, IntegerType)
        or not g.matches(source, ops.I_ICmp)
        or len(source.uses) != 1
    ):
        return False
    compare = g.operation(source)
    if compare.props(CompareProperties).pred is not Predicate.NE:
        return False
    a, b = g.data_inputs(compare)
    typ = g.value_type(a)
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or not isinstance(typ.element_type, IntegerType)
        or typ.element_type.bits not in (8, 16, 32, 64)
        or typ.num_elements != result_type.bits
        or typ.element_type.bits * typ.num_elements % 128
    ):
        return False
    block = operation.block
    equal = build_value(
        block,
        ops.I_ICmp,
        source.type,  # ty: ignore[invalid-argument-type]
        (a, b),
        CompareProperties(pred=Predicate.EQ),
    )
    bits = build_value(
        block,
        ops.I_BitCast,
        operation.results[0].type,  # ty: ignore[invalid-argument-type]
        (equal,),
        CastProperties(),
    )
    function = function_of(block)
    carrier = operation.results[0].type
    # An equality test of the bits with a constant tests the compare's
    # bits with the constant's inversion: `cmp` and a branch in the loop,
    # the `xor` only where the bits are counted.
    for use in list(operation.results[0].uses):
        if not isinstance(use, OpOperand):
            continue
        user = use.owner
        if user.name is not ops.I_ICmp or user.props(CompareProperties).pred not in (
            Predicate.EQ,
            Predicate.NE,
        ):
            continue
        lhs, rhs = g.data_inputs(user)
        constant = g.int_constant(rhs if lhs is operation.results[0] else lhs)
        if constant is None:
            continue
        test = build_value(
            user.block,
            ops.I_ICmp,
            user.results[0].type,  # ty: ignore[invalid-argument-type]
            (bits, build_iconst(function, carrier, -1 - constant)),  # ty: ignore[invalid-argument-type]
            CompareProperties(pred=user.props(CompareProperties).pred),
        )
        replace_pure(user, test)
    if operation.results[0].uses:
        inverted = build_value(
            block,
            ops.I_Xor,
            carrier,  # ty: ignore[invalid-argument-type]
            (bits, build_iconst(function, carrier, -1)),  # ty: ignore[invalid-argument-type]
            BinOpProperties(),
        )
        replace_pure(operation, inverted)
    else:
        invalidate_operation(operation)
    invalidate_operation(compare)
    return True


R_INVERTED_MASK_BITS = RewriteRule(_inverted_mask_bits, operations=(ops.I_BitCast,))


def _serialized_scalar_bytes(ctx: RewriteContext, operation: Operation) -> bool:
    """Recover a scalar word from its bytes before wide vector legalization.

    A splat shifted by consecutive byte positions and truncated to bytes is
    a bitcast of the scalar, byte-swapped for the reverse of native order.
    The function's DataLayout fixes which order needs the swap, even when
    testing this value normalization before target selection on big endian.
    Keep the original splat and shifts available to any other readers.
    """
    typ = g.value_type(operation.results[0])
    if not (
        isinstance(typ, VectorType)
        and not typ.scalable
        and typ.element_type == IntegerType(8)
        and typ.num_elements in (2, 4, 8)
    ):
        return False
    shifted = operation.operands[0].value
    if not g.matches(shifted, ops.I_LShr):
        return False
    splat, counts = g.data_inputs(g.operation(shifted))
    wide = g.value_type(splat)
    if wide != VectorType(IntegerType(8 * typ.num_elements), typ.num_elements):
        return False
    constant = g.payload(counts)
    if not isinstance(constant, ConstantVector) or not all(
        isinstance(lane, ConstantInt) for lane in constant.operands
    ):
        return False
    amounts = tuple(cast(ConstantInt, lane).value for lane in constant.operands)
    increasing = tuple(range(0, 8 * typ.num_elements, 8))
    if amounts not in (increasing, increasing[::-1]):
        return False
    if not g.matches(splat, ops.I_ShuffleVector):
        return False
    mask = g.vector_mask(splat)
    if mask is None or any(lane is None for lane in mask):
        return False
    scalar = scalar_splat(splat)
    if scalar is None:
        return False
    scalar_type = IntegerType(8 * typ.num_elements)
    if g.value_type(scalar) != scalar_type:
        return False
    replacement = scalar
    native = increasing if ctx.function.data_layout.little_endian else increasing[::-1]
    if amounts != native:
        replacement = build_value(
            operation.block,
            ops.I_BSwap,
            scalar_type,
            (scalar,),
            MIOperationProperties(),
        )
    replace_pure(
        operation,
        build_value(
            operation.block,
            ops.I_BitCast,
            typ,
            (replacement,),
            CastProperties(),
        ),
    )
    return True


# combine.vector.serialize-scalar-bytes (normalization/backend).
R_SERIALIZED_SCALAR_BYTES = RewriteRule(
    _serialized_scalar_bytes, operations=(ops.I_Trunc,)
)


def _run_rules(ctx: RewriteContext, *rules: RewriteRule[RewriteContext]) -> bool:
    """One scan of the function with `rules`, as each step above ran alone."""
    return apply_rewrites(rewrites_of(*rules), ctx)


def _rewrite_vector_round(
    _ctx: RewriteContext, operation: Operation, policy: X86Policy
) -> bool:
    if not isinstance(
        g.call_properties(operation).function_type.return_type, VectorType
    ):
        return False
    return expand_round(operation, policy)


def vector_round_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    """`llvm.round` of vectors as a packed truncation (`expand_round()`)."""
    return RewriteRule(
        partial(_rewrite_vector_round, policy=policy), callee_prefixes=("llvm.round.",)
    )


def _convert_through_dwords(function: MIFunction) -> None:
    """Conversions between byte or word lanes and floating lanes through
    dword lanes, which `cvtdq2ps`/`cvtdq2pd` and `cvttps2dq`/`cvttpd2dq`
    convert, as LLVM's type legalization promotes them: `sitofp` of the
    sign extension, `uitofp` as `sitofp` of the zero extension, whose lanes
    are not negative, and `fptosi`/`fptoui` as `fptosi` to dwords and a
    truncation, as results out of range are poison. The extensions and
    truncations are legalized as any other (`_step_casts()`)."""
    for block in function:
        for operation in tuple(block.operations):
            name = operation.name
            if name not in (ops.I_SIToFP, ops.I_UIToFP, ops.I_FPToSI, ops.I_FPToUI):
                continue
            source = g.value_type(operation.operands[0].value)
            typ = g.value_type(operation.results[0])
            if not isinstance(source, VectorType) or not isinstance(typ, VectorType):
                continue
            integer = source if name in (ops.I_SIToFP, ops.I_UIToFP) else typ
            if integer.element_type not in (IntegerType(8), IntegerType(16)):
                continue
            dwords = VectorType(IntegerType(32), typ.num_elements)
            if name in (ops.I_SIToFP, ops.I_UIToFP):
                extension = build_value(
                    operation.block,
                    ops.I_SExt if name is ops.I_SIToFP else ops.I_ZExt,
                    dwords,
                    (operation.operands[0].value,),
                    CastProperties(flags=0),
                )
                replacement = build_value(
                    operation.block,
                    ops.I_SIToFP,
                    typ,
                    (extension,),
                    CastProperties(flags=0),
                )
            else:
                converted = build_value(
                    operation.block,
                    ops.I_FPToSI,
                    dwords,
                    (operation.operands[0].value,),
                    CastProperties(flags=0),
                )
                replacement = build_value(
                    operation.block,
                    ops.I_Trunc,
                    typ,
                    (converted,),
                    CastProperties(flags=0),
                )
            replace_pure(operation, replacement)


def _step_casts(function: MIFunction, vectors: X86VectorLegalization) -> None:
    """Split integer vector casts whose chunks would be narrower than 32
    bits into casts of half or double the lane width: `trunc <8 x i64>` to
    `<8 x i8>` works on chunks of two lanes, `<2 x i8>`, which no register
    holds; through `i32` and `i16` each step's chunk is legal."""
    layout = function.data_layout
    pending = [op for block in function for op in block]
    while pending:
        operation = pending.pop()
        if operation.name not in (ops.I_Trunc, ops.I_ZExt, ops.I_SExt):
            continue
        source = g.value_type(operation.operands[0].value)
        typ = g.value_type(operation.results[0])
        if not (
            isinstance(source, VectorType)
            and isinstance(typ, VectorType)
            and isinstance(source.element_type, IntegerType)
            and isinstance(typ.element_type, IntegerType)
            and source.element_type.bits in (8, 16, 32, 64)
            and typ.element_type.bits in (8, 16, 32, 64)
        ):
            continue
        actions = {vectors.type_action(t, layout) for t in (source, typ)}
        if TypeAction.SCALARIZE in actions or (
            TypeAction.WIDEN in actions
            and (
                operation.name is ops.I_Trunc
                or g.matches(operation.operands[0].value, ops.I_Load)
                or X86Feature.FeatureSSE41 in vectors.features
            )
        ):
            # Padded pieces: such a truncation goes lane by lane, as does an
            # extension of a load, each lane loaded extended. Another
            # extension takes their chunks in the register
            # (`_extend_in_register()` in isel/vector_legalize.py): at once
            # by `pmovsx`/`pmovzx` with SSE4.1, and on SSE2 in steps, whose
            # unpacks the chunks share.
            continue
        narrow = min(source.element_type.bits, typ.element_type.bits)
        wide = max(source.element_type.bits, typ.element_type.bits)
        lanes = chunk_lanes(vectors, layout, [source, typ])
        if wide < 4 * narrow or narrow * min(lanes, typ.num_elements) >= 32:
            continue
        # One step of a factor two from the source, then the rest.
        step = (
            source.element_type.bits // 2
            if operation.name is ops.I_Trunc
            else source.element_type.bits * 2
        )
        middle_type = VectorType(IntegerType(step), typ.num_elements)
        middle = Operation(
            operation.name,
            operation.block,
            replace(operation.props(ops.CastProperties), flags=0),
        )
        middle.add_operand(operation.operands[0].value)
        result = middle.add_result(LLVMValueType(middle_type))
        append_operation(operation.block, middle)
        operation.operands[0].set(result)
        pending.extend((operation, middle))


# Operations whose low bits depend only on the low bits of their operands.
_NARROWABLE = (ops.I_Add, ops.I_Sub, ops.I_Mul, ops.I_And, ops.I_Or, ops.I_Xor)


def _truncated_constant(value: Value, typ: VectorType) -> ConstantVector | None:
    """The integer vector constant `value` truncated to `typ`, or `None`."""
    constant = g.payload(value)
    if not isinstance(constant, ConstantVector):
        return None
    bits = typ.element_type.bits  # ty: ignore[unresolved-attribute]
    lanes: list[Constant] = []
    for lane in constant.operands:
        if isinstance(lane, ConstantInt):
            lanes.append(ConstantInt(typ.element_type, signed_index(lane.value, bits)))
        elif isinstance(lane, (UndefValue, PoisonValue)):
            lanes.append(UndefValue(typ.element_type))
        else:
            return None
    return ConstantVector(typ, lanes)


def _wide_product_narrows(
    operation: Operation, typ: VectorType, features: X86Feature
) -> bool:
    """Whether `operation`, a multiply of qword lanes truncated to `typ`,
    narrows whatever its operands: without AVX-512DQ's VPMULLQ a qword
    product takes three PMULUDQ, two shifts and two adds, and the dword or
    word one a single PMULLD or PMULLW, so truncating both operands first
    is cheaper even where neither is a constant. Polybench's array setup
    `(double)(i * j % n) / n` multiplies a qword induction vector by a
    splat and keeps the low dword (mvt, bicg, gemver), as LLVM's
    `combineTruncatedArithmetic()` narrows it."""
    source = g.value_type(operation.results[0])
    element = typ.element_type
    return (
        operation.name is ops.I_Mul
        and X86Feature.FeatureDQI not in features
        and isinstance(source, VectorType)
        and isinstance(source.element_type, IntegerType)
        and source.element_type.bits == 64
        and isinstance(element, IntegerType)
        and (
            element.bits == 16
            or (element.bits == 32 and X86Feature.FeatureSSE41 in features)
        )
    )


def _narrow_truncated_arithmetic(
    _ctx: RewriteContext, operation: Operation, features: X86Feature
) -> bool:
    """Truncate before arithmetic with a constant, or a square, whose result is only
    truncated: `trunc (add <8 x i64> %x, C)` to `<8 x i32>` becomes `add
    (trunc %x), (trunc C)`, as LLVM's DAG combiner narrows a binary
    operation under a truncation when one operand is a constant. The
    truncations of `%x` are the same wherever such a sum was (an unrolled
    loop adds steps to one induction variable: puzzle), and the dword sum
    takes one instruction where the qword one takes one per piece and the
    truncation follows it. A square also needs only one operand truncation;
    computing its discarded high product bits can otherwise be expensive."""
    if operation.name not in _NARROWABLE or not operation.results:
        return False
    result = operation.results[0]
    users = [use.owner for use in result.uses if isinstance(use, OpOperand)]
    if (
        not users
        or len(users) != len(result.uses)
        or any(user.name is not ops.I_Trunc for user in users)
    ):
        return False
    typ = g.value_type(users[0].results[0])
    if not isinstance(typ, VectorType) or any(
        g.value_type(user.results[0]) != typ for user in users
    ):
        return False
    inputs = [o.value for o in operation.operands[:2]]
    constants = [_truncated_constant(v, typ) for v in inputs]
    square = operation.name is ops.I_Mul and inputs[0] is inputs[1]
    if (
        constants[0] is None
        and constants[1] is None
        and not square
        and not _wide_product_narrows(operation, typ, features)
    ):
        return False
    name = operation.name
    assert isinstance(name, MIOperationName)
    for user in users:
        if square:
            operand = build_value(
                user.block,
                ops.I_Trunc,
                typ,
                (inputs[0],),
                CastProperties(flags=0),
            )
            narrowed = [operand, operand]
        else:
            narrowed = [
                build_value(
                    user.block,
                    ops.I_Trunc,
                    typ,
                    (value,),
                    CastProperties(flags=0),
                )
                if constant is None
                else build_constant(function_of(user), constant)
                for value, constant in zip(inputs, constants, strict=True)
            ]
        replace_pure(
            user,
            build_value(
                user.block,
                name,
                typ,
                narrowed,
                BinOpProperties(flags=0),
            ),
        )
    invalidate_operation(operation)
    return True


def narrow_truncated_arithmetic_rule(
    features: X86Feature,
) -> RewriteRule[RewriteContext]:
    """`_narrow_truncated_arithmetic()` for `features`."""
    return RewriteRule(
        partial(_narrow_truncated_arithmetic, features=features),
        operations=_NARROWABLE,
    )


def _truncation_as_shuffle(
    _ctx: RewriteContext, operation: Operation, features: X86Feature
) -> bool:
    """Truncate qword lanes to dwords by a shuffle of the low dwords, as
    LLVM's x86 lowering does (`combineVectorTruncation()`): `trunc <8 x
    i64>` to `<8 x i32>` is the even lanes of the vector as `<16 x i32>`,
    `vshufps` and `vpermq` in YMM registers (x86/isel/shuffle_plan.py), a
    `shufps` per 128-bit result otherwise, where each piece of the source
    on its own would take a `pshufd` and the pieces then a join. Not the
    qwords of one YMM register under AVX-512VL, which one `vpmovqd`
    truncates (`_truncates_natively()` of x86/isel/_isel_vectors.py)."""
    source = operation.operands[0].value
    source_type = g.value_type(source)
    typ = g.value_type(operation.results[0])
    if not (
        isinstance(source_type, VectorType)
        and isinstance(typ, VectorType)
        and source_type.element_type == IntegerType(64)
        and typ.element_type == IntegerType(32)
        and typ.num_elements >= 4
        and typ.num_elements % 4 == 0
    ):
        return False
    if (
        typ.num_elements == 4
        and (X86Feature.FeatureAVX512 | X86Feature.FeatureVLX) in features
    ):
        return False
    lanes = typ.num_elements
    dwords = VectorType(IntegerType(32), 2 * lanes)
    cast = build_value(
        operation.block,
        ops.I_BitCast,
        dwords,
        (source,),
        CastProperties(),
    )
    index = IntegerType(32)
    mask = ConstantVector(
        VectorType(index, lanes),
        [ConstantInt(index, 2 * i) for i in range(lanes)],
    )
    shuffle = build_value(
        operation.block,
        ops.I_ShuffleVector,
        typ,
        (
            cast,
            build_poison(function_of(operation), dwords),
            build_constant(function_of(operation), mask),
        ),
        MIOperationProperties(),
    )
    replace_pure(operation, shuffle)
    return True


def truncation_shuffle_rule(features: X86Feature) -> RewriteRule[RewriteContext]:
    return RewriteRule(
        partial(_truncation_as_shuffle, features=features), operations=(ops.I_Trunc,)
    )


def _is_mask_vector(value: Value) -> bool:
    return (
        value.type is not type_state
        and isinstance(typ := g.value_type(value), VectorType)
        and typ.element_type == typ_i1
    )


def _lane_bound_masks(
    function: MIFunction, vectors: X86VectorLegalization
) -> set[Value]:
    """Keep a mask scalar only when all its readers feed operations that
    unroll and read no mask. A select or extension with only such users
    costs less lane by lane, as the select for a `cttz.elts` of more than
    32 lanes does. Another reader, such as a bitcast testing whether any
    lane matches, needs the packed compare even when the first-set-lane
    reader is cold. A packed-capable compare is not a lane-only reader:
    its result mask has not been promoted yet, so rejects() alone would
    mistake the pending mask legalization for forced unrolling. Keep the
    masks of target-legal masked loads: scalarizing their data users
    does not require a branch per lane for the load itself."""
    layout = function.data_layout
    zmm = (
        X86VectorLegalization(vectors.features, zmm=True) if vectors.allow_zmm else None
    )
    excluded: set[Value] = set()
    lane_bound: set[Operation] = set()
    for block in function:
        for operation in block:
            if masked_kind(operation) is MaskedKind.LOAD:
                continue
            masks = [v for v in g.data_inputs(operation) if _is_mask_vector(v)]
            results = [r for r in operation.results if r.type is not type_state]
            if not masks or not results or any(_is_mask_vector(r) for r in results):
                continue
            uses = [use for r in results for use in r.uses]
            readers = [use.owner for use in uses if isinstance(use, OpOperand)]
            if (
                readers
                and len(readers) == len(uses)
                and all(
                    not any(_is_mask_vector(v) for v in g.data_inputs(reader))
                    and not (
                        reader.name in (ops.I_ICmp, ops.I_FCmp)
                        and compare_width(reader, vectors.features) is not None
                    )
                    and rejects(vectors, reader, layout)
                    and not (
                        zmm is not None
                        and _widest_bits(reader) >= 512
                        and _zmm_operation(reader, vectors.features)
                        and not rejects(zmm, reader, layout)
                    )
                    for reader in readers
                )
            ):
                lane_bound.add(operation)
                excluded.update(masks)
    return {
        mask
        for mask in excluded
        if all(
            isinstance(use, OpOperand) and use.owner in lane_bound for use in mask.uses
        )
    }
