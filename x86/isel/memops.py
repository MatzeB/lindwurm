"""Choose memory expansion types from implemented x86 features and tuning.

LLVM's getOptimalMemOpType and store budgets guide this policy. See
doc/x86_isel.md for the comparison with LLVM.

`memcmp_policy()` gives `rewrite_memcmp()` LLVM's x86 choices
(`X86TTIImpl::enableMemCmpExpansion()`): two load pairs, vector widths for
equality only.

`masked_memory_legality()` is the hook of `rewrite_masked_memory()`: the
masked loads, stores, gathers and scatters that x86 selects as they are,
after LLVM's `X86TTIImpl::isLegalMaskedLoad` and `isLegalMaskedGather`.

`unaligned_load_rule()` turns SSE3's and AVX's `lddqu` intrinsics into the
unaligned loads they are, before vector legalization.
"""

from __future__ import annotations

from functools import partial

from ir.ir import Operation
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build_values
from isel.lower_memops import SCALAR_ACCESSES, MemOpAccess, MemoryLoweringPolicy
from isel.masked_memory import MaskedAccess, MaskedKind, MaskedMemoryLegality
from isel.memcmp import MemCmpPolicy
from isel.rewrite import RewriteContext, RewriteRule
from llvm_ir.types import IntegerType, PointerType, VectorType, typ_double, typ_float
from mir.mistate import input_state, state_result, type_state
from x86.gen.features import X86Feature
from x86.policy import X86Policy


def memory_lowering_policy(policy: X86Policy) -> MemoryLoweringPolicy:
    """As LLVM's `getOptimalMemOpType()`: 32-byte vectors with AVX unless
    the CPU prefers 128-bit ones, 16-byte vectors with SSE2, at any
    alignment unless unaligned accesses of that width are slow."""
    accesses = SCALAR_ACCESSES
    features = policy.features
    required = X86Feature.FeatureSSE1 | X86Feature.FeatureSSE2
    if required in features:
        alignment = 16 if X86Feature.TuningSlowUAMem16 in features else 1
        # A memset splats its byte: with SSSE3 one `pshufb` (`vpbroadcastb`
        # with AVX2), as byte lanes, as LLVM's v16i8 and v32i8. With SSE2
        # alone the byte would take a shift per lane, the dword one
        # `pshufd`.
        element = IntegerType(8 if X86Feature.FeatureSSSE3 in features else 32)
        widths = [16]
        if X86Feature.FeatureAVX in features and (
            _prefers_256_bit_memory(policy)
            or X86Feature.TuningAllowLight256Bit in features
        ):
            widths.insert(0, 32)
        accesses = (
            *(
                MemOpAccess(
                    VectorType(element, width * 8 // element.bits),
                    max(
                        alignment,
                        32
                        if width == 32 and X86Feature.TuningSlowUAMem32 in features
                        else 1,
                    ),
                )
                for width in widths
            ),
            *accesses,
        )
    return MemoryLoweringPolicy(
        max_bytes=policy.memory_inline_max_bytes,
        accesses=accesses,
        max_copy_stores=policy.memory_inline_max_stores,
        max_set_stores=policy.memset_inline_max_stores,
        allow_overlap=True,
        disambiguation=policy.disambiguation,
    )


def _prefers_256_bit_memory(policy: X86Policy) -> bool:
    return (
        policy.prefer_vector_width >= 256
        if policy.prefer_vector_width
        else X86Feature.TuningPrefer128Bit not in policy.features
    )


def memcmp_policy(policy: X86Policy) -> MemCmpPolicy:
    """At most two load pairs (`MaxLoadsPerMemcmp`, also with `optsize`),
    none with `minsize`. Equality compares 32-byte vectors with AVX and 16
    with SSE2 unless the CPU prefers narrower ones; three-way results
    integers only, as vectors do not order bytes (LLVM's PR33329)."""
    features = policy.features
    vectors: tuple[int, ...] = ()
    if X86Feature.FeatureSSE2 in features:
        vectors = (16,)
        if X86Feature.FeatureAVX in features and _prefers_256_bit_memory(policy):
            vectors = (32, 16)
    return MemCmpPolicy(
        max_loads=2 if policy.expand_memcmp else 0,
        equality_sizes=(*vectors, 8, 4, 2, 1),
    )


def masked_memory_legality(policy: X86Policy) -> MaskedMemoryLegality:
    return partial(_legal_masked, policy)


def _legal_masked(policy: X86Policy, access: MaskedAccess) -> bool:
    features = policy.features
    if access.kind in (MaskedKind.LOAD, MaskedKind.STORE):
        return _legal_masked_load_store(features, access)
    if access.kind is MaskedKind.SCATTER:
        # On Zen, native scatters cost more than lane extracts and stores
        # in hot loops. See doc/llvm_comparison.md for the Zen 4 control.
        if policy.tune_cpu.startswith("znver"):
            return False
        return _legal_scatter(features, access.typ)
    return _legal_gather(features, access)


def has_narrow_masked_moves(features: X86Feature) -> bool:
    """EVEX byte and word masked moves are available in XMM and YMM."""
    required = X86Feature.FeatureAVX512 | X86Feature.FeatureBWI | X86Feature.FeatureVLX
    return required in features


def _legal_masked_load_store(features: X86Feature, access: MaskedAccess) -> bool:
    """`vmaskmovps`/`vmaskmovpd` with AVX, `vpmaskmovd`/`vpmaskmovq` with
    AVX2, for whole XMM or YMM registers of 32- or 64-bit integer or
    floating-point lanes, as `X86TTIImpl::isLegalMaskedLoad` allows them
    without AVX-512. Vector legalization splits a wider vector of a power of
    two of such registers into them, as LLVM's type legalization does (the
    loop vectorizer writes 512-bit ones for AVX-512 CPUs), and a 256-bit
    vector into two halves where its graph keeps to XMM registers. AVX-512BW
    and VL also keep byte and word accesses."""
    if X86Feature.FeatureAVX not in features:
        return False
    element = access.typ.element_type
    if isinstance(element, IntegerType) and element.bits in (8, 16):
        size = element.bits * access.typ.num_elements
        return (
            has_narrow_masked_moves(features) and size >= 64 and size & (size - 1) == 0
        )
    if element in (typ_float, typ_double):
        bits = 32 if element is typ_float else 64
    elif isinstance(element, IntegerType) and element.bits in (32, 64):
        bits = element.bits
    else:
        return False
    size = bits * access.typ.num_elements
    return size >= 128 and size & (size - 1) == 0


def _legal_scatter(features: X86Feature, typ: VectorType) -> bool:
    """Qword-index scatters. Every piece is selectable even after splitting."""
    # The shared opmask copy/spill support uses KMOVQ (AVX-512BW).
    required = X86Feature.FeatureAVX512 | X86Feature.FeatureBWI | X86Feature.FeatureVLX
    if (
        required not in features
        or X86Feature.TuningPreferNoScatter in features
        or typ.scalable
        or typ.num_elements < 2
    ):
        return False
    if typ.num_elements & (typ.num_elements - 1):
        return False
    element = typ.element_type
    return element in (typ_float, typ_double, PointerType(0)) or (
        isinstance(element, IntegerType) and element.bits in (32, 64)
    )


def _legal_gather(features: X86Feature, access: MaskedAccess) -> bool:
    """AVX2's gathers, as LLVM's `isLegalMaskedGather()` keeps them: on a
    CPU with fast gathers, or AVX-512 for at least an XMM of data, without
    explicit gather avoidance,
    for float, double, i32, i64 and pointer lanes, a power of two and more
    than one (doc/x86_vectors.md, "Gathers"). Selection chooses the AVX2 or
    EVEX form based on the legalized vector width."""
    if (
        access.kind is not MaskedKind.GATHER
        or X86Feature.FeatureAVX2 not in features
        or not (
            X86Feature.TuningFastGather in features
            or X86Feature.FeatureAVX512 in features
        )
        or X86Feature.TuningPreferNoGather in features
    ):
        return False
    typ = access.typ
    lanes = typ.num_elements
    if typ.scalable or lanes < 2 or lanes & (lanes - 1):
        return False
    element = typ.element_type
    if isinstance(element, PointerType):
        if element.address_space_id != 0:
            return False
        bits = 64
    elif isinstance(element, IntegerType) and element.bits in (32, 64):
        bits = element.bits
    elif element in (typ_float, typ_double):
        bits = 32 if element is typ_float else 64
    else:
        return False
    # These are AVX2 forms even on AVX-512 CPUs. Without fast-gather tuning,
    # sub-XMM data still needs fast-gather tuning. A full XMM keeps table
    # lookups in vector registers instead of extracting every index and
    # repacking every result, including around vector-dependent loops.
    return X86Feature.TuningFastGather in features or lanes * bits >= 128


# `lddqu` by intrinsic: the feature LLVM selects it with, by its name.
_UNALIGNED_LOADS = {
    "llvm.x86.sse3.ldu.dq": (X86Feature.FeatureSSE3, "sse3"),
    "llvm.x86.avx.ldu.dq.256": (X86Feature.FeatureAVX, "avx"),
}


def _unaligned_load(
    features: X86Feature, _ctx: RewriteContext, call: Operation
) -> bool:
    """`llvm.x86.sse3.ldu.dq(p)` and `llvm.x86.avx.ldu.dq.256(p)`, which
    clang's `_mm_lddqu_si128` and `_mm256_lddqu_si256` call: an unaligned
    load of 16 or 32 bytes at `p`, at the call's state. A target intrinsic
    stays whole and needs a legal type, so a graph without YMM pieces could
    not take the 256-bit one; the load splits like any other. Its `lddqu`
    differs from `movdqu` only on CPUs before Core 2 and in loads crossing
    a cache line, which none since has treated differently. LLVM selects
    them with SSE3 and AVX, and so does this."""
    name = call.props(ops.BuiltinCallProperties).callee_name
    feature, spelling = _UNALIGNED_LOADS[name]
    if feature not in features:
        raise ValueError(f"{name} requires the {spelling} target feature")
    (pointer,) = g.call_arguments(call)
    value, outgoing = build_values(
        call.block,
        ops.I_Load,
        (g.call_properties(call).function_type.return_type, type_state),
        (pointer, input_state(call)),
        ops.LoadProperties(align=1),
    )
    replace_uses_with(g.result_value(call), value)
    replace_uses_with(state_result(call), outgoing)
    invalidate_operation(call)
    return True


def unaligned_load_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    """The rule of `_unaligned_load()` for the features of `policy`."""
    return RewriteRule(
        partial(_unaligned_load, policy.features),
        callees=tuple(_UNALIGNED_LOADS),
        name="lddqu as an unaligned load",
    )
